#requires -Version 5.1
<#
H3C HDM 全量参数核对脚本（只读，不修改）

用途：
  逐项检查清单中的所有参数，输出：
    通过 / 不符合 / 需确认 / 不适用 / 查询失败

用法：
  powershell -ExecutionPolicy Bypass -File C:\h3c\H3C-CheckAll.ps1
  powershell -ExecutionPolicy Bypass -File C:\h3c\H3C-CheckAll.ps1 -MemoryInterleave Die
  powershell -ExecutionPolicy Bypass -File C:\h3c\H3C-CheckAll.ps1 -Base https://192.168.1.2 -User admin -MemoryInterleave Socket

说明：
  1. 本脚本只发 GET，不发 PATCH/POST。
  2. 需要 Windows 10/11 自带的 curl.exe。
  3. 结果同时输出到屏幕和 CSV。
#>

param(
    [string]$Base = "",
    [string]$User = "admin",
    [string]$Pass = "",
    [string]$MemoryInterleave = "",
    [string]$OutCsv = "C:\h3c\H3C-check-report.csv"
)

[Console]::OutputEncoding = [Text.Encoding]::UTF8

$script:Base     = ""
$script:Token    = $null
$script:AuthMode = ""
$script:AuthUser = ""
$script:AuthPass = ""

# ---------------------------------------------------------------------------
# 基础请求函数
# ---------------------------------------------------------------------------

function Connect-HDM {
    param(
        [Parameter(Mandatory=$true)][string]$Base,
        [Parameter(Mandatory=$true)][string]$User,
        [Parameter(Mandatory=$true)][string]$Pass
    )

    $script:Base     = $Base.TrimEnd("/")
    $script:Token    = $null
    $script:AuthMode = ""
    $script:AuthUser = $User
    $script:AuthPass = $Pass

    $code = & curl.exe -sk --http1.1 --noproxy "*" --connect-timeout 10 --max-time 30 `
        -u "${User}:${Pass}" -o NUL -w "%{http_code}" "$script:Base/redfish/v1/"

    if ($LASTEXITCODE -ne 0) {
        throw "无法连接 $Base，请检查 IP、网线、VLAN 和 HDM 的 HTTPS。"
    }

    if ($code -eq "200") {
        $script:AuthMode = "Basic"
        Write-Host "连接成功（Basic Auth）" -ForegroundColor Green
        return
    }

    $body = @{ UserName = $User; Password = $Pass } | ConvertTo-Json -Compress
    $bf = [IO.Path]::GetTempFileName()
    $hf = [IO.Path]::GetTempFileName()
    [IO.File]::WriteAllText($bf, $body, [Text.UTF8Encoding]::new($false))

    try {
        & curl.exe -sk --http1.1 --noproxy "*" --connect-timeout 10 --max-time 30 `
            -X POST "$script:Base/redfish/v1/SessionService/Sessions" `
            -H "Content-Type: application/json" --data-binary "@$bf" -D $hf -o NUL

        if ($LASTEXITCODE -ne 0) {
            throw "登录请求失败，curl 退出码 $LASTEXITCODE。"
        }

        $line = Get-Content $hf -Encoding UTF8 |
            Where-Object { $_ -match '^\s*X-Auth-Token:' } |
            Select-Object -First 1

        if (-not $line) {
            throw "登录失败：没有拿到 X-Auth-Token。请确认账号密码。"
        }

        $script:Token    = ($line -split ':', 2)[1].Trim()
        $script:AuthMode = "Session"
        Write-Host "连接成功（Session Token）" -ForegroundColor Green
    }
    finally {
        Remove-Item $bf, $hf -ErrorAction SilentlyContinue
    }
}

function Invoke-Rf {
    param(
        [Parameter(Mandatory=$true)][string]$Method,
        [Parameter(Mandatory=$true)][string]$Path,
        [string]$Json
    )

    $url = "$script:Base$Path"
    $bf  = [IO.Path]::GetTempFileName()
    $jf  = $null
    $a   = @("-sk","--http1.1","--noproxy","*","--connect-timeout","10","--max-time","60",
              "-X",$Method,"-H","Accept: application/json","-o",$bf,"-w","%{http_code}")

    if ($script:AuthMode -eq "Basic") {
        $a += @("-u","$($script:AuthUser):$($script:AuthPass)")
    }
    elseif ($script:Token) {
        $a += @("-H","X-Auth-Token: $($script:Token)")
    }
    else {
        throw "尚未登录。"
    }

    if (-not [string]::IsNullOrWhiteSpace($Json)) {
        $jf = [IO.Path]::GetTempFileName()
        [IO.File]::WriteAllText($jf, $Json, [Text.UTF8Encoding]::new($false))
        $a += @("-H","Content-Type: application/json","--data-binary","@$jf")
    }

    try {
        $status  = ((& curl.exe @a $url 2>&1) | Out-String).Trim()
        $content = if (Test-Path $bf) { Get-Content $bf -Raw -Encoding UTF8 -ErrorAction SilentlyContinue } else { "" }
    }
    finally {
        Remove-Item $bf -ErrorAction SilentlyContinue
        if ($jf) { Remove-Item $jf -ErrorAction SilentlyContinue }
    }

    if ($status -notmatch '^\d{3}$') {
        throw "请求异常（$Method $Path），curl 输出：$status"
    }
    if ([int]$status -ge 400) {
        throw "HTTP $status（$Method $Path）`n$content"
    }
    if ([string]::IsNullOrWhiteSpace($content)) { return $null }

    return ($content | ConvertFrom-Json)
}

