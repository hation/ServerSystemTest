# scripts/H3C-Config.ps1
# H3C 配置 GUI 编排脚本：Preview（只读预演）/ Apply（写入）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Config.ps1 `
#       -Action Preview [-ConfigPath <json>] [-Base <url>] -User admin [-Pass <pwd>] [-PasswordFile <json>] `
#       [-Brand <name>] [-MapPath <json>] [-Json] [-OutDir <dir>]
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Config.ps1 `
#       -Action Apply -ConfigPath <json> -BackupPath <snapshot json> [-Reboot] [-Yes] [-Base <url>] `
#       -User admin [-Pass <pwd>] [-PasswordFile <json>] [-Brand <name>] [-MapPath <json>] [-Json] [-OutDir <dir>]
#
# Preview：
#   - 连接 HDM 后读取 BIOS 当前值/待生效值、eth1 网络、NetworkProtocol、账号列表；
#   - 返回全量 catalog 行（BIOS 取 bios-targets.json 按 field 去重、网络取 bmc_network[0]、
#     协议取 network_protocol）；账号行仅来自 -ConfigPath；
#   - -ConfigPath 可省略（登录/只读场景）：此时所有行 target 为空、verdict=不写入；
#   - 全程只读（仅 GET，连接时的认证除外），绝不发 PATCH/POST。
#
# Apply：
#   - 必须传 -ConfigPath 与 -BackupPath（GUI 先运行 H3C-Bios-Snapshot.ps1 -Action Snapshot 生成）；
#     -BackupPath 不存在 → exit 1，不写入；
#   - 写入顺序：BIOS（逐字段 PATCH Bios/Settings）→ 网络（仅 AddressOrigin）→ 协议 → 账号；
#   - 只写 apply=true 的行；needs-confirm/unsupported/不允许值不写并记录原因；BootOrder 只读；
#   - 单项失败记录该行失败并继续；-Reboot 或配置 JSON reboot=true 时在写入后发 ForceRestart。
#
# 结果 JSON：{ success, action, code, backupPath, server{serialNumber,model,biosVersion}, rows[],
#             patched[], accounts[{username,action}], reboot, dhcpSwitch{interface,mac,serialNumber}, warnings[], error }
# 退出码：0 成功（含逐行失败）；1 参数/连接/读写错误；3 安全护栏拦截。
#
# 注：lib 顶层会重置同名 $Base 变量（dot-source 后），先保存 $paramBase 再恢复。

