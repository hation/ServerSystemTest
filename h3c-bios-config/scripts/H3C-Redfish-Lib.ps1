# scripts/H3C-Redfish-Lib.ps1
# HDM Redfish 公共库：连接与 HTTP 请求层（PowerShell 5.1 + curl.exe）
# 加载方式：被脚本 dot-source（. "$PSScriptRoot\H3C-Redfish-Lib.ps1"）
#
# 提供函数：
#   Connect-HDM -Base <string> -User <string> -Pass <string>
#   Invoke-Rf -Method <string> -Path <string> [-Json <string>]
#   Get-Rf -Path <string> / Patch-Rf -Path -Json / Post-Rf -Path [-Json]
#   Get-BiosRegistry / Get-AllowedValues -Name / Test-ValueAllowed -Name -Value / Get-ReferenceAllowed -Name
#   Read-YesNo [-Prompt]
#   Get-Manifest -Path / New-BiosPlan -Manifest -Current -Settings -Allowed
#   Get-AccountList / Disable-PasswordComplexity / Ensure-Account -Username -Password
#
# 约束：HTTP 一律 curl.exe，参数固定 -sk --http1.1 --noproxy *，
#       超时 connect 10 / max 30；响应 >=400 时 throw（含响应体）。

$script:Base = $null
$script:BaseUser = $null
$script:BasePass = $null
$script:Token = $null
$script:AuthMode = $null
$script:BiosRegistryCache = $null
$script:BiosRegistryAttempted = $null

# 内部：执行一次 curl，返回 { Status; Body; Headers }，不 throw。
# Status = -1 表示连接失败（Body 为 curl 错误信息）。
function Invoke-CurlRaw {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = '',
        [string]$BasicCred = ''
    )
    $url = $script:Base + $Path
    $tmpBody = [IO.Path]::GetTempFileName()
    $tmpHdr = [IO.Path]::GetTempFileName()
    $tmpErr = [IO.Path]::GetTempFileName()
    $tmpIn = $null
    try {
        $curlArgs = @('-sk', '--http1.1', '--noproxy', '*',
                      '--connect-timeout', '10', '--max-time', '30',
                      '-X', $Method, '-o', $tmpBody, '-D', $tmpHdr, '-w', '%{http_code}',
                      '--stderr', $tmpErr)
        if ($Json) {
            # JSON 写临时文件用 --data-binary @file 传入，规避 PS5.1 原生参数引号问题
            $tmpIn = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpIn, $Json, (New-Object System.Text.UTF8Encoding($false)))
            $curlArgs += @('-H', 'Content-Type: application/json', '--data-binary', "@$tmpIn")
        }
        if ($script:Token) {
            $curlArgs += @('-H', "X-Auth-Token: $script:Token")
        } elseif ($BasicCred) {
            $curlArgs += @('-H', "Authorization: Basic $BasicCred")
        } elseif ($script:AuthMode -eq 'Basic' -and $script:BaseUser) {
            $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$($script:BaseUser):$($script:BasePass)"))
            $curlArgs += @('-H', "Authorization: Basic $b64")
        }
        $curlArgs += $url
        $statusText = (& curl.exe @curlArgs) 2>$null
        if ($LASTEXITCODE -ne 0) {
            $errMsg = if (Test-Path $tmpErr) { [IO.File]::ReadAllText($tmpErr) } else { "curl 退出码 $LASTEXITCODE" }
            return [pscustomobject]@{ Status = -1; Body = $errMsg.Trim(); Headers = '' }
        }
        $status = [int](([string]($statusText -join '')).Trim())
        $body = if (Test-Path $tmpBody) { [IO.File]::ReadAllText($tmpBody, [Text.Encoding]::UTF8) } else { '' }
        $headers = if (Test-Path $tmpHdr) { [IO.File]::ReadAllText($tmpHdr, [Text.Encoding]::UTF8) } else { '' }
        return [pscustomobject]@{ Status = $status; Body = $body; Headers = $headers }
    } finally {
        Remove-Item -Force $tmpBody, $tmpHdr, $tmpErr -ErrorAction SilentlyContinue
        if ($tmpIn) { Remove-Item -Force $tmpIn -ErrorAction SilentlyContinue }
    }
}

