# tests/test-accounts.ps1
# Task 3 测试：账号函数（Get-AccountList / Disable-PasswordComplexity / Ensure-Account），走 Mock
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-accounts.ps1

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase

# ==== 1. 常规：PasswordPolicy 端点存在 ====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin

    # ① Get-AccountList：返回 admin（sample-accounts.json 提供 admin，无 taobao）
    $list = Get-AccountList
    Assert-Equal @($list).Count 1 -Msg '初始账号列表应为 1 个（admin）'
    Assert-Equal $list[0].Id '1'
    Assert-Equal $list[0].UserName 'admin'
    Assert-Equal $list[0].RoleId 'Administrator'
    Assert-Equal $list[0].Enabled $true

    # ② Disable-PasswordComplexity → $true（PasswordPolicy 端点存在且字段可写）
    Assert-Equal (Disable-PasswordComplexity) $true -Msg '复杂度端点存在时应返回 $true'

    # ③ Ensure-Account admin（已存在）→ 'reset'（PATCH 密码）
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg '已存在账号应 reset'

    # ④ Ensure-Account taobao（不存在）→ 'created'（POST 带 RoleId）
    Assert-Equal (Ensure-Account -Username 'taobao' -Password 'Taobao123') 'created' -Msg '不存在账号应 created'

    # ⑤ 创建后列表含 taobao，且 RoleId=Administrator
    $list2 = Get-AccountList
    Assert-Equal @($list2).Count 2 -Msg '创建后账号列表应为 2 个'
    $taobao = $list2 | Where-Object { $_.UserName -eq 'taobao' }
    Assert-Equal $taobao.RoleId 'Administrator' -Msg 'POST 创建应带 RoleId=Administrator'
    Assert-Equal $taobao.Enabled $true

    # ⑥ LogFile：复杂度 PATCH 先于账号 PATCH；taobao 走 POST
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    $ppIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/PasswordPolicy 200')
    $accIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/Accounts/1 200')
    Assert-Equal ($ppIdx -ge 0) $true -Msg 'LogFile 应含复杂度 PATCH'
    Assert-Equal ($accIdx -ge 0) $true -Msg 'LogFile 应含 admin 账号 PATCH'
    Assert-Equal ($ppIdx -lt $accIdx) $true -Msg '复杂度 PATCH 应先于账号 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') $true -Msg 'LogFile 应含 taobao 创建 POST'
} finally {
    Stop-Mock
}

# ==== 2. -NoComplexity：PasswordPolicy 404 → Disable-PasswordComplexity 返回 $false ====
Start-Mock -AuthMode Basic -NoComplexity
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal (Disable-PasswordComplexity) $false -Msg '复杂度端点 404 时应返回 $false'
} finally {
    Stop-Mock
}

# ==== 3. -RejectComplexityPatch：候选字段存在但 PATCH 400 → 返回 $false 且不 throw，继续尝试下一候选 ====
Start-Mock -AuthMode Basic -RejectComplexityPatch
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    # 候选 1（AccountService 内嵌 PasswordPolicy.Enabled）PATCH 被拒 → 继续；候选 2（独立资源 PasswordComplexityCheck）也被拒 → $false
    $result = Disable-PasswordComplexity
    Assert-Equal $result $false -Msg '候选字段 PATCH 被拒时应返回 $false（不 throw）'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    $patches = @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/AccountService/PasswordPolicy 400' })
    Assert-Equal $patches.Count 2 -Msg '首个候选 PATCH 失败后应继续尝试下一候选（共 2 次 PATCH 尝试）'
} finally {
    Stop-Mock
}

