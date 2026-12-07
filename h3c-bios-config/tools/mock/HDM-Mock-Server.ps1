# tools/mock/HDM-Mock-Server.ps1
# 独立 HDM Redfish Mock 服务器（本机 curl 调试用，默认 127.0.0.1:19080）
#
# 与 tests/Mock-Redfish-Server.ps1 的关系：移植其 HttpListener 路由/日志模式并扩展端点覆盖，
# 行为对齐真机（400 校验：允许值 PropertyValueNotInList、账号改密缺 RoleId PropertyMissing、
# 建号缺 Locked PropertyValueTypeError、eth1 切 DHCP 带地址字段 IPMI.1.0.DHCPEnabled 等）。
# tests/ 下原 mock 与 tests/ 测试脚本保持不动。
#
# 启动（由 start-mock.ps1 调用，也可直接跑）：
#   powershell -NoProfile -ExecutionPolicy Bypass -File HDM-Mock-Server.ps1 [-Port 19080] [-LogFile <txt>] [-StateFile <json>] [-AuthMode Basic|Session401] [-BasicUser admin] [-BasicPass PASS]
#
# 端点覆盖（对齐 docs/redfish-manual/HDM-Redfish-API文档.md）：
#   GET  /redfish/v1/                                 根（不鉴权 200）
#   POST /redfish/v1/SessionService/Sessions          201 + X-Auth-Token（Session 登录）
#   GET  /redfish/v1/SessionService/Sessions          200 会话集合
#   DELETE /redfish/v1/SessionService/Sessions/{id}   200（登出）
#   GET  /redfish/v1/Systems/1                        ComputerSystem（受保护资源，Basic 探测用）
#   GET  /redfish/v1/Systems/1/Bios                   当前生效 BIOS Attributes
#   GET/PATCH /redfish/v1/Systems/1/Bios/Settings    待生效设置；PATCH 校验允许值（非法 400 PropertyValueNotInList）
#   GET  /redfish/v1/Registries | /{id} | /{id}.json 注册表集合 / MessageRegistryFile 壳 / 本体（Attributes 数组）
#   GET/POST /redfish/v1/AccountService/Accounts     账号列表 / 创建（POST 校验 Locked/Enabled）
#   GET/PATCH/DELETE /redfish/v1/AccountService/Accounts/{id}（PATCH 改密缺 RoleId → 400 PropertyMissing）
#   GET/PATCH /redfish/v1/AccountService/PasswordPolicy
#   GET/PATCH /redfish/v1/AccountService             复杂度关闭（Oem.Public.PassWordRule 等候选字段）
#   GET  /redfish/v1/Managers/1                      HDM 本体
#   GET/PATCH /redfish/v1/Managers/1/NetworkProtocol 服务开关
#   GET/PATCH /redfish/v1/Managers/1/EthernetInterfaces/{eth0|eth1}（切 DHCP 带地址字段 → 400 IPMI.1.0.DHCPEnabled）
#   POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset  204
#   GET  /redfish/v1/Systems/1/Storages | /Storages/1 | /Storages/1/Volumes
#   GET  /redfish/v1/Chassis/1 | /Chassis/1/Drives
#
# 注意：写操作（PATCH/POST/DELETE）持久化到 -StateFile（对齐 tests/Mock-Redfish-Server.ps1 的
# StateFile 语义）：-StateFile 指定且文件已存在 → 加载上次状态；未指定或文件不存在 → 从
# mock-sample-data/ 构建干净样本。AuthMode（移植自 tests/Mock-Redfish-Server.ps1）：
#   Basic（默认）：根 /redfish/v1/ 不鉴权（对齐真机：错误密码也返回 200）；受保护资源校验
#      Basic 凭据（默认 admin:PASS，可用 -BasicUser/-BasicPass 覆盖），错误凭据 → 401。
#   Session401：Basic 探测（含根）→ 401；POST /SessionService/Sessions 校验 Basic 凭据 →
#      201 + X-Auth-Token: testtoken；其余请求需带 X-Auth-Token: testtoken，否则 401。

