# tests/test-multibrand-network.ps1
# Task 11 测试：BMC 网络/DHCP 多品牌适配（管理口枚举/选择、-InterfaceId 覆盖、SetDhcp 钩子、
# HPE iLO reset 提示、H3C_AUTO_YES=N 不写入、CheckAll 非 H3C bmc_ip_source）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-network.ps1
#
# 说明：脚本以子进程运行（powershell -File）；DHCP 确认走 $env:H3C_AUTO_YES（Y/N）驱动，不挂起。

$ErrorActionPreference = 'Stop'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:dhcpScript = Join-Path $script:rootDir 'scripts\H3C-SetBmcDhcp.ps1'
$script:checkScript = Join-Path $script:rootDir 'scripts\H3C-CheckAll.ps1'
$script:manifestPath = Join-Path $script:rootDir 'scripts\bios-targets.json'
$MockBase = Get-TestMockBase

function Get-LogLines {
    if ($script:MockLogFile -and (Test-Path -LiteralPath $script:MockLogFile)) {
        return @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    }
    return @()
}

function Assert-Contains {
    param([string]$Text, [string]$Needle, [string]$Msg)
    if ($Text -notmatch [regex]::Escape($Needle)) {
        Write-Output ("Assert-Contains 失败：{0}`n  未找到: {1}`n  实际输出: {2}" -f $Msg, $Needle, $Text)
        exit 1
    }
}