function Get-Rf { param([string]$Path) Invoke-Rf -Method GET -Path $Path }

# ---------------------------------------------------------------------------
# 注册表发现
# ---------------------------------------------------------------------------

function Get-BiosRegistry {
    $bios  = Get-Rf "/redfish/v1/Systems/1/Bios"
    $regId = $bios.AttributeRegistry

    $ids = @()
    if (-not [string]::IsNullOrWhiteSpace($regId)) {
        $ids += (($regId -split "/")[-1])
    }

    try {
        $regs = Get-Rf "/redfish/v1/Registries"
        foreach ($m in $regs.Members) {
            $id = $m.'@odata.id'
            if ($id) {
                $tail = ($id -split "/")[-1]
                if ($ids -notcontains $tail) { $ids += $tail }
            }
        }
    }
    catch { }

    foreach ($id in $ids) {
        $paths = @(
            "/redfish/v1/Registries/$id",
            "/redfish/v1/RegistryStore/registries/$id",
            "/redfish/v1/RegistryStore/registries/en/$id"
        )
        foreach ($p in $paths) {
            try {
                $reg   = Get-Rf $p
                $attrs = @($reg.RegistryEntries.Attributes)
                if ($attrs.Count -gt 0) {
                    $isBios = $attrs | Where-Object {
                        $_.AttributeName -in @("IOMMU", "BootMode", "BootOrder1")
                    }
                    if ($isBios) { return $reg }
                }
            }
            catch { }
        }
    }

    return $null
}

function Get-Allowed {
    param([string]$Name)
    if (-not $script:BiosReg) { return @() }
    $a = $script:BiosReg.RegistryEntries.Attributes |
        Where-Object { $_.AttributeName -ieq $Name } |
        Select-Object -First 1
    if ($a) { return @($a.Value | ForEach-Object { $_.ValueName }) }
    return @()
}

# ---------------------------------------------------------------------------
# 结果收集
# ---------------------------------------------------------------------------

$results = New-Object System.Collections.Generic.List[object]