[CmdletBinding()]
param(
    [int]$Port = 19080,
    [string]$LogFile = '',
    [string]$StateFile = '',
    [ValidateSet('Basic', 'Session401')][string]$AuthMode = 'Basic',
    [string]$BasicUser = 'admin',
    [string]$BasicPass = 'PASS'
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

# 从 db.allowed（hashtable）取字段的允许值表；字段未知返回 $null。
function Get-MockAllowed {
    param($Allowed, [string]$Name)
    if ($null -eq $Allowed) { return $null }
    if ($Allowed -is [System.Collections.IDictionary]) {
        if (-not $Allowed.ContainsKey($Name)) { return $null }
        return $Allowed[$Name]
    }
    if ($Allowed.PSObject.Properties.Name -notcontains $Name) { return $null }
    return $Allowed.$Name
}

# 从 Authorization 头解析 Basic 凭据（返回 "user:pass" 字符串；无/解析失败返回空串）。
function Get-MockBasicCred {
    param([string]$AuthHeader)
    if ($AuthHeader -notmatch '^Basic\s+(.+)$') { return '' }
    try {
        return [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($Matches[1].Trim()))
    } catch {
        return ''
    }
}

# 校验 Basic 凭据是否等于 $User:$Pass。
function Test-MockBasicAuth {
    param([string]$AuthHeader, [string]$User, [string]$Pass)
    $provided = Get-MockBasicCred -AuthHeader $AuthHeader
    if (-not $provided) { return $false }
    return ($provided -eq "$User`:$Pass")
}

# 内置参考表（已核实允许值，来源 scripts/H3C-Redfish-Lib.ps1 Get-ReferenceAllowed，注册表缺失时兜底）。
function Get-MockReferenceAllowed {
    param([string]$Name)
    if ($Name -like 'BootOrder[1-4]') {
        return @('Hard Disk', 'Network', 'CD/DVD', 'Other Device', 'Disabled')
    }
    if ($Name -like 'XHCI*') {
        return @('Auto', 'Enabled', 'Disabled')
    }
    switch ($Name) {
        'CorePerformanceBoost'   { return @('Auto', 'Disabled') }
        'Memoryinterleaving'     { return @('Auto', 'Socket', 'Die', 'Channel', 'None') }
        'Channelinterleavinghash' { return @('Auto', 'Enabled', 'Disabled') }
        'Memoryinterleavingsize' { return @('Auto', '256 Bytes', '512 Bytes', '1 KB', '2 KB') }
        'DeterminismSlider'      { return @('Auto', 'Power', 'Performance') }
        'TerminalType'           { return @('AUTO', 'VT100', 'ANSI', 'VT-UTF8') }
        'IOMMU'                  { return @('Auto', 'Enabled', 'Disabled') }
        'RDSEEDandRDRANDControl' { return @('Auto', 'Enabled', 'Disabled') }
        default                  { return @() }
    }
}

# 深合并：把 Patch 的属性合并进 Target（递归合并嵌套 PSCustomObject；数组/标量直接覆盖）。
# 用于 AccountService / NetworkProtocol / eth1 的 PATCH（保留未提供的子字段，如 IPMI.Port）。
function Merge-MockObject {
    param($Target, $Patch)
    foreach ($prop in $Patch.PSObject.Properties) {
        $name = $prop.Name
        $val = $prop.Value
        $hasTarget = $Target.PSObject.Properties.Name -contains $name
        $tVal = if ($hasTarget) { $Target.$name } else { $null }
        if ($null -ne $val -and $val -is [System.Management.Automation.PSCustomObject] `
                -and $null -ne $tVal -and $tVal -is [System.Management.Automation.PSCustomObject]) {
            Merge-MockObject -Target $tVal -Patch $val
        } elseif ($hasTarget) {
            $Target.$name = $val
        } else {
            $Target | Add-Member -NotePropertyName $name -NotePropertyValue $val -Force
        }
    }
}

# ---- 从 mock-sample-data/ 构建 db（每次启动重置为干净样本）----

function New-MockDb {
    param([string]$SampleDir)
    $db = [ordered]@{}

    $db.bios = Get-Content -Path (Join-Path $SampleDir 'bios.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.settings = Get-Content -Path (Join-Path $SampleDir 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.registry = Get-Content -Path (Join-Path $SampleDir 'registry.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $db.bios.Attributes) { throw 'mock-sample-data/bios.json 缺少 Attributes' }

    # 允许值：注册表（真机格式：数组 AttributeName+Value[].ValueName）优先 + 内置参考表兜底
    $allowed = @{}
    foreach ($p in @($db.registry.RegistryEntries.Attributes)) {
        if ($null -ne $p.AttributeName) {
            $allowed[$p.AttributeName] = @($p.Value | ForEach-Object { $_.ValueName } | Where-Object { $null -ne $_ })
        }
    }
    foreach ($item in @($db.bios.Attributes.PSObject.Properties)) {
        $f = $item.Name
        if (-not $allowed.ContainsKey($f)) {
            $ref = @(Get-MockReferenceAllowed -Name $f)
            if ($ref.Count -gt 0) { $allowed[$f] = $ref }
        }
    }
    $db.allowed = $allowed

    # 账号记录（集合响应 Members，含 admin、taobao）
    $accountsDoc = Get-Content -Path (Join-Path $SampleDir 'accounts.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $accounts = @()
    foreach ($m in @($accountsDoc.Members)) {
        $id = [string]$m.Id
        $acc = [ordered]@{
            '@odata.id' = "/redfish/v1/AccountService/Accounts/$id"
            Id          = $id
            UserName    = $m.UserName
            RoleId      = $m.RoleId
            Enabled     = $m.Enabled
            Locked      = if ($null -ne $m.Locked) { $m.Locked } else { $false }
            Password    = $null
        }
        if ($null -ne $m.Oem) { $acc.Oem = $m.Oem }
        $accounts += $acc
    }
    $db.accounts = $accounts

    $db.password_policy = Get-Content -Path (Join-Path $SampleDir 'password_policy.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.accountservice = Get-Content -Path (Join-Path $SampleDir 'accountservice.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.eth0 = Get-Content -Path (Join-Path $SampleDir 'eth0.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.eth1 = Get-Content -Path (Join-Path $SampleDir 'eth1.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.networkprotocol = Get-Content -Path (Join-Path $SampleDir 'networkprotocol.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.storages = Get-Content -Path (Join-Path $SampleDir 'storages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.storage1 = Get-Content -Path (Join-Path $SampleDir 'storage1.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.volumes = Get-Content -Path (Join-Path $SampleDir 'volumes.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.systems1 = Get-Content -Path (Join-Path $SampleDir 'computer_system.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.managers1 = Get-Content -Path (Join-Path $SampleDir 'managers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.chassis1 = Get-Content -Path (Join-Path $SampleDir 'chassis.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $db.drives = Get-Content -Path (Join-Path $SampleDir 'drives.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    return $db
}

# ---- 路由（仅服务器进程内使用）----

function Resolve-MockRoute {
    param(
        [string]$Method,
        [string]$Path,
        [string]$BodyText,
        $Db,
        [string]$AuthMode,
        [string]$BasicUser,
        [string]$BasicPass,
        [string]$AuthHeader = '',
        [string]$TokenHeader = ''
    )
    $lower = $Path.ToLowerInvariant()
    # 路径归一化：容忍尾斜杠（真机通常同时接受 /redfish/v1 与 /redfish/v1/ 两种写法）
    if ($lower.Length -gt 1) { $lower = $lower.TrimEnd('/') }

    # 鉴权失败响应（对齐 tests/Mock-Redfish-Server.ps1 的消息格式）
    $authFail = [pscustomobject]@{ Status = 401; Body = '{"error":{"code":"Security.1.0.AccessDeniedAUTFAIL","message":"Authentication failed"}}'; Headers = @{} }

    # GET /redfish/v1/ —— 根服务：Basic → 200 不鉴权（对齐真机：错误密码也返回 200）；Session401 → 401
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1') {
        if ($AuthMode -eq 'Session401') { return $authFail }
        $body = '{"@odata.id":"/redfish/v1/","Id":"RootService","Name":"Root Service","Systems":{"@odata.id":"/redfish/v1/Systems"},"Managers":{"@odata.id":"/redfish/v1/Managers"},"AccountService":{"@odata.id":"/redfish/v1/AccountService"},"Chassis":{"@odata.id":"/redfish/v1/Chassis"}}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{} }
    }

    # Session 登录：POST /redfish/v1/SessionService/Sessions
    #   Basic 模式：直接 201 + token（脚本以 Basic 为主，登录作 401 兜底不拦）；
    #   Session401：校验 Basic 凭据（对齐 tests），通过 → 201 + X-Auth-Token: testtoken
    if ($Method -eq 'POST' -and $lower -eq '/redfish/v1/sessionservice/sessions') {
        if ($AuthMode -eq 'Session401' -and -not (Test-MockBasicAuth -AuthHeader $AuthHeader -User $BasicUser -Pass $BasicPass)) {
            return $authFail
        }
        return [pscustomobject]@{ Status = 201; Body = '{"@odata.id":"/redfish/v1/SessionService/Sessions/1","Id":"1","UserName":"admin","token":"testtoken"}'; Headers = @{ 'X-Auth-Token' = 'testtoken'; 'Location' = '/redfish/v1/SessionService/Sessions/1' } }
    }

    # 其余资源（含会话集合 GET / 会话 DELETE）鉴权：
    #   Session401 → 需 X-Auth-Token: testtoken；Basic → 需 Basic 凭据（默认 admin:PASS）
    if ($AuthMode -eq 'Session401') {
        if ($TokenHeader -ne 'testtoken') { return $authFail }
    } else {
        if (-not (Test-MockBasicAuth -AuthHeader $AuthHeader -User $BasicUser -Pass $BasicPass)) { return $authFail }
    }

    # SessionService：GET 会话集合 / DELETE 会话（登出）——已过鉴权
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/sessionservice/sessions') {
        $body = '{"@odata.id":"/redfish/v1/SessionService/Sessions","Name":"Session Collection","Members@odata.count":1,"Members":[{"@odata.id":"/redfish/v1/SessionService/Sessions/1"}]}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{} }
    }
    if ($Method -eq 'DELETE' -and $lower -match '^/redfish/v1/sessionservice/sessions/[^/]+$') {
        return [pscustomobject]@{ Status = 200; Body = '{"error":{"code":"Base.1.0.Success","message":"Successfully Completed Request"}}'; Headers = @{} }
    }

    # GET /redfish/v1/Systems/1（ComputerSystem，Basic 探测用）
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.systems1 | ConvertTo-Json -Depth 20); Headers = @{} }
    }

    # GET /redfish/v1/Systems/1/Bios（当前生效 BIOS Attributes）
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/bios') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.bios | ConvertTo-Json -Depth 20); Headers = @{} }
    }

    # GET/PATCH /redfish/v1/Systems/1/Bios/Settings（待生效；PATCH 校验允许值 → 400 PropertyValueNotInList）
    if ($lower -eq '/redfish/v1/systems/1/bios/settings') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.settings | ConvertTo-Json -Depth 20); Headers = @{} }
        }
        if ($Method -eq 'PATCH') {
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch -or $null -eq $patch.Attributes) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"Attributes 缺失"}}'; Headers = @{} }
            }
            foreach ($prop in $patch.Attributes.PSObject.Properties) {
                $name = $prop.Name
                $vals = @(Get-MockAllowed -Allowed $Db.allowed -Name $name)
                if ($vals.Count -gt 0) {
                    if ($vals -cnotcontains $prop.Value) {
                        $errBody = '{"error":{"@Message.ExtendedInfo":[{"Message":"The value ' + $prop.Value + ' for the property ' + $name + ' is not in the list of acceptable values.","MessageId":"Base.1.0.PropertyValueNotInList","MessageArgs":["' + $prop.Value + '","' + $name + '"]}]}}'
                        return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
                    }
                }
            }
            # 合法 → 合并进待生效 Settings
            $attrs = $Db.settings.Attributes
            foreach ($prop in $patch.Attributes.PSObject.Properties) {
                $attrs.$($prop.Name) = $prop.Value
            }
            return [pscustomobject]@{ Status = 200; Body = ($Db.settings | ConvertTo-Json -Depth 20); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }

    # Registries 集合 / {id} 壳 / {id}.json 本体（与真机一致：{id} 只是 MessageRegistryFile 壳）
    if ($lower -eq '/redfish/v1/registries') {
        $id = $Db.registry.Id
        $body = '{"@odata.id":"/redfish/v1/Registries","Name":"Registry Collection","Members@odata.count":1,"Members":[{"@odata.id":"/redfish/v1/Registries/' + $id + '"}]}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{} }
    }
    if ($lower -match '^/redfish/v1/registries/[^/]+\.json$') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.registry | ConvertTo-Json -Depth 20); Headers = @{} }
    }
    if ($lower -match '^/redfish/v1/registries/[^/]+$') {
        $id = $Db.registry.Id
        $body = '{"@odata.id":"/redfish/v1/Registries/' + $id + '","@odata.type":"#MessageRegistryFile.v1_1_0.MessageRegistryFile","Id":"' + $id + '","Name":"' + $id + ' Registry","Languages":["en"],"Location":[{"Language":"en","Uri":"/redfish/v1/Registries/' + $id + '.json"}],"Registry":"' + $id + '"}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{} }
    }

    # AccountService（复杂度关闭候选路径：PATCH 接受并深合并 → 200）
    if ($lower -eq '/redfish/v1/accountservice') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.accountservice | ConvertTo-Json -Depth 20); Headers = @{} }
        }
        if ($Method -eq 'PATCH') {
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} }
            }
            Merge-MockObject -Target $Db.accountservice -Patch $patch
            return [pscustomobject]@{ Status = 200; Body = ($Db.accountservice | ConvertTo-Json -Depth 20); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }

    # Accounts 集合：GET / POST（POST 校验 Locked/Enabled，对齐真机实测）
    if ($lower -eq '/redfish/v1/accountservice/accounts') {
        if ($Method -eq 'GET') {
            $accounts = @($Db.accounts)
            $members = @($accounts | ForEach-Object { [ordered]@{ '@odata.id' = "/redfish/v1/AccountService/Accounts/$($_.Id)" } })
            $membersJson = ConvertTo-MockJsonArray -Items $members
            $body = '{"@odata.id":"/redfish/v1/AccountService/Accounts","Name":"Accounts Collection","Members@odata.count":' + $accounts.Count + ',"Members":' + $membersJson + '}'
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{} }
        }
        if ($Method -eq 'POST') {
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} } }
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} }
            }
            # 真机实测：创建账号必须带 Locked（布尔），缺 Locked → 400 PropertyValueTypeError
            if ($patch.PSObject.Properties.Name -notcontains 'Locked') {
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The value nil for the property #/Locked is of a different type than the property can accept.","MessageId":"Base.1.0.PropertyValueTypeError","RelatedProperties":["#/Locked"],"Resolution":"Correct the value for the property in the request body and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyValueTypeError","message":"The value nil for the property #/Locked is of a different type than the property can accept."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
            }
            # 真机实测：创建必须带 Locked=false（Locked 存在但为 true 同样被拒）→ 400 PropertyValueNotInList
            if ($patch.Locked -ne $false) {
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"Message":"The value ' + $patch.Locked + ' for the property #/Locked is not in the list of acceptable values.","MessageId":"Base.1.0.PropertyValueNotInList","MessageArgs":["' + $patch.Locked + '","#/Locked"]}]}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
            }
            # 真机实测：创建必须带 Enabled=true，缺 Enabled → 400 PropertyMissing
            if ($patch.PSObject.Properties.Name -notcontains 'Enabled') {
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The property Enabled is a required property and must be included in the request.","MessageArgs":["Enabled"],"MessageId":"Base.1.0.PropertyMissing","RelatedProperties":["Enabled"],"Resolution":"Ensure that the property is in the request body and has a valid value and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyMissing","message":"The property Enabled is a required property and must be included in the request."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
            }
            # 密码长度下限校验（对齐密码策略 MinPasswordLength）
            if ($patch.PSObject.Properties.Name -contains 'Password' -and ([string]$patch.Password).Length -lt [int]$Db.password_policy.MinPasswordLength) {
                $len = ([string]$patch.Password).Length
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept.","MessageId":"Base.1.0.PropertyValueFormatError","RelatedProperties":["#/Password"],"Resolution":"Correct the value for the property in the request body and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyValueFormatError","message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
            }
            $accounts = @($Db.accounts)
            $maxId = 0
            foreach ($a in $accounts) {
                $n = 0
                [void][int]::TryParse($a.Id, [ref]$n)
                if ($n -gt $maxId) { $maxId = $n }
            }
            $newAccount = [ordered]@{
                '@odata.id' = "/redfish/v1/AccountService/Accounts/$($maxId + 1)"
                Id          = ($maxId + 1).ToString()
                UserName    = $patch.UserName
                RoleId      = $patch.RoleId
                Enabled     = $patch.Enabled
                Locked      = $patch.Locked
                Password    = $null
            }
            if ($patch.PSObject.Properties.Name -contains 'Password') { $newAccount.Password = $patch.Password }
            if ($patch.PSObject.Properties.Name -contains 'Oem') { $newAccount.Oem = $patch.Oem }
            $Db.accounts = $accounts + @($newAccount)
            $body = $newAccount | ConvertTo-Json -Depth 10
            return [pscustomobject]@{ Status = 201; Body = $body; Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }

    # GET/PATCH/DELETE /redfish/v1/AccountService/Accounts/{id}
    if ($lower -match '^/redfish/v1/accountservice/accounts/[^/]+$') {
        $id = ($Path -split '/')[-1]
        $target = @($Db.accounts) | Where-Object { $_.Id -eq $id } | Select-Object -First 1
        if ($Method -eq 'GET') {
            if ($null -eq $target) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{} } }
            return [pscustomobject]@{ Status = 200; Body = ($target | ConvertTo-Json -Depth 10); Headers = @{} }
        }
        if ($Method -eq 'DELETE') {
            if ($null -eq $target) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{} } }
            $Db.accounts = @(@($Db.accounts) | Where-Object { $_.Id -ne $id })
            return [pscustomobject]@{ Status = 200; Body = '{"error":{"code":"Base.1.0.AccountRemoved","message":"The account has been removed successfully."}}'; Headers = @{}; WriteOp = $true }
        }
        if ($Method -eq 'PATCH') {
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} } }
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} } }
            if ($null -eq $target) { return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{} } }
            # 真机实测：重置密码（PATCH Password）必须同时带 RoleId，否则 400 PropertyMissing
            if ($patch.PSObject.Properties.Name -contains 'Password' -and $patch.PSObject.Properties.Name -notcontains 'RoleId') {
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The property RoleId is a required property and must be included in the request.","MessageArgs":["RoleId"],"MessageId":"Base.1.0.PropertyMissing","RelatedProperties":["RoleId"],"Resolution":"Ensure that the property is in the request body and has a valid value and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyMissing","message":"The property RoleId is a required property and must be included in the request."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
            }
            # 密码长度下限校验
            if ($patch.PSObject.Properties.Name -contains 'Password' -and ([string]$patch.Password).Length -lt [int]$Db.password_policy.MinPasswordLength) {
                $len = ([string]$patch.Password).Length
                $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"#Message.v1_0_5.Message","Message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept.","MessageId":"Base.1.0.PropertyValueFormatError","RelatedProperties":["#/Password"],"Resolution":"Correct the value for the property in the request body and resubmit the request if the operation failed.","Severity":"Warning"}],"code":"Base.1.0.PropertyValueFormatError","message":"The value of length ' + $len + ' for the property #/Password is of a different format than the property can accept."}}'
                return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
            }
            foreach ($prop in $patch.PSObject.Properties) {
                if ($prop.Name -eq 'Oem') {
                    if ($null -ne $target.Oem) { Merge-MockObject -Target $target.Oem -Patch $prop.Value } else { $target | Add-Member -NotePropertyName 'Oem' -NotePropertyValue $prop.Value -Force }
                } elseif ($target.PSObject.Properties.Name -contains $prop.Name) {
                    $target.$($prop.Name) = $prop.Value
                } else {
                    $target | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
                }
            }
            $body = $target | ConvertTo-Json -Depth 10
            return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }

    # PasswordPolicy：GET / PATCH（PATCH 合并，200）
    if ($lower -eq '/redfish/v1/accountservice/passwordpolicy') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = @{} }
        }
        if ($Method -eq 'PATCH') {
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} }
            }
            Merge-MockObject -Target $Db.password_policy -Patch $patch
            return [pscustomobject]@{ Status = 200; Body = ($Db.password_policy | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }

    # Reset → 204
    if ($Method -eq 'POST' -and $lower -eq '/redfish/v1/systems/1/actions/computersystem.reset') {
        return [pscustomobject]@{ Status = 204; Body = $null; Headers = @{} }
    }

    # Managers/1
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/managers/1') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.managers1 | ConvertTo-Json -Depth 20); Headers = @{} }
    }

    # NetworkProtocol：GET / PATCH（深合并，每次改一个服务也保留其他字段）
    if ($lower -eq '/redfish/v1/managers/1/networkprotocol') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.networkprotocol | ConvertTo-Json -Depth 10); Headers = @{} }
        }
        if ($Method -eq 'PATCH') {
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch) {
                return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} }
            }
            Merge-MockObject -Target $Db.networkprotocol -Patch $patch
            return [pscustomobject]@{ Status = 200; Body = ($Db.networkprotocol | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }

    # EthernetInterfaces 集合：GET（Members eth0/eth1）
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/managers/1/ethernetinterfaces') {
        $body = '{"@odata.id":"/redfish/v1/Managers/1/EthernetInterfaces","Name":"Ethernet Interface Collection","Members@odata.count":2,"Members":[{"@odata.id":"/redfish/v1/Managers/1/EthernetInterfaces/eth0"},{"@odata.id":"/redfish/v1/Managers/1/EthernetInterfaces/eth1"}]}'
        return [pscustomobject]@{ Status = 200; Body = $body; Headers = @{} }
    }

    # eth0 / eth1：GET / PATCH（eth0 仅 GET，供核对脚本）
    if ($lower -eq '/redfish/v1/managers/1/ethernetinterfaces/eth0') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.eth0 | ConvertTo-Json -Depth 10); Headers = @{} }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }
    if ($lower -eq '/redfish/v1/managers/1/ethernetinterfaces/eth1') {
        if ($Method -eq 'GET') {
            return [pscustomobject]@{ Status = 200; Body = ($Db.eth1 | ConvertTo-Json -Depth 10); Headers = @{} }
        }
        if ($Method -eq 'PATCH') {
            if (-not $BodyText) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} } }
            $patch = $null
            try { $patch = $BodyText | ConvertFrom-Json } catch { $patch = $null }
            if ($null -eq $patch) { return [pscustomobject]@{ Status = 400; Body = '{"error":{"code":"Mock.InvalidBody","message":"body 缺失"}}'; Headers = @{} } }
            # 真机实测：切换 DHCP 的 PATCH 只允许 AddressOrigin；若同时带地址字段
            # （Address/Gateway/SubnetMask）→ 400 IPMI.1.0.DHCPEnabled
            if ($patch.PSObject.Properties.Name -contains 'IPv4Addresses') {
                $p0 = @($patch.IPv4Addresses)[0]
                if ($null -ne $p0 -and $p0.PSObject.Properties.Name -contains 'AddressOrigin' -and $p0.AddressOrigin -ieq 'DHCP' -and
                    ($p0.PSObject.Properties.Name -contains 'Address' -or
                     $p0.PSObject.Properties.Name -contains 'Gateway' -or
                     $p0.PSObject.Properties.Name -contains 'SubnetMask')) {
                    $errBody = '{"error":{"@Message.ExtendedInfo":[{"@odata.type":"/redfish/v1/$metadata#Message.v1_0_5.Message","Message":"DHCPv4 enabled","MessageId":"IPMI.1.0.DHCPEnabled","Resolution":"Disable DHCP to perform this operation","Severity":"Warning"}],"code":"IPMI.1.0.DHCPEnabled","message":"DHCPv4 enabled"}}'
                    return [pscustomobject]@{ Status = 400; Body = $errBody; Headers = @{} }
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
                } elseif ($prop.Name -eq 'Oem') {
                    if ($null -ne $Db.eth1.Oem) { Merge-MockObject -Target $Db.eth1.Oem -Patch $prop.Value } else { $Db.eth1 | Add-Member -NotePropertyName 'Oem' -NotePropertyValue $prop.Value -Force }
                } else {
                    $Db.eth1.$($prop.Name) = $prop.Value
                }
            }
            return [pscustomobject]@{ Status = 200; Body = ($Db.eth1 | ConvertTo-Json -Depth 10); Headers = @{}; WriteOp = $true }
        }
        return [pscustomobject]@{ Status = 405; Body = $null; Headers = @{} }
    }

    # 存储：Storages 集合 / 首成员 / Volumes
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/storages') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.storages | ConvertTo-Json -Depth 10); Headers = @{} }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/storages/1') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.storage1 | ConvertTo-Json -Depth 10); Headers = @{} }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/systems/1/storages/1/volumes') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.volumes | ConvertTo-Json -Depth 10); Headers = @{} }
    }

    # Chassis：/Chassis/1 与 /Chassis/1/Drives
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/chassis/1') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.chassis1 | ConvertTo-Json -Depth 20); Headers = @{} }
    }
    if ($Method -eq 'GET' -and $lower -eq '/redfish/v1/chassis/1/drives') {
        return [pscustomobject]@{ Status = 200; Body = ($Db.drives | ConvertTo-Json -Depth 10); Headers = @{} }
    }

    return [pscustomobject]@{ Status = 404; Body = $null; Headers = @{} }
}

# ---- 服务器主循环 ----

function Start-MockServer {
    param(
        [int]$Port,
        [string]$LogFile,
        [string]$StateFile,
        [string]$AuthMode,
        [string]$BasicUser,
        [string]$BasicPass
    )
    $sampleDir = Join-Path $PSScriptRoot 'mock-sample-data'
    if (-not (Test-Path -LiteralPath $sampleDir)) { throw "样本目录不存在：$sampleDir" }
    if (-not $StateFile) {
        $StateFile = Join-Path $env:TEMP ("h3c-hdm-mock-state-" + $Port + ".json")
    }
    # StateFile 语义（对齐 tests/Mock-Redfish-Server.ps1）：文件已存在 → 加载上次状态（持久化）；
    # 不存在 → 从 mock-sample-data/ 构建干净样本（首次写操作时落盘创建）。
    if (Test-Path -LiteralPath $StateFile) {
        $db = Get-Content -Path $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    } else {
        $db = New-MockDb -SampleDir $sampleDir
    }

    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add("http://127.0.0.1:$Port/")
    try {
        $listener.Start()
    } catch {
        Write-Error "HttpListener 启动失败（端口被占用？）：$($_.Exception.Message)"
        exit 1
    }
    Write-Output "MOCK READY port=$Port auth=$AuthMode state=$StateFile"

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
                    -AuthMode $AuthMode -BasicUser $BasicUser -BasicPass $BasicPass -AuthHeader $authHeader -TokenHeader $tokenHeader
                $status = $r.Status
                $body = $r.Body
                $extraHeaders = $r.Headers
                if ($null -ne $r.PSObject.Properties['WriteOp'] -and $r.WriteOp) { $writeOp = $true }
            } catch {
                $status = 500
                $body = '{"error":{"code":"Mock.InternalError","message":"' + ($_.Exception.Message -replace '"', '\"') + '"}}'
            }
            # 日志：每个请求一行 METHOD PATH STATUS（AppendAllText 无 BOM，避免 PS5.1 Add-Content 重复写 BOM）
            [IO.File]::AppendAllText($LogFile, "$method $path $status`r`n", (New-Object System.Text.UTF8Encoding($false)))
            # 写操作先持久化 StateFile，再响应（写失败仅告警，不影响响应）
            if ($writeOp) {
                try {
                    $db | ConvertTo-Json -Depth 20 | Set-Content -Path $StateFile -Encoding UTF8
                } catch {
                    Write-Warning "StateFile 落盘失败（$StateFile）：$($_.Exception.Message)"
                }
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

# ---- 独立运行（-File 执行）时启动服务器 ----
if (-not $LogFile) {
    $LogFile = Join-Path $env:TEMP ("h3c-hdm-mock-" + $Port + ".log")
}
Start-MockServer -Port $Port -LogFile $LogFile -StateFile $StateFile -AuthMode $AuthMode -BasicUser $BasicUser -BasicPass $BasicPass
