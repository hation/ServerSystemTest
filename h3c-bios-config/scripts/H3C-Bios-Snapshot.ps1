# scripts/H3C-Bios-Snapshot.ps1
# BIOS 配置快照 / 差异恢复 / 复核（独立脚本，不参与一键配置流程）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 `
#       -Action Snapshot [-Base <url>] -User admin [-Pass <pwd>] [-PasswordFile <json>] `
#       [-SnapshotPath <json>] [-OutDir <dir>] [-Json]
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 `
#       -Action Restore -SnapshotPath <json> [-Base <url>] -User admin [-Pass <pwd>] `
#       [-Reboot] [-RebootTimeoutSec 900] [-WriteRetrySleepSec 2] [-RebootPollIntervalSec 10] `
#       [-IncludeNetwork] [-IncludeAccounts] [-AllowIrreversible] `
#       [-Force] [-Yes] [-OutDir <dir>] [-Json]
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Bios-Snapshot.ps1 `
#       -Action Verify -SnapshotPath <json> [-Base <url>] -User admin [-Pass <pwd>] `
#       [-Force] [-OutDir <dir>] [-Json]
#
# 三个动作：
#   Snapshot：读取当前 Bios / Bios-Settings / 网络 / 账号 / 密码策略，落盘 JSON 基线（只读）。
#   Restore ：按快照差异回写 Bios/Settings（只写差异字段），可选重启并等待生效。
#   Verify  ：对比当前 Bios.Attributes 与快照基线，判定是否已恢复（只读）。
#
# 退出码：0 成功/一致；1 参数/连接/读写错误；2 Verify 发现差异；3 被安全护栏拦截。
#
# 安全边界：
#   - 不使用整机恢复出厂设置的 BIOS 动作（会覆盖自定义配置，无法还原测试前状态）。
#   - 不使用 BIOS 改密动作；账号与密码经 Redfish 读不回来，只记录、不写回。
#   - 网络仅可选恢复 eth1 的 AddressOrigin（需 -IncludeNetwork -AllowIrreversible 双开关）。
#   - 账号仅可选恢复 RoleId/Enabled（需 -IncludeAccounts -AllowIrreversible 双开关）；密码永不写回。
#
# 注：lib 顶层会重置同名 $Base 变量（dot-source 后），先保存 $paramBase 再恢复。

[CmdletBinding()]
param(
    [ValidateSet('Snapshot', 'Restore', 'Verify')][string]$Action = 'Snapshot',
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$PasswordFile,
    [string]$SnapshotPath,
    [string]$OutDir,
    [switch]$Json,
    [switch]$IncludeNetwork,
    [switch]$IncludeAccounts,
    [switch]$AllowIrreversible,
    [switch]$Reboot,
    [int]$RebootTimeoutSec = 900,
    # 写后回读重试的等待间隔（秒），默认 2；未显式传参时可用环境变量 H3C_BIOS_WRITE_RETRY_SLEEP 覆盖
    [int]$WriteRetrySleepSec = 2,
    # 重启后轮询 BIOS 是否生效的间隔（秒），默认 10；未显式传参时可用环境变量 H3C_REBOOT_POLL_INTERVAL_S 覆盖
    [int]$RebootPollIntervalSec = 10,
    [switch]$Force,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# lib 顶层 $script:Base 与脚本 param $Base 同名同作用域，dot-source 前先保存后恢复
$paramBase = $Base
# 常驻 host（Session-Host.ps1）进程内 lib 只允许加载一次：再 dot-source 会清空 $script:Token /
# $script:HdmSessionReady 等会话态，等于每个动作都重新登录，所以 host 模式下跳过。
if (-not $script:PsiHostLoad) {
    . "$PSScriptRoot\H3C-Redfish-Lib.ps1"
}
$Base = $paramBase

# Redfish 会话复用：常驻 host 内同一 Base+User 且认证指纹未变时不再打一次 login:redfish；
# CLI 单独运行（无 host）时 $script:HdmSessionReady 恒为 $null，等价于直接 Connect-HDM，行为不变。
# 三个入口脚本（FRU / Config / Bios-Snapshot）各有一份同名 Ensure-HdmSession，宿主要 dot-source 多份时
# 「后定义的覆盖先定义的」。这个标记必须在三处都维护同一语义，否则覆盖顺序一变，调用方的
# 「复用会话时不许回填 Base」护栏就静默失效（写到上一次连接的主机上）。
function Ensure-HdmSession {
    param(
        [string]$Base = '',
        [string]$User = '',
        [AllowEmptyString()][string]$Pass = '',
        [switch]$NonInteractive,
        [switch]$Quiet
    )
    $script:HdmSessionReused = $false
    if (Test-HdmSessionReadyFor -Base $Base -User $User) { $script:HdmSessionReused = $true; return }
    Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:$NonInteractive -Quiet:$Quiet
}

# ---- 通用工具 ----

# SecureString → 明文（内存中即时使用，不落盘）
function Get-PlainText {
    param([System.Security.SecureString]$Secure)
    if ($null -eq $Secure) { return '' }
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# 按接口 Id 取路径：优先统一资源解析结果（大小写不敏感），缺失时按 ManagerId 回退构造。
function Get-RfEthPath {
    param([string]$Id)
    foreach ($p in @($script:RfRes.EthernetInterfaces)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$p) -and (([string]$p -split '/')[-1] -ieq $Id)) { return [string]$p }
    }
    $mgrId = [string]$script:RfRes.ManagerId
    if ([string]::IsNullOrWhiteSpace($mgrId)) { $mgrId = '1' }
    return ('/redfish/v1/Managers/' + $mgrId + '/EthernetInterfaces/' + $Id)
}

# 普通提示：-Json 时抑制，保证 stdout 只有一个 JSON 对象
function Write-Info {
    param([string]$Text)
    if (-not $script:Json) { Write-Host $Text }
}

# 等待秒数解析：显式传参 > 环境变量 > 默认值；非正整数回退默认值并提示（环境变量误设不应中断快照/恢复）
function Resolve-WaitSeconds {
    param([string]$Name, [string]$EnvName, [int]$Value, [bool]$ValueSet, [int]$Default)
    $label = $EnvName
    $text = $null
    if ($ValueSet) {
        $label = $Name
        $text = [string]$Value
    } else {
        $envValue = [Environment]::GetEnvironmentVariable($EnvName)
        if (-not [string]::IsNullOrWhiteSpace($envValue)) { $text = $envValue.Trim() }
    }
    if ([string]::IsNullOrWhiteSpace($text)) { return $Default }
    $parsed = 0
    if (-not [int]::TryParse($text, [ref]$parsed) -or $parsed -lt 1) {
        Write-Info ("{0}={1} 非法（需为正整数秒），已回退默认值 {2}" -f $label, $text, $Default)
        return $Default
    }
    return $parsed
}