# 连接 HDM：Basic 探测 /redfish/v1/ → 200 即 Basic；401 则走 Session 登录。
# 设置 $script:Base / $script:Token / $script:AuthMode；失败 throw。
function Connect-HDM {
    param(
        [Parameter(Mandatory = $true)][string]$Base,
        [Parameter(Mandatory = $true)][string]$User,
        [Parameter(Mandatory = $true)][string]$Pass
    )
    $script:Base = $Base.TrimEnd('/')
    $script:BaseUser = $User
    $script:BasePass = $Pass
    $script:Token = $null
    $script:AuthMode = $null
    $script:BiosRegistryCache = $null
    $script:BiosRegistryAttempted = $null

    $cred = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${User}:${Pass}"))
    $probe = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/' -BasicCred $cred
    if ($probe.Status -eq -1) {
        throw "HDM 连接失败：$($probe.Body)"
    }
    # 根资源 200 只说明服务可达——部分 HDM（含现场这台）根服务不做鉴权，错误密码也返回 200；
    # 必须再用 Basic 读一个受保护资源验证凭据：
    #   200 → Basic 认证成立；401 → 凭据被拒（密码错误/账号锁定/需 Session），转 Session 登录；
    #   其余状态 → 视为 Basic 不可用，同样转 Session 登录（登录失败时给出明确错误）。
    if ($probe.Status -eq 200) {
        $verify = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1' -BasicCred $cred
        if ($verify.Status -eq 200) {
            $script:AuthMode = 'Basic'
            return
        }
    } elseif ($probe.Status -ne 401) {
        throw "HDM 连接失败：GET /redfish/v1/ 返回 HTTP $($probe.Status)"
    }

    # probe 401（根要求鉴权）或 Basic 验证失败（根开放但资源拒绝 Basic）→ Session 登录
    $loginJson = @{ UserName = $User; Password = $Pass } | ConvertTo-Json -Compress
    $login = Invoke-CurlRaw -Method 'POST' -Path '/redfish/v1/SessionService/Sessions' -Json $loginJson -BasicCred $cred
    if ($login.Status -eq 201) {
        $token = $null
        foreach ($line in ($login.Headers -split "\r?\n")) {
            if ($line -match '^X-Auth-Token:\s*(.+)$') { $token = $Matches[1].Trim(); break }
        }
        if ($token) {
            $script:Token = $token
            $script:AuthMode = 'Session'
            return
        }
        throw "HDM 登录失败：Session 响应缺少 X-Auth-Token（HTTP 201）"
    }
    if ($login.Status -eq 401 -or $login.Status -eq 403) {
        throw "认证失败：账号或密码错误，或账号被锁定/禁用（HTTP $($login.Status)）。请在 HDM Web 确认账号密码；多次输错可能触发锁定，需在 HDM Web 解锁后重试。"
    }
    if ($login.Status -eq -1) {
        throw "HDM 登录失败：无法连接 $($script:Base)（$($login.Body)）"
    }
    throw "HDM 登录失败：Basic 探测/验证未通过，Session 登录 HTTP $($login.Status)。响应：$($login.Body)"
}

# 通用请求：返回解析后对象或 $null；>=400 时 throw（含响应体）。
function Invoke-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = ''
    )
    $resp = Invoke-CurlRaw -Method $Method -Path $Path -Json $Json
    if ($resp.Status -eq -1) {
        throw "无法连接 $($script:Base)$Path：$($resp.Body)"
    }
    if ($resp.Status -ge 400) {
        throw "Redfish 请求失败：$Method $Path -> HTTP $($resp.Status)。响应：$($resp.Body)"
    }
    if ($resp.Status -eq 204) { return $null }
    if ($resp.Body) {
        try { return ($resp.Body | ConvertFrom-Json) } catch { return $resp.Body }
    }
    return $null
}

function Get-Rf {
    param([Parameter(Mandatory = $true)][string]$Path)
    Invoke-Rf -Method 'GET' -Path $Path
}

function Patch-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Json
    )
    Invoke-Rf -Method 'PATCH' -Path $Path -Json $Json
}

function Post-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = ''
    )
    Invoke-Rf -Method 'POST' -Path $Path -Json $Json
}

