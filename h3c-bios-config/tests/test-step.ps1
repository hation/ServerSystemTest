# tests/test-step.ps1
# Task 5 测试：单步脚本 H3C-Step.ps1（菜单逐项修改 / 账号 / DHCP / 重启 / 退出），走 Mock + piped stdin
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-step.ps1
#
# 注意：脚本以子进程方式运行（powershell -File），菜单选择用 piped stdin 驱动（不挂起）；
#       -Base/-User/-Pass/-AdminPassword/-TaobaoPassword 一律显式传参；
#       断言基于 Mock LogFile / StateFile / 子进程输出，不依赖交互终端。

$ErrorActionPreference = 'Stop'
# 确保 H3C_AUTO_YES 不污染本测试（子进程会继承环境变量）
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:stepScript = Join-Path $script:rootDir 'scripts\H3C-Step.ps1'
$script:manifestPath = Join-Path $script:rootDir 'scripts\bios-targets.json'
$MockBase = 'http://127.0.0.1:19080'

# 以子进程运行单步脚本，piped stdin 驱动菜单选择，返回 {ExitCode, Output}
function Invoke-Step {
    param([string[]]$ArgList, [string]$InputText)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:stepScript) + $ArgList
    if ($InputText) {
        $out = ($InputText | & powershell.exe @psArgs | Out-String)
    } else {
        $out = (& powershell.exe @psArgs | Out-String)
    }
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 菜单号从 manifest 的 bios 数组顺序生成：5..5+N-1 逐项修改；N+1 账号；N+2 DHCP；N+3 重启；0 退出
$script:manifest = Get-Manifest -Path $script:manifestPath
# 与脚本一致：Socket 模式过滤（排除 dieMode=true 的 Die 配套行），保证菜单号一致
$script:manifest.bios = @($script:manifest.bios | Where-Object {
    (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $false)
})
$script:biosCount = @($script:manifest.bios).Count
$script:menuBase = 5
$script:accountsMenu = $script:menuBase + $script:biosCount
$script:dhcpMenu = $script:accountsMenu + 1
$script:rebootMenu = $script:accountsMenu + 2

function Get-MenuNumber {
    param([string]$Field)
    # 与脚本一致：Socket 模式过滤（排除 dieMode=true 的 Die 配套行）后计算菜单号
    $fields = @($script:manifest.bios | Where-Object {
        (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $false)
    } | ForEach-Object { [string]$_.field })
    $idx = [Array]::IndexOf($fields, $Field)
    if ($idx -lt 0) { throw "字段 $Field 不在清单中" }
    return ($script:menuBase + $idx)
}

$script:stdArgs = @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                    '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                    '-MemoryInterleave', 'Socket',
                    '-ManifestPath', $script:manifestPath)