# 字段是否存在（Attributes 可能是 $null / 缺字段，不能用属性访问直接判断）
function Test-AttrPresent {
    param($Attributes, [string]$Name)
    if ($null -eq $Attributes) { return $false }
    return ($null -ne $Attributes.PSObject.Properties[$Name])
}

function Get-AttrSafe {
    param($Attributes, [string]$Name)
    if ($null -eq $Attributes) { return $null }
    $prop = $Attributes.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

# 值比较：标量按字符串比较；数组（如 BootOrder）按元素拼接比较，避免 [string] 数组都变成 System.Object[]
function ConvertTo-ValueText {
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [string]) { return $Value }
    if ($Value -is [System.Collections.IEnumerable]) {
        $parts = @()
        foreach ($item in $Value) { $parts += [string]$item }
        return ($parts -join '|')
    }
    return [string]$Value
}

function Test-ValueEqual {
    param($A, $B)
    if ($null -eq $A -and $null -eq $B) { return $true }
    if ($null -eq $A -or $null -eq $B) { return $false }
    return ((ConvertTo-ValueText $A) -eq (ConvertTo-ValueText $B))
}

# 带 ETag 的 GET：ETag 仅作排查信息，不用于 If-Match（真机 ETag 会抖动）
function Get-RfWithEtag {
    param([Parameter(Mandatory = $true)][string]$Path)
    $resp = Invoke-CurlRaw -Method 'GET' -Path $Path
    if ($resp.Status -eq -1) {
        throw "无法连接 $($script:Base)$Path：$($resp.Body)"
    }
    if ($resp.Status -ge 400) {
        throw "Redfish 请求失败：GET $Path -> HTTP $($resp.Status)。响应：$($resp.Body)"
    }
    $etag = ''
    $matches = [regex]::Matches([string]$resp.Headers, '(?im)^\s*ETag:\s*(.+?)\s*$')
    if ($matches.Count -gt 0) { $etag = $matches[$matches.Count - 1].Groups[1].Value }
    $doc = $null
    if (-not [string]::IsNullOrWhiteSpace([string]$resp.Body)) {
        $doc = $resp.Body | ConvertFrom-Json
    }
    return [pscustomobject]@{ Doc = $doc; Etag = $etag }
}

# 服务器标识：Systems/1 优先，SN 缺失回退 Chassis/1；读取失败不中止（快照 SN 可为空）
function Get-SysInfo {
    $sn = ''
    $model = ''
    $biosVer = ''
    $sys = $null
    try { $sys = Get-Rf $script:RfRes.System } catch { $sys = $null }
    if ($null -ne $sys) {
        if ($null -ne $sys.SerialNumber) { $sn = [string]$sys.SerialNumber }
        if ($null -ne $sys.Model) { $model = [string]$sys.Model }
        if ($null -ne $sys.BiosVersion) { $biosVer = [string]$sys.BiosVersion }
    }
    if ([string]::IsNullOrWhiteSpace($sn)) {
        try {
            $ch = Get-Rf ('/redfish/v1/Chassis/' + [string]$script:RfRes.ChassisId)
            if ($null -ne $ch -and $null -ne $ch.SerialNumber) { $sn = [string]$ch.SerialNumber }
        } catch { }
    }
    return [pscustomobject]@{ SerialNumber = $sn; Model = $model; BiosVersion = $biosVer }
}

function New-ServerOut {
    param($SysInfo)
    return [ordered]@{
        serialNumber = [string]$SysInfo.SerialNumber
        model        = [string]$SysInfo.Model
        biosVersion  = [string]$SysInfo.BiosVersion
    }
}

# 网络接口快照：只保留展示/恢复所需字段，避免整份文档过大
function Read-NetworkSnapshot {
    param([string]$Path, [System.Collections.ArrayList]$WarnList)
    try {
        $doc = Get-Rf $Path
        $addrs = @()
        foreach ($a in @($doc.IPv4Addresses)) {
            if ($null -eq $a) { continue }
            $address = $null
            $origin = $null
            $mask = $null
            $gw = $null
            if ($null -ne $a.Address) { $address = [string]$a.Address }
            if ($null -ne $a.AddressOrigin) { $origin = [string]$a.AddressOrigin }
            if ($null -ne $a.SubnetMask) { $mask = [string]$a.SubnetMask }
            if ($null -ne $a.Gateway) { $gw = [string]$a.Gateway }
            $addrs += [ordered]@{
                address       = $address
                addressOrigin = $origin
                subnetMask    = $mask
                gateway       = $gw
            }
        }
        $enabled = $null
        if ($null -ne $doc.InterfaceEnabled) { $enabled = [bool]$doc.InterfaceEnabled }
        $mac = $null
        if ($null -ne $doc.MACAddress) { $mac = [string]$doc.MACAddress }
        return [ordered]@{
            macAddress       = $mac
            interfaceEnabled = $enabled
            ipv4Addresses    = $addrs
        }
    } catch {
        $null = $WarnList.Add(("网络接口 {0} 读取失败：{1}" -f $Path, $_.Exception.Message))
        return $null
    }
}

# 账号快照：只保留 Id/UserName/RoleId/Enabled/Locked，绝不读取或写入任何密码字段
function Read-AccountsSnapshot {
    param([System.Collections.ArrayList]$WarnList)
    $result = @()
    $coll = $null
    try { $coll = Get-Rf $script:RfRes.Accounts } catch {
        $null = $WarnList.Add("账号列表读取失败：$($_.Exception.Message)")
        return $result
    }
    foreach ($m in @($coll.Members)) {
        if ($null -eq $m) { continue }
        $doc = $m
        $oid = [string]$m.'@odata.id'
        # 真机集合成员通常只有 @odata.id，需要再取详情；取不到时退化为成员内联字段
        if ([string]::IsNullOrWhiteSpace([string]$doc.UserName) -and -not [string]::IsNullOrWhiteSpace($oid)) {
            try { $doc = Get-Rf $oid } catch { $doc = $m }
        }
        $id = ''
        if ($null -ne $doc.Id) { $id = [string]$doc.Id }
        if ([string]::IsNullOrWhiteSpace($id) -and -not [string]::IsNullOrWhiteSpace($oid)) {
            $id = ($oid -split '/')[-1]
        }
        $result += [ordered]@{
            id       = $id
            userName = [string]$doc.UserName
            roleId   = [string]$doc.RoleId
            enabled  = [bool]$doc.Enabled
            locked   = [bool]$doc.Locked
        }
    }
    return $result
}