[CmdletBinding()]
param(
    [ValidateSet('Preview', 'Apply')][string]$Action = 'Preview',
    [string]$ConfigPath,
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$PasswordFile,
    [string]$Brand,
    [string]$MapPath,
    [switch]$Reboot,
    [switch]$Yes,
    [switch]$Json,
    [string]$OutDir,
    [string]$BackupPath,
    [int]$RebootTimeoutSec = 900
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# lib 顶层 $script:Base 与脚本 param $Base 同名同作用域，dot-source 前先保存后恢复
$paramBase = $Base
. "$PSScriptRoot\H3C-Redfish-Lib.ps1"
$Base = $paramBase

$script:actionCode = 1
$script:errorText = $null
$script:serverOut = $null
$script:RowList = New-Object System.Collections.ArrayList
$script:WarnList = New-Object System.Collections.ArrayList
# Apply 结果字段（Preview 时保持空值）
$script:BackupPathOut = $null
$script:PatchList = New-Object System.Collections.ArrayList
$script:AccountOutList = New-Object System.Collections.ArrayList
$script:RebootOut = $false
$script:DhcpSwitchOut = $null

# ---- 通用工具 ----

# SecureString → 明文（内存中即时使用，不落盘）
function Get-PlainText {
    param([System.Security.SecureString]$Secure)
    if ($null -eq $Secure) { return '' }
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# 普通提示：-Json 时抑制，保证 stdout 只有一个 JSON 对象
function Write-Info {
    param([string]$Text)
    if (-not $script:Json) { Write-Host $Text }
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

function Test-PropPresent {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $false }
    return ($null -ne $Object.PSObject.Properties[$Name])
}

# 目标值/勾选读取：缺省 apply=true（GUI 契约里 apply 表示用户勾选）
function Get-BoolOrDefault {
    param($Object, [string]$Name, [bool]$Default = $true)
    if (-not (Test-PropPresent $Object $Name)) { return $Default }
    return [bool]$Object.$Name
}

function Get-TextOrDefault {
    param($Object, [string]$Name, [string]$Default = '')
    if (-not (Test-PropPresent $Object $Name)) { return $Default }
    $v = $Object.$Name
    if ($null -eq $v) { return $Default }
    return [string]$v
}

# 协议目标值严格解析：仅接受 JSON 布尔或精确字符串 Enabled/Disabled/true/false；
# 其它值（如 'false' 经 [bool] 会被误判为 true）一律判为非法，调用方不得写入。
function ConvertTo-ProtocolBool {
    param($Value)
    if ($Value -is [bool]) {
        return [pscustomobject]@{ Ok = $true; Value = [bool]$Value }
    }
    if ($Value -is [string]) {
        $text = [string]$Value
        if ($text -ceq 'true' -or $text -ceq 'Enabled') { return [pscustomobject]@{ Ok = $true; Value = $true } }
        if ($text -ceq 'false' -or $text -ceq 'Disabled') { return [pscustomobject]@{ Ok = $true; Value = $false } }
    }
    return [pscustomobject]@{ Ok = $false; Value = $false }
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

# Manager 资源基路径：优先统一资源解析的 ManagerId，缺失时回退 1。
function Get-RfManagerPath {
    $mgrId = [string]$script:RfRes.ManagerId
    if ([string]::IsNullOrWhiteSpace($mgrId)) { $mgrId = '1' }
    return ('/redfish/v1/Managers/' + $mgrId)
}

# 清单路径：显式路径（含 cwd 相对）优先 → 脚本同目录同名文件回退
function Resolve-ManifestPath {
    param([string]$Path)
    if (-not [string]::IsNullOrWhiteSpace($Path) -and (Test-Path -LiteralPath $Path -PathType Leaf)) { return $Path }
    $cand = $null
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $cand = Join-Path $PSScriptRoot (Split-Path -Leaf $Path)
        if (Test-Path -LiteralPath $cand -PathType Leaf) { return $cand }
    }
    if ([string]::IsNullOrWhiteSpace($cand)) { throw "清单文件不存在：$Path" }
    throw "清单文件不存在：$Path（也尝试过 $cand）"
}

# 服务器标识：Systems 优先，SN 缺失回退 Chassis；读取失败不中止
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
    return [ordered]@{ serialNumber = $sn; model = $model; biosVersion = $biosVer }
}

# 注册表默认值（仅用于展示 default 列；缺失返回空串）
function Get-BiosDefaultValues {
    $map = @{}
    $reg = $null
    try { $reg = Get-BiosRegistry } catch { $reg = $null }
    if ($null -eq $reg -or $null -eq $reg.RegistryEntries) { return $map }
    $attrs = $reg.RegistryEntries.Attributes
    if ($null -eq $attrs) { return $map }
    if ($attrs -is [System.Array]) {
        foreach ($a in @($attrs)) {
            if ($null -eq $a -or $null -eq $a.AttributeName) { continue }
            $dv = $a.DefaultValue
            if ($null -ne $dv) { $map[[string]$a.AttributeName] = [string]$dv }
        }
        return $map
    }
    foreach ($p in @($attrs.PSObject.Properties)) {
        $dv = $null
        if ($null -ne $p.Value) { $dv = $p.Value.DefaultValue }
        if ($null -ne $dv) { $map[[string]$p.Name] = [string]$dv }
    }
    return $map
}

# 允许值：注册表优先，缺失回退内置参考表
function Get-AllowedForField {
    param([string]$Field)
    $reg = @(Get-AllowedValues -Name $Field)
    if ($reg.Count -gt 0) { return @($reg) }
    return @(Get-ReferenceAllowed -Name $Field)
}

# 展示用允许值：注册表 + 参考表合并去重
function Get-ValuesForDisplay {
    param([string]$Field)
    $list = @(Get-AllowedValues -Name $Field) + @(Get-ReferenceAllowed -Name $Field)
    $out = @()
    foreach ($v in $list) {
        if ($null -eq $v) { continue }
        if (-not ($out -contains [string]$v)) { $out += [string]$v }
    }
    return $out
}

function Add-Row {
    param(
        [string]$Type,
        [string]$Key,
        [string]$Label,
        [string]$Group,
        [string]$Field,
        [string]$Current,
        [string]$Target,
        [bool]$Apply,
        $Values,
        [string]$Default,
        [bool]$Risky,
        [string]$Verdict,
        [string]$Note
    )
    $null = $script:RowList.Add([ordered]@{
        type    = $Type
        key     = $Key
        label   = $Label
        group   = $Group
        field   = $Field
        current = $Current
        target  = $Target
        apply   = $Apply
        values  = @($Values)
        default = $Default
        risky   = $Risky
        verdict = $Verdict
        note    = $Note
    })
}

# ---- 配置合并 ----

# 读目标配置 JSON（-ConfigPath 可省略）；解析失败 throw
function Read-ConfigDoc {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "配置 JSON 不存在：$Path"
    }
    $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    $doc = $null
    try { $doc = $raw | ConvertFrom-Json } catch {
        throw "配置 JSON 解析失败：$Path（$($_.Exception.Message)）"
    }
    if ($null -eq $doc) { throw "配置内容为空：$Path" }
    return $doc
}

# ---- 输出 ----