# ==== 4. -EnforceAccountPolicy（真机账号策略）：POST 必带 Locked；密码长度下限校验（现场实测 400）====
Start-Mock -AuthMode Basic -EnforceAccountPolicy
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal (Get-PasswordMinLength) 8 -Msg '密码策略最小长度应为 8'
    # ① admin（已存在）密码过短 → PATCH 400 PropertyValueFormatError
    $threw = $false
    try { Ensure-Account -Username 'admin' -Password 'short' } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match 'PropertyValueFormatError') $true -Msg '过短密码应 400 PropertyValueFormatError'
    }
    Assert-Equal $threw $true -Msg '过短密码应抛异常'
    # ② admin 密码足够长 → reset 成功
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg '足够长密码应 reset 成功'
    # ③ taobao（不存在）：Ensure-Account POST 已带 Locked/Enabled → created（不带 Locked 则 400）
    Assert-Equal (Ensure-Account -Username 'taobao' -Password 'Taobao123') 'created' -Msg '带 Locked 的 POST 应创建成功'
    $list = Get-AccountList
    Assert-Equal @($list | Where-Object { $_.UserName -eq 'taobao' }).Count 1 -Msg 'taobao 应创建成功'
    # ④ POST 缺 Locked（模拟旧版 body）→ 400 PropertyValueTypeError
    $threw = $false
    try {
        $null = Post-Rf -Path '/redfish/v1/AccountService/Accounts' -Json (@{ UserName = 'x1'; Password = 'Xxxxxx123'; RoleId = 'Administrator' } | ConvertTo-Json -Compress)
    } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match 'PropertyValueTypeError') $true -Msg '缺 Locked 应 400 PropertyValueTypeError'
    }
    Assert-Equal $threw $true -Msg '缺 Locked 应抛异常'
    # ⑤ PATCH 重置密码缺 RoleId → 400 PropertyMissing（真机行为，现场实测）
    $threw = $false
    try {
        $null = Patch-Rf -Path '/redfish/v1/AccountService/Accounts/1' -Json (@{ Password = 'NewPass123' } | ConvertTo-Json -Compress)
    } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match 'PropertyMissing') $true -Msg 'PATCH 缺 RoleId 应 400 PropertyMissing'
    }
    Assert-Equal $threw $true -Msg 'PATCH 缺 RoleId 应抛异常'
    # ⑥ Ensure-Account 已带 RoleId → reset 成功（回归：真机要求改密同时带 RoleId）
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg '带 RoleId 的 PATCH 应 reset 成功'
} finally {
    Stop-Mock
}

# ==== 5. 复杂度字段名变体（真机命名不一）：PasswordPolicy 用 ComplexityEnabled 字段 → 新候选应能关闭 ====
$statePath = Join-Path $env:TEMP ('acc-complexity-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$db.password_policy.PSObject.Properties.Remove('PasswordComplexityCheck')
$db.password_policy | Add-Member -NotePropertyName 'ComplexityEnabled' -NotePropertyValue $true
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal (Disable-PasswordComplexity) $true -Msg 'ComplexityEnabled 字段变体应能被识别并关闭'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/PasswordPolicy 200') $true -Msg '应 PATCH PasswordPolicy 关闭复杂度'
} finally {
    Stop-Mock
}

# ==== 6. Get-LocalPassword：本地密码文件读取（免输密码功能）====
$pwFile = Join-Path $env:TEMP ('pwd-' + [guid]::NewGuid().ToString('N') + '.json')
Set-Content -Path $pwFile -Value '{"admin":"admin123456","taobao":"9ijn0okm"}' -Encoding UTF8
try {
    Assert-Equal (Get-LocalPassword -Username 'admin' -PasswordFile $pwFile) 'admin123456' -Msg '应读取 admin 密码'
    Assert-Equal (Get-LocalPassword -Username 'taobao' -PasswordFile $pwFile) '9ijn0okm' -Msg '应读取 taobao 密码'
    Assert-Equal ($null -eq (Get-LocalPassword -Username 'nobody' -PasswordFile $pwFile)) $true -Msg '不存在的账号应返回 $null'
    Assert-Equal ($null -eq (Get-LocalPassword -Username 'admin' -PasswordFile (Join-Path $env:TEMP 'no-such-pw.json'))) $true -Msg '文件缺失应返回 $null'
} finally {
    Remove-Item $pwFile -Force -ErrorAction SilentlyContinue
}

