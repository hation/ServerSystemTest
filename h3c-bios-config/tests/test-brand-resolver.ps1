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

# ---- 5. 显式 -Brand 重新解析资源/能力（与自动识别不同则覆盖） ----
$state = Join-Path $env:TEMP ('resolver-hpe-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'HPE' -Msg 'HPE Mock 应识别为 HPE'
    Assert-Equal ([string]$script:RfRes.Capabilities.biosJob) 'False' -Msg 'HPE capabilities.biosJob 应为 false'

    $null = Resolve-RfResources -Brand 'Dell'
    Assert-Equal $script:RfRes.Brand 'Dell' -Msg '显式 -Brand Dell 应重新解析为 Dell'
    Assert-Equal ([System.IO.Path]::GetFileName([string]$script:RfRes.ProfilePath)) 'dell.brand.json' -Msg '显式 -Brand 应加载 Dell profile'
    Assert-Equal ([string]$script:RfRes.Capabilities.biosJob) 'True' -Msg '显式 -Brand 应切换为 Dell capabilities（biosJob=true）'
    Assert-Equal $script:RfRes.Bios '/redfish/v1/Systems/1/Bios' -Msg '资源路径应基于当前设备（HPE Mock SystemId=1）重新解析'

    # 入口脚本使用的品牌上下文：显式品牌切换并返回 canonical 名称
    $active = Resolve-RfActiveBrand -Brand 'HPE'
    Assert-Equal $active 'HPE'
    Assert-Equal $script:RfRes.Brand 'HPE' -Msg 'Resolve-RfActiveBrand 应把 RfRes 切回 HPE'

    # 无效 -Brand：明确报错，不静默回落
    $threw = $false
    $errMsg = ''
    try { $null = Resolve-RfResources -Brand 'NoSuchBrandXyz' } catch { $threw = $true; $errMsg = $_.Exception.Message }
    Assert-Equal $threw $true -Msg '无效 -Brand 应抛错'
    Assert-Equal ($errMsg -match '未找到品牌配置') $true -Msg ("无效 -Brand 错误消息应清晰（实际：{0}）" -f $errMsg)
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ---- 6. 品牌仅能通过 Manager/Root OEM 识别时，Resolve-RfResources 仍能识别 ----
$state = Join-Path $env:TEMP ('resolver-mgr-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
$brandsDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\brands'
$tmpBrandPath = Join-Path $brandsDir 'zz-mgr.brand.json'
$tmpProfile = @{
    brand        = 'ZZMgrBrand'
    identity     = @{ oemKeys = @('ZzRootOem', 'ZzMgrOem'); manufacturerPatterns = @(); modelPatterns = @(); systemIdPatterns = @() }
    resources    = @{
        system         = @{ collection = '/redfish/v1/Systems'; idPattern = $null }
        manager        = @{ collection = '/redfish/v1/Managers' }
        chassis        = @{ collection = '/redfish/v1/Chassis' }
        bios           = @{ from = 'system'; link = 'Bios' }
        biosSettings   = @{ from = 'biosLink'; link = '@Redfish.Settings/SettingsObject'; fallback = @('{bios}/Settings') }
        accountService = @{ scope = 'root' }
    }
    capabilities = @{ accountsWrite = $false }
}
Start-Mock -AuthMode Basic -Brand 'Unknown' -ExtraRootOemKey 'ZzRootOem' -ExtraManagerOemKey 'ZzMgrOem' -StateFile $state
try {
    [IO.File]::WriteAllText($tmpBrandPath, ($tmpProfile | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    $detected = Resolve-RfResources
    Assert-Equal $detected.Brand 'ZZMgrBrand' -Msg '仅 Root/Manager OEM 暴露的品牌应被 Resolve-RfResources 识别'
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal (@($log | Where-Object { $_ -eq 'GET /redfish/v1/ 200' }).Count -ge 1) $true -Msg '识别失败后应补读 Root 文档'
    Assert-Equal (@($log | Where-Object { $_ -match '^GET /redfish/v1/Managers/[^/]+ 200$' }).Count -ge 1) $true -Msg '识别失败后应补读 Manager 文档'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $tmpBrandPath -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    if ($null -ne $script:RfBrandProfiles) {
        [void]$script:RfBrandProfiles.Remove('zz-mgr')
        [void]$script:RfBrandProfiles.Remove('zzmgmbrand')
    }
}

Write-Output 'PASS: test-brand-resolver.ps1 全部通过'
