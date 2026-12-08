# scripts/H3C-SetBmcDhcp.ps1
# H3C UniServer R4930 G5 BMC 网络改 DHCP 独立脚本（只做 eth1→DHCP 这一件事）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-SetBmcDhcp.ps1 `
#       -Base http://<hdm-ip> -User admin -Pass <pwd> [-ManifestPath <path>]
#
# 行为（设计 4.5）：
#   - 连接 → 读 /redfish/v1/Managers/1/EthernetInterfaces/eth1（当前地址/来源/速率 + MAC）
#     与 eth0（共享口）状态（读取失败容错打印，不影响操作）；
#   - 打印"安全改 DHCP 建议"三方案：方案 A（推荐）DHCP 服务器按该端口 MAC 做地址保留；
#     方案 B（保底）先给 eth0 配静态 IP 再改；方案 C（兜底）保持 HDM 远程/物理控制台连接；
#   - Read-YesNo 确认（env H3C_AUTO_YES 优先，测试可 env 驱动不挂起）→ PATCH eth1
#     IPv4Addresses[0].{AddressOrigin=DHCP, Address/Gateway/SubnetMask=0.0.0.0}；
#   - 打印"连接即将断开"恢复指引（请到 DHCP 服务器查询新地址）；
#   - 不做重启、不改其他任何参数（与一键脚本 H3C-Apply-All.ps1 无关，独立执行）。
#   - 目标接口/来源从 manifest.bmc_network 读取（interface / addressOrigin）。
#
# 注：PS5.1 单元素数组折叠——manifest.bmc_network 解析后是标量对象，
#     必须 @($manifest.bmc_network) 包裹遍历。

