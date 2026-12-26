# server-health 带外（Out-of-Band）BMC 采集与判定（Windows 侧，PowerShell 5.1，只读）
#
# 设计：docs/superpowers/specs/2026-12-25-server-health-v2-design.md §5/§8.2/§9
# 计划：docs/superpowers/plans/2026-12-25-server-health-v2.md Task 11
#
# 用法（口令只从安全字符串或环境变量进，绝不打印、绝不落盘）：
#   $env:SH_BMC_USER = 'svc-oob'
#   $env:SH_BMC_PASS = '******'
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\Collect-Bmc.ps1 -Host 192.168.1.20 -Out D:\oob
#   powershell ... -File .\Collect-Bmc.ps1 -Address 192.168.1.20 -Protocol Ipmi -Out 'C:\My Out Dir'
#
# 产物（<Out>/phase-oob/，全部中文，UTF-8 无 BOM，TSV 用 LF）：
#   raw/<resource>.json      原始响应（已脱敏）
#   raw/oob-requests.log     请求流水：序号 <TAB> 协议 <TAB> 资源 <TAB> 结果
#   raw/oob-*.txt            不可达 / 缺工具 / 上限截断 / Redfish 失败的中文原因
#   facts/bmc.tsv            bmc 域 fact，5 列：key <TAB> value <TAB> source <TAB> evidence <TAB> excerpt
#   env.tsv                  env fact（model/serial/uuid/bmc.version/machine_id/id_quality），同 5 列
#   findings.tsv             判定，11 列：id status severity title actual expected evidence impact hint runbook source
#
# 跨任务契约（与 Linux 侧 lib/facts.sh / lib/collect-bmc.sh 对齐，改动需评审）：
#   - fact 的 source 白名单（带外只用两个）：redfish | oob-ipmi；key 只允许 [A-Za-z0-9._:-]
#   - bmc 域 key 与带内采集器同名（规则可复用）：bmc.available / bmc.sel.critical.count /
#     bmc.sel.deasserted.count / bmc.sensor.<name>.status / bmc.psu.count / bmc.psu.redundancy
#   - 带外专有 key（带内没有，供报告与追溯）：bmc.protocol / bmc.requests.count /
#     bmc.asset.model / bmc.asset.serial / bmc.asset.problem / bmc.firmware.count
#   - 读不到就**不写该行**（判定层缺 key 退 SKIP），绝不写 0 条 critical 这类假 0；
#     SEL 响应带 Members@odata.nextLink（分页）时同样不写 bmc.sel.critical.count
#   - findings 11 列与 Linux 侧 rules_run 输出一致
#
# 判定 id 口径（设计 §6 + rules/60-software.rules **唯一口径**，两端必须一致）：
#   BMC-002 传感器非 ok（WARN/P2）        BMC-003 PSU 冗余 degraded（WARN/P1）
#   BMC-004 SEL Critical（FAIL/P0）       BMC-005 采集降级（WARN/P2，只属带外）
#   BMC-006 资产缺失/占位（WARN/P2，规则侧为 SKIP 兜底行）
#   BMC-001 = 带内 IPMI 不可用，**只由带内产出**，带外不得使用该 id
#
# 硬约束（违背即返工）：
#   - 只读：Redfish 只发 GET；IPMI 只用 mc info / fru print / sel elist / sensor list / sdr type
#     （禁止 power/sel clear/sdr set/sensor thresh 等任何写操作）
#   - 单次运行最多 40 个请求（-MaxRequests，超过自动钳到 40），每资源只取一次，失败重试 1 次后停止
#   - 口令/令牌/Authorization 不打印、不落盘；raw 落盘前逐行脱敏；
#     IPMI 口令只经 `-E` + $env:IPMI_PASSWORD 传给子进程，不上命令行、不进异常消息
#   - 退出码：0 无 FAIL；1 存在 FAIL；2 参数或运行错误（含未预期异常）
#   - 不引入外部依赖：没有 ipmitool.exe 时优雅 SKIP 并说明原因（不报错、不假绿）

[CmdletBinding()]
param(
    # BMC 地址：IP 或主机名；也可直接给带 scheme 的基地址（如 http://10.0.0.5:8000）
    [Alias('Host', 'BmcHost', 'BmcUrl')]
    [string]$Address = '',

    # Redfish | Ipmi；Redfish 不可用时自动回退 ipmitool
    [string]$Protocol = 'Redfish',

    # 输出目录（默认 <当前目录>\server-health-out）
    [string]$Out = '',

    # 账号：只从参数或环境变量 SH_BMC_USER 进
    [string]$User = '',

    # 口令：只从安全字符串或环境变量 SH_BMC_PASS 进，绝不打印/落盘
    [System.Security.SecureString]$Password = $null,

    # 单次运行的请求硬上限（设计红线：40）
    [int]$MaxRequests = 40,

    # 单请求超时（秒）
    [int]$TimeoutSec = 5,

    # 跳过 TLS 证书校验（BMC 自签证书；PS5.1 用 ServerCertificateValidationCallback）
    [switch]$SkipCertCheck,

    # 测试专用：从本地目录读响应，不发任何网络请求（现场不要用）
    [string]$MockFixture = '',

    # 测试专用：显式指定 ipmitool.exe 路径（缺省从 PATH 找；给不存在的路径等价于"未安装"）
    [string]$IpmiToolPath = ''
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# 运行时状态
$script:PhaseDir = ''
$script:RawDir = ''
$script:FactsPath = ''
$script:EnvPath = ''
$script:FindingsPath = ''
$script:RequestLog = ''
$script:Requests = 0
# 注意：-Protocol / -MaxRequests / -TimeoutSec 是 param 变量（与 $script: 同名同域），
# 这里**不能**再赋初值，否则会把用户传进来的参数覆盖成默认值（已踩过的坑）。
$script:BaseUrl = ''
$script:UseMock = $false
$script:MockRoot = ''
$script:SkipCert = $false
$script:Capped = $false
$script:RedfishOk = $false
$script:RedfishReason = ''
$script:IpmiOk = $false
$script:IpmiReason = ''
$script:Source = ''
$script:Degraded = New-Object System.Collections.Generic.List[string]
$script:Assets = @{}
$script:AssetProblem = ''
$script:Sensors = New-Object System.Collections.Generic.List[object]
$script:SensorDegraded = New-Object System.Collections.Generic.List[string]
$script:SelCount = $null
$script:SelTotal = $null
$script:SelDeasserted = $null
$script:SelPaged = $false
$script:SelEvidence = ''
$script:PsuCount = $null
$script:PsuRedundancy = ''
$script:FirmwareCount = $null
$script:Facts = New-Object System.Collections.Generic.List[object]
$script:Findings = New-Object System.Collections.Generic.List[object]
$script:PlainPassword = ''
$script:RawLineCache = @{}

# ---------------------------------------------------------------------------
# 基础工具：日志 / 文本归一 / 脱敏
# ---------------------------------------------------------------------------

function Write-Info {
    param([string]$Message)
    Write-Host ('[信息] ' + $Message)
}

function Write-Warn2 {
    param([string]$Message)
    Write-Host ('[注意] ' + $Message)
}

# ConvertTo-SingleLine <文本>：制表符/换行/回车压成空格，保证 TSV 列数恒定
function ConvertTo-SingleLine {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return ($Text -replace "`t", ' ' -replace "`r", ' ' -replace "`n", ' ')
}

# ConvertTo-SafeKey <文本>：fact key 只允许 [A-Za-z0-9._:-]，其余压成下划线
function ConvertTo-SafeKey {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
    return ($Text.Trim() -replace '[^A-Za-z0-9._:-]', '_')
}

# Protect-Line <行>：命中敏感词的行整行替换成脱敏标记（宁可丢证据，不可泄口令）
function Protect-Line {
    param([string]$Line)
    if ($Line -match '(?i)password|passwd|token|secret|authorization|private[ _-]?key|psk') {
        return '（已脱敏：本行命中敏感字段 password/token/secret/authorization，原内容已移除）'
    }
    return $Line
}

# Get-SanitizedText <原文>：逐行脱敏，行序与行数保持不变（证据行号仍可对齐）
function Get-SanitizedText {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $lines = $Text -split "`n"
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        [void]$out.Add((Protect-Line $line))
    }
    return ($out -join "`n")
}