function Write-Summary {
    param($Result)
    $statusText = if ($Result.code -eq 0) { '成功' } elseif ($Result.code -eq 3) { '被安全护栏拦截' } else { '失败' }
    Write-Host ''
    Write-Host ("=== H3C 配置（{0}）===" -f $Result.action)
    Write-Host ("结果：{0}（退出码 {1}）" -f $statusText, $Result.code)
    if ($null -ne $Result.server) {
        Write-Host ("服务器：SN {0} / {1} / BIOS {2}" -f $Result.server.serialNumber, $Result.server.model, $Result.server.biosVersion)
    }
    $rows = @($Result.rows)
    if ($rows.Count -gt 0) {
        foreach ($r in $rows) {
            Write-Host ("  [{0}] {1}/{2}（{3}）：当前={4} 目标={5}" -f $r.verdict, $r.group, $r.label, $r.field, $r.current, $r.target)
        }
        Write-Host '--- 汇总（按判定分组）---'
        $rows | Group-Object verdict | Sort-Object Name | ForEach-Object {
            Write-Host ("  {0}：{1} 项" -f $_.Name, $_.Count)
        }
    }
    if (@($Result.patched).Count -gt 0) {
        Write-Host ("已写入：{0}" -f (@($Result.patched) -join ', '))
    }
    if (@($Result.accounts).Count -gt 0) {
        foreach ($a in @($Result.accounts)) {
            Write-Host ("  账号 {0}：{1}" -f $a.username, $a.action)
        }
    }
    if ($null -ne $Result.dhcpSwitch) {
        Write-Host ("DHCP 切换：接口 {0} / MAC {1} / SN {2}" -f $Result.dhcpSwitch.interface, $Result.dhcpSwitch.mac, $Result.dhcpSwitch.serialNumber)
    }
    if ($Result.reboot) { Write-Host '已发出重启指令（ForceRestart）' }
    if (@($Result.warnings).Count -gt 0) {
        Write-Host ("警告：{0} 项" -f @($Result.warnings).Count)
        foreach ($w in @($Result.warnings)) { Write-Host ("  {0}" -f $w) }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Result.error)) {
        Write-Host ("错误：{0}" -f $Result.error)
    }
}

function Write-ConfigResult {
    param([int]$Code)
    try {
        $errorValue = $null
        if (-not [string]::IsNullOrWhiteSpace([string]$script:errorText)) { $errorValue = [string]$script:errorText }
        $result = [ordered]@{
            success    = [bool]($Code -eq 0)
            action     = [string]$Action
            code       = [int]$Code
            backupPath = $script:BackupPathOut
            server     = $script:serverOut
            rows       = @($script:RowList.ToArray())
            patched    = @($script:PatchList.ToArray())
            accounts   = @($script:AccountOutList.ToArray())
            reboot     = [bool]$script:RebootOut
            dhcpSwitch = $script:DhcpSwitchOut
            warnings   = @($script:WarnList.ToArray())
            error      = $errorValue
        }
        $payload = $result | ConvertTo-Json -Depth 10 -Compress
        if ($script:Json) { Write-Output $payload }
        if (-not [string]::IsNullOrWhiteSpace([string]$OutDir)) {
            $dir = [string]$OutDir
            if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
            [IO.File]::WriteAllText((Join-Path $dir 'result.json'), $payload, (New-Object System.Text.UTF8Encoding($true)))
        }
        if (-not $script:Json) { Write-Summary -Result $result }
    } catch {
        Write-Host ("警告：结果输出/落盘失败（{0}），已保留原退出码 {1}" -f $_.Exception.Message, $Code)
    }
}

# ---- catalog 构建 ----

