# tests/test-accounts.ps1
# Task 3 测试：账号函数（Get-AccountList / Disable-PasswordComplexity / Ensure-Account），走 Mock
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-accounts.ps1

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = 'http://127.0.0.1:19080'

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

Write-Output 'PASS: test-accounts.ps1 全部通过'
