# tests/test-brand-resolver.ps1
# Task 5 测试：统一资源解析（Resolve-RfResources）与注册表解析（Resolve-BiosRegistry）。
# 用 H3C Mock 断言解析结果等于当前硬编码路径，并验证 Connect-HDM 后 $script:RfRes 已写入。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-resolver.ps1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase

Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin

    # ---- 1. Connect-HDM 后 $script:RfRes 已写入，品牌由文档识别为 H3C ----
    Assert-Equal ($null -ne $script:RfRes) $true -Msg 'Connect-HDM 后应写入 $script:RfRes'
    $r = $script:RfRes
    Assert-Equal $r.Brand 'H3C' -Msg 'H3C Mock（System.Oem.BMC）应识别为 H3C'
    Assert-Equal $r.SystemId '1'
    Assert-Equal $r.ManagerId '1'
    Assert-Equal $r.ChassisId '1'

    # ---- 2. 字段逐一等于当前 H3C 硬编码路径 ----
    Assert-Equal $r.System '/redfish/v1/Systems/1'
    Assert-Equal $r.Bios '/redfish/v1/Systems/1/Bios'
    Assert-Equal $r.BiosSettings '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal $r.BiosRegistry '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97'
    Assert-Equal $r.AccountService '/redfish/v1/AccountService'
    Assert-Equal $r.Accounts '/redfish/v1/AccountService/Accounts'
    Assert-Equal $r.PasswordPolicy '/redfish/v1/AccountService/PasswordPolicy'
    Assert-Equal $r.EthernetInterfaces @(
        '/redfish/v1/Managers/1/EthernetInterfaces/eth0',
        '/redfish/v1/Managers/1/EthernetInterfaces/eth1'
    )
    Assert-Equal $r.ManagementInterface '/redfish/v1/Managers/1/EthernetInterfaces/eth1'
    Assert-Equal $r.ResetAction '/redfish/v1/Systems/1/Actions/ComputerSystem.Reset'
    Assert-Equal $r.StorageCollection '/redfish/v1/Systems/1/Storages'
    Assert-Equal $r.Capabilities.biosWrite 'settings' -Msg 'Capabilities 应取自 H3C profile'
    Assert-Equal ($null -ne $r.ProfilePath) $true -Msg 'ProfilePath 应指向 brands/h3c.brand.json'
    Assert-Equal @($r.Errors).Count 0 -Msg ("H3C Mock 解析不应有错误（实际：{0}）" -f (@($r.Errors) -join '；'))

    # ---- 3. 直接调用解析器（-Brand 覆盖）结果一致 ----
    $direct = Resolve-RfResources -Brand 'H3C'
    Assert-Equal $direct.Brand 'H3C'
    Assert-Equal $direct.System $r.System
    Assert-Equal $direct.Bios $r.Bios
    Assert-Equal $direct.BiosSettings $r.BiosSettings
    Assert-Equal $direct.ManagementInterface $r.ManagementInterface
    Assert-Equal $direct.ResetAction $r.ResetAction

    # ---- 4. 注册表解析委托且保持 H3C 请求顺序（已知 id 优先，命中后不枚举集合） ----
    $reg = Resolve-BiosRegistry -Resources $r
    Assert-Equal ($null -ne $reg) $true -Msg 'Resolve-BiosRegistry 应返回注册表文档'
    Assert-Equal $reg.Id 'BiosAttributeRegistryH65.5.97'
    Assert-Equal ($null -ne $reg.RegistryEntries.Attributes) $true -Msg '注册表应含 RegistryEntries.Attributes'
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal ($log -contains 'GET /redfish/v1/Registries/BiosAttributeRegistryH65.5.97 200') $true -Msg '已知 id 应先探测壳'
    Assert-Equal ($log -contains 'GET /redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json 200') $true -Msg '应跟随壳 Location 取 .json 本体'
    Assert-Equal ($log -contains 'GET /redfish/v1/Registries 200') $false -Msg '命中时不应枚举 Registries 集合'

    # Get-BiosRegistry 委托后仍返回同一注册表（缓存生效，不重复探测）
    $reg2 = Get-BiosRegistry
    Assert-Equal $reg2.Id 'BiosAttributeRegistryH65.5.97'
    $log2 = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal @($log2 | Where-Object { $_ -eq 'GET /redfish/v1/Registries/BiosAttributeRegistryH65.5.97 200' }).Count 1 -Msg '注册表命中后不应重复探测'
} finally {
    Stop-Mock
}

Write-Output 'PASS: test-brand-resolver.ps1 全部通过'