# Save-Text <路径> <内容>：UTF-8 无 BOM
function Save-Text {
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

# Save-Raw <文件名> <原文>：脱敏后落到 raw/
function Save-Raw {
    param([string]$Name, [string]$Text)
    $path = Join-Path $script:RawDir $Name
    Save-Text $path (Get-SanitizedText $Text)
    return $path
}

# Save-Reason <文件名> <中文原因>：不可用/截断/降级的原因留痕（落 raw/）
function Save-Reason {
    param([string]$Name, [string]$Reason)
    Save-Raw $Name ($Reason + "`n")
}

# ---------------------------------------------------------------------------
# JSON 取值（BMC 各家字段不全，缺失一律当"没读到"，不抛异常）
# ---------------------------------------------------------------------------

function Get-Prop {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Get-PropText {
    param($Object, [string]$Name)
    $v = Get-Prop $Object $Name
    if ($null -eq $v) { return '' }
    if ($v -is [string]) { return $v.Trim() }
    return ([string]$v).Trim()
}

# Get-MemberList <集合对象>：Members 数组（单成员时 PS 会退化成对象，统一成数组）
function Get-MemberList {
    param($Collection)
    $members = Get-Prop $Collection 'Members'
    if ($null -eq $members) { return @() }
    return @($members)
}

# Get-RefId <成员>：'/redfish/v1/Systems/1' → '1'（取最后一段）
function Get-RefId {
    param($Member)
    $ref = Get-PropText $Member '@odata.id'
    if ($ref -eq '') { return '' }
    $ref = $ref.TrimEnd('/')
    $idx = $ref.LastIndexOf('/')
    if ($idx -lt 0) { return $ref }
    return $ref.Substring($idx + 1)
}

# ConvertFrom-JsonSafe <文本>：解析失败返回 $null（不抛）
function ConvertFrom-JsonSafe {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    try { return ($Text | ConvertFrom-Json) } catch { return $null }
}

# ---------------------------------------------------------------------------
# 请求通道：请求上限 / 失败重试 1 次 / 每资源只取一次 / 测试可离线打桩
# ---------------------------------------------------------------------------

function Read-FileText {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    return [IO.File]::ReadAllText($Path, $script:Utf8NoBom)
}

# Add-RequestLog <资源> <结果> [通道]：请求流水（不含任何凭据，可安全进交付包）
#   通道必须写该请求**实际走的**通道（redfish / oob-ipmi）：Redfish 401 回退 IPMI 后，
#   若仍按 -Protocol 标注，流水会显示成"2 Redfish mc info"，误导只读审计。
function Add-RequestLog {
    param([string]$Resource, [string]$Result, [string]$Channel = '')
    $ch = $Channel
    if ([string]::IsNullOrWhiteSpace($ch)) { $ch = $script:Protocol }
    $fields = @([string]$script:Requests, $ch, (ConvertTo-SingleLine $Resource), (ConvertTo-SingleLine $Result))
    $line = ($fields -join "`t") + "`n"
    [IO.File]::AppendAllText($script:RequestLog, $line, $script:Utf8NoBom)
}

# Get-MockRelPath <URL 路径>：/redfish/v1/ → redfish\v1\index（去掉 query，前导/尾随斜杠归一）
function Get-MockRelPath {
    param([string]$Path)
    $p = $Path
    $q = $p.IndexOf('?')
    if ($q -ge 0) { $p = $p.Substring(0, $q) }
    if ($p.StartsWith('/')) { $p = $p.Substring(1) }
    if ($p -eq '' -or $p.EndsWith('/')) { $p = $p + 'index' }
    return ($p -replace '/', '\')
}

# Invoke-MockGet <路径>：从 -MockFixture 目录读响应，完全不联网
#   夹具约定：<root>/<路径>.json=200；<root>/<路径>.status=指定错误码；<root>/_unreachable=模拟不可达
function Invoke-MockGet {
    param([string]$Path)
    if (Test-Path -LiteralPath (Join-Path $script:MockRoot '_unreachable')) {
        return [pscustomobject]@{ Ok = $false; Status = 0; Text = ''; Reason = 'BMC 不可达（模拟）：连接超时' }
    }
    $rel = Get-MockRelPath $Path
    $statusCandidates = @((Join-Path $script:MockRoot ($rel + '.status')))
    foreach ($cand in $statusCandidates) {
        if (Test-Path -LiteralPath $cand -PathType Leaf) {
            $code = 0
            [void][int]::TryParse((Read-FileText $cand).Trim(), [ref]$code)
            if ($code -le 0) { $code = 500 }
            return [pscustomobject]@{ Ok = $false; Status = $code; Text = ''; Reason = ('HTTP ' + $code) }
        }
    }
    # 资源路径两种落盘约定都支持：<路径>.json 与 <路径>\index.json
    foreach ($cand in @((Join-Path $script:MockRoot ($rel + '.json')), (Join-Path $script:MockRoot ($rel + '\index.json')))) {
        if (Test-Path -LiteralPath $cand -PathType Leaf) {
            return [pscustomobject]@{ Ok = $true; Status = 200; Text = (Read-FileText $cand); Reason = '' }
        }
    }
    return [pscustomobject]@{ Ok = $false; Status = 404; Text = ''; Reason = 'HTTP 404（夹具缺该资源）' }
}

# Invoke-HttpGet <路径>：真实 GET（只读），失败返回中文原因 + 状态码
function Invoke-HttpGet {
    param([string]$Path)
    $uri = $script:BaseUrl.TrimEnd('/') + $Path
    $headers = @{ 'Accept' = 'application/json' }
    if ($script:AuthHeader -ne '') { $headers['Authorization'] = $script:AuthHeader }
    try {
        $resp = Invoke-WebRequest -Uri $uri -Method Get -Headers $headers -TimeoutSec $script:TimeoutSec -UseBasicParsing -ErrorAction Stop
        $code = 200
        if ($null -ne $resp.StatusCode) { $code = [int]$resp.StatusCode }
        return [pscustomobject]@{ Ok = $true; Status = $code; Text = [string]$resp.Content; Reason = '' }
    } catch {
        $status = 0
        $reason = $_.Exception.Message
        $webResp = Get-Prop $_.Exception 'Response'
        if ($null -ne $webResp) {
            $sc = Get-Prop $webResp 'StatusCode'
            if ($null -ne $sc) { $status = [int]$sc }
        }
        if ($status -eq 0) {
            if ($reason -match '(?i)timeout|timed out|超时') {
                return [pscustomobject]@{ Ok = $false; Status = 0; Text = ''; Reason = ('请求超时（超过 {0} 秒）：{1}' -f $script:TimeoutSec, $reason) }
            }
            return [pscustomobject]@{ Ok = $false; Status = 0; Text = ''; Reason = ('连接失败：' + $reason) }
        }
        $hint = ''
        if ($status -eq 401 -or $status -eq 403) { $hint = '（认证失败，请检查账号/口令）' }
        return [pscustomobject]@{ Ok = $false; Status = $status; Text = ''; Reason = ('HTTP {0}{1}' -f $status, $hint) }
    }
}

# Invoke-TransportOnce <路径>：按当前模式取一次（mock 或真实 HTTP）
function Invoke-TransportOnce {
    param([string]$Path)
    if ($script:UseMock) { return (Invoke-MockGet $Path) }
    return (Invoke-HttpGet $Path)
}

# Invoke-RedfishResource <路径> <raw 文件名> <资源中文名>
#   返回 { Ok, Status, Json, Text, Reason }
#   纪律：请求数先算上限；每资源只取一次；失败（非 401/403/404）重试 1 次后停止
function Invoke-RedfishResource {
    param([string]$Path, [string]$RawName, [string]$Label)

    $attempt = 0
    $last = $null
    while ($attempt -lt 2) {
        if ($script:Requests -ge $script:MaxRequests) {
            if (-not $script:Capped) {
                $script:Capped = $true
                [void]$script:Degraded.Add(('请求数达到硬上限 {0}，后续资源未采集' -f $script:MaxRequests))
                Save-Reason 'oob-capped.txt' ('已达请求硬上限（单次运行最多 {0} 个请求），停止后续 Redfish 请求；本资源未采：{1}（{2}）' -f $script:MaxRequests, $Label, $Path)
                Write-Warn2 ('BMC 请求数已达硬上限（{0}），停止后续请求' -f $script:MaxRequests)
            }
            return [pscustomobject]@{ Ok = $false; Status = 0; Json = $null; Text = ''; Reason = '已达请求上限' }
        }

        $attempt++
        $script:Requests++
        $res = Invoke-TransportOnce $Path

        if ($res.Ok) {
            Add-RequestLog $Path ([string]$res.Status) 'redfish'
            $rawPath = Save-Raw $RawName $res.Text
            $json = ConvertFrom-JsonSafe $res.Text
            if ($null -eq $json) {
                [void]$script:Degraded.Add(('{0} 响应不是合法 JSON' -f $Label))
                Save-Reason ($RawName -replace '\.json$', '-error.txt') ('{0} 的响应不是合法 JSON，已按采不到处理（原文见 {1}）' -f $Label, $RawName)
                return [pscustomobject]@{ Ok = $false; Status = $res.Status; Json = $null; Text = $res.Text; Reason = '响应不是合法 JSON' }
            }
            return [pscustomobject]@{ Ok = $true; Status = $res.Status; Json = $json; Text = $res.Text; Reason = '' }
        }

        Add-RequestLog $Path $res.Reason 'redfish'
        $last = $res

        # 认证失败与不存在的资源重试没有意义，直接停
        if ($res.Status -eq 401 -or $res.Status -eq 403 -or $res.Status -eq 404) { break }
        if ($attempt -lt 2) {
            Write-Warn2 ('{0} 请求失败（{1}），重试 1 次' -f $Label, $res.Reason)
        }
    }

    $reason = '未知错误'
    if ($null -ne $last) { $reason = $last.Reason }
    Save-Reason ($RawName -replace '\.json$', '-error.txt') ('{0} 采集失败：{1}；已按采不到处理（判定退 SKIP，不当成正常）' -f $Label, $reason)
    return [pscustomobject]@{ Ok = $false; Status = 0; Json = $null; Text = ''; Reason = $reason }
}

# ---------------------------------------------------------------------------
# 事实与判定收集（bmc 域 key 与 Linux 侧 lib/collect-bmc.sh 同名，规则可复用）
# ---------------------------------------------------------------------------

$script:EnvFacts = New-Object System.Collections.Generic.List[object]

# Add-BmcFact <key> <value> <evidence> <excerpt>：value 为空不写（读不到就不写行）
function Add-BmcFact {
    param([string]$Key, [string]$Value, [string]$Evidence, [string]$Excerpt)
    if ([string]::IsNullOrEmpty($Value)) { return }
    [void]$script:Facts.Add([pscustomobject]@{ Key = $Key; Value = $Value; Evidence = $Evidence; Excerpt = $Excerpt })
}

function Add-EnvFact {
    param([string]$Key, [string]$Value, [string]$Evidence, [string]$Excerpt)
    if ([string]::IsNullOrEmpty($Value)) { return }
    [void]$script:EnvFacts.Add([pscustomobject]@{ Key = $Key; Value = $Value; Evidence = $Evidence; Excerpt = $Excerpt })
}

# ConvertFrom-Health <Redfish Health>：OK→ok / Warning→warn / Critical→cr；其它（含缺失、Absent）→ 空（不写）
function ConvertFrom-Health {
    param([string]$Health)
    if ([string]::IsNullOrWhiteSpace($Health)) { return '' }
    switch ($Health.Trim().ToLowerInvariant()) {
        'ok' { return 'ok' }
        'warning' { return 'warn' }
        'critical' { return 'cr' }
        default { return '' }
    }
}

# Find-RawLine <raw 文件名> <片段>：该片段在 raw 文件里首次出现的 1 基行号；找不到返回 0
#   证据行号必须能落到真实行（与带内 lib/collect-bmc.sh 用 NR 的口径一致），
#   取不到才由 New-Evidence 退到 :1 并保留 excerpt 说明。
function Find-RawLine {
    param([string]$RawFile, [string]$Needle)
    if ([string]::IsNullOrEmpty($Needle)) { return 0 }
    $lines = $null
    if ($script:RawLineCache.ContainsKey($RawFile)) {
        $lines = $script:RawLineCache[$RawFile]
    } else {
        $lines = @()
        $path = Join-Path $script:RawDir $RawFile
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $lines = @([IO.File]::ReadAllText($path, $script:Utf8NoBom) -split "`n")
        }
        $script:RawLineCache[$RawFile] = $lines
    }
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Contains($Needle)) { return ($i + 1) }
    }
    return 0
}

# New-Evidence <raw 文件名> <行号>：行号有效就写真实行，否则退 :1
function New-Evidence {
    param([string]$RawFile, [int]$Line = 0)
    if ($Line -lt 1) { $Line = 1 }
    return ('raw/{0}:{1}' -f $RawFile, $Line)
}