# BIOS 属性注册表动态发现。
# 策略（现场反馈"网络请求慢"+ 盲发 400：HDM 对未知路径响应慢；且真机注册表本体在
# /redfish/v1/Registries/{id}.json（{id} 只是 MessageRegistryFile 壳），Attributes 为数组格式
# （AttributeName+Value）；此前只探测 {id} 且按对象格式解析 → 永远找不到 → 回退参考表 → 盲发 400）：
#   1) 候选 id：已知可用 id BiosAttributeRegistryH65.5.97 优先（R4930 G5 实测可达），再试
#      /Systems/1/Bios.AttributeRegistry（权威，换型号/BIOS 版本兜底）；
#   2) 每个候选：GET /Registries/{id}（直接返回注册表或 MessageRegistryFile 壳）→ 壳则跟随
#      Location[].Uri 取本体；再 GET /Registries/{id}.json（真机注册表本体 URI）；
#   3) 兜底：枚举 /Registries 集合成员（同样规则，最多 3 个）；RegistryStore/…/en/… 变体不探测。
# 判定注册表支持数组与对象两种 Attributes 结构。全部失败 → 返回 $null（绝不 throw），由调用方回退
# 内置参考表。成功后缓存本次会话；失败也标记本会话不再重试。支持传 -BiosDoc 复用已读到的 Bios 文档。

# 判定响应对象是否为有效 BIOS 注册表并返回本体（支持直接本体 / MessageRegistryFile 壳跟随 Location；
# Attributes 支持数组格式（AttributeName）与对象格式（属性名））；无效返回 $null。
function Resolve-RegistryDoc {
    param($Doc)
    if ($null -eq $Doc) { return $null }
    # 壳：MessageRegistryFile 含 Location[].Uri → 跟随取注册表本体
    if ($null -eq $Doc.RegistryEntries -and $Doc.Location) {
        $loc = @($Doc.Location | Where-Object { $_.Uri } | Select-Object -First 1)
        if ($loc.Count -gt 0) {
            try { $Doc = Get-Rf -Path ([string]$loc[0].Uri) } catch { return $null }
        }
    }
    if ($null -eq $Doc -or $null -eq $Doc.RegistryEntries -or $null -eq $Doc.RegistryEntries.Attributes) {
        return $null
    }
    $attrs = $Doc.RegistryEntries.Attributes
    $names = @()
    if ($attrs -is [System.Array]) {
        $names = @($attrs | ForEach-Object { if ($_.AttributeName) { $_.AttributeName } })
    } else {
        $names = @($attrs.PSObject.Properties.Name)
    }
    if ($names -contains 'IOMMU' -or $names -contains 'BootMode' -or $names -contains 'BootOrder1') {
        return $Doc
    }
    return $null
}

# 对候选 id 尝试取注册表本体：GET /Registries/{id}（直接或壳跟随）→ GET /Registries/{id}.json。
# 命中返回注册表本体；未命中返回 $null。
function Get-RegistryForId {
    param([string]$Id)
    $reg = $null
    try { $reg = Resolve-RegistryDoc (Get-Rf -Path ("/redfish/v1/Registries/{0}" -f $Id)) } catch { $reg = $null }
    if ($null -ne $reg) { return $reg }
    try { $reg = Resolve-RegistryDoc (Get-Rf -Path ("/redfish/v1/Registries/{0}.json" -f $Id)) } catch { $reg = $null }
    return $reg
}

function Get-BiosRegistry {
    param([AllowNull()]$BiosDoc = $null)
    if ($null -ne $script:BiosRegistryCache) { return $script:BiosRegistryCache }
    # 已尝试过且未命中 → 本次会话不再重试（避免对慢 HDM 反复探测），回退内置参考表
    if ($script:BiosRegistryAttempted) { return $null }
    $script:BiosRegistryAttempted = $true
    try {
        # 候选 id（按探测顺序）：已知可用 id 优先，再试 AttributeRegistry 字段值
        $candidates = [System.Collections.Generic.List[string]]::new()
        foreach ($known in @('BiosAttributeRegistryH65.5.97')) {
            if (-not $candidates.Contains($known)) { $candidates.Add($known) }
        }
        $attrId = $null
        if ($null -ne $BiosDoc -and $BiosDoc.AttributeRegistry) { $attrId = [string]$BiosDoc.AttributeRegistry }
        if (-not $attrId) {
            try {
                $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
                if ($null -ne $bios -and $bios.AttributeRegistry) { $attrId = [string]$bios.AttributeRegistry }
            } catch { }
        }
        if ($attrId -and -not $candidates.Contains($attrId)) { $candidates.Add($attrId) }

        foreach ($id in $candidates) {
            $reg = Get-RegistryForId -Id $id
            if ($null -ne $reg) {
                $script:BiosRegistryCache = $reg
                return $reg
            }
        }

        # 兜底：候选都未命中时才枚举集合，最多探测 3 个成员（控制真机慢 404 请求量）
        try {
            $coll = Get-Rf '/redfish/v1/Registries'
            if ($null -ne $coll) {
                $probed = 0
                foreach ($m in @($coll.Members)) {
                    if ($probed -ge 3) { break }
                    $oid = $m.'@odata.id'
                    if (-not $oid) { continue }
                    $id = ([string]$oid -split '/')[-1]
                    if (-not $id -or $candidates.Contains($id)) { continue }
                    $probed++
                    $reg = Get-RegistryForId -Id $id
                    if ($null -ne $reg) {
                        $script:BiosRegistryCache = $reg
                        return $reg
                    }
                }
            }
        } catch { }
        return $null
    } catch {
        # 任何意外失败都不 throw
        return $null
    }
}

