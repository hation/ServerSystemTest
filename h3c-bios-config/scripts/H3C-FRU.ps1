# scripts/H3C-FRU.ps1
# H3C HDM FRU 信息查询与修改（Web 私有 API：/api/fru、/api/setfru；必要时回退 Redfish 凭据）
# 兼容中科可控 XorcoreBMC / OpenBMC 风格设备（Redfish FruInfo；仅资产标签 asset_tag 可写，其它字段只读）
#
# 品牌识别（只读探测，不写设备；Redfish 正向识别 + Legacy 回退）：
#   - 先由 Redfish /redfish/v1/Systems/1 的 Oem.BMC.Fru.@odata.id（或默认 FruInfo 路径）探测
#     FruInfo 资源，结构校验通过才判定 Xorcore；
#   - 未命中则按旧逻辑建立会话：网页登录优先，失败后用 Redfish 凭据访问 /api/fru，成功即记为 H3C；
#   - /api/fru 返回 404 但 FruInfo 可用时回退 Redfish FRU 模式（仅资产标签可写），记为 Xorcore。
#   注意：网页登录前不再请求 /api/fru，避免产生失败认证。
#
# 用法示例：
#   查看全部 FRU：
#     powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-FRU.ps1 `
#         -Base https://10.0.0.10 -User admin -Pass <pwd> -Action Show
#   导出原始 JSON：
#     ... -Action Show -Json
#   批量设置（多字段推荐 -JsonFile 指定 JSON 对象，键可用友好键或 API 键；单个字段用单个 -Set key=value）：
#     ... -Action Set -DeviceId 0 -JsonFile .\fru.json -Force
#     ... -Action Set -DeviceId 0 -Set product_serial_number=ABC123 -Force
#   注意：powershell -File 方式一次只能传一个 -Set 条目，-Set 'a=1','b=2' 的逗号会被拼进第一个值；
#   需在命令行内联多个 -Set 时只能用进程内调用：
#     powershell -NoProfile -Command "& 'scripts\H3C-FRU.ps1' -Action Set -DeviceId 0 -Set 'a=1','b=2'"
#   交互式逐字段修改（回车保留当前值）：
#     ... -Action Interactive -DeviceId 0
#
# 说明：
#   - H3C HDM 的 FRU 修改是 Web 私有 API（非 Redfish），需网页会话（gettoken + Blowfish 加密登录）；
#     若网页登录不可用，会用已建立的 Redfish 凭据访问 /api/fru。
#   - 修改不可撤销；提交后会回读校验。
#   - 所有字段长度限制 32 字符；资产标签（asset_tag）必填非空。
#   - 新版 BMC（如 10.0.0.12，中科可控 XorcoreBMC / OpenBMC 风格设备）没有 /api/fru，会自动改用 Redfish FruInfo
#     只读展示，且仅支持修改资产标签（asset_tag）；其它字段只读。

[CmdletBinding()]
param(
    [string]$Base = '',
    [string]$User = 'admin',
    [string]$Pass,
    [string]$PasswordFile,
    [ValidateSet('Show', 'Set', 'Interactive', 'List')][string]$Action = 'Show',
    [string[]]$Set = @(),
    [string]$JsonFile,
    [int]$DeviceId = -1,
    [switch]$Force,
    [switch]$Json,
    [switch]$Yes,
    [string]$OutDir,
    [string]$BackupFile,
    [string]$IpmiTool,
    [string]$IpmiUser,
    [string]$IpmiPass,
    [int]$IpmiPort = 623,
    [switch]$NoIpmi,
    [switch]$IpmiPreferred,
    [string]$BackupDir,
    [string]$RestoreImage
)

# IPMI 参数先保存：dot-source lib 会在本脚本作用域初始化 $script:IpmiTool/IpmiUser/IpmiPass/IpmiPort，
# 与同名参数冲突；Connect-HDM 内的 Reset-IpmiFruSession 还会再次清空。保存到局部变量后使用。
$optIpmiTool = $IpmiTool
$optIpmiUser = $IpmiUser
$optIpmiPass = $IpmiPass
$optIpmiPort = $IpmiPort

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# lib 顶层 $script:Base 与脚本 param $Base 同名，dot-source 前先保存后恢复
$paramBase = $Base
# 常驻 host（Session-Host.ps1）进程内 lib 只允许加载一次：dot-source 会把 $script:Token /
# $script:HdmSessionReady 等会话态重置为空，等于每个动作都要重新登录，所以 host 模式下跳过。
if (-not $script:PsiHostLoad) {
    . "$PSScriptRoot\H3C-Redfish-Lib.ps1"
}
$Base = $paramBase

# Redfish 会话复用：常驻 host 内同一 Base+User 且认证指纹未变时不再打一次 login:redfish；
# CLI 单独运行（无 host）时 $script:HdmSessionReady 恒为 $null，等价于直接 Connect-HDM，行为不变。
# $script:HdmSessionReused 必须与 Config / Bios-Snapshot 里的同名函数保持同一语义：
# host 会 dot-source 多份同名 Ensure-HdmSession，后定义的覆盖先定义的，漏维护就是护栏静默失效。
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