# Add-Sensor <名称> <Health> <raw 文件> <明细> [行号]：同名传感器只写一次（与带内采集器一致）
function Add-Sensor {
    param([string]$Name, [string]$Health, [string]$RawFile, [string]$Detail, [int]$Line = 0)
    $status = ConvertFrom-Health $Health
    if ($status -eq '') { return }
    $key = ConvertTo-SafeKey $Name
    if ($key -eq '') { return }
    foreach ($s in $script:Sensors) {
        if ($s.Key -ceq $key) { return }
    }
    if ($Line -lt 1) { $Line = Find-RawLine $RawFile ('"' + $Name + '"') }
    if ($Line -lt 1) { $Line = Find-RawLine $RawFile $Name }
    [void]$script:Sensors.Add([pscustomobject]@{ Key = $key; Status = $status; Detail = $Detail; Evidence = (New-Evidence $RawFile $Line) })
}

# Set-AssetsFromSystem <System JSON> <raw 文件>
function Set-AssetsFromSystem {
    param($SystemJson, [string]$RawFile)
    $script:Assets['model'] = Get-PropText $SystemJson 'Model'
    $script:Assets['serial'] = Get-PropText $SystemJson 'SerialNumber'
    $script:Assets['uuid'] = Get-PropText $SystemJson 'UUID'
    $script:Assets['raw'] = ('raw/{0}:1' -f $RawFile)
}

# Set-SensorsFromThermal <Thermal JSON> <raw 文件>：温度 + 风扇
function Set-SensorsFromThermal {
    param($ThermalJson, [string]$RawFile)
    foreach ($item in @(Get-Prop $ThermalJson 'Temperatures')) {
        if ($null -eq $item) { continue }
        $name = Get-PropText $item 'Name'
        $health = Get-PropText (Get-Prop $item 'Status') 'Health'
        $reading = Get-PropText $item 'ReadingCelsius'
        Add-Sensor $name $health $RawFile ('{0} = {1}（{2}℃，Health={3}）' -f $name, $health, $reading, $health)
    }
    foreach ($item in @(Get-Prop $ThermalJson 'Fans')) {
        if ($null -eq $item) { continue }
        $name = Get-PropText $item 'Name'
        $health = Get-PropText (Get-Prop $item 'Status') 'Health'
        $reading = Get-PropText $item 'Reading'
        Add-Sensor $name $health $RawFile ('{0} = {1}（{2}RPM，Health={3}）' -f $name, $health, $reading, $health)
    }
}

# Set-SensorsFromPower <Power JSON> <raw 文件>：电压；同时给出 PSU 计数与冗余结论
function Set-SensorsFromPower {
    param($PowerJson, [string]$RawFile)
    foreach ($item in @(Get-Prop $PowerJson 'Voltages')) {
        if ($null -eq $item) { continue }
        $name = Get-PropText $item 'Name'
        $health = Get-PropText (Get-Prop $item 'Status') 'Health'
        $reading = Get-PropText $item 'ReadingVolts'
        Add-Sensor $name $health $RawFile ('{0} = {1}（{2}V，Health={3}）' -f $name, $health, $reading, $health)
    }

    $supplies = @(Get-Prop $PowerJson 'PowerSupplies')
    if ($supplies.Count -eq 0 -or $null -eq $supplies[0]) { return }
    $script:PsuCount = $supplies.Count
    $known = 0
    $bad = 0
    $firstBad = ''
    foreach ($p in $supplies) {
        $health = Get-PropText (Get-Prop $p 'Status') 'Health'
        if ($health -eq '') { continue }
        $known++
        if ($health -ne 'OK') {
            $bad++
            if ($firstBad -eq '') { $firstBad = (Get-PropText $p 'Name') }
        }
    }
    # 有 PSU 状态缺失时不判冗余（宁可 SKIP，不可假 ok）
    if ($known -ne $supplies.Count) { return }
    # 只有 1 个 PSU 就没有"冗余"可比：判 ok 等于说"冗余正常"（假绿）
    if ($supplies.Count -lt 2) {
        $script:PsuRedundancy = 'unknown'
        Save-Reason 'oob-psu-single.txt' ('仅 1 个 PSU（{0}），无可比冗余 → bmc.psu.redundancy=unknown（BMC-003 退 SKIP，不当成冗余正常）' -f (Get-PropText $supplies[0] 'Name'))
        return
    }
    if ($bad -gt 0) {
        $script:PsuRedundancy = 'degraded'
        $script:Assets['psu_bad'] = $firstBad
        $script:Assets['psu_bad_line'] = Find-RawLine $RawFile ('"' + $firstBad + '"')
    } else {
        $script:PsuRedundancy = 'ok'
        $script:Assets['psu_bad_line'] = Find-RawLine $RawFile ('"' + (Get-PropText $supplies[0] 'Name') + '"')
    }
}

# Set-SelFromEntries <Entries JSON> <raw 文件>：SEL Critical 条数
function Set-SelFromEntries {
    param($EntriesJson, [string]$RawFile)
    $members = Get-Prop $EntriesJson 'Members'
    $total = Get-Prop $EntriesJson 'Members@odata.count'
    if ($null -ne $total) { $script:SelTotal = [int]$total }
    if ($null -eq $members) {
        # 只拿到计数、拿不到成员：无法判定 severity → 不写 bmc.sel.critical.count
        [void]$script:Degraded.Add('SEL 只有条目计数、拿不到明细，无法判定 Critical 条数')
        Save-Reason 'redfish-sel-nomembers.txt' 'SEL 响应里没有 Members 数组（只有计数），无法判定 Critical 条数 → 不写 bmc.sel.critical.count（SKIP，不是 0 条）'
        return
    }
    $arr = @($members)
    if ($null -eq $total) { $script:SelTotal = $arr.Count }

    # 分页：只取到首页，后面的条目一条都没看过 → **不写** critical 计数（写首页算出的 0 是假绿 P0）
    $nextLink = Get-Prop $EntriesJson 'Members@odata.nextLink'
    if ($null -ne $nextLink -and ([string]$nextLink).Trim() -ne '') {
        $script:SelPaged = $true
        [void]$script:Degraded.Add('SEL 分页，仅取首页，Critical 未全量判定')
        Save-Reason 'redfish-sel-paged.txt' ('SEL 条目共 {0} 条，响应带 Members@odata.nextLink（分页）；本次只取首页 {1} 条 → 不写 bmc.sel.critical.count（BMC-004 退 SKIP，不当成 0 条）' -f $script:SelTotal, $arr.Count)
        return
    }

    $critical = 0
    $deasserted = 0
    $firstCritical = ''
    foreach ($e in $arr) {
        if ((Get-PropText $e 'Severity') -ne 'Critical') { continue }
        # Deasserted（告警已消除）不是"正在发生"的 Critical，单记一条数，避免验收期误报 P0
        $msg = (Get-PropText $e 'Message') + ' ' + (Get-PropText $e 'MessageId')
        if ($msg -match '(?i)deassert|deasserted|cleared|resolved') { $deasserted++; continue }
        $critical++
        if ($firstCritical -eq '') { $firstCritical = Get-PropText $e 'Name' }
    }
    $script:SelCount = $critical
    $script:SelDeasserted = $deasserted
    $line = 0
    if ($firstCritical -ne '') { $line = Find-RawLine $RawFile ('"' + $firstCritical + '"') }
    if ($line -lt 1) { $line = Find-RawLine $RawFile '"Severity": "Critical"' }
    $script:SelEvidence = New-Evidence $RawFile $line
}

