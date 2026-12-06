# tests/test-registry.ps1
# Task 2 测试：注册表发现 + 允许值判定 + 内置参考表回退
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-registry.ps1

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = 'http://127.0.0.1:19080'

# ==== ① 注册表可用：发现 + 允许值（来自 sample-registry） ====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    # ① Get-AllowedValues CorePerformanceBoost → Auto|Disabled
    Assert-Equal @(Get-AllowedValues -Name 'CorePerformanceBoost') @('Auto', 'Disabled') `
        -Msg '注册表命中应返回 ValueName 列表'
    # ③ Test-ValueAllowed：Enabled 不合法、Auto 合法
    Assert-Equal (Test-ValueAllowed -Name 'CorePerformanceBoost' -Value 'Enabled') $false `
        -Msg 'CorePerformanceBoost=Enabled 应不合法'
    Assert-Equal (Test-ValueAllowed -Name 'CorePerformanceBoost' -Value 'Auto') $true `
        -Msg 'CorePerformanceBoost=Auto 应合法'
    # ⑤ 大小写不敏感：vt100 → true
    Assert-Equal (Test-ValueAllowed -Name 'TerminalType' -Value 'vt100') $true `
        -Msg 'TerminalType=vt100 大小写不敏感应合法'
    # 注册表对象：判定为 BIOS 注册表并返回
    $reg = Get-BiosRegistry
    Assert-Equal $reg.Id 'BiosAttributeRegistryH65.5.97' -Msg '发现应返回 BIOS 注册表对象'
    # 未知属性 → @()
    Assert-Equal @(Get-AllowedValues -Name 'NoSuchAttr') @() -Msg '注册表未含的属性应返回空'
    # 慢查询回归：已知 id 优先精确探测，命中后不再枚举 Registries 集合——避免真机上对十几个
    # 非 BIOS 注册表逐个发起 7 变体 404 探测（现场反馈慢）
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'GET /redfish/v1/Registries/BiosAttributeRegistryH65.5.97 200') $true -Msg '已知 id 应先探测'
    Assert-Equal ($log -contains 'GET /redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json 200') $true -Msg '应跟随壳 Location 取 .json 注册表本体'
    Assert-Equal ($log -contains 'GET /redfish/v1/Registries 200') $false -Msg '命中时不应枚举 Registries 集合'
    Assert-Equal @($log | Where-Object { $_ -like 'GET /redfish/v1/RegistryStore*' }).Count 0 -Msg '命中时不应探测 RegistryStore 变体'
    # 数组格式允许值：Memoryinterleavingsize 真机允许值为带空格写法（2 KB），用于回归盲发 400
    Assert-Equal (@(Get-AllowedValues -Name 'Memoryinterleavingsize') -contains '2 KB') $true -Msg '注册表应含 2 KB（带空格）'
    Assert-Equal (@(Get-AllowedValues -Name 'Memoryinterleavingsize') -contains '2KB') $false -Msg '注册表不应含 2KB（无空格）'
} finally {
    Stop-Mock
}

# ==== ② 注册表缺失（-NoRegistry）：Get-BiosRegistry 返回 $null，参考表回退 ====
Start-Mock -AuthMode Basic -NoRegistry
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $reg = Get-BiosRegistry
    Assert-Equal ($null -eq $reg) $true -Msg '-NoRegistry 时 Get-BiosRegistry 应返回 $null 而非 throw'
    # ② 参考表回退：Get-ReferenceAllowed CorePerformanceBoost 含 Auto
    Assert-Equal ((Get-ReferenceAllowed -Name 'CorePerformanceBoost') -contains 'Auto') $true `
        -Msg '参考表 CorePerformanceBoost 应含 Auto'
    # 注册表缺失时 Get-AllowedValues → @()；Test-ValueAllowed 走参考表回退
    Assert-Equal @(Get-AllowedValues -Name 'CorePerformanceBoost') @() -Msg '注册表缺失时 Get-AllowedValues 应返回空'
    Assert-Equal (Test-ValueAllowed -Name 'CorePerformanceBoost' -Value 'Auto') $true `
        -Msg '注册表缺失应回退参考表判定 Auto 合法'
    Assert-Equal (Test-ValueAllowed -Name 'CorePerformanceBoost' -Value 'Enabled') $false `
        -Msg '注册表缺失回退参考表 Enabled 仍不合法'
} finally {
    Stop-Mock
}

# ==== ④ 参考表固定值（纯函数，无需 Mock） ====
Assert-Equal @(Get-ReferenceAllowed -Name 'CorePerformanceBoost') @('Auto', 'Disabled')
Assert-Equal @(Get-ReferenceAllowed -Name 'Memoryinterleaving') @('Auto', 'Socket', 'Die', 'Channel', 'None')
Assert-Equal @(Get-ReferenceAllowed -Name 'DeterminismSlider') @('Auto', 'Power', 'Performance')
Assert-Equal @(Get-ReferenceAllowed -Name 'TerminalType') @('AUTO', 'VT100', 'ANSI', 'VT-UTF8')
Assert-Equal @(Get-ReferenceAllowed -Name 'IOMMU') @('Auto', 'Enabled', 'Disabled')
Assert-Equal @(Get-ReferenceAllowed -Name 'RDSEEDandRDRANDControl') @('Auto', 'Enabled', 'Disabled')
# BootOrder 1..4 通配
Assert-Equal @(Get-ReferenceAllowed -Name 'BootOrder1') @('Hard Disk', 'Network', 'CD/DVD', 'Other Device', 'Disabled')
Assert-Equal @(Get-ReferenceAllowed -Name 'BootOrder2') @('Hard Disk', 'Network', 'CD/DVD', 'Other Device', 'Disabled')
Assert-Equal @(Get-ReferenceAllowed -Name 'BootOrder4') @('Hard Disk', 'Network', 'CD/DVD', 'Other Device', 'Disabled')
# XHCI* 通配（含括号属性名走通）
Assert-Equal @(Get-ReferenceAllowed -Name 'XHCI2enable(MCM1/Die0)') @('Auto', 'Enabled', 'Disabled')
Assert-Equal @(Get-ReferenceAllowed -Name 'XHCI3enable(MCM1/Die1)') @('Auto', 'Enabled', 'Disabled')
Assert-Equal @(Get-ReferenceAllowed -Name 'XHCIController1enable(Die1)') @('Auto', 'Enabled', 'Disabled')
# 未知属性 → @()
Assert-Equal @(Get-ReferenceAllowed -Name 'NoSuchAttr') @() -Msg '参考表未知属性应返回空'

Write-Output 'PASS: test-registry.ps1 全部通过'
