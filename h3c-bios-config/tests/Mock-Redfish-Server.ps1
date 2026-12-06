# tests/Mock-Redfish-Server.ps1
# H3C R4930 G5 HDM Redfish 本地 Mock 服务器（PowerShell HttpListener，后台进程运行）
#
# 独立运行（后台进程）：
#   powershell -NoProfile -ExecutionPolicy Bypass -File Mock-Redfish-Server.ps1
#     -Port 19080 -StateFile <json> -LogFile <txt> [-AuthMode Basic|Session401] [-NoRegistry] [-NoComplexity] [-RejectComplexityPatch] [-FailSettingsOnSecondRead] [-BasicOldPw401AfterAdminReset] [-NoSettingsAttributes] [-ProtectedAuthRequired]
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
#   GET  /redfish/v1/AccountService /AccountService/Accounts
#   GET  /redfish/v1/AccountService/Accounts/{id}
#   POST /redfish/v1/AccountService/Accounts 201；PATCH /AccountService/Accounts/{id} 200
#   GET/PATCH /redfish/v1/AccountService/PasswordPolicy  -NoComplexity→404；-RejectComplexityPatch→PATCH 400
#   POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204
#   GET/PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1 200；GET .../eth0 200
#   GET  /redfish/v1/Managers/1/NetworkProtocol 200（IPMI/KVMIP）
#   GET  /redfish/v1/Systems/1/Storages /Storages/1 /Storages/1/Volumes 200（HBA 直通样本）
# 每个请求向 LogFile 追加一行 "METHOD PATH STATUS"；写操作后 StateFile 持久化。

[CmdletBinding()]
param(
    [int]$Port = 19080,
    [string]$StateFile = '',
    [string]$LogFile = '',
    [ValidateSet('Basic', 'Session401')][string]$AuthMode = 'Basic',
    [switch]$NoRegistry,
    [switch]$NoComplexity,
    [switch]$RejectComplexityPatch,
    [switch]$FailSettingsOnSecondRead,
    [switch]$BasicOldPw401AfterAdminReset,
    [switch]$NoSettingsAttributes,
    [switch]$ProtectedAuthRequired,
    [switch]$EnforceAccountPolicy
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

# ---- 测试辅助函数（dot-source 使用）----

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

    $db = [ordered]@{
        bios            = $bios
        settings        = $settings
        allowed         = $allowed
        registry        = $registry
        accounts        = $accounts
        password_policy = $passwordPolicy
        eth0            = $eth0
        eth1            = $eth1
        networkprotocol = $networkProtocol
        storages        = $storages
        storage1        = $storage1
        volumes         = $volumes
    }
    $db | ConvertTo-Json -Depth 20 | Set-Content -Path $Path -Encoding UTF8
}

# 启动后台 Mock 进程（默认用临时 StateFile/LogFile；给定 -StateFile 则复用不复位）
function Start-Mock {
    param(
        [ValidateSet('Basic', 'Session401')][string]$AuthMode = 'Basic',
        [switch]$NoRegistry,
        [switch]$NoComplexity,
        [switch]$RejectComplexityPatch,
        [switch]$FailSettingsOnSecondRead,
        [switch]$BasicOldPw401AfterAdminReset,
        [switch]$NoSettingsAttributes,
        [switch]$ProtectedAuthRequired,
        [switch]$EnforceAccountPolicy,
        [int]$Port = 19080,
        [string]$StateFile = '',
        [string]$LogFile = ''
    )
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
                 '-Port', "$Port", '-StateFile', $StateFile, '-LogFile', $LogFile, '-AuthMode', $AuthMode)
    if ($NoRegistry) { $argList += '-NoRegistry' }
    if ($NoComplexity) { $argList += '-NoComplexity' }
    if ($RejectComplexityPatch) { $argList += '-RejectComplexityPatch' }
    if ($FailSettingsOnSecondRead) { $argList += '-FailSettingsOnSecondRead' }
    if ($BasicOldPw401AfterAdminReset) { $argList += '-BasicOldPw401AfterAdminReset' }
    if ($NoSettingsAttributes) { $argList += '-NoSettingsAttributes' }
    if ($ProtectedAuthRequired) { $argList += '-ProtectedAuthRequired' }
    if ($EnforceAccountPolicy) { $argList += '-EnforceAccountPolicy' }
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
        Start-Sleep -Milliseconds 300
    }
    if (-not $ready) {
        $diag = ''
        if (Test-Path $stdErr) { $diag = [IO.File]::ReadAllText($stdErr) }
        if (Test-Path $stdOut) { $diag += [IO.File]::ReadAllText($stdOut) }
        Stop-Mock
        throw "Mock 服务器启动失败（Port $Port）。诊断：$diag"
    }
}