# Invoke-RedfishCollect：按 DMTF 标准路径只读采集（每资源只取一次）
function Invoke-RedfishCollect {
    $root = Invoke-RedfishResource '/redfish/v1/' 'redfish-serviceroot.json' 'Redfish 服务根'
    if (-not $root.Ok) {
        $script:RedfishReason = ('Redfish 不可用：服务根 /redfish/v1/ ' + $root.Reason)
        Save-Reason 'oob-redfish-error.txt' ('Redfish 采集失败：服务根 /redfish/v1/ 返回 {0}。请核对 BMC 地址、账号口令与 Redfish 是否开启。' -f $root.Reason)
        return
    }
    $script:RedfishOk = $true

    # 1) Systems → 资产信息
    $systemRef = ''
    $systems = Invoke-RedfishResource '/redfish/v1/Systems' 'redfish-systems.json' 'Systems 集合'
    if ($systems.Ok) {
        $members = @(Get-MemberList $systems.Json)
        if ($members.Count -gt 0) { $systemRef = Get-PropText $members[0] '@odata.id' }
    }
    if ($systemRef -eq '') {
        [void]$script:Degraded.Add('取不到 Systems 集合，资产与带外判定项将退 SKIP')
        $script:RedfishReason = 'Systems 集合不可用'
        return
    }

    $system = Invoke-RedfishResource $systemRef 'redfish-system.json' 'System'
    if ($system.Ok) { Set-AssetsFromSystem $system.Json 'redfish-system.json' }
    else { [void]$script:Degraded.Add('System 资源采集失败，资产信息缺失') }

    # 2) Chassis → Thermal / Power
    $chassisRef = ''
    $chassisCol = Invoke-RedfishResource '/redfish/v1/Chassis' 'redfish-chassis.json' 'Chassis 集合'
    if ($chassisCol.Ok) {
        $members = @(Get-MemberList $chassisCol.Json)
        if ($members.Count -gt 0) { $chassisRef = Get-PropText $members[0] '@odata.id' }
    }
    if ($chassisRef -eq '') {
        # 集合取不到时退 System.Links.Chassis，不额外猜路径
        foreach ($link in @(Get-Prop (Get-Prop $system.Json 'Links') 'Chassis')) {
            if ($null -ne $link) { $chassisRef = Get-PropText $link '@odata.id'; break }
        }
    }

    if ($chassisRef -ne '') {
        $chassis = Invoke-RedfishResource $chassisRef 'redfish-chassis-detail.json' 'Chassis'
        $thermalRef = Get-PropText (Get-Prop $chassis.Json 'Thermal') '@odata.id'
        $powerRef = Get-PropText (Get-Prop $chassis.Json 'Power') '@odata.id'
        if ($thermalRef -eq '') { $thermalRef = $chassisRef.TrimEnd('/') + '/Thermal' }
        if ($powerRef -eq '') { $powerRef = $chassisRef.TrimEnd('/') + '/Power' }

        $thermal = Invoke-RedfishResource $thermalRef 'redfish-thermal.json' 'Thermal'
        if ($thermal.Ok) { Set-SensorsFromThermal $thermal.Json 'redfish-thermal.json' }
        else {
            [void]$script:Degraded.Add('Thermal 资源采集失败，传感器判定退 SKIP')
            [void]$script:SensorDegraded.Add('Thermal 资源采集失败（温度/风扇传感器缺失）')
        }

        $power = Invoke-RedfishResource $powerRef 'redfish-power.json' 'Power'
        if ($power.Ok) { Set-SensorsFromPower $power.Json 'redfish-power.json' }
        else {
            [void]$script:Degraded.Add('Power 资源采集失败，PSU 判定退 SKIP')
            [void]$script:SensorDegraded.Add('Power 资源采集失败（电压/PSU 传感器缺失）')
        }
    } else {
        [void]$script:Degraded.Add('取不到 Chassis，Thermal/Power 未采集')
        [void]$script:SensorDegraded.Add('取不到 Chassis（温度/风扇/电压传感器均未采集）')
    }

    # 3) Managers → BMC 固件版本
    $managerRef = ''
    $managers = Invoke-RedfishResource '/redfish/v1/Managers' 'redfish-managers.json' 'Managers 集合'
    if ($managers.Ok) {
        $members = @(Get-MemberList $managers.Json)
        if ($members.Count -gt 0) { $managerRef = Get-PropText $members[0] '@odata.id' }
    }
    if ($managerRef -ne '') {
        $manager = Invoke-RedfishResource $managerRef 'redfish-manager.json' 'Manager'
        if ($manager.Ok) {
            $ver = Get-PropText $manager.Json 'FirmwareVersion'
            if ($ver -ne '') {
                $script:Assets['bmc_version'] = $ver
                $script:Assets['bmc_version_raw'] = 'raw/redfish-manager.json:1'
            }
        }
    }

    # 4) SEL：Systems/{id}/LogServices → 选 SEL → Entries（只取一页，不翻页）
    $logCol = Invoke-RedfishResource ($systemRef.TrimEnd('/') + '/LogServices') 'redfish-logservices.json' 'LogServices 集合'
    $selRef = ''
    if ($logCol.Ok) {
        foreach ($m in @(Get-MemberList $logCol.Json)) {
            $label = (Get-PropText $m 'Name') + ' ' + (Get-PropText $m 'Id')
            if ($label -match '(?i)SEL') { $selRef = Get-PropText $m '@odata.id'; break }
        }
        if ($selRef -eq '') {
            $members = @(Get-MemberList $logCol.Json)
            if ($members.Count -gt 0) { $selRef = Get-PropText $members[0] '@odata.id' }
        }
    }
    if ($selRef -ne '') {
        $entriesPath = $selRef.TrimEnd('/') + '/Entries?$top=200'
        $entries = Invoke-RedfishResource $entriesPath 'redfish-sel-entries.json' 'SEL 条目'
        if ($entries.Ok) { Set-SelFromEntries $entries.Json 'redfish-sel-entries.json' }
        else { [void]$script:Degraded.Add('SEL 条目采集失败，BMC-004 退 SKIP') }
    } else {
        [void]$script:Degraded.Add('取不到 SEL 日志服务，BMC-004 退 SKIP')
    }

    # 5) 固件清单（可选资源：缺失不算降级，只影响固件条数）
    $fwRef = Get-PropText (Get-Prop $root.Json 'UpdateService') '@odata.id'
    if ($fwRef -eq '') { $fwRef = '/redfish/v1/UpdateService' }
    $fw = Invoke-RedfishResource ($fwRef.TrimEnd('/') + '/FirmwareInventory') 'redfish-firmwareinventory.json' '固件清单'
    if ($fw.Ok) {
        $count = Get-Prop $fw.Json 'Members@odata.count'
        if ($null -ne $count) { $script:FirmwareCount = [int]$count }
        else { $script:FirmwareCount = @(Get-MemberList $fw.Json).Count }
        $script:Assets['firmware_raw'] = 'raw/redfish-firmwareinventory.json:1'
    }
}

# ---------------------------------------------------------------------------
# IPMI 回退通道（只读命令；ipmitool 缺失时优雅 SKIP）
# ---------------------------------------------------------------------------

# Resolve-IpmiTool：-IpmiToolPath 优先；否则在 PATH 里找 ipmitool.exe / ipmitool；找不到返回 ''
function Resolve-IpmiTool {
    if ($script:IpmiToolPath -ne '') {
        if (Test-Path -LiteralPath $script:IpmiToolPath -PathType Leaf) { return $script:IpmiToolPath }
        return ''
    }
    foreach ($name in @('ipmitool.exe', 'ipmitool')) {
        $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue
        if ($null -ne $cmd) {
            $p = @($cmd)[0].Source
            if ($p) { return $p }
        }
    }
    return ''
}

# Get-ProcessExitCode <Process> → 进程退出码；取不到返回 $null（**绝不 fail-open 当成功**）
#   PS 5.1 里 Start-Process -PassThru 的 ExitCode 恒为 $null；进程未正常结束/已 Dispose 时读 ExitCode 会抛异常。
#   这两种情况都按"取不到退出码"处理，由调用方判失败并写中文原因。
function Get-ProcessExitCode {
    param($Proc)
    if ($null -eq $Proc) { return $null }
    try {
        $code = $Proc.ExitCode
        if ($null -eq $code) { return $null }
        return [int]$code
    } catch {
        return $null
    }
}

# Invoke-IpmiProcess <参数数组>：带超时执行 ipmitool（超时即杀，不挂死巡检）
function Invoke-IpmiProcess {
    param([string[]]$CommandArgs)

    $exe = $script:IpmiExe
    $all = New-Object System.Collections.Generic.List[string]
    [void]$all.Add('-I'); [void]$all.Add('lanplus')
    [void]$all.Add('-H'); [void]$all.Add($script:IpmiHost)
    [void]$all.Add('-p'); [void]$all.Add([string]$script:IpmiPort)
    if ($script:IpmiUser -ne '') { [void]$all.Add('-U'); [void]$all.Add($script:IpmiUser) }
    if ($script:PlainPassword -ne '') {
        # 用 -E 从环境变量读口令：不出现在命令行里（进程列表看不到），也不写文件
        [void]$all.Add('-E')
    }
    [void]$all.Add('-N'); [void]$all.Add('1')
    [void]$all.Add('-R'); [void]$all.Add('1')
    foreach ($a in $CommandArgs) { [void]$all.Add($a) }

    $quoted = @()
    foreach ($a in $all) {
        if ($a -match '\s') { $quoted += ('"' + $a + '"') } else { $quoted += $a }
    }
    $argLine = ($quoted -join ' ')

    $oldPass = $env:IPMI_PASSWORD
    $proc = $null
    $outTask = $null
    $errTask = $null
    try {
        if ($script:PlainPassword -ne '') { $env:IPMI_PASSWORD = $script:PlainPassword }
        # 必须用 ProcessStartInfo 而不是 Start-Process：PS 5.1 里 Start-Process -PassThru 的
        # ExitCode 取不到（恒为 $null），会让 `$proc.ExitCode -ne 0` 永远成立 → 每次 IPMI 都假失败。
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $exe
        $psi.Arguments = $argLine
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()
        # 先异步读走管道，再等退出：ipmitool sensor list 输出远大于管道缓冲，先 WaitForExit 会死锁
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $ms = [int]([Math]::Max(1, $script:TimeoutSec) * 1000)
        if (-not $proc.WaitForExit($ms)) {
            try { & taskkill.exe /PID $proc.Id /T /F 2>$null | Out-Null } catch { }
            try { $proc.Kill() } catch { }
            return [pscustomobject]@{ Ok = $false; Text = ''; Reason = ('ipmitool 超时（超过 {0} 秒）' -f $script:TimeoutSec) }
        }
        [void]$proc.WaitForExit()
        $outText = [string]$outTask.Result
        $errText = [string]$errTask.Result
        $code = Get-ProcessExitCode $proc
        if ($null -eq $code) {
            # 取不到退出码 = 无法证明命令成功 → 按失败处理（fail-closed），原因写中文
            $reason = 'ipmitool 退出码取不到（进程未正常结束），无法确认采集成功，按失败处理'
            if ($errText.Trim() -ne '') { $reason = $reason + '：' + $errText.Trim() }
            return [pscustomobject]@{ Ok = $false; Text = ($outText + $errText); Reason = $reason }
        }
        if ([int]$code -ne 0) {
            $reason = ('ipmitool 退出码 {0}' -f $code)
            if ($errText.Trim() -ne '') { $reason = $reason + '：' + $errText.Trim() }
            return [pscustomobject]@{ Ok = $false; Text = ($outText + $errText); Reason = $reason }
        }
        return [pscustomobject]@{ Ok = $true; Text = $outText; Reason = '' }
    } catch {
        return [pscustomobject]@{ Ok = $false; Text = ''; Reason = ('ipmitool 启动失败：' + $_.Exception.Message) }
    } finally {
        if ($null -ne $proc) { try { $proc.Dispose() } catch { } }
        if ($null -eq $oldPass) { Remove-Item Env:IPMI_PASSWORD -ErrorAction SilentlyContinue } else { $env:IPMI_PASSWORD = $oldPass }
    }
}

# Invoke-IpmiCommand <资源名> <夹具名> <raw 文件> <命令参数...>：1 个请求，受硬上限约束
function Invoke-IpmiCommand {
    param([string]$Resource, [string]$MockName, [string]$RawName, [string[]]$CommandArgs)

    if ($script:Requests -ge $script:MaxRequests) {
        if (-not $script:Capped) {
            $script:Capped = $true
            [void]$script:Degraded.Add(('请求数达到硬上限 {0}，后续资源未采集' -f $script:MaxRequests))
            Save-Reason 'oob-capped.txt' ('已达请求硬上限（单次运行最多 {0} 个请求），停止后续 IPMI 命令；未执行：{1}' -f $script:MaxRequests, $Resource)
        }
        return [pscustomobject]@{ Ok = $false; Text = ''; Reason = '已达请求上限' }
    }

    $script:Requests++

    if ($script:UseMock) {
        $file = Join-Path (Join-Path $script:MockRoot 'ipmi') ($MockName + '.txt')
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            Add-RequestLog $Resource '夹具缺该命令输出' 'oob-ipmi'
            return [pscustomobject]@{ Ok = $false; Text = ''; Reason = '夹具缺该命令输出' }
        }
        $text = Read-FileText $file
        Add-RequestLog $Resource '200' 'oob-ipmi'
        [void](Save-Raw $RawName $text)
        return [pscustomobject]@{ Ok = $true; Text = $text; Reason = '' }
    }

    $res = Invoke-IpmiProcess $CommandArgs
    Add-RequestLog $Resource $res.Reason 'oob-ipmi'
    if (-not $res.Ok) {
        if ($res.Text -ne '') { [void](Save-Raw $RawName $res.Text) }
        return [pscustomobject]@{ Ok = $false; Text = $res.Text; Reason = $res.Reason }
    }
    [void](Save-Raw $RawName $res.Text)
    return [pscustomobject]@{ Ok = $true; Text = $res.Text; Reason = '' }
}

