# tests/Mock-Redfish-Server.ps1
# H3C R4930 G5 HDM Redfish 本地 Mock 服务器（PowerShell HttpListener，后台进程运行）
#
# 独立运行（后台进程）：
#   powershell -NoProfile -ExecutionPolicy Bypass -File Mock-Redfish-Server.ps1
#     -Port 19080 -StateFile <json> -LogFile <txt> [-AuthMode Basic|Session401] [-NoRegistry] [-NoComplexity] [-RejectComplexityPatch] [-FailSettingsOnSecondRead] [-BasicOldPw401AfterAdminReset] [-NoSettingsAttributes] [-ProtectedAuthRequired] [-OemPasswordRule] [-EnforceComplexity] [-FruProbeMode 401|LoginHtml|OkNegative] [-WebCookieNoPath] [-RequireIfMatchAccountService]
#
# 被测试脚本 dot-source 时（InvocationName = '.'）不启动服务器，仅导出辅助函数：
#   Set-MockDb / Start-Mock / Stop-Mock
#
# 端点契约：
#   GET  /redfish/v1/                          AuthMode=Basic→200；Session401→401；ProtectedAuthRequired→200（根开放）
#   POST /redfish/v1/SessionService/Sessions  201 + 响应头 X-Auth-Token: testtoken（ProtectedAuthRequired 时校验 Basic 凭据=admin:admin）
#   GET  /redfish/v1/Systems/1/Bios            StateFile 里的 bios 文档
#   GET  /redfish/v1/Systems/1/Bios/Settings  settings 文档
#   PATCH /redfish/v1/Systems/1/Bios/Settings body.Attributes 逐字段对照 db.allowed；
#         值不在允许值内→400（Redfish 风格 PropertyValueNotInList）；合法→合并进 db.settings，200
#   GET  /redfish/v1/Registries 与 /Registries/{id}(含尾斜杠)  -NoRegistry→404，否则返回 sample-registry
#   GET  /redfish/v1/AccountService /AccountService/Accounts   -OemPasswordRule→响应含 Oem.Public.PassWordRule
#                                             （-Brand Xorcore 品牌模式同样生效）
#   GET  /redfish/v1/AccountService/Accounts/{id}
#   POST /redfish/v1/AccountService/Accounts 201；PATCH /AccountService/Accounts/{id} 200
#   PATCH /redfish/v1/AccountService  关闭 Oem.Public.PassWordRule 复杂度（需 -OemPasswordRule；-RejectComplexityPatch→400）
#                                     -Brand Xorcore 品牌模式接受 Oem.<节点>.PassWordRule.<字段> 并持久化到 state
#   GET/PATCH /redfish/v1/AccountService/PasswordPolicy  -NoComplexity→404；-RejectComplexityPatch→PATCH 400
#                                             -Brand Xorcore 亦暴露根资源（含 PasswordComplexityCheck），供复杂度关闭验证
#          -RequireIfMatchAccountService→GET 响应带 ETag、PATCH 需 If-Match 与当前 ETag 一致（缺/错→412，成功递增）
#   -EnforceComplexity：复杂度开启时，创建/改密用过于简单的密码→400（message 含 password complexity）
#   POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204
#   GET/PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1 200；GET .../eth0 200
#   GET  /redfish/v1/Managers/1/NetworkProtocol 200（IPMI/KVMIP）
#   GET  /redfish/v1/Systems/1/Storages /Storages/1 /Storages/1/Volumes 200（HBA 直通样本）
#   GET  /redfish/v1/_mock/redirect           仅测试 harness：302 + Location: /redfish/v1/（验证不跟随 3xx）
#   GET  /redfish/v1/_mock/slow?sec=N         仅测试 harness：Start-Sleep N 秒后 200（N 上限 60，超时用例用）
#   POST /redfish/v1/_mock/reset              仅测试 harness：重建 StateFile + 重载内存 $db + 清空 LogFile
#                                             + 复位会话表/authcode/FRU412 标志，返回 204（该请求不写日志）
# 每个请求向 LogFile 追加一行 "METHOD PATH STATUS"；写操作后 StateFile 持久化。
# -TlsOnly 模式（见参数说明）不读写 StateFile/LogFile，只向 stdout 打印 "TLS MOCK READY port=<n>"。
# 注意：Start-Mock 的同签名复用路径只调用上面的 reset 端点，**不执行就绪探测**（那需要重启进程），
#       因此复用后 LogFile 里不会出现重启路径的首行 "GET /redfish/v1/ 200"；依赖日志首行/总行数
#       的断言若要改成连续 Start-Mock（不 Stop）需自行扣除该行。

[CmdletBinding()]
param(
    [int]$Port = 19080,
    [string]$StateFile = '',
    [string]$LogFile = '',
    [ValidateSet('Basic', 'Session401')][string]$AuthMode = 'Basic',
    [string]$User = 'admin',
    [string]$Pass = 'admin',
    [switch]$NoRegistry,
    [switch]$NoComplexity,
    [switch]$RejectComplexityPatch,
    [switch]$FailSettingsOnSecondRead,
    [switch]$BasicOldPw401AfterAdminReset,
    [switch]$NoSettingsAttributes,
    [switch]$ProtectedAuthRequired,
    [switch]$EnforceAccountPolicy,
    [switch]$OemPasswordRule,
    [switch]$EnforceComplexity,
    [ValidateSet('Legacy', 'Bmc', 'BmcNoOem', 'BmcMalformed', 'Unknown')][string]$FruGen = 'Legacy',
    [ValidateSet('', 'HPE', 'Dell', 'Huawei', 'Lenovo', 'Inspur', 'Unknown', 'Xorcore')][string]$Brand = '',
    [switch]$FailFirstFruPatch412,
    [switch]$FailFirstBiosPatch412,
    [switch]$RequireIfMatch,
    [switch]$RequireIfMatchAccountService,
    [string]$FailDellJobFor = '',
    # 品牌模式测试扩展：仅 Root/Manager 文档暴露的 OEM 键（验证 Resolve-RfResources 的 Manager/Root 识别）；
    # 品牌账号暴露仅含 Enabled 的 PasswordPolicy（验证标准品牌不会误关整个密码策略）。
    [string]$ExtraRootOemKey = '',
    [string]$ExtraManagerOemKey = '',
    [switch]$PolicyEnabledOnly,
    # 会话缓存失效判据测试开关：让 GET /api/fru 返回指定失效形态（'' = 正常返回 FRU JSON）
    #   401        → 401 + {"error":"unauthorized"}（模拟服务端会话过期）
    #   LoginHtml  → 200 + HTML 登录页（模拟固件用 200 返回登录页）
    #   OkNegative → 200 + {"ok":-1,...}（模拟私有 API 用 ok 负值表示会话失效）
    [ValidateSet('', '401', 'LoginHtml', 'OkNegative')][string]$FruProbeMode = '',
    # 收包接线回归开关：开启后 /api/secure_session 的 Set-Cookie 不写 Path 属性
    # （真实固件常见形态；用于验证客户端按「无 Path 视为根 /」补全，而不是记成完整请求路径）
    [switch]$WebCookieNoPath,
    # 每个请求处理前的人为延迟（毫秒）：给「动作耗时 > 空闲超时」这类用例构造长动作，默认 0 = 不延迟
    [int]$DelayMs = 0,
    # ---- 最小 TLS 服务（仅用于验证「自签证书放行」，等价 curl -k；HttpListener 无法监听 https 自签）----
    # -TlsOnly：不启动 HttpListener，改用 TcpListener + SslStream 顺序响应 -TlsRequestCount 个请求后退出；
    # 证书由调用方用 New-SelfSignedCertificate 生成并传入指纹（CurrentUser\My），调用方负责删除。
    [switch]$TlsOnly,
    [int]$TlsPort = 0,
    [string]$TlsCertThumbprint = '',
    [int]$TlsRequestCount = 2
)

# ---- 通用内部工具 ----

# PS5.1 的 ConvertTo-Json 会把单元素数组折叠成对象；此函数保证输出为 JSON 数组。
function ConvertTo-MockJsonArray {
    param($Items, [int]$Depth = 10)
    if ($null -eq $Items) { return '[]' }
    $arr = @($Items)
    if ($arr.Count -eq 0) { return '[]' }
    if ($arr.Count -eq 1) { return '[' + ($arr[0] | ConvertTo-Json -Depth $Depth) + ']' }
    return ($arr | ConvertTo-Json -Depth $Depth)
}

# 从 db.allowed（PSCustomObject 或 hashtable）取字段的允许值表；字段未知返回 $null。
function Get-MockAllowed {
    param($Allowed, [string]$Name)
    if ($Allowed -is [System.Collections.IDictionary]) {
        if (-not $Allowed.ContainsKey($Name)) { return $null }
        return $Allowed[$Name]
    }
    if ($Allowed.PSObject.Properties.Name -notcontains $Name) { return $null }
    return $Allowed.$Name
}

# 按 profile 取复杂度源：-OemPasswordRule 时读 Oem.Public.PassWordRule.PasswordComplexityCheckEnabled
# （缺字段 / null 安全回退 $false）；未开启时读 password_policy.PasswordComplexityCheck。
function Test-MockComplexityEnabled {
    param($Db, [bool]$UseOemRule)
    if ($UseOemRule) {
        $val = $null
        if ($Db.PSObject.Properties.Name -contains 'accountservice_oem' -and $null -ne $Db.accountservice_oem) {
            $oem = $Db.accountservice_oem
            if (($oem.PSObject.Properties.Name -contains 'Public') -and $null -ne $oem.Public -and
                ($oem.Public.PSObject.Properties.Name -contains 'PassWordRule') -and
                $null -ne $oem.Public.PassWordRule -and
                ($oem.Public.PassWordRule.PSObject.Properties.Name -contains 'PasswordComplexityCheckEnabled')) {
                $val = $oem.Public.PassWordRule.PasswordComplexityCheckEnabled
            }
        }
        return [bool]$val
    }
    $val = $null
    if (($Db.PSObject.Properties.Name -contains 'password_policy') -and
        $null -ne $Db.password_policy -and
        ($Db.password_policy.PSObject.Properties.Name -contains 'PasswordComplexityCheck')) {
        $val = $Db.password_policy.PasswordComplexityCheck
    }
    return [bool]$val
}

# 解析 application/x-www-form-urlencoded 请求体（客户端用 EscapeDataString，故 '+' 已被编码为 %2B）。
function ConvertFrom-MockForm {
    param([string]$Text)
    $result = @{}
    if (-not $Text) { return $result }
    foreach ($pair in ($Text -split '&')) {
        if (-not $pair) { continue }
        $idx = $pair.IndexOf('=')
        if ($idx -lt 0) {
            $result[[uri]::UnescapeDataString($pair)] = ''
        } else {
            $k = [uri]::UnescapeDataString($pair.Substring(0, $idx))
            $v = [uri]::UnescapeDataString($pair.Substring($idx + 1))
            $result[$k] = $v
        }
    }
    return $result
}

# 从 Cookie 请求头取指定 cookie 值；缺失返回 ''。
function Get-MockCookieValue {
    param([string]$CookieHeader, [string]$Name)
    if (-not $CookieHeader) { return '' }
    foreach ($seg in ($CookieHeader -split ';')) {
        $s = $seg.Trim()
        if (-not $s) { continue }
        $idx = $s.IndexOf('=')
        if ($idx -lt 0) { continue }
        if ($s.Substring(0, $idx).Trim() -ieq $Name) { return $s.Substring($idx + 1).Trim() }
    }
    return ''
}

# ---- 测试辅助函数（dot-source 使用）----

# 新版 BMC（中科可控 XorcoreBMC / OpenBMC 风格）默认 FRU 文档：与真机 GET /redfish/v1/Systems/1/FruInfo 结构一致
function Get-MockDefaultBmcFru {
    return [ordered]@{
        Chassis   = [ordered]@{
            PartNumber   = 'MOCK-BMC-CHASSIS-PN'
            SerialNumber = 'MOCK-BMC-CHASSIS-SN'
        }
        MainBoard = [ordered]@{
            Manufacturer = 'Sugon'
            PartNumber   = 'MOCK-BMC-BOARD-PN'
            PrettyName   = 'MOCK-BMC-BOARD'
            SerialNumber = 'MOCK-BMC-BOARD-SN'
        }
        Product   = [ordered]@{
            AssetTag          = 'N/A'
            ConfigrationModel = ''
            Manufacturer      = 'Sugon'
            PartNumber        = 'MOCK-BMC-PRODUCT-PN'
            PrettyName        = 'MOCK-BMC-PRODUCT'
            SerialNumber      = 'MOCK-BMC-SN'
            Version           = 'V2.0'
        }
    }
}

# Xorcore（中科可控）BIOS 样本（21 项，与真机样本字段/取值一致）及属性注册表允许值。
# -Brand Xorcore 时写入 db.bios.Attributes / db.allowed，并由注册表路由返回壳 + RegistryStore 本体。
$script:XorcoreBiosSample = [ordered]@{
    BootType              = 'UEFIBoot'
    IOMMU                 = 'Enabled'
    MemoryInterleaving    = 'Auto'
    SMTControl            = 'Enabled'
    GlobalSRIOVSupport    = 'Enabled'
    CPUCstateControl      = 'Disabled'
    RDSEEDandRDRANDControl = 'Auto'
    TerminalType          = 'VT-UTF8'
    Bitspersecond         = '115200'
    FlowControl           = 'None'
    ConsoleRedirection    = 'Enabled'
    FixPState             = 'P0'
    CorePerformanceBoost  = 'Auto'
    SVMControl            = 'Enabled'
    NetworkStack          = 'Enabled'
    IPv4PXESupport        = 'Enabled'
    BootTypeOrder0        = 'HardDiskDrive'
    BootTypeOrder1        = 'USBDrive'
    BootTypeOrder2        = 'PXE'
    BootTypeOrder3        = 'DVDROMDrive'
    BootTypeOrder4        = 'Others'
    # Integer 属性（注册表 Type=Integer、无枚举值）：用于验证客户端按数值而非字符串下发
    PXEBootWaitTime       = 0
}
$script:XorcoreAllowedValues = [ordered]@{
    BootType              = @('UEFIBoot', 'LegacyBoot')
    IOMMU                 = @('Enabled', 'Disabled')
    MemoryInterleaving    = @('Auto', 'None', 'Channel', 'Die', 'Socket')
    SMTControl            = @('Enabled', 'Disabled', 'Auto')
    GlobalSRIOVSupport    = @('Enabled', 'Disabled')
    CPUCstateControl      = @('Disabled', 'Enabled', 'Auto')
    RDSEEDandRDRANDControl = @('Auto', 'Enabled', 'Disabled')
    TerminalType          = @('VT-UTF8', 'VT100', 'VT100+', 'ANSI', 'Auto')
    Bitspersecond         = @('9600', '19200', '57600', '115200')
    FlowControl           = @('None', 'Hardware')
    ConsoleRedirection    = @('Enabled', 'Disabled')
    FixPState             = @('P0', 'P1', 'P2', 'Auto')
    CorePerformanceBoost  = @('Auto', 'Enabled', 'Disabled')
    SVMControl            = @('Enabled', 'Disabled')
    NetworkStack          = @('Enabled', 'Disabled')
    IPv4PXESupport        = @('Enabled', 'Disabled')
    BootTypeOrder0        = @('HardDiskDrive', 'USBDrive', 'PXE', 'DVDROMDrive', 'Others', 'CD/DVD')
    BootTypeOrder1        = @('HardDiskDrive', 'USBDrive', 'PXE', 'DVDROMDrive', 'Others', 'CD/DVD')
    BootTypeOrder2        = @('HardDiskDrive', 'USBDrive', 'PXE', 'DVDROMDrive', 'Others', 'CD/DVD')
    BootTypeOrder3        = @('HardDiskDrive', 'USBDrive', 'PXE', 'DVDROMDrive', 'Others', 'CD/DVD')
    BootTypeOrder4        = @('HardDiskDrive', 'USBDrive', 'PXE', 'DVDROMDrive', 'Others', 'CD/DVD')
}

# 组装 Xorcore 属性注册表本体（RegistryEntries[0].Attributes，每项带允许值）
function Get-MockXorcoreRegistryDoc {
    param([string]$DocUri = '/redfish/v1/RegistryStore/AttributeRegistries/en/BiosAttributeRegistrySLH2041028.json')
    $attrs = @()
    foreach ($name in $script:XorcoreBiosSample.Keys) {
        # 注册表形态：枚举项 Type=Enumeration 且带允许值；未登记允许值的项按 Type=Integer、无枚举值返回
        $allowed = $null
        if ($script:XorcoreAllowedValues.Contains($name)) { $allowed = @($script:XorcoreAllowedValues[$name]) }
        if ($null -eq $allowed) {
            $attrs += [ordered]@{
                AttributeName = $name
                DefaultValue  = $script:XorcoreBiosSample[$name]
                Type          = 'Integer'
                Value         = @()
            }
            continue
        }
        $vals = @()
        foreach ($v in $allowed) { $vals += [ordered]@{ ValueName = [string]$v } }
        $attrs += [ordered]@{
            AttributeName = $name
            DefaultValue  = [string]$script:XorcoreBiosSample[$name]
            Type          = 'Enumeration'
            Value         = $vals
        }
    }
    $doc = [ordered]@{ '@odata.id' = $DocUri; RegistryEntries = @([ordered]@{ Attributes = $attrs }) }
    return ($doc | ConvertTo-Json -Depth 20)
}