# ==== 7. 6W104 标准路径：Oem.Public.PassWordRule 关闭复杂度（现场故障回归）====
Start-Mock -AuthMode Basic -EnforceAccountPolicy -EnforceComplexity -OemPasswordRule
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin

    # ① 复杂度未关时简单密码建号被复杂度策略拒绝（复现现场故障）
    $threw = $false
    try { Ensure-Account -Username 'taobao' -Password '9ijn0okm' } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '(?i)complexity|复杂度') $true -Msg '简单密码应被复杂度策略拒绝（消息含 complexity/复杂度）'
    }
    Assert-Equal $threw $true -Msg '复杂度未关时简单密码建号应失败'

    # ② 文档标准路径关闭复杂度 → $true，且命中 PATCH /AccountService 200
    Assert-Equal (Disable-PasswordComplexity) $true -Msg '应通过 Oem.Public.PassWordRule 关闭复杂度'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService 200') $true -Msg 'LogFile 应含标准路径 PATCH /AccountService 200'

    # ③ 关闭后同简单密码建号成功
    Assert-Equal (Ensure-Account -Username 'taobao' -Password '9ijn0okm') 'created' -Msg '关闭复杂度后简单密码应创建成功'

    # ④ state 持久化：Oem.Public.PassWordRule.PasswordComplexityCheckEnabled 为 $false
    $state = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $state.accountservice_oem.Public.PassWordRule.PasswordComplexityCheckEnabled $false -Msg 'state 中复杂度开关应持久化为 $false'
} finally {
    Stop-Mock
}

# ==== 8. 标准路径 PATCH 被拒且 PasswordPolicy 404 → 返回 $false 且不 throw ====
Start-Mock -AuthMode Basic -OemPasswordRule -RejectComplexityPatch -NoComplexity
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $threw = $false
    $result = $null
    try { $result = Disable-PasswordComplexity } catch { $threw = $true }
    Assert-Equal $threw $false -Msg '标准路径被拒时不应抛异常'
    Assert-Equal $result $false -Msg '标准路径被拒且 PasswordPolicy 404 时应返回 $false'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService 400') $true -Msg 'LogFile 应含标准路径 PATCH /AccountService 400'
} finally {
    Stop-Mock
}

# ==== 9. Ensure-Account -RoleId：显式角色覆盖；不传时保留账号原角色 ====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    # ① 显式 -RoleId 覆盖已有账号角色
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123' -RoleId 'Operator') 'reset' -Msg '带 -RoleId 的已有账号应 reset'
    $acc = @(Get-AccountList | Where-Object { $_.UserName -eq 'admin' })[0]
    Assert-Equal $acc.RoleId 'Operator' -Msg '显式 -RoleId 应覆盖账号角色'
    # ② 不传 -RoleId → 保留账号当前角色（Operator），不回落默认 Administrator
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg '不传 -RoleId 的重置应 reset'
    $acc2 = @(Get-AccountList | Where-Object { $_.UserName -eq 'admin' })[0]
    Assert-Equal $acc2.RoleId 'Operator' -Msg '不传 -RoleId 应保留账号原角色'
    # ③ 显式传回 Administrator → 覆盖生效
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123' -RoleId 'Administrator') 'reset' -Msg '带 -RoleId Administrator 应 reset'
    $acc3 = @(Get-AccountList | Where-Object { $_.UserName -eq 'admin' })[0]
    Assert-Equal $acc3.RoleId 'Administrator' -Msg '显式 -RoleId Administrator 应写回'
} finally {
    Stop-Mock
}

Write-Output 'PASS: test-accounts.ps1 全部通过'
