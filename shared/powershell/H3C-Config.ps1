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
#   目录模式（非 H3C 品牌，如 -Brand XorcoreBMC）追加可选参数：
#       [-TargetPath <csv|json>] [-CatalogPath <json>] [-Items <k1,k2>] [-Groups <g1,g2>]
#       [-RiskMax low|medium|high] [-AllowNeedsConfirm]
#   离线列目录（不连接设备、不需要 -User）：-ListCatalog [-Brand <name>] [-TargetPath <csv|json>] [-Json]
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
    [int]$RebootTimeoutSec = 900,
    [string]$TargetPath,
    [string]$CatalogPath,
    [string]$Items,
    [string]$Groups,
    [ValidateSet('low', 'medium', 'high')][string]$RiskMax = 'high',
    [switch]$AllowNeedsConfirm,
    [switch]$ListCatalog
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
        [string]$Note,
        # 目录模式附加列：仅 -Catalog 时输出，H3C（Legacy）行的键集合保持不变
        [switch]$Catalog,
        [string]$Risk,
        [string]$Menu,
        [string]$DataType,
        $Bounds,
        [string]$State,
        [bool]$Curated,
        [bool]$ReadOnly,
        [bool]$Configured
    )
    $row = [ordered]@{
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
    }
    if ($Catalog) {
        # 目录里 type 表示数据类型（Integer/String），与行的 type（bios）冲突，故输出为 dataType
        $row['risk'] = $Risk
        $row['menu'] = $Menu
        $row['dataType'] = $DataType
        $row['bounds'] = $Bounds
        $row['state'] = $State
        $row['curated'] = $Curated
        $row['readonly'] = $ReadOnly
        $row['configured'] = $Configured
    }
    $null = $script:RowList.Add($row)
}

# ---- 目录模式（-Brand 非 H3C）辅助 ----

# 逗号/分号/空白分隔的筛选项 → 去重小写列表（空 = 不过滤）
function ConvertTo-FilterList {
    param([string]$Text)
    $out = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $out }
    foreach ($part in ($Text -split '[,;，；\s]+')) {
        $t = $part.Trim()
        if ([string]::IsNullOrWhiteSpace($t)) { continue }
        $t = $t.ToLowerInvariant()
        if (-not ($out -contains $t)) { $out += $t }
    }
    return $out
}

# 风险等级 → 序号（未知/空风险返回 0，不参与 -RiskMax 过滤）
function Get-RiskRank {
    param([string]$Risk)
    switch ($Risk.ToLowerInvariant()) {
        'low' { return 1 }
        'medium' { return 2 }
        'high' { return 3 }
        default { return 0 }
    }
}

# -Items/-Groups/-RiskMax 过滤（仅目录行）：空值不过滤，未知风险不过滤
function Test-CatalogItemSelected {
    param($Item, [string[]]$ItemFilter, [string[]]$GroupFilter, [int]$RiskMaxRank)
    if ($null -eq $Item) { return $false }
    if ($ItemFilter.Count -gt 0) {
        $key = ([string]$Item.key).ToLowerInvariant()
        $field = ([string]$Item.field).ToLowerInvariant()
        if (-not ($ItemFilter -contains $key) -and -not ($ItemFilter -contains $field)) { return $false }
    }
    if ($GroupFilter.Count -gt 0) {
        if (-not ($GroupFilter -contains ([string]$Item.group).ToLowerInvariant())) { return $false }
    }
    $rank = Get-RiskRank ([string]$Item.risk)
    if ($rank -gt 0 -and $rank -gt $RiskMaxRank) { return $false }
    return $true
}

# 目标表索引（field 小写 → 目标表项）：用于恢复 unsupported 行的 target/group 展示值。
# 路径解析与清单来源一致：显式 -TargetPath → -CatalogPath 同目录默认目标表 → 品牌目录同目录默认目标表。
function Initialize-CatalogTargetMap {
    param([string]$BrandName)
    $script:TargetValueMap = @{}
    $path = $TargetPath
    if ([string]::IsNullOrWhiteSpace($path)) {
        $catPath = $CatalogPath
        if ([string]::IsNullOrWhiteSpace($catPath)) { $catPath = Get-BiosCatalogPath -Brand $BrandName }
        if (-not [string]::IsNullOrWhiteSpace($catPath)) {
            $dir = [IO.Path]::GetDirectoryName($catPath)
            if ([string]::IsNullOrWhiteSpace($dir)) { $dir = '.' }
            $base = [IO.Path]::GetFileName($catPath)
            if ($base -imatch '\.catalog\.json$') { $base = $base -ireplace '\.catalog\.json$', '' }
            $cand = Join-Path $dir ($base + '.targets.default.json')
            if (Test-Path -LiteralPath $cand -PathType Leaf) { $path = $cand }
        }
    }
    if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return }
    try { $table = Read-BiosTargetTable -Path $path } catch { return }
    foreach ($it in @($table.items)) {
        if ($null -eq $it) { continue }
        $f = [string]$it.field
        if ([string]::IsNullOrWhiteSpace($f)) { continue }
        $script:TargetValueMap[$f.ToLowerInvariant()] = $it
    }
}

