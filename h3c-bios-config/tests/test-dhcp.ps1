# tests/test-dhcp.ps1
# Task 7 测试：DHCP 独立脚本 H3C-SetBmcDhcp.ps1（读 eth1/eth0 现状 → 安全建议 → 确认 → PATCH → 断连提示）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-dhcp.ps1
#
# 注意：脚本以子进程方式运行（powershell -File）；确认走 $env:H3C_AUTO_YES（Y/N）驱动，不挂起；
#       -Base/-User/-Pass/-ManifestPath 一律显式传参；
#       断言基于 Mock LogFile / StateFile / 子进程输出，不依赖交互终端。

$ErrorActionPreference = 'Stop'
# 确保 H3C_AUTO_YES 不污染本测试（子进程会继承环境变量；各用例在 finally 中清理）
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:dhcpScript = Join-Path $script:rootDir 'scripts\H3C-SetBmcDhcp.ps1'
$script:manifestPath = Join-Path $script:rootDir 'scripts\bios-targets.json'
$MockBase = 'http://127.0.0.1:19080'

# 以子进程运行 DHCP 脚本，返回 {ExitCode, Output}
function Invoke-Dhcp {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:dhcpScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

$script:stdArgs = @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                    '-ManifestPath', $script:manifestPath)

# ==== 1. Y 确认 → PATCH eth1（仅 AddressOrigin=DHCP，地址字段保留原值）；输出含 eth1 当前地址/MAC 与三方案建议；无 Reset ====
Start-Mock -AuthMode Basic
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-Dhcp $script:stdArgs
    Assert-Equal $r.ExitCode 0 -Msg 'DHCP 脚本应正常退出(0)'
    Assert-Equal ($r.Output -match '7C:6A:D7:E3:6C:A4') $true -Msg '输出应含 eth1 MAC 7C:6A:D7:E3:6C:A4'
    Assert-Equal ($r.Output -match '192\.168\.1\.2') $true -Msg '输出应含 eth1 当前地址 192.168.1.2'
    Assert-Equal ($r.Output -match '方案 A') $true -Msg '输出应含方案 A（MAC 地址保留）'
    Assert-Equal ($r.Output -match '方案 B') $true -Msg '输出应含方案 B（eth0 静态保底）'
    Assert-Equal ($r.Output -match '方案 C') $true -Msg '输出应含方案 C（控制台兜底）'
    Assert-Equal ($r.Output -match 'eth0（共享口）状态') $true -Msg '输出应含 eth0（共享口）状态'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'GET /redfish/v1/Managers/1/EthernetInterfaces/eth1 200') $true -Msg '应先读 eth1 现状'
    Assert-Equal ($log -contains 'GET /redfish/v1/Managers/1/EthernetInterfaces/eth0 200') $true -Msg '应读 eth0（共享口）状态'
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1 200') $true -Msg '确认后应 PATCH eth1'
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' }).Count 1 -Msg '应只 PATCH eth1 1 次'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $false -Msg '全程不应发 Reset POST'
    $db = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $ip0 = $db.eth1.IPv4Addresses[0]
    Assert-Equal $ip0.AddressOrigin 'DHCP' -Msg 'eth1 AddressOrigin 应为 DHCP（来自 manifest.bmc_network）'
    # 最小 body：切换 DHCP 只改 AddressOrigin，地址字段保留原值（真机 IPMI 语义）
    Assert-Equal $ip0.Address '192.168.1.2' -Msg 'Address 应保留原值（最小 body 不携带地址字段）'
    Assert-Equal ($r.Output -match '连接即将断开') $true -Msg '输出应含断连提示与恢复指引'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
}

# ==== 2. N 拒绝 → 无任何 PATCH/POST（含无 Reset），打印已取消 ====
Start-Mock -AuthMode Basic
try {
    $env:H3C_AUTO_YES = 'N'
    $r = Invoke-Dhcp $script:stdArgs
    Assert-Equal $r.ExitCode 0 -Msg '拒绝确认应正常退出(0)'
    Assert-Equal ($r.Output -match '已取消') $true -Msg '拒绝确认应打印已取消'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1') $false -Msg '拒绝确认不应 PATCH eth1'
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' -or $_ -like 'POST*' }).Count 0 -Msg '拒绝确认不应有任何 PATCH/POST'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
}

# ==== 3. 回归：切换 DHCP 的 PATCH 若带地址字段 → 400 IPMI.1.0.DHCPEnabled（真机行为，防止回到旧全量 body）====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $threw = $false
    try {
        $fullBody = @{ IPv4Addresses = @( @{ AddressOrigin = 'DHCP'; Address = '0.0.0.0'; Gateway = '0.0.0.0'; SubnetMask = '0.0.0.0' } ) } | ConvertTo-Json -Compress -Depth 5
        $null = Patch-Rf -Path '/redfish/v1/Managers/1/EthernetInterfaces/eth1' -Json $fullBody
    } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match 'IPMI\.1\.0\.DHCPEnabled') $true -Msg '全量 body 应 400 IPMI.1.0.DHCPEnabled'
    }
    Assert-Equal $threw $true -Msg '全量 body 应抛异常（回归保护）'
} finally {
    Stop-Mock
}

Write-Output 'PASS: test-dhcp.ps1 全部通过'