function Build-Catalog {
    param($Manifest, $Config)

    # 1) BIOS 当前值 / 待生效值
    $biosDoc = Get-Rf $script:RfRes.Bios
    if ($null -eq $biosDoc -or $null -eq $biosDoc.Attributes) {
        throw '读取 Bios.Attributes 失败，无法构建配置项'
    }
    $current = $biosDoc.Attributes
    $settingsAttrs = $null
    if (-not [string]::IsNullOrWhiteSpace([string]$script:RfRes.BiosSettings)) {
        try {
            $st = Get-Rf $script:RfRes.BiosSettings
            if ($null -ne $st) { $settingsAttrs = $st.Attributes }
        } catch {
            $null = $script:WarnList.Add("读取 Bios/Settings 失败（仅用当前值判定）：$($_.Exception.Message)")
        }
    }
    $defaults = Get-BiosDefaultValues

    # 2) 网络 / 协议当前值
    $eth1 = $null
    try { $eth1 = Get-Rf (Get-RfEthPath 'eth1') } catch {
        $null = $script:WarnList.Add("读取 eth1 失败：$($_.Exception.Message)")
    }
    $np = $null
    try { $np = Get-Rf ((Get-RfManagerPath) + '/NetworkProtocol') } catch {
        $null = $script:WarnList.Add("读取 NetworkProtocol 失败：$($_.Exception.Message)")
    }

    # 3) 账号当前列表（只读，不读密码）
    $accounts = @()
    try { $accounts = @(Get-AccountList) } catch {
        $null = $script:WarnList.Add("账号列表读取失败：$($_.Exception.Message)")
    }

    # 4) 目标配置索引（无 -ConfigPath 时全为空）
    $biosCfg = @{}
    $netCfg = @{}
    $protoCfg = @{}
    $accCfg = @()
    if ($null -ne $Config) {
        foreach ($b in @($Config.bios)) {
            if ($null -eq $b) { continue }
            $f = Get-TextOrDefault $b 'field'
            if ([string]::IsNullOrWhiteSpace($f)) { continue }
            if (-not $biosCfg.ContainsKey($f)) { $biosCfg[$f] = $b }
        }
        foreach ($n in @($Config.network)) {
            if ($null -eq $n) { continue }
            $i = Get-TextOrDefault $n 'interface'
            if ([string]::IsNullOrWhiteSpace($i)) { continue }
            if (-not $netCfg.ContainsKey($i)) { $netCfg[$i] = $n }
        }
        foreach ($p in @($Config.protocol)) {
            if ($null -eq $p) { continue }
            $name = Get-TextOrDefault $p 'protocol'
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            if (-not $protoCfg.ContainsKey($name)) { $protoCfg[$name] = $p }
        }
        $accCfg = @($Config.accounts)
    }

    # ---- BIOS 行：按 field 去重，首行优先（label/note） ----
    $seenFields = @{}
    foreach ($item in @($Manifest.bios)) {
        if ($null -eq $item) { continue }
        $field = [string]$item.field
        if ([string]::IsNullOrWhiteSpace($field)) { continue }
        if ($seenFields.ContainsKey($field)) { continue }
        $seenFields[$field] = $true

        $key = [string]$item.key
        $label = if (Test-PropPresent $item 'label') { [string]$item.label } else { $key }
        $itemNote = ''
        if (Test-PropPresent $item 'note') { $itemNote = [string]$item.note }
        $itemStatus = Get-TextOrDefault $item 'status'
        $noteParts = @()
        if ($itemNote) { $noteParts += $itemNote }

        # BootOrder 是复合只读行：USB 归 Hard Disk 类，不参与写入
        if ($field -eq 'BootOrder') {
            $parts = @()
            foreach ($n in 1..4) {
                $v = Get-AttrSafe $current ("BootOrder" + $n)
                if ($null -eq $v) { $v = '' }
                $parts += [string]$v
            }
            $curText = ($parts -join '>')
            # 目标值仅用于展示，apply 恒为 false（Apply 不写该行）
            $targetText = ''
            if ($biosCfg.ContainsKey($field)) { $targetText = Get-TextOrDefault $biosCfg[$field] 'target' }
            $noteParts += '只读展示行，不参与写入'
            Add-Row -Type 'bios' -Key $key -Label $label -Group 'BIOS' -Field $field `
                -Current $curText -Target $targetText -Apply $false -Values @() -Default '' -Risky $false `
                -Verdict '不写入' -Note ($noteParts -join '；')
            continue
        }

        $hasField = Test-AttrPresent -Attributes $current -Name $field
        $curVal = Get-AttrSafe $current $field
        $curText = if ($null -eq $curVal) { '' } else { [string]$curVal }
        $values = @(Get-ValuesForDisplay $field)
        $defaultText = ''
        if ($defaults.ContainsKey($field)) { $defaultText = [string]$defaults[$field] }

        $target = ''
        $apply = $false
        $verdict = '不写入'

        if ($biosCfg.ContainsKey($field)) {
            $cfg = $biosCfg[$field]
            $target = Get-TextOrDefault $cfg 'target'
            $apply = Get-BoolOrDefault $cfg 'apply' $true

            if ($itemStatus -eq 'needs-confirm') {
                $verdict = '跳过-待确认'
                $noteParts += '品牌映射待确认，不写入'
            } elseif ($itemStatus -eq 'unsupported') {
                $verdict = '跳过-不支持'
                $noteParts += '品牌不支持该配置项，不写入'
            } elseif (-not $apply) {
                $verdict = '不写入'
            } elseif (-not $hasField) {
                $verdict = '错误'
                $noteParts += "当前 BIOS Attributes 无字段 $field，无法写入"
            } else {
                $allowed = @(Get-AllowedForField $field)
                if ($allowed.Count -gt 0 -and -not ($allowed -contains $target)) {
                    $verdict = '跳过-不允许值'
                    $noteParts += ("目标值 {0} 不在允许值内：{1}" -f $target, ($allowed -join ' | '))
                } elseif ($curText -ieq $target) {
                    $verdict = '已满足'
                } else {
                    $verdict = '将修改'
                    $pending = Get-AttrSafe $settingsAttrs $field
                    if ($null -ne $pending -and ([string]$pending) -ieq $target) {
                        $noteParts += '待生效值已为目标值，重启后生效'
                    }
                }
            }
        }

        Add-Row -Type 'bios' -Key $key -Label $label -Group 'BIOS' -Field $field `
            -Current $curText -Target $target -Apply $apply -Values $values -Default $defaultText -Risky $false `
            -Verdict $verdict -Note ($noteParts -join '；')
    }

    # ---- 网络行：仅 bmc_network[0] ----
    $bm = @($Manifest.bmc_network)
    if ($bm.Count -gt 0 -and $null -ne $bm[0]) {
        $bm0 = $bm[0]
        $iface = Get-TextOrDefault $bm0 'interface' 'eth1'
        $key = Get-TextOrDefault $bm0 'key' 'bmc_ip_source'
        $label = if (Test-PropPresent $bm0 'label') { [string]$bm0.label } else { $key }
        $curOrigin = ''
        if ($null -ne $eth1) {
            $addrs = @($eth1.IPv4Addresses)
            if ($addrs.Count -gt 0 -and $null -ne $addrs[0].AddressOrigin) { $curOrigin = [string]$addrs[0].AddressOrigin }
        }
        $noteParts = @('切换地址来源可能导致 BMC 断连；只写入 AddressOrigin（Static/DHCP）')
        $target = ''
        $apply = $false
        $verdict = '不写入'
        if ($netCfg.ContainsKey($iface)) {
            $cfg = $netCfg[$iface]
            $target = Get-TextOrDefault $cfg 'addressOrigin'
            $apply = Get-BoolOrDefault $cfg 'apply' $true
            if (-not $apply) {
                $verdict = '不写入'
            } elseif ($null -eq $eth1) {
                $verdict = '错误'
                $noteParts += 'eth1 资源不可读'
            } elseif (-not (@('Static', 'DHCP') -contains $target)) {
                $verdict = '跳过-不允许值'
                $noteParts += ("目标值 {0} 不在允许值内：Static | DHCP" -f $target)
            } elseif ($curOrigin -ieq $target) {
                $verdict = '已满足'
            } else {
                $verdict = '将修改'
            }
        }
        Add-Row -Type 'network' -Key $key -Label $label -Group '网络' -Field 'AddressOrigin' `
            -Current $curOrigin -Target $target -Apply $apply -Values @('Static', 'DHCP') -Default '' -Risky $true `
            -Verdict $verdict -Note ($noteParts -join '；')
    }

    # ---- 协议行：network_protocol（IPMI / KVMIP，目标为布尔） ----
    foreach ($item in @($Manifest.network_protocol)) {
        if ($null -eq $item) { continue }
        $proto = Get-TextOrDefault $item 'protocol'
        if ([string]::IsNullOrWhiteSpace($proto)) { continue }
        $key = Get-TextOrDefault $item 'key' $proto
        $label = if (Test-PropPresent $item 'label') { [string]$item.label } else { $proto }
        $noteParts = @()
        if (Test-PropPresent $item 'note') { $noteParts += [string]$item.note }

        $curBool = $null
        if ($null -ne $np -and $null -ne $np.$proto -and $null -ne $np.$proto.ProtocolEnabled) {
            $curBool = [bool]$np.$proto.ProtocolEnabled
        }
        $curText = ''
        if ($null -ne $curBool) { if ($curBool) { $curText = 'Enabled' } else { $curText = 'Disabled' } }

        $target = ''
        $apply = $false
        $verdict = '不写入'
        if ($protoCfg.ContainsKey($proto)) {
            $cfg = $protoCfg[$proto]
            $apply = Get-BoolOrDefault $cfg 'apply' $true
            $hasTarget = Test-PropPresent $cfg 'target'
            $parsed = [pscustomobject]@{ Ok = $false; Value = $false }
            if ($hasTarget) { $parsed = ConvertTo-ProtocolBool $cfg.target }
            if ($parsed.Ok) {
                if ([bool]$parsed.Value) { $target = 'Enabled' } else { $target = 'Disabled' }
            } elseif ($hasTarget) {
                $target = [string]$cfg.target
            }
            if (-not $apply) {
                $verdict = '不写入'
            } elseif (-not $hasTarget) {
                $verdict = '错误'
                $noteParts += '未提供协议目标值，不写入'
            } elseif (-not $parsed.Ok) {
                $verdict = '错误'
                $noteParts += ("目标值 {0} 无法解析为布尔（仅接受 true/false/Enabled/Disabled），不写入" -f $target)
            } elseif ($null -eq $curBool) {
                $verdict = '错误'
                $noteParts += 'NetworkProtocol 资源不可读或缺少该协议'
            } elseif ($curBool -eq [bool]$parsed.Value) {
                $verdict = '已满足'
            } else {
                $verdict = '将修改'
            }
        }
        Add-Row -Type 'protocol' -Key $key -Label $label -Group '协议' -Field ($proto + '.ProtocolEnabled') `
            -Current $curText -Target $target -Apply $apply -Values @('Enabled', 'Disabled') -Default '' -Risky $false `
            -Verdict $verdict -Note ($noteParts -join '；')
    }

    # ---- 账号行：仅来自 -ConfigPath；target 用掩码，绝不回显密码 ----
    foreach ($a in @($accCfg)) {
        if ($null -eq $a) { continue }
        $username = Get-TextOrDefault $a 'username'
        if ([string]::IsNullOrWhiteSpace($username)) { continue }
        $exists = $false
        foreach ($cur in $accounts) {
            if ($null -ne $cur -and [string]$cur.UserName -ieq $username) { $exists = $true; break }
        }
        $curText = if ($exists) { '已存在' } else { '不存在' }
        $target = '已设置'
        $apply = Get-BoolOrDefault $a 'apply' $true
        $password = Get-TextOrDefault $a 'password'
        $noteParts = @('密码不回显、不落日志；存在则重置，不存在则创建')
        if ([string]::IsNullOrWhiteSpace($password)) {
            $apply = $false
            $verdict = '跳过-待确认'
            $noteParts += '未提供密码，不写入'
        } elseif (-not $apply) {
            $verdict = '不写入'
        } else {
            $verdict = '将修改'
        }
        Add-Row -Type 'account' -Key $username -Label $username -Group '账号' -Field 'accounts' `
            -Current $curText -Target $target -Apply $apply -Values @() -Default '' -Risky $false `
            -Verdict $verdict -Note ($noteParts -join '；')
    }
}

