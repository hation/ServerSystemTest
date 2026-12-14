# scripts/H3C-CheckAll.ps1
# H3C UniServer R4930 G5 修改结果核对脚本（只读，不发 PATCH/POST）
#
# 用途：
#   逐项比对"当前值 / 待生效值" vs 目标值，判定：通过 / 已提交待重启 / 不符合 / 需确认 / 不适用 / 查询失败，
#   输出屏幕分组汇总 + CSV（列：Category, Item, Field, Expected, Actual, Pending, Verdict, Note）。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-CheckAll.ps1 `
#       -Base http://<hdm-ip> -User admin -Pass <pwd> [-OutCsv <path>] [-ManifestPath <path>]
#
# 行为：
#   - 只读：仅 GET（连接可能走 Session 登录 POST，属认证步骤；全程无任何写操作）；
#   - 判定语义（设计 4.8）：通过=当前值=目标值；已提交待重启=当前≠目标但待生效值=目标值；
#     不符合=当前值与待生效值均≠目标值；需确认=允许值无法判定/语义等价存疑/待定项（ikvm、ipmi_lan_access、
#     factory_default_configuration_accounts）；不适用=HBA 直通不支持 RAID 策略等；查询失败=字段缺失/资源不可读；
#   - 修复旧脚本 bug：C-State 属性名用真实字段 GlobalC-stateControl（旧脚本误用 Global-c-stateControl）；
#   - manifest.bios 每项逐项判定，confirm 项与 change 项一视同仁（确认项也显示当前是否符合）；
#   - 语义等价：CorePerformanceBoost=Auto≡Enabled（Note 说明）；BootOrder 整体判定（USB 归 Hard Disk 类）；
#     rdrand 当前 Auto 且注册表允许值不含 Enabled → 需确认（Auto 即默认启用）；
#   - BMC：eth0/eth1 活动地址来源（bmc_ip_source）、eth1 Oem 管理口类型（bmc_mgmt_port）、
#     NetworkProtocol（ikvm / ipmi_lan_access 待定项）、factory_default_configuration_accounts 需 HDM Web 确认；
#   - 账号：Get-AccountList 只读列表，密码无法经 API 验证 → 需确认；
#   - 存储：StorageControllers[0].Model 含 HBA → 6 个 I/O policy 项不适用、raid_level 无卷通过；
#   - 单项资源读取失败 → 该行 查询失败，继续其余项；
#   - 不指定 -OutCsv 时默认 outputs/H3C-check-YYYYMMDD-HHmmss.csv（时间戳防覆盖）。

[CmdletBinding()]
param(
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$PasswordFile,
    [string]$OutCsv,
    [string]$ManifestPath = 'scripts/bios-targets.json',
    [ValidateSet('Socket', 'Die')]
    [string]$MemoryInterleave,
    [string]$Brand,
    [string]$MapPath,
    [string]$TargetPath = '',
    [switch]$AllowNeedsConfirm
)

$ErrorActionPreference = 'Stop'
# 注意：lib 顶层 $script:Base 与脚本 param $Base 同名同作用域（dot-source 后会被重置为 $null），先保存后恢复
$paramBase = $Base
. "$PSScriptRoot\H3C-Redfish-Lib.ps1"
$Base = $paramBase

$script:results = New-Object System.Collections.Generic.List[object]

# 结果行收集（列顺序：Category, Item, Field, Expected, Actual, Pending, Verdict, Note）
function Add-CheckRow {
    param(
        [string]$Category,
        [string]$Item,
        [string]$Field,
        [string]$Expected,
        $Actual,
        $Pending,
        [string]$Verdict,
        [string]$Note
    )
    $script:results.Add([pscustomobject]@{
        Category = $Category
        Item     = $Item
        Field    = $Field
        Expected = $Expected
        Actual   = $Actual
        Pending  = $Pending
        Verdict  = $Verdict
        Note     = $Note
    })
}

# 安全取值：字段不存在 → $null
function Get-Attr {
    param($Obj, [string]$Name)
    if ($null -ne $Obj -and $Obj.PSObject.Properties.Name -contains $Name) { return $Obj.$Name }
    return $null
}

# SecureString → 明文（内存中即时使用，不落盘）
function Get-PlainText {
    param([System.Security.SecureString]$Secure)
    if ($null -eq $Secure) { return '' }
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# Manager 资源基路径：优先统一资源解析的 ManagerId，缺失时回退 1。
function Get-RfManagerPath {
    $mgrId = [string]$script:RfRes.ManagerId
    if ([string]::IsNullOrWhiteSpace($mgrId)) { $mgrId = '1' }
    return ('/redfish/v1/Managers/' + $mgrId)
}

# 按接口 Id 取路径：优先统一资源解析结果（大小写不敏感），缺失时按 ManagerId 回退构造。
function Get-RfEthPath {
    param([string]$Id)
    foreach ($p in @($script:RfRes.EthernetInterfaces)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$p) -and (([string]$p -split '/')[-1] -ieq $Id)) { return [string]$p }
    }
    return ((Get-RfManagerPath) + '/EthernetInterfaces/' + $Id)
}