# -Brand Xorcore：用样本生成 db.bios.Attributes / AttributeRegistry，并按注册表允许值替换 db.allowed
function Initialize-MockXorcoreBios {
    param($Db)
    $Db.bios | Add-Member -NotePropertyName 'Attributes' -NotePropertyValue ([pscustomobject]$script:XorcoreBiosSample) -Force
    $Db.bios | Add-Member -NotePropertyName 'AttributeRegistry' -NotePropertyValue 'BiosAttributeRegistrySLH2041028' -Force
    $allowed = [ordered]@{}
    foreach ($name in $script:XorcoreAllowedValues.Keys) { $allowed[$name] = @($script:XorcoreAllowedValues[$name]) }
    $Db | Add-Member -NotePropertyName 'allowed' -NotePropertyValue ([pscustomobject]$allowed) -Force
}

# BIOS 写入会话态弱 ETag：-RequireIfMatch 时初始 W/"1"，每次成功 PATCH 递增
function Get-MockBiosEtag {
    $n = 1
    if ($null -ne $script:MockBiosEtag) { $n = [int]$script:MockBiosEtag }
    return ('W/"' + [string]$n + '"')
}

# AccountService/PasswordPolicy 写入会话态弱 ETag：-RequireIfMatchAccountService 时初始 W/"1"，每次成功 PATCH 递增
function Get-MockAccountEtag {
    $n = 1
    if ($null -ne $script:MockAccountEtag) { $n = [int]$script:MockAccountEtag }
    return ('W/"' + [string]$n + '"')
}

# 品牌 Mock 配置：System/Manager/Chassis 成员 Id 与标准 ComputerSystem 字段（-Brand 使用）。
# 返回 $null 表示未启用品牌模式。Etag=$true 的机型在 GET System 时返回 ETag（验证 If-Match 行为）。
function Get-MockBrandConfig {
    param([string]$Brand)
    switch ($Brand) {
        'HPE' {
            return [pscustomobject]@{
                Brand = 'HPE'; OemKey = 'Hpe'; Etag = $true
                SystemId = '1'; ManagerId = '1'; ChassisId = '1'
                Manufacturer = 'HPE'; Model = 'ProLiant DL380 Gen10'
                PartNumber = 'HPE-SYS-PN'; SerialNumber = 'HPE-SYS-SN'; SKU = 'HPE-SKU-001'
                ChassisManufacturer = 'HPE'; ChassisModel = 'ProLiant DL380 Gen10 Chassis'
                ChassisPartNumber = 'HPE-CHASSIS-PN'; ChassisSerialNumber = 'HPE-CHASSIS-SN'
            }
        }
        'Dell' {
            return [pscustomobject]@{
                Brand = 'Dell'; OemKey = 'Dell'; Etag = $true
                SystemId = 'System.Embedded.1'; ManagerId = 'iDRAC.Embedded.1'; ChassisId = 'System.Embedded.1'
                Manufacturer = 'Dell Inc.'; Model = 'PowerEdge R750'
                PartNumber = 'DELL-SYS-PN'; SerialNumber = 'DELL-SYS-SN'; SKU = 'DELL-SKU-001'
                ChassisManufacturer = 'Dell Inc.'; ChassisModel = 'PowerEdge R750'
                ChassisPartNumber = 'DELL-CHASSIS-PN'; ChassisSerialNumber = 'DELL-CHASSIS-SN'
            }
        }
        'Huawei' {
            return [pscustomobject]@{
                Brand = 'Huawei'; OemKey = 'Huawei'; Etag = $false
                SystemId = '1'; ManagerId = '1'; ChassisId = '1'
                Manufacturer = 'Huawei'; Model = 'FusionServer 2288H V5'
                PartNumber = 'HUAWEI-SYS-PN'; SerialNumber = 'HUAWEI-SYS-SN'; SKU = 'HUAWEI-SKU-001'
                ChassisManufacturer = 'Huawei'; ChassisModel = 'FusionServer 2288H V5 Chassis'
                ChassisPartNumber = 'HUAWEI-CHASSIS-PN'; ChassisSerialNumber = 'HUAWEI-CHASSIS-SN'
            }
        }
        'Lenovo' {
            return [pscustomobject]@{
                Brand = 'Lenovo'; OemKey = 'Lenovo'; Etag = $false
                SystemId = '1'; ManagerId = '1'; ChassisId = '1'
                Manufacturer = 'Lenovo'; Model = 'ThinkSystem SR650'
                PartNumber = 'LENOVO-SYS-PN'; SerialNumber = 'LENOVO-SYS-SN'; SKU = 'LENOVO-SKU-001'
                ChassisManufacturer = 'Lenovo'; ChassisModel = 'ThinkSystem SR650 Chassis'
                ChassisPartNumber = 'LENOVO-CHASSIS-PN'; ChassisSerialNumber = 'LENOVO-CHASSIS-SN'
            }
        }
        'Inspur' {
            return [pscustomobject]@{
                Brand = 'Inspur'; OemKey = 'Inspur'; Etag = $false
                SystemId = 'System1'; ManagerId = '1'; ChassisId = '1'
                Manufacturer = 'Inspur'; Model = 'NF5280M6'
                PartNumber = 'INSPUR-SYS-PN'; SerialNumber = 'INSPUR-SYS-SN'; SKU = 'INSPUR-SKU-001'
                ChassisManufacturer = 'Inspur'; ChassisModel = 'NF5280M6 Chassis'
                ChassisPartNumber = 'INSPUR-CHASSIS-PN'; ChassisSerialNumber = 'INSPUR-CHASSIS-SN'
            }
        }
        'Xorcore' {
            return [pscustomobject]@{
                Brand = 'Xorcore'; OemKey = ''; Etag = $false
                SystemId = '1'; ManagerId = '1'; ChassisId = '1'
                Manufacturer = 'Sugon'; Model = 'R6240H0'
                PartNumber = 'XORCORE-SYS-PN'; SerialNumber = 'XORCORE-SYS-SN'; SKU = 'XORCORE-SKU-001'
                ChassisManufacturer = 'Sugon'; ChassisModel = 'R6240H0 Chassis'
                ChassisPartNumber = 'XORCORE-CHASSIS-PN'; ChassisSerialNumber = 'XORCORE-CHASSIS-SN'
            }
        }
        'Unknown' {
            return [pscustomobject]@{
                Brand = 'Unknown'; OemKey = ''; Etag = $false
                SystemId = '1'; ManagerId = '1'; ChassisId = '1'
                Manufacturer = 'Generic'; Model = 'Generic Server'
                PartNumber = 'GEN-SYS-PN'; SerialNumber = 'GEN-SYS-SN'; SKU = 'GEN-SKU-001'
                ChassisManufacturer = 'Generic'; ChassisModel = 'Generic Chassis'
                ChassisPartNumber = 'GEN-CHASSIS-PN'; ChassisSerialNumber = 'GEN-CHASSIS-SN'
            }
        }
        default { return $null }
    }
}

# 品牌 Mock：组装 ComputerSystem 文档（AssetTag 取 Db.sys_asset_tag，PATCH 后回读可见）
function Get-MockBrandSystemDoc {
    param($Cfg, $Db)
    $asset = 'MOCK-ASSET-INIT'
    if (($Db.PSObject.Properties.Name -contains 'sys_asset_tag') -and $null -ne $Db.sys_asset_tag) {
        $asset = [string]$Db.sys_asset_tag
    }
    $oem = [ordered]@{}
    if (-not [string]::IsNullOrWhiteSpace([string]$Cfg.OemKey)) { $oem[$Cfg.OemKey] = [ordered]@{} }
    $sysBase = '/redfish/v1/Systems/' + $Cfg.SystemId
    $doc = [ordered]@{
        '@odata.id'    = $sysBase
        Id             = $Cfg.SystemId
        Name           = 'Computer System'
        Manufacturer   = $Cfg.Manufacturer
        Model          = $Cfg.Model
        PartNumber     = $Cfg.PartNumber
        SerialNumber   = $Cfg.SerialNumber
        AssetTag       = $asset
        SKU            = $Cfg.SKU
        Bios           = [ordered]@{ '@odata.id' = $sysBase + '/Bios' }
        Actions        = [ordered]@{
            'ComputerSystem.Reset' = [ordered]@{ target = $sysBase + '/Actions/ComputerSystem.Reset' }
        }
        Oem            = $oem
    }
    return ($doc | ConvertTo-Json -Depth 10 -Compress)
}

# Dell iDRAC 的账号是预置空槽：集合中至少暴露 1 个 UserName 为空、Enabled=false 的空槽，
# 供 accountsCreate=patch-empty-slot 的创建路径测试（其他品牌不动）。
function Initialize-MockBrandAccountSlots {
    param($Db, [string]$Brand)
    if ($Brand -ne 'Dell') { return }
    $accounts = @($Db.accounts)
    foreach ($a in $accounts) {
        if ([string]::IsNullOrEmpty([string]$a.UserName)) { return }
    }
    $maxId = 0
    foreach ($a in $accounts) {
        $n = 0
        if ([int]::TryParse([string]$a.Id, [ref]$n) -and $n -gt $maxId) { $maxId = $n }
    }
    $empty = [pscustomobject]@{ Id = ($maxId + 1).ToString(); UserName = ''; RoleId = 'Administrator'; Enabled = $false }
    $Db.accounts = $accounts + @($empty)
}