# 返回 BIOS 属性允许值：注册表命中返回该属性 Value.ValueName 列表；未知/注册表缺失返回 @()。
# Attributes 兼容数组格式（真机：AttributeName+Value）与对象格式（mock：属性名=Value 列表）。
function Get-AllowedValues {
    param([Parameter(Mandatory = $true)][string]$Name)
    $reg = Get-BiosRegistry
    if ($null -eq $reg -or $null -eq $reg.RegistryEntries -or $null -eq $reg.RegistryEntries.Attributes) {
        return @()
    }
    $attrs = $reg.RegistryEntries.Attributes
    if ($attrs -is [System.Array]) {
        # 真机格式：数组，元素含 AttributeName + Value（[{ValueName}]）
        $item = @($attrs | Where-Object { $null -ne $_.AttributeName -and $_.AttributeName -eq $Name } | Select-Object -First 1)
        if ($item.Count -eq 0 -or $null -eq $item[0].Value) { return @() }
        return @($item[0].Value | ForEach-Object { $_.ValueName } | Where-Object { $null -ne $_ })
    }
    # mock 格式：对象，属性名=字段名，值为 [{ValueName}] 列表
    $prop = $attrs.PSObject.Properties | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
    if ($null -eq $prop) { return @() }
    return @($prop.Value | ForEach-Object { $_.ValueName } | Where-Object { $null -ne $_ })
}

# 内置参考表（H3C 文档核实值）：注册表发现失败时回退用。未知属性返回 @()。
function Get-ReferenceAllowed {
    param([Parameter(Mandatory = $true)][string]$Name)
    if ($Name -like 'BootOrder[1-4]') {
        return @('Hard Disk', 'Network', 'CD/DVD', 'Other Device', 'Disabled')
    }
    if ($Name -like 'XHCI*') {
        return @('Auto', 'Enabled', 'Disabled')
    }
    switch ($Name) {
        'CorePerformanceBoost'   { return @('Auto', 'Disabled') }
        'Memoryinterleaving'     { return @('Auto', 'Socket', 'Die', 'Channel', 'None') }
        'Channelinterleavinghash' { return @('Auto', 'Enabled', 'Disabled') }
        'Memoryinterleavingsize' { return @('Auto', '256 Bytes', '512 Bytes', '1 KB', '2 KB') }
        'DeterminismSlider'      { return @('Auto', 'Power', 'Performance') }
        'TerminalType'           { return @('AUTO', 'VT100', 'ANSI', 'VT-UTF8') }
        'IOMMU'                  { return @('Auto', 'Enabled', 'Disabled') }
        'RDSEEDandRDRANDControl' { return @('Auto', 'Enabled', 'Disabled') }
        default                  { return @() }
    }
}

# 改前校验：值在允许值内（大小写不敏感）→ $true。
# 允许值来源：注册表优先；注册表缺失或属性不在注册表中 → 回退内置参考表；两者皆无 → $false。
function Test-ValueAllowed {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Value
    )
    $allowed = Get-AllowedValues -Name $Name
    if (@($allowed).Count -eq 0) {
        $allowed = Get-ReferenceAllowed -Name $Name
    }
    return (@($allowed) -contains $Value)
}

# 布尔确认：优先读 $env:H3C_AUTO_YES（Y/N），否则 Read-Host 交互输入。
function Read-YesNo {
    param([string]$Prompt = '确认？(Y/N)')
    $auto = $env:H3C_AUTO_YES
    if ($auto) {
        $auto = $auto.Trim()
        if ($auto -eq 'Y') { return $true }
        if ($auto -eq 'N') { return $false }
    }
    $answer = Read-Host -Prompt $Prompt
    return ($answer -match '^(?i:Y|YES)$')
}