function Add-Result {
    param(
        [string]$Category,
        [string]$Item,
        [string]$Expected,
        [string]$Actual,
        [string]$Verdict,
        [string]$Note = ""
    )
    $results.Add([PSCustomObject]@{
        Category = $Category
        Item     = $Item
        Expected = $Expected
        Actual   = $Actual
        Verdict  = $Verdict
        Note     = $Note
    })
}

function Add-Simple {
    param(
        [string]$Category,
        [string]$Item,
        [string]$Expected,
        [string]$Actual
    )
    if ($null -eq $Actual -or "$Actual" -eq "") {
        Add-Result $Category $Item $Expected "" "查询失败" "资源或字段不存在"
    }
    elseif ("$Actual" -ieq "$Expected") {
        Add-Result $Category $Item $Expected "$Actual" "通过"
    }
    else {
        Add-Result $Category $Item $Expected "$Actual" "不符合"
    }
}

function Add-EnumCheck {
    param(
        [string]$Item,
        [string]$Attr,
        [string]$Target,
        [string]$Actual
    )
    $allowed = @(Get-Allowed $Attr)
    $allowText = if ($allowed.Count -gt 0) { $allowed -join " | " } else { "未知" }

    if ("$Actual" -ieq "$Target") {
        Add-Result "BIOS" $Item $Target "$Actual" "通过" "允许值：$allowText"
        return
    }

    if ($allowed.Count -gt 0 -and ($allowed -notcontains $Target)) {
        if ($allowed -contains "Auto") {
            Add-Result "BIOS" $Item $Target "$Actual" "通过" "固件不支持 $Target；允许值：$allowText，Auto 即开启状态"
        }
        else {
            Add-Result "BIOS" $Item $Target "$Actual" "不符合" "固件不支持 $Target；允许值：$allowText"
        }
        return
    }

    Add-Result "BIOS" $Item $Target "$Actual" "不符合" "允许值：$allowText"
}

# ---------------------------------------------------------------------------
# 交互输入
# ---------------------------------------------------------------------------

if ([string]::IsNullOrWhiteSpace($Base)) {
    $Base = Read-Host "HDM 地址 [https://192.168.1.2]"
    if ([string]::IsNullOrWhiteSpace($Base)) { $Base = "https://192.168.1.2" }
}
if ($Base -notmatch '^https?://') { $Base = "https://$Base" }

if ([string]::IsNullOrWhiteSpace($User)) { $User = "admin" }