function Invoke-Dhcp {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:dhcpScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Invoke-CheckAll {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:checkScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Get-InterfaceIds {
    param($Interfaces)
    return @(@($Interfaces) | ForEach-Object { [string]$_.Id })
}

function New-BrandState {
    param([string]$Path)
    Set-MockDb -Path $Path
}

function Get-StateDb {
    param([string]$Path)
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

# ==== 1. 各品牌管理口形态与选择规则 ====
# H3C：eth0 展示、eth1 专用（profile idPattern ^eth1$）
$state = Join-Path $env:TEMP ('mbh3c-net-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'H3C' -Msg 'H3C Mock 应识别为 H3C'
    $ifs = @(Get-ManagementInterfaces)
    Assert-Equal (Get-InterfaceIds $ifs) @('eth0', 'eth1') -Msg 'H3C 应枚举 eth0/eth1 两个管理口'
    $sel = Select-ManagementInterface
    Assert-Equal ([string]$sel.Id) 'eth1' -Msg 'H3C 默认管理口应为 eth1'
    Assert-Equal ([string]$sel.Mac) '7C:6A:D7:E3:6C:A4' -Msg 'H3C eth1 MAC 应为 7C:6A:D7:E3:6C:A4'
    Assert-Equal ([string]$sel.AddressOrigin) 'Static' -Msg 'H3C eth1 地址来源应为 Static'
    Assert-Equal ([string]$sel.Address) '192.168.1.2' -Msg 'H3C eth1 地址应为 192.168.1.2'
    Assert-Equal ([bool]$sel.Enabled) $true -Msg 'H3C eth1 应链路启用'
    # -InterfaceId 覆盖（与 manifest 无关，直接命中枚举结果）
    $ovr = Select-ManagementInterface -PreferredId 'eth0'
    Assert-Equal ([string]$ovr.Id) 'eth0' -Msg '-InterfaceId eth0 应覆盖默认管理口'
    $missing = Select-ManagementInterface -PreferredId 'eth9'
    Assert-Equal ($null -eq $missing) $true -Msg '不存在的 -InterfaceId 应返回 $null'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# Lenovo：NIC（专用）与 ToHost
$state = Join-Path $env:TEMP ('mblenovo-net-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'Lenovo' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'Lenovo' -Msg 'Lenovo Mock 应识别为 Lenovo'
    $ifs = @(Get-ManagementInterfaces)
    Assert-Equal (Get-InterfaceIds $ifs) @('NIC', 'ToHost') -Msg 'Lenovo 应枚举 NIC/ToHost'
    Assert-Equal ([string](Select-ManagementInterface).Id) 'NIC' -Msg 'Lenovo 默认管理口应为 NIC'
    Assert-Equal ([string](Select-ManagementInterface -PreferredId 'ToHost').Id) 'ToHost' -Msg 'Lenovo -InterfaceId ToHost 应覆盖'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# Dell：iDRAC.Embedded.1-1-1 长 Id
$state = Join-Path $env:TEMP ('mbdell-net-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'Dell' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'Dell' -Msg 'Dell Mock 应识别为 Dell'
    Assert-Equal (Get-InterfaceIds @(Get-ManagementInterfaces)) @('iDRAC.Embedded.1-1-1') -Msg 'Dell 应枚举 iDRAC 长 Id'
    Assert-Equal ([string](Select-ManagementInterface).Id) 'iDRAC.Embedded.1-1-1' -Msg 'Dell 默认管理口应为 iDRAC 长 Id'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# HPE：唯一/首个启用接口 Id=1
$state = Join-Path $env:TEMP ('mbhpe-net-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'HPE' -Msg 'HPE Mock 应识别为 HPE'
    $ifs = @(Get-ManagementInterfaces)
    Assert-Equal (Get-InterfaceIds $ifs) @('1') -Msg 'HPE 应枚举唯一接口 Id=1'
    $sel = Select-ManagementInterface
    Assert-Equal ([string]$sel.Id) '1' -Msg 'HPE 默认管理口应为首个启用接口 1'
    Assert-Equal ([bool]$sel.Enabled) $true -Msg 'HPE 接口 1 应启用'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# Huawei：MAC 形态 Id（首个有 IPv4 的接口）
$state = Join-Path $env:TEMP ('mbhuawei-net-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'Huawei' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'Huawei' -Msg 'Huawei Mock 应识别为 Huawei'
    $ifs = @(Get-ManagementInterfaces)
    Assert-Equal $ifs.Count 1 -Msg 'Huawei 应枚举 1 个管理口'
    Assert-Equal ($ifs[0].Id -match '^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$') $true -Msg 'Huawei 管理口 Id 应为 MAC 形态'
    $sel = Select-ManagementInterface
    Assert-Equal ([string]$sel.Id) ([string]$ifs[0].Id) -Msg 'Huawei 应选择首个有 IPv4 的接口'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# Inspur：Id=1（首个启用接口）
$state = Join-Path $env:TEMP ('mbinspur-net-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'Inspur' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'Inspur' -Msg 'Inspur Mock 应识别为 Inspur'
    Assert-Equal (Get-InterfaceIds @(Get-ManagementInterfaces)) @('1') -Msg 'Inspur 应枚举 Id=1'
    Assert-Equal ([string](Select-ManagementInterface).Id) '1' -Msg 'Inspur 默认管理口应为首个启用接口 1'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 2. HPE 改 DHCP：只 PATCH 选中接口，body 仅 AddressOrigin，打印 iLO reset 提示 ====
$state = Join-Path $env:TEMP ('mbhpe-dhcp-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-Dhcp @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin')
    Assert-Equal $r.ExitCode 0 -Msg ('HPE DHCP 应正常退出(0)（输出：' + $r.Output + '）')
    Assert-Contains $r.Output '可用 BMC 管理网口' 'HPE DHCP 应先展示所有管理网口'
    Assert-Contains $r.Output '重启 iLO' 'HPE 应打印 iLO reset 提示'
    Assert-Contains $r.Output 'Manager.Reset' 'HPE 应给出 Redfish Manager.Reset 重启指引'
    Assert-Equal ($r.Output -match '切换 DHCP 失败') $false -Msg 'HPE PATCH 成功后不应误报切换失败'
    Assert-Contains $r.Output '连接即将断开' 'HPE 成功后应打印断连提示'
    Assert-Contains $r.Output '恢复访问' 'HPE 成功后应打印恢复指引'
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -like 'POST*' }).Count 0 -Msg '非交互（H3C_AUTO_YES=Y）不应自动 POST 重启 iLO'
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' }).Count 1 -Msg 'HPE 应只 PATCH 选中接口 1 次'
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/1/EthernetInterfaces/1 200') $true -Msg 'HPE 应 PATCH /Managers/1/EthernetInterfaces/1'
    Assert-Equal @($log | Where-Object { $_ -match '^PATCH .*EthernetInterfaces/eth1' }).Count 0 -Msg 'HPE 不应 PATCH eth1'
    $db = Get-StateDb $state
    Assert-Equal ([string]$db.eth_patch_id) '1' -Msg 'PATCH 目标 Id 应为 1'
    $body = [string]$db.eth_patch_body | ConvertFrom-Json
    Assert-Equal @($body.PSObject.Properties.Name) @('IPv4Addresses') -Msg 'body 顶层只应有 IPv4Addresses'
    Assert-Equal @($body.IPv4Addresses[0].PSObject.Properties.Name) @('AddressOrigin') -Msg 'body 只应含 AddressOrigin（不带地址字段）'
    Assert-Equal $body.IPv4Addresses[0].AddressOrigin 'DHCP' -Msg 'body AddressOrigin 应为 DHCP'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 3. HPE 改 DHCP：H3C_AUTO_YES=N 不写入 ====
$state = Join-Path $env:TEMP ('mbhpe-dhcp-n-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'N'
    $r = Invoke-Dhcp @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin')
    Assert-Equal $r.ExitCode 0 -Msg 'HPE 拒绝确认应正常退出(0)'
    Assert-Contains $r.Output '已取消' 'HPE 拒绝确认应打印已取消'
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' -or $_ -like 'POST*' }).Count 0 -Msg 'HPE 拒绝确认不应有任何 PATCH/POST'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 4. -InterfaceId 覆盖：Lenovo 选 ToHost（非默认 NIC），只 PATCH ToHost ====
$state = Join-Path $env:TEMP ('mblenovo-dhcp-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand 'Lenovo' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-Dhcp @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-InterfaceId', 'ToHost')
    Assert-Equal $r.ExitCode 0 -Msg ('Lenovo DHCP 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' }).Count 1 -Msg 'Lenovo 应只 PATCH 1 次'
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/1/EthernetInterfaces/ToHost 200') $true -Msg 'Lenovo 应 PATCH -InterfaceId 指定的 ToHost'
    Assert-Equal @($log | Where-Object { $_ -match '^PATCH .*EthernetInterfaces/NIC' }).Count 0 -Msg 'Lenovo 不应 PATCH 默认 NIC'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 5. CheckAll 非 H3C：bmc_ip_source 由 manifest.bmc_network 驱动（选中管理口），不读 H3C NetworkProtocol ====
$state = Join-Path $env:TEMP ('mbhpe-check-net-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
$csvPath = Join-Path $env:TEMP ('mbhpe-check-net-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Brand', 'HPE', '-OutCsv', $csvPath)
    Assert-Equal $r.ExitCode 0 -Msg ('HPE CheckAll 应正常退出(0)（输出：' + $r.Output + '）')
    $csv = Import-Csv -LiteralPath $csvPath
    $row = @($csv | Where-Object { $_.Item -eq 'bmc_ip_source' })
    Assert-Equal $row.Count 1 -Msg 'HPE CheckAll 应输出 bmc_ip_source 行（来自 manifest.bmc_network）'
    Assert-Equal $row[0].Actual 'Static' -Msg 'HPE bmc_ip_source 实际值应为选中接口 1 的 Static'
    Assert-Equal $row[0].Verdict '不符合' -Msg 'HPE bmc_ip_source Static≠DHCP 应判不符合'
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -match '^GET .*NetworkProtocol' }).Count 0 -Msg '非 H3C 不应读取 NetworkProtocol'
    Assert-Equal @($log | Where-Object { $_ -match 'Storages' }).Count 0 -Msg '非 H3C 不应读取 H3C Storages'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $csvPath -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-multibrand-network.ps1 全部通过'
