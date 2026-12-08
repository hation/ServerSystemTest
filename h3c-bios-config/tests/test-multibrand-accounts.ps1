# tests/test-multibrand-accounts.ps1
# Task 10 测试：账号管理多品牌适配（Dell Manager 下账号集合、HPE/华为/联想根账号、
# 密码策略不支持分支、H3C 行为回归、未开放品牌 Apply 门控）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-accounts.ps1

$ErrorActionPreference = 'Stop'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:applyScript = Join-Path $script:rootDir 'scripts\H3C-Apply-All.ps1'
$MockBase = Get-TestMockBase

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

# ==== 1. Dell：AccountService 在 Managers/<id>/AccountService，账号读写落在 Manager 集合 ====
$state = Join-Path $env:TEMP ('mb-dell-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
Start-Mock -AuthMode Basic -Brand 'Dell' -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'Dell' -Msg 'Dell Mock 应识别为 Dell'
    Assert-Equal $script:RfRes.AccountService '/redfish/v1/Managers/iDRAC.Embedded.1/AccountService' -Msg 'Dell AccountService 应在 Manager 下'
    Assert-Equal $script:RfRes.Accounts '/redfish/v1/Managers/iDRAC.Embedded.1/AccountService/Accounts' -Msg 'Dell Accounts 应指向 Manager 集合'

    $list = Get-AccountList
    Assert-Equal @($list).Count 1 -Msg 'Dell 初始账号应为 1 个（admin）'
    Assert-Equal $list[0].UserName 'admin'
    Assert-Equal $list[0].RoleId 'Administrator'

    # 密码策略不支持：返回 $false 且给出手动步骤，不阻断账号操作
    $pwMin = Get-PasswordMinLength
    Assert-Equal $pwMin 8 -Msg 'Dell 密码最小长度缺省回退 8'
    Assert-Equal (Disable-PasswordComplexity) $false -Msg 'Dell Mock 未提供 PasswordPolicy，应返回 $false'
    Assert-Equal ($script:LastComplexityManualSteps -match '手动') $true -Msg 'Dell 密码策略不支持时应给出手动步骤'

    Assert-Equal (Ensure-Account -Username 'admin' -Password 'NewPass123') 'reset' -Msg 'Dell 已存在账号应 reset'
    Assert-Equal (Ensure-Account -Username 'taobao' -Password 'Taobao123') 'created' -Msg 'Dell 不存在账号应 created'
    $list2 = Get-AccountList
    Assert-Equal @($list2).Count 2 -Msg 'Dell 创建后账号列表应为 2 个'
    $taobao = @($list2 | Where-Object { $_.UserName -eq 'taobao' })[0]
    Assert-Equal $taobao.RoleId 'Administrator' -Msg 'Dell 创建账号角色应为 Administrator'

    $log = Get-LogLines
    Assert-Equal ($log -contains 'PATCH /redfish/v1/Managers/iDRAC.Embedded.1/AccountService/Accounts/1 200') $true -Msg 'Dell admin 重置应落 Manager 集合'
    Assert-Equal ($log -contains 'POST /redfish/v1/Managers/iDRAC.Embedded.1/AccountService/Accounts 201') $true -Msg 'Dell taobao 创建应落 Manager 集合'
    Assert-Equal (@($log | Where-Object { $_ -match '^(PATCH|POST) /redfish/v1/AccountService/Accounts' }).Count) 0 -Msg 'Dell 不应写根账号集合'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 2. HPE / 华为 / 联想：根 AccountService，账号创建/重置成功 ====
foreach ($brand in @('HPE', 'Huawei', 'Lenovo')) {
    $state = Join-Path $env:TEMP ('mb-' + $brand + '-acc-' + [guid]::NewGuid().ToString('N') + '.json')
    Set-MockDb -Path $state
    Start-Mock -AuthMode Basic -Brand $brand -StateFile $state
    try {
        Connect-HDM -Base $MockBase -User admin -Pass admin
        Assert-Equal $script:RfRes.Brand $brand -Msg ("$brand 应识别正确")
        Assert-Equal $script:RfRes.AccountService '/redfish/v1/AccountService' -Msg ("$brand AccountService 应在根")
        Assert-Equal $script:RfRes.Accounts '/redfish/v1/AccountService/Accounts' -Msg ("$brand Accounts 应在根")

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
    } finally {
        Stop-Mock
        Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    }
}

# ==== 3. H3C 行为回归：与现有 test-accounts.ps1 的账号结果一致 ====
$state = Join-Path $env:TEMP ('mb-h3c-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
Start-Mock -AuthMode Basic -StateFile $state
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:RfRes.Brand 'H3C'
    Assert-Equal $script:RfRes.Accounts '/redfish/v1/AccountService/Accounts'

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

# ==== 4. 未开放账号写能力的品牌（Inspur）：Apply 跳过账号并提示，不写 AccountService ====
$tmpMap = Join-Path $env:TEMP ('mb-inspur-map-' + [guid]::NewGuid().ToString('N') + '.json')
$inspurMap = @{ brand = 'Inspur'; items = @{} }
[IO.File]::WriteAllText($tmpMap, ($inspurMap | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
$state = Join-Path $env:TEMP ('mb-inspur-acc-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
$applyCsv = Join-Path $env:TEMP ('mb-inspur-acc-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'Inspur' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-Brand', 'Inspur', '-MapPath', $tmpMap, '-Confirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('Inspur Apply 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal (@($log | Where-Object { $_ -match '^(PATCH|POST|DELETE) .*AccountService' }).Count) 0 -Msg 'Inspur Apply 不应写 AccountService'
    Assert-Contains $r.Output '已跳过账号' 'Inspur Apply 屏幕输出应含账号跳过提示'
    $csv = Import-Csv -LiteralPath $applyCsv
    Assert-Equal (@($csv | Where-Object { $_.类型 -eq '账号' -and $_.结果 -eq '跳过' -and $_.说明 -match '已跳过账号' }).Count) 1 -Msg 'Inspur CSV 应含账号跳过行'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmpMap -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-multibrand-accounts.ps1 全部通过'
