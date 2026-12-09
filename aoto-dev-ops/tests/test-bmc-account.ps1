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

    $mockBase = "http://127.0.0.1:$mockPort"
    $adminCred = @{ user = 'admin'; pass = 'admin' }
    $opsUser = 'opsadmin'
    $opsPass = 'T3st!OpsPassw0rd'

    # ===== 1) EnsureOps 幂等：首次 POST 创建，第二次不重复 POST =====
    Ensure-BatOpsAccount -HostEntry ([pscustomobject]@{ ip = $mockBase }) -Credential $adminCred -Username $opsUser -Password $opsPass
    Ensure-BatOpsAccount -HostEntry ([pscustomobject]@{ ip = $mockBase }) -Credential $adminCred -Username $opsUser -Password $opsPass

    $logLines = @(Get-Content -LiteralPath $log -Encoding UTF8)
    $postCount = @($logLines | Where-Object { $_ -match '^POST\s+/redfish/v1/AccountService/Accounts' }).Count
    Assert-Equal 1 $postCount '同账号 EnsureOps 只应 POST 创建一次'
    $logRaw = $logLines -join "`n"
    Assert-True ($logRaw -notmatch [regex]::Escape($opsPass)) 'Mock 日志不得出现运维账号明文口令'

    # ===== 2) 异常消息脱敏 =====
    $threw = $false
    try {
        Ensure-BatOpsAccount -HostEntry ([pscustomobject]@{ ip = 'http://127.0.0.1:1' }) -Credential @{ user = 'admin'; pass = $opsPass } -Username $opsUser -Password $opsPass
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -notmatch [regex]::Escape($opsPass)) '异常消息不得包含明文口令'
    }
    Assert-True $threw '连接失败应抛错'

    # ===== 3) 批量动作需要 -Yes =====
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

    $result = Invoke-BatBmcAccount -Plan $plan -Action 'EnsureOps' -User 'batchops' -Password $batchPass -Yes
    Assert-Equal 1 $result.Total '只处理 allowed 主机'
    Assert-Equal 1 $result.Ok 'mock 主机应成功'
    Assert-Equal 0 $result.Failed '不应有失败'
    Assert-Equal 1 @($result.Results).Count 'allowed=false 主机不产生结果'
    $postCountAfter = @(Get-Content -LiteralPath $log -Encoding UTF8 | Where-Object { $_ -match '^POST\s+/redfish/v1/AccountService/Accounts' }).Count
    Assert-True ($postCountAfter -ge 2) 'batchops 首次 Ensure 应创建账号'
    Assert-True ((Get-Content -LiteralPath $log -Raw -Encoding UTF8) -notmatch [regex]::Escape($batchPass)) '日志不得出现批量账号口令'

    # ===== 4) 单台失败不阻断其他主机 =====
    $plan2 = [pscustomobject]@{
        hosts = @(
            [pscustomobject]@{ ip = $mockBase; bmcCredRef = $mockBase; allowed = $true; state = 'DISCOVERED' },
            [pscustomobject]@{ ip = 'http://127.0.0.1:1'; bmcCredRef = 'http://127.0.0.1:1'; allowed = $true; state = 'DISCOVERED' }
        )
        credentialsFile = $credFile
    }
    $result2 = Invoke-BatBmcAccount -Plan $plan2 -Action 'EnsureOps' -User 'batchops' -Password $batchPass -Yes
    Assert-Equal 2 $result2.Total '两台 allowed 主机都纳入'
    Assert-Equal 1 $result2.Ok '可 reachable 主机成功'
    Assert-Equal 1 $result2.Failed '不可达主机失败但不阻断'
    $badResult = @($result2.Results | Where-Object { -not $_.Ok })[0]
    Assert-True ($badResult.Reason -notmatch [regex]::Escape($batchPass)) '失败结果不得包含明文口令'

    Write-Output 'test-bmc-account: PASS'
} finally {
    if ($null -ne $p -and -not $p.HasExited) {
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        $p.WaitForExit(5000) | Out-Null
    }
    Remove-Item -LiteralPath $state, $log -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