# Add-IpmiSensor <名称> <ipmitool 状态码> <raw 文件> <明细> [行号]：状态码本身已是 ok/nc/cr/... 口径
function Add-IpmiSensor {
    param([string]$Name, [string]$Status, [string]$RawFile, [string]$Detail, [int]$Line = 0)
    $key = ConvertTo-SafeKey $Name
    if ($key -eq '') { return }
    foreach ($s in $script:Sensors) {
        if ($s.Key -ceq $key) { return }
    }
    if ($Line -lt 1) { $Line = Find-RawLine $RawFile $Name }
    [void]$script:Sensors.Add([pscustomobject]@{
        Key = $key; Status = $Status; Detail = $Detail; Evidence = (New-Evidence $RawFile $Line)
    })
}

# Invoke-IpmiCollect：mc info 探活 → fru print / sel elist / sensor list / sdr type（各 1 次）
function Invoke-IpmiCollect {
    if (-not $script:UseMock) {
        $exe = Resolve-IpmiTool
        if ($exe -eq '') {
            $script:IpmiReason = '找不到 ipmitool'
            Save-Reason 'oob-ipmitool-missing.txt' ('本机没有可用的 ipmitool（或 -IpmiToolPath 指向的路径不存在）：IPMI 带外通道未采集。装上 ipmitool 后重跑，或改用 Redfish（-Protocol Redfish）。原因：ipmitool 不在 PATH 中。')
            Write-Warn2 '找不到 ipmitool → IPMI 带外通道跳过（SKIP，不是 FAIL）'
            return
        }
        $script:IpmiExe = $exe
    }

    $mc = Invoke-IpmiCommand 'mc info' 'mc-info' 'ipmi-mc-info.txt' @('mc', 'info')
    if (-not $mc.Ok) {
        $script:IpmiReason = ('mc info 失败：' + $mc.Reason)
        Save-Reason 'oob-ipmi-unreachable.txt' ('IPMI 探活失败：{0}；bmc.available=no，后续 SEL/传感器/PSU 请求全部放弃。' -f $mc.Reason)
        Write-Warn2 ('ipmitool mc info 失败（{0}）→ IPMI 通道不可用' -f $mc.Reason)
        return
    }

    $script:IpmiOk = $true
    $script:Source = 'oob-ipmi'

    $ver = ''
    $m = [regex]::Match($mc.Text, '(?im)^\s*Firmware Revision\s*:\s*(.+?)\s*$')
    if ($m.Success) {
        $ver = $m.Groups[1].Value.Trim()
        $script:Assets['bmc_version'] = $ver
        $script:Assets['bmc_version_raw'] = 'raw/ipmi-mc-info.txt:1'
    }

    $fru = Invoke-IpmiCommand 'fru print' 'fru-print' 'ipmi-fru-print.txt' @('fru', 'print')
    if ($fru.Ok) {
        $mm = [regex]::Match($fru.Text, '(?im)^\s*Product Name\s*:\s*(.+?)\s*$')
        if ($mm.Success) {
            $script:Assets['model'] = $mm.Groups[1].Value.Trim()
            $script:Assets['raw'] = 'raw/ipmi-fru-print.txt:1'
        }
        $ms = [regex]::Match($fru.Text, '(?im)^\s*Product Serial\s*:\s*(.+?)\s*$')
        if ($ms.Success) { $script:Assets['serial'] = $ms.Groups[1].Value.Trim() }
    } else {
        [void]$script:Degraded.Add('fru print 失败，资产信息缺失')
    }

    $sel = Invoke-IpmiCommand 'sel elist' 'sel-elist' 'ipmi-sel-elist.txt' @('sel', 'elist')
    if ($sel.Ok) {
        $total = 0
        $critical = 0
        $deasserted = 0
        $critLine = 0
        $lineNo = 0
        foreach ($line in ($sel.Text -split "`n")) {
            $lineNo++
            if ($line.IndexOf('|') -lt 0) { continue }
            $total++
            if ($line -match '(?i)non-?critical') { continue }
            if ($line -notmatch '(?i)(?<![A-Za-z0-9_-])critical') { continue }
            # Deasserted（告警消除）不是正在发生的 Critical，单记一条数
            if ($line -match '(?i)deassert|cleared|resolved') { $deasserted++; continue }
            $critical++
            if ($critLine -eq 0) { $critLine = $lineNo }
        }
        $script:SelCount = $critical
        $script:SelTotal = $total
        $script:SelDeasserted = $deasserted
        $script:SelEvidence = New-Evidence 'ipmi-sel-elist.txt' $critLine
    } else {
        [void]$script:Degraded.Add('sel elist 失败，BMC-004 退 SKIP')
    }

    $sensors = Invoke-IpmiCommand 'sensor list' 'sensor-list' 'ipmi-sensor-list.txt' @('sensor', 'list')
    if ($sensors.Ok) {
        $lineNo = 0
        $parsed = 0
        foreach ($line in ($sensors.Text -split "`n")) {
            $lineNo++
            $cols = $line -split '\|'
            if ($cols.Count -lt 4) { continue }
            $name = $cols[0].Trim()
            $status = $cols[3].Trim()
            if ($name -eq '') { continue }
            if ($status -notmatch '^(ok|nc|cr|nr|lnr|lcr|lnc|unc|ucr|unr)$') { continue }
            $before = $script:Sensors.Count
            Add-IpmiSensor $name $status 'ipmi-sensor-list.txt' ('{0} = {1}' -f $name, $status) $lineNo
            if ($script:Sensors.Count -gt $before) { $parsed++ }
        }
        if ($parsed -eq 0) {
            [void]$script:SensorDegraded.Add('sensor list 没有可判定的状态行（全是 na/ns 或离散值）')
            Save-Reason 'ipmi-sensors-skip.txt' 'sensor list 没有可判定的状态行（全是 na/ns 或离散值）→ 未写 bmc.sensor.*，BMC-002 退 SKIP'
        }
    } else {
        [void]$script:Degraded.Add('sensor list 失败，传感器判定退 SKIP')
        [void]$script:SensorDegraded.Add('sensor list 失败（传感器状态未采到）')
    }

    $psu = Invoke-IpmiCommand 'sdr type Power Supply' 'sdr-psu' 'ipmi-sdr-psu.txt' @('sdr', 'type', 'Power Supply')
    if ($psu.Ok) {
        $count = 0
        $bad = 0
        $badLine = 0
        $firstLine = 0
        $lineNo = 0
        foreach ($line in ($psu.Text -split "`n")) {
            $lineNo++
            $cols = $line -split '\|'
            if ($cols.Count -lt 3) { continue }
            $name = $cols[0].Trim()
            $status = $cols[2].Trim()
            if ($name -eq '') { continue }
            if ($status -notmatch '^(ok|nc|cr|nr|lnr|lcr|lnc|unc|ucr|unr)$') { continue }
            $count++
            if ($firstLine -eq 0) { $firstLine = $lineNo }
            if ($status -ne 'ok') {
                $bad++
                if ($badLine -eq 0) { $badLine = $lineNo }
            }
        }
        if ($count -eq 0) {
            [void]$script:Degraded.Add('SDR 里没有 Power Supply 行，PSU 判定退 SKIP')
        } elseif ($count -lt 2) {
            # 单 PSU 没有冗余可比：判 ok 等于说"冗余正常"（假绿）
            $script:PsuCount = $count
            $script:PsuRedundancy = 'unknown'
            $script:Assets['psu_bad_line'] = $firstLine
            Save-Reason 'oob-psu-single.txt' ('仅 1 个 PSU（SDR 只有 1 行 Power Supply），无可比冗余 → bmc.psu.redundancy=unknown（BMC-003 退 SKIP，不当成冗余正常）')
        } else {
            $script:PsuCount = $count
            $script:Assets['psu_bad_line'] = $badLine
            if ($bad -gt 0) { $script:PsuRedundancy = 'degraded' } else { $script:PsuRedundancy = 'ok' }
        }
    } else {
        [void]$script:Degraded.Add('sdr type "Power Supply" 失败，PSU 判定退 SKIP')
    }
}

# ---------------------------------------------------------------------------
# 判定（仅带外：BMC-002..BMC-006；BMC-001 只属带内，见 rules/60-software.rules）
# ---------------------------------------------------------------------------

# New-TsvLine <key> <value> <source> <evidence> <excerpt>：5 列 TSV，字段内制表/换行压成空格
function New-TsvLine {
    param([string]$Key, [string]$Value, [string]$Source, [string]$Evidence, [string]$Excerpt)
    $fields = @(
        (ConvertTo-SingleLine $Key),
        (ConvertTo-SingleLine $Value),
        (ConvertTo-SingleLine $Source),
        (ConvertTo-SingleLine $Evidence),
        (ConvertTo-SingleLine $Excerpt)
    )
    return ($fields -join "`t")
}

# Test-PlaceholderValue <值>：占位资产（空/全 0/To be filled by O.E.M./Default string…），与 lib/detect.sh 同口径
function Test-PlaceholderValue {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $true }
    $v = $Value.Trim()
    $digits = $v -replace '-', ''
    if ($digits -match '^[0]+$') { return $true }
    $lower = $v.ToLowerInvariant()
    foreach ($p in @('default string', 'not specified', 'none', 'not applicable', 'system serial number', 'to be filled by o.e.m')) {
        if ($lower.Contains($p)) { return $true }
    }
    return $false
}

function New-Finding {
    param(
        [string]$Id, [string]$Status, [string]$Severity, [string]$Title,
        [string]$Actual, [string]$Expected, [string]$Evidence,
        [string]$Impact, [string]$Hint, [string]$Runbook, [string]$Source
    )
    [void]$script:Findings.Add([pscustomobject]@{
        Id = $Id; Status = $Status; Severity = $Severity; Title = $Title
        Actual = $Actual; Expected = $Expected; Evidence = $Evidence
        Impact = $Impact; Hint = $Hint; Runbook = $Runbook; Source = $Source
    })
}

