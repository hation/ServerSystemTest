# tests/test-bmc-account.ps1
# BMC/HDM 运维账号管理（Bat-BmcAccount.ps1）契约测试，走本地 Mock Redfish。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bmc-account.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"
$root = Split-Path -Parent $PSScriptRoot
. "$root/scripts/Bat-Common.ps1"
Import-BatVendorLib -Root $root
. "$root/scripts/Bat-Plan.ps1"
. "$root/scripts/Bat-Deploy-Lib.ps1"
. "$root/scripts/Bat-BmcAccount.ps1"
# dot-source 仅导出 Set-MockDb 等 helper，不自动启动服务器
. "$PSScriptRoot/Mock-Redfish-Server.ps1"

# 自有日志记录桩：覆盖模块 Write-BatLog，用探针证明记录生效，再断言日志不含口令。
$script:batLogMessages = New-Object System.Collections.Generic.List[string]
function Write-BatLog {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
        [string]$Level = 'INFO',
        [string]$HostIp = '',
        [string]$LogFile = ''
    )
    [void]$script:batLogMessages.Add(('[{0}]{1} {2}' -f $Level.ToUpperInvariant(), $(if ($HostIp) { " [$HostIp]" } else { '' }), $Message))
}

function Get-TestMockPort {
    param([int]$Preferred = 19260)
    foreach ($p in (@($Preferred) + (19261..19279))) {
        $listener = $null
        try {
            $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $p)
            $listener.Start()
            $listener.Stop()
            return $p
        } catch {
            if ($null -ne $listener) { try { $listener.Stop() } catch { } }
        }
    }
    throw '找不到可用的 Mock 端口'
}

$mockPort = Get-TestMockPort
$state = Join-Path $env:TEMP ("mockacct-" + [guid]::NewGuid().ToString('N') + '.json')
$log = Join-Path $env:TEMP ("mockacct-" + [guid]::NewGuid().ToString('N') + '.log')
$tmp = Join-Path $env:TEMP ("batacct-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
Set-MockDb -Path $state

$p = Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$PSScriptRoot/Mock-Redfish-Server.ps1",
    '-Port', "$mockPort", '-StateFile', $state, '-LogFile', $log
)