# 加载共享清单 bios-targets.json（单一事实源）。
# 返回 manifest 对象 {bios, accounts, account_policy, bmc_network}；
# 文件不存在 / JSON 解析失败 / 缺必需字段 → throw（带清晰消息）。
function Get-Manifest {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "清单文件不存在：$Path"
    }
    $json = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $manifest = $null
    try {
        $manifest = $json | ConvertFrom-Json
    } catch {
        throw "清单 JSON 解析失败：$Path（$($_.Exception.Message)）"
    }
    if ($null -eq $manifest) {
        throw "清单内容为空：$Path"
    }
    foreach ($k in @('bios', 'accounts', 'account_policy', 'bmc_network')) {
        if ($null -eq $manifest.$k) {
            throw "清单 $Path 缺少必需字段 '$k'"
        }
    }
    $bios = @($manifest.bios)
    for ($i = 0; $i -lt $bios.Count; $i++) {
        foreach ($f in @('field', 'target', 'mode')) {
            if ($null -eq $bios[$i].$f) {
                throw "清单 $Path bios[$i] 缺少必需字段 '$f'"
            }
        }
        if ($null -ne $bios[$i].prereq) {
            foreach ($f in @('field', 'target')) {
                if ($null -eq $bios[$i].prereq.$f) {
                    throw "清单 $Path bios[$i].prereq 缺少必需字段 '$f'"
                }
            }
        }
    }
    $accs = @($manifest.accounts)
    for ($i = 0; $i -lt $accs.Count; $i++) {
        foreach ($f in @('username', 'mode')) {
            if ($null -eq $accs[$i].$f) {
                throw "清单 $Path accounts[$i] 缺少必需字段 '$f'"
            }
        }
    }
    return $manifest
}