# 读快照：Restore/Verify 必须显式 -SnapshotPath（不自动挑最新文件，避免恢复错机器）
function Read-SnapshotFile {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'Restore/Verify 必须显式传入 -SnapshotPath（不自动挑选最新快照，避免恢复到错误机器）'
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "快照文件不存在：$Path"
    }
    $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    $doc = $null
    try { $doc = $raw | ConvertFrom-Json } catch {
        throw "快照 JSON 解析失败：$Path（$($_.Exception.Message)）"
    }
    $version = 0
    if ($null -ne $doc.version) { $version = [int]$doc.version }
    if ($version -ne 1 -and $version -ne 2) {
        throw "快照版本不支持：$version（仅支持 version=1/2）"
    }
    if ($null -eq $doc.server -or $null -eq $doc.bios -or $null -eq $doc.bios.attributes) {
        throw "快照缺少 server/bios.attributes，文件可能不完整：$Path"
    }
    return $doc
}

# 快照品牌：v2 取 brand；v1（无 brand 字段）按历史行为视为 H3C。
function Get-SnapshotBrand {
    param($Snap)
    $brand = ''
    if ($null -ne $Snap -and $null -ne $Snap.brand) { $brand = [string]$Snap.brand }
    if ([string]::IsNullOrWhiteSpace($brand)) { $brand = 'H3C' }
    return $brand
}

# 安全护栏：快照品牌与当前品牌不一致 → exit 3（-Force 可跳过）
function Assert-BrandMatch {
    param([string]$Expected, [string]$Current)
    if ([string]::IsNullOrWhiteSpace($Expected) -or [string]::IsNullOrWhiteSpace($Current)) { return }
    if ($Expected -ieq $Current) { return }
    if (-not $script:Force) {
        Stop-WithResult -Code 3 -Message ("品牌不一致：快照 {0}，当前 {1}。跨品牌恢复可能导致 BIOS 字段错配，如确认风险，请加 -Force 后重试。" -f $Expected, $Current)
    }
    $null = $script:WarnList.Add(("品牌不一致（快照 {0}，当前 {1}），已按 -Force 继续执行" -f $Expected, $Current))
}

# 安全护栏：快照 SN 与当前 SN 均非空且不一致 → exit 3（-Force 可跳过）
function Assert-SerialMatch {
    param([string]$Expected, [string]$Current)
    if ([string]::IsNullOrWhiteSpace($Expected) -or [string]::IsNullOrWhiteSpace($Current)) { return }
    if ($Expected -eq $Current) { return }
    if (-not $script:Force) {
        Stop-WithResult -Code 3 -Message ("序列号不一致：快照 {0}，当前 {1}。如确认是同一台机器，请加 -Force 后重试。" -f $Expected, $Current)
    }
    $null = $script:WarnList.Add(("序列号不一致（快照 {0}，当前 {1}），已按 -Force 继续执行" -f $Expected, $Current))
}

# ---- 结果输出 ----

# 常驻 host 里三个入口脚本共处一个作用域，H3C-Config.ps1 也有同名 Write-Summary（内容不同），
# 后加载的会覆盖先加载的；改名保证快照/恢复的摘要输出不被替换（CLI 行为不变）。
function Write-SnapshotSummary {
    param($Result)
    $statusText = '成功'
    if ($Result.code -eq 2) { $statusText = '发现差异（未修改设备）' }
    elseif ($Result.code -eq 3) { $statusText = '被安全护栏拦截（未修改设备）' }
    elseif ($Result.code -ne 0) { $statusText = '失败' }

    Write-Host ''
    Write-Host ("=== BIOS 配置快照 / 恢复（{0}）===" -f $Result.action)
    Write-Host ("结果：{0}（退出码 {1}）" -f $statusText, $Result.code)
    if (-not [string]::IsNullOrWhiteSpace([string]$Result.snapshotPath)) {
        Write-Host ("快照文件：{0}" -f $Result.snapshotPath)
    }
    if ($null -ne $Result.server) {
        Write-Host ("服务器：SN {0} / {1} / BIOS {2}" -f $Result.server.serialNumber, $Result.server.model, $Result.server.biosVersion)
    }
    if (@($Result.changes).Count -gt 0) {
        Write-Host ("差异/变更：{0} 项" -f @($Result.changes).Count)
        foreach ($c in @($Result.changes)) {
            Write-Host ("  {0}：期望 {1}，实际 {2}" -f $c.field, $c.expected, $c.actual)
        }
    }
    if (@($Result.patched).Count -gt 0) {
        Write-Host ("已回写：{0}" -f (@($Result.patched) -join ', '))
    }
    if (@($Result.skipped).Count -gt 0) {
        Write-Host ("跳过：{0} 项" -f @($Result.skipped).Count)
        foreach ($s in @($Result.skipped)) {
            Write-Host ("  {0}：{1}" -f $s.field, $s.reason)
        }
    }
    if (@($Result.warnings).Count -gt 0) {
        Write-Host ("警告：{0} 项" -f @($Result.warnings).Count)
        foreach ($w in @($Result.warnings)) { Write-Host ("  {0}" -f $w) }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Result.error)) {
        Write-Host ("错误：{0}" -f $Result.error)
    }
}

function Write-BiosResult {
    param([int]$Code)
    # 输出/落盘失败只提示，不得改写原退出码（否则 Verify 差异 2 会被改成 1）
    try {
        $errorValue = $null
        if (-not [string]::IsNullOrWhiteSpace([string]$script:errorText)) {
            $errorValue = [string]$script:errorText
        }
        $result = [ordered]@{
            success      = [bool]($Code -eq 0)
            action       = [string]$script:Action
            code         = [int]$Code
            snapshotPath = $script:snapshotPathOut
            server       = $script:serverOut
            changes      = @($script:ChangeList.ToArray())
            patched      = @($script:PatchList.ToArray())
            skipped      = @($script:SkipList.ToArray())
            warnings     = @($script:WarnList.ToArray())
            error        = $errorValue
        }
        $payload = $result | ConvertTo-Json -Depth 8 -Compress
        if ($script:Json) { Write-Output $payload }
        if (-not [string]::IsNullOrWhiteSpace([string]$script:OutDir)) {
            $dir = [string]$script:OutDir
            if (-not (Test-Path -LiteralPath $dir)) {
                [void](New-Item -ItemType Directory -Path $dir -Force)
            }
            [IO.File]::WriteAllText((Join-Path $dir 'result.json'), $payload, (New-Object System.Text.UTF8Encoding($true)))
        }
        if (-not $script:Json) { Write-SnapshotSummary -Result $result }
    } catch {
        Write-Host ("警告：结果输出/落盘失败（{0}），已保留原退出码 {1}" -f $_.Exception.Message, $Code)
    }
}