# 由 sample-data 组装 StateFile：bios / settings / allowed(从注册表派生) / registry / accounts / password_policy / eth1
function Set-MockDb {
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )
    $sampleDir = Join-Path $PSScriptRoot 'sample-data'
    $bios = Get-Content -Path (Join-Path $sampleDir 'sample-bios.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $bios.Attributes) { throw 'sample-bios.json 缺少 Attributes' }
    $settings = Get-Content -Path (Join-Path $sampleDir 'sample-settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $registry = Get-Content -Path (Join-Path $sampleDir 'sample-registry.json') -Raw -Encoding UTF8 | ConvertFrom-Json

    $allowed = @{}
    # sample-registry 为真机格式（数组，AttributeName+Value）
    foreach ($p in $registry.RegistryEntries.Attributes) {
        $allowed[$p.AttributeName] = @($p.Value | ForEach-Object { $_.ValueName })
    }

    # 账号记录来自 sample-accounts.json（集合响应 Members，含 admin、无 taobao）
    $accountsDoc = Get-Content -Path (Join-Path $sampleDir 'sample-accounts.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $accounts = @()
    foreach ($m in @($accountsDoc.Members)) {
        $oid = [string]$m.'@odata.id'
        $id = ($oid -split '/')[-1]
        if (-not $id) { $id = $m.Id }
        $accounts += [ordered]@{
            Id       = $id
            UserName = $m.UserName
            RoleId   = $m.RoleId
            Enabled  = $m.Enabled
        }
    }

    $passwordPolicy = [ordered]@{
        '@odata.id'              = '/redfish/v1/AccountService/PasswordPolicy'
        Id                       = 'PasswordPolicy'
        Name                     = 'Password Policy'
        MinPasswordLength        = 8
        PasswordComplexityCheck  = $true
        Oem                      = [ordered]@{ Public = [ordered]@{ PasswordComplexityEnabled = $true } }
    }

    # 6W104 文档标准复杂度策略位置：Oem.Public.PassWordRule.PasswordComplexityCheckEnabled（始终存在）
    $accountServiceOem = [ordered]@{
        Public = [ordered]@{
            PassWordRule = [ordered]@{
                PasswordComplexityCheckEnabled = $true
            }
        }
    }

    $eth0 = [ordered]@{
        '@odata.id'            = '/redfish/v1/Managers/1/EthernetInterfaces/eth0'
        Id                     = 'eth0'
        Name                   = 'Ethernet Interface eth0'
        MACAddress             = '7C:6A:D7:E3:6C:A0'
        PermanentMACAddress    = '7C:6A:D7:E3:6C:A0'
        SpeedMbps              = 1000
        InterfaceEnabled       = $true
        IPv4Addresses          = @(
            [ordered]@{ Address = '0.0.0.0'; AddressOrigin = 'Static'; Gateway = '0.0.0.0'; SubnetMask = '255.255.255.0' }
        )
    }

    $eth1 = [ordered]@{
        '@odata.id'            = '/redfish/v1/Managers/1/EthernetInterfaces/eth1'
        Id                     = 'eth1'
        Name                   = 'Ethernet Interface eth1'
        MACAddress             = '7C:6A:D7:E3:6C:A4'
        PermanentMACAddress    = '7C:6A:D7:E3:6C:A4'
        SpeedMbps              = 1000
        InterfaceEnabled       = $true
        IPv4Addresses          = @(
            [ordered]@{ Address = '192.168.1.2'; AddressOrigin = 'Static'; Gateway = '0.0.0.0'; SubnetMask = '255.255.255.0' }
        )
        Oem                      = [ordered]@{
            Public = [ordered]@{
                ManagementNetworkPort = @(
                    [ordered]@{ Type = 'Dedicated'; Port = 'shared' }
                )
            }
        }
    }

    # NetworkProtocol：IPMI / KVMIP 协议开关（核对脚本 ikvm / ipmi_lan_access 用）
    $networkProtocol = [ordered]@{
        '@odata.id'            = '/redfish/v1/Managers/1/NetworkProtocol'
        Id                     = 'NetworkProtocol'
        Name                   = 'Network Protocol'
        IPMI                   = [ordered]@{ ProtocolEnabled = $true }
        KVMIP                  = [ordered]@{ ProtocolEnabled = $true }
    }

    # 存储：HBA-LSI-9500-LP-8i 直通卡（核对脚本 HBA → I/O policy 不适用、raid_level 无卷通过）
    $storages = [ordered]@{
        '@odata.id'            = '/redfish/v1/Systems/1/Storages'
        Name                   = 'Storage Collection'
        'Members@odata.count'  = 1
        Members                = @(
            [ordered]@{ '@odata.id' = '/redfish/v1/Systems/1/Storages/1' }
        )
    }
    $storage1 = [ordered]@{
        '@odata.id'            = '/redfish/v1/Systems/1/Storages/1'
        Id                     = '1'
        Name                   = 'Storage 1'
        StorageControllers     = @(
            [ordered]@{
                '@odata.id'          = '/redfish/v1/Systems/1/Storages/1#/StorageControllers/0'
                MemberId             = '0'
                Model                = 'HBA-LSI-9500-LP-8i'
                SupportedRAIDLevels  = @()
            }
        )
        Volumes                = [ordered]@{ '@odata.id' = '/redfish/v1/Systems/1/Storages/1/Volumes' }
    }
    $volumes = [ordered]@{
        '@odata.id'            = '/redfish/v1/Systems/1/Storages/1/Volumes'
        Id                     = 'Volumes'
        Name                   = 'Volume Collection'
        'Members@odata.count'  = 0
        Members                = @()
    }

    # FRU：默认 1 台设备（device.id=0），结构与 HDM /api/fru 真机返回一致
    $fru = @(
        [ordered]@{
            device  = [ordered]@{ id = 0; name = 'System Board' }
            chassis = [ordered]@{ part_number = 'MOCK-CHASSIS-PN'; serial_number = 'MOCK-CHASSIS-SN' }
            board   = [ordered]@{
                manufacturer = 'H3C'
                product_name = 'MOCK-BOARD'
                serial_number = 'MOCK-BOARD-SN-0'
                part_number  = 'MOCK-BOARD-PN'
            }
            product = [ordered]@{
                manufacturer        = 'H3C'
                product_name        = 'MOCK-PRODUCT'
                part_number         = 'MOCK-PRODUCT-PN'
                product_version     = 'V1.0'
                serial_number       = 'MOCK-SN-0'
                asset_tag           = 'MOCK-ASSET'
                configuration_model = 'MOCK-CFG'
            }
        }
    )

    $db = [ordered]@{
        bios            = $bios
        settings        = $settings
        allowed         = $allowed
        registry        = $registry
        accounts        = $accounts
        password_policy = $passwordPolicy
        accountservice_oem = $accountServiceOem
        eth0            = $eth0
        eth1            = $eth1
        networkprotocol = $networkProtocol
        storages        = $storages
        storage1        = $storage1
        volumes         = $volumes
        fru             = $fru
        fru_bmc         = (Get-MockDefaultBmcFru)
        fru_etag        = 1609434379
        sys_asset_tag   = 'MOCK-ASSET-INIT'
        last_if_match   = ''
    }
    $db | ConvertTo-Json -Depth 20 | Set-Content -Path $Path -Encoding UTF8
}

# 启动后台 Mock 进程（默认用临时 StateFile/LogFile；给定 -StateFile 则复用不复位）
function Start-Mock {
    param(
        [ValidateSet('Basic', 'Session401')][string]$AuthMode = 'Basic',
        [string]$User = 'admin',
        [string]$Pass = 'admin',
        [switch]$NoRegistry,
        [switch]$NoComplexity,
        [switch]$RejectComplexityPatch,
        [switch]$FailSettingsOnSecondRead,
        [switch]$BasicOldPw401AfterAdminReset,
        [switch]$NoSettingsAttributes,
        [switch]$ProtectedAuthRequired,
        [switch]$EnforceAccountPolicy,
        [switch]$OemPasswordRule,
        [switch]$EnforceComplexity,
        [ValidateSet('Legacy', 'Bmc', 'BmcNoOem', 'BmcMalformed', 'Unknown')][string]$FruGen = 'Legacy',
        [ValidateSet('', 'HPE', 'Dell', 'Huawei', 'Lenovo', 'Inspur', 'Unknown', 'Xorcore')][string]$Brand = '',
        [switch]$FailFirstFruPatch412,
        [switch]$FailFirstBiosPatch412,
        [switch]$RequireIfMatch,
        [switch]$RequireIfMatchAccountService,
        [string]$FailDellJobFor = '',
        [string]$ExtraRootOemKey = '',
        [string]$ExtraManagerOemKey = '',
        [switch]$PolicyEnabledOnly,
        [string]$FruProbeMode = '',
        [switch]$WebCookieNoPath,
        [int]$Port = 0,
        [int]$DelayMs = 0,
        [string]$StateFile = '',
        [string]$LogFile = ''
    )
    # mock 重启代表新设备/新连接：清空进程内 GET 去重缓存（$script:HttpGetMemo），
    # 避免跨用例在同一 Base/账号下读到上一台设备的陈旧文档。
    if (Get-Command -Name Clear-HttpGetMemo -ErrorAction SilentlyContinue) { Clear-HttpGetMemo }
    # 端口解析：未显式指定时跟随 runner 分配的 H3C_TEST_PORT，直接单跑回退 19080
    if ($Port -le 0) {
        if (-not [string]::IsNullOrWhiteSpace($env:H3C_TEST_PORT)) { $Port = [int]$env:H3C_TEST_PORT } else { $Port = 19080 }
    }

    # 复用签名：参与 mock 行为的所有参数（不含 StateFile/LogFile —— 显式传入即禁用复用）
    $sig = (@(
        "Port=$Port",
        "AuthMode=$AuthMode",
        "User=$User",
        "Pass=$Pass",
        "NoRegistry=$([bool]$NoRegistry)",
        "NoComplexity=$([bool]$NoComplexity)",
        "RejectComplexityPatch=$([bool]$RejectComplexityPatch)",
        "FailSettingsOnSecondRead=$([bool]$FailSettingsOnSecondRead)",
        "BasicOldPw401AfterAdminReset=$([bool]$BasicOldPw401AfterAdminReset)",
        "NoSettingsAttributes=$([bool]$NoSettingsAttributes)",
        "ProtectedAuthRequired=$([bool]$ProtectedAuthRequired)",
        "EnforceAccountPolicy=$([bool]$EnforceAccountPolicy)",
        "OemPasswordRule=$([bool]$OemPasswordRule)",
        "EnforceComplexity=$([bool]$EnforceComplexity)",
        "FruGen=$FruGen",
        "Brand=$Brand",
        "FailFirstFruPatch412=$([bool]$FailFirstFruPatch412)",
        "FailFirstBiosPatch412=$([bool]$FailFirstBiosPatch412)",
        "RequireIfMatch=$([bool]$RequireIfMatch)",
        "RequireIfMatchAccountService=$([bool]$RequireIfMatchAccountService)",
        "FailDellJobFor=$FailDellJobFor",
        "ExtraRootOemKey=$ExtraRootOemKey",
        "ExtraManagerOemKey=$ExtraManagerOemKey",
        "PolicyEnabledOnly=$([bool]$PolicyEnabledOnly)",
        "FruProbeMode=$FruProbeMode",
        "WebCookieNoPath=$([bool]$WebCookieNoPath)",
        "DelayMs=$DelayMs"
    ) -join '|')
    # 显式传入 -StateFile/-LogFile（含显式空串）即禁用复用：按 $PSBoundParameters 判断，而非看值是否为空
    $explicitState = $PSBoundParameters.ContainsKey('StateFile') -or (-not [string]::IsNullOrWhiteSpace($StateFile))
    $explicitLog = $PSBoundParameters.ContainsKey('LogFile') -or (-not [string]::IsNullOrWhiteSpace($LogFile))

    # 同签名复用：存活进程 + 签名一致 + 未显式指定 StateFile/LogFile 时，不重启进程，
    # 调用 mock 内置 reset 端点复位状态；reset 失败则回退到「Stop → 起新进程」路径。
    if (-not $explicitState -and -not $explicitLog -and $script:MockPid -and $script:MockSig -eq $sig) {
        if ($null -ne (Get-Process -Id $script:MockPid -ErrorAction SilentlyContinue)) {
            $resetBase = "http://127.0.0.1:$Port"
            $code = (& curl.exe -sk --http1.1 --noproxy * --connect-timeout 2 --max-time 5 -X POST -H 'Content-Length: 0' -o NUL -w '%{http_code}' "$resetBase/redfish/v1/_mock/reset") 2>$null
            if (([string]$code).Trim() -eq '204') {
                # 沿用原 StateFile/LogFile/进程，仅刷新配置变量
                $script:MockPort = $Port
                $script:MockAuthMode = $AuthMode
                $script:MockBase = $resetBase
                return
            }
        }
    }

    Stop-Mock
    if (-not $StateFile) {
        $StateFile = Join-Path $env:TEMP ('mock-redfish-state-' + [guid]::NewGuid().ToString('N') + '.json')
        Set-MockDb -Path $StateFile
    }
    if (-not $LogFile) {
        $LogFile = Join-Path $env:TEMP ('mock-redfish-log-' + [guid]::NewGuid().ToString('N') + '.txt')
    }
    $script:MockStateFile = $StateFile
    $script:MockLogFile = $LogFile
    $script:MockPort = $Port
    $script:MockAuthMode = $AuthMode
    $script:MockBase = "http://127.0.0.1:$Port"

    $serverScript = Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1'
    $stdOut = Join-Path $env:TEMP ('mock-out-' + [guid]::NewGuid().ToString('N') + '.txt')
    $stdErr = Join-Path $env:TEMP ('mock-err-' + [guid]::NewGuid().ToString('N') + '.txt')
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $serverScript,
                 '-Port', "$Port", '-StateFile', $StateFile, '-LogFile', $LogFile, '-AuthMode', $AuthMode,
                 '-User', $User, '-Pass', $Pass)
    if ($NoRegistry) { $argList += '-NoRegistry' }
    if ($NoComplexity) { $argList += '-NoComplexity' }
    if ($RejectComplexityPatch) { $argList += '-RejectComplexityPatch' }
    if ($FailSettingsOnSecondRead) { $argList += '-FailSettingsOnSecondRead' }
    if ($BasicOldPw401AfterAdminReset) { $argList += '-BasicOldPw401AfterAdminReset' }
    if ($NoSettingsAttributes) { $argList += '-NoSettingsAttributes' }
    if ($ProtectedAuthRequired) { $argList += '-ProtectedAuthRequired' }
    if ($EnforceAccountPolicy) { $argList += '-EnforceAccountPolicy' }
    if ($OemPasswordRule) { $argList += '-OemPasswordRule' }
    if ($EnforceComplexity) { $argList += '-EnforceComplexity' }
    $argList += @('-FruGen', $FruGen)
    if (-not [string]::IsNullOrWhiteSpace($Brand)) { $argList += @('-Brand', $Brand) }
    if ($FailFirstFruPatch412) { $argList += '-FailFirstFruPatch412' }
    if ($FailFirstBiosPatch412) { $argList += '-FailFirstBiosPatch412' }
    if ($RequireIfMatch) { $argList += '-RequireIfMatch' }
    if ($RequireIfMatchAccountService) { $argList += '-RequireIfMatchAccountService' }
    if (-not [string]::IsNullOrWhiteSpace($FailDellJobFor)) { $argList += @('-FailDellJobFor', $FailDellJobFor) }
    if (-not [string]::IsNullOrWhiteSpace($ExtraRootOemKey)) { $argList += @('-ExtraRootOemKey', $ExtraRootOemKey) }
    if (-not [string]::IsNullOrWhiteSpace($ExtraManagerOemKey)) { $argList += @('-ExtraManagerOemKey', $ExtraManagerOemKey) }
    if ($PolicyEnabledOnly) { $argList += '-PolicyEnabledOnly' }
    if (-not [string]::IsNullOrWhiteSpace($FruProbeMode)) { $argList += @('-FruProbeMode', $FruProbeMode) }
    if ($WebCookieNoPath) { $argList += '-WebCookieNoPath' }
    # 每个响应前的人为延迟（毫秒）：只用于「动作耗时 > 空闲超时」这类用例，默认 0 = 无延迟
    if ($DelayMs -gt 0) { $argList += @('-DelayMs', "$DelayMs") }
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $stdOut -RedirectStandardError $stdErr
    $script:MockPid = $p.Id
    $script:MockStdOut = $stdOut
    $script:MockStdErr = $stdErr

    $deadline = (Get-Date).AddSeconds(20)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
        if ($p.HasExited) { break }
        $code = (& curl.exe -sk --http1.1 --noproxy * --connect-timeout 2 --max-time 3 -o NUL -w '%{http_code}' "$script:MockBase/redfish/v1/") 2>$null
        if ($code -eq '200' -or $code -eq '401') { $ready = $true; break }
        Start-Sleep -Milliseconds 50
    }
    if (-not $ready) {
        $diag = ''
        if (Test-Path $stdErr) { $diag = [IO.File]::ReadAllText($stdErr) }
        if (Test-Path $stdOut) { $diag += [IO.File]::ReadAllText($stdOut) }
        Stop-Mock
        throw "Mock 服务器启动失败（Port $Port）。诊断：$diag"
    }
    # 显式 -StateFile/-LogFile 启动的进程绑定自定义路径，不得被后续默认启动复用
    if ($explicitState -or $explicitLog) { $script:MockSig = $null } else { $script:MockSig = $sig }
}

# 停止后台 Mock 进程
function Stop-Mock {
    # mock 重启代表新设备/新连接：清空进程内 GET 去重缓存（$script:HttpGetMemo），
    # 避免跨用例在同一 Base/账号下读到上一台设备的陈旧文档。
    if (Get-Command -Name Clear-HttpGetMemo -ErrorAction SilentlyContinue) { Clear-HttpGetMemo }
    if ($script:MockPid) {
        Stop-Process -Id $script:MockPid -Force -ErrorAction SilentlyContinue
        Wait-Process -Id $script:MockPid -Timeout 5 -ErrorAction SilentlyContinue
        $script:MockPid = $null
    }
    # 进程已停，下一次 Start-Mock 必须重新启动（禁止跨 Stop-Mock 复用）
    $script:MockSig = $null
}

# ---- 路由（仅在服务器进程内使用）----