# 生成变更计划：PSCustomObject[]，每行 {Key,Field,Current,Target,Action,Note,Mode}。
# 判定规则（顺序）：
#   1. 当前值取 $Current.$field（字段不存在时看 $Settings）；
#   2. 字段在 Current 中不存在 → skip-unsupported（若 Settings 中该字段=目标值则 skip-satisfied）；
#   3. prereq：前置字段真实存在且允许值含目标值、且尚未满足 → 先插入一行前置项（Key=prereq-<field>，Action=change）；
#   4. target 合法性：允许值非空且不含 target → 用 fallback（否则 skip-invalid）；允许值空 → 按目标提交（Note 标注）；
#   5. 当前值 = 目标值（大小写不敏感，对比原始 target）→ skip-satisfied；Settings 待生效值=目标值 → skip-satisfied；
#   6. 其余 → change。
# 每行带 Mode（=manifest 的 mode）；mode=confirm 的行在 Note 标注"默认不写入（-IncludeConfirm 时写入）"。
function New-BiosPlan {
    param(
        [Parameter(Mandatory = $true)]$Manifest,
        [Parameter(Mandatory = $true)][AllowNull()]$Current,
        [Parameter(Mandatory = $true)][AllowNull()]$Settings,
        [Parameter(Mandatory = $true)][AllowNull()][hashtable]$Allowed
    )
    $rows = @()
    foreach ($item in @($Manifest.bios)) {
        $field = [string]$item.field
        $mode = if ($null -ne $item.mode) { [string]$item.mode } else { 'change' }
        $origTarget = [string]$item.target
        $target = $origTarget
        $hasInCurrent = ($null -ne $Current -and $Current.PSObject.Properties.Name -contains $field)
        $hasInSettings = ($null -ne $Settings -and $Settings.PSObject.Properties.Name -contains $field)
        $curVal = $null
        if ($hasInCurrent) { $curVal = $Current.$field }
        elseif ($hasInSettings) { $curVal = $Settings.$field }

        $allowedKnown = ($null -ne $Allowed -and $Allowed.ContainsKey($field) -and @($Allowed[$field]).Count -gt 0)
        $allowedList = @()
        if ($allowedKnown) { $allowedList = @($Allowed[$field]) }

        $noteParts = @()

        # rule 2：字段不在 Current → skip-unsupported
        if (-not $hasInCurrent) {
            if ($hasInSettings -and ($Settings.$field -ieq $origTarget)) {
                $rows += [pscustomobject]@{
                    Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                    Action = 'skip-satisfied'; Note = "当前 Attributes 无该字段，待生效值已满足（$($Settings.$field) = $origTarget）"; Mode = $mode
                }
            } else {
                $rows += [pscustomobject]@{
                    Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                    Action = 'skip-unsupported'; Note = "字段 $field 不存在于当前 Attributes，无法判定"; Mode = $mode
                }
            }
            continue
        }

        # rule 3：prereq（仅当前置字段真实存在且允许值含目标值时才生效）
        if ($null -ne $item.prereq) {
            $pf = [string]$item.prereq.field
            $pt = [string]$item.prereq.target
            $pfInCurrent = $Current.PSObject.Properties.Name -contains $pf
            $pfInSettings = ($null -ne $Settings -and $Settings.PSObject.Properties.Name -contains $pf)
            $pfAllowedKnown = ($null -ne $Allowed -and $Allowed.ContainsKey($pf) -and @($Allowed[$pf]).Count -gt 0)
            $pfTargetAllowed = ($pfAllowedKnown -and (@($Allowed[$pf]) -contains $pt))
            $pfCur = $null
            if ($pfInCurrent) { $pfCur = $Current.$pf }
            elseif ($pfInSettings) { $pfCur = $Settings.$pf }
            $pfSatisfied = ($null -ne $pfCur -and $pfCur -ieq $pt) -or ($pfInSettings -and $Settings.$pf -ieq $pt)
            if (($pfInCurrent -or $pfInSettings -or $pfAllowedKnown) -and $pfTargetAllowed -and -not $pfSatisfied) {
                $rows += [pscustomobject]@{
                    Key = "prereq-$pf"; Field = $pf; Current = $pfCur; Target = $pt
                    Action = 'change'; Note = "前置项：$pf 需先置为 $pt"; Mode = $mode
                }
            }
        }

        # rule 4：target 合法性与 fallback
        if ($allowedKnown -and -not ($allowedList -contains $target)) {
            if ($null -ne $item.fallback -and ([string]$item.fallback).Length -gt 0) {
                $target = [string]$item.fallback
                $noteParts += "目标值 $origTarget 不在允许值内，已用 fallback $target"
                if ($item.fallbackNote) { $noteParts += [string]$item.fallbackNote }
            } else {
                $rows += [pscustomobject]@{
                    Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                    Action = 'skip-invalid'
                    Note = "目标值 $origTarget 不合法（不在允许值内：$($allowedList -join ' | ')）；无 fallback，跳过，建议调整清单目标值或配置 fallback"
                    Mode = $mode
                }
                continue
            }
        } elseif (-not $allowedKnown) {
            $noteParts += '允许值未知，按目标提交'
        }

        # rule 5：当前值 = 原始目标 → skip-satisfied；Settings 待生效值 = 目标值 → 不重复提交
        if ($null -ne $curVal -and $curVal -ieq $origTarget) {
            $rows += [pscustomobject]@{
                Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                Action = 'skip-satisfied'; Note = "当前值已满足（$curVal = $origTarget）"; Mode = $mode
            }
            continue
        }
        if ($hasInSettings -and ($Settings.$field -ieq $origTarget)) {
            $rows += [pscustomobject]@{
                Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                Action = 'skip-satisfied'; Note = "待生效值已为目标值（$($Settings.$field) = $origTarget），等待重启生效"; Mode = $mode
            }
            continue
        }

        # rule 6：change
        $rows += [pscustomobject]@{
            Key = $item.key; Field = $field; Current = $curVal; Target = $target
            Action = 'change'; Note = ($noteParts -join '；'); Mode = $mode
        }
    }
    # confirm 标注：confirm 项默认不写入，仅 -IncludeConfirm 时写入（Task 4 据此决定）
    foreach ($r in $rows) {
        if ($r.Mode -eq 'confirm') {
            $suffix = 'confirm 项默认不写入（-IncludeConfirm 时写入）'
            if ($r.Action -eq 'change') { $suffix = 'mode=confirm：' + $suffix }
            if ($r.Note) { $r.Note = $r.Note + '；' + $suffix } else { $r.Note = $suffix }
        }
    }
    return @($rows)
}