try {
    $ready = $false
    for ($i = 0; $i -lt 100; $i++) {
        if ($p.HasExited) { break }
        try {
            $client = New-Object System.Net.Sockets.TcpClient
            $client.Connect('127.0.0.1', $mockPort)
            $client.Close()
            $ready = $true
            break
        } catch {
            Start-Sleep -Milliseconds 200
        }
    }
    if (-not $ready) { throw "Mock 启动失败（port=$mockPort）" }
    Start-Sleep -Milliseconds 300

    Write-BatLog -Message 'log-probe'
    Assert-True ($script:batLogMessages -contains '[INFO] log-probe') '日志记录桩应能捕获模块日志'

    $mockBase = "http://127.0.0.1:$mockPort"
    $adminCred = @{ user = 'admin'; pass = 'admin' }
    $opsUser = 'opsadmin'
    $opsPass = 'T3st!OpsPassw0rd'

    function Get-PostCount {
        if (-not (Test-Path -LiteralPath $log -PathType Leaf)) { return 0 }
        return @(Get-Content -LiteralPath $log -Encoding UTF8 |
                Where-Object { $_ -match '^POST\s+/redfish/v1/AccountService/Accounts' }).Count
    }

    # ===== 1) EnsureOps 幂等 + 动作：首次 created，第二次 reset，POST 增量恰为 1 =====
    $postBefore = Get-PostCount
    $action1 = Ensure-BatOpsAccount -HostEntry ([pscustomobject]@{ ip = $mockBase }) -Credential $adminCred -Username $opsUser -Password $opsPass
    $action2 = Ensure-BatOpsAccount -HostEntry ([pscustomobject]@{ ip = $mockBase }) -Credential $adminCred -Username $opsUser -Password $opsPass
    $postAfter = Get-PostCount

    Assert-Equal $action1 'created' '首次 EnsureOps 应返回 created'
    Assert-Equal $action2 'reset' '重复 EnsureOps 应返回 reset'
    Assert-Equal ($postAfter - $postBefore) 1 '同账号 EnsureOps 只应 POST 创建一次'

    $logRaw = @(Get-Content -LiteralPath $log -Encoding UTF8) -join "`n"
    Assert-True ($logRaw -notmatch [regex]::Escape($opsPass)) 'Mock 路径日志不得出现运维账号明文口令'
    $moduleLogRaw = $script:batLogMessages -join "`n"
    Assert-True ($moduleLogRaw -notmatch [regex]::Escape($opsPass)) '模块日志不得出现运维账号明文口令'

    # ===== 2) 异常消息脱敏 =====
    $threw = $false
    try {
        Ensure-BatOpsAccount -HostEntry ([pscustomobject]@{ ip = 'http://127.0.0.1:1' }) -Credential @{ user = 'admin'; pass = $opsPass } -Username $opsUser -Password $opsPass
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -notmatch [regex]::Escape($opsPass)) '异常消息不得包含明文口令'
    }
    Assert-True $threw '连接失败应抛错'

    # ===== 3) 批量动作需要 -Yes，且 -Concurrency 非 1 应显式拒绝 =====
    $credFile = Join-Path $tmp 'creds.json'
    $credMap = @{}
    $credMap[$mockBase] = [pscustomobject]@{ user = 'admin'; pass = 'admin' }
    $credMap['share'] = [pscustomobject]@{ user = 'osdeploy'; pass = 'sharepass' }
    $credMap | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $credFile -Encoding UTF8

    $plan = [pscustomobject]@{
        hosts = @(
            [pscustomobject]@{ ip = $mockBase; bmcCredRef = $mockBase; allowed = $true; state = 'DISCOVERED' },
            [pscustomobject]@{ ip = 'http://127.0.0.1:1'; bmcCredRef = 'http://127.0.0.1:1'; allowed = $false; state = 'DISCOVERED' }
        )
        credentialsFile = $credFile
    }
    $batchPass = 'Batch!Passw0rd'
    $threw = $false
    try {
        Invoke-BatBmcAccount -Plan $plan -Action 'EnsureOps' -User 'batchops' -Password $batchPass
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match '\-Yes') '未确认时应提示 -Yes'
    }
    Assert-True $threw '未加 -Yes 时整批应抛错'

    $threw = $false
    try {
        Invoke-BatBmcAccount -Plan $plan -Action 'EnsureOps' -User 'batchops' -Password $batchPass -Yes -Concurrency 2
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match 'Concurrency') '-Concurrency 非 1 时应显式报错'
    }
    Assert-True $threw '-Concurrency 非 1 不得被静默忽略'

    $postBeforeBatch = Get-PostCount
    $result = Invoke-BatBmcAccount -Plan $plan -Action 'EnsureOps' -User 'batchops' -Password $batchPass -Yes
    $postAfterBatch = Get-PostCount
    Assert-Equal $result.Total 1 '只处理 allowed 主机'
    Assert-Equal $result.Ok 1 'mock 主机应成功'
    Assert-Equal $result.Failed 0 '不应有失败'
    Assert-Equal @($result.Results).Count 1 'allowed=false 主机不产生结果'
    Assert-Equal @($result.Results)[0].Action 'created' '首次批量 Ensure 结果动作应为 created'
    Assert-Equal ($postAfterBatch - $postBeforeBatch) 1 '批量首次创建应只 POST 一次'
    $batchLogRaw = @(Get-Content -LiteralPath $log -Encoding UTF8) -join "`n"
    Assert-True ($batchLogRaw -notmatch [regex]::Escape($batchPass)) 'Mock 路径日志不得出现批量账号口令'
    Assert-True (($script:batLogMessages -join "`n") -notmatch [regex]::Escape($batchPass)) '模块日志不得出现批量账号口令'

    # ===== 4) 单台失败不阻断其他主机；重复 Ensure 动作应为 reset 且不再 POST =====
    $plan2 = [pscustomobject]@{
        hosts = @(
            [pscustomobject]@{ ip = $mockBase; bmcCredRef = $mockBase; allowed = $true; state = 'DISCOVERED' },
            [pscustomobject]@{ ip = 'http://127.0.0.1:1'; bmcCredRef = 'http://127.0.0.1:1'; allowed = $true; state = 'DISCOVERED' }
        )
        credentialsFile = $credFile
    }
    $postBeforeSecond = Get-PostCount
    $result2 = Invoke-BatBmcAccount -Plan $plan2 -Action 'EnsureOps' -User 'batchops' -Password $batchPass -Yes
    $postAfterSecond = Get-PostCount
    Assert-Equal $result2.Total 2 '两台 allowed 主机都纳入'
    Assert-Equal $result2.Ok 1 '可 reachable 主机成功'
    Assert-Equal $result2.Failed 1 '不可达主机失败但不阻断'
    $goodResult = @($result2.Results | Where-Object { $_.Ok })[0]
    Assert-Equal $goodResult.Action 'reset' '重复批量 Ensure 结果动作应为 reset'
    Assert-Equal ($postAfterSecond - $postBeforeSecond) 0 '重复 Ensure 不应新增 POST'
    $badResult = @($result2.Results | Where-Object { -not $_.Ok })[0]
    Assert-True ($badResult.Reason -notmatch [regex]::Escape($batchPass)) '失败结果不得包含明文口令'
    Assert-True ($null -ne $badResult.PSObject.Properties['Action']) '失败结果也应包含 Action 字段'

    Write-Output 'test-bmc-account: PASS'
} finally {
    if ($null -ne $p -and -not $p.HasExited) {
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        $p.WaitForExit(5000) | Out-Null
    }
    Remove-Item -LiteralPath $state, $log -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