# Publish-Verdicts：按 facts 五态判定（缺数据一律 SKIP 并写原因，绝不假 PASS）
function Publish-Verdicts {
    $src = $script:Source
    $available = ($script:RedfishOk -or $script:IpmiOk)
    $runbookBase = 'docs/runbook/'

    # 判定 id 与 rules/60-software.rules 一一对应（同一现象两端同 id、同 status/severity）
    $selEvidence = 'raw/redfish-sel-entries.json:1'
    $psuEvidence = 'raw/redfish-power.json:1'
    if ($src -eq 'oob-ipmi') {
        $selEvidence = 'raw/ipmi-sel-elist.txt:1'
        $psuEvidence = 'raw/ipmi-sdr-psu.txt:1'
    }
    if ($script:SelEvidence -ne '') { $selEvidence = $script:SelEvidence }
    if ($null -ne $script:PsuCount -and $script:Assets['psu_bad_line']) {
        $psuLine = [int]$script:Assets['psu_bad_line']
        if ($psuLine -lt 1) { $psuLine = 1 }
        if ($src -eq 'oob-ipmi') { $psuEvidence = New-Evidence 'ipmi-sdr-psu.txt' $psuLine }
        else { $psuEvidence = New-Evidence 'redfish-power.json' $psuLine }
    }

    # BMC-004 SEL Critical（与带内同一 id：rules BMC-004 = FAIL/P0）
    if ($script:SelPaged) {
        New-Finding 'BMC-004' 'SKIP' 'P0' 'BMC SEL Critical 事件未判定（分页未全量）' `
            'SEL 分页，仅取首页，Critical 未全量判定' '期望：0 条 Critical' `
            'raw/redfish-sel-paged.txt:1' 'SEL 明细不完整，不能据此判定"无 Critical"' `
            '在 BMC Web 导出完整 SEL，或确认 Redfish 支持一次返回全部条目后重采' `
            ($runbookBase + 'BMC-004.md') $src
    } elseif ($null -ne $script:SelCount) {
        $deassertedNote = ''
        if ($null -ne $script:SelDeasserted -and [int]$script:SelDeasserted -gt 0) {
            $deassertedNote = ('（另有 Deasserted（告警已消除）{0} 条未计入）' -f $script:SelDeasserted)
        }
        if ($script:SelCount -gt 0) {
            New-Finding 'BMC-004' 'FAIL' 'P0' 'BMC SEL 存在 Critical 事件' `
                ('SEL 条目 {0} 条，其中 Critical {1} 条{2}' -f $script:SelTotal, $script:SelCount, $deassertedNote) `
                '期望：0 条 Critical' $selEvidence `
                'Critical 事件可能对应硬件故障（供电/温度/内存），需要现场核实' `
                '在 BMC Web 导出 SEL 明细，按时间点核对；结合本文档的 RAS/温度判定交叉验证' `
                ($runbookBase + 'BMC-004.md') $src
        } else {
            New-Finding 'BMC-004' 'PASS' 'P0' 'BMC SEL 无 Critical 事件' `
                ('SEL 条目 {0} 条，Critical 0 条{1}' -f $script:SelTotal, $deassertedNote) `
                '期望：0 条 Critical' $selEvidence `
                '无带外告警事件' '无需处理' ($runbookBase + 'BMC-004.md') $src
        }
    } else {
        $reason = '未采到 SEL 明细（Redfish LogServices/Entries 或 ipmitool sel elist 失败）'
        New-Finding 'BMC-004' 'SKIP' 'P0' 'BMC SEL Critical 事件未判定' $reason '期望：0 条 Critical' `
            'raw/oob-requests.log:1' 'SEL 未知，不能排除带外告警' '检查 BMC 是否开放 SEL/LogServices 权限后重采' `
            ($runbookBase + 'BMC-004.md') $src
    }

    # BMC-002 传感器非 ok（与带内同一 id：rules BMC-002 = WARN/P2）
    $bad = @($script:Sensors | Where-Object { $_.Status -ne 'ok' })
    if ($bad.Count -gt 0) {
        $detail = (($bad | ForEach-Object { $_.Key + '=' + $_.Status }) -join '，')
        New-Finding 'BMC-002' 'WARN' 'P2' 'BMC 传感器存在非 ok 状态' `
            ('异常传感器 {0} 个：{1}' -f $bad.Count, $detail) '期望：全部传感器 ok' $bad[0].Evidence `
            '传感器告警通常先于硬件失效出现，需要现场确认散热/供电/部件在位' `
            '在 BMC Web 查看该传感器读数与阈值；清理风道/更换故障风扇或 PSU 后复查' `
            ($runbookBase + 'BMC-002.md') $src
    } elseif ($script:Sensors.Count -gt 0 -and $script:SensorDegraded.Count -gt 0) {
        # 有来源没采到：能判定的都 ok 也不能说"传感器全部正常"
        New-Finding 'BMC-002' 'WARN' 'P2' 'BMC 传感器来源降级' `
            ('可判定传感器 {0} 个全部 ok，但来源降级：{1}' -f $script:Sensors.Count, ($script:SensorDegraded -join '；')) `
            '期望：全部传感器 ok' 'raw/oob-requests.log:1' `
            '未采到的传感器可能有告警，不能据此判定散热/供电正常' `
            '检查 BMC 是否暴露 Thermal/Power 资源（或 sensor list 是否被限制）后重采' `
            ($runbookBase + 'BMC-002.md') $src
    } elseif ($script:Sensors.Count -gt 0) {
        New-Finding 'BMC-002' 'PASS' 'P2' 'BMC 传感器全部 ok' `
            ('共 {0} 个可判定传感器，全部 ok' -f $script:Sensors.Count) '期望：全部传感器 ok' `
            'raw/oob-requests.log:1' '无传感器告警' '无需处理' ($runbookBase + 'BMC-002.md') $src
    } else {
        New-Finding 'BMC-002' 'SKIP' 'P2' 'BMC 传感器状态未判定' `
            '未采到可判定的传感器状态（Thermal/Power 或 sensor list 失败，或全是 na/离散值）' `
            '期望：全部传感器 ok' 'raw/oob-requests.log:1' '传感器未知，不能排除散热/供电异常' `
            '检查 BMC 是否暴露 Thermal/Power 资源后重采' ($runbookBase + 'BMC-002.md') $src
    }

    # BMC-003 PSU 冗余（与带内同一 id：rules BMC-003 = WARN/P1）
    if ($script:PsuRedundancy -eq 'degraded') {
        $badName = $script:Assets['psu_bad']
        $actual = 'PSU 冗余丢失'
        if ($badName) { $actual = ('PSU 冗余丢失（首个异常：{0}）' -f $badName) }
        New-Finding 'BMC-003' 'WARN' 'P1' 'PSU 冗余丢失' $actual '期望：全部 PSU 状态 ok（冗余完整）' $psuEvidence `
            '单路供电故障会导致整机掉电风险' '检查 PSU 指示灯/电源线/PDU；确认两个 PSU 都接在独立回路' `
            ($runbookBase + 'BMC-003.md') $src
    } elseif ($script:PsuRedundancy -eq 'ok') {
        New-Finding 'BMC-003' 'PASS' 'P1' 'PSU 冗余正常' `
            ('{0} 个 PSU 全部 ok' -f $script:PsuCount) '期望：全部 PSU 状态 ok（冗余完整）' $psuEvidence `
            '供电冗余完整' '无需处理' ($runbookBase + 'BMC-003.md') $src
    } elseif ($script:PsuRedundancy -eq 'unknown') {
        # 只有 1 个 PSU：不存在"冗余"这回事，绝不能判"冗余正常"
        New-Finding 'BMC-003' 'SKIP' 'P1' 'PSU 冗余未判定（单 PSU）' `
            ('仅 1 个 PSU，无可比冗余（PSU 数={0}）' -f $script:PsuCount) '期望：全部 PSU 状态 ok（冗余完整）' `
            'raw/oob-psu-single.txt:1' '供电冗余未知（单 PSU 机型可能本就无冗余）' `
            '确认机型是否配双 PSU；若配双 PSU 但只识别到 1 个，检查 PSU 在位与 FRU' `
            ($runbookBase + 'BMC-003.md') $src
    } else {
        New-Finding 'BMC-003' 'SKIP' 'P1' 'PSU 冗余未判定' `
            '未采到 PSU 状态（Power.PowerSupplies 缺失、状态不全或 SDR 无 Power Supply 行）' `
            '期望：全部 PSU 状态 ok（冗余完整）' 'raw/oob-requests.log:1' '供电冗余未知' `
            '确认 BMC 是否暴露 PSU 状态后重采' ($runbookBase + 'BMC-003.md') $src
    }

    # BMC-006 资产缺失/占位（带外为主；rules/60-software.rules 里只是 SKIP 兜底行）
    $model = [string]$script:Assets['model']
    $serial = [string]$script:Assets['serial']
    $hasAssetKey = ($script:Assets.ContainsKey('model') -or $script:Assets.ContainsKey('serial'))
    $badFields = New-Object System.Collections.Generic.List[string]
    if (Test-PlaceholderValue $model) {
        if ($model -eq '') { [void]$badFields.Add('型号=空') } else { [void]$badFields.Add('型号=' + $model) }
    }
    if (Test-PlaceholderValue $serial) {
        if ($serial -eq '') { [void]$badFields.Add('序列号=空') } else { [void]$badFields.Add('序列号=' + $serial) }
    }
    $assetEvidence = 'raw/oob-requests.log:1'
    if ($script:Assets['raw']) { $assetEvidence = [string]$script:Assets['raw'] }
    $script:AssetProblem = ($badFields -join '，')
    if (-not $available -or -not $hasAssetKey) {
        # 完全采不到（BMC 不可达 / 资源没采到）→ SKIP，不能把"没查到"报成"资产缺失"
        New-Finding 'BMC-006' 'SKIP' 'P2' 'BMC 资产信息未采到' `
            '未取到型号/序列号（BMC 不可达，或 System 资源 / fru print 失败）' '期望：型号与序列号均为真实值' `
            'raw/oob-requests.log:1' '资产信息未知' '确认 BMC 可达性与 Redfish 权限后重采' `
            ($runbookBase + 'BMC-006.md') $src
    } elseif ($badFields.Count -gt 0) {
        New-Finding 'BMC-006' 'WARN' 'P2' 'BMC 资产信息缺失或为占位值' `
            ('资产字段异常：' + ($badFields -join '，')) '期望：型号与序列号均为真实值' $assetEvidence `
            '资产信息缺失会影响报修与资产核对，也可能说明 BMC FRU 未烧录' `
            '在 BMC Web 复核 FRU/Inventory；必要时补录资产信息（不改硬件）' `
            ($runbookBase + 'BMC-006.md') $src
    } else {
        New-Finding 'BMC-006' 'PASS' 'P2' 'BMC 资产信息完整' `
            ('型号={0}，序列号={1}' -f $model, $serial) '期望：型号与序列号均为真实值' $assetEvidence `
            '资产可用于报修与基线比对' '无需处理' ($runbookBase + 'BMC-006.md') $src
    }

    # BMC-005 采集降级
    if (-not $available) {
        $reason = 'BMC 不可达或不可用（Redfish/IPMI 均失败），未采到任何带外数据'
        New-Finding 'BMC-005' 'SKIP' 'P2' '带外采集未完成' $reason '期望：Redfish/IPMI 至少一路采集成功' `
            'raw/oob-unreachable.txt:1' '本次没有任何带外证据，报告不代表"BMC 正常"' `
            '核对 BMC 地址/网络可达性/账号口令；确认 BMC 已开启 Redfish 或允许 IPMI over LAN' `
            ($runbookBase + 'BMC-005.md') $src
    } elseif ($script:Degraded.Count -gt 0 -or $script:Capped) {
        New-Finding 'BMC-005' 'WARN' 'P2' '带外采集存在降级' `
            ('降级原因：' + ($script:Degraded -join '；')) '期望：全部资源一次采全（请求数 ≤ {0}）' `
            'raw/oob-requests.log:1' '部分带外判定退化为 SKIP，结论不完整' `
            '重跑一次；若仍降级，检查 BMC 固件是否支持对应 Redfish 资源' `
            ($runbookBase + 'BMC-005.md') $src
    } else {
        New-Finding 'BMC-005' 'PASS' 'P2' '带外采集完整' `
            ('{0} 个请求完成，资源齐全' -f $script:Requests) ('期望：全部资源一次采全（请求数 ≤ {0}）' -f $script:MaxRequests) `
            'raw/oob-requests.log:1' '带外证据完整' '无需处理' ($runbookBase + 'BMC-005.md') $src
    }
}

# Save-AllOutputs：写 facts/bmc.tsv、env.tsv、findings.tsv（UTF-8 无 BOM，LF 分行）
function Save-AllOutputs {
    $available = ($script:RedfishOk -or $script:IpmiOk)
    $logEvidence = 'raw/oob-requests.log:1'

    $factLines = New-Object System.Collections.Generic.List[string]
    $availValue = 'no'
    $availEvidence = 'raw/oob-unreachable.txt:1'
    if ($available) {
        $availValue = 'yes'
        $availEvidence = $logEvidence
    }
    [void]$factLines.Add((New-TsvLine 'bmc.available' $availValue $script:Source $availEvidence ''))
    [void]$factLines.Add((New-TsvLine 'bmc.requests.count' ([string]$script:Requests) $script:Source $logEvidence ''))

    if ($available) {
        [void]$factLines.Add((New-TsvLine 'bmc.protocol' $script:Source $script:Source $logEvidence ''))
        if ($script:Assets['model']) {
            [void]$factLines.Add((New-TsvLine 'bmc.asset.model' ([string]$script:Assets['model']) $script:Source ([string]$script:Assets['raw']) ''))
        }
        if ($script:Assets['serial']) {
            [void]$factLines.Add((New-TsvLine 'bmc.asset.serial' ([string]$script:Assets['serial']) $script:Source ([string]$script:Assets['raw']) ''))
        }
        if ($script:AssetProblem -ne '') {
            # 结论 key：rules/60-software.rules 的 BMC-006 用它触发（带内不产该 key，恒 SKIP）
            [void]$factLines.Add((New-TsvLine 'bmc.asset.problem' $script:AssetProblem $script:Source ([string]$script:Assets['raw']) '资产字段异常（型号/序列号为空或占位值）'))
        }
        if ($null -ne $script:SelCount) {
            $selRaw = 'raw/redfish-sel-entries.json:1'
            if ($script:Source -eq 'oob-ipmi') { $selRaw = 'raw/ipmi-sel-elist.txt:1' }
            if ($script:SelEvidence -ne '') { $selRaw = $script:SelEvidence }
            [void]$factLines.Add((New-TsvLine 'bmc.sel.critical.count' ([string]$script:SelCount) $script:Source $selRaw ('SEL 条目 {0} 条，Critical {1} 条' -f $script:SelTotal, $script:SelCount)))
            if ($null -ne $script:SelDeasserted) {
                [void]$factLines.Add((New-TsvLine 'bmc.sel.deasserted.count' ([string]$script:SelDeasserted) $script:Source $selRaw ('Deasserted（告警已消除）{0} 条，不计入 Critical' -f $script:SelDeasserted)))
            }
        }
        foreach ($s in $script:Sensors) {
            [void]$factLines.Add((New-TsvLine ('bmc.sensor.{0}.status' -f $s.Key) $s.Status $script:Source $s.Evidence $s.Detail))
        }
        if ($null -ne $script:PsuCount) {
            $psuRaw = 'raw/redfish-power.json:1'
            if ($script:Source -eq 'oob-ipmi') { $psuRaw = 'raw/ipmi-sdr-psu.txt:1' }
            if ($script:Assets['psu_bad_line']) {
                $pl = [int]$script:Assets['psu_bad_line']
                if ($pl -lt 1) { $pl = 1 }
                if ($script:Source -eq 'oob-ipmi') { $psuRaw = New-Evidence 'ipmi-sdr-psu.txt' $pl }
                else { $psuRaw = New-Evidence 'redfish-power.json' $pl }
            }
            [void]$factLines.Add((New-TsvLine 'bmc.psu.count' ([string]$script:PsuCount) $script:Source $psuRaw ('PSU 传感器 {0} 个' -f $script:PsuCount)))
            if ($script:PsuRedundancy -ne '') {
                if ($script:PsuRedundancy -eq 'unknown') {
                    [void]$factLines.Add((New-TsvLine 'bmc.psu.redundancy' $script:PsuRedundancy $script:Source 'raw/oob-psu-single.txt:1' '仅 1 个 PSU，无可比冗余'))
                } else {
                    [void]$factLines.Add((New-TsvLine 'bmc.psu.redundancy' $script:PsuRedundancy $script:Source $psuRaw ''))
                }
            }
        }
        if ($null -ne $script:FirmwareCount) {
            [void]$factLines.Add((New-TsvLine 'bmc.firmware.count' ([string]$script:FirmwareCount) $script:Source ([string]$script:Assets['firmware_raw']) ''))
        }
    }

    $factsText = ($factLines -join "`n") + "`n"
    Save-Text $script:FactsPath $factsText

    # env.tsv：与 Linux 侧 detect_env 同 key（model/serial/uuid/bmc.version/machine_id/id_quality）
    $envLines = New-Object System.Collections.Generic.List[string]
    if ($available) {
        if ($script:Assets['model']) { [void]$envLines.Add((New-TsvLine 'model' ([string]$script:Assets['model']) $script:Source ([string]$script:Assets['raw']) '')) }
        if ($script:Assets['serial']) { [void]$envLines.Add((New-TsvLine 'serial' ([string]$script:Assets['serial']) $script:Source ([string]$script:Assets['raw']) '')) }
        if ($script:Assets['uuid']) { [void]$envLines.Add((New-TsvLine 'uuid' ([string]$script:Assets['uuid']) $script:Source ([string]$script:Assets['raw']) '')) }
        if ($script:Assets['bmc_version']) {
            [void]$envLines.Add((New-TsvLine 'bmc.version' ([string]$script:Assets['bmc_version']) $script:Source ([string]$script:Assets['bmc_version_raw']) ''))
        }

        $machineId = ''
        $quality = ''
        $midEvidence = $logEvidence
        $serial = [string]$script:Assets['serial']
        $uuid = [string]$script:Assets['uuid']
        if (-not (Test-PlaceholderValue $serial)) {
            $machineId = $serial
            $quality = 'sn'
            if ($script:Assets['raw']) { $midEvidence = [string]$script:Assets['raw'] }
        } elseif (-not (Test-PlaceholderValue $uuid)) {
            $machineId = $uuid
            $quality = 'uuid'
            if ($script:Assets['raw']) { $midEvidence = [string]$script:Assets['raw'] }
        } elseif ($serial -ne '') {
            $machineId = $serial
            $quality = 'placeholder'
            if ($script:Assets['raw']) { $midEvidence = [string]$script:Assets['raw'] }
        } elseif ($uuid -ne '') {
            $machineId = $uuid
            $quality = 'placeholder'
            if ($script:Assets['raw']) { $midEvidence = [string]$script:Assets['raw'] }
        } elseif ($script:IpmiHost -ne '') {
            $machineId = $script:IpmiHost
            $quality = 'placeholder'
        }
        if ($machineId -ne '') {
            [void]$envLines.Add((New-TsvLine 'machine_id' $machineId $script:Source $midEvidence ''))
            [void]$envLines.Add((New-TsvLine 'id_quality' $quality $script:Source $midEvidence ''))
        }
    }
    $envText = ''
    if ($envLines.Count -gt 0) { $envText = ($envLines -join "`n") + "`n" }
    Save-Text $script:EnvPath $envText

    # findings.tsv：11 列（按 id 升序输出，保证同一份数据多次运行字节一致）
    $findingLines = New-Object System.Collections.Generic.List[string]
    foreach ($f in @($script:Findings | Sort-Object -Property Id)) {
        $fields = @(
            (ConvertTo-SingleLine $f.Id), (ConvertTo-SingleLine $f.Status), (ConvertTo-SingleLine $f.Severity),
            (ConvertTo-SingleLine $f.Title), (ConvertTo-SingleLine $f.Actual), (ConvertTo-SingleLine $f.Expected),
            (ConvertTo-SingleLine $f.Evidence), (ConvertTo-SingleLine $f.Impact), (ConvertTo-SingleLine $f.Hint),
            (ConvertTo-SingleLine $f.Runbook), (ConvertTo-SingleLine $f.Source)
        )
        [void]$findingLines.Add(($fields -join "`t"))
    }
    Save-Text $script:FindingsPath (($findingLines -join "`n") + "`n")
}

# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------

$script:IpmiHost = ''
$script:IpmiPort = 623
$script:IpmiUser = ''
$script:IpmiExe = ''
# 注意：-IpmiToolPath 也是 param 变量（同名同域），这里**不能**再赋初值，
# 否则会把用户传进来的路径覆盖成空串 → 现场传了 ipmitool.exe 仍报"找不到 ipmitool"（已踩过的坑）。
$script:AuthHeader = ''

function Exit-WithError {
    param([string]$Message, [int]$Code = 2)
    Write-Host ('[错误] ' + $Message)
    exit $Code
}

# ConvertFrom-SecurePassword <SecureString>：安全字符串转明文（用完由调用方尽快丢弃）
function ConvertFrom-SecurePassword {
    param([System.Security.SecureString]$Secure)
    if ($null -eq $Secure) { return '' }
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

# Resolve-BaseUrl <地址>：裸 IP/主机名补 https://；带 scheme 的基地址原样用（去掉尾部 /redfish 之后的路径）
function Resolve-BaseUrl {
    param([string]$Value)
    $v = $Value.Trim()
    if ($v -match '^https?://') {
        $b = $v.TrimEnd('/')
        $idx = $b.IndexOf('/redfish')
        if ($idx -ge 0) { $b = $b.Substring(0, $idx) }
        return $b
    }
    return ('https://' + $v)
}

# Resolve-IpmiEndpoint <地址>：从地址里拆 IPMI 主机与端口（默认 623；不支持 IPv6 字面量）
function Resolve-IpmiEndpoint {
    param([string]$Value)
    $v = $Value.Trim()
    if ($v -match '^https?://') {
        try {
            $u = [Uri]$v
            $script:IpmiHost = $u.Host
            if ($u.Port -gt 0 -and $u.Port -ne 80 -and $u.Port -ne 443) { $script:IpmiPort = $u.Port }
            return
        } catch {
            $script:IpmiHost = $v
            return
        }
    }
    if ($v -match '^([^:]+):(\d+)$') {
        $script:IpmiHost = $Matches[1]
        $script:IpmiPort = [int]$Matches[2]
        return
    }
    $script:IpmiHost = $v
}

function Invoke-Main {
    # ---- 参数校验 ----
    $proto = ''
    switch ($Protocol.Trim().ToLowerInvariant()) {
        'redfish' { $proto = 'Redfish' }
        'ipmi' { $proto = 'Ipmi' }
        default { Exit-WithError ('非法 -Protocol "{0}"：只允许 Redfish 或 Ipmi' -f $Protocol) 2 }
    }
    if ($Address.Trim() -eq '') {
        Exit-WithError '缺少 BMC 地址：请用 -Host/-Address 指定 BMC 的 IP 或主机名' 2
    }
    if ($MaxRequests -lt 1) {
        Exit-WithError ('-MaxRequests 必须 ≥ 1（设计红线：单次运行最多 40 个请求，当前 {0}）' -f $MaxRequests) 2
    }
    if ($MaxRequests -gt 40) {
        # 设计红线 40：超限不报错（不至于让现场跑不成），但必须钳住并说明
        Write-Warn2 ('-MaxRequests {0} 超过设计红线 40，已按硬上限 40 执行' -f $MaxRequests)
        $MaxRequests = 40
    }
    if ($TimeoutSec -lt 1) {
        Exit-WithError '-TimeoutSec 必须 ≥ 1 秒' 2
    }

    # ---- 输出目录（含空格路径必须能跑通） ----
    $outDir = $Out
    if ([string]::IsNullOrWhiteSpace($outDir)) {
        $outDir = Join-Path (Get-Location).Path 'server-health-out'
    }
    try { $outDir = [IO.Path]::GetFullPath($outDir) } catch { Exit-WithError ('输出目录不合法：' + $Out) 2 }
    $script:PhaseDir = Join-Path $outDir 'phase-oob'
    $script:RawDir = Join-Path $script:PhaseDir 'raw'
    $factsDir = Join-Path $script:PhaseDir 'facts'
    $script:FactsPath = Join-Path $factsDir 'bmc.tsv'
    $script:EnvPath = Join-Path $script:PhaseDir 'env.tsv'
    $script:FindingsPath = Join-Path $script:PhaseDir 'findings.tsv'
    $script:RequestLog = Join-Path $script:RawDir 'oob-requests.log'
    try {
        New-Item -ItemType Directory -Force -Path $script:RawDir | Out-Null
        New-Item -ItemType Directory -Force -Path $factsDir | Out-Null
        $probe = Join-Path $script:PhaseDir ('.sh-write-probe.' + $PID)
        [IO.File]::WriteAllText($probe, 'ok', $script:Utf8NoBom)
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        [IO.File]::WriteAllText($script:RequestLog, '', $script:Utf8NoBom)
    } catch {
        Exit-WithError ('输出目录不可写：{0}（{1}）' -f $script:PhaseDir, $_.Exception.Message) 2
    }

    # ---- 测试夹具（现场不要用） ----
    if (-not [string]::IsNullOrWhiteSpace($MockFixture)) {
        $mockRoot = $MockFixture
        if (-not (Test-Path -LiteralPath $mockRoot -PathType Container)) {
            Exit-WithError ('-MockFixture 目录不存在：' + $MockFixture) 2
        }
        $script:UseMock = $true
        $script:MockRoot = (Resolve-Path -LiteralPath $mockRoot).ProviderPath
    }

    # ---- 凭据：只从参数或环境变量进；不打印、不落盘 ----
    $script:MaxRequests = $MaxRequests
    $script:TimeoutSec = $TimeoutSec
    $script:SkipCert = [bool]$SkipCertCheck
    $script:Protocol = $proto
    $script:IpmiToolPath = $IpmiToolPath

    $user = $User
    if ([string]::IsNullOrWhiteSpace($user)) { $user = [string]$env:SH_BMC_USER }
    $script:IpmiUser = $user.Trim()

    if ($null -ne $Password) {
        $script:PlainPassword = ConvertFrom-SecurePassword $Password
    } elseif (-not [string]::IsNullOrEmpty($env:SH_BMC_PASS)) {
        $script:PlainPassword = [string]$env:SH_BMC_PASS
    } elseif (-not $script:UseMock -and -not [Console]::IsInputRedirected -and $env:SH_BMC_NO_PROMPT -ne '1') {
        # 只在"真的有人在终端前"时才交互读口令：自动化/管道（IsInputRedirected=$true）
        # 或显式 SH_BMC_NO_PROMPT=1 时保持告警，绝不因为等输入把巡检挂死。
        $sec = Read-Host ('请输入 BMC 口令（用户 {0}；输入不回显、不落盘、不打印）' -f $script:IpmiUser) -AsSecureString
        $script:PlainPassword = ConvertFrom-SecurePassword $sec
    }

    if ($script:PlainPassword -eq '') {
        Write-Warn2 '未提供口令（可用 -Password 安全字符串或环境变量 SH_BMC_PASS）；若 BMC 需要认证，本次会因 401 记为不可用'
    }

    $script:BaseUrl = Resolve-BaseUrl $Address
    Resolve-IpmiEndpoint $Address
    if ($script:IpmiUser -ne '' -and $script:PlainPassword -ne '') {
        $pair = $script:IpmiUser + ':' + $script:PlainPassword
        $script:AuthHeader = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair))
    }
    if ($script:Protocol -eq 'Ipmi') { $script:Source = 'oob-ipmi' } else { $script:Source = 'redfish' }

    if (-not $script:UseMock) {
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
        if ($script:SkipCert) {
            try {
                [Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
            } catch {
                Write-Warn2 '无法关闭证书校验（当前 PowerShell 不支持），自签证书会导致连接失败'
            }
        }
    }

    Write-Info ('开始带外采集：协议 {0}，地址 {1}，请求上限 {2}，超时 {3} 秒' -f $script:Protocol, $script:IpmiHost, $script:MaxRequests, $script:TimeoutSec)

    # ---- 采集：Redfish 优先，失败回退 ipmitool ----
    if ($script:Protocol -eq 'Redfish') {
        Invoke-RedfishCollect
        if (-not $script:RedfishOk) {
            Write-Warn2 ('Redfish 不可用（{0}），回退 ipmitool' -f $script:RedfishReason)
            [void]$script:Degraded.Add('Redfish 不可用，带外数据来自 ipmitool 回退')
            Invoke-IpmiCollect
        }
    } else {
        Invoke-IpmiCollect
    }

    # ---- 完全不可达：留中文原因，判定全 SKIP ----
    if (-not ($script:RedfishOk -or $script:IpmiOk)) {
        $reasons = New-Object System.Collections.Generic.List[string]
        if ($script:RedfishReason -ne '') { [void]$reasons.Add($script:RedfishReason) }
        if ($script:IpmiReason -ne '') { [void]$reasons.Add('IPMI 通道：' + $script:IpmiReason) }
        if ($reasons.Count -eq 0) { [void]$reasons.Add('Redfish 与 IPMI 均未取到数据') }
        Save-Reason 'oob-unreachable.txt' ('BMC 不可达或不可用：{0}。bmc.available=no，判定全部 SKIP（不代表"一切正常"）。请核对 BMC 地址、网络连通性、账号口令，以及 BMC 是否开启 Redfish / 允许 IPMI over LAN。' -f ($reasons -join '；'))
        Write-Warn2 'BMC 不可达或不可用 → 本次带外判定全部 SKIP'
    }

    # ---- 判定与产物 ----
    Publish-Verdicts
    Save-AllOutputs

    $counts = @{}
    foreach ($s in @('PASS', 'WARN', 'FAIL', 'INFO', 'SKIP')) { $counts[$s] = 0 }
    foreach ($f in $script:Findings) { $counts[$f.Status] = [int]$counts[$f.Status] + 1 }

    $source = $script:Source
    if (-not ($script:RedfishOk -or $script:IpmiOk)) { $source = '无（不可达）' }
    Write-Info ('带外采集完成：来源 {0}，请求 {1} 个；判定 PASS={2} WARN={3} FAIL={4} SKIP={5}' -f `
        $source, $script:Requests, $counts['PASS'], $counts['WARN'], $counts['FAIL'], $counts['SKIP'])
    Write-Info ('产物目录：{0}' -f $script:PhaseDir)

    $failCount = [int]$counts['FAIL']
    if ($failCount -gt 0) {
        Write-Info ('存在 {0} 项 FAIL，退出码 1' -f $failCount)
        exit 1
    }
    exit 0
}

try {
    Invoke-Main
} catch {
    # 未预期异常一律 exit 2（与"存在 FAIL=1"区分）：不能带着半截数据退出 0，也不能当成"BMC 正常"
    Write-Host ('[错误] 带外采集异常中止（未产出完整判定，绝不能当成"BMC 正常"）：' + $_.Exception.Message)
    exit 2
}