# 只读核对判定（设计 4.8）：返回 通过 | 已提交待重启 | 不符合 | 查询失败。
# 规则：Current 为 $null 或空字符串（字段不存在/资源不可读）→ 查询失败；
#       Current -ieq Target → 通过；Pending -ieq Target → 已提交待重启；否则 不符合。
# 注：PS5.1 中 [AllowNull()][string] 绑定 $null 会转为空串，故 $null 与空串一并判定为缺失。
# 需确认 / 不适用 由调用方按业务上下文判定，不在此函数内。
function Get-Verdict {
    param(
        [AllowNull()][string]$Current,
        [AllowNull()][string]$Pending,
        [Parameter(Mandatory = $true)][string]$Target
    )
    if ($null -eq $Current -or ([string]$Current).Length -eq 0) { return '查询失败' }
    if ($Current -ieq $Target) { return '通过' }
    if ($null -ne $Pending -and ([string]$Pending).Length -gt 0 -and $Pending -ieq $Target) { return '已提交待重启' }
    return '不符合'
}

# 账号列表：GET /redfish/v1/AccountService/Accounts 读集合，逐个 GET 成员取 {Id,UserName,RoleId,Enabled}。
function Get-AccountList {
    $coll = Get-Rf '/redfish/v1/AccountService/Accounts'
    if ($null -eq $coll) { return @() }
    $result = @()
    foreach ($m in @($coll.Members)) {
        $oid = $m.'@odata.id'
        if (-not $oid) { continue }
        $acc = Get-Rf ([string]$oid)
        $result += [pscustomobject]@{
            Id       = $acc.Id
            UserName = $acc.UserName
            RoleId   = $acc.RoleId
            Enabled  = $acc.Enabled
        }
    }
    return $result
}

# 关闭密码复杂度校验：按候选端点顺序探测（AccountService 响应内字段 → /AccountService/PasswordPolicy），
# 覆盖不同 HDM 版本的字段命名（Enabled/RequireComplexity/PasswordComplexityCheck/ComplexityEnabled/…
# 及 Oem.Public/Oem.H3C 扩展、嵌套 PasswordPolicy 对象）。
# 找到可写字段即 PATCH 关闭并返回 $true；字段存在但 PATCH 被拒（400/403/405 等）视为该候选不可用，
# 继续尝试下一候选；全部候选均不可用（GET 404 或 PATCH 被拒）返回 $false（手动步骤提示由调用方输出）。
# 探测与写入全程 try/catch 容错，绝不 throw。
function Disable-PasswordComplexity {
    $fieldCandidates = @('Enabled', 'RequireComplexity', 'PasswordComplexityCheck',
                         'ComplexityEnabled', 'EnableComplexity', 'PasswordComplexityEnabled',
                         'PasswordStrengthCheck', 'PasswordPolicyEnabled')

    # 候选 1：AccountService 响应内的复杂度字段
    $as = $null
    try { $as = Get-Rf '/redfish/v1/AccountService' } catch { $as = $null }
    if ($null -ne $as) {
        # 1a. Oem 扩展（Public / H3C / 其他），含 PasswordComplexityCheck / ComplexityEnabled / 内嵌 PasswordPolicy
        if ($null -ne $as.Oem) {
            foreach ($oemNode in @('Public', 'H3C', 'H3c', 'Oem')) {
                $node = $as.Oem.$oemNode
                if ($null -ne $node) {
                    foreach ($f in @('PasswordComplexityCheck', 'ComplexityEnabled', 'EnableComplexity', 'PasswordComplexityEnabled', 'PasswordPolicy')) {
                        if ($node.PSObject.Properties.Name -contains $f) {
                            try {
                                $body = @{ Oem = @{ $oemNode = @{ $f = $false } } }
                                $null = Patch-Rf -Path '/redfish/v1/AccountService' -Json ($body | ConvertTo-Json -Compress -Depth 6)
                                return $true
                            } catch {
                                # PATCH 被拒 → 该候选不可用，继续下一候选
                            }
                        }
                    }
                }
            }
        }
        # 1b. 顶层字段（布尔型复杂度开关）
        foreach ($f in $fieldCandidates) {
            if ($as.PSObject.Properties.Name -contains $f -and ($as.$f -is [bool])) {
                try {
                    $null = Patch-Rf -Path '/redfish/v1/AccountService' -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                    return $true
                } catch {
                    # PATCH 被拒 → 该候选不可用，继续下一候选
                }
            }
        }
        # 1c. 内嵌 PasswordPolicy 对象
        if ($null -ne $as.PasswordPolicy) {
            $pp = $as.PasswordPolicy
            $ppPath = if ($pp.'@odata.id') { [string]$pp.'@odata.id' } else { '/redfish/v1/AccountService/PasswordPolicy' }
            foreach ($f in $fieldCandidates) {
                if ($pp.PSObject.Properties.Name -contains $f -and ($pp.$f -is [bool])) {
                    try {
                        $null = Patch-Rf -Path $ppPath -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                        return $true
                    } catch {
                        # PATCH 被拒 → 该候选不可用，继续下一候选字段
                    }
                }
            }
        }
        # 1d. 嵌套 PATCH：{PasswordPolicy:{Enabled:false}}（部分实现只认嵌套结构）
        if ($as.PSObject.Properties.Name -contains 'PasswordPolicy') {
            try {
                $null = Patch-Rf -Path '/redfish/v1/AccountService' -Json '{"PasswordPolicy":{"Enabled":false}}'
                return $true
            } catch {
                # PATCH 被拒 → 该候选不可用，继续下一候选
            }
        }
    }
    # 候选 2：独立 PasswordPolicy 资源
    $pp = $null
    try { $pp = Get-Rf '/redfish/v1/AccountService/PasswordPolicy' } catch { $pp = $null }
    if ($null -ne $pp) {
        foreach ($f in $fieldCandidates) {
            if ($pp.PSObject.Properties.Name -contains $f -and ($pp.$f -is [bool])) {
                try {
                    $null = Patch-Rf -Path '/redfish/v1/AccountService/PasswordPolicy' -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                    return $true
                } catch {
                    # PATCH 被拒 → 该候选不可用，继续下一候选字段
                }
            }
        }
    }
    return $false
}