[CmdletBinding()]
param(
    [string]$Base,
    [string]$User,
    [string]$Pass,
    [string]$PasswordFile,
    [string]$ManifestPath = 'scripts/bios-targets.json',
    [string]$InterfaceId
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# 注意：lib 顶层 $script:Base 与脚本 param $Base 同名同作用域（dot-source 后会被重置为 $null），先保存后恢复
$paramBase = $Base
. "$PSScriptRoot\H3C-Redfish-Lib.ps1"
$Base = $paramBase

# ---- 工具 ----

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

    # 2. 品牌与目标接口
    #    H3C：目标接口/来源仍从清单 bmc_network 读取（默认 eth1，行为不变）；
    #    非 H3C：目标接口由 profile 管理口规则解析（manifest.bmc_network 仅 H3C 使用）；
    #    -InterfaceId 覆盖所有品牌的默认选择。
    $brand = ''
    if ($null -ne $script:RfRes) { $brand = [string]$script:RfRes.Brand }
    $isH3C = ($brand -ieq 'H3C')

    $iface = ''
    $origin = 'DHCP'
    $ethPath = ''
    $mac = ''

    if ($isH3C) {
        if (-not (Test-Path -LiteralPath $ManifestPath)) {
            $cand = Join-Path $PSScriptRoot $ManifestPath
            if (Test-Path -LiteralPath $cand) { $ManifestPath = $cand }
            else { throw "清单文件不存在：$ManifestPath（也尝试过 $cand）" }
        }
        $manifest = Get-Manifest -Path $ManifestPath
        $net = @($manifest.bmc_network) | Select-Object -First 1
        if ($null -eq $net -or -not $net.interface -or -not $net.addressOrigin) {
            throw "清单 $ManifestPath 的 bmc_network 缺少 interface / addressOrigin 配置"
        }
        $iface = [string]$net.interface
        $origin = [string]$net.addressOrigin
        $ethPath = Get-RfEthPath $iface
    }

    if ($isH3C -and [string]::IsNullOrWhiteSpace($InterfaceId)) {
        # ---- H3C 默认路径：输出与既有行为完全一致 ----
        Write-Host ''
        Write-Host ("=== BMC {0} 改为 DHCP（当前连接将断开！）===" -f $iface)
        $eth1 = Get-Rf $ethPath
        $ip0 = $eth1.IPv4Addresses[0]
        $mac = [string]$eth1.MACAddress
        Write-Host ("{0} MAC：{1}" -f $iface, $eth1.MACAddress)
        Write-Host ("{0} 当前地址：{1}（来源：{2}）" -f $iface, $ip0.Address, $ip0.AddressOrigin)
        Write-Host ("{0} 速率：{1} Mbps（链路启用：{2}）" -f $iface, $eth1.SpeedMbps, $eth1.InterfaceEnabled)

        # eth0（共享口）状态：读取失败容错打印，不影响本次操作
        try {
            $eth0 = Get-Rf (Get-RfEthPath 'eth0')
            $e0 = $eth0.IPv4Addresses[0]
            Write-Host ("eth0（共享口）状态：地址 {0}（来源：{1}），链路启用：{2}" -f $e0.Address, $e0.AddressOrigin, $eth0.InterfaceEnabled)
        } catch {
            Write-Host ("eth0（共享口）状态：读取失败（{0}）——不影响本次操作" -f $_.Exception.Message)
        }
    } else {
        # ---- 非 H3C（或 H3C -InterfaceId 覆盖）：枚举并展示所有管理网口 ----
        $ifaces = @(Get-ManagementInterfaces)
        $selected = Select-ManagementInterface -PreferredId $InterfaceId
        if ($null -eq $selected) {
            if (-not [string]::IsNullOrWhiteSpace($InterfaceId)) { throw "未找到指定的管理网口：$InterfaceId" }
            throw '未找到可用的 BMC 管理网口（EthernetInterfaces 为空或不可读）'
        }
        $iface = [string]$selected.Id
        $ethPath = [string]$selected.Path
        $mac = [string]$selected.Mac

        Write-Host ''
        Write-Host '=== 可用 BMC 管理网口 ==='
        foreach ($i in $ifaces) {
            $mark = ''
            if ([string]$i.Id -ieq $iface) { $mark = '  <- 目标' }
            Write-Host ("  {0}  MAC：{1}  地址：{2}（来源：{3}）  链路启用：{4}{5}" -f $i.Id, $i.Mac, $i.Address, $i.AddressOrigin, $i.Enabled, $mark)
        }
        Write-Host ''
        Write-Host ("=== BMC {0} 改为 DHCP（当前连接将断开！）===" -f $iface)
        Write-Host ("{0} MAC：{1}" -f $iface, $mac)
        Write-Host ("{0} 当前地址：{1}（来源：{2}）" -f $iface, $selected.Address, $selected.AddressOrigin)
        Write-Host ("{0} 链路启用：{1}" -f $iface, $selected.Enabled)
    }

    # 3. 安全建议（改 DHCP 前请先做好保底通道）
    Write-Host ''
    Write-Host '安全建议（改 DHCP 前请先做好以下保底）：'
    Write-Host ("  方案 A（推荐）：先在 DHCP 服务器上为该端口 MAC（{0}）做地址保留，DHCP 每次下发同一固定 IP，永远可访问。" -f $mac)
    if ($isH3C) {
        Write-Host '  方案 B（保底）：先给 eth0（共享口）配置一个静态 IP，再改 eth1 为 DHCP；断连后用 eth0 静态地址访问 BMC。'
        Write-Host '  方案 C（兜底）：保持一个 HDM Web 远程控制台 / 物理控制台连接，以备失联时恢复。'
    } else {
        Write-Host ("  方案 B（保底）：先给另一个管理网口配置一个静态 IP，再改 {0} 为 DHCP；断连后用该静态地址访问 BMC。" -f $iface)
        Write-Host '  方案 C（兜底）：保持一个 BMC Web 远程控制台 / 物理控制台连接，以备失联时恢复。'
    }
    Write-Host ''

    # 4. 确认（env H3C_AUTO_YES 优先，测试不挂起）
    if (-not (Read-YesNo -Prompt ("确认将 {0} 改为 DHCP？当前连接将立即断开！(Y/N)" -f $iface))) {
        Write-Host '已取消。'
        return
    }

    # 5. 写入：品牌钩子 SetDhcp；默认 PATCH IPv4Addresses[0].AddressOrigin=<origin>
    #    注意：真机 HDM 的 IPMI 语义——切换 DHCP 的 PATCH 只能带 AddressOrigin，
    #    若同时带 Address/Gateway/SubnetMask 会被拒 400 IPMI.1.0.DHCPEnabled
    #    （"Disable DHCP to perform this operation"，现场实测 ip.txt）。
    $ctx = [pscustomobject]@{
        Brand     = $brand
        ManagerId = [string]$script:RfRes.ManagerId
        RfRes     = $script:RfRes
    }
    $hookArgs = @{
        Ctx    = $ctx
        Brand  = $brand
        Path   = $ethPath
        Id     = $iface
        Mac    = $mac
        Origin = $origin
    }
    $result = Invoke-RfBrandHook -Name 'SetDhcp' -Arguments $hookArgs -Default {
        param($Ctx, [string]$Path, [string]$Id, [string]$Mac, [string]$Origin)
        $body = @{ IPv4Addresses = @( @{ AddressOrigin = $Origin } ) } | ConvertTo-Json -Compress -Depth 5
        try {
            $null = Patch-Rf -Path $Path -Json $body
            return [pscustomobject]@{ Success = $true; Written = @('IPv4Addresses[0].AddressOrigin'); Skipped = @(); Warnings = @(); Error = '' }
        } catch {
            return [pscustomobject]@{ Success = $false; Written = @(); Skipped = @(); Warnings = @(); Error = $_.Exception.Message }
        }
    }

    if ($null -ne $result -and $result.Success) {
        Write-Host ("已提交：{0} 已切换为 DHCP。" -f $iface)
        Write-Host ("注意：连接即将断开！请到 DHCP 服务器查询 {0} 新地址（或查看地址保留记录）恢复访问；" -f $iface)
        if ($isH3C) { Write-Host '如失联，请用 eth0 静态地址或 HDM 控制台兜底恢复。' }
        else { Write-Host '如失联，请用其他管理网口静态地址或 BMC 控制台兜底恢复。' }

        # 品牌钩子返回的补充提示（如 HPE iLO 需重启）——由主脚本统一在成功提示之后打印
        if ($null -ne $result.PSObject.Properties['Guidance']) {
            foreach ($line in @($result.Guidance)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$line)) { Write-Host ([string]$line) }
            }
        }

        # 可选：品牌钩子给出 ResetPath 时，交互确认后执行（非交互不自动重启）
        $resetPath = ''
        if ($null -ne $result.PSObject.Properties['ResetPath']) { $resetPath = [string]$result.ResetPath }
        if (-not [string]::IsNullOrWhiteSpace($resetPath) -and [string]::IsNullOrWhiteSpace($env:H3C_AUTO_YES)) {
            $resetPrompt = '是否立即重启管理控制器？(Y/N)'
            if ($null -ne $result.PSObject.Properties['ResetPrompt'] -and -not [string]::IsNullOrWhiteSpace([string]$result.ResetPrompt)) {
                $resetPrompt = [string]$result.ResetPrompt
            }
            if (Read-YesNo -Prompt $resetPrompt) {
                try {
                    $null = Post-Rf -Path $resetPath -Json '{"ResetType":"ForceRestart"}'
                    Write-Host '已提交管理控制器重启。'
                } catch {
                    Write-Host ("管理控制器重启失败：{0}；请按上述方式手动重启。" -f $_.Exception.Message)
                }
            }
        }
    } else {
        $err = '未知错误'
        if ($null -ne $result -and $result.Error) { $err = [string]$result.Error }
        Write-Host ("{0} 切换 DHCP 失败：{1}" -f $iface, $err)
    }
} catch {
    Write-Host "错误：$($_.Exception.Message)"
    exit 1
}