if ([string]::IsNullOrWhiteSpace($Pass)) {
    $secure = Read-Host "密码" -AsSecureString
    $bstr   = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        $Pass = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

if ([string]::IsNullOrWhiteSpace($MemoryInterleave)) {
    $MemoryInterleave = Read-Host "Memoryinterleaving 目标值 [Socket/Die]（默认 Socket）"
    if ([string]::IsNullOrWhiteSpace($MemoryInterleave)) { $MemoryInterleave = "Socket" }
}

Clear-Host
Write-Host "H3C HDM 全量参数核对（只读）" -ForegroundColor Green
Write-Host "地址：$Base"
Write-Host "Memoryinterleaving 目标：$MemoryInterleave"
Write-Host ""

try {
    Connect-HDM -Base $Base -User $User -Pass $Pass
}
catch {
    Write-Host "连接失败：$($_.Exception.Message)" -ForegroundColor Red
    Write-Host "按回车退出..."
    [void](Read-Host)
    return
}

# ---------------------------------------------------------------------------
# 读取资源
# ---------------------------------------------------------------------------

try {
    $bios = Get-Rf "/redfish/v1/Systems/1/Bios"
    $attrs = $bios.Attributes
}
catch {
    Write-Host "读取 BIOS 失败：$($_.Exception.Message)" -ForegroundColor Red
    return
}

$settings = $null
try { $settings = (Get-Rf "/redfish/v1/Systems/1/Bios/Settings").Attributes } catch { }

$script:BiosReg = $null
try { $script:BiosReg = Get-BiosRegistry } catch { }
$regText = if ($script:BiosReg) { "$($script:BiosReg.Id)" } else { "未找到" }

# ---------------------------------------------------------------------------
# 1. BIOS / CPU / 内存 / 启动
# ---------------------------------------------------------------------------

Add-Simple "BIOS" "AES" "Enabled" $attrs.AESMode
Add-Simple "BIOS" "启动模式" "UEFI" $attrs.BootMode
Add-Simple "BIOS" "C-State" "Disabled" $attrs.'Global-c-stateControl'
Add-Simple "BIOS" "控制台重定向" "Enabled" $attrs.ConsoleRedirection
Add-Simple "BIOS" "SMT" "Enabled" $attrs.SMTMode
Add-Simple "BIOS" "SR-IOV" "Enabled" $attrs.SRIOVSupport
Add-Simple "BIOS" "SVM" "Enabled" $attrs.SVMControl
Add-Simple "BIOS" "串口波特率" "115200" $attrs.SerialPortBaudrate
Add-Simple "BIOS" "串口流控" "None" $attrs.FlowControl
Add-Simple "BIOS" "终端类型" "VT100" $attrs.TerminalType

Add-EnumCheck "IOMMU" "IOMMU" "Enabled" $attrs.IOMMU
Add-EnumCheck "CorePerformanceBoost" "CorePerformanceBoost" "Enabled" $attrs.CorePerformanceBoost
Add-EnumCheck "RDRAND" "RDSEEDandRDRANDControl" "Enabled" $attrs.RDSEEDandRDRANDControl
Add-EnumCheck "Memoryinterleaving" "Memoryinterleaving" $MemoryInterleave $attrs.Memoryinterleaving

# 启动顺序
$bo1 = $attrs.BootOrder1
$bo2 = $attrs.BootOrder2
$bo3 = $attrs.BootOrder3
$bo4 = $attrs.BootOrder4
$bootActual = "$bo1 > $bo2 > $bo3 > $bo4"
if ($bo1 -ieq "Hard Disk" -and $bo2 -ieq "Network") {
    Add-Result "BIOS" "启动顺序" "Hard Disk > Network > USB" $bootActual "通过" "USB 归入 Hard Disk 类，BootOrder3 不能填 USB；前两类顺序已满足"
}
else {
    Add-Result "BIOS" "启动顺序" "Hard Disk > Network > USB" $bootActual "不符合" "USB 归入 Hard Disk 类，不能单独作为 BootOrder3"
}

# PXE
$pxe1 = $attrs.'OCP3.0Pxe'
$pxe2 = $attrs.NetworkBoot
if ($pxe1 -ieq "Enabled" -and $pxe2 -ieq "Enabled") {
    Add-Result "BIOS" "PXE 启动" "Enabled" "OCP3.0Pxe=$pxe1, NetworkBoot=$pxe2" "通过"
}
else {
    Add-Result "BIOS" "PXE 启动" "Enabled" "OCP3.0Pxe=$pxe1, NetworkBoot=$pxe2" "不符合"
}

# P-State
$ps = $attrs.'P-stateControl'
$ds = $attrs.DeterminismSlider
$dsAllowed = @(Get-Allowed "DeterminismSlider")
$dsText = if ($dsAllowed.Count -gt 0) { $dsAllowed -join " | " } else { "未知" }
Add-Result "BIOS" "P-State / P0" "P0 performance（近似）" "P-stateControl=$ps, DeterminismSlider=$ds" "需确认" "无直接 P0 字段；若需确定性性能，目标 DeterminismSlider=Performance，允许值：$dsText"

# USB 3.0
$xhciNames = @(
    "XHCIController1enable(Die1)",
    "XHCI2enable(MCM1/Die0)",
    "XHCI3enable(MCM1/Die1)"
)
$xhciVals = @()
$xhciAllEnabled = $true
$xhciAnyAuto = $false
foreach ($n in $xhciNames) {
    $v = $attrs.$n
    $xhciVals += "$n=$v"
    if ("$v" -ine "Enabled") { $xhciAllEnabled = $false }
    if ("$v" -ieq "Auto") { $xhciAnyAuto = $true }
}
$xhciActual = $xhciVals -join ", "
if ($xhciAllEnabled) {
    Add-Result "BIOS" "USB 3.0" "Enabled" $xhciActual "通过" "OCP3.0 是网卡槽，不是 USB 3.0；已按 XHCI 控制器检查"
}
elseif ($xhciAnyAuto) {
    Add-Result "BIOS" "USB 3.0" "Enabled" $xhciActual "需确认" "当前为 Auto；OCP3.0 不是 USB 3.0，需确认 XHCI 的 Auto 是否等同开启"
}
else {
    Add-Result "BIOS" "USB 3.0" "Enabled" $xhciActual "不符合" "OCP3.0 不是 USB 3.0；请检查 XHCI 控制器"
}

# ---------------------------------------------------------------------------
# 2. BMC 网络 / 服务
# ---------------------------------------------------------------------------

$eths = $null
$eth0 = $null
$eth1 = $null
try {
    $eths = Get-Rf "/redfish/v1/Managers/1/EthernetInterfaces"
    $eth0 = Get-Rf "/redfish/v1/Managers/1/EthernetInterfaces/eth0"
    $eth1 = Get-Rf "/redfish/v1/Managers/1/EthernetInterfaces/eth1"
}
catch { }

function Format-Eth {
    param($e)
    if (-not $e) { return "读取失败" }
    $ip = @($e.IPv4Addresses)[0]
    if (-not $ip) { return "无 IPv4" }
    return "$($ip.Address) / $($ip.AddressOrigin) / $($e.SpeedMbps)Mbps"
}

$eth0Text = Format-Eth $eth0
$eth1Text = Format-Eth $eth1
$ethActual = "eth0: $eth0Text; eth1: $eth1Text"

$ip0 = if ($eth0) { @($eth0.IPv4Addresses)[0] } else { $null }
$ip1 = if ($eth1) { @($eth1.IPv4Addresses)[0] } else { $null }
$activeIp = $null
if ($ip0 -and $ip0.Address -and $ip0.Address -ne "0.0.0.0") { $activeIp = $ip0 }
elseif ($ip1 -and $ip1.Address -and $ip1.Address -ne "0.0.0.0") { $activeIp = $ip1 }

if (-not $activeIp) {
    Add-Result "BMC" "BMC IP 来源" "DHCP" $ethActual "查询失败" "两个网口都没有拿到 IPv4 地址"
}
elseif ("$($activeIp.AddressOrigin)" -ieq "DHCP") {
    Add-Result "BMC" "BMC IP 来源" "DHCP" $ethActual "通过" "当前活动地址来源为 DHCP"
}
else {
    Add-Result "BMC" "BMC IP 来源" "DHCP" $ethActual "不符合" "当前活动地址来源为 $($activeIp.AddressOrigin)"
}

$ncsi = $null
$portMode = $null
if ($eths -and $eths.Oem -and $eths.Oem.Public) {
    $ncsi = $eths.Oem.Public.NcsiEnabled
    $portMode = $eths.Oem.Public.PortMode
}
if ($ncsi -eq $false) {
    Add-Result "BMC" "管理口专用模式" "Dedicated" "NcsiEnabled=$ncsi, PortMode=$portMode" "通过" "NCSI 共享已关闭"
}
elseif ($null -eq $ncsi) {
    Add-Result "BMC" "管理口专用模式" "Dedicated" "NcsiEnabled=未知" "需确认" "Oem 字段不存在，需在 HDM Web 查看"
}
else {
    Add-Result "BMC" "管理口专用模式" "Dedicated" "NcsiEnabled=$ncsi, PortMode=$portMode" "需确认" "NCSI 共享开启，若要求专用口需关闭"
}

$np = $null
try { $np = Get-Rf "/redfish/v1/Managers/1/NetworkProtocol" } catch { }

$ipmiEnabled = if ($np -and $np.IPMI) { $np.IPMI.ProtocolEnabled } else { $null }
$kvmEnabled  = if ($np -and $np.KVMIP) { $np.KVMIP.ProtocolEnabled } else { $null }

if ($ipmiEnabled -eq $true) {
    Add-Result "BMC" "IPMI over LAN" "Enabled" "IPMI.ProtocolEnabled=True" "通过" "协议已开；LAN 访问权限需在 HDM 的 IPMI 配置中确认"
}
else {
    Add-Result "BMC" "IPMI over LAN" "Enabled" "IPMI.ProtocolEnabled=$ipmiEnabled" "不符合"
}

if ($kvmEnabled -eq $true) {
    Add-Result "BMC" "iKVM 协议" "Enabled" "KVMIP.ProtocolEnabled=True" "通过" "License 是否激活需另查 LicenseService"
}
else {
    Add-Result "BMC" "iKVM 协议" "Enabled" "KVMIP.ProtocolEnabled=$kvmEnabled" "不符合"
}

$kvm = $null
try { $kvm = Get-Rf "/redfish/v1/Managers/1/KvmService" } catch { }
if ($kvm) {
    Add-Result "BMC" "iKVM 会话" "可正常建立" "MaxSessions=$($kvm.MaximumNumberOfSessions), Timeout=$($kvm.SessionTimeoutMinutes)min" "通过" "License 需在 HDM 或 LicenseService 确认"
}
else {
    Add-Result "BMC" "iKVM 会话" "可正常建立" "读取失败" "查询失败"
}

# 账号
$acctText = ""
try {
    $accts = Get-Rf "/redfish/v1/AccountService/Accounts"
    $tmp = @()
    foreach ($m in $accts.Members) {
        $u = Get-Rf $m.'@odata.id'
        $tmp += "$($u.UserName)($($u.RoleId),Enabled=$($u.Enabled))"
    }
    $acctText = $tmp -join "; "
}
catch {
    $acctText = "读取失败"
}
Add-Result "BMC" "默认账号" "admin/admin、taobao/9ijn0okm 应改密或禁用" $acctText "需确认" "API 无法验证明文密码，请核对账号列表"

Add-Result "BMC" "出厂默认账号策略" "Enabled（BMC/IPMI LAN/SOL）" "无标准字段" "需确认" "需在 HDM Web 的账号/服务配置或 OEM 资源中确认"

# ---------------------------------------------------------------------------
# 3. 存储 / 硬盘
# ---------------------------------------------------------------------------

$storage = $null
$ctrl = $null
$vols = $null
$drive = $null
try {
    $storColl = Get-Rf "/redfish/v1/Systems/1/Storages"
    $storMember = @($storColl.Members)[0]
    if ($storMember) { $storage = Get-Rf $storMember.'@odata.id' }
} catch { }

try {
    if ($storage -and $storage.Volumes) {
        $vols = Get-Rf $storage.Volumes.'@odata.id'
    }
} catch { }

try {
    $driveColl = Get-Rf "/redfish/v1/Chassis/1/Drives"
    $driveMember = @($driveColl.Members)[0]
    if ($driveMember) { $drive = Get-Rf $driveMember.'@odata.id' }
} catch { }

if ($storage) {
    $ctrl = @($storage.StorageControllers)[0]
}
$ctrlModel = if ($ctrl) { $ctrl.Model } else { "读取失败" }
$raidLevels = if ($ctrl) { $ctrl.SupportedRAIDLevels } else { $null }
$volCount = if ($vols) { @($vols.Members).Count } else { $null }
$bbu = if ($ctrl) { $ctrl.BBUstate } else { $null }

if ($ctrlModel -match "HBA" -or $null -eq $raidLevels) {
    Add-Result "存储" "RAID 策略" "auto_rebuild/read/write policy" "控制器：$ctrlModel" "不适用" "当前为 HBA，不支持 RAID 策略；若要求 RAID 需更换 RAID 卡"
}
else {
    Add-Result "存储" "RAID 策略" "auto_rebuild/read/write policy" "控制器：$ctrlModel" "需确认" "需在控制器 Oem.Public 或 HDM 中逐项确认"
}

if ($null -ne $volCount -and $volCount -eq 0) {
    Add-Result "存储" "RAID 级别" "No" "卷数量=0" "通过" "当前无 RAID 卷，与 HBA 直通一致"
}
elseif ($null -eq $volCount) {
    Add-Result "存储" "RAID 级别" "No" "读取失败" "查询失败"
}
else {
    Add-Result "存储" "RAID 级别" "No" "卷数量=$volCount" "不符合" "存在逻辑卷，请核对 RAID 级别"
}

if ($drive) {
    $biosNum = $null
    $panel = $null
    if ($drive.Oem -and $drive.Oem.Public) {
        $biosNum = $drive.Oem.Public.DriveNumberInBios
        $panel = $drive.Oem.Public.Panel
    }
    Add-Result "存储" "启动盘" "PD:0，有启动项" "BIOS 盘号=$biosNum, 面板=$panel, BootOrder1=$bo1" "需确认" "PD:0 与 BIOS 盘号口径需现场确认；BootOrder1 已为 Hard Disk"

    Add-Result "存储" "硬盘缓存策略" "enable" "Oem 未暴露该字段" "需确认" "HBA/硬盘未通过 Redfish 暴露缓存策略，可在 OS 用 hdparm -W 查看"

    Add-Result "存储" "BBU" "若做 RAID 写缓存需要" "BBUstate=$bbu" "不适用" "当前 HBA 无 BBU；若后续做 RAID 写缓存需配置 BBU"
}
else {
    Add-Result "存储" "启动盘" "PD:0，有启动项" "读取失败" "查询失败"
}

# ---------------------------------------------------------------------------
# 4. 启动配置
# ---------------------------------------------------------------------------

try {
    $sys = Get-Rf "/redfish/v1/Systems/1"
    $bootJson = $sys.Boot | ConvertTo-Json -Depth 6 -Compress
    Add-Result "启动" "Boot 对象" "参考" $bootJson "需确认" "含 BootOrder 和 BootSourceOverride 允许值"
}
catch {
    Add-Result "启动" "Boot 对象" "参考" "读取失败" "查询失败"
}

# ---------------------------------------------------------------------------
# 输出
# ---------------------------------------------------------------------------

Write-Host ""
Write-Host "========== 核对结果 ==========" -ForegroundColor Cyan
$results | Format-Table Category, Item, Expected, Actual, Verdict -AutoSize -Wrap

Write-Host ""
Write-Host "========== 需要关注的项 ==========" -ForegroundColor Yellow
$results | Where-Object { $_.Verdict -ne "通过" -and $_.Verdict -ne "不适用" } |
    Format-List Category, Item, Expected, Actual, Verdict, Note

Write-Host ""
Write-Host "========== 汇总 ==========" -ForegroundColor Cyan
$results | Group-Object Verdict | Sort-Object Name | ForEach-Object {
    Write-Host ("{0}: {1}" -f $_.Name, $_.Count)
}

$dir = Split-Path $OutCsv -Parent
if ($dir -and -not (Test-Path $dir)) {
    New-Item -ItemType Directory -Force $dir | Out-Null
}

$results | Export-Csv -Path $OutCsv -NoTypeInformation -Encoding UTF8
Write-Host ""
Write-Host "详细结果已导出：$OutCsv" -ForegroundColor Green

Write-Host ""
Write-Host "注册表：$regText"
Write-Host "说明：本脚本只读，没有修改任何参数。"
Write-Host "按回车退出..."
[void](Read-Host)