# 停止后台 Mock 进程
function Stop-Mock {
    if ($script:MockPid) {
        Stop-Process -Id $script:MockPid -Force -ErrorAction SilentlyContinue
        Wait-Process -Id $script:MockPid -Timeout 5 -ErrorAction SilentlyContinue
        $script:MockPid = $null
    }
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
        [string]$AuthHeader = '',
        [string]$TokenHeader = ''
    )
    $lower = $Path.ToLowerInvariant()

    # -ProtectedAuthRequired：模拟真机"根服务开放（200 不鉴权）+ 受保护资源必须 Session Token"。
    # 用于验证 Connect-HDM 不再把"根 200"误判为 Basic 认证成功：Basic 读受保护资源 401 →
    # 自动转 Session；密码错误则 Session 登录 401 → 脚本给出明确的"认证失败"提示。
    if ($ProtectedAuthRequired) {
        if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/') {
            return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/","Id":"RootService","Name":"Root Service"}'; Headers = @{}; WriteOp = $false }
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
        return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/","Id":"RootService","Name":"Root Service"}'; Headers = @{}; WriteOp = $false }
    }

    # POST /redfish/v1/SessionService/Sessions → 201 + X-Auth-Token
    if ($Method -eq 'POST' -and $lower -eq '/redfish/v1/sessionservice/sessions') {
        return [pscustomobject]@{ Status = 201; Body = '{"token":"testtoken"}'; Headers = @{ 'X-Auth-Token' = 'testtoken' }; WriteOp = $false }
    }

    # GET /redfish/v1/Systems/1/Bios
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/bios') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.bios | ConvertTo-Json -Depth 20); Headers = @{}; WriteOp = $false }
    }

    # GET /redfish/v1/Systems/1（ComputerSystem，含 SerialNumber，供 CSV 服务器标识）
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1') {
        return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/Systems/1","Id":"1","Name":"Computer System","SerialNumber":"210235A566526BN0006V","UUID":"00000000-0000-0000-0000-000000000001"}'; Headers = @{}; WriteOp = $false }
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
            return [pscustomobject]@{ Status = 200; Body = ($Db.settings | ConvertTo-Json -Depth 20); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'PATCH') {
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch -or $null -eq $patch.Attributes) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"Attributes 缺失"}}'; Headers = @{}; WriteOp = $false }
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
            return [pscustomobject]@{ Status = 200; Body = ($Db.settings | ConvertTo-Json -Depth 20); Headers = @{}; WriteOp = $true }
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
        # -RejectComplexityPatch：响应内嵌 PasswordPolicy 对象（字段存在但 PATCH 会被拒），用于测试候选 PATCH 失败回退
        if ($RejectComplexityPatch) {
            return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/AccountService","Id":"AccountService","Name":"Account Service","PasswordPolicy":{"@odata.id":"/redfish/v1/AccountService/PasswordPolicy","Enabled":true},"Accounts":{"@odata.id":"/redfish/v1/AccountService/Accounts"}}'; Headers = @{}; WriteOp = $false }
        }
        return [pscustomobject]@{ Status = 200; Body = '{"@odata.id":"/redfish/v1/AccountService","Id":"AccountService","Name":"Account Service","Accounts":{"@odata.id":"/redfish/v1/AccountService/Accounts"}}'; Headers = @{}; WriteOp = $false }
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
    if ($lower -eq '/redfish/v1/accountservice/passwordpolicy') {
        if ($NoComplexity) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false } }
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $false }
        }
        if ($Method -eq 'PATCH') {
            if ($RejectComplexityPatch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.PatchRejected","message":"复杂度字段不可写（模拟 PATCH 被拒）"}}'; Headers = @{}; WriteOp = $false }
            }
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{}; WriteOp = $false } }
            $patch = $BodyText | ConvertFrom-Json
            foreach ($prop in $patch.PSObject.Properties) {
                $Db.password_policy.$($prop.Name) = $prop.Value
            }
            return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{}; WriteOp = $false }
    }

    # Reset → 204
    if ($Method -eq 'POST' -and $lower -eq '/redfish/v1/systems/1/actions/computersystem.reset') {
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

    return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{}; WriteOp = $false }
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
        [bool]$EnforceAccountPolicy
    )
    if (-not (Test-Path $StateFile)) { throw "StateFile 不存在：$StateFile" }
    $db = Get-Content -Path $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json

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
            $status = 404
            $body = $null
            $extraHeaders = @{}
            $writeOp = $false
            try {
                $authHeader = ''
                if ($null -ne $req.Headers['Authorization']) { $authHeader = [string]$req.Headers['Authorization'] }
                $tokenHeader = ''
                if ($null -ne $req.Headers['X-Auth-Token']) { $tokenHeader = [string]$req.Headers['X-Auth-Token'] }
                $r = Resolve-MockRoute -Method $method -Path $path -BodyText $bodyText -Db $db `
                    -AuthMode $AuthMode -NoRegistry:$NoRegistry -NoComplexity:$NoComplexity -RejectComplexityPatch:$RejectComplexityPatch `
                    -FailSettingsOnSecondRead:$FailSettingsOnSecondRead -BasicOldPw401AfterAdminReset:$BasicOldPw401AfterAdminReset -NoSettingsAttributes:$NoSettingsAttributes -ProtectedAuthRequired:$ProtectedAuthRequired -EnforceAccountPolicy:$EnforceAccountPolicy -AuthHeader $authHeader -TokenHeader $tokenHeader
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
                $res.Headers.Add($h, $extraHeaders[$h])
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
    Remove-Variable -Name Port, StateFile, LogFile, AuthMode, NoRegistry, NoComplexity, RejectComplexityPatch, FailSettingsOnSecondRead, BasicOldPw401AfterAdminReset, NoSettingsAttributes, ProtectedAuthRequired, EnforceAccountPolicy -Scope Script -ErrorAction SilentlyContinue
} else {
    if (-not $StateFile) { throw '缺少 -StateFile 参数' }
    if (-not $LogFile) { throw '缺少 -LogFile 参数' }
    Start-MockServer -Port $Port -StateFile $StateFile -LogFile $LogFile -AuthMode $AuthMode `
        -NoRegistry:$NoRegistry -NoComplexity:$NoComplexity -RejectComplexityPatch:$RejectComplexityPatch -FailSettingsOnSecondRead:$FailSettingsOnSecondRead -BasicOldPw401AfterAdminReset:$BasicOldPw401AfterAdminReset -NoSettingsAttributes:$NoSettingsAttributes -ProtectedAuthRequired:$ProtectedAuthRequired -EnforceAccountPolicy:$EnforceAccountPolicy
}
