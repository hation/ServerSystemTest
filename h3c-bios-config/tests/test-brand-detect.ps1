# tests/test-brand-detect.ps1
# Task 4 测试：品牌 profile 加载、品牌识别优先级、品牌钩子加载与异常包装（纯逻辑，无 Mock/网络）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-brand-detect.ps1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$productRoot = Split-Path -Parent $PSScriptRoot
$brandsDir = Join-Path $productRoot 'scripts\brands'

# 用 hashtable 构造文档，再经 JSON 往返得到与真实响应一致的 PSCustomObject
function New-Doc {
    param([hashtable]$Data)
    if ($null -eq $Data) { return $null }
    return ($Data | ConvertTo-Json -Depth 10 | ConvertFrom-Json)
}

# ---- 1. 每个品牌的最小文档 → 预期品牌 ----
$cases = @(
    @{ Name = 'H3C via Oem.BMC';         Root = @{ RedfishVersion = '1.0.0'; Oem = @{ BMC = @{} } }; System = @{ Id = '1'; Manufacturer = 'H3C' }; Manager = $null; Expected = 'H3C' },
    @{ Name = 'H3C via Manufacturer';    Root = $null; System = @{ Id = '1'; Manufacturer = 'New H3C Technologies Co., Ltd.' }; Manager = $null; Expected = 'H3C' },
    @{ Name = 'Xorcore via Oem.BMC.Fru'; Root = $null; System = @{ Id = '1'; Oem = @{ BMC = @{ Fru = @{ Product = @{ SerialNumber = 'SN1' } } } } }; Manager = $null; Expected = 'XorcoreBMC' },
    @{ Name = 'Xorcore via Oem.BMC.Fru + H3C Manufacturer'; Root = $null; System = @{ Id = '1'; Manufacturer = 'H3C'; Oem = @{ BMC = @{ Fru = @{ Product = @{ SerialNumber = 'SN2' } } } } }; Manager = $null; Expected = 'XorcoreBMC' },
    @{ Name = 'Dell via Oem.Dell';       Root = @{ Oem = @{ Dell = @{} } }; System = @{ Id = 'System.Embedded.1' }; Manager = $null; Expected = 'Dell' },
    @{ Name = 'HPE via Oem.Hpe';         Root = @{ Oem = @{ Hpe = @{} } }; System = @{ Id = '1' }; Manager = $null; Expected = 'HPE' },
    @{ Name = 'Huawei via Oem.Huawei';   Root = $null; System = @{ Id = '1'; Oem = @{ Huawei = @{} } }; Manager = $null; Expected = 'Huawei' },
    @{ Name = 'Lenovo via Oem.Lenovo';   Root = $null; System = @{ Id = '1' }; Manager = @{ Id = '1'; Oem = @{ Lenovo = @{} } }; Expected = 'Lenovo' },
    @{ Name = 'Inspur via Manufacturer'; Root = $null; System = @{ Id = '1'; Manufacturer = 'Inspur'; Product = 'NF5280M5' }; Manager = $null; Expected = 'Inspur' },
    @{ Name = 'HPE via ProLiant';        Root = $null; System = @{ Id = '1'; Manufacturer = 'Hewlett Packard Enterprise'; Product = 'ProLiant DL380 Gen10' }; Manager = $null; Expected = 'HPE' },
    @{ Name = 'Lenovo via ThinkSystem';  Root = $null; System = @{ Id = '1'; Manufacturer = 'Lenovo'; Product = 'ThinkSystem SR650' }; Manager = $null; Expected = 'Lenovo' },
    @{ Name = 'Dell via System Id';      Root = $null; System = @{ Id = 'System.Embedded.1' }; Manager = $null; Expected = 'Dell' },
    @{ Name = 'Inspur via System Id';    Root = $null; System = @{ Id = 'System1' }; Manager = $null; Expected = 'Inspur' },
    @{ Name = 'Unknown';                 Root = @{ RedfishVersion = '1.0.0' }; System = @{ Id = 'XYZ'; Manufacturer = 'ACME'; Product = 'Box' }; Manager = $null; Expected = 'Unknown' },
    @{ Name = 'Xorcore via Root Oem.BMC + 中科可控 Manufacturer'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1'; Manufacturer = '中科可控' }; Manager = $null; Expected = 'XorcoreBMC' },
    @{ Name = 'Xorcore via Root Oem.BMC + GreatWall Manufacturer'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1'; Manufacturer = 'GreatWall' }; Manager = $null; Expected = 'XorcoreBMC' },
    @{ Name = 'Xorcore via Root Oem.BMC + Sugon Manufacturer'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1'; Manufacturer = 'Sugon' }; Manager = $null; Expected = 'XorcoreBMC' },
    @{ Name = 'Xorcore via 中科可控 text only'; Root = $null; System = @{ Id = '1'; Manufacturer = '中科可控'; Product = 'R6240H0' }; Manager = $null; Expected = 'XorcoreBMC' },
    @{ Name = 'Xorcore via Root-side Oem.BMC.Fru'; Root = @{ Oem = @{ BMC = @{ Fru = @{ '@odata.id' = '/redfish/v1/Systems/1/FruInfo' } } } }; System = @{ Id = '1'; Manufacturer = 'H3C' }; Manager = $null; Expected = 'XorcoreBMC' },
    @{ Name = 'H3C via Oem.BMC no text'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1' }; Manager = $null; Expected = 'H3C' }
)
foreach ($c in $cases) {
    $actual = Resolve-RfBrand -RootDoc (New-Doc $c.Root) -SystemDoc (New-Doc $c.System) -ManagerDoc (New-Doc $c.Manager)
    Assert-Equal $actual $c.Expected -Msg ("品牌识别失败：{0}" -f $c.Name)
}

# ---- 2. Override 优先级与空输入 ----
$dellRoot = New-Doc @{ Oem = @{ Dell = @{} } }
Assert-Equal (Resolve-RfBrand -RootDoc $dellRoot -SystemDoc $null -ManagerDoc $null -Override 'H3C') 'H3C' -Msg 'Override 应优先于 OEM 键'
Assert-Equal (Resolve-RfBrand -RootDoc $null -SystemDoc $null -ManagerDoc $null -Override 'dell') 'Dell' -Msg 'Override 应大小写不敏感'
Assert-Equal (Resolve-RfBrand -RootDoc $dellRoot -SystemDoc $null -ManagerDoc $null -Override 'NoSuch') 'Dell' -Msg '非法 Override 应忽略，继续按文档识别'
Assert-Equal (Resolve-RfBrand -RootDoc $null -SystemDoc $null -ManagerDoc $null) 'Unknown' -Msg '全部为空应返回 Unknown'
Assert-Equal (Resolve-RfBrand -RootDoc $null -SystemDoc $null -ManagerDoc $null -Override '') 'Unknown' -Msg '空 Override 应按文档识别'

# ---- 3. profile 加载、缓存与回落 ----
$dell = Get-RfBrandProfile 'Dell'
Assert-Equal $dell.brand 'Dell'
Assert-Equal $dell.resources.system.idPattern 'System.Embedded.1'
Assert-Equal $dell.resources.accountService.scope 'manager'
Assert-Equal $dell.capabilities.biosJob $true
Assert-Equal (@($dell.resources.biosSettings.fallback) -contains '{bios}/Settings') $true -Msg 'Dell biosSettings 候选链应含 {bios}/Settings'
Assert-Equal (Get-RfBrandProfile 'dell').brand 'Dell' -Msg 'profile 文件查找应大小写不敏感'
Assert-Equal (Get-RfBrandProfile 'NoSuch').brand '_default' -Msg '未知品牌应回落 _default'
Assert-Equal (Get-RfBrandProfile '').brand '_default' -Msg '空品牌应回落 _default'
Assert-Equal ([object]::ReferenceEquals((Get-RfBrandProfile 'Dell'), $dell)) $true -Msg 'profile 应缓存为同一对象'

# ---- 4. 各品牌已知事实 ----
$hpe = Get-RfBrandProfile 'HPE'
Assert-Equal $hpe.resources.biosSettings.link '@Redfish.Settings/SettingsObject'
Assert-Equal (@($hpe.resources.biosSettings.fallback) -contains '{bios}/Settings') $true
Assert-Equal $hpe.resources.accountService.scope 'root'
Assert-Equal $hpe.capabilities.dhcpWrite 'patch+ilo-reset'

$lenovo = Get-RfBrandProfile 'Lenovo'
Assert-Equal (@($lenovo.resources.biosSettings.fallback) -contains '{bios}/Pending') $true -Msg 'Lenovo 待生效资源应为 Bios/Pending'
Assert-Equal $lenovo.resources.accountService.scope 'root'
Assert-Equal ('NIC' -match $lenovo.resources.ethernetInterfaces.idPattern) $true -Msg 'Lenovo EthernetInterfaces 应匹配 NIC'
Assert-Equal ('ToHost' -match $lenovo.resources.ethernetInterfaces.idPattern) $true -Msg 'Lenovo EthernetInterfaces 应匹配 ToHost'

$huawei = Get-RfBrandProfile 'Huawei'
Assert-Equal $huawei.resources.accountService.scope 'root'
Assert-Equal (@($huawei.resources.biosSettings.fallback) -contains '{bios}/Settings') $true
Assert-Equal ((@($huawei.resources.biosRegistry.candidates) -join ' ') -match 'RegistryStore') $true -Msg 'Huawei 注册表候选应含 RegistryStore'

$inspur = Get-RfBrandProfile 'Inspur'
Assert-Equal $inspur.capabilities.documented $false -Msg 'Inspur 能力应标注 documented=false'
Assert-Equal (@($inspur.resources.biosSettings.fallback) -contains '{bios}/Settings') $true -Msg 'Inspur 应走默认候选链'

# XorcoreBMC 的 profile 文件名是 xorcore.brand.json（品牌名带 BMC 后缀），必须能命中而不是回落 _default
$xorcore = Get-RfBrandProfile 'XorcoreBMC'
Assert-Equal $xorcore.brand 'XorcoreBMC' -Msg 'XorcoreBMC 应加载 xorcore.brand.json'
Assert-Equal $xorcore.identity.fruOemKey 'BMC.Fru' -Msg 'Xorcore 身份应基于 Oem.BMC.Fru'
Assert-Equal $xorcore.resources.fruInfo '{system}/FruInfo'

$h3c = Get-RfBrandProfile 'H3C'
Assert-Equal $h3c.resources.system.idPattern '1'
Assert-Equal $h3c.resources.accountService.scope 'root'
Assert-Equal ('eth1' -match $h3c.resources.managementInterface.idPattern) $true -Msg 'H3C 管理口应为 eth1'

# ---- 5. 所有 brands/*.brand.json 可解析且含 brand/identity/resources/capabilities ----
$expectedBrandFiles = @('_default', '_template', 'h3c', 'xorcore', 'dell', 'hpe', 'huawei', 'lenovo', 'inspur')
foreach ($name in $expectedBrandFiles) {
    $p = Join-Path $brandsDir ($name + '.brand.json')
    Assert-Equal (Test-Path -LiteralPath $p -PathType Leaf) $true -Msg ("缺少品牌 profile：{0}" -f $p)
}
$jsonFiles = @(Get-ChildItem -LiteralPath $brandsDir -Filter '*.brand.json' -File -ErrorAction SilentlyContinue)
Assert-Equal ($jsonFiles.Count -ge $expectedBrandFiles.Count) $true -Msg ("brands 目录 JSON 数量不足（实际 {0}）" -f $jsonFiles.Count)
foreach ($f in $jsonFiles) {
    $obj = $null
    try { $obj = (Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8) | ConvertFrom-Json } catch { $obj = $null }
    Assert-Equal ($null -ne $obj) $true -Msg ("JSON 解析失败：{0}" -f $f.Name)
    foreach ($prop in @('brand', 'identity', 'resources', 'capabilities')) {
        Assert-Equal ($null -ne $obj.PSObject.Properties[$prop]) $true -Msg ("{0} 缺少字段 {1}" -f $f.Name, $prop)
    }
}

# ---- 5b. 只加 profile、不改代码即可识别新品牌（动态 profile 用例） ----
$tmpBrandPath = Join-Path $brandsDir 'zz-test.brand.json'
Remove-Item -LiteralPath $tmpBrandPath -Force -ErrorAction SilentlyContinue
$dynamicByOem = $null
$dynamicByManufacturer = $null
$dynamicBySystemId = $null
try {
    $dynamicProfile = @{
        brand        = 'ZZTestBrand'
        identity     = @{
            oemKeys              = @('ZzTestOem')
            manufacturerPatterns = @('(?i)ZZTestVendor')
            modelPatterns        = @()
            systemIdPatterns     = @('(?i)^ZZ-System-9$')
        }
        resources    = @{}
        capabilities = @{}
    }
    [IO.File]::WriteAllText($tmpBrandPath, ($dynamicProfile | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    $dynamicByOem = Resolve-RfBrand -RootDoc (New-Doc @{ Oem = @{ ZzTestOem = @{} } }) -SystemDoc $null -ManagerDoc $null
    $dynamicByManufacturer = Resolve-RfBrand -RootDoc $null -SystemDoc (New-Doc @{ Id = '1'; Manufacturer = 'ZZTestVendor' }) -ManagerDoc $null
    $dynamicBySystemId = Resolve-RfBrand -RootDoc $null -SystemDoc (New-Doc @{ Id = 'ZZ-System-9' }) -ManagerDoc $null
} finally {
    Remove-Item -LiteralPath $tmpBrandPath -Force -ErrorAction SilentlyContinue
}
Assert-Equal $dynamicByOem 'ZZTestBrand' -Msg '只加 profile（唯一 OEM 键）应识别新品牌'
Assert-Equal $dynamicByManufacturer 'ZZTestBrand' -Msg '只加 profile（Manufacturer 正则）应识别新品牌'
Assert-Equal $dynamicBySystemId 'ZZTestBrand' -Msg '只加 profile（System Id 正则）应识别新品牌'
Assert-Equal (Resolve-RfBrand -RootDoc (New-Doc @{ Oem = @{ ZzTestOem = @{} } }) -SystemDoc $null -ManagerDoc $null) 'Unknown' -Msg '删除临时 profile 后应不再识别（profile 列表不缓存）'

# ---- 5c. 只加 profile + <brand>.fru.json 即走标准 FRU（合成品牌，不改核心代码） ----
$synthBrandName = 'ZZSynth'
$synthBrandPath = Join-Path $brandsDir 'zz-synth.brand.json'
$synthProfilesDir = Join-Path $productRoot 'scripts\bios-profiles'
$synthMapPath = Join-Path $synthProfilesDir 'zz-synth.fru.json'
$synthProfile = @{
    brand        = $synthBrandName
    displayName  = 'Synthetic Brand'
    identity     = @{ oemKeys = @('ZzSynthOem'); manufacturerPatterns = @('(?i)ZZSynthVendor'); modelPatterns = @(); systemIdPatterns = @() }
    resources    = @{
        system       = @{ collection = '/redfish/v1/Systems'; idPattern = $null }
        manager      = @{ collection = '/redfish/v1/Managers' }
        chassis      = @{ collection = '/redfish/v1/Chassis' }
        bios         = @{ from = 'system'; link = 'Bios' }
        biosSettings = @{ from = 'biosLink'; link = '@Redfish.Settings/SettingsObject'; fallback = @('{bios}/Settings') }
        accountService = @{ scope = 'root' }
        resetAction  = @{ from = 'system'; link = 'Actions/ComputerSystem.Reset' }
    }
    capabilities = @{ accountsWrite = $false; biosWrite = 'settings' }
    fru          = @{ mapFile = 'zz-synth.fru.json'; writeMode = 'asset-tag-or-ipmi' }
}
$synthFru = @{
    brand = $synthBrandName
    mode  = 'standard'
    read  = @{
        product_manufacturer = @('{system}.Manufacturer'); product_name = @('{system}.Model')
        product_part_number = @('{system}.PartNumber'); product_serial_number = @('{system}.SerialNumber')
        product_version = @('{system}.BiosVersion'); asset_tag = @('{system}.AssetTag')
        chassis_part_number = @('{chassis}.PartNumber'); chassis_serial_number = @('{chassis}.SerialNumber')
        board_manufacturer = @('{chassis}.Manufacturer'); board_product_name = @('{chassis}.Model')
        board_serial_number = @('{chassis}.SerialNumber'); board_part_number = @('{chassis}.PartNumber')
        configuration_model = @('{system}.SKU')
    }
    write = @{ asset_tag = @{ path = '{system}'; body = @{ AssetTag = '{value}' } } }
}
try {
    [IO.File]::WriteAllText($synthBrandPath, ($synthProfile | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText($synthMapPath, ($synthFru | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (ConvertTo-RfBrandName -Name 'zz-synth') $synthBrandName -Msg 'ConvertTo-RfBrandName 应接受可解析到 profile 的任意品牌名'
    Assert-Equal (ConvertTo-RfBrandName -Name 'NoSuchBrandXyz') 'Unknown' -Msg '无法识别的品牌名应归一为 Unknown'
    Assert-Equal (Test-FruStandardBrand -Brand $synthBrandName) $true -Msg '合成品牌（profile + fru.json）应走标准 FRU，无需改核心'
    Assert-Equal (Get-FruStandardAuthMode -Brand $synthBrandName) 'RedfishStandard' -Msg '合成品牌 FRU 模式应为 RedfishStandard'
} finally {
    Remove-Item -LiteralPath $synthBrandPath -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $synthMapPath -Force -ErrorAction SilentlyContinue
    if ($null -ne $script:RfBrandProfiles) {
        [void]$script:RfBrandProfiles.Remove('zz-synth')
        [void]$script:RfBrandProfiles.Remove($synthBrandName.ToLowerInvariant())
    }
    if ($null -ne $script:RfBrandHooks) {
        [void]$script:RfBrandHooks.Remove('zz-synth')
        [void]$script:RfBrandHooks.Remove($synthBrandName.ToLowerInvariant())
    }
}
# H3C（Web FRU）与 XorcoreBMC（FruInfo）不得被判为标准 FRU
Assert-Equal (Test-FruStandardBrand -Brand 'H3C') $false -Msg 'H3C 不应走标准 FRU'
Assert-Equal (Test-FruStandardBrand -Brand 'XorcoreBMC') $false -Msg 'XorcoreBMC 不应走标准 FRU'

# ---- 6. 钩子加载、缓存与回落 ----
# 注：Dell 自 Task 9 起提供 brands/dell.brand.ps1（Job 轮询），无钩子断言改用 Huawei（无 .brand.ps1）
Assert-Equal (Get-RfBrandHook -Brand 'Huawei' -Name 'InvokeBiosWrite') $null -Msg '无钩子文件应返回 null'
Assert-Equal (Get-RfBrandHook -Brand '' -Name 'InvokeBiosWrite') $null -Msg '空品牌应返回 null'
$tplHook = Get-RfBrandHook -Brand '_template' -Name 'InvokeBiosWrite'
Assert-Equal ($tplHook -is [scriptblock]) $true -Msg '模板钩子应返回 scriptblock'
Assert-Equal (Get-RfBrandHook -Brand '_template' -Name 'NoSuchHook') $null -Msg '不存在的钩子键应返回 null'
Assert-Equal ([object]::ReferenceEquals($tplHook, (Get-RfBrandHook -Brand '_template' -Name 'InvokeBiosWrite'))) $true -Msg '钩子应缓存'

# ---- 7. Invoke-RfBrandHook：选择钩子 / Default / 异常包装 ----
$flags = @{ Default = $false }
$defaultHook = { param($Ctx) $flags.Default = $true; [pscustomobject]@{ Success = $true; Via = 'default' } }

$viaHook = Invoke-RfBrandHook -Name 'InvokeBiosWrite' -Arguments @{ Brand = '_template'; Ctx = @{ Brand = '_template' } } -Default $defaultHook
Assert-Equal $viaHook.Success $false -Msg '存在钩子时应调用模板钩子（未实现 → Success=false）'
Assert-Equal $flags.Default $false -Msg '存在钩子时不应调用 Default'

$viaDefault = Invoke-RfBrandHook -Name 'InvokeBiosWrite' -Arguments @{ Brand = 'Huawei'; Ctx = @{ Brand = 'Huawei' } } -Default $defaultHook
Assert-Equal $viaDefault.Via 'default' -Msg '无钩子时应调用 Default'
Assert-Equal $flags.Default $true

$boom = { throw 'boom-default' }
$wrapped = Invoke-RfBrandHook -Name 'InvokeBiosWrite' -Arguments @{ Brand = 'Huawei'; Ctx = @{ Brand = 'Huawei' } } -Default $boom
Assert-Equal $wrapped.Success $false
Assert-Equal $wrapped.Error 'boom-default'
Assert-Equal (@($wrapped.Written).Count) 0
Assert-Equal (@($wrapped.Skipped).Count) 0
Assert-Equal (@($wrapped.Warnings).Count) 0

# 钩子参数绑定异常（Body 非 hashtable）也应被包装，不向外抛出
$hookError = Invoke-RfBrandHook -Name 'InvokeBiosWrite' -Arguments @{ Brand = '_template'; Ctx = @{ Brand = '_template' }; Body = 'not-a-hashtable' } -Default $null
Assert-Equal $hookError.Success $false -Msg '钩子参数绑定异常应被包装为 Success=false'
Assert-Equal (-not [string]::IsNullOrWhiteSpace([string]$hookError.Error)) $true -Msg '包装结果应带 Error 信息'

# ---- 8. ConvertTo-HdmVendorName 全 8 品牌映射 ----
Assert-Equal (ConvertTo-HdmVendorName 'Dell Inc.') 'Dell'
Assert-Equal (ConvertTo-HdmVendorName 'Hewlett Packard Enterprise') 'HPE'
Assert-Equal (ConvertTo-HdmVendorName 'Huawei') 'Huawei'
Assert-Equal (ConvertTo-HdmVendorName 'Lenovo') 'Lenovo'
Assert-Equal (ConvertTo-HdmVendorName 'Inspur') 'Inspur'
Assert-Equal (ConvertTo-HdmVendorName 'H3C') 'H3C'
Assert-Equal (ConvertTo-HdmVendorName 'New H3C Technologies') 'H3C'
Assert-Equal (ConvertTo-HdmVendorName 'Sugon') 'XorcoreBMC'
Assert-Equal (ConvertTo-HdmVendorName 'ACME') 'Unknown'
Assert-Equal (ConvertTo-HdmVendorName '') 'Unknown'

# ---- 9. 制造商优先的两阶段匹配（中科可控 GreatWall 机型）----
# 中科可控：制造商 GreatWall + 型号 RH5260V6（实测）
$doc = [pscustomobject]@{
    Root    = [pscustomobject]@{ Vendor = 'GreatWall' }
    System  = [pscustomobject]@{ Manufacturer = 'GreatWall'; Model = 'RH5260V6' }
    Manager = [pscustomobject]@{ Manufacturer = 'GreatWall' }
}
Assert-Equal (Resolve-RfBrand -RootDoc $doc.Root -SystemDoc $doc.System -ManagerDoc $doc.Manager) 'XorcoreBMC' -Msg 'GreatWall RH5260V6 应识别为中科可控'

# Huawei 不能被 GreatWall 规则抢走
$doc2 = [pscustomobject]@{
    Root    = [pscustomobject]@{ Vendor = 'Huawei' }
    System  = [pscustomobject]@{ Manufacturer = 'Huawei'; Model = 'RH2288H V5' }
    Manager = [pscustomobject]@{ Manufacturer = 'Huawei' }
}
Assert-Equal (Resolve-RfBrand -RootDoc $doc2.Root -SystemDoc $doc2.System -ManagerDoc $doc2.Manager) 'Huawei' -Msg 'Huawei RH2288H V5 不应被改判'

# 第二轮 modelPatterns 兜底：无任何制造商字段时，仍应能靠 System.Model 命中 Inspur
$doc3 = [pscustomobject]@{
    Root    = [pscustomobject]@{}
    System  = [pscustomobject]@{ Id = '1'; Model = 'NF5280M5' }
    Manager = [pscustomobject]@{}
}
Assert-Equal (Resolve-RfBrand -RootDoc $doc3.Root -SystemDoc $doc3.System -ManagerDoc $doc3.Manager) 'Inspur' -Msg '仅 System.Model=NF5280M5 应靠 modelPatterns 识别为 Inspur'

Write-Output 'PASS: test-brand-detect.ps1 全部通过'