# 目标表中不在品牌属性目录内的字段（Manifest.unsupported）→ 展示条目。
# lib 压缩 unsupported 时只保留 key/label/reason，故按 key（=field）从目标表索引恢复 target/group。
# 只收 status=unknown-field（目标表拼错字段）：无目录品牌的语义映射缺口项（unsupported/needs-confirm
# 等，无 field）不属于“拼错字段”，不得产出未知字段告警。
function Get-UnsupportedCatalogEntries {
    param($Manifest)
    $out = @()
    if (-not (Test-PropPresent $Manifest 'unsupported')) { return $out }
    foreach ($u in @($Manifest.unsupported)) {
        if ($null -eq $u) { continue }
        if ((Get-TextOrDefault $u 'status') -ine 'unknown-field') { continue }
        $field = Get-TextOrDefault $u 'field'
        if ([string]::IsNullOrWhiteSpace($field)) { $field = Get-TextOrDefault $u 'key' }
        if ([string]::IsNullOrWhiteSpace($field)) { continue }
        $label = Get-TextOrDefault $u 'label'
        if ([string]::IsNullOrWhiteSpace($label)) { $label = $field }
        $target = Get-TextOrDefault $u 'target'
        $group = Get-TextOrDefault $u 'group'
        $lk = $field.ToLowerInvariant()
        if ($script:TargetValueMap.ContainsKey($lk)) {
            $t = $script:TargetValueMap[$lk]
            if ([string]::IsNullOrWhiteSpace($target)) { $target = [string]$t.target }
            if ([string]::IsNullOrWhiteSpace($group)) { $group = [string]$t.group }
        }
        if ([string]::IsNullOrWhiteSpace($group)) { $group = 'BIOS' }
        $out += [pscustomobject]@{
            Key   = $field
            Label = $label
            Field = $field
            Target = $target
            Group = $group
            Note  = '目标表字段不在该品牌属性目录中（品牌不支持，跳过）'
        }
    }
    return $out
}

# unsupported 条目是否命中 -Items/-Groups 过滤：-Items 按 field、-Groups 按目标表原始 group
# （展示时 group 归入 BIOS，但过滤语义仍沿用目标表 group）。
function Test-UnsupportedEntrySelected {
    param($Entry, [string[]]$ItemFilter, [string[]]$GroupFilter)
    if ($ItemFilter.Count -gt 0) {
        if (-not ($ItemFilter -contains ([string]$Entry.Field).ToLowerInvariant())) { return $false }
    }
    if ($GroupFilter.Count -gt 0) {
        if (-not ($GroupFilter -contains ([string]$Entry.Group).ToLowerInvariant())) { return $false }
    }
    return $true
}

# 目录行排序：精选项（curated）> 可写项 > 只读项；同段按 groups.order + priority；未配置项排同段末尾
function Sort-BiosCatalogItems {
    param($Items, $Groups)
    $groupOrder = @{}
    foreach ($g in @($Groups)) {
        if ($null -eq $g) { continue }
        $gk = ([string]$g.key).ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($gk)) { continue }
        $go = 100
        if ($null -ne $g.order) { $go = [int]$g.order }
        $groupOrder[$gk] = $go
    }
    $deco = @()
    $idx = 0
    foreach ($it in @($Items)) {
        if ($null -eq $it) { continue }
        $seg = 1
        if ([bool]$it.curated) { $seg = 0 } elseif ([bool]$it.readonly) { $seg = 2 }
        $itemGroupOrder = 100
        $igk = ([string]$it.group).ToLowerInvariant()
        if ($groupOrder.ContainsKey($igk)) { $itemGroupOrder = [int]$groupOrder[$igk] }
        $prio = 100
        if ($null -ne $it.priority) { $prio = [int]$it.priority }
        $unset = 0
        if ((Test-PropPresent $it 'configured') -and (-not [bool]$it.configured)) { $unset = 1 }
        $deco += [pscustomobject]@{ Item = $it; Seg = $seg; GroupOrder = $itemGroupOrder; Priority = $prio; Unset = $unset; Index = $idx }
        $idx++
    }
    $out = @()
    foreach ($d in @($deco | Sort-Object -Property Seg, GroupOrder, Unset, Priority, Index)) { $out += $d.Item }
    return $out
}

# 目标值合法性：Integer 走数值范围，其余走允许值（允许值为空则不校验）
function Get-BiosTargetProblem {
    param([string]$Target, [string]$DataType, $Bounds, [string[]]$Allowed)
    if ($DataType -ieq 'Integer' -and $null -ne $Bounds) {
        $num = [long]0
        if (-not [long]::TryParse($Target, [ref]$num)) { return ("目标值 {0} 不是合法整数" -f $Target) }
        $lo = $null
        $hi = $null
        if (Test-PropPresent $Bounds 'lowerBound') { $lo = $Bounds.lowerBound }
        if (Test-PropPresent $Bounds 'upperBound') { $hi = $Bounds.upperBound }
        if ($null -ne $lo -and $num -lt [long]$lo) { return ("目标值 {0} 小于下限 {1}" -f $Target, $lo) }
        if ($null -ne $hi -and $num -gt [long]$hi) { return ("目标值 {0} 大于上限 {1}" -f $Target, $hi) }
        return ''
    }
    if ($Allowed.Count -gt 0 -and -not ($Allowed -contains $Target)) {
        return ("目标值 {0} 不在允许值内：{1}" -f $Target, ($Allowed -join ' | '))
    }
    return ''
}