function Resolve-MockRoute {
    param(
        [string]$Method,
        [string]$Path,
        [string]$BodyText,
        $Db,
        [string]$AuthMode,
        [bool]$NoRegistry,
        [bool]$NoComplexity,
        [bool]$RejectComplexityPatch,
        [bool]$FailSettingsOnSecondRead,
        [bool]$BasicOldPw401AfterAdminReset,
        [bool]$NoSettingsAttributes,
        [bool]$ProtectedAuthRequired,
        [bool]$EnforceAccountPolicy,
        [bool]$OemPasswordRule,
        [bool]$EnforceComplexity,
        [string]$FruGen = 'Legacy',
        [string]$Brand = '',
        [bool]$FailFirstFruPatch412,
        [bool]$FailFirstBiosPatch412,
        [bool]$RequireIfMatch,
        [bool]$RequireIfMatchAccountService,
        [string]$FailDellJobFor = '',
        [string]$ExtraRootOemKey = '',
        [string]$ExtraManagerOemKey = '',
        [bool]$PolicyEnabledOnly,
        [string]$FruProbeMode = '',
        [bool]$WebCookieNoPath,
        [string]$IfMatchHeader = '',
        [string]$AuthHeader = '',
        [string]$TokenHeader = '',
        [string]$CookieHeader = '',
        [string]$CsrfHeader = '',
        [string]$MockUser = 'admin',
        [string]$MockPass = 'admin',
        [string]$Query = ''
    )
    $lower = $Path.ToLowerInvariant()

    # ---- 品牌 Mock（-Brand）：标准 Redfish 文档形态，供多品牌 FRU 标准映射测试 ----
    # 根/Systems/Managers/Chassis 成员 Id 按品牌返回；System 提供标准 Manufacturer/Model/
    # PartNumber/SerialNumber/AssetTag/SKU；PATCH System 只接受 AssetTag，其他属性 400。
    if (-not [string]::IsNullOrWhiteSpace($Brand)) {
        $cfg = Get-MockBrandConfig -Brand $Brand
        if ($null -eq $cfg) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
        $sysPath = ('/redfish/v1/systems/' + $cfg.SystemId).ToLowerInvariant()
        $chassisPath = ('/redfish/v1/chassis/' + $cfg.ChassisId).ToLowerInvariant()
        $managerPath = ('/redfish/v1/managers/' + $cfg.ManagerId).ToLowerInvariant()
        $etag = 'W/"mock-' + $cfg.Brand.ToLowerInvariant() + '-1"'
        $sysHeaders = @{}
        if ($cfg.Etag) { $sysHeaders = @{ 'ETag' = $etag } }

        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/') {
            $oem = [ordered]@{}; if (-not [string]::IsNullOrWhiteSpace([string]$cfg.OemKey)) { $oem[$cfg.OemKey] = [ordered]@{} }
            if (-not [string]::IsNullOrWhiteSpace($ExtraRootOemKey)) { $oem[$ExtraRootOemKey] = [ordered]@{} }
            $doc = [ordered]@{
                '@odata.id' = '/redfish/v1/'; Id = 'RootService'; Name = 'Root Service'; RedfishVersion = '1.15.0'
                Systems = [ordered]@{ '@odata.id' = '/redfish/v1/Systems' }
                Managers = [ordered]@{ '@odata.id' = '/redfish/v1/Managers' }
                Chassis = [ordered]@{ '@odata.id' = '/redfish/v1/Chassis' }
                Oem = $oem
            }
            return [pscustomobject]@{ Status = 200; Body = ($doc | ConvertTo-Json -Depth 10 -Compress); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems') {
            $members = ConvertTo-MockJsonArray -Items @([ordered]@{ '@odata.id' = '/redfish/v1/Systems/' + $cfg.SystemId })
            $body = '{"@odata.id":"/redfish/v1/Systems","Name":"Systems Collection","Members@odata.count":1,"Members":' + $members + '}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/managers') {
            $members = ConvertTo-MockJsonArray -Items @([ordered]@{ '@odata.id' = '/redfish/v1/Managers/' + $cfg.ManagerId })
            $body = '{"@odata.id":"/redfish/v1/Managers","Name":"Managers Collection","Members@odata.count":1,"Members":' + $members + '}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/chassis') {
            $members = ConvertTo-MockJsonArray -Items @([ordered]@{ '@odata.id' = '/redfish/v1/Chassis/' + $cfg.ChassisId })
            $body = '{"@odata.id":"/redfish/v1/Chassis","Name":"Chassis Collection","Members@odata.count":1,"Members":' + $members + '}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'GET' -and $lower -eq $managerPath) {
            $oem = [ordered]@{}; if (-not [string]::IsNullOrWhiteSpace([string]$cfg.OemKey)) { $oem[$cfg.OemKey] = [ordered]@{} }
            if (-not [string]::IsNullOrWhiteSpace($ExtraManagerOemKey)) { $oem[$ExtraManagerOemKey] = [ordered]@{} }
            $doc = [ordered]@{
                '@odata.id' = '/redfish/v1/Managers/' + $cfg.ManagerId; Id = $cfg.ManagerId; Name = 'Manager'
                EthernetInterfaces = [ordered]@{ '@odata.id' = '/redfish/v1/Managers/' + $cfg.ManagerId + '/EthernetInterfaces' }
                Oem = $oem
            }
            return [pscustomobject]@{ Status = 200; Body = ($doc | ConvertTo-Json -Depth 10 -Compress); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'GET' -and $lower -eq $chassisPath) {
            $doc = [ordered]@{
                '@odata.id' = '/redfish/v1/Chassis/' + $cfg.ChassisId; Id = $cfg.ChassisId; Name = 'Chassis'
                Manufacturer = $cfg.ChassisManufacturer; Model = $cfg.ChassisModel
                PartNumber = $cfg.ChassisPartNumber; SerialNumber = $cfg.ChassisSerialNumber
            }
            return [pscustomobject]@{ Status = 200; Body = ($doc | ConvertTo-Json -Depth 10 -Compress); Headers = @{}; WriteOp = $false }
        }
        if ($lower -eq $sysPath) {
            if ($Method -eq 'GET') {
                return [pscustomobject]@{ Status = 200; Body = (Get-MockBrandSystemDoc -Cfg $cfg -Db $Db); Headers = $sysHeaders; WriteOp = $false }
            }
            if ($Method -eq 'PATCH') {
                # 有 ETag 的品牌：客户端带了 If-Match 时必须与当前 ETag 一致，否则 412
                if ($cfg.Etag -and -not [string]::IsNullOrWhiteSpace($IfMatchHeader) -and $IfMatchHeader -cne $etag) {
                    return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"If-Match 与当前 ETag 不一致"}}'; Headers = @{}; WriteOp = $false }
                }
                $patch = $null
                try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
                if ($null -eq $patch -or $patch -is [string] -or ($patch -is [System.Array])) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"请求体不是 JSON 对象"}}'; Headers = @{}; WriteOp = $false }
                }
                $names = @($patch.PSObject.Properties.Name)
                if ($names.Count -eq 0) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"请求体为空"}}'; Headers = @{}; WriteOp = $false }
                }
                # 只接受 AssetTag；任何其他属性（含 SerialNumber 等）一律 400
                foreach ($n in $names) {
                    if ($n -cne 'AssetTag') {
                        return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.PropertyNotWritable","message":"仅 AssetTag 可写"}}'; Headers = @{}; WriteOp = $false }
                    }
                }
                $tag = [string]$patch.AssetTag
                if ([string]::IsNullOrWhiteSpace($tag)) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidAssetTag","message":"AssetTag 为空"}}'; Headers = @{}; WriteOp = $false }
                }
                $Db | Add-Member -NotePropertyName 'sys_asset_tag' -NotePropertyValue $tag -Force
                $Db | Add-Member -NotePropertyName 'last_if_match' -NotePropertyValue ([string]$IfMatchHeader) -Force
                return [pscustomobject]@{ Status = 200; Body = (Get-MockBrandSystemDoc -Cfg $cfg -Db $Db); Headers = @{}; WriteOp = $true }
            }
            return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
        }

        # ---- 品牌 BIOS / 待生效资源 / Job / 账号 / 管理口（Task 9：多品牌 Apply/Check 接入）----
        $sysDocBase = '/redfish/v1/Systems/' + $cfg.SystemId
        $mgrDocBase = '/redfish/v1/Managers/' + $cfg.ManagerId
        $biosDocPath = $sysDocBase + '/Bios'
        $isLenovo = ($cfg.Brand -eq 'Lenovo')
        $isXorcore = ($cfg.Brand -eq 'Xorcore')
        $pendingDocPath = $biosDocPath + '/Settings'
        if ($isLenovo) { $pendingDocPath = $biosDocPath + '/Pending' }

        # GET Bios（Attributes 复用 StateFile 的 bios 文档；品牌属性由测试写入）
        # 修正 @odata.id 与 @Redfish.Settings 指向本品牌实际路径，避免样本里的 H3C 路径串台
        if ($Method -eq 'GET' -and $lower -eq $biosDocPath.ToLowerInvariant()) {
            $biosCopy = $Db.bios | ConvertTo-Json -Depth 20 | ConvertFrom-Json
            $biosCopy | Add-Member -NotePropertyName '@odata.id' -NotePropertyValue $biosDocPath -Force
            $biosCopy | Add-Member -NotePropertyName '@Redfish.Settings' -NotePropertyValue ([pscustomobject]@{ SettingsObject = [pscustomobject]@{ '@odata.id' = $pendingDocPath } }) -Force
            # Xorcore 保留 AttributeRegistry（供真实解析链 Get-BiosRegistry 跟随），其他品牌沿用旧行为
            if (-not $isXorcore -and $biosCopy.PSObject.Properties.Name -contains 'AttributeRegistry') { $biosCopy.PSObject.Properties.Remove('AttributeRegistry') }
            $biosHeaders = @{}
            if ($RequireIfMatch) { $biosHeaders = @{ 'ETag' = (Get-MockBiosEtag) } }
            return [pscustomobject]@{ Status = 200; Body = ($biosCopy | ConvertTo-Json -Depth 20); Headers = $biosHeaders; WriteOp = $false }
        }

        # Xorcore：属性注册表集合 / 壳（Location 指向 RegistryStore）/ RegistryStore 本体
        if ($isXorcore) {
            $regId = 'BiosAttributeRegistrySLH2041028'
            if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/registries') {
                $body = '{"@odata.id":"/redfish/v1/Registries","Name":"Registry Collection","Members@odata.count":1,"Members":[{"@odata.id":"/redfish/v1/Registries/' + $regId + '"}]}'
                return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
            }
            if ($Method -eq 'GET' -and $lower -eq ('/redfish/v1/registries/' + $regId).ToLowerInvariant()) {
                $body = '{"@odata.id":"/redfish/v1/Registries/' + $regId + '","@odata.type":"#MessageRegistryFile.v1_1_0.MessageRegistryFile","Id":"' + $regId + '","Name":"BIOS Attribute Registry","Languages":["en"],"Location":[{"Language":"en","Uri":"/redfish/v1/RegistryStore/AttributeRegistries/en/' + $regId + '.json"}],"Registry":"' + $regId + '"}'
                return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
            }
            if ($Method -eq 'GET' -and $lower -eq ('/redfish/v1/registrystore/attributeregistries/en/' + $regId + '.json').ToLowerInvariant()) {
                return [pscustomobject]@{ Status = 200; Body = (Get-MockXorcoreRegistryDoc); Headers = @{}; WriteOp = $false }
            }
        }

        # GET/PATCH 待生效资源：Lenovo=Bios/Pending，其他=Bios/Settings
        if ($lower -eq $pendingDocPath.ToLowerInvariant()) {
            if ($Method -eq 'GET') {
                $settingsCopy = $Db.settings | ConvertTo-Json -Depth 20 | ConvertFrom-Json
                $settingsCopy | Add-Member -NotePropertyName '@odata.id' -NotePropertyValue $pendingDocPath -Force
                $settingsHeaders = @{}
                if ($RequireIfMatch) { $settingsHeaders = @{ 'ETag' = (Get-MockBiosEtag) } }
                return [pscustomobject]@{ Status = 200; Body = ($settingsCopy | ConvertTo-Json -Depth 20); Headers = $settingsHeaders; WriteOp = $false }
            }
            if ($Method -eq 'PATCH') {
                $patch = $null
                try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
                if ($null -eq $patch -or $null -eq $patch.Attributes) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"Attributes 缺失"}}'; Headers = @{}; WriteOp = $false }
                }
                # -FailFirstBiosPatch412：首次 BIOS Settings PATCH 故意 412（验证客户端重读 ETag 后重试一次）
                if ($FailFirstBiosPatch412 -and -not $script:MockFailFirstBiosPatchUsed) {
                    $script:MockFailFirstBiosPatchUsed = $true
                    return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"首次写入模拟 ETag 过期"}}'; Headers = @{}; WriteOp = $false }
                }
                # -RequireIfMatch：If-Match 必须与当前 ETag 完全一致（保留 W/ 与引号）；缺失/不一致 → 412
                if ($RequireIfMatch -and ([string]::IsNullOrWhiteSpace($IfMatchHeader) -or $IfMatchHeader -cne (Get-MockBiosEtag))) {
                    return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"If-Match 与当前 ETag 不一致"}}'; Headers = @{}; WriteOp = $false }
                }
                # Xorcore：属性类型校验（Type=Integer 的属性必须收数值；有枚举值的属性必须收字符串）
                # 用于证明客户端按目录类型下发：Integer 行发字符串 → 400；枚举行发数字 → 400
                if ($cfg.Brand -eq 'Xorcore') {
                    foreach ($prop in $patch.Attributes.PSObject.Properties) {
                        $isNumber = ($prop.Value -is [int] -or $prop.Value -is [long] -or $prop.Value -is [double] -or $prop.Value -is [decimal] -or $prop.Value -is [single])
                        $enumVals = Get-MockAllowed -Allowed $Db.allowed -Name $prop.Name
                        $expectType = $null
                        if ($prop.Name -eq 'PXEBootWaitTime') { $expectType = 'Integer' }
                        elseif ($null -ne $enumVals -and @($enumVals).Count -gt 0) { $expectType = 'Enumeration' }
                        if ($null -eq $expectType) { continue }
                        $typeOk = $true
                        if ($expectType -eq 'Integer') { $typeOk = $isNumber } else { $typeOk = ($prop.Value -is [string]) }
                        if (-not $typeOk) {
                            $errBody = '{"error":{"@Message.ExtendedInfo":[{"Message":"The value ' + $prop.Value + ' for the property ' + $prop.Name + ' must be of type ' + $expectType + '.","MessageId":"Base.1.0.PropertyValueTypeError"}]}}'
                            return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
                        }
                    }
                }
                # 允许值校验（未登记字段放行，便于品牌属性测试）
                foreach ($prop in $patch.Attributes.PSObject.Properties) {
                    $name = $prop.Name
                    $vals = Get-MockAllowed -Allowed $Db.allowed -Name $name
                    if ($null -ne $vals) {
                        if ($vals -cnotcontains $prop.Value) {
                            $errBody = '{"error":{"@Message.ExtendedInfo":[{"Message":"The value ' + $prop.Value + ' for the property ' + $name + ' is not in the list of acceptable values.","MessageId":"Base.1.0.PropertyValueNotInList","MessageArgs":["' + $prop.Value + '","' + $name + '"]}]}}'
                            return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
                        }
                    }
                }
                # Dell：先判定本次 Job 是否注定失败（-FailDellJobFor 命中的属性）
                $jobFail = $false
                if ($cfg.Brand -eq 'Dell' -and -not [string]::IsNullOrWhiteSpace($FailDellJobFor)) {
                    foreach ($prop in $patch.Attributes.PSObject.Properties) {
                        if ([string]$prop.Name -ieq $FailDellJobFor) { $jobFail = $true; break }
                    }
                }
                # 合并进待生效值（Job 注定失败时不落值，贴近真机异步语义）
                if (-not $jobFail) {
                    $attrs = $Db.settings.Attributes
                    foreach ($prop in $patch.Attributes.PSObject.Properties) {
                        if ($null -ne $attrs -and $attrs.PSObject.Properties.Name -contains $prop.Name) { $attrs.$($prop.Name) = $prop.Value }
                        elseif ($null -ne $attrs) { $attrs | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force }
                    }
                }
                # Dell：202 + Location，异步 Job；轮询 GET 到 Completed/Failed
                if ($cfg.Brand -eq 'Dell') {
                    $Db | Add-Member -NotePropertyName 'dell_job_fail' -NotePropertyValue $jobFail -Force
                    $Db | Add-Member -NotePropertyName 'dell_job_polls' -NotePropertyValue 0 -Force
                    $jobPath = $mgrDocBase + '/Jobs/JID_1'
                    return [pscustomobject]@{ Status = 202; Body = ('{"@odata.id":"' + $jobPath + '"}'); Headers = @{ 'Location' = $jobPath }; WriteOp = $true }
                }
                # -RequireIfMatch：成功写入后 ETag 递增，响应带新 ETag
                $okHeaders = @{}
                if ($RequireIfMatch) {
                    $script:MockBiosEtag = [int]$script:MockBiosEtag + 1
                    $okHeaders = @{ 'ETag' = (Get-MockBiosEtag) }
                }
                return [pscustomobject]@{ Status = 200; Body = ($Db.settings | ConvertTo-Json -Depth 20); Headers = $okHeaders; WriteOp = $true }
            }
            return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
        }

        # Dell Job 轮询端点：第 1 次 Running，第 2 次 Completed；-FailDellJobFor 命中则 Failed
        $jobMatch = '^' + [regex]::Escape(($mgrDocBase + '/Jobs/').ToLowerInvariant()) + '[^/]+$'
        if ($Method -eq 'GET' -and $lower -match $jobMatch) {
            $polls = 0
            if ($Db.PSObject.Properties.Name -contains 'dell_job_polls' -and $null -ne $Db.dell_job_polls) { $polls = [int]$Db.dell_job_polls }
            $polls = $polls + 1
            $Db | Add-Member -NotePropertyName 'dell_job_polls' -NotePropertyValue $polls -Force
            $failed = $false
            if ($Db.PSObject.Properties.Name -contains 'dell_job_fail' -and $Db.dell_job_fail -eq $true) { $failed = $true }
            $jobState = 'Completed'
            $pct = 100
            if ($failed) { $jobState = 'Failed'; $pct = 0 }
            elseif ($polls -lt 2) { $jobState = 'Running'; $pct = 50 }
            $body = '{"@odata.id":"' + $mgrDocBase + '/Jobs/JID_1","Id":"JID_1","Name":"Job","JobState":"' + $jobState + '","PercentComplete":' + $pct + '}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }

        # PasswordPolicy：-Brand Xorcore 暴露根资源（含 PasswordComplexityCheck），语义与非品牌模式通用处理器一致；
        # 其它品牌仅 -PolicyEnabledOnly 暴露且只带 Enabled（测标准品牌不得误关整个策略）。
        $ppRoutePath = '/redfish/v1/AccountService/PasswordPolicy'
        if ($lower -eq $ppRoutePath.ToLowerInvariant()) {
            if ($cfg.Brand -eq 'Xorcore') {
                if ($NoComplexity) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
                if ($Method -eq 'GET') {
                    return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
                }
                if ($Method -eq 'PATCH') {
                    if ($RejectComplexityPatch) {
                        return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.PatchRejected","message":"复杂度字段不可写（模拟 PATCH 被拒）"}}'; Headers = @{}; WriteOp = $false }
                    }
                    $patch = $null
                    try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
                    if ($null -eq $patch -or $patch -is [string] -or ($patch -is [System.Array])) {
                        return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"请求体不是 JSON 对象"}}'; Headers = @{}; WriteOp = $false }
                    }
                    foreach ($prop in $patch.PSObject.Properties) {
                        if ($Db.password_policy -is [System.Collections.IDictionary]) {
                            $Db.password_policy[$prop.Name] = $prop.Value
                        } elseif ($Db.password_policy.PSObject.Properties.Name -contains $prop.Name) {
                            $Db.password_policy.$($prop.Name) = $prop.Value
                        } else {
                            $Db.password_policy | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
                        }
                    }
                    return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
                }
                return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
            }
            if (-not $PolicyEnabledOnly) {
                return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
            }
            if ($Method -eq 'GET') {
                $enabled = $true
                if (($Db.PSObject.Properties.Name -contains 'policy_enabled') -and $null -ne $Db.policy_enabled) { $enabled = [bool]$Db.policy_enabled }
                $val = 'false'
                if ($enabled) { $val = 'true' }
                $body = '{"@odata.id":"' + $ppRoutePath + '","Id":"PasswordPolicy","Name":"Password Policy","Enabled":' + $val + '}'
                $ppHeaders = @{}
                if ($RequireIfMatchAccountService) { $ppHeaders = @{ 'ETag' = (Get-MockAccountEtag) } }
                return [pscustomobject]@{ Status = 200; Body = $body; Headers = $ppHeaders; WriteOp = $false }
            }
            if ($Method -eq 'PATCH') {
                $patch = $null
                try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
                if ($null -eq $patch -or $patch -is [string] -or -not ($patch.PSObject.Properties.Name -contains 'Enabled')) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"Enabled 缺失"}}'; Headers = @{}; WriteOp = $false }
                }
                # -RequireIfMatchAccountService：If-Match 必须与当前 ETag 完全一致（保留 W/ 与引号）；缺失/不一致 → 412
                if ($RequireIfMatchAccountService -and ([string]::IsNullOrWhiteSpace($IfMatchHeader) -or $IfMatchHeader -cne (Get-MockAccountEtag))) {
                    return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"If-Match 与当前 ETag 不一致"}}'; Headers = @{}; WriteOp = $false }
                }
                $newVal = 'false'
                if ([bool]$patch.Enabled) { $newVal = 'true' }
                $Db | Add-Member -NotePropertyName 'policy_enabled' -NotePropertyValue ([bool]$patch.Enabled) -Force
                $ppOkHeaders = @{}
                if ($RequireIfMatchAccountService) {
                    $script:MockAccountEtag = [int]$script:MockAccountEtag + 1
                    $ppOkHeaders = @{ 'ETag' = (Get-MockAccountEtag) }
                }
                return [pscustomobject]@{ Status = 200; Body = '{"Enabled":' + $newVal + '}'; Headers = $ppOkHeaders; WriteOp = $true }
            }
            return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
        }

        # AccountService / Accounts：Dell 账号集合直接位于 Managers/<id>/Accounts（iDRAC ManagerAccountCollection），
        # 其他品牌在根 AccountService/Accounts。
        $rootAsPath = '/redfish/v1/accountservice'
        $mgrAsPath = ($mgrDocBase + '/AccountService').ToLowerInvariant()
        $rootAccountsPath = '/redfish/v1/AccountService/Accounts'
        $mgrAccountsPath = $mgrDocBase + '/Accounts'
        $accountsDisplayPath = $rootAccountsPath
        if ($cfg.Brand -eq 'Dell') { $accountsDisplayPath = $mgrAccountsPath }
        $accountsBase = $accountsDisplayPath.ToLowerInvariant()

        if ($Method -eq 'GET' -and $lower -eq $rootAsPath) {
            if ($cfg.Brand -eq 'Dell') {
                return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
            }
            # Xorcore + -OemPasswordRule：附带 OpenBMC 常见复杂度位置 Oem.Public.PassWordRule（未加该开关不暴露 Oem）
            $oemPart = ''
            if ($cfg.Brand -eq 'Xorcore' -and $OemPasswordRule) {
                # 空安全：旧 state 可能缺 accountservice_oem / 为 null，用默认 PassWordRule=true 节点响应
                $oemSource = $null
                if (($Db.PSObject.Properties.Name -contains 'accountservice_oem') -and $null -ne $Db.accountservice_oem) {
                    $oemSource = $Db.accountservice_oem
                } else {
                    $oemSource = [ordered]@{ Public = [ordered]@{ PassWordRule = [ordered]@{ PasswordComplexityCheckEnabled = $true } } }
                }
                $oemJson = $oemSource | ConvertTo-Json -Depth 10 -Compress
                if (-not $oemJson) { $oemJson = '{}' }
                $oemPart = ',"Oem":' + $oemJson
            }
            $body = '{"@odata.id":"/redfish/v1/AccountService","Id":"AccountService","Name":"Account Service"' + $oemPart + ',"Accounts":{"@odata.id":"' + $rootAccountsPath + '"}}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        # Xorcore 品牌模式：PATCH /redfish/v1/AccountService 接受 Oem.<节点>.PassWordRule.<字段>（持久化到 state，
        # 响应带更新后的 Oem 供客户端写后读回）；-RejectComplexityPatch → 400；其它品牌仍走通用处理器
        if ($Method -eq 'PATCH' -and $lower -eq $rootAsPath -and $cfg.Brand -eq 'Xorcore') {
            if ($RejectComplexityPatch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.PatchRejected","message":"复杂度字段不可写（模拟 PATCH 被拒）"}}'; Headers = @{}; WriteOp = $false }
            }
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false } }
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch -or $patch -is [string] -or ($patch -is [System.Array])) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"请求体不是 JSON 对象"}}'; Headers = @{}; WriteOp = $false }
            }
            $patchedRule = $false
            if ($null -ne $patch.Oem) {
                foreach ($nodeProp in $patch.Oem.PSObject.Properties) {
                    $node = $nodeProp.Value
                    if ($null -eq $node -or -not ($node.PSObject.Properties.Name -contains 'PassWordRule')) { continue }
                    $rulePatch = $node.PassWordRule
                    if ($null -eq $rulePatch) { continue }
                    # 空安全：旧 state 可能没有 accountservice_oem / 该节点 / PassWordRule（或为 null），先确保节点存在
                    if (($Db.PSObject.Properties.Name -notcontains 'accountservice_oem') -or $null -eq $Db.accountservice_oem) {
                        $Db | Add-Member -NotePropertyName 'accountservice_oem' -NotePropertyValue ([pscustomobject]@{}) -Force
                    }
                    if (($Db.accountservice_oem.PSObject.Properties.Name -notcontains $nodeProp.Name) -or $null -eq $Db.accountservice_oem.$($nodeProp.Name)) {
                        $Db.accountservice_oem | Add-Member -NotePropertyName $nodeProp.Name -NotePropertyValue ([pscustomobject]@{ PassWordRule = [pscustomobject]@{} }) -Force
                    }
                    $stateNode = $Db.accountservice_oem.$($nodeProp.Name)
                    if (($stateNode.PSObject.Properties.Name -notcontains 'PassWordRule') -or $null -eq $stateNode.PassWordRule) {
                        $stateNode | Add-Member -NotePropertyName 'PassWordRule' -NotePropertyValue ([pscustomobject]@{}) -Force
                    }
                    foreach ($prop in $rulePatch.PSObject.Properties) {
                        $stateNode.PassWordRule | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
                    }
                    $patchedRule = $true
                }
            }
            if (-not $patchedRule) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"Oem.<节点>.PassWordRule 缺失"}}'; Headers = @{}; WriteOp = $false }
            }
            $oemJson = $Db.accountservice_oem | ConvertTo-Json -Depth 10 -Compress
            if (-not $oemJson) { $oemJson = '{}' }
            $body = '{"@odata.id":"/redfish/v1/AccountService","Id":"AccountService","Name":"Account Service","Oem":' + $oemJson + ',"Accounts":{"@odata.id":"' + $rootAccountsPath + '"}}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $true }
        }
        if ($Method -eq 'GET' -and $lower -eq $mgrAsPath) {
            if ($cfg.Brand -eq 'Dell') {
                return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
            }
            $body = '{"@odata.id":"' + $mgrDocBase + '/AccountService","Id":"AccountService","Name":"Account Service","Accounts":{"@odata.id":"' + $accountsDisplayPath + '"}}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        if ($lower -eq $accountsBase) {
            if ($Method -eq 'GET') {
                $accounts = @($Db.accounts)
                $members = @($accounts | ForEach-Object { [ordered]@{ '@odata.id' = ($accountsDisplayPath + '/' + $_.Id) } })
                $membersJson = ConvertTo-MockJsonArray -Items $members
                $body = '{"@odata.id":"' + $accountsDisplayPath + '","Name":"Accounts Collection","Members@odata.count":' + $accounts.Count + ',"Members":' + $membersJson + '}'
                return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
            }
            if ($Method -eq 'POST') {
                # 文档确认：Dell ManagerAccountCollection 只有 GET（创建走预置空槽 PATCH）；
                # Lenovo 5 版账号章节仅 GET/PATCH；Unknown 未确认。均拒绝 POST。
                if (@('Dell', 'Lenovo', 'Unknown') -contains $cfg.Brand) {
                    return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
                }
                $patch = $null
                try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
                if ($null -eq $patch) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false }
                }
                $oemLogin = ''
                if ($null -ne $patch.Oem -and $null -ne $patch.Oem.Hp -and $null -ne $patch.Oem.Hp.LoginName) {
                    $oemLogin = [string]$patch.Oem.Hp.LoginName
                }
                # HPE Gen9：标准 POST 缺 Oem.Hp.LoginName → 400；带 OEM LoginName → 201
                if ($cfg.Brand -eq 'HPE' -and [string]::IsNullOrWhiteSpace($oemLogin)) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Base.1.0.PropertyMissing","message":"Oem.Hp.LoginName 缺失"}}'; Headers = @{}; WriteOp = $false }
                }
                $userName = $patch.UserName
                if ([string]::IsNullOrWhiteSpace([string]$userName) -and -not [string]::IsNullOrWhiteSpace($oemLogin)) { $userName = $oemLogin }
                $accounts = @($Db.accounts)
                $maxId = 0
                foreach ($a in $accounts) {
                    $n = 0
                    if ([int]::TryParse([string]$a.Id, [ref]$n) -and $n -gt $maxId) { $maxId = $n }
                }
                $newAccount = [ordered]@{ Id = ($maxId + 1).ToString(); UserName = $userName; RoleId = $patch.RoleId; Enabled = $true }
                if ($patch.PSObject.Properties.Name -contains 'Password') { $newAccount['Password'] = $patch.Password }
                $Db.accounts = $accounts + @($newAccount)
                return [pscustomobject]@{ Status = 201; Body = ($newAccount | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
            }
            return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
        }
        if ($lower -match ('^' + [regex]::Escape($accountsBase) + '/[^/]+$')) {
            $id = ($Path -split '/')[-1]
            $target = @($Db.accounts) | Where-Object { [string]$_.Id -eq $id } | Select-Object -First 1
            if ($null -eq $target) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
            if ($Method -eq 'GET') {
                return [pscustomobject]@{ Status = 200; Body = ($target | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
            }
            if ($Method -eq 'PATCH') {
                $patch = $null
                try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
                if ($null -eq $patch) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false }
                }
                foreach ($prop in $patch.PSObject.Properties) {
                    if ($target -is [System.Collections.IDictionary]) {
                        $target[$prop.Name] = $prop.Value
                    } elseif ($target.PSObject.Properties.Name -contains $prop.Name) {
                        $target.$($prop.Name) = $prop.Value
                    } else {
                        $target | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
                    }
                }
                return [pscustomobject]@{ Status = 200; Body = ($target | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
            }
            return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
        }

        # 管理口 EthernetInterfaces / NetworkProtocol（统一资源解析与多品牌展示用）
        # 各品牌管理口形态（设计 §9.2）：HPE/Inspur=1，Lenovo=NIC/ToHost，Dell=iDRAC 长 Id，Huawei=MAC 形态 Id。
        $eiBase = $mgrDocBase + '/EthernetInterfaces'
        if ($Method -eq 'GET' -and $lower -eq $eiBase.ToLowerInvariant()) {
            $ids = @('1')
            if ($isLenovo) { $ids = @('NIC', 'ToHost') }
            elseif ($cfg.Brand -eq 'Dell') { $ids = @('iDRAC.Embedded.1-1-1') }
            elseif ($cfg.Brand -eq 'Huawei') { $ids = @('AC:4E:91:12:34:56') }
            $members = @($ids | ForEach-Object { [ordered]@{ '@odata.id' = $eiBase + '/' + $_ } })
            $membersJson = ConvertTo-MockJsonArray -Items $members
            $body = '{"@odata.id":"' + $eiBase + '","Name":"Ethernet Interfaces Collection","Members@odata.count":' + $ids.Count + ',"Members":' + $membersJson + '}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'GET' -and $lower -match ('^' + [regex]::Escape($eiBase.ToLowerInvariant()) + '/[^/]+$')) {
            $id = ($Path -split '/')[-1]
            # D3a：Xorcore（OpenBMC）真机管理口 Id 为 MAC 派生，只有集合里声明的 id 存在；
            # 读 eth1 这类写死名字应 404，用于证伪「读到假的管理口」。
            if ($cfg.Brand -eq 'Xorcore' -and $id -ne '1') {
                return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
            }
            $mac = 'AA:BB:CC:00:11:22'
            if ($cfg.Brand -eq 'HPE') { $mac = 'A0:B1:C2:D3:E4:01' }
            elseif ($cfg.Brand -eq 'Dell') { $mac = 'A0:B1:C2:D3:E4:02' }
            elseif ($cfg.Brand -eq 'Lenovo') { $mac = 'A0:B1:C2:D3:E4:03' }
            elseif ($cfg.Brand -eq 'Huawei') { $mac = 'A0:B1:C2:D3:E4:05' }
            elseif ($cfg.Brand -eq 'Inspur') { $mac = 'A0:B1:C2:D3:E4:06' }
            $doc = [ordered]@{
                '@odata.id'      = $eiBase + '/' + $id
                Id               = $id
                Name             = 'Ethernet Interface ' + $id
                MACAddress       = $mac
                SpeedMbps        = 1000
                InterfaceEnabled = $true
                IPv4Addresses    = @([ordered]@{ Address = '10.0.0.10'; AddressOrigin = 'Static'; Gateway = '10.0.0.1'; SubnetMask = '255.255.255.0' })
            }
            # HPE iLO：DHCPv4 OEM 配置（展示用）
            if ($cfg.Brand -eq 'HPE') {
                $doc['Oem'] = [ordered]@{ Hpe = [ordered]@{ DHCPv4 = [ordered]@{ Enabled = $false } } }
            }
            return [pscustomobject]@{ Status = 200; Body = ($doc | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'PATCH' -and $lower -match ('^' + [regex]::Escape($eiBase.ToLowerInvariant()) + '/[^/]+$')) {
            $id = ($Path -split '/')[-1]
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch -or $patch -is [string] -or ($patch -is [System.Array])) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"请求体不是 JSON 对象"}}'; Headers = @{}; WriteOp = $false }
            }
            $names = @($patch.PSObject.Properties.Name)
            if ($names.Count -ne 1 -or $names[0] -cne 'IPv4Addresses') {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"仅 IPv4Addresses 可写"}}'; Headers = @{}; WriteOp = $false }
            }
            $addrList = @($patch.IPv4Addresses)
            if ($addrList.Count -lt 1 -or $null -eq $addrList[0] -or -not (@($addrList[0].PSObject.Properties.Name) -contains 'AddressOrigin')) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"IPv4Addresses[0].AddressOrigin 缺失"}}'; Headers = @{}; WriteOp = $false }
            }
            $Db | Add-Member -NotePropertyName 'eth_patch_body' -NotePropertyValue ([string]$BodyText) -Force
            $Db | Add-Member -NotePropertyName 'eth_patch_id' -NotePropertyValue ([string]$id) -Force
            $doc = [ordered]@{
                '@odata.id'   = $eiBase + '/' + $id
                Id            = $id
                MACAddress    = 'A0:B1:C2:D3:E4:00'
                IPv4Addresses = $addrList
            }
            return [pscustomobject]@{ Status = 200; Body = ($doc | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
        }
        if ($Method -eq 'GET' -and $lower -eq (($mgrDocBase + '/NetworkProtocol').ToLowerInvariant())) {
            $doc = [ordered]@{
                '@odata.id' = $mgrDocBase + '/NetworkProtocol'
                Id          = 'NetworkProtocol'
                Name        = 'Network Protocol'
                IPMI        = [ordered]@{ ProtocolEnabled = $true }
                KVMIP       = [ordered]@{ ProtocolEnabled = $true }
            }
            return [pscustomobject]@{ Status = 200; Body = ($doc | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }

        # Reset（快照 Restore -Reboot 用）：各品牌动作路径均为 System.Actions/ComputerSystem.Reset
        $resetPath = ('/redfish/v1/systems/' + $cfg.SystemId + '/actions/computersystem.reset').ToLowerInvariant()
        if ($Method -eq 'POST' -and $lower -eq $resetPath) {
            $Db | Add-Member -NotePropertyName 'last_reset_body' -NotePropertyValue ([string]$BodyText) -Force
            return [pscustomobject]@{ Status = 204; Body = $null; Headers = @{}; WriteOp = $false }
        }

        return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # 非 H3C 机型（Bmc / BmcNoOem / Unknown）：真机没有 H3C HDM 私有 Web API，/api/* 统一 404 纯文本
    if ($FruGen -ne 'Legacy' -and $lower -like '/api/*') {
        return [pscustomobject]@{ Status = 404; Body = 'Not Found'; Headers = @{}; WriteOp = $false }
    }

    # ---- H3C HDM Web 私有 API（FRU）：gettoken / secure_session / fru / setfru / session ----
    # 先于 ProtectedAuthRequired 处理：网页 API 使用独立 Cookie + CSRF 鉴权，与 Redfish 认证模式无关。
    if ($Method -eq 'GET' -and $lower -eq '/api/gettoken') {
        if ($null -eq $script:MockAuthcodes) { $script:MockAuthcodes = New-Object System.Collections.ArrayList }
        $code = [guid]::NewGuid().ToString('N').Substring(0, 16)
        $encCode = [H3CBlowfish]::Encrypt($code, 24)
        [void]$script:MockAuthcodes.Add($encCode)
        return [pscustomobject]@{ Status = 200; Body = ('{"authcode":"' + $code + '"}'); Headers = @{}; WriteOp = $false }
    }
    if ($Method -eq 'POST' -and $lower -eq '/api/secure_session') {
        if ($null -eq $script:MockAuthcodes) { $script:MockAuthcodes = New-Object System.Collections.ArrayList }
        if ($null -eq $script:MockSessions) { $script:MockSessions = @{} }
        $fail = [pscustomobject]@{ Status = 200; Body = '{"ok":1,"error":"invalid credentials"}'; Headers = @{}; WriteOp = $false }
        $form = ConvertFrom-MockForm -Text $BodyText
        $encUser = [string]$form['username']
        $encPass = [string]$form['password']
        $encAuth = [string]$form['authcode']
        if (-not $encUser -or -not $encPass -or -not $encAuth) { return $fail }
        # 服务端独立用 Blowfish 加密 mock 凭据，逐字节验证客户端实现
        $expUser = [H3CBlowfish]::Encrypt($MockUser, 16)
        $expPass = [H3CBlowfish]::Encrypt($MockPass, 24)
        if ($encUser -cne $expUser -or $encPass -cne $expPass) { return $fail }
        $matchIdx = -1
        for ($i = 0; $i -lt $script:MockAuthcodes.Count; $i++) {
            if ([string]$script:MockAuthcodes[$i] -ceq $encAuth) { $matchIdx = $i; break }
        }
        if ($matchIdx -lt 0) { return $fail }
        $script:MockAuthcodes.RemoveAt($matchIdx)
        $sid = [guid]::NewGuid().ToString('N')
        $csrf = [guid]::NewGuid().ToString('N')
        $script:MockSessions[$sid] = $csrf
        # -WebCookieNoPath：不发 Path 属性（真实固件常见形态），验证客户端按「无 Path 视为根 /」补全
        $cookiePathAttr = if ($WebCookieNoPath) { '' } else { '; Path=/' }
        return [pscustomobject]@{ Status = 200; Body = ('{"ok":0,"CSRFToken":"' + $csrf + '"}'); Headers = @{ 'Set-Cookie' = "QSESSIONID=$sid$cookiePathAttr; HttpOnly" }; WriteOp = $false }
    }
    if ($Method -eq 'DELETE' -and $lower -eq '/api/session') {
        $sid = Get-MockCookieValue -CookieHeader $CookieHeader -Name 'QSESSIONID'
        if ($sid -and $null -ne $script:MockSessions -and $script:MockSessions.ContainsKey($sid)) {
            $script:MockSessions.Remove($sid)
        }
        return [pscustomobject]@{ Status = 204; Body = $null; Headers = @{ 'Set-Cookie' = 'QSESSIONID=; Path=/; Max-Age=0' }; WriteOp = $false }
    }
    if ($lower -eq '/api/fru' -or $lower -eq '/api/setfru') {
        if ($null -eq $script:MockSessions) { $script:MockSessions = @{} }
        $sid = Get-MockCookieValue -CookieHeader $CookieHeader -Name 'QSESSIONID'
        # 无有效会话 Cookie → 401；会话存在但 CSRF 缺失/不匹配 → 403
        if (-not $sid -or -not $script:MockSessions.ContainsKey($sid)) {
            return [pscustomobject]@{ Status = 401; Body = '{"error":"unauthorized"}'; Headers = @{}; WriteOp = $false }
        }
        if (-not $CsrfHeader -or [string]$script:MockSessions[$sid] -cne $CsrfHeader) {
            return [pscustomobject]@{ Status = 403; Body = '{"error":"csrf token invalid"}'; Headers = @{}; WriteOp = $false }
        }
        if ($lower -eq '/api/fru') {
            if ($Method -ne 'GET') { return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false } }
            # -FruProbeMode：给会话缓存失效判据测试用的三种「服务端会话已失效」形态
            if ($FruProbeMode -eq '401') {
                return [pscustomobject]@{ Status = 401; Body = '{"error":"unauthorized"}'; Headers = @{}; WriteOp = $false }
            }
            if ($FruProbeMode -eq 'LoginHtml') {
                $html = '<!DOCTYPE html><html><head><title>HDM Login</title></head><body><form id="login"></form></body></html>'
                return [pscustomobject]@{ Status = 200; Body = $html; Headers = @{ 'Content-Type' = 'text/html' }; WriteOp = $false }
            }
            if ($FruProbeMode -eq 'OkNegative') {
                return [pscustomobject]@{ Status = 200; Body = '{"ok":-1,"error":"session expired"}'; Headers = @{}; WriteOp = $false }
            }
            $items = @($Db.fru | Where-Object { $null -ne $_ })
            return [pscustomobject]@{ Status = 200; Body = (ConvertTo-MockJsonArray -Items $items -Depth 10); Headers = @{}; WriteOp = $false }
        }
        # POST /api/setfru：必须恰好提交 13 个键，值 ≤32 字符，asset_tag 非空
        if ($Method -ne 'POST') { return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false } }
        $bad = [pscustomobject]@{ Status = 400; Body = '{"ok":1,"error":"invalid fru payload"}'; Headers = @{}; WriteOp = $false }
        $obj = $null
        try { $obj = $BodyText | ConvertFrom-Json } catch { $obj = $null }
        if ($null -eq $obj) { return $bad }
        $required = @(
            'c_part_number_string', 'c_serial_number_string',
            'b_manufacturer_string', 'b_product_name_string', 'b_serial_number_string', 'b_part_number_string',
            'manufacturer_string', 'product_name_string', 'part_number_string', 'product_version_string',
            'serial_number_string', 'asset_tag_string', 'configuration_model_string'
        )
        $provided = @($obj.PSObject.Properties.Name)
        foreach ($k in $required) { if ($provided -notcontains $k) { return $bad } }
        foreach ($k in $provided) { if ($required -notcontains $k) { return $bad } }
        foreach ($k in $required) {
            $v = [string]$obj.$k
            if ($v.Length -gt 32) { return $bad }
        }
        if ([string]::IsNullOrWhiteSpace([string]$obj.asset_tag_string)) { return $bad }
        $entry = @($Db.fru | Where-Object { $null -ne $_ } | Select-Object -First 1)[0]
        if ($null -ne $entry) {
            $entry.chassis.part_number = [string]$obj.c_part_number_string
            $entry.chassis.serial_number = [string]$obj.c_serial_number_string
            $entry.board.manufacturer = [string]$obj.b_manufacturer_string
            $entry.board.product_name = [string]$obj.b_product_name_string
            $entry.board.serial_number = [string]$obj.b_serial_number_string
            $entry.board.part_number = [string]$obj.b_part_number_string
            $entry.product.manufacturer = [string]$obj.manufacturer_string
            $entry.product.product_name = [string]$obj.product_name_string
            $entry.product.part_number = [string]$obj.part_number_string
            $entry.product.product_version = [string]$obj.product_version_string
            $entry.product.serial_number = [string]$obj.serial_number_string
            $entry.product.asset_tag = [string]$obj.asset_tag_string
            $entry.product.configuration_model = [string]$obj.configuration_model_string
        }
        return [pscustomobject]@{ Status = 200; Body = '{"ok":0}'; Headers = @{}; WriteOp = $true }
    }

    # -ProtectedAuthRequired：模拟真机"根服务开放（200 不鉴权）+ 受保护资源必须 Session Token"。
    # 用于验证 Connect-HDM 不再把"根 200"误判为 Basic 认证成功：Basic 读受保护资源 401 →
    # 自动转 Session；密码错误则 Session 登录 401 → 脚本给出明确的"认证失败"提示。
    if ($ProtectedAuthRequired) {
        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/') {
            return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/","Id":"RootService","Name":"Root Service","RedfishVersion":"1.15.0"}'; Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'POST' -and $lower -eq '/redfish/v1/sessionservice/sessions') {
            $provided = ''
            if ($AuthHeader -match '^Basic\s+(.+)$') {
                try { $provided = [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($Matches[1].Trim())) } catch { $provided = '' }
            }
            if ($provided -eq 'admin:admin') {
                return [pscustomobject]@{ Status = 201; Body = '{"token":"testtoken"}'; Headers = @{ 'X-Auth-Token' = 'testtoken' }; WriteOp = $false }
            }
            return [pscustomobject]@{ Status = 401; Body = '{"error":{"code":"Mock.AuthFailed","message":"用户名或密码错误"}}'; Headers = @{}; WriteOp = $false }
        }
        if ($TokenHeader -ne 'testtoken') {
            return [pscustomobject]@{ Status = 401; Body = '{"error":{"code":"Security.1.0.AccessDeniedAUTFAIL","message":"Authentication failed"}}'; Headers = @{}; WriteOp = $false }
        }
    }

    # -BasicOldPw401AfterAdminReset：admin 密码 PATCH 重置后，仅新密码可访问，旧 Basic 凭据 → 401
    # （模拟 Basic 认证下重置 admin 密码后旧凭据失效；用于验证脚本重置后重新 Connect-HDM）
    if ($BasicOldPw401AfterAdminReset -and $Db.PSObject.Properties.Name -contains 'admin_password_reset' -and $Db.admin_password_reset) {
        $adminAcc = @($Db.accounts) | Where-Object { $_.UserName -eq 'admin' } | Select-Object -First 1
        $validPw = ''
        if ($null -ne $adminAcc -and $adminAcc.PSObject.Properties.Name -contains 'Password') { $validPw = [string]$adminAcc.Password }
        $provided = ''
        if ($AuthHeader -match '^Basic\s+(.+)$') {
            try { $provided = [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($Matches[1].Trim())) } catch { $provided = '' }
        }
        $pw = ''
        $parts = $provided -split ':', 2
        if ($parts.Count -ge 2) { $pw = $parts[1] }
        if ($pw -cne $validPw) {
            return [pscustomobject]@{ Status = 401; Body = '{"error":{"code":"Mock.AuthExpired","message":"Basic 凭据已失效（admin 密码已重置）"}}'; Headers = @{}; WriteOp = $false }
        }
    }

    # GET /redfish/v1/ —— Basic 200 / Session401 401
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/') {
        if ($AuthMode -eq 'Session401') {
            return [pscustomobject]@{ Status = 401; Body = $null; Headers = @{}; WriteOp = $false }
        }
        return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/","Id":"RootService","Name":"Root Service","RedfishVersion":"1.15.0"}'; Headers = @{}; WriteOp = $false }
    }

    # POST /redfish/v1/SessionService/Sessions → 201 + X-Auth-Token
    if ($Method -eq 'POST' -and $lower -eq '/redfish/v1/sessionservice/sessions') {
        return [pscustomobject]@{ Status = 201; Body = '{"token":"testtoken"}'; Headers = @{ 'X-Auth-Token' = 'testtoken' }; WriteOp = $false }
    }

    # GET /redfish/v1/SessionService → 会话服务配置（SessionTimeout，秒）
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/sessionservice') {
        return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/SessionService","Id":"SessionService","SessionTimeout":1800}'; Headers = @{}; WriteOp = $false }
    }

    # DELETE /redfish/v1/SessionService/Sessions/<id> → 204（登出，空体）
    if ($Method -eq 'DELETE' -and $lower -match '^/redfish/v1/sessionservice/sessions/[^/]+/?$') {
        return [pscustomobject]@{ Status = 204; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # 标准集合端点：品牌无关引导探测（GET /redfish/v1/Systems）与统一资源解析用。
    # 真机上所有品牌都提供这些集合；此前 Mock 只实现了成员端点。
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems') {
        $body = '{"@odata.id":"/redfish/v1/Systems","Name":"Systems Collection","Members@odata.count":1,"Members":[{"@odata.id":"/redfish/v1/Systems/1"}]}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/managers') {
        $body = '{"@odata.id":"/redfish/v1/Managers","Name":"Managers Collection","Members@odata.count":1,"Members":[{"@odata.id":"/redfish/v1/Managers/1"}]}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/managers/1') {
        $body = '{"@odata.id":"/redfish/v1/Managers/1","Id":"1","Name":"Manager","EthernetInterfaces":{"@odata.id":"/redfish/v1/Managers/1/EthernetInterfaces"},"NetworkProtocol":{"@odata.id":"/redfish/v1/Managers/1/NetworkProtocol"}}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/managers/1/ethernetinterfaces') {
        $body = '{"@odata.id":"/redfish/v1/Managers/1/EthernetInterfaces","Name":"Ethernet Interfaces Collection","Members@odata.count":2,"Members":[{"@odata.id":"/redfish/v1/Managers/1/EthernetInterfaces/eth0"},{"@odata.id":"/redfish/v1/Managers/1/EthernetInterfaces/eth1"}]}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
    }

    # GET /redfish/v1/Systems/1/Bios
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/bios') {
        $plainBiosHeaders = @{}
        if ($RequireIfMatch) { $plainBiosHeaders = @{ 'ETag' = (Get-MockBiosEtag) } }
        return [pscustomobject]@{ Status = 200; Body = ($Db.bios | ConvertTo-Json -Depth 20); Headers = $plainBiosHeaders; WriteOp = $false }
    }

    # ---- 新版 BMC（中科可控 XorcoreBMC / OpenBMC 风格）：Redfish FruInfo + ETag 条件写 ----
    # BmcNoOem：Systems/1 不提供 Oem.BMC.Fru 指针，仅 FruInfo 资源可用（验证结构插桩分支）
    if ($FruGen -eq 'Bmc' -or $FruGen -eq 'BmcNoOem') {
        # 兼容旧 StateFile：缺 fru_bmc / fru_etag 时按需补齐
        if ($Db.PSObject.Properties.Name -notcontains 'fru_etag') {
            $Db | Add-Member -NotePropertyName 'fru_etag' -NotePropertyValue 1609434379
        }
        if ($Db.PSObject.Properties.Name -notcontains 'fru_bmc') {
            $Db | Add-Member -NotePropertyName 'fru_bmc' -NotePropertyValue (Get-MockDefaultBmcFru)
        }
        $etag = 'W/"' + [string]$Db.fru_etag + '"'

        # GET /redfish/v1/Registries/OpenBMC：OpenBMC 底座注册表存在（真机实测 200；当前品牌识别已不依赖该注册表，仅为贴近真机响应）
        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/registries/openbmc') {
            return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/Registries/OpenBMC","Id":"OpenBMC","Name":"OpenBMC Registry","Registry":"OpenBMC"}'; Headers = @{}; WriteOp = $false }
        }

        # GET /redfish/v1/Systems/1/FruInfo：返回 Db 中的 FRU 文档
        if ($lower -eq '/redfish/v1/systems/1/fruinfo') {
            if ($Method -ne 'GET') { return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false } }
            return [pscustomobject]@{ Status = 200; Body = ($Db.fru_bmc | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }

        # GET / PATCH /redfish/v1/Systems/1
        if ($lower -eq '/redfish/v1/systems/1') {
            if ($Method -eq 'GET') {
                if ($FruGen -eq 'BmcNoOem') {
                    $body = '{"@odata.id":"/redfish/v1/Systems/1","Id":"1","Name":"Computer System","SerialNumber":"MOCK-BMC-SN"}'
                } else {
                    $body = '{"@odata.id":"/redfish/v1/Systems/1","Id":"1","Name":"Computer System","SerialNumber":"MOCK-BMC-SN","Oem":{"BMC":{"Fru":{"@odata.id":"/redfish/v1/Systems/1/FruInfo"}}}}'
                }
                return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{ 'ETag' = $etag }; WriteOp = $false }
            }
            if ($Method -eq 'PATCH') {
                # 只接受 If-Match 与当前 ETag 完全一致（保留 W/ 与引号）；缺失/不一致 → 412
                if (-not $IfMatchHeader -or $IfMatchHeader -cne $etag) {
                    return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"If-Match 与当前 ETag 不一致"}}'; Headers = @{}; WriteOp = $false }
                }
                $patch = $null
                try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
                if ($null -eq $patch -or $patch.PSObject.Properties.Name -notcontains 'AssetTag') {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"AssetTag 缺失"}}'; Headers = @{}; WriteOp = $false }
                }
                $assetTag = [string]$patch.AssetTag
                if ([string]::IsNullOrWhiteSpace($assetTag) -or [Text.Encoding]::UTF8.GetByteCount($assetTag) -gt 32) {
                    return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidAssetTag","message":"AssetTag 为空或超过 32 字节"}}'; Headers = @{}; WriteOp = $false }
                }
                # -FailFirstFruPatch412：第一次合法 PATCH 故意 412，验证客户端自动重试
                if ($FailFirstFruPatch412 -and -not $script:MockFru412Fired) {
                    $script:MockFru412Fired = $true
                    return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"模拟首次 ETag 冲突"}}'; Headers = @{}; WriteOp = $false }
                }
                $Db.fru_bmc.Product.AssetTag = $assetTag
                $Db.fru_etag = [int]$Db.fru_etag + 1
                return [pscustomobject]@{ Status = 200; Body = ($Db.fru_bmc | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
            }
            return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
        }
    }

    # ---- 结构残缺的新版 BMC：FruInfo 返回 200 但缺 Product/MainBoard 有效字段 ----
    # 用于验证：品牌结构校验判 Unknown；/api/fru 404 回退 FruInfo 时不得误标 RedfishBmc，应抛错说明结构不可用。
    if ($FruGen -eq 'BmcMalformed') {
        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/fruinfo') {
            return [pscustomobject]@{ Status = 200; Body = '{"Chassis":{"PartNumber":"MOCK-MALFORMED-CHASSIS-PN"},"Product":{},"MainBoard":{"SerialNumber":""}}'; Headers = @{}; WriteOp = $false }
        }
    }

    # GET /redfish/v1/Systems/1（ComputerSystem，含 SerialNumber，供 CSV 服务器标识）
    # Oem.BMC 让品牌识别把 Legacy Mock 判为 H3C（不含 Fru → 非 XorcoreBMC）。
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1') {
        return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/Systems/1","Id":"1","Name":"Computer System","SerialNumber":"210235A566526BN0006V","UUID":"00000000-0000-0000-0000-000000000001","Oem":{"BMC":{}}}'; Headers = @{}; WriteOp = $false }
    }

    # GET/PATCH /redfish/v1/Systems/1/Bios/Settings
    if ($lower -eq '/redfish/v1/systems/1/bios/settings') {
        if ($Method -eq 'GET') {
            # -NoSettingsAttributes：模拟真机"无待生效变更"场景——GET 200 但文档无 Attributes 字段
            # （真机 HDM 该场景返回文档缺 Attributes，脚本需容错为"无待生效值"，不得崩溃）
            if ($NoSettingsAttributes) {
                return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/Systems/1/Bios/Settings","Id":"Settings","Name":"Bios Settings"}'; Headers = @{}; WriteOp = $false }
            }
            # -FailSettingsOnSecondRead：首次 GET（脚本步骤 2 读初始待生效值）正常，
            # 第二次 GET（脚本步骤 8 读"待生效值汇总"）返回 500，模拟瞬时读取失败
            if ($FailSettingsOnSecondRead) {
                $cnt = 0
                if ($Db.PSObject.Properties.Name -contains 'settings_get_count') { $cnt = [int]$Db.settings_get_count }
                $cnt = $cnt + 1
                if ($Db.PSObject.Properties.Name -contains 'settings_get_count') {
                    $Db.settings_get_count = $cnt
                } else {
                    $Db | Add-Member -NotePropertyName 'settings_get_count' -NotePropertyValue $cnt
                }
                if ($cnt -ge 2) {
                    return [pscustomobject]@{ Status = 500; Body = '{"error":{"code":"Mock.SettingsReadFail","message":"模拟待生效值读取失败"}}'; Headers = @{}; WriteOp = $false }
                }
            }
            $plainSettingsHeaders = @{}
            if ($RequireIfMatch) { $plainSettingsHeaders = @{ 'ETag' = (Get-MockBiosEtag) } }
            return [pscustomobject]@{ Status = 200; Body = ($Db.settings | ConvertTo-Json -Depth 20); Headers = $plainSettingsHeaders; WriteOp = $false }
        }
        if ($Method -eq 'PATCH') {
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch -or $null -eq $patch.Attributes) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"Attributes 缺失"}}'; Headers = @{}; WriteOp = $false }
            }
            # -RequireIfMatch：If-Match 必须与当前 ETag 完全一致（保留 W/ 与引号）；缺失/不一致 → 412
            if ($RequireIfMatch -and ([string]::IsNullOrWhiteSpace($IfMatchHeader) -or $IfMatchHeader -cne (Get-MockBiosEtag))) {
                return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"If-Match 与当前 ETag 不一致"}}'; Headers = @{}; WriteOp = $false }
            }
            # 逐字段对照 db.allowed；值不在允许值内 → 400 PropertyValueNotInList
            foreach ($prop in $patch.Attributes.PSObject.Properties) {
                $name = $prop.Name
                $vals = Get-MockAllowed -Allowed $Db.allowed -Name $name
                if ($null -ne $vals) {
                    if ($vals -cnotcontains $prop.Value) {
                        $errBody = '{"error":{"@Message.ExtendedInfo":[{"Message":"The value ' + $prop.Value + ' for the property ' + $name + ' is not in the list of acceptable values.","MessageId":"Base.1.0.PropertyValueNotInList","MessageArgs":["' + $prop.Value + '","' + $name + '"]}]}}'
                        return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
                    }
                }
            }
            # 合法 → 合并进 db.settings
            $attrs = $Db.settings.Attributes
            foreach ($prop in $patch.Attributes.PSObject.Properties) {
                $attrs.$($prop.Name) = $prop.Value
            }
            # -RequireIfMatch：成功写入后 ETag 递增，响应带新 ETag（与品牌路径同语义）
            $plainOkHeaders = @{}
            if ($RequireIfMatch) {
                $script:MockBiosEtag = [int]$script:MockBiosEtag + 1
                $plainOkHeaders = @{ 'ETag' = (Get-MockBiosEtag) }
            }
            return [pscustomobject]@{ Status = 200; Body = ($Db.settings | ConvertTo-Json -Depth 20); Headers = $plainOkHeaders; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # /redfish/v1/Registries 集合、{id}（MessageRegistryFile 壳，Location 指向 .json）、{id}.json（注册表本体）
    # ——与真机一致：{id} 只是壳，注册表本体在 {id}.json
    if ($lower -eq '/redfish/v1/registries') {
        if ($NoRegistry) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
        $id = $Db.registry.Id
        $body = '{"@odata.id":"/redfish/v1/Registries","Name":"Registry Collection","Members@odata.count":1,"Members":[{"@odata.id":"/redfish/v1/Registries/' + $id + '"}]}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
    }
    if ($lower -match '^/redfish/v1/registries/[^/]+\.json$') {
        if ($NoRegistry) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
        return [pscustomobject]@{ Status = 200; Body = ($Db.registry | ConvertTo-Json -Depth 20); Headers = @{}; WriteOp = $false }
    }
    if ($lower -match '^/redfish/v1/registries/[^/]+/?$') {
        if ($NoRegistry) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
        $id = $Db.registry.Id
        $body = '{"@odata.id":"/redfish/v1/Registries/' + $id + '","@odata.type":"#MessageRegistryFile.v1_1_0.MessageRegistryFile","Id":"' + $id + '","Name":"' + $id + ' Registry","Languages":["en"],"Location":[{"Language":"en","Uri":"/redfish/v1/Registries/' + $id + '.json"}],"Registry":"' + $id + '"}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
    }

    # AccountService
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/accountservice') {
        # -OemPasswordRule：附带文档标准复杂度策略位置 Oem.Public.PassWordRule（不加则响应形态不变）
        $oemPart = ''
        if ($OemPasswordRule) {
            # 空安全：旧 state 可能缺 accountservice_oem / 为 null，用默认 PassWordRule=true 节点响应
            $oemSource = $null
            if (($Db.PSObject.Properties.Name -contains 'accountservice_oem') -and $null -ne $Db.accountservice_oem) {
                $oemSource = $Db.accountservice_oem
            } else {
                $oemSource = [ordered]@{ Public = [ordered]@{ PassWordRule = [ordered]@{ PasswordComplexityCheckEnabled = $true } } }
            }
            $oemJson = $oemSource | ConvertTo-Json -Depth 10 -Compress
            if (-not $oemJson) { $oemJson = '{}' }
            $oemPart = ',"Oem":' + $oemJson
        }
        # -RejectComplexityPatch：响应内嵌 PasswordPolicy 对象（字段存在但 PATCH 会被拒），用于测试候选 PATCH 失败回退
        if ($RejectComplexityPatch) {
            $body = '{"@odata.id":"/redfish/v1/AccountService","Id":"AccountService","Name":"Account Service"' + $oemPart + ',"PasswordPolicy":{"@odata.id":"/redfish/v1/AccountService/PasswordPolicy","Enabled":true},"Accounts":{"@odata.id":"/redfish/v1/AccountService/Accounts"}}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        $body = '{"@odata.id":"/redfish/v1/AccountService","Id":"AccountService","Name":"Account Service"' + $oemPart + ',"Accounts":{"@odata.id":"/redfish/v1/AccountService/Accounts"}}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
    }

    # PATCH /redfish/v1/AccountService：关闭复杂度（6W104 标准路径 Oem.Public.PassWordRule）
    if ($Method -eq 'PATCH' -and $lower -eq '/redfish/v1/accountservice') {
        if ($RejectComplexityPatch) {
            return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.PatchRejected","message":"复杂度字段不可写（模拟 PATCH 被拒）"}}'; Headers = @{}; WriteOp = $false }
        }
        # 未启用 -OemPasswordRule 时该端点不暴露 Oem 复杂度路径（保持旧有测试行为）
        if (-not $OemPasswordRule) {
            return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
        }
        if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false } }
        $patch = $BodyText | ConvertFrom-Json
        $rulePatch = $null
        if ($null -ne $patch -and $patch.PSObject.Properties.Name -contains 'Oem' -and $null -ne $patch.Oem -and
            $patch.Oem.PSObject.Properties.Name -contains 'Public' -and $null -ne $patch.Oem.Public -and
            $patch.Oem.Public.PSObject.Properties.Name -contains 'PassWordRule') {
            $rulePatch = $patch.Oem.Public.PassWordRule
        }
        if ($null -ne $rulePatch) {
            # 空安全：旧 state 可能没有 accountservice_oem / Public / PassWordRule（或为 null），先确保节点存在
            if (($Db.PSObject.Properties.Name -notcontains 'accountservice_oem') -or $null -eq $Db.accountservice_oem) {
                $Db | Add-Member -NotePropertyName 'accountservice_oem' -NotePropertyValue ([pscustomobject]@{ Public = [pscustomobject]@{ PassWordRule = [pscustomobject]@{} } }) -Force
            }
            if (($Db.accountservice_oem.PSObject.Properties.Name -notcontains 'Public') -or $null -eq $Db.accountservice_oem.Public) {
                $Db.accountservice_oem | Add-Member -NotePropertyName 'Public' -NotePropertyValue ([pscustomobject]@{ PassWordRule = [pscustomobject]@{} }) -Force
            }
            if (($Db.accountservice_oem.Public.PSObject.Properties.Name -notcontains 'PassWordRule') -or $null -eq $Db.accountservice_oem.Public.PassWordRule) {
                $Db.accountservice_oem.Public | Add-Member -NotePropertyName 'PassWordRule' -NotePropertyValue ([pscustomobject]@{}) -Force
            }
            foreach ($prop in $rulePatch.PSObject.Properties) {
                $Db.accountservice_oem.Public.PassWordRule | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
            }
        }
        # 空安全：state 缺 accountservice_oem 时回默认节点，避免序列化空值
        $oemSource = $null
        if (($Db.PSObject.Properties.Name -contains 'accountservice_oem') -and $null -ne $Db.accountservice_oem) {
            $oemSource = $Db.accountservice_oem
        } else {
            $oemSource = [ordered]@{ Public = [ordered]@{ PassWordRule = [ordered]@{ PasswordComplexityCheckEnabled = $true } } }
        }
        $oemJson = $oemSource | ConvertTo-Json -Depth 10 -Compress
        if (-not $oemJson) { $oemJson = '{}' }
        $body = '{"@odata.id":"/redfish/v1/AccountService","Id":"AccountService","Name":"Account Service","Oem":' + $oemJson + ',"Accounts":{"@odata.id":"/redfish/v1/AccountService/Accounts"}}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $true }
    }

    # Accounts 集合：GET / POST(201)
    if ($lower -eq '/redfish/v1/accountservice/accounts') {
        if ($Method -eq 'GET') {
            $accounts = @($Db.accounts)
            $members = @($accounts | ForEach-Object { [ordered]@{ '@odata.id' = "/redfish/v1/AccountService/Accounts/$($_.Id)" } })
            $membersJson = ConvertTo-MockJsonArray -Items $members
            $body = '{"@odata.id":"/redfish/v1/AccountService/Accounts","Name":"Accounts Collection","Members@odata.count":' + $accounts.Count + ',"Members":' + $membersJson + '}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'POST') {
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false } }
            $patch = $BodyText | ConvertFrom-Json
            # -EnforceAccountPolicy：模拟真机——创建账号必须带 Locked（布尔）字段，否则 400 PropertyValueTypeError
            if ($EnforceAccountPolicy -and $patch.PSObject.Properties.Name -notcontains 'Locked') {
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The value nil for the property #/Locked is of a different type than the property can accept.","MessageId":"Base.1.0.PropertyValueTypeError","RelatedProperties":["#/Locked"],"Resolution":"Correct the value for the property in the request body and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyValueTypeError","message":"The value nil for the property #/Locked is of a different type than the property can accept."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
            }
            $accounts = @($Db.accounts)
            $maxId = 0
            foreach ($a in $accounts) {
                $n = 0
                [void][int]::TryParse($a.Id, [ref]$n)
                if ($n -gt $maxId) { $maxId = $n }
            }
            $newAccount = [ordered]@{ Id = ($maxId + 1).ToString(); UserName = $patch.UserName; RoleId = $patch.RoleId; Enabled = $true }
            if ($patch.PSObject.Properties.Name -contains 'Password') {
                # -EnforceAccountPolicy：密码长度下限校验（真机 400 PropertyValueFormatError）
                if ($EnforceAccountPolicy -and ([string]$patch.Password).Length -lt [int]$Db.password_policy.MinPasswordLength) {
                    $len = ([string]$patch.Password).Length
                    $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept.","MessageId":"Base.1.0.PropertyValueFormatError","RelatedProperties":["#/Password"],"Resolution":"Correct the value for the property in the request body and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyValueFormatError","message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept."}}'
                    return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
                }
                # -EnforceComplexity：复杂度仍开启且密码过于简单（无大写、无特殊字符）→ 400
                if ($EnforceComplexity -and (Test-MockComplexityEnabled -Db $Db -UseOemRule ([bool]$OemPasswordRule)) -and
                    ([string]$patch.Password) -cnotmatch '[A-Z]' -and ([string]$patch.Password) -notmatch '[^A-Za-z0-9]') {
                    $errBody = '{"error":{"code":"Mock.PasswordComplexity","message":"The password does not meet password complexity requirements."}}'
                    return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
                }
                $newAccount['Password'] = $patch.Password
            }
            if ($patch.PSObject.Properties.Name -contains 'Locked') { $newAccount['Locked'] = $patch.Locked }
            $Db.accounts = $accounts + @($newAccount)
            $body = $newAccount | ConvertTo-Json -Depth 10
            return [pscustomobject]@{ Status = 201; Body = $body; Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # GET/PATCH /redfish/v1/AccountService/Accounts/{id}
    if ($lower -match '^/redfish/v1/accountservice/accounts/[^/]+$') {
        $id = ($Path -split '/')[-1]
        if ($Method -eq 'GET') {
            $target = @($Db.accounts) | Where-Object { $_.Id -eq $id }
            if ($null -eq $target) {
                return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
            }
            return [pscustomobject]@{ Status = 200; Body = ($target | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'PATCH') {
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false } }
            $patch = $BodyText | ConvertFrom-Json
            $target = @($Db.accounts) | Where-Object { $_.Id -eq $id }
            if ($null -eq $target) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
            # 真机行为：重置密码（PATCH Password）必须同时带 RoleId，否则 400 PropertyMissing（现场实测）
            if ($patch.PSObject.Properties.Name -contains 'Password' -and $patch.PSObject.Properties.Name -notcontains 'RoleId') {
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The property RoleId is a required property and must be included in the request.","MessageArgs":["RoleId"],"MessageId":"Base.1.0.PropertyMissing","RelatedProperties":["RoleId"],"Resolution":"Ensure that the property is in the request body and has a valid value and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyMissing","message":"The property RoleId is a required property and must be included in the request."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
            }
            # -EnforceAccountPolicy：重置密码时长度下限校验（真机 400 PropertyValueFormatError）
            if ($EnforceAccountPolicy -and $patch.PSObject.Properties.Name -contains 'Password' -and ([string]$patch.Password).Length -lt [int]$Db.password_policy.MinPasswordLength) {
                $len = ([string]$patch.Password).Length
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept.","MessageId":"Base.1.0.PropertyValueFormatError","RelatedProperties":["#/Password"],"Resolution":"Correct the value for the property in the request body and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyValueFormatError","message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
            }
            # -EnforceComplexity：复杂度仍开启且密码过于简单（无大写、无特殊字符）→ 400
            if ($EnforceComplexity -and $patch.PSObject.Properties.Name -contains 'Password' -and (Test-MockComplexityEnabled -Db $Db -UseOemRule ([bool]$OemPasswordRule)) -and
                ([string]$patch.Password) -cnotmatch '[A-Z]' -and ([string]$patch.Password) -notmatch '[^A-Za-z0-9]') {
                $errBody = '{"error":{"code":"Mock.PasswordComplexity","message":"The password does not meet password complexity requirements."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
            }
            foreach ($prop in $patch.PSObject.Properties) {
                if ($target.PSObject.Properties.Name -contains $prop.Name) {
                    $target.$($prop.Name) = $prop.Value
                } else {
                    # PSCustomObject 不能直接赋值新属性（如账号 PATCH Password），用 Add-Member 补上
                    $target | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
                }
            }
            # 重置密码（-BasicOldPw401AfterAdminReset 用）：记 flag，重置后旧凭据失效
            if ($patch.PSObject.Properties.Name -contains 'Password') {
                if ($Db.PSObject.Properties.Name -contains 'admin_password_reset') { $Db.admin_password_reset = $true }
                else { $Db | Add-Member -NotePropertyName 'admin_password_reset' -NotePropertyValue $true }
            }
            $body = $target | ConvertTo-Json -Depth 10
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # PasswordPolicy：-NoComplexity → 404；-RejectComplexityPatch → PATCH 400（GET 正常）
    # -RequireIfMatchAccountService：GET 响应带 ETag；PATCH 需 If-Match 与当前 ETag 一致（缺/错→412，成功递增）
    if ($lower -eq '/redfish/v1/accountservice/passwordpolicy') {
        if ($NoComplexity) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
        if ($Method -eq 'GET') {
            $ppHeaders = @{}
            if ($RequireIfMatchAccountService) { $ppHeaders = @{ 'ETag' = (Get-MockAccountEtag) } }
            return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = $ppHeaders; WriteOp = $false }
        }
        if ($Method -eq 'PATCH') {
            if ($RejectComplexityPatch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.PatchRejected","message":"复杂度字段不可写（模拟 PATCH 被拒）"}}'; Headers = @{}; WriteOp = $false }
            }
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false } }
            # -RequireIfMatchAccountService：If-Match 必须与当前 ETag 完全一致（保留 W/ 与引号）；缺失/不一致 → 412
            if ($RequireIfMatchAccountService -and ([string]::IsNullOrWhiteSpace($IfMatchHeader) -or $IfMatchHeader -cne (Get-MockAccountEtag))) {
                return [pscustomobject]@{ Status = 412; Body = '{"error":{"code":"Base.1.0.PreconditionFailed","message":"If-Match 与当前 ETag 不一致"}}'; Headers = @{}; WriteOp = $false }
            }
            $patch = $BodyText | ConvertFrom-Json
            foreach ($prop in $patch.PSObject.Properties) {
                $Db.password_policy.$($prop.Name) = $prop.Value
            }
            $ppOkHeaders = @{}
            if ($RequireIfMatchAccountService) {
                $script:MockAccountEtag = [int]$script:MockAccountEtag + 1
                $ppOkHeaders = @{ 'ETag' = (Get-MockAccountEtag) }
            }
            return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = $ppOkHeaders; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # Reset → 204
    if ($Method -eq 'POST' -and $lower -eq '/redfish/v1/systems/1/actions/computersystem.reset') {
        $script:MockAccountEtag = 1
        return [pscustomobject]@{ Status = 204; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # eth0 / eth1：GET / PATCH（eth0 仅 GET 供核对脚本用）
    if ($lower -eq '/redfish/v1/managers/1/ethernetinterfaces/eth0') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.eth0 | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }
    if ($lower -eq '/redfish/v1/managers/1/ethernetinterfaces/eth1') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.eth1 | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'PATCH') {
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false } }
            $patch = $BodyText | ConvertFrom-Json
            # 真机行为：切换 DHCP 的 PATCH 只允许 AddressOrigin；若同时带地址字段
            # （Address/Gateway/SubnetMask）→ 400 IPMI.1.0.DHCPEnabled（现场实测）
            if ($patch.PSObject.Properties.Name -contains 'IPv4Addresses') {
                $p0 = $patch.IPv4Addresses[0]
                if ($p0.AddressOrigin -ieq 'DHCP' -and
                    ($p0.PSObject.Properties.Name -contains 'Address' -or
                     $p0.PSObject.Properties.Name -contains 'Gateway' -or
                     $p0.PSObject.Properties.Name -contains 'SubnetMask')) {
                    $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"/redfish/v1/$metadata#Message.v1_0_5.Message","Message":"DHCPv4 enabled","MessageId":"IPMI.1.0.DHCPEnabled","Resolution":"Disable DHCP to perform this operation","Severity":"Warning"}],"code":"IPMI.1.0.DHCPEnabled","message":"DHCPv4 enabled"}}'
                    return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{}; WriteOp = $false }
                }
            }
            foreach ($prop in $patch.PSObject.Properties) {
                if ($prop.Name -eq 'IPv4Addresses') {
                    # 深度合并：保留未提供的地址字段（如 Address/Gateway/SubnetMask 原值）
                    $src = @($patch.IPv4Addresses)
                    $out = @()
                    for ($k = 0; $k -lt $src.Count; $k++) {
                        $base = @{}
                        if ($Db.eth1.IPv4Addresses -and $k -lt @($Db.eth1.IPv4Addresses).Count) {
                            foreach ($p in @($Db.eth1.IPv4Addresses)[$k].PSObject.Properties) { $base[$p.Name] = $p.Value }
                        }
                        foreach ($p in $src[$k].PSObject.Properties) { $base[$p.Name] = $p.Value }
                        $out += [pscustomobject]$base
                    }
                    $Db.eth1.IPv4Addresses = $out
                } else {
                    $Db.eth1.$($prop.Name) = $prop.Value
                }
            }
            return [pscustomobject]@{ Status = 200; Body = ($Db.eth1 | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # NetworkProtocol：GET / PATCH（核对脚本 ikvm/ipmi_lan_access 用；PATCH 合并 ProtocolEnabled）
    if ($lower -eq '/redfish/v1/managers/1/networkprotocol') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.networkprotocol | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'PATCH') {
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false }
            }
            foreach ($prop in $patch.PSObject.Properties) {
                if ($Db.networkprotocol.PSObject.Properties.Name -contains $prop.Name) {
                    $Db.networkprotocol.$($prop.Name) = $prop.Value
                }
            }
            return [pscustomobject]@{ Status = 200; Body = ($Db.networkprotocol | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # 存储：Storages 集合 / 首成员 / Volumes（核对脚本 HBA 判定用）
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/storages') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.storages | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/storages/1') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.storage1 | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/storages/1/volumes') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.volumes | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
    }

    # ---- 测试 harness 专用端点（验证传输层语义，不属于 Redfish 契约）----
    # 3xx 不跟随：期望客户端原样返回 302，且不产生对 Location 的二次请求。
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/_mock/redirect') {
        return [pscustomobject]@{ Status = 302; Body = $null; Headers = @{ 'Location' = '/redfish/v1/' }; WriteOp = $false }
    }
    # 慢响应：请求 ?sec=N，N 秒后返回 200（N 上限 60），用于超时用例（默认不跑，H3C_TEST_SLOW=1 才执行）。
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/_mock/slow') {
        $sec = 1
        if ($Query -match '(?:^|[?&])sec=(\d+)') { $sec = [int]$Matches[1] }
        if ($sec -gt 60) { $sec = 60 }
        if ($sec -lt 0) { $sec = 0 }
        Start-Sleep -Seconds $sec
        return [pscustomobject]@{ Status = 200; Body = ('{"Slept":' + $sec + '}'); Headers = @{}; WriteOp = $false }
    }

    return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
}