# 护栏/致命错误：立即输出结果并中止主流程（不进入普通错误分支，保留已收集的差异信息）。
# 主流程抽成函数后 exit 会杀掉常驻 host，这里改为抛受控信号，由主流程最外层 catch 转成返回码；
# 四个调用点（参数/品牌/SN 护栏）都不在任何内层 catch 里，因此信号不会被当成普通错误吞掉。
function Stop-WithResult {
    param([int]$Code, [string]$Message)
    $script:errorText = $Message
    Write-BiosResult -Code $Code
    $sig = New-Object System.Exception 'PsiStopWithResult'
    $sig.Data['PsiStop'] = $true
    $sig.Data['PsiStopCode'] = $Code
    throw $sig
}

# ---- 主流程（抽成函数：常驻 host 直接调用，不再 dot-source 整个脚本重复求值）----
function Invoke-BiosSnapshotAction {
    [CmdletBinding()]
    param(
        [ValidateSet('Snapshot', 'Restore', 'Verify')][string]$Action = 'Snapshot',
        [string]$Base,
        [string]$User,
        [string]$Pass,
        [string]$PasswordFile,
        [string]$SnapshotPath,
        [string]$OutDir,
        [switch]$Json,
        [switch]$IncludeNetwork,
        [switch]$IncludeAccounts,
        [switch]$AllowIrreversible,
        [switch]$Reboot,
        [int]$RebootTimeoutSec = 900,
        # 写后回读重试的等待间隔（秒），默认 2；未显式传参时可用环境变量 H3C_BIOS_WRITE_RETRY_SLEEP 覆盖
        [int]$WriteRetrySleepSec = 2,
        # 重启后轮询 BIOS 是否生效的间隔（秒），默认 10；未显式传参时可用环境变量 H3C_REBOOT_POLL_INTERVAL_S 覆盖
        [int]$RebootPollIntervalSec = 10,
        [switch]$Force,
        [switch]$Yes
    )
    $script:PsiActionResult = 0
    # 结果与状态：每次调用都要重置（host 模式下 $script: 指向宿主作用域，不重置会串上一轮的数据）
    $script:actionCode = 1
    $script:errorText = $null
    $script:snapshotPathOut = $null
    $script:serverOut = $null
    $script:ChangeList = New-Object System.Collections.ArrayList
    $script:PatchList = New-Object System.Collections.ArrayList
    $script:SkipList = New-Object System.Collections.ArrayList
    $script:WarnList = New-Object System.Collections.ArrayList
    # Write-BiosResult / Write-Info / Assert-* 读的是脚本作用域变量，这里按本次参数回填，
    # 否则 host 模式下读到的是上一轮（或空）的值，输出与护栏判断都会错。
    $script:Action = $Action
    $script:Json = [bool]$Json
    $script:OutDir = $OutDir
    $script:Force = [bool]$Force
    # dot-source 前先快照「是否显式传入 WriteRetrySleepSec / RebootPollIntervalSec」。
    # 属防御性写法：后续 lib 若对参数状态/变量做改动，等待秒数的判定仍以这里的快照为准
    # （实测 dot-source 本身并不会重置 $PSBoundParameters）。
    $writeRetrySleepSet = $PSBoundParameters.ContainsKey('WriteRetrySleepSec')
    $rebootPollIntervalSet = $PSBoundParameters.ContainsKey('RebootPollIntervalSec')
    # 取消安全边界 ①：动作入口（尚未连接、未写主机）
    if (Test-PsiCancelRequested) { $script:PsiActionResult = 1; return }

try {
    if ($RebootTimeoutSec -le 0) { throw '参数 -RebootTimeoutSec 必须大于 0' }

    # 等待间隔：显式传参 > 环境变量 > 默认值（2 / 10 秒）；非法值回退默认值，不中断流程
    $WriteRetrySleepSec = Resolve-WaitSeconds -Name 'WriteRetrySleepSec' -EnvName 'H3C_BIOS_WRITE_RETRY_SLEEP' `
        -Value $WriteRetrySleepSec -ValueSet $writeRetrySleepSet -Default 2
    $RebootPollIntervalSec = Resolve-WaitSeconds -Name 'RebootPollIntervalSec' -EnvName 'H3C_REBOOT_POLL_INTERVAL_S' `
        -Value $RebootPollIntervalSec -ValueSet $rebootPollIntervalSet -Default 10

    # 1) 参数补全（-Json 模式不交互，避免挂起）
    if (-not $User) {
        if ($Json) { throw '缺少 -User（-Json 模式不做交互输入）' }
        $User = Read-Host -Prompt 'HDM 用户名'
    }
    if (-not $Pass) { $Pass = Get-LocalPassword -Username $User -PasswordFile $PasswordFile }
    if (-not $Pass) {
        if ($Json) { throw '缺少 -Pass（-Json 模式不做交互输入）' }
        $Pass = Get-PlainText (Read-Host -AsSecureString -Prompt 'HDM 密码')
    }

    # 2) Snapshot 先读快照路径参数校验之外的准备（路径在读取完服务器信息后确定）
    $snap = $null
    if ($Action -ne 'Snapshot') {
        $snap = Read-SnapshotFile -Path $SnapshotPath
        $script:snapshotPathOut = [IO.Path]::GetFullPath($SnapshotPath)
    }

    # 3) 连接 HDM（补一层中文上下文，lib 的 curl 错误体可能为空）
    try {
        Ensure-HdmSession -Base $Base -User $User -Pass $Pass -NonInteractive:$false -Quiet:$Json
    } catch {
        $target = $Base
        if ([string]::IsNullOrWhiteSpace($target)) { $target = '自动发现地址' }
        $detail = (' ' + [string]$_.Exception.Message).Trim()
        if ([string]::IsNullOrWhiteSpace($detail) -or $detail -match '[:：]\s*$') { $detail = '无法建立连接或认证失败' }
        throw ("连接 HDM 失败（{0}）：{1}。请检查地址是否可达、用户名与密码是否正确。" -f $target, $detail)
    }
    Write-Info ("已连接 {0}（认证方式：{1}）" -f $script:Base, $script:AuthMode)
    # host 模式下把既有阶段边界上报给 GUI（CLI 单独运行时是 no-op stub）
    Send-PsiProgress -Type 'stage' -Stage 'connect'
    # 取消安全边界 ②：连接完成、尚未开始读取或写入 BIOS
    if (Test-PsiCancelRequested) { $script:PsiActionResult = 1; return }

    $sysInfo = Get-SysInfo
    $script:serverOut = New-ServerOut -SysInfo $sysInfo
    Write-Info ("服务器：SN {0} / {1} / BIOS {2}" -f $sysInfo.SerialNumber, $sysInfo.Model, $sysInfo.BiosVersion)
    Send-PsiProgress -Type 'stage' -Stage 'query'

    if ($Action -eq 'Snapshot') {
        # ---- Snapshot：只读，落盘基线 ----
        $biosRead = Get-RfWithEtag $script:RfRes.Bios
        $settingsRead = Get-RfWithEtag $script:RfRes.BiosSettings
        if ($null -eq $biosRead.Doc -or $null -eq $biosRead.Doc.Attributes) {
            throw '读取 Bios.Attributes 失败，快照不完整'
        }
        $biosAttrs = $biosRead.Doc.Attributes
        # Settings 可能合法地缺少 Attributes（真机无待生效变更时）——保留 null，不伪造空对象
        $settingsAttrs = $null
        if ($null -ne $settingsRead.Doc) { $settingsAttrs = $settingsRead.Doc.Attributes }

        $eth0 = Read-NetworkSnapshot -Path (Get-RfEthPath 'eth0') -WarnList $script:WarnList
        $eth1 = Read-NetworkSnapshot -Path (Get-RfEthPath 'eth1') -WarnList $script:WarnList
        $accounts = Read-AccountsSnapshot -WarnList $script:WarnList
        $passwordPolicy = $null
        try { $passwordPolicy = Get-Rf $script:RfRes.PasswordPolicy } catch {
            $null = $script:WarnList.Add("密码策略读取失败：$($_.Exception.Message)")
        }

        if ([string]::IsNullOrWhiteSpace($SnapshotPath)) {
            $tag = 'unknown'
            if (-not [string]::IsNullOrWhiteSpace([string]$sysInfo.SerialNumber)) {
                $tag = [regex]::Replace([string]$sysInfo.SerialNumber, '[^\w\.\-]', '_')
            }
            $ts = (Get-Date).ToString('yyyyMMdd-HHmmss')
            $SnapshotPath = Join-Path 'outputs' ("bios-snapshot-{0}-{1}.json" -f $tag, $ts)
        }
        $fullPath = [IO.Path]::GetFullPath($SnapshotPath)
        $parent = Split-Path -Parent $fullPath
        if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
            [void](New-Item -ItemType Directory -Path $parent -Force)
        }

        # 统一资源解析结果（Task 5）：快照记录品牌与当前连接实际使用的资源路径，
        # Restore/Verify 仍按当次连接的 RfRes 恢复，resources 仅用于诊断与路径一致性告警。
        $rfBrand = ''
        $rfResources = [ordered]@{
            system              = ''
            bios                = ''
            biosSettings        = ''
            accountService      = ''
            managementInterface = ''
        }
        if ($null -ne $script:RfRes) {
            $rfBrand = [string]$script:RfRes.Brand
            $rfResources.system = [string]$script:RfRes.System
            $rfResources.bios = [string]$script:RfRes.Bios
            $rfResources.biosSettings = [string]$script:RfRes.BiosSettings
            $rfResources.accountService = [string]$script:RfRes.AccountService
            $rfResources.managementInterface = [string]$script:RfRes.ManagementInterface
        }

        $doc = [ordered]@{
            version        = 2
            createdAt      = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
            brand          = $rfBrand
            resources      = $rfResources
            base           = [string]$script:Base
            server         = $script:serverOut
            bios           = [ordered]@{ etag = [string]$biosRead.Etag; attributes = $biosAttrs }
            settings       = [ordered]@{ etag = [string]$settingsRead.Etag; attributes = $settingsAttrs }
            network        = [ordered]@{ eth0 = $eth0; eth1 = $eth1 }
            accounts       = @($accounts)
            passwordPolicy = $passwordPolicy
        }
        Send-PsiProgress -Type 'stage' -Stage 'backup'
        [IO.File]::WriteAllText($fullPath, ($doc | ConvertTo-Json -Depth 12), (New-Object System.Text.UTF8Encoding($false)))
        $script:snapshotPathOut = $fullPath

        $attrCount = @($biosAttrs.PSObject.Properties).Count
        $settingsCount = 0
        if ($null -ne $settingsAttrs) { $settingsCount = @($settingsAttrs.PSObject.Properties).Count }
        Write-Info ("快照已保存：{0}" -f $fullPath)
        Write-Info ("字段数：Bios {0} 项，Settings {1} 项；账号 {2} 个" -f $attrCount, $settingsCount, @($accounts).Count)
        $script:actionCode = 0
    } elseif ($Action -eq 'Restore') {
        # ---- Restore：差异回写 Bios/Settings（只写差异） ----
        $currentBrand = ''
        if ($null -ne $script:RfRes) { $currentBrand = [string]$script:RfRes.Brand }
        Assert-BrandMatch -Expected (Get-SnapshotBrand $snap) -Current $currentBrand
        Assert-SerialMatch -Expected ([string]$snap.server.serialNumber) -Current ([string]$sysInfo.SerialNumber)
        if ($null -ne $snap.resources -and -not [string]::IsNullOrWhiteSpace([string]$snap.resources.biosSettings)) {
            $snapSettingsPath = [string]$snap.resources.biosSettings
            $currentSettingsPath = ''
            if ($null -ne $script:RfRes) { $currentSettingsPath = [string]$script:RfRes.BiosSettings }
            if (-not [string]::IsNullOrWhiteSpace($currentSettingsPath) -and $snapSettingsPath -ine $currentSettingsPath) {
                $null = $script:WarnList.Add(("快照 BiosSettings 路径 {0} 与当前 {1} 不一致，已按当前路径恢复" -f $snapSettingsPath, $currentSettingsPath))
            }
        }
        if ($IncludeNetwork -and -not $AllowIrreversible) {
            Stop-WithResult -Code 3 -Message '-IncludeNetwork 需要同时提供 -AllowIrreversible（网络来源恢复可能导致 BMC 连接中断）'
        }
        if ($IncludeAccounts -and -not $AllowIrreversible) {
            Stop-WithResult -Code 3 -Message '-IncludeAccounts 需要同时提供 -AllowIrreversible（账号角色/启用状态恢复可能导致无法登录）'
        }

        $curBiosRead = Get-RfWithEtag $script:RfRes.Bios
        $curBiosAttrs = $null
        if ($null -ne $curBiosRead.Doc) { $curBiosAttrs = $curBiosRead.Doc.Attributes }
        $curSettingsAttrs = $null
        $curSettingsRead = $null
        try {
            $curSettingsRead = Get-RfWithEtag $script:RfRes.BiosSettings
            if ($null -ne $curSettingsRead.Doc) { $curSettingsAttrs = $curSettingsRead.Doc.Attributes }
        } catch {
            # 真机读取 Settings 可能失败/无 Attributes：降级为空 Settings，用 Bios 生效值作为基线继续
            $curSettingsAttrs = $null
            $null = $script:WarnList.Add(("读取当前 Bios/Settings 失败，已降级为仅用 Bios 基线对比：{0}" -f $_.Exception.Message))
        }

        # 差异计算（设计 7.2）：
        #   target = 快照 settings.attributes[field]；快照 settings 为 null/空时用快照 bios.attributes 兜底
        #   base   = 当前 Settings.Attributes[field]，缺失时用当前 Bios.Attributes[field] 兜底
        # 真机在无待生效变更时 Settings 不返回 Attributes：若 target 也只看快照 settings 会得到空目标列表，
        # 从而误判“一致”并漏掉回滚；若 base 只依赖 Settings 则会把所有字段误判为差异。
        # 因此 target 用快照 bios 兜底，base 用当前 Bios 兜底。
        $snapTargetAttrs = $null
        if ($null -ne $snap.settings -and $null -ne $snap.settings.attributes -and
            @($snap.settings.attributes.PSObject.Properties).Count -gt 0) {
            $snapTargetAttrs = $snap.settings.attributes
        } else {
            $snapTargetAttrs = $snap.bios.attributes
            Write-Info '快照无待生效 Settings 字段，改用快照 Bios 生效值作为恢复目标。'
        }

        $patch = [ordered]@{}
        if ($null -ne $snapTargetAttrs) {
            foreach ($p in @($snapTargetAttrs.PSObject.Properties)) {
                $field = [string]$p.Name
                $target = $p.Value
                $hasSettingsField = Test-AttrPresent -Attributes $curSettingsAttrs -Name $field
                $hasBiosField = Test-AttrPresent -Attributes $curBiosAttrs -Name $field
                $baseValue = $null
                if ($hasSettingsField) { $baseValue = Get-AttrSafe -Attributes $curSettingsAttrs -Name $field }
                elseif ($hasBiosField) { $baseValue = Get-AttrSafe -Attributes $curBiosAttrs -Name $field }
                if (Test-ValueEqual $baseValue $target) { continue }

                # 两道校验：允许值 + 当前资源中存在该字段；任一失败只记录 skipped，不写入
                if (-not (Test-ValueAllowed -Name $field -Value ([string]$target))) {
                    $null = $script:SkipList.Add([ordered]@{ field = $field; reason = '不在允许值列表' })
                    continue
                }
                if (-not ($hasSettingsField -or $hasBiosField)) {
                    $null = $script:SkipList.Add([ordered]@{ field = $field; reason = '当前资源无此字段' })
                    continue
                }
                # 仅通过校验的字段才算实际差异（changes），与 patched 语义保持一致
                $null = $script:ChangeList.Add([ordered]@{ field = $field; expected = $target; actual = $baseValue })
                $patch[$field] = $target
            }
        }

        if ($patch.Count -gt 0) {
            $body = @{ Attributes = $patch } | ConvertTo-Json -Depth 8 -Compress
            Send-PsiProgress -Type 'stage' -Stage 'write'
            Write-Info ("发现 {0} 项差异，回写 Bios/Settings ..." -f $patch.Count)
            $null = Patch-Rf -Path $script:RfRes.BiosSettings -Json $body
            foreach ($f in @($patch.Keys)) { $null = $script:PatchList.Add([string]$f) }

            # 回读核对：读取 Settings 待生效值（一次重试），不一致只记 warnings，不影响退出码
            $readbackAttrs = $null
            $swReadback = [Diagnostics.Stopwatch]::StartNew()
            $readbackAttempts = 0
            for ($i = 0; $i -lt 2; $i++) {
                $readbackAttempts++
                if ($i -gt 0) { Start-Sleep -Seconds $WriteRetrySleepSec }
                try {
                    # 写后回读是核对设备侧当前状态：一律 -NoMemo，不去读 PATCH 之前留下的缓存；
                    # 重试轮还要等 $WriteRetrySleepSec 让设备侧状态先变化，更不能复用缓存。
                    $rb = Get-Rf $script:RfRes.BiosSettings -NoMemo
                    if ($null -ne $rb) { $readbackAttrs = $rb.Attributes }
                } catch { $readbackAttrs = $null }
                if ($null -ne $readbackAttrs) { break }
            }
            $swReadback.Stop()
            $readbackOk = 0
            if ($null -ne $readbackAttrs) { $readbackOk = 1 }
            Write-RfTiming -Step 'verify:readback' -ElapsedMs $swReadback.ElapsedMilliseconds -Extra @{ attempt = $readbackAttempts; ok = $readbackOk }
            foreach ($f in @($patch.Keys)) {
                $got = Get-AttrSafe -Attributes $readbackAttrs -Name $f
                if (-not (Test-AttrPresent -Attributes $readbackAttrs -Name $f) -or -not (Test-ValueEqual $got $patch[$f])) {
                    $null = $script:WarnList.Add(("回读核对：{0} 期望 {1}，实际 {2}" -f $f, $patch[$f], $got))
                }
            }

            if ($Reboot) {
                Write-Info '已提交重启请求（ForceRestart），等待 BIOS 字段生效 ...'
                try {
                    $null = Post-Rf -Path $script:RfRes.ResetAction -Json '{"ResetType":"ForceRestart"}'
                } catch {
                    throw "重启请求失败：$($_.Exception.Message)"
                }
                $wait = New-Object System.Diagnostics.Stopwatch
                $wait.Start()
                $allOk = $false
                $remaining = @($patch.Keys)
                $pollCount = 0
                while ($wait.Elapsed.TotalSeconds -lt $RebootTimeoutSec) {
                    $pollCount++
                    # 计时含本轮固定 sleep（间隔由 -RebootPollIntervalSec 决定），故 step 语义是「一轮轮询总耗时」；
                    # 埋点额外给出 sleepMs，便于从耗时中扣除固定等待、只看 GET 本身的开销。
                    $swPoll = [Diagnostics.Stopwatch]::StartNew()
                    Start-Sleep -Seconds $RebootPollIntervalSec
                    $biosAttrsNow = $null
                    try {
                        # -NoMemo：重启后 BIOS 生效是设备侧异步变化，进程内没有任何写操作能触发写后清缓存，
                        # 走缓存会让每一轮都读到重启前的旧值，轮询永远等不到生效而超时。
                        $biosNow = Get-Rf $script:RfRes.Bios -NoMemo
                        if ($null -ne $biosNow) { $biosAttrsNow = $biosNow.Attributes }
                    } catch { $biosAttrsNow = $null }
                    $remaining = @()
                    foreach ($f in @($patch.Keys)) {
                        $nowValue = Get-AttrSafe -Attributes $biosAttrsNow -Name $f
                        if (-not (Test-AttrPresent -Attributes $biosAttrsNow -Name $f) -or -not (Test-ValueEqual $nowValue $patch[$f])) {
                            $remaining += $f
                        }
                    }
                    $swPoll.Stop()
                    $pollOk = 0
                    if ($remaining.Count -eq 0) { $pollOk = 1 }
                    Write-RfTiming -Step ("reboot:poll#{0}" -f $pollCount) -ElapsedMs $swPoll.ElapsedMilliseconds -Extra @{ remaining = @($remaining).Count; ok = $pollOk; sleepMs = ($RebootPollIntervalSec * 1000) }
                    if ($remaining.Count -eq 0) { $allOk = $true; break }
                }
                $rebootTotalOk = 0
                if ($allOk) { $rebootTotalOk = 1 }
                Write-RfTiming -Step 'verify:reboot-total' -ElapsedMs $wait.ElapsedMilliseconds -Extra @{ ok = $rebootTotalOk; polls = $pollCount }
                if (-not $allOk) {
                    throw ("重启后等待超时（{0} 秒），以下字段仍未生效：{1}" -f $RebootTimeoutSec, ($remaining -join ', '))
                }
                Write-Info '重启后核对通过：回写字段已全部生效。'
            } else {
                Write-Info '设置已提交到 Bios/Settings，需重启后生效。'
                Write-Info ("复核命令：-Action Verify -SnapshotPath `"{0}`"（重启完成后执行）" -f $script:snapshotPathOut)
            }
        }

        # 网络恢复：仅在 -IncludeNetwork -AllowIrreversible 同时给时执行
        $networkPatched = $false
        if ($IncludeNetwork -and $AllowIrreversible) {
            Write-Info '注意：即将恢复 eth1 的地址来源，BMC 当前连接可能中断！'
            $eth1Path = Get-RfEthPath 'eth1'
            $eth1Now = $null
            $eth1ReadFailed = $false
            try {
                $eth1Now = Get-Rf $eth1Path
            } catch {
                $eth1Now = $null
                $eth1ReadFailed = $true
                $null = $script:WarnList.Add(("读取 eth1 失败，已跳过网络来源恢复：{0}" -f $_.Exception.Message))
            }
            if ($eth1ReadFailed) { Write-Info 'eth1 读取失败，网络来源恢复已跳过（见警告）。' }

            $snapOrigin = $null
            if ($null -ne $snap.network -and $null -ne $snap.network.eth1) {
                $snapAddrs = @($snap.network.eth1.ipv4Addresses)
                if ($snapAddrs.Count -gt 0 -and $null -ne $snapAddrs[0].addressOrigin) {
                    $snapOrigin = [string]$snapAddrs[0].addressOrigin
                }
            }
            $curOrigin = $null
            if ($null -ne $eth1Now) {
                $curAddrs = @($eth1Now.IPv4Addresses)
                if ($curAddrs.Count -gt 0 -and $null -ne $curAddrs[0].AddressOrigin) {
                    $curOrigin = [string]$curAddrs[0].AddressOrigin
                }
            }

            if (-not [string]::IsNullOrWhiteSpace($snapOrigin) -and $null -ne $curOrigin -and $snapOrigin -ne $curOrigin) {
                # PATCH 只带 AddressOrigin：真机带地址字段会被 400 IPMI.1.0.DHCPEnabled 拒绝
                $netBody = @{ IPv4Addresses = @(@{ AddressOrigin = $snapOrigin }) } | ConvertTo-Json -Depth 5 -Compress
                $null = Patch-Rf -Path $eth1Path -Json $netBody
                $netField = 'eth1.IPv4Addresses[0].AddressOrigin'
                $null = $script:ChangeList.Add([ordered]@{ field = $netField; expected = $snapOrigin; actual = $curOrigin })
                $null = $script:PatchList.Add($netField)
                $networkPatched = $true
            }

            $null = $script:SkipList.Add([ordered]@{ field = 'eth0'; reason = '网络恢复仅处理 eth1 的 AddressOrigin，eth0 不恢复' })
            $null = $script:SkipList.Add([ordered]@{ field = 'eth1.IPv4Addresses[0].Address'; reason = '地址字段不恢复（真机只读或存在断连风险）' })
            $null = $script:SkipList.Add([ordered]@{ field = 'eth1.IPv4Addresses[0].SubnetMask'; reason = '地址字段不恢复（真机只读或存在断连风险）' })
            $null = $script:SkipList.Add([ordered]@{ field = 'eth1.IPv4Addresses[0].Gateway'; reason = '地址字段不恢复（真机只读或存在断连风险）' })
        }

        # 账号恢复：仅在 -IncludeAccounts -AllowIrreversible 同时给时执行；只还原 RoleId/Enabled，绝不写密码
        $accountsPatched = $false
        if ($IncludeAccounts -and $AllowIrreversible) {
            $accountsPath = '/redfish/v1/AccountService/Accounts'
            if ($null -ne $script:RfRes) {
                $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'Accounts'
                if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) { $accountsPath = [string]$v }
            }
            $curAccounts = @(Get-AccountList)
            foreach ($sa in @($snap.accounts)) {
                if ($null -eq $sa) { continue }
                $userName = [string]$sa.userName
                if ([string]::IsNullOrWhiteSpace($userName)) { continue }
                $cur = @($curAccounts | Where-Object { $_.UserName -eq $userName }) | Select-Object -First 1
                if ($null -eq $cur) {
                    $null = $script:SkipList.Add([ordered]@{ field = ("accounts/{0}" -f $userName); reason = '当前设备无此账号，需手动重建（快照无密码）' })
                    continue
                }
                # 仅组装 RoleId/Enabled，绝不包含 Password
                $body = [ordered]@{}
                $targetRole = ''
                if ($null -ne $sa.roleId) { $targetRole = [string]$sa.roleId }
                if (-not [string]::IsNullOrWhiteSpace($targetRole)) { $body['RoleId'] = $targetRole }
                $targetEnabled = $null
                if ($null -ne $sa.enabled) { $targetEnabled = [bool]$sa.enabled; $body['Enabled'] = $targetEnabled }
                if ($body.Count -eq 0) { continue }
                # 只写差异：RoleId/Enabled 均与当前一致时不发 PATCH
                $sameRole = ([string]$cur.RoleId -eq $targetRole)
                $sameEnabled = ($null -eq $targetEnabled -or ([bool]$cur.Enabled -eq $targetEnabled))
                if ($sameRole -and $sameEnabled) { continue }
                $field = ("accounts/{0}" -f $userName)
                $expectedText = ("RoleId={0},Enabled={1}" -f $targetRole, [string]$targetEnabled)
                $actualText = ("RoleId={0},Enabled={1}" -f [string]$cur.RoleId, [string]$cur.Enabled)
                $null = Patch-Rf -Path ($accountsPath.TrimEnd('/') + '/' + [string]$cur.Id) -Json ($body | ConvertTo-Json -Compress)
                $null = $script:ChangeList.Add([ordered]@{ field = $field; expected = $expectedText; actual = $actualText })
                $null = $script:PatchList.Add($field)
                $accountsPatched = $true
            }
        }

        # 账号/密码策略固定跳过（不可经 Redfish 安全还原）；启用 -IncludeAccounts 时账号角色/状态已按上块还原
        if (-not $IncludeAccounts) {
            $null = $script:SkipList.Add([ordered]@{ field = 'accounts'; reason = '账号/密码不可经 Redfish 安全还原（如需还原角色与启用状态，请加 -IncludeAccounts -AllowIrreversible）' })
        }
        $null = $script:SkipList.Add([ordered]@{ field = 'passwordPolicy'; reason = '账号/密码不可经 Redfish 安全还原' })

        if ($patch.Count -eq 0 -and -not $networkPatched -and -not $accountsPatched) {
            if ($script:ChangeList.Count -eq 0) { Write-Info '当前配置与快照一致，无需恢复。' }
            else { Write-Info '所有差异项均被跳过，未写入设备（详见跳过列表）。' }
        }
        $script:actionCode = 0
    } else {
        # ---- Verify：只读对比当前 Bios.Attributes 与快照基线 ----
        Assert-SerialMatch -Expected ([string]$snap.server.serialNumber) -Current ([string]$sysInfo.SerialNumber)

        $biosRead = Get-RfWithEtag $script:RfRes.Bios
        $curAttrs = $null
        if ($null -ne $biosRead.Doc) { $curAttrs = $biosRead.Doc.Attributes }

        foreach ($p in @($snap.bios.attributes.PSObject.Properties)) {
            $field = [string]$p.Name
            $expected = $p.Value
            $actual = $null
            if (Test-AttrPresent -Attributes $curAttrs -Name $field) {
                $actual = Get-AttrSafe -Attributes $curAttrs -Name $field
            }
            if (-not (Test-ValueEqual $actual $expected)) {
                $null = $script:ChangeList.Add([ordered]@{ field = $field; expected = $expected; actual = $actual })
            }
        }

        # 附加信息：当前 Settings 与快照 settings 的待生效差异（不影响退出码）
        if ($null -ne $snap.settings -and $null -ne $snap.settings.attributes) {
            try {
                $st = Get-Rf $script:RfRes.BiosSettings
                $stAttrs = $null
                if ($null -ne $st) { $stAttrs = $st.Attributes }
                if ($null -ne $stAttrs) {
                    $pending = @()
                    foreach ($p in @($snap.settings.attributes.PSObject.Properties)) {
                        $pendingActual = Get-AttrSafe -Attributes $stAttrs -Name ([string]$p.Name)
                        if (-not (Test-ValueEqual $pendingActual $p.Value)) { $pending += [string]$p.Name }
                    }
                    if ($pending.Count -gt 0) {
                        $null = $script:WarnList.Add(("仍有 {0} 项待生效差异（重启后生效）：{1}" -f $pending.Count, ($pending -join ', ')))
                    }
                }
            } catch {
                $null = $script:WarnList.Add("待生效设置读取失败：$($_.Exception.Message)")
            }
        }

        if ($script:ChangeList.Count -gt 0) {
            Write-Info ("发现 {0} 项差异（当前生效值与快照不一致）。" -f $script:ChangeList.Count)
            $script:actionCode = 2
        } else {
            Write-Info '配置与快照一致。'
            $script:actionCode = 0
        }
    }
} catch {
    if ($_.Exception.Data['PsiStop']) {
        # Stop-WithResult 已经写好 result.json，这里只把退出码回传给调用方
        $script:PsiActionResult = [int]$_.Exception.Data['PsiStopCode']
        return
    }
    $script:errorText = $_.Exception.Message
    $script:actionCode = 1
}

Send-PsiProgress -Type 'stage' -Stage 'done'
Write-BiosResult -Code $script:actionCode
$script:PsiActionResult = $script:actionCode
return
}

# ---- 执行守卫 ----
# host 模式（Session-Host.ps1 已置 $script:PsiHostLoad）：只定义函数，不执行主流程、不 exit，
# 否则会把常驻进程带走；CLI 单独 -File 运行时走原来的路径，退出码/标准输出/结果文件逐字不变。
if (-not $script:PsiHostLoad) {
    # CLI 没有管道：取消钩子恒为 $false、进度事件丢弃（host 模式下由 Session-Host.ps1 提供同名函数，此处不覆盖）
    function Test-PsiCancelRequested { return $false }
    function Send-PsiProgress { param([string]$Type, [string]$Stage, $Data) }
    Invoke-BiosSnapshotAction @PSBoundParameters
    exit $script:PsiActionResult
}