# SecureString → 明文（内存中即时使用，不落盘）
function Get-PlainText {
    param([System.Security.SecureString]$Secure)
    if ($null -eq $Secure) { return '' }
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# 友好键 / API 键 → 友好键；未知返回 $null。
function Resolve-FruKey {
    param([string]$Name)
    foreach ($k in $script:FruFields.Keys) {
        if ($k -ieq $Name) { return $k }
        if ($script:FruFields[$k].Api -ieq $Name) { return $k }
    }
    return $null
}

# ---- GUI 契约辅助（仅 -Yes/-OutDir/-BackupFile 启用；不带这些参数时行为与改动前完全一致）----

# 规范化主机名：去协议前缀、去尾斜杠、小写（备份 host 字段与跨主机恢复校验共用）
function Get-NormalizedHost {
    param([string]$Address)
    $h = [string]$Address
    $h = $h -replace '(?i)^https?://', ''
    $h = $h.TrimEnd('/')
    return $h.ToLowerInvariant()
}

# 身份链用的主机标记：优先身份库的归一化实现（去端口等，Ruling-36），身份库缺失时退回
# Get-NormalizedHost（不 throw，保证精简部署仍可用）
function Get-FruIdentityHost {
    param([string]$Address)
    try {
        if (Get-Command -Name 'Get-FruIdentityHostPart' -ErrorAction SilentlyContinue) {
            $v = [string](Get-FruIdentityHostPart -Address $Address)
            if (-not [string]::IsNullOrWhiteSpace($v)) { return $v }
        }
    } catch { }
    return (Get-NormalizedHost -Address $Address)
}

# 当前连接设备的 SN（与 result.fields 的 product_serial_number 同源；取不到返回空串）
function Get-FruSn {
    param($Fru)
    $v = Get-FruFieldValue -Fru $Fru -Path $script:FruFields['product_serial_number'].Path
    if ($null -eq $v) { return '' }
    return ([string]$v).Trim()
}

# 追加一行 progress.jsonl（JSON Lines：{"type":"stage","data":{"stage":"<stage>"}}；无 BOM 保证每行独立）
function Write-FruProgress {
    param([string]$Stage)
    # 常驻 host 下额外透传一条管道进度事件（progress.jsonl 仍是权威记录，事件只是让 UI 不必轮询文件）
    Send-PsiProgress -Type 'stage' -Stage $Stage
    if (-not $OutDir) { return }
    $line = @{ type = 'stage'; data = @{ stage = $Stage } } | ConvertTo-Json -Compress
    [IO.File]::AppendAllText((Join-Path $OutDir 'progress.jsonl'), ($line + [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($false)))
}

# 追加一行 timer 耗时记录（JSON Lines：{"type":"timer","data":{"step":...,"ms":...,<extra>}}）。
# 由 H3C-Redfish-Lib.ps1 的 Write-RfTiming 经 Get-Command 钩子回调；不受 H3C_TIMING 开关影响（由调用方判断）。
# 只新增行，不改 stage 行格式；写文件失败一律吞掉，不影响业务与退出码。
function Write-FruTimer {
    param([string]$Step, [int]$ElapsedMs, [hashtable]$Extra = @{})
    # 常驻 host 下额外透传一条 timer 事件（data 里带 ms 与附加字段）
    $evtData = @{ ms = $ElapsedMs }
    if ($null -ne $Extra) { foreach ($k in @($Extra.Keys)) { $evtData[[string]$k] = $Extra[$k] } }
    Send-PsiProgress -Type 'timer' -Stage $Step -Data $evtData
    if (-not $OutDir) { return }
    try {
        $data = @{ step = $Step; ms = $ElapsedMs }
        if ($null -ne $Extra) {
            foreach ($k in @($Extra.Keys)) { $data[[string]$k] = $Extra[$k] }
        }
        $line = @{ type = 'timer'; data = $data } | ConvertTo-Json -Compress -Depth 6
        [IO.File]::AppendAllText((Join-Path $OutDir 'progress.jsonl'), ($line + [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

# 写 result.json（GUI 结论唯一来源；结构见设计规格第 5 节）
function Write-FruResult {
    param($Body)
    if (-not $OutDir) { return }
    [IO.File]::WriteAllText((Join-Path $OutDir 'result.json'), ($Body | ConvertTo-Json -Compress -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
}

# FRU 字段 → result.fields（{key,label,value} 数组）
function Get-FruFieldsForResult {
    param([AllowNull()]$Fru)
    $list = @()
    if ($null -eq $Fru) { return $list }
    $isStd = ($script:FruAuthMode -eq 'RedfishStandard' -or $script:FruAuthMode -eq 'RedfishOem')
    foreach ($key in $script:FruFields.Keys) {
        # 纯 IPMI 数据源（IPMI 兜底或 -IpmiPreferred，无 Redfish FruInfo）只读 12 字段，configuration_model 不展示
        if ($script:FruWriteMode -eq 'Ipmi' -and $script:FruAuthMode -ne 'RedfishBmc' -and $key -eq 'configuration_model') { continue }
        $meta = $script:FruFields[$key]
        $val = Get-FruFieldValue -Fru $Fru -Path $meta.Path
        # 标准/OEM 品牌缺失字段显示 N/A（设计 §8.2）；其他模式保持原行为（空串）
        if ($null -eq $val -or [string]::IsNullOrWhiteSpace([string]$val)) {
            if ($isStd) { $val = 'N/A' } else { $val = '' }
        }
        $list += [pscustomobject]@{ key = $key; label = $meta.Label; value = [string]$val }
    }
    return $list
}

# FRU 设备对象 → result.devices 元素（非 IPMI 数据源从 /api/fru 或 Redfish 映射；键与 Get-IpmiFruDeviceList 一致）
function ConvertTo-FruDeviceSummary {
    param([AllowNull()]$Fru)
    $id = Get-FruFieldValue -Fru $Fru -Path @('device', 'id')
    if ($null -eq $id) { $id = 0 }
    $name = Get-FruFieldValue -Fru $Fru -Path @('device', 'name')
    if ($null -eq $name) { $name = '' }
    $boardMfg = Get-FruFieldValue -Fru $Fru -Path @('board', 'manufacturer')
    $boardProduct = Get-FruFieldValue -Fru $Fru -Path @('board', 'product_name')
    $boardSerial = Get-FruFieldValue -Fru $Fru -Path @('board', 'serial_number')
    $productMfg = Get-FruFieldValue -Fru $Fru -Path @('product', 'manufacturer')
    $productName = Get-FruFieldValue -Fru $Fru -Path @('product', 'product_name')
    $productSerial = Get-FruFieldValue -Fru $Fru -Path @('product', 'serial_number')
    return [pscustomobject]@{
        id            = [int]$id
        name          = [string]$name
        boardMfg      = [string]$boardMfg
        boardProduct  = [string]$boardProduct
        boardSerial   = [string]$boardSerial
        productMfg    = [string]$productMfg
        productName   = [string]$productName
        productSerial = [string]$productSerial
    }
}

# 组装 result.json 公共结构
function New-FruResultBody {
    param(
        [bool]$Success,
        [string]$Action,
        [string]$Verify = 'noop',
        $Fields = @(),
        [string[]]$Writable = @(),
        $Written = @(),
        [bool]$SkippedAssetTag = $false,
        [string]$BackupFile = '',
        [int]$DeviceId = -1,
        [string]$DeviceName = '',
        $Devices = @()
    )
    $mode = $null
    if ($script:FruWriteMode -eq 'Ipmi') { $mode = 'Ipmi' }
    elseif ($null -ne $script:FruAuthMode) { $mode = [string]$script:FruAuthMode }
    $vendor = $null
    if ($null -ne $script:BmcVendor) { $vendor = [string]$script:BmcVendor }
    return [ordered]@{
        success         = [bool]$Success
        action          = [string]$Action
        mode            = $mode
        vendor          = $vendor
        deviceId        = $DeviceId
        deviceName      = [string]$DeviceName
        host            = (Get-NormalizedHost -Address $Base)
        fields          = @($Fields)
        writable        = @($Writable)
        written         = @($Written)
        verify          = [string]$Verify
        skippedAssetTag = [bool]$SkippedAssetTag
        backupFile      = [string]$BackupFile
        devices         = @($Devices)
    }
}

# 生成 Show 可读文本报告行（与既有非 -Json 打印循环逐行一致，控制台/落盘复用）
function Get-FruReportLines {
    param($Frus)
    $lines = New-Object System.Collections.Generic.List[string]
    $isStd = ($script:FruAuthMode -eq 'RedfishStandard' -or $script:FruAuthMode -eq 'RedfishOem')
    $idx = 0
    foreach ($f in $Frus) {
        $name = Get-FruFieldValue -Fru $f -Path @('device', 'name')
        if ($null -eq $name) { $name = '' }
        $devId = Get-FruFieldValue -Fru $f -Path @('device', 'id')
        if ($null -eq $devId) { $devId = $idx }
        $lines.Add(("=== FRU 信息（设备 id={0}，{1}）===" -f $devId, $name))
        foreach ($key in $script:FruFields.Keys) {
            # 纯 IPMI 数据源（IPMI 兜底或 -IpmiPreferred，无 Redfish FruInfo）只读 12 字段，configuration_model 不展示
            if ($script:FruWriteMode -eq 'Ipmi' -and $script:FruAuthMode -ne 'RedfishBmc' -and $key -eq 'configuration_model') { continue }
            $meta = $script:FruFields[$key]
            $val = Get-FruFieldValue -Fru $f -Path $meta.Path
            if ($null -eq $val -or [string]::IsNullOrWhiteSpace([string]$val)) {
                if ($isStd) { $val = 'N/A' } else { $val = '' }
            }
            $lines.Add(("  {0}（{1}）：{2}" -f $meta.Label, $key, $val))
        }
        $lines.Add('')
        $idx++
    }
    return $lines
}

# ---- 主流程（抽成函数：常驻 host 直接调用，不再 dot-source 整个脚本重复求值）----
# 退出码走 $script:PsiActionResult 而不是 return 值：函数里的 Write-Output（-Json 时的纯 JSON）
# 必须继续落到标准输出，一旦用 $code = Invoke-FruAction 捕获返回值就会把 JSON 一并吞掉。
function Invoke-FruAction {
    [CmdletBinding()]
    param(
        [string]$Base = '',
        [string]$User = 'admin',
        [string]$Pass,
        [string]$PasswordFile,
        [ValidateSet('Show', 'Set', 'Interactive', 'List')][string]$Action = 'Show',
        [string[]]$Set = @(),
        [string]$JsonFile,
        [int]$DeviceId = -1,
        [switch]$Force,
        [switch]$Json,
        [switch]$Yes,
        [string]$OutDir,
        [string]$BackupFile,
        [string]$IpmiTool,
        [string]$IpmiUser,
        [string]$IpmiPass,
        [int]$IpmiPort = 623,
        [switch]$NoIpmi,
        [switch]$IpmiPreferred,
        [string]$BackupDir,
        [string]$RestoreImage
    )
    $script:PsiActionResult = 0
    # IPMI 参数在上面是脚本作用域变量（dot-source lib 前保存的那份）；函数里必须按本次参数重算，
    # 否则 host 模式下读到的是 host 作用域的陈旧空值。
    $optIpmiTool = $IpmiTool
    $optIpmiUser = $IpmiUser
    $optIpmiPass = $IpmiPass
    $optIpmiPort = $IpmiPort
    # 取消安全边界 ①：动作入口（尚未连接、未写主机）
    if (Test-PsiCancelRequested) { $script:PsiActionResult = 1; return }

# GUI 契约：-OutDir 提供时第一步即建目录并写首行 progress（此后每条退出路径都先写 result.json）
$resultAction = if ($RestoreImage) { 'Restore' } elseif ($Action -eq 'List') { 'List' } elseif ($Action -eq 'Show') { 'Show' } elseif ($JsonFile) { 'Restore' } else { 'Set' }
$script:skippedAssetTag = $false
$backupFileAbs = ''
if ($OutDir) {
    New-Item -Force -ItemType Directory -Path $OutDir | Out-Null
    Write-FruProgress -Stage 'connect'
}
try {
    # 0. 参数校验：-DeviceId 合法域为 -1（不指定，语义等价设备 0）或 0-255（ipmitool 设备号为 1 字节）；
    #    越界在此直接拒绝，避免连上设备后先由 ipmitool 报范围错、再报「未找到设备」的自相矛盾消息
    if ($DeviceId -lt -1 -or $DeviceId -gt 255) {
        throw ("DeviceId 超出范围（-1 或 0-255）：{0}" -f $DeviceId)
    }

    # 1. 密码补全（-Yes 门控：无密码时不再交互，直接报错，避免 GUI 子进程挂起）
    if (-not $Pass) { $Pass = Get-LocalPassword -Username $User -PasswordFile $PasswordFile }
    if (-not $Pass -and -not $Yes) { $Pass = Get-PlainText (Read-Host -AsSecureString -Prompt 'HDM 密码') }

    # 2. 先验证 Redfish 凭据（失败即报错）；-Base 为空时由 Connect-HDM 自动发现 BMC，
    #    -Yes / -OutDir（GUI 非交互）下发现多台直接报错，不会挂起等待输入；
    #    -Json 时传 -Quiet，避免自动发现提示混入标准输出（保持纯 JSON 可解析）
    Ensure-HdmSession -Base $Base -User $User -Pass $Pass -NonInteractive:([bool]$Yes -or [bool]$OutDir) -Quiet:([bool]$Json)
    # 自动发现只写 $script:Base（Connect-HDM 的约定）。抽成函数后 $Base 是函数参数，不再与 $script:Base
    # 同体，必须显式回填：否则 result.json 的 host 会是空的（护栏测试 test-auto-discover-e2e 盯着这条）。
    # 但只允许在「本次确实新建了会话」时回填：复用会话时回填等于把「换了主机却没传 Base」悄悄变成
    # 沿用上一次的地址（写 FRU 场景下的错主机风险），此时必须由调用方显式传 Base。
    if ([string]::IsNullOrWhiteSpace($Base)) {
        if ($script:HdmSessionReused) {
            throw '常驻会话已复用但未传 Base：必须显式传 Base（不自动沿用上一次连接的主机）'
        }
        if ($script:Base) { $Base = [string]$script:Base }
    }
    # 取消安全边界 ②：连接完成、尚未开始任何 FRU 读写
    if (Test-PsiCancelRequested) { $script:PsiActionResult = 1; return }

    # IPMI 通道统一设备号：-DeviceId 不传（-1）时为设备 0；后续所有 IPMI 读写/备份/恢复都用它
    $targetFruId = if ($DeviceId -ge 0) { $DeviceId } else { 0 }

    # 3. 建立 FRU 会话：优先 Web 会话，失败回退 Redfish 凭据；
    #    仍失败（网页登录 + /api/fru 404 + FruInfo 不可用）记录 $sessionError，由 IPMI 兜底处理
    $sessionError = $null
    try {
        $mode = Connect-FruSession -Base $Base -User $User -Pass $Pass
    } catch {
        $sessionError = $_.Exception.Message
        $mode = $null
    }
    # -Json 时保持标准输出只有 JSON（便于重定向/管道解析）；非 -Json 先输出品牌识别结果
    if (-not $Json) {
        switch ($script:BmcVendor) {
            'H3C' { Write-Host '已识别设备品牌：H3C（HDM 私有接口）' }
            'Xorcore' { Write-Host '已识别设备品牌：中科可控（XorcoreBMC / Redfish）' }
            'HPE' { Write-Host '已识别设备品牌：HPE（Redfish 标准 FRU）' }
            'Dell' { Write-Host '已识别设备品牌：Dell（Redfish 标准 FRU）' }
            'Huawei' { Write-Host '已识别设备品牌：华为（Redfish 标准 FRU）' }
            'Lenovo' { Write-Host '已识别设备品牌：联想（Redfish 标准 FRU）' }
            'Inspur' { Write-Host '已识别设备品牌：浪潮（Redfish 标准 FRU）' }
            default { Write-Host '已识别设备品牌：未知（按能力自动探测）' }
        }
        switch ($mode) {
            'Web' { Write-Host '已登录 HDM（Web 会话）' }
            'Redfish' { Write-Host '已登录 HDM（Redfish 凭据访问 /api/fru）' }
            'RedfishBmc' { Write-Host '已登录 HDM（Redfish FRU 模式：仅资产标签可修改）' }
            'RedfishStandard' { Write-Host '已登录 BMC（Redfish 标准 FRU：仅资产标签可修改）' }
            'RedfishOem' { Write-Host '已登录 BMC（Redfish OEM FRU：仅资产标签可修改）' }
            default {
                if ($script:FruWriteMode -eq 'Ipmi') {
                    Write-Host '已通过 IPMI 通道读取 FRU（ipmitool 兜底）'
                } else {
                    Write-Host '已登录 HDM（Web 会话）'
                }
            }
        }
    }

    # 3.5 IPMI FRU 写入通道（按能力启用）：RedfishBmc / RedfishStandard / RedfishOem 通过 Redfish 仅资产标签可写，
    #     默认自动启用 ipmitool 写入通道（否则除资产标签外全部只读）；H3C Legacy（Web/Redfish，13 字段可写）不启用；
    #     找不到 ipmitool 或初始化失败时，会话失败场景抛回原错误，其余场景保持只读降级展示；
    #     Web/Redfish 会话成功时提示已回退该通道（避免误导现场）。
    $ipmiFallbackHint = if ($script:FruAuthMode -in @('Web', 'Redfish')) {
        "已回退 $($script:FruAuthMode) 通道，FRU 仍可正常查看与修改"
    } elseif ($script:FruAuthMode -in @('RedfishBmc', 'RedfishStandard', 'RedfishOem')) {
        '该设备仅资产标签可修改；IPMI 通道不可用，请确认设备已开启 IPMI over LAN、账号具备 IPMI 权限，并指定 ipmitool.exe'
    } else {
        'FRU 字段将以只读方式展示；如需修改非资产标签字段，请用 -IpmiTool 指定 ipmitool.exe 或设置环境变量 H3C_IPMITOOL'
    }
    $assetOnlyFru = $script:FruAuthMode -in @('RedfishBmc', 'RedfishStandard', 'RedfishOem')
    $needIpmi = (-not $NoIpmi) -and ($IpmiPreferred -or $assetOnlyFru -or $null -ne $sessionError)
    if ($needIpmi) {
        $ipmiAddress = Get-IpmiAddressFromBase -Base $Base
        $ipmiUser = if ($optIpmiUser) { $optIpmiUser } else { $User }
        $ipmiPass = if ($optIpmiPass) { $optIpmiPass } else { $Pass }
        $ipmiToolPath = Resolve-IpmiToolPath -Explicit $optIpmiTool
        if (-not $ipmiToolPath) {
            if ($null -ne $sessionError) { throw $sessionError }
            if (-not $Json) {
                Write-Host "未找到 ipmitool：$ipmiFallbackHint" -ForegroundColor Yellow
            }
        } else {
            try {
                Initialize-IpmiFruSession -Tool $ipmiToolPath -Address $ipmiAddress -Port $optIpmiPort -User $ipmiUser -Pass $ipmiPass -BackupDir $BackupDir -FruId $targetFruId
                if (-not $Json) { Write-Host '已启用 IPMI FRU 写入通道（ipmitool）' }
            } catch {
                if ($null -ne $sessionError) { throw $sessionError }
                if (-not $Json) {
                    Write-Host ("IPMI FRU 通道初始化失败：{0}；{1}" -f $_.Exception.Message, $ipmiFallbackHint) -ForegroundColor Yellow
                }
            }
        }
    }
    if ($null -ne $sessionError -and $script:FruWriteMode -ne 'Ipmi') {
        throw $sessionError   # 会话失败且 IPMI 兜底未成功 → 还原原错误
    }

    try {
        # 3.9 列出 FRU 设备（必须先于 Show/Set：List 不选中任何设备）
        if ($Action -eq 'List') {
            Write-FruProgress -Stage 'query'
            if ($script:FruWriteMode -eq 'Ipmi') {
                $devices = @(Get-IpmiFruDeviceList)
            } else {
                $devices = @(@(Get-FruInfo) | ForEach-Object { ConvertTo-FruDeviceSummary -Fru $_ })
            }
            if ($OutDir) {
                $ts = Get-Date -Format 'yyyyMMddHHmmss'
                $devJson = ConvertTo-Json -InputObject @($devices) -Depth 6
                [IO.File]::WriteAllText((Join-Path $OutDir ("fru-devices-$ts.json")), $devJson, (New-Object System.Text.UTF8Encoding($true)))
            }
            # result.json 与 -Json stdout 是同一个对象（spec §5.5：{success,action,vendor,mode,devices}）；
            # fru-devices-<ts>.json 只落盘 devices 数组（与 result.devices 一致）
            $listBody = New-FruResultBody -Success $true -Action 'List' -Verify 'noop' -Writable @(Get-FruWritableKeys) -DeviceId $DeviceId -Devices $devices
            if ($Json) {
                Write-Output ($listBody | ConvertTo-Json -Depth 6)
            } else {
                foreach ($d in @($devices)) {
                    Write-Host ("=== FRU 设备 id={0}，{1} ===" -f $d.id, $d.name)
                    Write-Host ("  board_serial_number：{0}" -f $d.boardSerial)
                    Write-Host ("  product_serial_number：{0}" -f $d.productSerial)
                }
            }
            Write-FruProgress -Stage 'done'
            Write-FruResult $listBody
            return
        }

        # 4. 镜像恢复（要求已启用 IPMI）：在 Show/Set 分支前处理
        if ($RestoreImage) {
            if ($script:FruWriteMode -ne 'Ipmi') {
                throw '未启用 IPMI 写入通道，无法执行 -RestoreImage（需要找到 ipmitool 且设备支持 IPMI）'
            }
            if (-not $Yes -and -not $Force) {
                if (-not (Read-YesNo -Prompt ("即将用镜像恢复 FRU EEPROM：{0}，继续？输入 Y 确认，直接回车取消" -f $RestoreImage))) {
                    Write-Host '已取消，未做任何修改。'
                    Write-FruResult (New-FruResultBody -Success $true -Action 'Restore' -Verify 'noop' -Writable @(Get-FruWritableKeys) -DeviceId $DeviceId -DeviceName (Get-IpmiFruDeviceName -FruId $targetFruId))
                    return
                }
            }
            Write-FruProgress -Stage 'restore'
            $restoreOk = $true
            $restoreErr = ''
            $restoreFieldsMap = $null
            try {
                Restore-IpmiFruImage -ImagePath $RestoreImage -FruId $targetFruId
                $restoreFieldsMap = Get-IpmiFruFields -FruId $targetFruId
            } catch {
                $restoreOk = $false
                $restoreErr = $_.Exception.Message
            }
            if ($restoreOk -and -not $Json) {
                Write-Host 'FRU 镜像已恢复，当前 EEPROM 字段：'
                foreach ($key in $script:FruFields.Keys) {
                    if ($key -eq 'configuration_model') { continue }
                    $val = ''
                    if ($null -ne $restoreFieldsMap -and $restoreFieldsMap.Contains($key)) { $val = [string]$restoreFieldsMap[$key] }
                    Write-Host ("  {0}（{1}）：{2}" -f $script:FruFields[$key].Label, $key, $val)
                }
            }
            $restoreAfter = $null
            # Restore-IpmiFruImage 走 ipmitool，不经 HTTP 层，Invoke-CurlRaw 的「写后清缓存」不会触发；
            # 这里补清一次（与 lib 内 Set-FruInfo 的 IPMI 分支同款），避免回读命中还原前的旧文档。
            Clear-HttpGetMemo
            try { $restoreAfter = Get-FruInfo -DeviceId $DeviceId } catch { $restoreAfter = $null }
            $restoreResultFields = @()
            $restoreDeviceName = ''
            if ($null -ne $restoreAfter) {
                $restoreResultFields = Get-FruFieldsForResult -Fru $restoreAfter
                $restoreName = Get-FruFieldValue -Fru $restoreAfter -Path @('device', 'name')
                if ($null -ne $restoreName) { $restoreDeviceName = [string]$restoreName }
            }
            $restoreVerify = if ($restoreOk) { 'passed' } else { 'failed' }
            Write-FruProgress -Stage 'done'
            Write-FruResult (New-FruResultBody -Success $restoreOk -Action 'Restore' -Verify $restoreVerify -Fields $restoreResultFields -Writable @(Get-FruWritableKeys) -DeviceId $DeviceId -DeviceName $restoreDeviceName)
            if (-not $restoreOk) {
                Write-Host ("错误：FRU 镜像恢复失败：{0}" -f $restoreErr) -ForegroundColor Red
                $script:PsiActionResult = 1
                return
            }
            return
        }

        # 4. 查看
        if ($Action -eq 'Show') {
            Write-FruProgress -Stage 'query'
            if ($DeviceId -ge 0) { $frus = @(Get-FruInfo -DeviceId $DeviceId) } else { $frus = @(Get-FruInfo) }
            $reportLines = Get-FruReportLines -Frus $frus
            if ($OutDir) {
                $ts = Get-Date -Format 'yyyyMMddHHmmss'
                $jsonText = ConvertTo-Json -InputObject @($frus) -Depth 6
                [IO.File]::WriteAllText((Join-Path $OutDir ("fru-$ts.json")), $jsonText, (New-Object System.Text.UTF8Encoding($true)))
                [IO.File]::WriteAllText((Join-Path $OutDir ("fru-$ts.txt")), (@($reportLines) -join [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($true)))
            }
            if ($Json) {
                if (-not $OutDir) { $jsonText = ConvertTo-Json -InputObject @($frus) -Depth 6 }
                Write-Output $jsonText
            } else {
                foreach ($line in $reportLines) { Write-Host $line }
            }
            Write-FruProgress -Stage 'done'
            $showDeviceName = Get-FruFieldValue -Fru $frus[0] -Path @('device', 'name')
            if ($null -eq $showDeviceName) { $showDeviceName = '' }
            Write-FruResult (New-FruResultBody -Success $true -Action 'Show' -Verify 'noop' -Fields (Get-FruFieldsForResult -Fru $frus[0]) -Writable @(Get-FruWritableKeys) -DeviceId $DeviceId -DeviceName $showDeviceName)
            return
        }

        # 5. Set / Interactive：定位设备并读取当前 payload
        Write-FruProgress -Stage 'query'
        # 指定设备号时直接按设备号取（Ipmi 模式必须如此，否则恒返回设备 0 → Select-FruDevice 找不到设备 9）
        $frus = if ($DeviceId -ge 0) { @(Get-FruInfo -DeviceId $DeviceId) } else { @(Get-FruInfo) }
        $fru = Select-FruDevice -Frus $frus -DeviceId $DeviceId
        $original = New-FruPayload -Fru $fru
        $script:IpmiSn = Get-FruSn -Fru $fru
        $selDeviceId = Get-FruFieldValue -Fru $fru -Path @('device', 'id')
        if ($null -eq $selDeviceId) { $selDeviceId = $targetFruId }
        $selDeviceName = Get-FruFieldValue -Fru $fru -Path @('device', 'name')
        if ($null -eq $selDeviceName) { $selDeviceName = '' }

        # 收集修改项：-JsonFile（友好键或 API 键）→ -Set（key=value，可多次）
        $changes = @{}
        $script:skippedAssetTag = $false
        if ($JsonFile) {
            if (-not (Test-Path -LiteralPath $JsonFile -PathType Leaf)) { throw "JSON 文件不存在：$JsonFile" }
            $raw = Get-Content -LiteralPath $JsonFile -Raw -Encoding UTF8
            if (-not $raw) { throw "JSON 文件内容为空：$JsonFile" }
            $obj = $null
            try { $obj = $raw | ConvertFrom-Json } catch { throw "JSON 解析失败：$JsonFile（$($_.Exception.Message)）" }
            if ($null -eq $obj) { throw "JSON 文件内容为空：$JsonFile" }
            # 备份元数据键（新格式备份带 SN 身份链）：只用于归属判定与展示，绝不作为 FRU 字段提交
            $metaKeys = @('identityId', 'serialAtBackup', 'deviceId', 'deviceName')
            $backupIdentityId = ''
            $backupSn = ''
            $backupHostRaw = ''
            foreach ($p in $obj.PSObject.Properties) {
                if ($p.Name -ieq 'identityId') { $backupIdentityId = ([string]$p.Value).Trim() }
                elseif ($p.Name -ieq 'sn') { $backupSn = ([string]$p.Value).Trim() }
                elseif ($p.Name -ieq 'host') { $backupHostRaw = [string]$p.Value }
            }
            $curSn = Get-FruSn -Fru $fru
            $curHost = Get-NormalizedHost -Address $Base
            $identityChain = $false
            if (-not [string]::IsNullOrWhiteSpace($backupIdentityId)) {
                # 身份链校验（spec §5.6.4）：备份身份必须与当前设备身份一致；SN 改过但属同一块板才允许恢复
                if (-not (Get-Command -Name 'Get-FruIdentityForDevice' -ErrorAction SilentlyContinue)) {
                    # 精简部署无身份库：不得把「查不到身份」当成「备份属于其它设备」，降级为旧 sn+host 硬校验
                    Write-Warning '身份库缺失，已降级为序列号校验：无法确认备份归属，按备份序列号与 HDM 地址硬校验'
                } else {
                    $curIdentityId = ''
                    try {
                        $curIdentityId = [string](Get-FruIdentityForDevice -BackupDir (Split-Path -Parent ([IO.Path]::GetFullPath($JsonFile))) -Serial $curSn -DeviceId ([int]$selDeviceId) -DeviceName ([string]$selDeviceName) -Host (Get-FruIdentityHost -Address $Base))
                    } catch {
                        $curIdentityId = ''
                    }
                    if ([string]::IsNullOrWhiteSpace($curIdentityId) -or $curIdentityId -ne $backupIdentityId) {
                        $curShow = $curIdentityId
                        if ([string]::IsNullOrWhiteSpace($curShow)) { $curShow = '未登记' }
                        throw ("备份属于其它设备，禁止恢复（备份身份：{0}，当前设备身份：{1}）" -f $backupIdentityId, $curShow)
                    }
                    $identityChain = $true
                }
            }
            foreach ($p in $obj.PSObject.Properties) {
                if ($metaKeys -icontains $p.Name) { continue }
                # 备份文件内的 sn 字段：身份链一致时只作提示（SN 变更后仍允许恢复）；旧备份（无身份链）保持硬校验
                if ($p.Name -ieq 'sn') {
                    if ($identityChain) {
                        if (-not [string]::IsNullOrEmpty($backupSn) -and -not [string]::IsNullOrEmpty($curSn) -and ($backupSn -cne $curSn)) {
                            Write-Warning ("备份序列号 '{0}' 与当前设备 '{1}' 不一致，已按身份链放行恢复" -f $backupSn, $curSn)
                        }
                        continue
                    }
                    if (-not [string]::IsNullOrEmpty($backupSn) -and -not [string]::IsNullOrEmpty($curSn) -and ($backupSn -cne $curSn)) {
                        throw '备份产品序列号与当前 HDM 不一致，禁止跨主机恢复'
                    }
                    continue
                }
                # 备份文件内的 host 字段：身份链一致时不参与判定（仅提示）；旧备份保持跨主机硬校验
                if ($p.Name -ieq 'host') {
                    if ($identityChain) {
                        $backupHost = Get-NormalizedHost -Address $backupHostRaw
                        if ($backupHost -ne $curHost) {
                            Write-Verbose ("备份来自 {0}，当前 HDM 为 {1}：身份链一致，按同一设备恢复" -f $backupHost, $curHost)
                        }
                        continue
                    }
                    $backupHost = Get-NormalizedHost -Address ([string]$p.Value)
                    if ($backupHost -ne $curHost) { throw '备份主机与当前 HDM 不一致，禁止跨主机恢复' }
                    continue
                }
                $key = Resolve-FruKey -Name $p.Name
                if (-not $key) { throw ("JSON 中的字段 {0} 不是有效的 FRU 字段（可用友好键或 API 键）" -f $p.Name) }
                # 备份中 asset_tag 为空 → 跳过该键不提交（设备端 asset_tag 必填非空，提交空值必然失败）
                if ($key -eq 'asset_tag' -and [string]::IsNullOrWhiteSpace([string]$p.Value)) {
                    $script:skippedAssetTag = $true
                    continue
                }
                $changes[$key] = [string]$p.Value
            }
        }
        foreach ($item in @($Set)) {
            if ([string]::IsNullOrEmpty([string]$item)) { continue }
            $eq = ([string]$item).IndexOf('=')
            if ($eq -lt 1) { throw "无效的 -Set 参数：$item（格式应为 key=value）" }
            $rawKey = ([string]$item).Substring(0, $eq)
            $rawVal = ([string]$item).Substring($eq + 1)
            $key = Resolve-FruKey -Name $rawKey
            if (-not $key) { throw ("未知的 FRU 字段：{0}。可用字段：{1}" -f $rawKey, ($script:FruFields.Keys -join ', ')) }
            $changes[$key] = $rawVal
        }
        if ($Action -eq 'Set' -and $changes.Count -eq 0) {
            throw '未指定修改内容：请使用 -Set key=value 或 -JsonFile <路径>'
        }

        # Redfish FRU 模式：仅资产标签可写，提前失败（避免走到提交阶段才发现）；已启用 IPMI 时不走该限制。
        if ($script:FruAuthMode -eq 'RedfishBmc' -and $script:FruWriteMode -ne 'Ipmi') {
            $bad = @($changes.Keys | Where-Object { $_ -ine 'asset_tag' })
            if ($bad.Count -gt 0) {
                $msg = "该设备仅支持修改资产标签（asset_tag）；以下字段只读：{0}" -f ($bad -join ', ')
                $msg += '。如需修改其它字段，请用 -IpmiTool 指定 ipmitool.exe 或设置环境变量 H3C_IPMITOOL（设备需支持 IPMI）'
                throw $msg
            }
        }
        # Redfish 标准/OEM 品牌：仅资产标签可写，提前失败并明确提示启用 IPMI（绝不静默跳过）
        if (($script:FruAuthMode -eq 'RedfishStandard' -or $script:FruAuthMode -eq 'RedfishOem') -and $script:FruWriteMode -ne 'Ipmi') {
            $bad = @($changes.Keys | Where-Object { $_ -ine 'asset_tag' })
            if ($bad.Count -gt 0) {
                throw ("该品牌 Redfish 仅资产标签可写，其他字段请启用 IPMI；以下字段只读：{0}" -f ($bad -join ', '))
            }
        }
        # IPMI 模式：10 个可写字段（board 4 + product 6；chassis 只读），configuration_model 不在其中，提前给出明确错误。
        if ($script:FruWriteMode -eq 'Ipmi' -and $changes.ContainsKey('configuration_model')) {
            throw '字段 configuration_model（配置型号）在 IPMI 模式下只读，无法修改'
        }

        # 交互式：逐字段提示，回车保留（已通过 -Set/-JsonFile 提交的值作为当前值）；-Yes 时跳过提示（保留当前值）
        if ($Action -eq 'Interactive') {
            $writable = @(Get-FruWritableKeys)
            if ($writable.Count -eq 1 -and $writable[0] -eq 'asset_tag') {
                Write-Host '该设备仅支持修改资产标签（asset_tag），其余字段只读。'
            }
            if (-not $Yes) {
                foreach ($key in $writable) {
                    $meta = $script:FruFields[$key]
                    $cur = if ($changes.ContainsKey($key)) { [string]$changes[$key] } else { [string]$original[$meta.Api] }
                    $prompt = "  {0}（{1}）当前：{2}，新值（回车保留）" -f $meta.Label, $key, $cur
                    $newVal = Read-Host -Prompt $prompt
                    if (-not [string]::IsNullOrEmpty([string]$newVal)) { $changes[$key] = [string]$newVal }
                }
            }
        }

        # 6. 计算差异（只显示最终值与原 payload 不同的字段）
        $diffs = @()
        foreach ($key in $script:FruFields.Keys) {
            $meta = $script:FruFields[$key]
            $old = [string]$original[$meta.Api]
            $new = if ($changes.ContainsKey($key)) { [string]$changes[$key] } else { $old }
            if ($new -cne $old) {
                $diffs += [pscustomobject]@{ Key = $key; Label = $meta.Label; Old = $old; New = $new }
            }
        }
        # no-diff：备份值 == 当前值（写入从未生效）→ result {success:true, verify:"noop"}
        if ($diffs.Count -eq 0) {
            Write-Host '未修改任何字段。'
            Write-FruProgress -Stage 'done'
            Write-FruResult (New-FruResultBody -Success $true -Action $resultAction -Verify 'noop' -Fields (Get-FruFieldsForResult -Fru $fru) -Writable @(Get-FruWritableKeys) -SkippedAssetTag $script:skippedAssetTag -BackupFile $backupFileAbs -DeviceId $selDeviceId -DeviceName $selDeviceName)
            return
        }

        Write-Host '即将修改：'
        foreach ($d in $diffs) {
            $oldShow = if ($d.Old) { $d.Old } else { '<空>' }
            $newShow = if ($d.New) { $d.New } else { '<空>' }
            Write-Host ("  {0}（{1}）：{2} -> {3}" -f $d.Label, $d.Key, $oldShow, $newShow)
        }

        # 写前确认：-Force 或 -Yes 任一满足即跳过交互确认
        if (-not $Force -and -not $Yes) {
            if (-not (Read-YesNo -Prompt '确认写入 FRU（不可撤销）？输入 Y 确认，直接回车取消')) {
                Write-Host '已取消，未做任何修改。'
                Write-FruResult (New-FruResultBody -Success $true -Action $resultAction -Verify 'noop' -Fields (Get-FruFieldsForResult -Fru $fru) -Writable @(Get-FruWritableKeys) -SkippedAssetTag $script:skippedAssetTag -BackupFile $backupFileAbs -DeviceId $selDeviceId -DeviceName $selDeviceName)
                return
            }
        }

        # 修改前自动备份：当前可写字段现值（扁平 API 键 JSON）+ host（规范化主机名）+ sn（产品序列号）
        # + 身份链元数据（serialAtBackup / deviceId / deviceName / identityId），供恢复时判定归属
        if ($BackupFile) {
            Write-FruProgress -Stage 'backup'
            $backup = [ordered]@{}
            foreach ($key in @(Get-FruWritableKeys)) {
                $backup[$script:FruFields[$key].Api] = [string]$original[$script:FruFields[$key].Api]
            }
            $backupHost = Get-NormalizedHost -Address $Base
            $backup['sn'] = Get-FruSn -Fru $fru
            $backup['host'] = $backupHost
            # 占位/空白 SN（空白/N/A/NOSN/IPv4）只记空串到 serialAtBackup；身份登记用 'NOSN' 按槽位建立（Ruling-35）
            $serialNow = ([string]$script:IpmiSn).Trim()
            $isPlaceholder = $true
            if (-not [string]::IsNullOrWhiteSpace($serialNow)) {
                try { $isPlaceholder = [bool](Test-FruPlaceholderSerial -Serial $serialNow) } catch { $isPlaceholder = $false }
            }
            $realSn = ''
            $regSerial = 'NOSN'
            if (-not $isPlaceholder) { $realSn = $serialNow; $regSerial = $serialNow }
            $backup['serialAtBackup'] = $realSn
            $backup['deviceId'] = [int]$selDeviceId
            $backup['deviceName'] = [string]$selDeviceName
            # 身份登记失败只告警：备份文件必须落盘，identityId 记空串（恢复侧会降级为序列号校验）
            $backupIdentityId = ''
            try {
                $identityDir = Split-Path -Parent ([IO.Path]::GetFullPath($BackupFile))
                $backupIdentityId = [string](Register-FruIdentityDevice -BackupDir $identityDir -Serial $regSerial -DeviceId ([int]$selDeviceId) -DeviceName ([string]$selDeviceName) -Host (Get-FruIdentityHost -Address $Base))
            } catch {
                $backupIdentityId = ''
                Write-Warning ('字段备份身份登记失败（不影响备份）：{0}' -f $_.Exception.Message)
            }
            $backup['identityId'] = $backupIdentityId
            [IO.File]::WriteAllText($BackupFile, ($backup | ConvertTo-Json -Compress -Depth 5), (New-Object System.Text.UTF8Encoding($true)))
            $backupFileAbs = [IO.Path]::GetFullPath($BackupFile)
        }

        # 7. 提交并回读校验
        $submit = @{}
        foreach ($d in $diffs) { $submit[$d.Key] = $d.New }
        Write-FruProgress -Stage 'write'
        $null = Set-FruInfo -Fru $fru -Changes $submit -FruId ([int]$selDeviceId) -DeviceName ([string]$selDeviceName)
        # IPMI 写入会自动整块备份 EEPROM；result.json 的 backupFile 使用该镜像更有价值。
        if ($script:IpmiLastBackup) { $backupFileAbs = [IO.Path]::GetFullPath([string]$script:IpmiLastBackup) }

        Write-FruProgress -Stage 'verify'
        # 回读同样按设备号取（Ipmi 模式下 Get-FruInfo 不带设备号恒为设备 0，会误报「未找到设备 ID」）
        $afterFrus = if ($DeviceId -ge 0) { @(Get-FruInfo -DeviceId $DeviceId) } else { @(Get-FruInfo) }
        $after = Select-FruDevice -Frus $afterFrus -DeviceId $DeviceId
        $mismatch = @()
        foreach ($d in $diffs) {
            $got = Get-FruFieldValue -Fru $after -Path $script:FruFields[$d.Key].Path
            if ($null -eq $got) { $got = '' }
            if ([string]$got -cne [string]$d.New) {
                $mismatch += ("{0}（期望 {1}，实际 {2}）" -f $d.Label, $d.New, $got)
            }
        }
        $writtenList = @($diffs | ForEach-Object { [pscustomobject]@{ key = $_.Key; label = $_.Label; old = $_.Old; new = $_.New } })
        if ($mismatch.Count -eq 0) {
            Write-Host 'FRU 已更新，回读校验通过。'
            Write-FruProgress -Stage 'done'
            Write-FruResult (New-FruResultBody -Success $true -Action $resultAction -Verify 'passed' -Fields (Get-FruFieldsForResult -Fru $after) -Writable @(Get-FruWritableKeys) -Written $writtenList -SkippedAssetTag $script:skippedAssetTag -BackupFile $backupFileAbs -DeviceId $selDeviceId -DeviceName $selDeviceName)
        } else {
            Write-Host ("FRU 回读校验失败：{0}" -f ($mismatch -join '；')) -ForegroundColor Red
            Write-FruResult (New-FruResultBody -Success $false -Action $resultAction -Verify 'failed' -Fields (Get-FruFieldsForResult -Fru $after) -Writable @(Get-FruWritableKeys) -Written $writtenList -SkippedAssetTag $script:skippedAssetTag -BackupFile $backupFileAbs -DeviceId $selDeviceId -DeviceName $selDeviceName)
            $script:PsiActionResult = 1
            return
        }
    } finally {
        # 写操作后保留网页会话供下次连接复用（缓存未生效时函数内部仍会正常注销）
        Disconnect-HdmWeb -KeepSession
    }
} catch {
    Write-Host ("错误：" + $_.Exception.Message) -ForegroundColor Red
    # 异常路径也必须先写 result.json 再 exit 1（GUI ProgressScanner 依赖 result.json 出现 = 进度 1.0）
    $catchFields = @()
    if ($null -ne $frus -and @($frus).Count -gt 0) { $catchFields = Get-FruFieldsForResult -Fru @($frus)[0] }
    $catchWritable = @()
    if ($script:FruAuthMode) { $catchWritable = @(Get-FruWritableKeys) }
    $catchWritten = @()
    if ($null -ne $diffs -and @($diffs).Count -gt 0) {
        $catchWritten = @($diffs | ForEach-Object { [pscustomobject]@{ key = $_.Key; label = $_.Label; old = $_.Old; new = $_.New } })
    }
    Write-FruResult (New-FruResultBody -Success $false -Action $resultAction -Verify 'noop' -Fields $catchFields -Writable $catchWritable -Written $catchWritten -SkippedAssetTag $script:skippedAssetTag -BackupFile $backupFileAbs)
    $script:PsiActionResult = 1
    return
}
}

# ---- 执行守卫 ----
# host 模式（Session-Host.ps1 已置 $script:PsiHostLoad）：只定义函数，不执行主流程、不 exit，
# 否则会把常驻进程带走；CLI 单独 -File 运行时走原来的路径，退出码/标准输出/结果文件逐字不变。
if (-not $script:PsiHostLoad) {
    # CLI 没有管道：取消钩子恒为 $false（host 模式下由 Session-Host.ps1 提供同名函数，此处不覆盖）
    function Test-PsiCancelRequested { return $false }
    function Send-PsiProgress { param([string]$Type, [string]$Stage, $Data) }
    Invoke-FruAction @PSBoundParameters
    exit $script:PsiActionResult
}