# ---- Apply（写入）----

# 更新行判定与备注（失败原因只追加到 note，不改变既有字段名）
function Update-RowOutcome {
    param($Row, [string]$Verdict, [string]$NoteSuffix = '')
    if ($null -eq $Row) { return }
    $Row.verdict = $Verdict
    if (-not [string]::IsNullOrWhiteSpace($NoteSuffix)) {
        $existing = [string]$Row.note
        if ([string]::IsNullOrWhiteSpace($existing)) { $Row.note = $NoteSuffix }
        else { $Row.note = $existing + '；' + $NoteSuffix }
    }
}

# BIOS：只写 verdict=将修改 的行；一个字段一次 PATCH；单项失败记录并继续
function Invoke-BiosWrites {
    $path = [string]$script:RfRes.BiosSettings
    if ([string]::IsNullOrWhiteSpace($path)) { throw '无法确定 Bios/Settings 路径（统一资源解析失败）' }
    foreach ($row in @($script:RowList.ToArray())) {
        if ([string]$row.type -ne 'bios') { continue }
        if ([string]$row.verdict -ne '将修改') { continue }
        $field = [string]$row.field
        $target = [string]$row.target
        $body = @{ Attributes = @{ $field = $target } } | ConvertTo-Json -Compress -Depth 5
        try {
            $null = Patch-Rf -Path $path -Json $body
            Update-RowOutcome $row '已写入'
            $null = $script:PatchList.Add($field)
            Write-Info ("[BIOS] {0}：{1} → {2} 已写入" -f $field, $row.current, $target)
        } catch {
            $reason = [string]$_.Exception.Message
            Update-RowOutcome $row '失败' ("写入失败：{0}" -f $reason)
            $null = $script:WarnList.Add(("[BIOS] {0} 写入失败：{1}" -f $field, $reason))
            Write-Info ("[BIOS] {0} 写入失败：{1}" -f $field, $reason)
        }
    }
}