# ---- 最小 TLS 服务（独立运行时调用，-TlsOnly）----

# 目的：验证客户端「放行自签证书」（等价 curl -k）。HttpListener 不支持 https + 自签证书，
# 因此用 TcpListener + SslStream 起一个只回固定 JSON 的最小服务：顺序处理 -RequestCount 个请求后退出。
# 只解析请求行/请求头（用例只发 GET，不带 body），响应头固定 Content-Type/Content-Length/ETag/Connection: close。
function Start-TlsMockServer {
    param(
        [int]$Port,
        [string]$CertThumbprint,
        [int]$RequestCount = 2
    )
    $cert = Get-Item -LiteralPath ("Cert:\CurrentUser\My\" + $CertThumbprint) -ErrorAction SilentlyContinue
    if ($null -eq $cert) { throw "找不到证书（Cert:\CurrentUser\My\$CertThumbprint）" }
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
    try {
        $listener.Start()
    } catch {
        Write-Error "TLS 监听启动失败：$($_.Exception.Message)"
        exit 1
    }
    Write-Output "TLS MOCK READY port=$Port"
    $served = 0
    try {
        while ($served -lt $RequestCount) {
            $client = $listener.AcceptTcpClient()
            $ssl = $null
            try {
                $ssl = New-Object System.Net.Security.SslStream($client.GetStream(), $false)
                $ssl.AuthenticateAsServer($cert, $false, [System.Security.Authentication.SslProtocols]::Tls12, $false)
                # 读到空行为止（请求头结束）
                $ms = New-Object System.IO.MemoryStream
                $buf = New-Object byte[] 8192
                while ($true) {
                    $n = $ssl.Read($buf, 0, $buf.Length)
                    if ($n -le 0) { break }
                    $ms.Write($buf, 0, $n)
                    if ([Text.Encoding]::ASCII.GetString($ms.ToArray()).Contains("`r`n`r`n")) { break }
                }
                $reqLines = [Text.Encoding]::ASCII.GetString($ms.ToArray()) -split "`r`n"
                $reqPath = '/'
                if ($reqLines.Count -gt 0) {
                    $parts = $reqLines[0] -split ' '
                    if ($parts.Count -ge 2) { $reqPath = $parts[1] }
                }
                $respBody = '{"Oem":{"TlsMock":"ok"},"@odata.id":"' + $reqPath + '"}'
                $respBytes = [Text.Encoding]::UTF8.GetBytes($respBody)
                $resp = "HTTP/1.1 200 OK`r`n" +
                        "Content-Type: application/json`r`n" +
                        "Content-Length: $($respBytes.Length)`r`n" +
                        "ETag: W/`"tls`"`r`n" +
                        "Connection: close`r`n`r`n" + $respBody
                $rb = [Text.Encoding]::UTF8.GetBytes($resp)
                $ssl.Write($rb, 0, $rb.Length)
                $ssl.Flush()
                $served++
            } catch {
                # 失败不要直接退出：客户端可能提前断开（如超时用例），下一个请求仍要能服务
                [Console]::Error.WriteLine("TLS MOCK 请求处理失败：$($_.Exception.Message)")
            } finally {
                if ($null -ne $ssl) { $ssl.Dispose() }
                $client.Close()
            }
        }
    } finally {
        $listener.Stop()
    }
}

# ---- 服务器主循环（独立运行时调用）----

function Start-MockServer {
    param(
        [int]$Port,
        [string]$StateFile,
        [string]$LogFile,
        [string]$AuthMode,
        [bool]$NoRegistry,
        [bool]$NoComplexity,
        [bool]$RejectComplexityPatch,
        [bool]$FailSettingsOnSecondRead,
        [bool]$BasicOldPw401AfterAdminReset,
        [bool]$NoSettingsAttributes,
        [bool]$ProtectedAuthRequired,
        [bool]$EnforceAccountPolicy,
        [bool]$OemPasswordRule,
        [bool]$EnforceComplexity,
        [string]$FruGen = 'Legacy',
        [string]$Brand = '',
        [bool]$FailFirstFruPatch412,
        [bool]$FailFirstBiosPatch412,
        [bool]$RequireIfMatch,
        [bool]$RequireIfMatchAccountService,
        [string]$FailDellJobFor = '',
        [string]$ExtraRootOemKey = '',
        [string]$ExtraManagerOemKey = '',
        [bool]$PolicyEnabledOnly,
        [string]$FruProbeMode = '',
        [bool]$WebCookieNoPath,
        [string]$User = 'admin',
        [string]$Pass = 'admin',
        # 每个请求先睡这么久再处理（毫秒）：给「动作耗时 > 空闲超时」用例构造长动作，默认 0 = 无延迟
        [int]$DelayMs = 0
    )
    if (-not (Test-Path $StateFile)) { throw "StateFile 不存在：$StateFile" }
    if (-not ('H3CBlowfish' -as [type])) { Initialize-H3CBlowfish }
    $db = Get-Content -Path $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Initialize-MockBrandAccountSlots -Db $db -Brand $Brand
    # -Brand Xorcore：用样本覆盖 BIOS 属性/注册表 id 与允许值；BIOS ETag 为本进程会话态
    if ($Brand -eq 'Xorcore') { Initialize-MockXorcoreBios -Db $db }
    $script:MockBiosEtag = 1
    $script:MockAccountEtag = 1
    # 内存会话表：QSESSIONID → CSRFToken；已下发 authcode 密文列表
    $script:MockSessions = @{}
    $script:MockAuthcodes = New-Object System.Collections.ArrayList
    $script:MockFru412Fired = $false
    $script:MockFailFirstBiosPatchUsed = $false

    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add("http://127.0.0.1:$Port/")
    try {
        $listener.Start()
    } catch {
        Write-Error "HttpListener 启动失败：$($_.Exception.Message)"
        exit 1
    }
    Write-Output "MOCK READY port=$Port auth=$AuthMode"

    try {
        while ($true) {
            $ctx = $listener.GetContext()
            $req = $ctx.Request
            $res = $ctx.Response
            $method = $req.HttpMethod
            $path = $req.Url.AbsolutePath
            $bodyText = ''
            if ($req.HasEntityBody) {
                $reader = New-Object System.IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
                $bodyText = $reader.ReadToEnd()
                $reader.Dispose()
            }

            # ---- 测试 harness 专用复位端点：POST /redfish/v1/_mock/reset ----
            # 供 Start-Mock 复用进程时调用：重建初始 StateFile、重载内存 $db、清空 LogFile、
            # 重置内存会话表/authcode/FRU412 标志。该请求本身不写 LogFile（避免污染日志计数断言）。
            if ($method -eq 'POST' -and $path.ToLowerInvariant() -eq '/redfish/v1/_mock/reset') {
                try {
                    Set-MockDb -Path $StateFile
                    $db = Get-Content -Path $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
                    Initialize-MockBrandAccountSlots -Db $db -Brand $Brand
                    if ($Brand -eq 'Xorcore') { Initialize-MockXorcoreBios -Db $db }
                    $script:MockBiosEtag = 1
                    $script:MockAccountEtag = 1
                    $script:MockSessions = @{}
                    $script:MockAuthcodes = New-Object System.Collections.ArrayList
                    $script:MockFru412Fired = $false
                    $script:MockFailFirstBiosPatchUsed = $false
                    [System.IO.File]::WriteAllText($LogFile, '')
                    $res.StatusCode = 204
                    $res.ContentLength64 = 0
                } catch {
                    # reset 失败：返回 500 并带诊断（204 正常路径不受影响）。
                    # 诊断双写：服务进程 stdout（Start-Mock 重定向为 $script:MockStdOut 文件）+ 响应体。
                    $errMsg = $_.Exception.Message
                    [Console]::Out.WriteLine("MOCK RESET FAILED: $errMsg")
                    $errBody = '{"error":{"code":"Mock.ResetFailed","message":"' + ($errMsg -replace '"', '\"') + '"}}'
                    $errBytes = [Text.Encoding]::UTF8.GetBytes($errBody)
                    $res.StatusCode = 500
                    $res.ContentType = 'application/json'
                    $res.ContentLength64 = $errBytes.Length
                    try { $res.OutputStream.Write($errBytes, 0, $errBytes.Length) } catch { }
                }
                $res.Close()
                continue
            }

            $status = 404
            $body = $null
            $extraHeaders = @{}
            $writeOp = $false
            # 人为延迟（-DelayMs）：只给「动作耗时 > 空闲超时」用例构造长动作，默认 0 = 不延迟
            if ($DelayMs -gt 0) { Start-Sleep -Milliseconds $DelayMs }
            try {
                $authHeader = ''
                if ($null -ne $req.Headers['Authorization']) { $authHeader = [string]$req.Headers['Authorization'] }
                $tokenHeader = ''
                if ($null -ne $req.Headers['X-Auth-Token']) { $tokenHeader = [string]$req.Headers['X-Auth-Token'] }
                $cookieHeader = ''
                if ($null -ne $req.Headers['Cookie']) { $cookieHeader = [string]$req.Headers['Cookie'] }
                $csrfHeader = ''
                if ($null -ne $req.Headers['X-CSRFTOKEN']) { $csrfHeader = [string]$req.Headers['X-CSRFTOKEN'] }
                $ifMatchHeader = ''
                if ($null -ne $req.Headers['If-Match']) { $ifMatchHeader = [string]$req.Headers['If-Match'] }
                $r = Resolve-MockRoute -Method $method -Path $path -BodyText $bodyText -Db $db `
                    -AuthMode $AuthMode -NoRegistry:$NoRegistry -NoComplexity:$NoComplexity -RejectComplexityPatch:$RejectComplexityPatch `
                    -FailSettingsOnSecondRead:$FailSettingsOnSecondRead -BasicOldPw401AfterAdminReset:$BasicOldPw401AfterAdminReset -NoSettingsAttributes:$NoSettingsAttributes -ProtectedAuthRequired:$ProtectedAuthRequired -EnforceAccountPolicy:$EnforceAccountPolicy -OemPasswordRule:$OemPasswordRule -EnforceComplexity:$EnforceComplexity -FruGen $FruGen -Brand $Brand -FailFirstFruPatch412:$FailFirstFruPatch412 -FailFirstBiosPatch412:$FailFirstBiosPatch412 -RequireIfMatch:$RequireIfMatch -RequireIfMatchAccountService:$RequireIfMatchAccountService -FailDellJobFor $FailDellJobFor -ExtraRootOemKey $ExtraRootOemKey -ExtraManagerOemKey $ExtraManagerOemKey -PolicyEnabledOnly:$PolicyEnabledOnly -IfMatchHeader $ifMatchHeader -AuthHeader $authHeader -TokenHeader $tokenHeader `
                    -CookieHeader $cookieHeader -CsrfHeader $csrfHeader -MockUser $User -MockPass $Pass -FruProbeMode $FruProbeMode `
                    -WebCookieNoPath:$WebCookieNoPath `
                    -Query ([string]$req.Url.Query)
                $status = $r.Status
                $body = $r.Body
                $extraHeaders = $r.Headers
                $writeOp = $r.WriteOp
            } catch {
                $status = 500
                $body = '{"error":{"code":"Mock.InternalError","message":"' + ($_.Exception.Message -replace '"', '\"') + '"}}'
            }
            # 日志：每个请求一行 METHOD PATH STATUS
            Add-Content -Path $LogFile -Value "$method $path $status" -Encoding UTF8
            # 写操作先持久化 StateFile，再响应
            if ($writeOp) {
                $db | ConvertTo-Json -Depth 20 | Set-Content -Path $StateFile -Encoding UTF8
            }
            $res.StatusCode = $status
            foreach ($h in $extraHeaders.Keys) {
                # AppendHeader 支持 Set-Cookie 等受限响应头，且对既有 X-Auth-Token 行为一致
                $res.AppendHeader($h, [string]$extraHeaders[$h])
            }
            if ($null -ne $body) {
                $bytes = [Text.Encoding]::UTF8.GetBytes([string]$body)
                $res.ContentType = 'application/json'
                $res.ContentLength64 = $bytes.Length
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
            }
            $res.Close()
        }
    } finally {
        $listener.Stop()
    }
}

# ---- 独立运行（-File 执行）时启动服务器；被 dot-source 时仅导出辅助函数 ----
$isDotSourced = ($MyInvocation.InvocationName -eq '.')
if ($isDotSourced) {
    # dot-source 时 param 变量会带 ValidateSet 属性泄漏进调用方脚本作用域，
    # 删除它们以免污染共享的 $script:AuthMode 等变量
    Remove-Variable -Name Port, StateFile, LogFile, AuthMode, User, Pass, NoRegistry, NoComplexity, RejectComplexityPatch, FailSettingsOnSecondRead, BasicOldPw401AfterAdminReset, NoSettingsAttributes, ProtectedAuthRequired, EnforceAccountPolicy, OemPasswordRule, EnforceComplexity, FruGen, Brand, FailFirstFruPatch412, FailFirstBiosPatch412, RequireIfMatch, RequireIfMatchAccountService, FailDellJobFor, ExtraRootOemKey, ExtraManagerOemKey, PolicyEnabledOnly, FruProbeMode, WebCookieNoPath, TlsOnly, TlsPort, TlsCertThumbprint, TlsRequestCount -Scope Script -ErrorAction SilentlyContinue
} else {
    if ($TlsOnly) {
        # 最小 TLS 模式：不读写 StateFile/LogFile，也不需要 HttpListener
        if ($TlsPort -le 0) { throw '缺少 -TlsPort 参数' }
        if ([string]::IsNullOrWhiteSpace($TlsCertThumbprint)) { throw '缺少 -TlsCertThumbprint 参数' }
        Start-TlsMockServer -Port $TlsPort -CertThumbprint $TlsCertThumbprint -RequestCount $TlsRequestCount
    } else {
        if (-not $StateFile) { throw '缺少 -StateFile 参数' }
        if (-not $LogFile) { throw '缺少 -LogFile 参数' }
        # 复用公共库的 Blowfish 实现验证客户端加密（dot-source 不会启动任何服务器）。
        # 注意：库顶层会初始化 $script:AuthMode/$script:Base 等变量，与本脚本同作用域，需先保存再恢复。
        $savedAuthMode = $AuthMode
        . (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')
        Initialize-H3CBlowfish
        $AuthMode = $savedAuthMode
        Start-MockServer -Port $Port -StateFile $StateFile -LogFile $LogFile -AuthMode $AuthMode `
            -NoRegistry:$NoRegistry -NoComplexity:$NoComplexity -RejectComplexityPatch:$RejectComplexityPatch -FailSettingsOnSecondRead:$FailSettingsOnSecondRead -BasicOldPw401AfterAdminReset:$BasicOldPw401AfterAdminReset -NoSettingsAttributes:$NoSettingsAttributes -ProtectedAuthRequired:$ProtectedAuthRequired -EnforceAccountPolicy:$EnforceAccountPolicy -OemPasswordRule:$OemPasswordRule -EnforceComplexity:$EnforceComplexity -FruGen $FruGen -Brand $Brand -FailFirstFruPatch412:$FailFirstFruPatch412 -FailFirstBiosPatch412:$FailFirstBiosPatch412 -RequireIfMatch:$RequireIfMatch -RequireIfMatchAccountService:$RequireIfMatchAccountService -FailDellJobFor $FailDellJobFor -ExtraRootOemKey $ExtraRootOemKey -ExtraManagerOemKey $ExtraManagerOemKey -PolicyEnabledOnly:$PolicyEnabledOnly -User $User -Pass $Pass -FruProbeMode $FruProbeMode -WebCookieNoPath:$WebCookieNoPath -DelayMs $DelayMs
    }
}