# 目录行修改状态（优先级：invalid > readonly > unavailable > unsupported > pending > ok > change > unset）。
# 只读项被目标表显式点名且 apply=true 时按"专家操作"继续判定（设计 §7.4 规则 3）。
function Get-BiosRowState {
    param($Item, [string]$Target, [bool]$Configured, [bool]$Apply, [bool]$HasField, [string]$CurText, $Pending, [string]$ItemStatus, [string[]]$Allowed)

    $readOnly = $false
    if (Test-PropPresent $Item 'readonly') { $readOnly = [bool]$Item.readonly }
    $dataType = ''
    if (Test-PropPresent $Item 'type') { $dataType = [string]$Item.type }
    $bounds = $null
    if (Test-PropPresent $Item 'bounds') { $bounds = $Item.bounds }
    $hasTarget = -not [string]::IsNullOrWhiteSpace($Target)
    $expert = ($readOnly -and $Configured -and $Apply)

    # 1) 目标值不允许/越界
    if ($Configured -and $Apply -and $hasTarget) {
        $problem = Get-BiosTargetProblem -Target $Target -DataType $dataType -Bounds $bounds -Allowed $Allowed
        if (-not [string]::IsNullOrWhiteSpace($problem)) {
            return [pscustomobject]@{ State = 'invalid'; Note = $problem; Expert = $expert }
        }
    }
    # 2) 只读：未显式点名写入 → 不写
    if ($readOnly -and -not ($Configured -and $Apply)) {
        return [pscustomobject]@{ State = 'readonly'; Note = '目录标记为只读，默认不写入（目标表显式点名且 apply=true 才可写）'; Expert = $false }
    }
    # 3) 运行时缺项
    if (-not $HasField) {
        return [pscustomobject]@{ State = 'unavailable'; Note = ('当前 BIOS Attributes 无字段 {0}（运行时缺项，跳过该项）' -f ([string]$Item.field)); Expert = $expert }
    }
    # 4) 品牌/目录不支持
    if ($ItemStatus -eq 'unsupported' -or $ItemStatus -eq 'unknown-field') {
        return [pscustomobject]@{ State = 'unsupported'; Note = '品牌不支持该配置项，不写入'; Expert = $expert }
    }
    # 5) 未配置（目标表未点名/未勾选/未给值）
    if (-not $Configured) {
        return [pscustomobject]@{ State = 'unset'; Note = ''; Expert = $false }
    }
    if (-not $Apply) {
        return [pscustomobject]@{ State = 'unset'; Note = '目标表 apply=false，仅核对不写入'; Expert = $false }
    }
    if (-not $hasTarget) {
        return [pscustomobject]@{ State = 'unset'; Note = '目标表未给出 target，仅核对不写入'; Expert = $false }
    }
    # 6) needs-confirm 未显式放行
    if ($ItemStatus -eq 'needs-confirm' -and -not $script:AllowNeedsConfirm) {
        return [pscustomobject]@{ State = 'unset'; Note = '品牌映射待确认，默认不写入（需 -AllowNeedsConfirm）'; Expert = $false }
    }
    # 7) 待生效值已等于目标值 → 跳过，重启后生效
    if ($null -ne $Pending -and ([string]$Pending) -ieq $Target) {
        return [pscustomobject]@{ State = 'pending'; Note = '待生效值已为目标值，重启后生效'; Expert = $expert }
    }
    if ($CurText -ieq $Target) {
        return [pscustomobject]@{ State = 'ok'; Note = ''; Expert = $expert }
    }
    return [pscustomobject]@{ State = 'change'; Note = ''; Expert = $expert }
}