# 网络：只 PATCH AddressOrigin（带地址字段会被真机 400 IPMI.1.0.DHCPEnabled）；
# 切换前把目标网口 MAC 与整机 SN 记入 dhcpSwitch，供 GUI 扫描/重连。
function Invoke-NetworkWrites {
    $row = $null
    foreach ($r in @($script:RowList.ToArray())) {
        if ([string]$r.type -eq 'network' -and [string]$r.verdict -eq '将修改') { $row = $r; break }
    }
    if ($null -eq $row) { return }

    $ethPath = Get-RfEthPath 'eth1'
    $target = [string]$row.target
    $current = [string]$row.current
    $mac = ''
    try {
        $eth = Get-Rf $ethPath
        if ($null -ne $eth -and $null -ne $eth.MACAddress) { $mac = [string]$eth.MACAddress }
    } catch {
        $null = $script:WarnList.Add(("读取 eth1 MAC 失败：{0}" -f $_.Exception.Message))
    }
    if ($target -ieq 'DHCP' -or $current -ieq 'DHCP') {
        $script:DhcpSwitchOut = [ordered]@{
            interface    = 'eth1'
            mac          = $mac
            serialNumber = [string]$script:serverOut.serialNumber
        }
    }

    $body = @{ IPv4Addresses = @(@{ AddressOrigin = $target }) } | ConvertTo-Json -Depth 5 -Compress
    try {
        $null = Patch-Rf -Path $ethPath -Json $body
        Update-RowOutcome $row '已写入'
        $null = $script:PatchList.Add('eth1.IPv4Addresses[0].AddressOrigin')
        Write-Info ("[网络] eth1.AddressOrigin：{0} → {1} 已写入" -f $current, $target)
    } catch {
        $reason = [string]$_.Exception.Message
        Update-RowOutcome $row '失败' ("写入失败：{0}" -f $reason)
        $null = $script:WarnList.Add(("[网络] eth1.AddressOrigin 写入失败：{0}" -f $reason))
        Write-Info ("[网络] eth1.AddressOrigin 写入失败：{0}" -f $reason)
    }
}