# ---- 主流程 ----
try {
    # 1. 参数补全 + 连接 HDM（Basic → Session）
    # 未传 -Base 时由 Connect-HDM 自动发现 BMC（不再交互询问地址）
    if (-not $User) { $User = Read-Host -Prompt 'HDM 用户名' }
    if (-not $Pass) { $Pass = Get-LocalPassword -Username $User -PasswordFile $PasswordFile }
    if (-not $Pass) { $Pass = Get-PlainText (Read-Host -AsSecureString -Prompt 'HDM 密码') }
    Connect-HDM -Base $Base -User $User -Pass $Pass -NonInteractive:$false
    Write-Host "已连接 $script:Base（认证方式：$script:AuthMode）"
    # -AllowNeedsConfirm 在只读核对中不改变任何判定（该保护只作用于写入侧），显式提示避免误解
    if ($AllowNeedsConfirm) {
        Write-Host '提示：本脚本只读核对，-AllowNeedsConfirm 不改变核对结果（仅为与一键脚本参数对齐）。'
    }

    # 1a. 品牌：显式 -Brand 优先；与自动识别不同则按该品牌重新解析资源/能力（不静默回落）。
    #     非 H3C 只渲染 manifest 行 + 未支持/待确认分节
    $effectiveBrand = Resolve-RfActiveBrand -Brand $Brand
    $isH3C = ($effectiveBrand -ieq 'H3C')
    # H3C 专属核对项由品牌 profile 的 checkItems 声明（设计 §7.2），其他品牌未声明则不执行
    $script:checkItems = @()
    try {
        $script:checkItems = @(Get-JsonPropertyValue -Object (Get-RfBrandProfile -Brand $effectiveBrand) -Name 'checkItems')
    } catch { $script:checkItems = @() }
    function Test-CheckItem {
        param([string]$Name)
        foreach ($c in @($script:checkItems)) {
            if ($null -ne $c -and ([string]$c) -ieq $Name) { return $true }
        }
        return $false
    }

    # 1b. 服务器标识（写入 CSV"服务器SN"列）：优先 ComputerSystem.SerialNumber，
    #     回退 Chassis/1.SerialNumber，仍无则"未知"；读取失败不中止
    $serverSn = ''
    try {
        $sys = Get-Rf $script:RfRes.System
        if ($sys -and $sys.SerialNumber) { $serverSn = [string]$sys.SerialNumber }
    } catch { }
    if (-not $serverSn) {
        try {
            $ch = Get-Rf ('/redfish/v1/Chassis/' + [string]$script:RfRes.ChassisId)
            if ($ch -and $ch.SerialNumber) { $serverSn = [string]$ch.SerialNumber }
        } catch { }
    }
    if (-not $serverSn) { $serverSn = '未知' }
    Write-Host "服务器 SN：$serverSn"

    # 2. 清单（H3C：Legacy 清单；非 H3C：requirements+map 编译成同形行）
    if ($isH3C) {
        if (-not (Test-Path -LiteralPath $ManifestPath)) {
            $cand = Join-Path $PSScriptRoot $ManifestPath
            if (Test-Path -LiteralPath $cand) { $ManifestPath = $cand }
            else { throw "清单文件不存在：$ManifestPath（也尝试过 $cand）" }
        }
    }
    $manifest = Get-ActiveManifest -Brand $effectiveBrand -ManifestPath $ManifestPath -MapPath $MapPath -TargetPath $TargetPath

    # 2b. 内存交错模式选择（Die=MongoDB / Socket=其他，默认），按模式过滤清单（与一键脚本一致）；仅 H3C 生效
    if ($isH3C) {
        if (-not $MemoryInterleave) {
            $miChoice = Read-Host '内存交错模式：1=Die（MongoDB） 2=Socket（其他，默认）'
            $MemoryInterleave = if ($miChoice -match '^1$') { 'Die' } else { 'Socket' }
        }
        $isDie = ($MemoryInterleave -ieq 'Die')
        if ($isDie) {
            $manifest.bios = @($manifest.bios | Where-Object {
                (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $true)
            })
        } else {
            $manifest.bios = @($manifest.bios | Where-Object {
                (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $false)
            })
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($MemoryInterleave)) {
        Write-Host '该品牌不支持内存交错快捷项，已忽略'
    }

    # 3. 读当前值 / 待生效值（Settings 读取失败不中止：整节按字段缺失判定）
    $biosDoc = $null
    $biosErr = ''
    try { $biosDoc = Get-Rf $script:RfRes.Bios } catch { $biosErr = $_.Exception.Message }
    if ($null -eq $biosDoc) { throw "读取 BIOS 当前值失败：$biosErr" }
    $current = $biosDoc.Attributes
    # 预热注册表发现：复用刚读到的 Bios 文档（含 AttributeRegistry），避免重复读大文档
    $null = Get-BiosRegistry -BiosDoc $biosDoc
    $settings = $null
    try { $settings = (Get-Rf $script:RfRes.BiosSettings).Attributes } catch { $settings = $null }

    # 4. 允许值合并（注册表优先 + 参考表补齐），供 Note 与 rdrand 特殊判定
    $allowed = @{}
    foreach ($item in @($manifest.bios)) {
        $f = [string]$item.field
        if (-not $allowed.ContainsKey($f)) {
            $list = @(Get-AllowedValues -Name $f) + @(Get-ReferenceAllowed -Name $f)
            $allowed[$f] = @($list | Select-Object -Unique)
        }
    }

    # ---- 5. manifest.bios 逐项判定 ----
    # 目录合并会为未在目标表点名的项生成 target 为空的行：这类行没有目标值，不参与核对
    $unconfiguredCount = 0
    foreach ($item in @($manifest.bios)) {
        if ([string]::IsNullOrWhiteSpace([string]$item.target)) { $unconfiguredCount++; continue }
        $field = [string]$item.field
        $target = [string]$item.target
        $mode = if ($null -ne $item.mode) { [string]$item.mode } else { 'change' }
        $curVal = Get-Attr $current $field
        $penVal = Get-Attr $settings $field
        $allowList = if ($allowed.ContainsKey($field)) { @($allowed[$field]) } else { @() }
        $allowText = if ($allowList.Count -gt 0) { '允许值：' + ($allowList -join ' | ') } else { '允许值：未知' }

        $noteParts = @()
        $actualShow = $curVal
        $pendingShow = $penVal
        $verdict = $null

        # boot_order：清单字段 BootOrder 不是真实属性，按 BootOrder1..4 整体判定（USB 归 Hard Disk 类）
        if ($field -eq 'BootOrder') {
            $bo1 = Get-Attr $current 'BootOrder1'
            $bo2 = Get-Attr $current 'BootOrder2'
            $bo3 = Get-Attr $current 'BootOrder3'
            $bo4 = Get-Attr $current 'BootOrder4'
            $actualShow = "$bo1 > $bo2 > $bo3 > $bo4"
            $pendingShow = ''
            if ($bo1 -ieq 'Hard Disk' -and $bo2 -ieq 'Network') {
                $verdict = '通过'
                $noteParts += 'USB 归 Hard Disk 类，BootOrder3 不能填 USB；前两类顺序已满足'
            } else {
                $verdict = '不符合'
                $noteParts += 'USB 归 Hard Disk 类，不能单独设项；前两类应为 Hard Disk>Network'
            }
        }
        # rdrand：注册表为权威允许值来源（设计 2.2）；当前 Auto 且允许值不含 Enabled → Auto 即默认启用
        elseif ($field -eq 'RDSEEDandRDRANDControl' -and $curVal -ieq 'Auto') {
            $regAllowed = @(Get-AllowedValues -Name $field)
            if ($regAllowed.Count -gt 0 -and -not ($regAllowed -contains 'Enabled')) {
                $verdict = '需确认'
                $noteParts += 'Auto 即默认启用（注册表允许值不含 Enabled，目标 Enabled 无法精确判定；注册表允许值：' + ($regAllowed -join ' | ') + '）'
            } else {
                $verdict = Get-Verdict -Current $curVal -Pending $penVal -Target $target
                if ($verdict -eq '查询失败') { $noteParts += '字段不存在于当前 Attributes，或资源不可读' }
            }
        }
        else {
            $verdict = Get-Verdict -Current $curVal -Pending $penVal -Target $target
            if ($verdict -eq '查询失败') { $noteParts += '字段不存在于当前 Attributes，或资源不可读' }
        }

        # 语义等价：CorePerformanceBoost Auto≡Enabled（Auto 即开启核心性能加速）。
        # 清单目标若为 Enabled 而当前为 Auto → 等价视为 通过（否则会误判不符合）。
        if ($field -eq 'CorePerformanceBoost' -and $curVal -ieq 'Auto' -and $target -ieq 'Enabled') {
            $verdict = '通过'
        }
        # 语义等价说明
        if ($field -eq 'CorePerformanceBoost') {
            $noteParts += 'Auto≡Enabled（等价语义：Auto 即开启核心性能加速）'
        }
        # 允许值说明（BootOrder 为复合判定，不带允许值）
        if ($field -ne 'BootOrder' -and $allowText -ne '允许值：未知') { $noteParts += $allowText }
        if ($item.note) { $noteParts += [string]$item.note }
        if ($mode -eq 'confirm') { $noteParts += 'mode=confirm（确认项，与修改项同等核对）' }

        # needs-confirm（品牌映射待确认）：强制“需确认”，并在末尾“待确认”分节单列；Apply 永不写入。
        $isNeedsConfirm = ([string]$item.status -eq 'needs-confirm')
        if ($isNeedsConfirm) {
            $verdict = '需确认'
            $noteParts += '品牌映射待确认，未写入'
        }
        $rowCategory = if ($isNeedsConfirm) { '待确认' } else { 'BIOS' }

        Add-CheckRow -Category $rowCategory -Item $item.key -Field $field -Expected $target `
            -Actual $actualShow -Pending $pendingShow -Verdict $verdict -Note ($noteParts -join '；')
    }
    if ($unconfiguredCount -gt 0) {
        Write-Host ("（另有 {0} 项未在目标表配置目标值，已跳过核对；需要在目标表中点名并给出 target 才会核对/写入）" -f $unconfiguredCount)
    }

    # ---- 6. 内置确认项（设计 2.1，不在清单中，仅核对；含 C-State 属性名 bug 修复）----
    # 仅当品牌 profile 的 checkItems 声明 bios_builtins 时执行（H3C 声明；其他品牌不执行）
    if (Test-CheckItem 'bios_builtins') {
    $builtIns = @(
        @{ Item = '启动模式';     Field = 'BootMode';            Target = 'UEFI' },
        @{ Item = 'C-State';      Field = 'GlobalC-stateControl'; Target = 'Disabled' },
        @{ Item = '控制台重定向'; Field = 'ConsoleRedirection';  Target = 'Enabled' },
        @{ Item = 'SMT';          Field = 'SMTMode';             Target = 'Enabled' },
        @{ Item = 'SR-IOV';       Field = 'SRIOVSupport';        Target = 'Enabled' },
        @{ Item = 'SVM';          Field = 'SVMControl';          Target = 'Enabled' },
        @{ Item = '串口波特率';   Field = 'SerialPortBaudrate';  Target = '115200' },
        @{ Item = '串口流控';     Field = 'FlowControl';         Target = 'None' }
    )
    foreach ($bi in $builtIns) {
        $curVal = Get-Attr $current $bi.Field
        $penVal = Get-Attr $settings $bi.Field
        $v = Get-Verdict -Current $curVal -Pending $penVal -Target $bi.Target
        $note = if ($v -eq '查询失败') { '字段不存在于当前 Attributes' } else { '允许值：未知' }
        Add-CheckRow -Category 'BIOS' -Item $bi.Item -Field $bi.Field -Expected $bi.Target `
            -Actual $curVal -Pending $penVal -Verdict $v -Note $note
    }
    # PXE 启动（复合：OCP3.0Pxe + NetworkBoot 均 Enabled）
    $pxe1 = Get-Attr $current 'OCP3.0Pxe'
    $pxe2 = Get-Attr $current 'NetworkBoot'
    $pxeActual = "OCP3.0Pxe=$pxe1, NetworkBoot=$pxe2"
    if ($pxe1 -ieq 'Enabled' -and $pxe2 -ieq 'Enabled') {
        Add-CheckRow -Category 'BIOS' -Item 'PXE 启动' -Field 'OCP3.0Pxe/NetworkBoot' -Expected 'Enabled' -Actual $pxeActual -Pending '' -Verdict '通过' -Note 'OCP3.0Pxe 与 NetworkBoot 均开启'
    } else {
        Add-CheckRow -Category 'BIOS' -Item 'PXE 启动' -Field 'OCP3.0Pxe/NetworkBoot' -Expected 'Enabled' -Actual $pxeActual -Pending '' -Verdict '不符合' -Note 'OCP3.0Pxe 与 NetworkBoot 需均开启'
    }
    }

    # ---- 7. BMC 网络（单项读取失败 → 对应行 查询失败，继续）----
    # bmc_ip_source：H3C 由 checkItems 声明；非 H3C 由 manifest.bmc_network（品牌编译结果）驱动。
    # management_network_port / network_protocol 仍仅 H3C checkItems 执行。
    $checkBmcIp = (Test-CheckItem 'bmc_ip_source') -or ((-not $isH3C) -and (@($manifest.bmc_network).Count -gt 0))
    $checkMgmtPort = Test-CheckItem 'management_network_port'
    $checkNetProto = Test-CheckItem 'network_protocol'
    $mgmtIfaces = @()
    $selectedMgmt = $null
    $eth1 = $null
    $np = $null
    if ($checkBmcIp) {
        $mgmtIfaces = @(Get-ManagementInterfaces)
        $selectedMgmt = Select-ManagementInterface
    }
    if ($checkMgmtPort) {
        $ethPath = [string]$script:RfRes.ManagementInterface
        if ([string]::IsNullOrWhiteSpace($ethPath)) { $ethPath = Get-RfEthPath 'eth1' }
        try { $eth1 = Get-Rf $ethPath } catch { $eth1 = $null }
    }
    if ($checkNetProto) {
        try { $np = Get-Rf ((Get-RfManagerPath) + '/NetworkProtocol') } catch { $np = $null }
    }

    # bmc_ip_source：优先清单 interface 命中的管理口；未命中时回退 profile 选中的管理口
    if ($checkBmcIp) {
    foreach ($bm in @($manifest.bmc_network)) {
        $target = [string]$bm.addressOrigin
        $ifaceName = if ($null -ne $bm.interface) { [string]$bm.interface } else { '' }
        $active = $null
        $activeFrom = ''
        $targetIface = $null
        if ($ifaceName) {
            foreach ($i in $mgmtIfaces) {
                if ([string]$i.Id -ieq $ifaceName) { $targetIface = $i; break }
            }
        }
        # 清单指定接口缺失：H3C 保持“查询失败（清单指定接口不可读）”语义；
        # 非 H3C 的编译清单 interface 可能只是 fallback 字面量，回退到 profile 选中的管理口。
        if ((-not $isH3C) -and $null -eq $targetIface -and $null -ne $selectedMgmt) { $targetIface = $selectedMgmt }
        if ($null -eq $targetIface) {
            Add-CheckRow -Category 'BMC' -Item $bm.key -Field 'IPv4Addresses[].AddressOrigin' -Expected $target `
                -Actual '读取失败' -Pending '' -Verdict '查询失败' -Note "清单指定接口 $ifaceName 不可读或不存在"
            continue
        }
        if (-not [string]::IsNullOrWhiteSpace($targetIface.Address) -and $targetIface.Address -ne '0.0.0.0') {
            $active = $targetIface
            $activeFrom = [string]$targetIface.Id
        }
        if ($null -eq $active) {
            Add-CheckRow -Category 'BMC' -Item $bm.key -Field 'IPv4Addresses[].AddressOrigin' -Expected $target `
                -Actual '无活动 IPv4' -Pending '' -Verdict '查询失败' -Note "接口 $ifaceName 无有效 IPv4 地址"
        } else {
            $origin = [string]$active.AddressOrigin
            $v = if ($origin -ieq $target) { '通过' } else { '不符合' }
            $note = "当前活动地址来源为 $origin（$activeFrom $($active.Address)）；目标 $target；改 DHCP 由 H3C-SetBmcDhcp.ps1 单独执行（本脚本只读）"
            Add-CheckRow -Category 'BMC' -Item $bm.key -Field 'IPv4Addresses[].AddressOrigin' -Expected $target `
                -Actual $origin -Pending '' -Verdict $v -Note $note
        }
    }
    }

    # bmc_mgmt_port：eth1 Oem.ManagementNetworkPort[].Type = Dedicated
    if ($checkMgmtPort) {
    $portType = $null
    if ($null -ne $eth1 -and $null -ne $eth1.Oem -and $null -ne $eth1.Oem.Public -and $null -ne $eth1.Oem.Public.ManagementNetworkPort) {
        $portType = @($eth1.Oem.Public.ManagementNetworkPort)[0].Type
    }
    if ($null -eq $eth1) {
        Add-CheckRow -Category 'BMC' -Item 'bmc_mgmt_port' -Field 'eth1.Oem.ManagementNetworkPort[].Type' -Expected 'Dedicated' `
            -Actual '读取失败' -Pending '' -Verdict '查询失败' -Note 'eth1 资源不可读'
    } elseif ($portType -ieq 'Dedicated') {
        Add-CheckRow -Category 'BMC' -Item 'bmc_mgmt_port' -Field 'eth1.Oem.ManagementNetworkPort[].Type' -Expected 'Dedicated' `
            -Actual $portType -Pending '' -Verdict '通过' -Note 'eth1 管理口类型=Dedicated'
    } elseif ($null -eq $portType) {
        Add-CheckRow -Category 'BMC' -Item 'bmc_mgmt_port' -Field 'eth1.Oem.ManagementNetworkPort[].Type' -Expected 'Dedicated' `
            -Actual '无 Oem 字段' -Pending '' -Verdict '需确认' -Note '无 Oem.ManagementNetworkPort 字段，需在 HDM Web 确认'
    } else {
        Add-CheckRow -Category 'BMC' -Item 'bmc_mgmt_port' -Field 'eth1.Oem.ManagementNetworkPort[].Type' -Expected 'Dedicated' `
            -Actual $portType -Pending '' -Verdict '不符合' -Note "当前管理口类型为 $portType"
    }
    }

    # ikvm / ipmi_lan_access（ikvm 需确认 license；ipmi_lan_access 按真实状态判定）
    if ($checkNetProto) {
    $kvmVal = if ($null -ne $np -and $null -ne $np.KVMIP) { $np.KVMIP.ProtocolEnabled } else { $null }
    $ipmiVal = if ($null -ne $np -and $null -ne $np.IPMI) { $np.IPMI.ProtocolEnabled } else { $null }
    if ($null -eq $np) {
        Add-CheckRow -Category 'BMC' -Item 'ikvm' -Field 'KVMIP.ProtocolEnabled' -Expected 'Enabled' -Actual '读取失败' -Pending '' -Verdict '查询失败' -Note 'NetworkProtocol 资源不可读'
        Add-CheckRow -Category 'BMC' -Item 'ipmi_lan_access' -Field 'IPMI.ProtocolEnabled' -Expected 'Enabled' -Actual '读取失败' -Pending '' -Verdict '查询失败' -Note 'NetworkProtocol 资源不可读'
    } else {
        $ikvmVerdict = '需确认'; $ikvmNote = '服务状态：License 是否激活需另查（HDM Web 许可管理）'
        if ($kvmVal -eq $true) { $ikvmVerdict = '通过'; $ikvmNote = 'KVMIP 已启用；License 激活状态另查（HDM Web 许可管理）' }
        Add-CheckRow -Category 'BMC' -Item 'ikvm' -Field 'KVMIP.ProtocolEnabled' -Expected 'Enabled' -Actual $kvmVal -Pending '' -Verdict $ikvmVerdict -Note $ikvmNote
        if ($ipmiVal -eq $true) {
            Add-CheckRow -Category 'BMC' -Item 'ipmi_lan_access' -Field 'IPMI.ProtocolEnabled' -Expected 'Enabled' -Actual $ipmiVal -Pending '' -Verdict '通过' -Note 'IPMI LAN 已启用（HDM Web 访问设置→IPMI/DCMI）'
        } else {
            Add-CheckRow -Category 'BMC' -Item 'ipmi_lan_access' -Field 'IPMI.ProtocolEnabled' -Expected 'Enabled' -Actual $ipmiVal -Pending '' -Verdict '不符合' -Note 'IPMI LAN 未启用（HDM Web 访问设置→IPMI/DCMI）'
        }
    }

    # factory_default_configuration_accounts：组合判定 = 账号启用 + IPMI LAN 开 + SOL（ConsoleRedirection）开
    $fdAcc = $null; $fdAccName = ''
    try {
        $fdList = @(Get-AccountList)
        $fdAdmin = @($fdList | Where-Object { $_.UserName -ieq 'admin' })
        if ($fdAdmin.Count -gt 0) { $fdAcc = [bool]$fdAdmin[0].Enabled; $fdAccName = [string]$fdAdmin[0].UserName }
    } catch { $fdAcc = $null }
    $fdIpmi = if ($null -eq $np) { $null } else { [bool]$ipmiVal }
    $fdSol = if ($null -eq $current) { $null } else { ([string]$current.ConsoleRedirection -ieq 'Enabled') }
    $fdAccText = if ($null -eq $fdAcc) { '未知' } elseif ($fdAcc) { "启用($fdAccName)" } else { "禁用($fdAccName)" }
    $fdIpmiText = if ($null -eq $fdIpmi) { '未知' } else { $(if ($fdIpmi) { '开' } else { '关' }) }
    $fdSolText = if ($null -eq $fdSol) { '未知' } else { $(if ($fdSol) { '开' } else { '关' }) }
    $fdActual = "账号=$fdAccText；IPMI LAN=$fdIpmiText；SOL=$fdSolText"
    if ($null -eq $fdAcc -or $null -eq $fdIpmi -or $null -eq $fdSol) {
        Add-CheckRow -Category 'BMC' -Item 'factory_default_configuration_accounts' -Field '账号/IPMI/SOL 组合' -Expected '三项均启用' -Actual $fdActual -Pending '' -Verdict '需确认' -Note "组合判定部分不可读：$fdActual"
    } elseif ($fdAcc -and $fdIpmi -and $fdSol) {
        Add-CheckRow -Category 'BMC' -Item 'factory_default_configuration_accounts' -Field '账号/IPMI/SOL 组合' -Expected '三项均启用' -Actual $fdActual -Pending '' -Verdict '通过' -Note '账号启用 + IPMI LAN 开 + SOL 开，三项均满足'
    } else {
        Add-CheckRow -Category 'BMC' -Item 'factory_default_configuration_accounts' -Field '账号/IPMI/SOL 组合' -Expected '三项均启用' -Actual $fdActual -Pending '' -Verdict '不符合' -Note "组合判定未全满足：$fdActual"
    }
    }

    # ---- 8. 账号（只读列表；密码无法验证 → 需确认）----
    # H3C 由 checkItems 声明；非 H3C 只要清单声明账号且 profile 声明可写，就核对账号存在性，
    # 与 Apply 的账号写入范围保持一致（避免“Apply 写了、CheckAll 不报”）。
    $accountsWriteCapable = $false
    if ($null -ne $script:RfRes -and $null -ne $script:RfRes.Capabilities) {
        $acctCap = Get-JsonPropertyValue -Object $script:RfRes.Capabilities -Name 'accountsWrite'
        if ($null -ne $acctCap) { $accountsWriteCapable = [bool]$acctCap }
    }
    $checkAccounts = (Test-CheckItem 'accounts') -or ((-not $isH3C) -and (@($manifest.accounts).Count -gt 0) -and $accountsWriteCapable)
    if ($checkAccounts) {
    $accErr = ''
    $accList = @()
    try { $accList = @(Get-AccountList) } catch { $accErr = $_.Exception.Message }
    foreach ($accItem in @($manifest.accounts)) {
        $uname = [string]$accItem.username
        if ($accErr) {
            Add-CheckRow -Category '账号' -Item $uname -Field '存在' -Expected '存在' -Actual '读取失败' -Pending '' -Verdict '查询失败' -Note "AccountService 读取失败：$accErr"
            continue
        }
        $found = @($accList | Where-Object { $_.UserName -ieq $uname })
        if ($found.Count -gt 0) {
            $a = $found[0]
            Add-CheckRow -Category '账号' -Item $uname -Field 'UserName/RoleId/Enabled' -Expected '存在（密码需人工确认）' `
                -Actual "$($a.UserName)($($a.RoleId),Enabled=$($a.Enabled))" -Pending '' -Verdict '需确认' `
                -Note '密码无法经 API 验证，需人工确认'
        } else {
            Add-CheckRow -Category '账号' -Item $uname -Field '存在' -Expected '存在' -Actual '不存在' -Pending '' -Verdict '不符合' -Note '账号不存在于 AccountService'
        }
    }
    }

    # ---- 9. 存储（HBA 直通 → I/O policy 不适用；raid_level 无卷通过）----
    if (Test-CheckItem 'storages') {
    $ctrlModel = ''
    $volCount = $null
    $storageErr = ''
    try {
        $coll = Get-Rf $script:RfRes.StorageCollection
        $member = @($coll.Members)[0]
        if ($member) {
            $storage = Get-Rf ([string]$member.'@odata.id')
            if ($null -ne $storage) {
                $ctrl = @($storage.StorageControllers)[0]
                if ($ctrl) { $ctrlModel = [string]$ctrl.Model }
                if ($null -ne $storage.Volumes -and $storage.Volumes.'@odata.id') {
                    $vols = Get-Rf ([string]$storage.Volumes.'@odata.id')
                    $volCount = if ($null -ne $vols) { @($vols.Members).Count } else { $null }
                }
            }
        }
    } catch { $storageErr = $_.Exception.Message }

    # 需求 I/O_policy 段 6 项：auto_rebuild/read/write/disk_cache/boot_drive/raid_level
    # 设计文档：RAID 策略（auto_rebuild/read/write_policy/disk_cache_policy/raid_level）在 HBA 下全部不适用；
    # 非 HBA 控制器才按卷数判定 raid_level（通过/不符合/查询失败）。
    $policyItems = @(
        @{ Item = 'auto_rebuild';      Expected = '-' },
        @{ Item = 'read_policy';       Expected = '-' },
        @{ Item = 'write_policy';      Expected = '-' },
        @{ Item = 'disk_cache_policy'; Expected = 'enable' },
        @{ Item = 'boot_drive';        Expected = 'PD:0,boot tag' }
    )
    function Add-RaidLevelRow {
        param([string]$ModelText, $VolCount, [string]$FailNote)
        if ($null -eq $VolCount) {
            Add-CheckRow -Category '存储' -Item 'raid_level' -Field 'raid_level' -Expected 'No' -Actual '卷数量未知' -Pending '' -Verdict '查询失败' -Note "卷列表读取失败（$FailNote）"
        } elseif ($VolCount -eq 0) {
            Add-CheckRow -Category '存储' -Item 'raid_level' -Field 'raid_level' -Expected 'No' -Actual '卷数量=0' -Pending '' -Verdict '通过' -Note '当前无 RAID 卷（目标 No）'
        } else {
            Add-CheckRow -Category '存储' -Item 'raid_level' -Field 'raid_level' -Expected 'No' -Actual "卷数量=$VolCount" -Pending '' -Verdict '不符合' -Note "存在 $VolCount 个逻辑卷，请核对 RAID 级别"
        }
    }
    if ($storageErr -or $ctrlModel -eq '') {
        foreach ($p in $policyItems) {
            Add-CheckRow -Category '存储' -Item $p.Item -Field $p.Item -Expected $p.Expected -Actual '读取失败' -Pending '' -Verdict '查询失败' -Note "存储资源读取失败：$storageErr"
        }
        Add-RaidLevelRow -ModelText '' -VolCount $null -FailNote $storageErr
    } elseif ($ctrlModel -match 'HBA') {
        foreach ($p in $policyItems) {
            Add-CheckRow -Category '存储' -Item $p.Item -Field $p.Item -Expected $p.Expected -Actual "控制器：$ctrlModel" -Pending '' -Verdict '不适用' -Note "HBA 直通（$ctrlModel），不支持 RAID 策略"
        }
        # raid_level：HBA 直通不支持 RAID 级别 → 不适用（设计文档明列，非按卷数判定）
        Add-CheckRow -Category '存储' -Item 'raid_level' -Field 'raid_level' -Expected 'No' -Actual "控制器：$ctrlModel" -Pending '' -Verdict '不适用' -Note "HBA 直通（$ctrlModel），不支持 RAID 级别"
    } else {
        foreach ($p in $policyItems) {
            Add-CheckRow -Category '存储' -Item $p.Item -Field $p.Item -Expected $p.Expected -Actual "控制器：$ctrlModel" -Pending '' -Verdict '需确认' -Note "控制器 $ctrlModel；需在控制器 Oem.Public 或 HDM 中逐项确认"
        }
        Add-RaidLevelRow -ModelText $ctrlModel -VolCount $volCount -FailNote ''
    }
    }

    # ---- 9b. 非 H3C：未支持 / 待确认（品牌映射缺失）单列；Apply 永不写入 ----
    # 已由 manifest.bmc_network 实际核对的管理口项不再重复列为“未支持”。
    $bmcNetworkKeys = @(@($manifest.bmc_network) | ForEach-Object { [string]$_.key })
    $unsupportedRows = @($manifest.unsupported)
    $needsConfirmBiosRows = @($manifest.bios | Where-Object { [string]$_.status -eq 'needs-confirm' })
    if (-not $isH3C -and $unsupportedRows.Count -gt 0) {
        foreach ($u in $unsupportedRows) {
            if ($bmcNetworkKeys -contains [string]$u.key) { continue }
            $status = [string]$u.status
            $isNeedsConfirm = ($status -ieq 'needs-confirm')
            $rowLabel = if ($isNeedsConfirm) { '待确认（品牌映射缺失）' } else { '未支持' }
            $rowVerdict = if ($isNeedsConfirm) { '需确认' } else { '未支持' }
            $rowCategory = if ($isNeedsConfirm) { '待确认' } else { '未支持' }
            Add-CheckRow -Category $rowCategory -Item ([string]$u.key) -Field '(品牌映射)' -Expected '' `
                -Actual $rowLabel -Pending '' -Verdict $rowVerdict -Note ([string]$u.reason)
        }
    }

    # ---- 10. 输出：屏幕（逐行 + 分组计数）+ CSV ----
    Write-Host ''
    Write-Host "=== 核对结果（共 $($script:results.Count) 项）==="
    foreach ($row in $script:results) {
        Write-Host ("  [{0}] {1}/{2}（{3}）：当前={4} 待生效={5} 目标={6}" -f $row.Verdict, $row.Category, $row.Item, $row.Field, $row.Actual, $row.Pending, $row.Expected)
    }
    Write-Host ''
    Write-Host '=== 汇总（按判定分组）==='
    $script:results | Group-Object Verdict | Sort-Object Name | ForEach-Object {
        Write-Host ("  {0}：{1} 项" -f $_.Name, $_.Count)
    }
    # 非 H3C：末尾单列“未支持 / 待确认（品牌映射缺失）”
    if (-not $isH3C -and ($unsupportedRows.Count -gt 0 -or $needsConfirmBiosRows.Count -gt 0)) {
        Write-Host ''
        Write-Host '=== 未支持 / 待确认（品牌映射缺失）==='
        foreach ($u in $unsupportedRows) {
            $status = [string]$u.status
            $label = if ($status -ieq 'needs-confirm') { '待确认（品牌映射缺失）' } else { '未支持' }
            Write-Host ("  [{0}] {1}（{2}）：{3}" -f $label, [string]$u.key, [string]$u.label, [string]$u.reason)
        }
        foreach ($nr in $needsConfirmBiosRows) {
            Write-Host ("  [待确认（品牌映射）] {0}（{1}）：{2}" -f [string]$nr.key, [string]$nr.field, '品牌映射待确认，未写入')
        }
    }

    # CSV（默认 outputs/H3C-check-<时间戳>.csv，时间戳防覆盖；同名则追加序号）
    if (-not $OutCsv) {
        $outDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'outputs'
        if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
        $baseName = 'H3C-check-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
        $OutCsv = Join-Path $outDir ($baseName + '.csv')
        $i = 1
        while (Test-Path -LiteralPath $OutCsv) {
            $OutCsv = Join-Path $outDir ($baseName + '-' + $i + '.csv')
            $i++
        }
    }
    # 服务器SN 列：每行标注所属服务器，便于 37 台区分与合并
    $script:results | ForEach-Object {
        if (-not $_.PSObject.Properties.Name.Contains('服务器SN')) {
            $_ | Add-Member -MemberType NoteProperty -Name '服务器SN' -Value $serverSn -Force
        }
    }
    $script:results | Export-Csv -LiteralPath $OutCsv -NoTypeInformation -Encoding UTF8
    Write-Host ''
    Write-Host "核对结果已写入 CSV：$OutCsv"
    Write-Host '说明：本脚本只读，没有修改任何参数。'
} catch {
    Write-Host "错误：$($_.Exception.Message)"
    exit 1
}