# ==== 1. 选 IOMMU 修改项 → 该 PATCH 且仅 1 次 ====
Start-Mock -AuthMode Basic
try {
    $n = Get-MenuNumber 'IOMMU'
    $r = Invoke-Step $script:stdArgs -InputText ("$n`nY`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg 'IOMMU 修改应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Systems/1/Bios/Settings 200') $true -Msg 'LogFile 应含 BIOS PATCH'
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' }).Count 1 -Msg '选 IOMMU 应只 PATCH 1 次'
    $db = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db.settings.Attributes.IOMMU 'Enabled' -Msg '待生效值应含 IOMMU=Enabled'
} finally {
    Stop-Mock
}

# ==== 2. 特殊字符字段项 XHCI2enable(MCM1/Die0) → 正确 PATCH ====
Start-Mock -AuthMode Basic
try {
    $n = Get-MenuNumber 'XHCI2enable(MCM1/Die0)'
    $r = Invoke-Step $script:stdArgs -InputText ("$n`nY`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg '特殊字符字段项应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Systems/1/Bios/Settings 200') $true -Msg '特殊字符字段应成功 PATCH'
    $db = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db.settings.Attributes.'XHCI2enable(MCM1/Die0)' 'Enabled' -Msg 'XHCI2 待生效值应为 Enabled（括号字段名正确写入）'
} finally {
    Stop-Mock
}

# ==== 3. 账号菜单 → 复杂度 PATCH 先于账号 PATCH（LogFile 行号序）====
Start-Mock -AuthMode Basic
try {
    $r = Invoke-Step $script:stdArgs -InputText ("$($script:accountsMenu)`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg '账号管理应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    $ppIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/PasswordPolicy 200')
    $accIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/Accounts/1 200')
    Assert-Equal ($ppIdx -ge 0) $true -Msg 'LogFile 应含复杂度 PATCH'
    Assert-Equal ($accIdx -ge 0) $true -Msg 'LogFile 应含 admin 账号 PATCH'
    Assert-Equal ($ppIdx -lt $accIdx) $true -Msg '复杂度 PATCH 应先于账号 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') $true -Msg 'LogFile 应含 taobao 创建 POST'
    $db = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal @($db.accounts | Where-Object { $_.UserName -eq 'taobao' }).Count 1 -Msg 'taobao 应被创建'
    Assert-Equal (@($db.accounts | Where-Object { $_.UserName -eq 'admin' })[0].Password) 'admin123456' -Msg 'admin 密码应重置为 admin123456'
} finally {
    Stop-Mock
}

# ==== 4. DHCP 菜单 → 输出含 eth1 MAC；确认后 PATCH eth1（AddressOrigin=DHCP + 0.0.0.0×3）；无 Reset ====
Start-Mock -AuthMode Basic
try {
    $r = Invoke-Step $script:stdArgs -InputText ("$($script:dhcpMenu)`nY`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg 'DHCP 步骤应正常退出(0)'
    Assert-Equal ($r.Output -match '7C:6A:D7:E3:6C:A4') $true -Msg '输出应含 eth1 MAC 7C:6A:D7:E3:6C:A4'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1 200') $true -Msg '确认后应 PATCH eth1'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $false -Msg 'DHCP 步骤不应发 Reset POST'
    $db = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $ip0 = $db.eth1.IPv4Addresses[0]
    Assert-Equal $ip0.AddressOrigin 'DHCP' -Msg 'eth1 AddressOrigin 应为 DHCP'
    Assert-Equal $ip0.Address '0.0.0.0' -Msg 'eth1 Address 应为 0.0.0.0'
    Assert-Equal $ip0.Gateway '0.0.0.0' -Msg 'eth1 Gateway 应为 0.0.0.0'
    Assert-Equal $ip0.SubnetMask '0.0.0.0' -Msg 'eth1 SubnetMask 应为 0.0.0.0'
} finally {
    Stop-Mock
}

# ==== 4b. DHCP 拒绝确认 → 无 PATCH eth1 ====
Start-Mock -AuthMode Basic
try {
    $r = Invoke-Step $script:stdArgs -InputText ("$($script:dhcpMenu)`nN`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg 'DHCP 拒绝确认应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1') $false -Msg '拒绝确认不应 PATCH eth1'
} finally {
    Stop-Mock
}

# ==== 5. 重启项 → Reset POST ====
Start-Mock -AuthMode Basic
try {
    $r = Invoke-Step $script:stdArgs -InputText ("$($script:rebootMenu)`nY`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg '重启项应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg '重启项应发 Reset POST'
} finally {
    Stop-Mock
}

# ==== 6. prereq 正向：DeterminismControl 存在（Current=Auto）且允许值含 Manual → 先改前置再改主项 ====
$statePath = Join-Path $env:TEMP ('mock-prereq-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$db.bios.Attributes | Add-Member -NotePropertyName 'DeterminismControl' -NotePropertyValue 'Auto'
$db.settings.Attributes | Add-Member -NotePropertyName 'DeterminismControl' -NotePropertyValue 'Auto'
$db.registry.RegistryEntries.Attributes = @($db.registry.RegistryEntries.Attributes + [pscustomobject]@{ AttributeName = 'DeterminismControl'; Value = @(@{ ValueName = 'Auto' }, @{ ValueName = 'Manual' }) })
$db.allowed | Add-Member -NotePropertyName 'DeterminismControl' -NotePropertyValue @('Auto', 'Manual')
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $n = Get-MenuNumber 'DeterminismSlider'
    $r = Invoke-Step $script:stdArgs -InputText ("$n`nY`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg 'prereq 场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 2 -Msg '前置+主项应各 PATCH 1 次（共 2 次，一次 Y 确认覆盖）'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db2.settings.Attributes.DeterminismControl 'Manual' -Msg '前置字段应被置为 Manual'
    Assert-Equal $db2.settings.Attributes.DeterminismSlider 'Performance' -Msg '主项应被置为 Performance'
} finally {
    Stop-Mock
}

# ==== 7. 退出项 → 无任何 PATCH/POST ====
Start-Mock -AuthMode Basic
try {
    $r = Invoke-Step $script:stdArgs -InputText "0`n"
    Assert-Equal $r.ExitCode 0 -Msg '退出应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' -or $_ -like 'POST*' }).Count 0 -Msg '退出项不应有任何 PATCH/POST'
} finally {
    Stop-Mock
}

# ==== 8. 只读菜单（1 测试连接 / 2 当前值 / 3 待生效值 / 4 允许值）→ 无写操作且不挂起 ====
Start-Mock -AuthMode Basic
try {
    $r = Invoke-Step $script:stdArgs -InputText "1`n2`n3`n4`n0`n"
    Assert-Equal $r.ExitCode 0 -Msg '只读菜单应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' -or $_ -like 'POST*' }).Count 0 -Msg '只读菜单不应有任何 PATCH/POST'
    Assert-Equal ($r.Output -match 'IOMMU') $true -Msg '查看当前值/允许值应包含 IOMMU 字样'
} finally {
    Stop-Mock
}

# ==== 9. rdrand 注册表仅允许 [Auto,Disabled] → 注册表优先（不做并集）→ fallback=Auto 提交，无盲 400 ====
$statePath = Join-Path $env:TEMP ('mock-step-rdrand-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$rd = @($db.registry.RegistryEntries.Attributes | Where-Object { $_.AttributeName -eq 'RDSEEDandRDRANDControl' })[0]
$rd.Value = @(@{ ValueName = 'Auto' }, @{ ValueName = 'Disabled' })
$db.allowed.RDSEEDandRDRANDControl = @('Auto', 'Disabled')
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $n = Get-MenuNumber 'RDSEEDandRDRANDControl'
    $r = Invoke-Step $script:stdArgs -InputText ("$n`nY`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg 'rdrand 修改项应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    # fallback=Auto 等于当前值 → 跳过提交；关键回归：绝不 PATCH Enabled（否则 Mock 400 盲 400）
    Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg '不应出现 400（盲 400 回归）'
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' }).Count 0 -Msg 'fallback=Auto=当前值应跳过提交（零 PATCH）'
    Assert-Equal ($r.Output -match '目标 Auto') $true -Msg '输出应展示 fallback 目标 Auto'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db2.settings.Attributes.RDSEEDandRDRANDControl 'Auto' -Msg 'rdrand 待生效值保持 Auto（未提交 Enabled）'
} finally {
    Stop-Mock
}

# ==== 10. 真机场景回归：/Bios/Settings 无待生效变更时返回文档缺 Attributes（-NoSettingsAttributes）====
#     脚本须容错为"无待生效值"，选 IOMMU 修改项不得崩溃（历史 bug：New-BiosPlan -Settings $null 绑定失败）
Start-Mock -AuthMode Basic -NoSettingsAttributes
try {
    # 查看待生效值菜单：不崩溃，提示无待生效值
    $r = Invoke-Step $script:stdArgs -InputText "3`n0`n"
    Assert-Equal $r.ExitCode 0 -Msg '无 Attributes 场景查看待生效值应正常退出(0)'
    Assert-Equal ($r.Output -match '当前无待生效值') $true -Msg '无 Attributes 场景应提示当前无待生效值'
    # 修改 IOMMU：不崩溃且正常 PATCH 1 次
    $n = Get-MenuNumber 'IOMMU'
    $r = Invoke-Step $script:stdArgs -InputText ("$n`nY`n0`n")
    Assert-Equal $r.ExitCode 0 -Msg '无 Attributes 场景修改 IOMMU 应正常退出(0)'
    Assert-Equal ($r.Output -match '操作失败') $false -Msg '无 Attributes 场景不应出现操作失败'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 1 -Msg '无 Attributes 场景 IOMMU 应 PATCH 1 次'
} finally {
    Stop-Mock
}

Write-Output 'PASS: test-step.ps1 全部通过'