# 协议：PATCH Managers/<id>/NetworkProtocol {<Protocol>:{ProtocolEnabled:<bool>}}
function Invoke-ProtocolWrites {
    $path = (Get-RfManagerPath) + '/NetworkProtocol'
    foreach ($row in @($script:RowList.ToArray())) {
        if ([string]$row.type -ne 'protocol') { continue }
        if ([string]$row.verdict -ne '将修改') { continue }
        $field = [string]$row.field
        $suffix = '.ProtocolEnabled'
        $proto = $field
        if ($field.EndsWith($suffix, [StringComparison]::OrdinalIgnoreCase)) {
            $proto = $field.Substring(0, $field.Length - $suffix.Length)
        }
        if ([string]::IsNullOrWhiteSpace($proto)) {
            Update-RowOutcome $row '失败' '无法解析协议名'
            continue
        }
        $enabled = ([string]$row.target -ieq 'Enabled')
        $body = @{ $proto = @{ ProtocolEnabled = $enabled } } | ConvertTo-Json -Compress -Depth 5
        try {
            $null = Patch-Rf -Path $path -Json $body
            Update-RowOutcome $row '已写入'
            $null = $script:PatchList.Add($field)
            Write-Info ("[协议] {0}：{1} 已写入" -f $proto, $row.target)
        } catch {
            $reason = [string]$_.Exception.Message
            Update-RowOutcome $row '失败' ("写入失败：{0}" -f $reason)
            $null = $script:WarnList.Add(("[协议] {0} 写入失败：{1}" -f $proto, $reason))
            Write-Info ("[协议] {0} 写入失败：{1}" -f $proto, $reason)
        }
    }
}

# 账号：先关密码复杂度一次，再逐账号按最小长度预校验 + Ensure-Account；密码绝不落结果/日志
function Invoke-AccountWrites {
    param($Config)
    $targets = @()
    foreach ($a in @($Config.accounts)) {
        if ($null -eq $a) { continue }
        if ([string]::IsNullOrWhiteSpace((Get-TextOrDefault $a 'username'))) { continue }
        if (-not (Get-BoolOrDefault $a 'apply' $true)) { continue }
        if ([string]::IsNullOrWhiteSpace((Get-TextOrDefault $a 'password'))) { continue }
        $targets += $a
    }
    if ($targets.Count -eq 0) { return }

    $complexityOk = Disable-PasswordComplexity
    if (-not $complexityOk) {
        $detail = ''
        if (-not [string]::IsNullOrWhiteSpace([string]$script:LastComplexityManualSteps)) { $detail = [string]$script:LastComplexityManualSteps }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$script:LastComplexityError)) { $detail = [string]$script:LastComplexityError }
        if (-not [string]::IsNullOrWhiteSpace($detail)) {
            $null = $script:WarnList.Add("密码复杂度校验未关闭：$detail")
        }
    }
    $pwMin = Get-PasswordMinLength

    foreach ($a in $targets) {
        $uname = Get-TextOrDefault $a 'username'
        $pw = Get-TextOrDefault $a 'password'
        $roleId = Get-TextOrDefault $a 'roleId'
        $row = $null
        foreach ($r in @($script:RowList.ToArray())) {
            if ([string]$r.type -eq 'account' -and [string]$r.key -ieq $uname) { $row = $r; break }
        }
        if ($pw.Length -lt $pwMin) {
            Update-RowOutcome $row '失败' ("密码长度不足（{0} 位 < 策略要求至少 {1} 位），未提交" -f $pw.Length, $pwMin)
            $null = $script:AccountOutList.Add([ordered]@{ username = $uname; action = 'failed' })
            $null = $script:WarnList.Add(("[账号] {0} 密码长度不足（{1} 位 < 至少 {2} 位），未提交" -f $uname, $pw.Length, $pwMin))
            Write-Info ("[账号] {0} 失败：密码长度不足（{1} 位 < 至少 {2} 位），未提交" -f $uname, $pw.Length, $pwMin)
            continue
        }
        try {
            $action = Ensure-Account -Username $uname -Password $pw -RoleId $roleId
            if ($action -eq 'manual') {
                $manual = [string]$script:LastAccountManualSteps
                if ([string]::IsNullOrWhiteSpace($manual)) { $manual = "请通过 BMC Web 手动创建用户 $uname" }
                Update-RowOutcome $row '跳过' $manual
                $null = $script:AccountOutList.Add([ordered]@{ username = $uname; action = 'manual' })
                Write-Info ("[账号] {0}：已跳过；{1}" -f $uname, $manual)
            } else {
                Update-RowOutcome $row '已写入'
                $null = $script:AccountOutList.Add([ordered]@{ username = $uname; action = [string]$action })
                $null = $script:PatchList.Add(("accounts/{0}" -f $uname))
                Write-Info ("[账号] {0}：{1} 成功" -f $uname, $action)
                # Basic 模式下改 admin 密码后旧凭据立即失效，需用新密码重连（不输出密码）
                if ($uname -ieq 'admin' -and $script:AuthMode -eq 'Basic') {
                    try {
                        Connect-HDM -Base $script:Base -User $script:BaseUser -Pass $pw
                        Write-Info '[账号] admin 密码已重置，已用新密码重新连接'
                    } catch {
                        $null = $script:WarnList.Add(("[账号] admin 改密后重连失败：{0}" -f $_.Exception.Message))
                    }
                }
            }
        } catch {
            $reason = [string]$_.Exception.Message
            Update-RowOutcome $row '失败' $reason
            $null = $script:AccountOutList.Add([ordered]@{ username = $uname; action = 'failed' })
            $null = $script:WarnList.Add(("[账号] {0} 写入失败：{1}" -f $uname, $reason))
            Write-Info ("[账号] {0} 写入失败：{1}" -f $uname, $reason)
        }
    }
}

