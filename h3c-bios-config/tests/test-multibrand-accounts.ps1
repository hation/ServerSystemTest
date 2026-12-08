# tests/test-multibrand-accounts.ps1
# Task 10 测试：账号管理多品牌适配（Dell Manager 下账号集合 + 空槽 PATCH、HPE 标准/Gen9 OEM 创建、
# 华为/浪潮根账号 POST、联想仅改密/手动建号、密码策略不支持分支、H3C 行为回归、Unknown 门控）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-accounts.ps1

$ErrorActionPreference = 'Stop'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:applyScript = Join-Path $script:rootDir 'scripts\H3C-Apply-All.ps1'
$script:checkScript = Join-Path $script:rootDir 'scripts\H3C-CheckAll.ps1'
$MockBase = Get-TestMockBase

function Invoke-CheckAll {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:checkScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Get-LogLines {
    if ($script:MockLogFile -and (Test-Path -LiteralPath $script:MockLogFile)) {
        return @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    }
    return @()
}

function Assert-Contains {
    param([string]$Text, [string]$Needle, [string]$Msg)
    if ($Text -notmatch [regex]::Escape($Needle)) {
        Write-Output ("Assert-Contains 失败：{0}`n  未找到: {1}`n  实际输出: {2}" -f $Msg, $Needle, $Text)
        exit 1
    }
}

function Invoke-ApplyAll {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:applyScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 断言某请求被 Mock 按文档拒绝（如 Lenovo/Dell 不支持 POST 创建账号）
function Assert-HttpRejected {
    param([scriptblock]$Action, [string]$Pattern, [string]$Msg)
    $threw = $false
    try { $null = & $Action } catch {
        $threw = $true
        if ($_.Exception.Message -notmatch $Pattern) {
            Write-Output ("Assert-HttpRejected 失败：{0}`n  异常不符合 {1}: {2}" -f $Msg, $Pattern, $_.Exception.Message)
            exit 1
        }
    }
    if (-not $threw) {
        Write-Output ("Assert-HttpRejected 失败：{0}`n  请求未被拒绝" -f $Msg)
        exit 1
    }
}

function Get-ProfileCapability {
    param([string]$Brand, [string]$Name)
    $p = Get-RfBrandProfile -Brand $Brand
    return (Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object $p -Name 'capabilities') -Name $Name)
}

# ==== 1. Dell：账号集合在 Managers/<id>/Accounts，空槽 PATCH 创建，不 POST ====
$state = Join-Path $env:TEMP ('mb-dell-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
Start-Mock -AuthMode Basic -Brand 'Dell' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'Dell' -Msg 'Dell Mock 应识别为 Dell'
    Assert-Equal $script:RfRes.Accounts '/redfish/v1/Managers/iDRAC.Embedded.1/Accounts' -Msg 'Dell Accounts 应为 Manager 下的 Accounts 集合'

    # profile 候选链：{manager}/Accounts 优先，{manager}/AccountService/Accounts 回退
    $dellProfile = Get-RfBrandProfile -Brand 'Dell'
    $dellCandidates = @($dellProfile.resources.accountService.candidates)
    Assert-Equal ($dellCandidates -contains '{manager}/Accounts') $true -Msg 'Dell 账号候选链应包含 {manager}/Accounts'
    Assert-Equal ($dellCandidates -contains '{manager}/AccountService/Accounts') $true -Msg 'Dell 账号候选链应包含回退 {manager}/AccountService/Accounts'
    Assert-Equal (Get-ProfileCapability -Brand 'Dell' -Name 'accountsWrite') $true
    Assert-Equal (Get-ProfileCapability -Brand 'Dell' -Name 'accountsCreate') 'patch-empty-slot'

    $list = Get-AccountList
    Assert-Equal @($list).Count 2 -Msg 'Dell 初始账号应为 admin + 1 个空槽'
    $admin = @($list | Where-Object { $_.UserName -eq 'admin' })[0]
    Assert-Equal $admin.RoleId 'Administrator'
    $slots = @($list | Where-Object { [string]::IsNullOrEmpty([string]$_.UserName) })
    Assert-Equal $slots.Count 1 -Msg 'Dell 集合应暴露 1 个空槽'
    Assert-Equal $slots[0].Enabled $false -Msg 'Dell 空槽应 Enabled=false'

    Assert-Equal (Disable-PasswordComplexity) $false -Msg 'Dell Mock 未提供 PasswordPolicy，应返回 $false'
    Assert-Equal ($script:LastComplexityManualSteps -match '手动') $true -Msg 'Dell 密码策略不支持时应给出手动步骤'

    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg 'Dell 已存在账号应 reset'
    Assert-Equal (Ensure-Account -Username 'taobao' -Password 'Taobao123') 'created' -Msg 'Dell 空槽应被 PATCH 创建'

    $list2 = Get-AccountList
    Assert-Equal @($list2).Count 2 -Msg 'Dell 创建后账号总数不变（空槽被占用）'
    $taobao = @($list2 | Where-Object { $_.UserName -eq 'taobao' })[0]
    Assert-Equal $taobao.RoleId 'Administrator'
    Assert-Equal $taobao.Enabled $true -Msg 'Dell 空槽 PATCH 后应启用'
    Assert-Equal @($list2 | Where-Object { [string]::IsNullOrEmpty([string]$_.UserName) }).Count 0 -Msg 'Dell 不应再剩空槽'

    $log = Get-LogLines
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/iDRAC.Embedded.1/Accounts/1 200') $true -Msg 'Dell admin 重置应落 Manager 账号集合'
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/iDRAC.Embedded.1/Accounts/2 200') $true -Msg 'Dell taobao 应 PATCH 空槽'
    Assert-Equal (@($log | Where-Object { $_ -match '^POST /redfish/v1/Managers/iDRAC\.Embedded\.1/Accounts' }).Count) 0 -Msg 'Dell 不应 POST 创建账号'

    # 空槽用尽：再建第 3 个账号应返回 manual 并给手动步骤，而非 POST/失败
    Assert-Equal (Ensure-Account -Username 'user3' -Password 'User3Pass1') 'manual' -Msg 'Dell 无空槽时应返回 manual'
    Assert-Equal ($script:LastAccountManualSteps -match '空账号槽') $true -Msg 'Dell 无空槽时应提示空槽耗尽并给手动步骤'

    # Mock 按文档拒绝 POST：ManagerAccountCollection 仅 GET/PATCH
    $threwPost = $false
    try {
        $null = Post-Rf -Path '/redfish/v1/Managers/iDRAC.Embedded.1/Accounts' -Json '{"UserName":"x"}'
    } catch {
        $threwPost = $true
        Assert-Equal ($_.Exception.Message -match '405') $true -Msg 'Dell POST 创建应返回 405'
    }
    Assert-Equal $threwPost $true -Msg 'Dell Mock 必须拒绝 POST 账号创建'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 2. HPE / 华为 / 浪潮：根 AccountService，POST 创建（HPE Gen9 OEM 重试）====
foreach ($brand in @('HPE', 'Huawei', 'Inspur')) {
    $state = Join-Path $env:TEMP ('mb-' + $brand + '-acc-' + [guid]::NewGuid().ToString('N') + '.json')
    Set-MockDb -Path $state
    Start-Mock -AuthMode Basic -Brand $brand -StateFile $state
    try {
        Connect-HDM -Base $MockBase -User admin -Pass admin
        Assert-Equal $script:RfRes.Brand $brand -Msg ("$brand 应识别正确")
        Assert-Equal $script:RfRes.Accounts '/redfish/v1/AccountService/Accounts' -Msg ("$brand Accounts 应在根")
        Assert-Equal (Get-ProfileCapability -Brand $brand -Name 'accountsWrite') $true -Msg ("$brand accountsWrite 应为 true")
        Assert-Equal (Get-ProfileCapability -Brand $brand -Name 'accountsCreate') 'post' -Msg ("$brand accountsCreate 应为 post")

        $list = Get-AccountList
        Assert-Equal @($list).Count 1 -Msg ("$brand 初始账号应为 1 个")
        Assert-Equal $list[0].UserName 'admin'

        Assert-Equal (Disable-PasswordComplexity) $false -Msg ("$brand Mock 未提供 PasswordPolicy，应返回 $false")
        Assert-Equal ($script:LastComplexityManualSteps -match '手动') $true -Msg ("$brand 密码策略不支持时应给出手动步骤")

        Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg ("$brand 已存在账号应 reset")
        Assert-Equal (Ensure-Account -Username 'taobao' -Password 'Taobao123') 'created' -Msg ("$brand 不存在账号应 created")
        $list2 = Get-AccountList
        Assert-Equal @($list2).Count 2 -Msg ("$brand 创建后账号列表应为 2 个")
        $taobao = @($list2 | Where-Object { $_.UserName -eq 'taobao' })[0]
        Assert-Equal $taobao.RoleId 'Administrator' -Msg ("$brand 创建账号角色应为 Administrator")

        $log = Get-LogLines
        Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/Accounts/1 200') $true -Msg ("$brand admin 重置应落根集合")
        Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') $true -Msg ("$brand taobao 创建应落根集合")
        if ($brand -eq 'HPE') {
            # HPE Gen9：标准 POST 400 → 带 Oem.Hp.LoginName 重试 201
            Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 400') $true -Msg 'HPE 标准 POST 应被 Gen9 Mock 拒绝（400）'
            $idx400 = [Array]::IndexOf($log, 'POST /redfish/v1/AccountService/Accounts 400')
            $idx201 = [Array]::IndexOf($log, 'POST /redfish/v1/AccountService/Accounts 201')
            Assert-Equal ($idx400 -lt $idx201) $true -Msg 'HPE OEM 重试应发生在标准 POST 400 之后'
        }
    } finally {
        Stop-Mock
        Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    }
}

# ==== 3. 联想：仅支持改密（accountsCreate=manual），建号跳过并给手动步骤，不 POST ====
$state = Join-Path $env:TEMP ('mb-lenovo-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
Start-Mock -AuthMode Basic -Brand 'Lenovo' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'Lenovo'
    Assert-Equal $script:RfRes.Accounts '/redfish/v1/AccountService/Accounts'
    Assert-Equal (Get-ProfileCapability -Brand 'Lenovo' -Name 'accountsWrite') $true
    Assert-Equal (Get-ProfileCapability -Brand 'Lenovo' -Name 'accountsCreate') 'manual'

    $list = Get-AccountList
    Assert-Equal @($list).Count 1 -Msg 'Lenovo 初始账号应为 1 个'
    Assert-Equal (Disable-PasswordComplexity) $false
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg 'Lenovo 已存在账号应 reset'
    Assert-Equal (Ensure-Account -Username 'taobao' -Password 'Taobao123') 'manual' -Msg 'Lenovo 不存在账号应返回 manual'
    Assert-Equal ($script:LastAccountManualSteps -match '手动') $true -Msg 'Lenovo 手动建号应给出明确步骤'
    $list2 = Get-AccountList
    Assert-Equal @($list2).Count 1 -Msg 'Lenovo 不应创建新账号'

    $log = Get-LogLines
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/Accounts/1 200') $true
    Assert-Equal (@($log | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts' }).Count) 0 -Msg 'Lenovo Ensure-Account 不应 POST'

    # Mock 按文档拒绝 POST（Lenovo 5 版账号章节只有 GET/PATCH）
    $threwPost = $false
    try {
        $null = Post-Rf -Path '/redfish/v1/AccountService/Accounts' -Json '{"UserName":"x"}'
    } catch {
        $threwPost = $true
        Assert-Equal ($_.Exception.Message -match '405') $true -Msg 'Lenovo POST 创建应返回 405'
    }
    Assert-Equal $threwPost $true -Msg 'Lenovo Mock 必须拒绝 POST 账号创建'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 4. H3C 行为回归：与现有 test-accounts.ps1 的账号结果一致 ====
$state = Join-Path $env:TEMP ('mb-h3c-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
Start-Mock -AuthMode Basic -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'H3C'
    Assert-Equal $script:RfRes.Accounts '/redfish/v1/AccountService/Accounts'
    Assert-Equal (Get-ProfileCapability -Brand 'H3C' -Name 'accountsCreate') 'post'

    $list = Get-AccountList
    Assert-Equal @($list).Count 1 -Msg 'H3C 初始账号应为 1 个（admin）'
    Assert-Equal $list[0].Id '1'
    Assert-Equal $list[0].UserName 'admin'
    Assert-Equal $list[0].RoleId 'Administrator'
    Assert-Equal $list[0].Enabled $true

    Assert-Equal (Disable-PasswordComplexity) $true -Msg 'H3C 复杂度端点存在时应返回 $true'
    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg 'H3C 已存在账号应 reset'
    Assert-Equal (Ensure-Account -Username 'taobao' -Password 'Taobao123') 'created' -Msg 'H3C 不存在账号应 created'
    $list2 = Get-AccountList
    Assert-Equal @($list2).Count 2 -Msg 'H3C 创建后账号列表应为 2 个'
    Assert-Equal (@($list2 | Where-Object { $_.UserName -eq 'taobao' })[0].RoleId) 'Administrator'

    $log = Get-LogLines
    $ppIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/PasswordPolicy 200')
    $accIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/Accounts/1 200')
    Assert-Equal ($ppIdx -ge 0) $true -Msg 'H3C LogFile 应含复杂度 PATCH'
    Assert-Equal ($accIdx -ge 0) $true -Msg 'H3C LogFile 应含 admin 账号 PATCH'
    Assert-Equal ($ppIdx -lt $accIdx) $true -Msg 'H3C 复杂度 PATCH 应先于账号 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') $true -Msg 'H3C LogFile 应含 taobao 创建 POST'
    Assert-Equal ([string]::IsNullOrEmpty($script:LastComplexityManualSteps)) $true -Msg 'H3C 不应输出手动步骤'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 5. 未确认品牌（Unknown）：Apply 跳过账号并提示，不写 AccountService ====
$tmpMap = Join-Path $env:TEMP ('mb-unknown-map-' + [guid]::NewGuid().ToString('N') + '.json')
$unknownMap = @{ brand = 'Unknown'; items = @{} }
[IO.File]::WriteAllText($tmpMap, ($unknownMap | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
$state = Join-Path $env:TEMP ('mb-unknown-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
$applyCsv = Join-Path $env:TEMP ('mb-unknown-acc-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'Unknown' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-Brand', 'Unknown', '-MapPath', $tmpMap, '-Confirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('Unknown Apply 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal (@($log | Where-Object { $_ -match '^(PATCH|POST|DELETE) .*AccountService' }).Count) 0 -Msg 'Unknown Apply 不应写 AccountService'
    Assert-Contains $r.Output '已跳过账号' 'Unknown Apply 屏幕输出应含账号跳过提示'
    $csv = Import-Csv -LiteralPath $applyCsv
    Assert-Equal (@($csv | Where-Object { $_.类型 -eq '账号' -and $_.结果 -eq '跳过' -and $_.说明 -match '已跳过账号' }).Count) 1 -Msg 'Unknown CSV 应含账号跳过行'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmpMap -Force -ErrorAction SilentlyContinue
}

# ==== 6. 标准品牌密码策略仅暴露 Enabled：不得 PATCH（避免关掉整个策略），返回手动步骤 ====
$state = Join-Path $env:TEMP ('mb-hpe-policy-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state -PolicyEnabledOnly
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'HPE'
    Assert-Equal $script:RfRes.PasswordPolicy '/redfish/v1/AccountService/PasswordPolicy' -Msg '应解析出 PasswordPolicy 端点'
    $ok = Disable-PasswordComplexity
    Assert-Equal $ok $false -Msg '仅有 Enabled 字段时不得视为关闭成功'
    Assert-Equal (-not [string]::IsNullOrWhiteSpace($script:LastComplexityManualSteps)) $true -Msg '应返回手动步骤'
    $log = Get-LogLines
    Assert-Equal (@($log | Where-Object { $_ -eq 'GET /redfish/v1/AccountService/PasswordPolicy 200' }).Count -ge 1) $true -Msg '应读取 PasswordPolicy 探测字段'
    Assert-Equal @($log | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/PasswordPolicy' }).Count 0 -Msg '只有 Enabled 字段时不得 PATCH 整个密码策略'
    $db = Get-Content -LiteralPath $state -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ($db.PSObject.Properties.Name -contains 'policy_enabled') $false -Msg '未 PATCH 时不应写入 policy_enabled（Enabled 保持 true）'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 7. 非 H3C CheckAll：账号核对按 accountsWrite 能力执行（HPE 列出账号行） ====
$state = Join-Path $env:TEMP ('mb-hpe-check-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
$checkCsv = Join-Path $env:TEMP ('mb-hpe-check-acc-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Brand', 'HPE', '-OutCsv', $checkCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('HPE CheckAll 应正常退出(0)（输出：' + $r.Output + '）')
    $csv = Import-Csv -LiteralPath $checkCsv
    $accRows = @($csv | Where-Object { $_.Category -eq '账号' })
    Assert-Equal $accRows.Count 2 -Msg 'HPE CheckAll 应列出 admin/taobao 两条账号行'
    Assert-Equal (@($accRows | Where-Object { $_.Item -eq 'admin' }).Count) 1 -Msg 'HPE 账号行应含 admin'
    Assert-Equal (@($accRows | Where-Object { $_.Item -eq 'taobao' }).Count) 1 -Msg 'HPE 账号行应含 taobao'
    Assert-Equal ([string](@($accRows | Where-Object { $_.Item -eq 'admin' })[0].Verdict)) '需确认' -Msg 'admin 存在但密码不可验证 → 需确认'
    Assert-Equal ([string](@($accRows | Where-Object { $_.Item -eq 'taobao' })[0].Verdict)) '不符合' -Msg 'taobao 不存在 → 不符合'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $checkCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-multibrand-accounts.ps1 全部通过'