# 状态 → 行判定（Apply 只写"将修改"；其余均为跳过/不写）
function Get-VerdictForState {
    param([string]$State)
    switch ($State) {
        'invalid' { return '跳过-不允许值' }
        'readonly' { return '不写入' }
        'unavailable' { return '跳过-运行时不可用' }
        'unsupported' { return '跳过-不支持' }
        'pending' { return '跳过-待生效' }
        'ok' { return '已满足' }
        'change' { return '将修改' }
        default { return '不写入' }
    }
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
        # 目录模式追加分组清单；H3C（Legacy）无分组，不输出该键以保持原输出
        if (@($script:GroupOut).Count -gt 0) { $result['groups'] = @($script:GroupOut) }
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

# 账号写入能力（profile capabilities.accountsWrite）：false 时连账号列表都不读，避免向只读账号域发请求
function Test-RfAccountWriteCapability {
    if ($null -eq $script:RfRes) { return $true }
    if (-not (Test-PropPresent $script:RfRes 'Capabilities')) { return $true }
    $cap = $script:RfRes.Capabilities
    if (-not (Test-PropPresent $cap 'accountsWrite')) { return $true }
    return [bool]$cap.accountsWrite
}

function Build-Catalog {
    param($Manifest, $Config, [bool]$IsCatalog = $false)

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
    $ethPath = [string]$script:RfRes.ManagementInterface
    if ([string]::IsNullOrWhiteSpace($ethPath)) { $ethPath = Get-RfEthPath 'eth1' }
    try { $eth1 = Get-Rf $ethPath } catch {
        $null = $script:WarnList.Add("读取管理口失败：$($_.Exception.Message)")
    }
    $np = $null
    try { $np = Get-Rf ((Get-RfManagerPath) + '/NetworkProtocol') } catch {
        $null = $script:WarnList.Add("读取 NetworkProtocol 失败：$($_.Exception.Message)")
    }

    # 3) 账号当前列表（只读，不读密码）；accountsWrite=false 的品牌连列表都不读（账号行 current 留空）
    $accounts = @()
    if (Test-RfAccountWriteCapability) {
        try { $accounts = @(Get-AccountList) } catch {
            $null = $script:WarnList.Add("账号列表读取失败：$($_.Exception.Message)")
        }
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
    # 目录模式先按 精选项 > 可写项 > 只读项 排序（GUI 展示顺序）；H3C（Legacy）保持清单原序
    $biosItems = @($Manifest.bios)
    if ($IsCatalog) { $biosItems = @(Sort-BiosCatalogItems -Items $biosItems -Groups $Manifest.groups) }
    # 过滤条件已给出但目录无任何命中 → 补 warning（避免静默空表；unsupported 行也计入命中总数）
    if ($IsCatalog -and $script:FilterGiven) {
        $selectedCount = 0
        foreach ($it in $biosItems) {
            if (Test-CatalogItemSelected -Item $it -ItemFilter $script:ItemFilter -GroupFilter $script:GroupFilter -RiskMaxRank $script:RiskMaxRank) { $selectedCount++ }
        }
        if ($selectedCount -eq 0) {
            foreach ($u in @(Get-UnsupportedCatalogEntries -Manifest $Manifest)) {
                if (Test-UnsupportedEntrySelected -Entry $u -ItemFilter $script:ItemFilter -GroupFilter $script:GroupFilter) { $selectedCount++; break }
            }
        }
        if ($selectedCount -eq 0) { $null = $script:WarnList.Add('过滤条件未命中任何目录项（-Items/-Groups/-RiskMax 未匹配），结果为空') }
    }
    $seenFields = @{}
    foreach ($item in $biosItems) {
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

        # 目录模式：行取品牌属性目录全量，目标来自目标表（清单行 target/mode）；-ConfigPath 显式给出时优先（GUI 编辑结果）
        if ($IsCatalog) {
            if (-not (Test-CatalogItemSelected -Item $item -ItemFilter $script:ItemFilter -GroupFilter $script:GroupFilter -RiskMaxRank $script:RiskMaxRank)) { continue }

            $hasField = Test-AttrPresent -Attributes $current -Name $field
            $curVal = Get-AttrSafe $current $field
            $curText = if ($null -eq $curVal) { '' } else { [string]$curVal }
            $pending = Get-AttrSafe $settingsAttrs $field
            $defaultText = ''
            if ($defaults.ContainsKey($field)) { $defaultText = [string]$defaults[$field] }

            $dataType = ''
            if (Test-PropPresent $item 'type') { $dataType = [string]$item.type }
            $bounds = $null
            if (Test-PropPresent $item 'bounds') { $bounds = $item.bounds }
            $readOnly = $false
            if (Test-PropPresent $item 'readonly') { $readOnly = [bool]$item.readonly }
            $curated = $false
            if (Test-PropPresent $item 'curated') { $curated = [bool]$item.curated }
            $risk = ''
            if (Test-PropPresent $item 'risk') { $risk = [string]$item.risk }
            $menu = ''
            if (Test-PropPresent $item 'menu') { $menu = [string]$item.menu }
            $group = [string]$item.group
            if ([string]::IsNullOrWhiteSpace($group)) { $group = 'BIOS' }

            $configured = [bool](Get-BoolOrDefault $item 'configured' $false)
            $target = [string]$item.target
            $apply = ($configured -and ([string]$item.mode -ieq 'change'))
            if ($biosCfg.ContainsKey($field)) {
                $cfg = $biosCfg[$field]
                $target = Get-TextOrDefault $cfg 'target'
                $apply = Get-BoolOrDefault $cfg 'apply' $true
                $configured = $true
            }

            # 允许值：目录 values 用于展示（空则回退注册表/参考表）；运行时校验以注册表为准
            $values = @()
            if (Test-PropPresent $item 'values') {
                foreach ($v in @($item.values)) { if ($null -ne $v) { $values += [string]$v } }
            }
            if ($values.Count -eq 0) { $values = @(Get-ValuesForDisplay $field) }
            $allowed = @()
            if ($hasField) { $allowed = @(Get-AllowedForField $field) }
            if ($allowed.Count -eq 0) { $allowed = @($values) }

            $st = Get-BiosRowState -Item $item -Target $target -Configured $configured -Apply $apply -HasField $hasField `
                -CurText $curText -Pending $pending -ItemStatus $itemStatus -Allowed $allowed
            $verdict = Get-VerdictForState -State ([string]$st.State)
            if (-not [string]::IsNullOrWhiteSpace([string]$st.Note)) { $noteParts += [string]$st.Note }
            if ($st.Expert) { $noteParts += '专家操作：目录标记为只读，已被目标表显式点名写入' }

            Add-Row -Type 'bios' -Key $key -Label $label -Group $group -Field $field `
                -Current $curText -Target $target -Apply $apply -Values $values -Default $defaultText `
                -Risky ([bool]($risk -ieq 'high')) -Verdict $verdict -Note ($noteParts -join '；') -Catalog `
                -Risk $risk -Menu $menu -DataType $dataType -Bounds $bounds -State ([string]$st.State) `
                -Curated $curated -ReadOnly $readOnly -Configured $configured
            continue
        }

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

    # ---- 目标表中不在品牌属性目录内的字段：产出 unsupported 行 + 未知字段 warning（不静默丢弃） ----
    if ($IsCatalog) {
        foreach ($u in @(Get-UnsupportedCatalogEntries -Manifest $Manifest)) {
            $null = $script:WarnList.Add(('未知字段：{0}' -f [string]$u.Field))
            if (-not (Test-UnsupportedEntrySelected -Entry $u -ItemFilter $script:ItemFilter -GroupFilter $script:GroupFilter)) { continue }
            $curValU = Get-AttrSafe $current ([string]$u.Field)
            $curTextU = if ($null -eq $curValU) { '' } else { [string]$curValU }
            # 展示统一归入 BIOS 段（与其余 BIOS 行一致）；-Groups 过滤仍按目标表原始 group
            Add-Row -Type 'bios' -Key ([string]$u.Key) -Label ([string]$u.Label) -Group 'BIOS' -Field ([string]$u.Field) `
                -Current $curTextU -Target ([string]$u.Target) -Apply (-not [string]::IsNullOrWhiteSpace([string]$u.Target)) `
                -Values @() -Default '' -Risky $false -Verdict '跳过-不支持' -Note ([string]$u.Note) -Catalog `
                -Risk '' -Menu '' -DataType '' -Bounds $null -State 'unsupported' `
                -Curated $false -ReadOnly $false -Configured $true
        }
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

# 目录行 type=Integer 时按数值下发；其余（String/Enumeration/Boolean）沿用字符串
function ConvertTo-BiosPatchValue {
    param([string]$Value, [string]$DataType)
    if ($DataType -ieq 'Integer') {
        $num = [long]0
        if ([long]::TryParse([string]$Value, [ref]$num)) { return $num }
    }
    return $Value
}

# If-Match 请求头：ETag 形如 W/"1797052706"，双引号必须原样保留；
# 无 ETag（如 H3C 部分机型不返回）则返回空，交由调用方跳过条件写。
function Get-RfIfMatchHeaders {
    param([string]$Path)
    $etag = Get-RfEtag -Path $Path
    if ([string]::IsNullOrWhiteSpace($etag)) { return @() }
    return @(('If-Match: ' + $etag))
}

# BIOS：只写 verdict=将修改 的行；一个字段一次 PATCH；单项失败记录并继续。
# 真机（New BMC/OpenBMC 风格）缺 If-Match 会 412：写前重读 ETag，412 时重读再试一次。
function Invoke-BiosWrites {
    $path = [string]$script:RfRes.BiosSettings
    if ([string]::IsNullOrWhiteSpace($path)) { throw '无法确定 Bios/Settings 路径（统一资源解析失败）' }
    # 预览与写入之间设备状态可能变化：写入前取一次 Bios.Attributes 做字段存在性快照
    # -NoMemo：这里要的就是"写入前一刻"的字段列表，命中预览阶段的缓存等于没重读。
    $liveAttrs = $null
    try {
        $liveBios = Get-Rf $script:RfRes.Bios -NoMemo
        if ($null -ne $liveBios) { $liveAttrs = $liveBios.Attributes }
    } catch { $liveAttrs = $null }
    foreach ($row in @($script:RowList.ToArray())) {
        if ([string]$row.type -ne 'bios') { continue }
        if ([string]$row.verdict -ne '将修改') { continue }
        $field = [string]$row.field
        $target = [string]$row.target
        if ($null -ne $liveAttrs -and -not (Test-AttrPresent -Attributes $liveAttrs -Name $field)) {
            Update-RowOutcome $row '跳过-运行时不可用' '当前 Bios.Attributes 无该字段（运行时不可用）'
            continue
        }
        $value = ConvertTo-BiosPatchValue -Value $target -DataType ([string]$row.dataType)
        $body = @{ Attributes = @{ $field = $value } } | ConvertTo-Json -Compress -Depth 5
        $ok = $false
        $reason = ''
        for ($attempt = 1; $attempt -le 2; $attempt++) {
            try {
                $null = Patch-Rf -Path $path -Json $body -Headers (Get-RfIfMatchHeaders -Path $path)
                $ok = $true
                break
            } catch {
                $reason = [string]$_.Exception.Message
                if ($attempt -ge 2 -or $reason -notmatch 'HTTP 412') { break }
            }
        }
        if ($ok) {
            Update-RowOutcome $row '已写入'
            $null = $script:PatchList.Add($field)
            Write-Info ("[BIOS] {0}：{1} → {2} 已写入" -f $field, $row.current, $target)
        } else {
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
    $ifId = 'eth1'
    # 接口名优先取统一资源解析结果（品牌 profile 的 managementInterface），为空才回退 eth1
    if ($null -ne $script:RfRes -and -not [string]::IsNullOrWhiteSpace([string]$script:RfRes.ManagementInterface)) {
        $resolvedPath = [string]$script:RfRes.ManagementInterface
        $resolvedId = [string](@($resolvedPath -split '/')[-1])
        if (-not [string]::IsNullOrWhiteSpace($resolvedId)) { $ethPath = $resolvedPath; $ifId = $resolvedId }
    }
    $target = [string]$row.target
    $current = [string]$row.current
    $mac = ''
    try {
        $eth = Get-Rf $ethPath
        if ($null -ne $eth -and $null -ne $eth.MACAddress) { $mac = [string]$eth.MACAddress }
    } catch {
        $null = $script:WarnList.Add(("读取 {0} MAC 失败：{1}" -f $ifId, $_.Exception.Message))
    }
    if ($target -ieq 'DHCP' -or $current -ieq 'DHCP') {
        $script:DhcpSwitchOut = [ordered]@{
            interface    = $ifId
            mac          = $mac
            serialNumber = [string]$script:serverOut.serialNumber
        }
    }

    $body = @{ IPv4Addresses = @(@{ AddressOrigin = $target }) } | ConvertTo-Json -Depth 5 -Compress
    try {
        $null = Patch-Rf -Path $ethPath -Json $body
        Update-RowOutcome $row '已写入'
        $null = $script:PatchList.Add($ifId + '.IPv4Addresses[0].AddressOrigin')
        Write-Info ("[网络] {0}.AddressOrigin：{1} → {2} 已写入" -f $ifId, $current, $target)
    } catch {
        $reason = [string]$_.Exception.Message
        Update-RowOutcome $row '失败' ("写入失败：{0}" -f $reason)
        $null = $script:WarnList.Add(("[网络] {0}.AddressOrigin 写入失败：{1}" -f $ifId, $reason))
        Write-Info ("[网络] {0}.AddressOrigin 写入失败：{1}" -f $ifId, $reason)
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
    # 品牌能力门控：accountsWrite=false 的品牌不通过 Redfish 管理账号，整段跳过并提示在 BMC Web 手动维护
    $cap = $null
    if ($null -ne $script:RfRes) { $cap = $script:RfRes.Capabilities }
    if ((Test-PropPresent $cap 'accountsWrite') -and -not [bool]$cap.accountsWrite) {
        $brandName = if ($null -ne $script:RfRes) { [string]$script:RfRes.Brand } else { '' }
        $reason = [string]$cap.accountsWriteReason
        $msg = if ([string]::IsNullOrWhiteSpace($reason)) {
            ("账号写入已跳过：{0} 品牌不支持通过 Redfish 管理账号，请在 BMC Web 手动维护" -f $brandName)
        } else {
            ("账号写入已跳过：{0}（{1}）" -f $reason, $brandName)
        }
        foreach ($r in @($script:RowList.ToArray())) {
            if ([string]$r.type -eq 'account' -and [string]$r.verdict -eq '将修改') { Update-RowOutcome $r '跳过-不支持' $msg }
        }
        $null = $script:WarnList.Add($msg)
        Write-Info $msg
        return
    }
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

# ---- 目录模式：清单来源 ----

# -CatalogPath：用指定目录 + 目标表重建清单 bios/groups（Get-ActiveManifest 未暴露 catalog 覆盖参数，故用同一组 helper 重建）
function Set-CatalogOverride {
    param($Manifest, [string]$CatalogPath)
    if ([string]::IsNullOrWhiteSpace($CatalogPath)) { return $Manifest }
    if (-not (Test-Path -LiteralPath $CatalogPath -PathType Leaf)) { throw "catalog 文件不存在：$CatalogPath" }
    $catalog = Read-RfBiosProfileJson -Path $CatalogPath -Label '品牌 BIOS 属性目录'

    # 内容校验：至少有一个同时带 field 与 label 的目录项，否则不是品牌属性目录（如误传目标表）
    $hasCatalogItem = $false
    foreach ($ci in @(Get-JsonPropertyValue -Object $catalog -Name 'items')) {
        if ($null -eq $ci) { continue }
        if ([string]::IsNullOrWhiteSpace([string](Get-JsonPropertyValue -Object $ci -Name 'field'))) { continue }
        if ([string]::IsNullOrWhiteSpace([string](Get-JsonPropertyValue -Object $ci -Name 'label'))) { continue }
        $hasCatalogItem = $true
        break
    }
    if (-not $hasCatalogItem) { throw ('不是品牌属性目录：' + $CatalogPath) }

    $resolvedTarget = $TargetPath
    if ([string]::IsNullOrWhiteSpace($resolvedTarget)) {
        $base = [IO.Path]::GetFileName($CatalogPath)
        if ($base -imatch '\.catalog\.json$') { $base = $base -ireplace '\.catalog\.json$', '' }
        $catalogDir = [IO.Path]::GetDirectoryName($CatalogPath)
        if ([string]::IsNullOrWhiteSpace($catalogDir)) { $catalogDir = '.' }
        $cand = Join-Path $catalogDir ($base + '.targets.default.json')
        if (Test-Path -LiteralPath $cand -PathType Leaf) { $resolvedTarget = $cand }
    }
    $targets = $null
    if (-not [string]::IsNullOrWhiteSpace($resolvedTarget)) { $targets = Read-BiosTargetTable -Path $resolvedTarget }

    $bios = @()
    $unsupported = @()
    foreach ($row in @(Merge-BiosCatalogWithTargets -Catalog $catalog -Targets $targets)) {
        if ([string]$row.status -ieq 'unknown-field') {
            $unsupported += [pscustomobject]@{
                key    = [string]$row.key
                label  = [string]$row.label
                field  = [string]$row.field
                target = [string]$row.target
                group  = [string]$row.group
                status = 'unknown-field'
                reason = ('目标表字段不在品牌属性目录内：' + [string]$row.field)
            }
        } else {
            $bios += $row
        }
    }
    $groups = @()
    if (Test-PropPresent $catalog 'groups') {
        foreach ($g in @($catalog.groups)) { if ($null -ne $g) { $groups += $g } }
    }

    $Manifest.bios = $bios
    $Manifest.unsupported = $unsupported
    if (Test-PropPresent $Manifest 'groups') { $Manifest.groups = $groups } else { $Manifest | Add-Member -NotePropertyName groups -NotePropertyValue $groups }
    return $Manifest
}

# -ListCatalog：离线输出品牌属性目录（不连接设备、不需要 -User/-Pass）
function Invoke-ListCatalog {
    param([string]$BrandName)
    $manifest = Get-ActiveManifest -Brand $BrandName -TargetPath $TargetPath
    $manifest = Set-CatalogOverride -Manifest $manifest -CatalogPath $CatalogPath
    Initialize-CatalogTargetMap -BrandName $BrandName

    $groups = @()
    if (Test-PropPresent $manifest 'groups') {
        foreach ($g in @($manifest.groups)) { if ($null -ne $g) { $groups += $g } }
    }

    $items = @()
    foreach ($it in @($manifest.bios)) {
        if (Test-CatalogItemSelected -Item $it -ItemFilter $script:ItemFilter -GroupFilter $script:GroupFilter -RiskMaxRank $script:RiskMaxRank) { $items += $it }
    }
    $items = @(Sort-BiosCatalogItems -Items $items -Groups $groups)

    $rows = @()
    foreach ($it in $items) {
        $values = @()
        if (Test-PropPresent $it 'values') { foreach ($v in @($it.values)) { if ($null -ne $v) { $values += [string]$v } } }
        $readOnly = $false
        if (Test-PropPresent $it 'readonly') { $readOnly = [bool]$it.readonly }
        $curated = $false
        if (Test-PropPresent $it 'curated') { $curated = [bool]$it.curated }
        $configured = [bool](Get-BoolOrDefault $it 'configured' $false)
        $prio = $null
        if ($null -ne $it.priority) { $prio = [int]$it.priority }
        $bounds = $null
        if (Test-PropPresent $it 'bounds') { $bounds = $it.bounds }
        $rows += [ordered]@{
            key        = [string]$it.key
            label      = [string]$it.label
            field      = [string]$it.field
            group      = [string]$it.group
            menu       = Get-TextOrDefault $it 'menu'
            dataType   = Get-TextOrDefault $it 'type'
            risk       = Get-TextOrDefault $it 'risk'
            values     = @($values)
            bounds     = $bounds
            readonly   = $readOnly
            curated    = $curated
            priority   = $prio
            target     = [string]$it.target
            configured = $configured
            note       = Get-TextOrDefault $it 'note'
        }
    }

    # 目标表中不在品牌属性目录内的字段：列出 state=unsupported 并给出未知字段 warning
    $unsupportedSelected = 0
    foreach ($u in @(Get-UnsupportedCatalogEntries -Manifest $manifest)) {
        $null = $script:WarnList.Add(('未知字段：{0}' -f [string]$u.Field))
        if (-not (Test-UnsupportedEntrySelected -Entry $u -ItemFilter $script:ItemFilter -GroupFilter $script:GroupFilter)) { continue }
        $unsupportedSelected++
        $rows += [ordered]@{
            key        = [string]$u.Key
            label      = [string]$u.Label
            field      = [string]$u.Field
            group      = [string]$u.Group
            menu       = ''
            dataType   = ''
            risk       = ''
            values     = @()
            bounds     = $null
            readonly   = $false
            curated    = $false
            priority   = $null
            target     = [string]$u.Target
            configured = $true
            note       = [string]$u.Note
            state      = 'unsupported'
        }
    }

    # 空命中判定：unsupported 行也计入，避免“只命中未知字段”时同时报结果为空
    if ($script:FilterGiven -and @($items).Count -eq 0 -and $unsupportedSelected -eq 0 -and @($manifest.bios).Count -gt 0) {
        $null = $script:WarnList.Add('过滤条件未命中任何目录项（-Items/-Groups/-RiskMax 未匹配），结果为空')
    }

    if ($script:Json) {
        $payload = [ordered]@{
            success  = $true
            action   = 'ListCatalog'
            code     = 0
            brand    = $BrandName
            count    = @($rows).Count
            groups   = @($groups)
            rows     = @($rows)
            warnings = @($script:WarnList)
        }
        Write-Output ($payload | ConvertTo-Json -Depth 10 -Compress)
        return
    }

    Write-Host ("=== 品牌属性目录（{0}）：{1} 项 ===" -f $BrandName, @($rows).Count)
    $byGroup = @{}
    foreach ($r in $rows) {
        $g = [string]$r.group
        if ([string]::IsNullOrWhiteSpace($g)) { $g = 'BIOS' }
        if (-not $byGroup.ContainsKey($g)) { $byGroup[$g] = @() }
        $byGroup[$g] += $r
    }
    foreach ($g in $groups) {
        $gk = [string]$g.key
        if (-not $byGroup.ContainsKey($gk)) { continue }
        # 目录分组标题字段是 label（如 key=perf,label=性能与电源）；兼容其它品牌目录的 name
        $gTitle = [string]$g.label
        if ([string]::IsNullOrWhiteSpace($gTitle)) { $gTitle = [string]$g.name }
        Write-Host ("[{0}] {1}" -f $gk, $gTitle)
        foreach ($r in @($byGroup[$gk])) {
            $mark = ''
            if ($r.curated) { $mark += '*' }
            if ($r.readonly) { $mark += '只读' }
            Write-Host ("  {0} {1}（{2}） risk={3} 目标={4} {5}" -f $mark, [string]$r.label, [string]$r.field, [string]$r.risk, [string]$r.target, [string]$r.note)
        }
    }
    # 不属于目录分组的行（如目标表未知字段）也要列出，避免文本模式静默丢弃
    $knownGroups = @{}
    foreach ($g in $groups) { $knownGroups[([string]$g.key).ToLowerInvariant()] = $true }
    foreach ($gk in @($byGroup.Keys)) {
        if ($knownGroups.ContainsKey($gk.ToLowerInvariant())) { continue }
        Write-Host ("[{0}] 目标表中不在目录内的字段" -f $gk)
        foreach ($r in @($byGroup[$gk])) {
            Write-Host ("  {0}（{1}） 目标={2} {3}" -f [string]$r.label, [string]$r.field, [string]$r.target, [string]$r.note)
        }
    }
}

# ---- 主流程（抽成函数：常驻 host 直接调用，不再 dot-source 整个脚本重复求值）----
function Invoke-ConfigAction {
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
        [int]$RebootTimeoutSec = 900,
        [string]$TargetPath,
        [string]$CatalogPath,
        [string]$Items,
        [string]$Groups,
        [ValidateSet('low', 'medium', 'high')][string]$RiskMax = 'high',
        [switch]$AllowNeedsConfirm,
        [switch]$ListCatalog
    )
    $script:PsiActionResult = 0
    # 结果与状态：每次调用都要重置（host 模式下 $script: 指向宿主作用域，不重置会串上一轮的行/补丁/告警）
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
    # 目录模式：分组清单（H3C 为空，保持输出不变）与 -Items/-Groups/-RiskMax 过滤条件
    $script:GroupOut = @()
    $script:ItemFilter = @()
    $script:GroupFilter = @()
    $script:RiskMaxRank = 3
    $script:FilterGiven = $false
    $script:AllowNeedsConfirm = [bool]$AllowNeedsConfirm
    $script:TargetValueMap = @{}
    # Write-Info / Write-ConfigResult / Invoke-Apply 读的是脚本作用域变量，按本次参数回填，
    # 否则 host 模式下读到的是上一轮的值，输出与确认门控都会错。
    $script:Action = $Action
    $script:Json = [bool]$Json
    $script:OutDir = $OutDir
    # 取消安全边界 ①：动作入口（尚未连接、未写主机）
    if (Test-PsiCancelRequested) { $script:PsiActionResult = 1; return }

try {
    if ($RebootTimeoutSec -le 0) { throw '参数 -RebootTimeoutSec 必须大于 0' }

    # 目录模式过滤条件（-Items/-Groups/-RiskMax）
    $script:ItemFilter = @(ConvertTo-FilterList -Text $Items)
    $script:GroupFilter = @(ConvertTo-FilterList -Text $Groups)
    $script:RiskMaxRank = Get-RiskRank -Risk $RiskMax
    $script:FilterGiven = ($script:ItemFilter.Count -gt 0 -or $script:GroupFilter.Count -gt 0 -or $PSBoundParameters.ContainsKey('RiskMax'))

    # -ListCatalog：离线列目录（不连接设备，不需要 -User/-Pass）
    if ($ListCatalog) {
        $listBrand = 'XorcoreBMC'
        if (-not [string]::IsNullOrWhiteSpace($Brand)) { $listBrand = $Brand }
        Invoke-ListCatalog -BrandName $listBrand
        return
    }

    $isApply = ($Action -eq 'Apply')
    # Apply 参数/备份护栏：备份不存在时直接失败，不连接、不写入
    if ($isApply) {
        if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
            # 目录模式允许省略 -ConfigPath：按目标表 apply=true 的行构建写入清单；
            # H3C Legacy（无 -TargetPath/-CatalogPath/非 H3C 品牌提示）仍必须显式传入
            $mayBeCatalog = (-not [string]::IsNullOrWhiteSpace($TargetPath)) -or
                            (-not [string]::IsNullOrWhiteSpace($CatalogPath)) -or
                            (-not [string]::IsNullOrWhiteSpace($Brand) -and $Brand -ine 'H3C')
            if (-not $mayBeCatalog) { throw 'Apply 必须传入 -ConfigPath' }
        }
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
    # 取消安全边界 ②：连接完成、尚未读取或写入任何配置
    if (Test-PsiCancelRequested) { $script:PsiActionResult = 1; return }

    # 2b) 显式 -Brand：与自动识别不同时按指定品牌重新解析资源
    if (-not [string]::IsNullOrWhiteSpace($Brand)) {
        $null = Resolve-RfActiveBrand -Brand $Brand
    }
    # 目录模式：非 H3C/未知品牌走品牌属性目录；H3C 保持 Legacy 清单（零差异）
    $activeBrand = ''
    if (Test-PropPresent $script:RfRes 'Brand') { $activeBrand = [string]$script:RfRes.Brand }
    $catalogMode = (-not [string]::IsNullOrWhiteSpace($activeBrand)) -and ($activeBrand -ine 'H3C') -and ($activeBrand -ine 'Unknown')
    # 兜底：非目录模式（H3C Legacy）不得在缺少 -ConfigPath 时继续（提前的守卫已覆盖常规场景）
    if ($isApply -and [string]::IsNullOrWhiteSpace($ConfigPath) -and -not $catalogMode) {
        throw 'Apply 必须传入 -ConfigPath'
    }

    $script:serverOut = Get-SysInfo
    Write-Info ("服务器：SN {0} / {1} / BIOS {2}" -f $script:serverOut.serialNumber, $script:serverOut.model, $script:serverOut.biosVersion)
    Send-PsiProgress -Type 'stage' -Stage 'query'

    # 3) 清单（单一事实源）
    if ($catalogMode) {
        Initialize-CatalogTargetMap -BrandName $activeBrand
        $manifest = Get-ActiveManifest -Brand $activeBrand -TargetPath $TargetPath
        $manifest = Set-CatalogOverride -Manifest $manifest -CatalogPath $CatalogPath
        if (Test-PropPresent $manifest 'groups') {
            foreach ($g in @($manifest.groups)) { if ($null -ne $g) { $script:GroupOut += $g } }
        }
    } else {
        $ignoredParams = @()
        foreach ($p in @('TargetPath', 'CatalogPath', 'Items', 'Groups', 'RiskMax')) {
            if ($PSBoundParameters.ContainsKey($p)) { $ignoredParams += ('-' + $p) }
        }
        if ($ignoredParams.Count -gt 0) {
            $null = $script:WarnList.Add((($ignoredParams -join '/') + ' 仅对目录模式（非 H3C 品牌）生效，已忽略'))
        }
        $manifestPath = Resolve-ManifestPath -Path (Join-Path 'scripts' 'bios-targets.json')
        $manifest = Get-Manifest -Path $manifestPath
    }

    # 4) 构建 catalog 并合并目标配置
    Build-Catalog -Manifest $manifest -Config $config -IsCatalog $catalogMode

    # 5) Apply：非 -Json 且未 -Yes 时交互确认；-Json 视为自动化场景不交互
    if ($isApply -and -not $Yes -and -not $Json) {
        if (-not (Read-YesNo -Prompt '确认执行上述修改？(Y/N)')) {
            Write-Info '已取消（未写入任何配置）'
            Write-ConfigResult -Code 0
            return
        }
    }
    if ($isApply) {
        Send-PsiProgress -Type 'stage' -Stage 'write'
        Invoke-Apply -Config $config
    }

    $script:actionCode = 0
} catch {
    $script:errorText = $_.Exception.Message
    $script:actionCode = 1
}

Send-PsiProgress -Type 'stage' -Stage 'done'
Write-ConfigResult -Code $script:actionCode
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
    Invoke-ConfigAction @PSBoundParameters
    exit $script:PsiActionResult
}