# 从本地密码文件读取账号密码（默认工具根目录 passwords.json，可用 -PasswordFile 指定其他路径）。
# 文件格式：{"admin":"...","taobao":"..."}。文件缺失/账号不存在/解析失败 → 返回 $null（调用方回退交互输入）。
function Get-LocalPassword {
    param(
        [Parameter(Mandatory = $true)][string]$Username,
        [string]$PasswordFile
    )
    if (-not $PasswordFile) {
        # 本库位于 scripts/ 下，默认密码文件在工具根目录（上级目录）
        $cand = Join-Path (Split-Path -Parent $PSScriptRoot) 'passwords.json'
        if (Test-Path -LiteralPath $cand -PathType Leaf) { $PasswordFile = $cand }
        else { return $null }
    }
    if (-not (Test-Path -LiteralPath $PasswordFile -PathType Leaf)) { return $null }
    try {
        $json = Get-Content -LiteralPath $PasswordFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $json -and $null -ne $json.$Username) { return [string]$json.$Username }
    } catch { }
    return $null
}

# 读取 HDM 密码策略最小长度；读取失败/字段缺失回退 8。用于改密前校验，避免盲发被 400。
function Get-PasswordMinLength {
    $min = 8
    try {
        $pp = Get-Rf '/redfish/v1/AccountService/PasswordPolicy'
        if ($null -ne $pp -and $null -ne $pp.MinPasswordLength) { return [int]$pp.MinPasswordLength }
    } catch { }
    try {
        $as = Get-Rf '/redfish/v1/AccountService'
        if ($null -ne $as -and $null -ne $as.PasswordPolicy -and $null -ne $as.PasswordPolicy.MinPasswordLength) {
            return [int]$as.PasswordPolicy.MinPasswordLength
        }
    } catch { }
    return $min
}

# 确保账号存在且密码正确：已存在 → PATCH 重置密码（'reset'）；不存在 → POST 创建（RoleId=Administrator，'created'）。
# 注意：真机 HDM 的账号 PATCH 重置密码也**必须带 RoleId**（否则 400 PropertyMissing，现场实测），
# POST 创建必须带 Locked（布尔）字段（否则 400 PropertyValueTypeError）；Enabled 一并带上。
function Ensure-Account {
    param(
        [Parameter(Mandatory = $true)][string]$Username,
        [Parameter(Mandatory = $true)][string]$Password
    )
    $existing = @(Get-AccountList | Where-Object { $_.UserName -eq $Username })
    if ($existing.Count -gt 0) {
        $acc = $existing[0]
        $roleId = if ($acc.RoleId) { [string]$acc.RoleId } else { 'Administrator' }
        $null = Patch-Rf -Path "/redfish/v1/AccountService/Accounts/$($acc.Id)" -Json (@{ Password = $Password; RoleId = $roleId } | ConvertTo-Json -Compress)
        return 'reset'
    }
    $body = @{ UserName = $Username; Password = $Password; RoleId = 'Administrator'; Locked = $false; Enabled = $true } | ConvertTo-Json -Compress
    $null = Post-Rf -Path '/redfish/v1/AccountService/Accounts' -Json $body
    return 'created'
}