# 配置 JSON 的 reboot：仅接受 JSON 布尔 true/false；缺失或其它类型按 false。
function Test-ConfigReboot {
    param($Config)
    if ($null -eq $Config) { return $false }
    $prop = $Config.PSObject.Properties['reboot']
    if ($null -eq $prop) { return $false }
    if ($prop.Value -is [bool]) { return [bool]$prop.Value }
    return $false
}

# 写入编排：BIOS → 网络 → 协议 → 账号；-Reboot 或 config.reboot=true 时发 ForceRestart
function Invoke-Apply {
    param($Config)
    Invoke-BiosWrites
    Invoke-NetworkWrites
    Invoke-ProtocolWrites
    Invoke-AccountWrites -Config $Config

    $wantReboot = ([bool]$Reboot) -or (Test-ConfigReboot $Config)
    if (-not $wantReboot) { return }
    try {
        $null = Post-Rf -Path $script:RfRes.ResetAction -Json '{"ResetType":"ForceRestart"}'
        $script:RebootOut = $true
        Write-Info '[重启] ForceRestart 指令已发出'
    } catch {
        $null = $script:WarnList.Add(("重启请求失败：{0}" -f $_.Exception.Message))
        Write-Info ("[重启] 请求失败：{0}" -f $_.Exception.Message)
    }
}

# ---- 主流程 ----

try {
    if ($RebootTimeoutSec -le 0) { throw '参数 -RebootTimeoutSec 必须大于 0' }

    $isApply = ($Action -eq 'Apply')
    # Apply 参数/备份护栏：备份不存在时直接失败，不连接、不写入
    if ($isApply) {
        if ([string]::IsNullOrWhiteSpace($ConfigPath)) { throw 'Apply 必须传入 -ConfigPath' }
        if ([string]::IsNullOrWhiteSpace($BackupPath)) {
            throw 'Apply 必须传入 -BackupPath（请先运行 H3C-Bios-Snapshot.ps1 -Action Snapshot 生成备份）'
        }
        if (-not (Test-Path -LiteralPath $BackupPath -PathType Leaf)) {
            throw "备份文件不存在：$BackupPath（请先运行 H3C-Bios-Snapshot.ps1 -Action Snapshot 生成备份）"
        }
        $script:BackupPathOut = [IO.Path]::GetFullPath($BackupPath)
    }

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

    # 0) 先读目标配置，避免连接后才发现配置非法
    $config = Read-ConfigDoc -Path $ConfigPath

    # 2) 连接 HDM（-auto 发现由 lib 处理；-Json 时抑制提示）
    try {
        Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:$false -Quiet:$Json
    } catch {
        $target = $Base
        if ([string]::IsNullOrWhiteSpace($target)) { $target = '自动发现地址' }
        $detail = (' ' + [string]$_.Exception.Message).Trim()
        if ([string]::IsNullOrWhiteSpace($detail) -or $detail -match '[:：]\s*$') { $detail = '无法建立连接或认证失败' }
        throw ("连接 HDM 失败（{0}）：{1}。请检查地址是否可达、用户名与密码是否正确。" -f $target, $detail)
    }
    Write-Info ("已连接 {0}（认证方式：{1}）" -f $script:Base, $script:AuthMode)

    # 2b) 显式 -Brand：与自动识别不同时按指定品牌重新解析资源（Preview v1 以 H3C 清单为准）
    if (-not [string]::IsNullOrWhiteSpace($Brand)) {
        $null = Resolve-RfActiveBrand -Brand $Brand
    }

    $script:serverOut = Get-SysInfo
    Write-Info ("服务器：SN {0} / {1} / BIOS {2}" -f $script:serverOut.serialNumber, $script:serverOut.model, $script:serverOut.biosVersion)

    # 3) 清单（单一事实源）
    $manifestPath = Resolve-ManifestPath -Path (Join-Path 'scripts' 'bios-targets.json')
    $manifest = Get-Manifest -Path $manifestPath

    # 4) 构建 catalog 并合并目标配置
    Build-Catalog -Manifest $manifest -Config $config

    # 5) Apply：非 -Json 且未 -Yes 时交互确认；-Json 视为自动化场景不交互
    if ($isApply -and -not $Yes -and -not $Json) {
        if (-not (Read-YesNo -Prompt '确认执行上述修改？(Y/N)')) {
            Write-Info '已取消（未写入任何配置）'
            Write-ConfigResult -Code 0
            exit 0
        }
    }
    if ($isApply) { Invoke-Apply -Config $config }

    $script:actionCode = 0
} catch {
    $script:errorText = $_.Exception.Message
    $script:actionCode = 1
}

Write-ConfigResult -Code $script:actionCode
exit $script:actionCode
