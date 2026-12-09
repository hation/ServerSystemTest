# tests/test-orchestrator.ps1
# 批量编排、状态落库、汇总与清理（Bat-Deploy-Lib.ps1 / Bat-Report.ps1）契约测试。
# 全部使用 HostRunner/函数桩，不访问网络、不启动 Mock、不残留临时文件。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-orchestrator.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"
. "$PSScriptRoot/../scripts/Bat-Monitor.ps1"
. "$PSScriptRoot/../scripts/Bat-Deploy-Lib.ps1"
. "$PSScriptRoot/../scripts/Bat-Report.ps1"

function New-TestHost {
    param(
        [string]$Ip,
        [bool]$Allowed = $true,
        [string]$State = 'DISCOVERED',
        [bool]$AllowReinstall = $true
    )
    return [pscustomobject]@{
        ip             = $Ip
        brand          = 'H3C'
        hostname       = ('node-' + $Ip.Replace('.', ''))
        diskIndex      = 0
        allowReinstall = $AllowReinstall
        allowed        = $Allowed
        bmcCredRef     = $Ip
        state          = $State
        reason         = ''
        attempts       = 0
    }
}

function New-TestPlan {
    param([object[]]$Hosts, [string]$CredentialsFile = '')
    return [pscustomobject]@{
        planId          = 'test-plan'
        os              = 'kylin'
        iso             = 'D:\iso\os.iso'
        credentialsFile = $CredentialsFile
        share           = [pscustomobject]@{ path = ''; unc = '' }
        raid            = [pscustomobject]@{ level = 'RAID1' }
        firmware        = [pscustomobject]@{ minHdm = '3.31'; onUnsupported = 'gate' }
        hosts           = @($Hosts)
    }
}

$tmp = Join-Path $env:TEMP ('batorch-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    # ===== 1) 白名单、失败隔离、状态落库、异常脱敏 =====
    $plan = New-TestPlan -Hosts @(
        (New-TestHost '10.0.0.1' $true 'DISCOVERED'),
        (New-TestHost '10.0.0.2' $false 'DISCOVERED'),
        (New-TestHost '10.0.0.3' $true 'FAILED(TIMEOUT)')
    )
    $script:calls = New-Object System.Collections.Generic.List[string]
    $runner = {
        param($h)
        [void]$script:calls.Add([string]$h.ip)
        if ([string]$h.ip -eq '10.0.0.1') { throw 'BMC 异常 password=TopSecret!' }
    }
    $r = Invoke-BatInstall -Plan $plan -Concurrency 1 -HostRunner $runner

    Assert-Equal 2 $script:calls.Count '只调用 allowed=true 的主机'
    Assert-True (-not $script:calls.Contains('10.0.0.2')) 'allowed=false 主机不得被调用'
    Assert-Equal 'DISCOVERED' (@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.2' })[0].state) 'allowed=false 主机状态保持不变'
    Assert-True ((@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.1' })[0].state) -like 'FAILED*') '单台异常应标记 FAILED*'
    Assert-Equal 'DONE_UNVERIFIED' (@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.3' })[0].state) '其他主机应继续执行'
    Assert-Equal 1 (@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.1' })[0].attempts) '主线程应累加 attempts'
    $failedResult = @($r.Results | Where-Object { $_.Ip -eq '10.0.0.1' })[0]
    Assert-True ($failedResult.Reason -notmatch 'TopSecret') '异常消息不得包含明文口令'
    Assert-True ($failedResult.Reason -match '\*\*\*') '异常消息中口令应被脱敏'

    # ===== 2) -OnlyFailed 只重试失败项；Resumed 统计实际执行数 =====
    $plan2 = New-TestPlan -Hosts @(
        (New-TestHost '10.0.0.11' $true 'FAILED(TIMEOUT)'),
        (New-TestHost '10.0.0.12' $true 'DISCOVERED')
    )
    $script:calls2 = New-Object System.Collections.Generic.List[string]
    $runner2 = { param($h) [void]$script:calls2.Add([string]$h.ip) }
    $r2 = Invoke-BatInstall -Plan $plan2 -OnlyFailed -Concurrency 1 -HostRunner $runner2
    Assert-Equal 1 $script:calls2.Count '-OnlyFailed 只调用失败主机'
    Assert-Equal '10.0.0.11' $script:calls2[0] '-OnlyFailed 命中失败主机'
    Assert-Equal 1 $r2.Resumed 'Resumed 应等于本次实际执行数'
    Assert-Equal 'DISCOVERED' (@($plan2.hosts | Where-Object { $_.ip -eq '10.0.0.12' })[0].state) '非失败项不重跑'

    # ===== 3) -StopOnError：首个失败后不启动后续主机 =====
    $plan3 = New-TestPlan -Hosts @(
        (New-TestHost '10.0.0.21'),
        (New-TestHost '10.0.0.22'),
        (New-TestHost '10.0.0.23')
    )
    $script:calls3 = New-Object System.Collections.Generic.List[string]
    $runner3 = {
        param($h)
        [void]$script:calls3.Add([string]$h.ip)
        if ([string]$h.ip -eq '10.0.0.21') { throw 'boom' }
    }
    $r3 = Invoke-BatInstall -Plan $plan3 -StopOnError -Concurrency 1 -HostRunner $runner3
    Assert-Equal 1 $script:calls3.Count 'StopOnError 后不再启动后续主机'
    Assert-Equal 1 $r3.Resumed 'StopOnError 时 Resumed 为实际执行数'
    Assert-Equal 'DISCOVERED' (@($plan3.hosts | Where-Object { $_.ip -eq '10.0.0.22' })[0].state) '未执行主机状态不变'

    # ===== 4) allowReinstall=false 的 -Yes 闸门 =====
    $plan4 = New-TestPlan -Hosts @((New-TestHost '10.0.0.31' $true 'DISCOVERED' $false))
    $script:calls4 = New-Object System.Collections.Generic.List[string]
    $runner4 = { param($h) [void]$script:calls4.Add([string]$h.ip) }

    $r4a = Invoke-BatInstall -Plan $plan4 -Concurrency 1 -HostRunner $runner4
    Assert-Equal 0 $script:calls4.Count '未加 -Yes 时不得执行不可重装主机'
    Assert-Equal 'FAILED(NEEDS_CONFIRMATION)' (@($plan4.hosts | Where-Object { $_.ip -eq '10.0.0.31' })[0].state) '未确认时应标记 FAILED(NEEDS_CONFIRMATION)'
    Assert-Equal 1 @($r4a.Results).Count '闸门失败也应产生结果'

    $r4b = Invoke-BatInstall -Plan $plan4 -Concurrency 1 -HostRunner $runner4 -Yes -PlanDir $tmp
    Assert-Equal 1 $script:calls4.Count '加 -Yes 后应执行'
    Assert-Equal 'DONE_UNVERIFIED' (@($plan4.hosts | Where-Object { $_.ip -eq '10.0.0.31' })[0].state) '加 -Yes 后应完成'
    Assert-Equal 1 $r4b.Resumed '-Yes 重跑时 Resumed=1'

    # ===== 5) journal.jsonl 记录 ip/state/attempt =====
    $journalPath = Join-Path $tmp 'journal.jsonl'
    Assert-True (Test-Path -LiteralPath $journalPath -PathType Leaf) '应写入 journal.jsonl'
    $journalLines = @(Get-Content -LiteralPath $journalPath -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    Assert-True ($journalLines.Count -ge 1) 'journal 至少一条记录'
    $record = $journalLines[0] | ConvertFrom-Json
    Assert-Equal '10.0.0.31' $record.ip 'journal 记录 ip'
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$record.state)) 'journal 记录 state'
    Assert-True ($null -ne $record.attempt) 'journal 记录 attempt'

    # ===== 6) 批次状态只统计 allowed 主机 =====
    $plan5 = New-TestPlan -Hosts @(
        (New-TestHost '10.0.0.41' $true 'DONE_UNVERIFIED'),
        (New-TestHost '10.0.0.42' $true 'FAILED(TIMEOUT)'),
        (New-TestHost '10.0.0.43' $false 'DONE_UNVERIFIED'),
        (New-TestHost '10.0.0.44' $true 'DISCOVERED')
    )
    $status = Get-BatBatchStatus -Plan $plan5
    Assert-Equal 3 $status.Total 'Total 只统计 allowed 主机'
    Assert-Equal 1 $status.Done 'Done 统计 DONE_UNVERIFIED'
    Assert-Equal 1 $status.Failed 'Failed 统计 FAILED*'
    Assert-Equal 1 $status.Skipped 'Skipped 为剩余 allowed 主机'

    # ===== 7) 汇总 CSV/Markdown：表头、转义、脱敏、DONE_UNVERIFIED 与 DHCP 提示 =====
    $secret = 'S3cret!Passw0rd'
    $credFile = Join-Path $tmp 'creds.json'
    [pscustomobject]@{
        system = [pscustomobject]@{ sysUser = 'root'; sysPassword = $secret; rootPassword = $secret; sshPublicKey = 'ssh-rsa AAA' }
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $credFile -Encoding UTF8

    $plan6 = New-TestPlan -CredentialsFile $credFile -Hosts @(
        (New-TestHost '10.0.0.61' $true 'DONE_UNVERIFIED'),
        (New-TestHost '10.0.0.62' $true 'FAILED(TIMEOUT)')
    )
    $plan6.hosts[0].hostname = 'node,061'
    $plan6.hosts[0] | Add-Member -MemberType NoteProperty -Name 'startedAt' -Value '2026-12-09T10:00:00+08:00' -Force
    $plan6.hosts[0] | Add-Member -MemberType NoteProperty -Name 'finishedAt' -Value '2026-12-09T10:10:00+08:00' -Force
    $plan6.hosts[0] | Add-Member -MemberType NoteProperty -Name 'evidence' -Value ([pscustomobject]@{ NewIp = '10.0.1.61' }) -Force
    $plan6.hosts[1].reason = '等待安装完成超时'

    $outDir = Join-Path $tmp 'out'
    $paths = Write-BatSummary -Plan $plan6 -OutputDir $outDir
    Assert-True (Test-Path -LiteralPath $paths.CsvPath -PathType Leaf) '应生成 hosts.csv'
    Assert-True (Test-Path -LiteralPath $paths.MdPath -PathType Leaf) '应生成 summary.md'

    $csvLines = @(Get-Content -LiteralPath $paths.CsvPath -Encoding UTF8)
    Assert-Equal 'ip,brand,hostname,state,reason,startedAt,finishedAt,evidence' $csvLines[0] 'CSV 表头逐字匹配'
    $csvRaw = Get-Content -LiteralPath $paths.CsvPath -Raw -Encoding UTF8
    Assert-True ($csvRaw -match '"node,061"') '含逗号字段应被引号转义'
    Assert-True ($csvRaw -notmatch [regex]::Escape($secret)) 'CSV 不得包含口令'

    $mdRaw = Get-Content -LiteralPath $paths.MdPath -Raw -Encoding UTF8
    Assert-True ($mdRaw -match 'DONE_UNVERIFIED') 'summary.md 应提到 DONE_UNVERIFIED'
    Assert-True ($mdRaw -match 'DHCP') 'summary.md 应提示到 DHCP/交换机查询新 IP'
    Assert-True ($mdRaw -notmatch [regex]::Escape($secret)) 'summary.md 不得包含口令'

    # ===== 8) 清理：只触达 allowed 主机；单台失败不阻断 =====
    $plan7 = New-TestPlan -Hosts @(
        (New-TestHost '10.0.0.71' $true 'DONE_UNVERIFIED'),
        (New-TestHost '10.0.0.72' $false 'DONE_UNVERIFIED'),
        (New-TestHost '10.0.0.73' $true 'DONE_UNVERIFIED')
    )
    $script:cleanupLog = New-Object System.Collections.Generic.List[string]
    $script:dismountCount = 0
    function Dismount-BatVirtualMedia {
        param([string]$Slot)
        $script:dismountCount++
        [void]$script:cleanupLog.Add($Slot)
        if ($script:dismountCount -eq 4) { throw 'dismount 失败 password=CleanSecret' }
    }
    function Invoke-BatBootOverrideReset {
        param([string]$SystemPath = '/redfish/v1/Systems/1')
        [void]$script:cleanupLog.Add('reset')
        return $true
    }
    $cleanup = Invoke-BatCleanup -Plan $plan7 -Yes
    Assert-Equal 1 $cleanup.Cleaned '成功清理 1 台'
    Assert-Equal 1 $cleanup.Failed '失败清理 1 台'
    Assert-Equal 2 @($cleanup.Results).Count '只返回 allowed 主机结果'
    Assert-True (-not (@($cleanup.Results) | Where-Object { $_.Ip -eq '10.0.0.72' })) 'allowed=false 主机不清理'
    Assert-Equal $script:cleanupLog.ToArray() @('CD', 'HD', 'reset', 'CD', 'HD') '清理顺序：卸载 CD/HD、回落引导，失败不阻断下一台'
    $failedCleanup = @($cleanup.Results | Where-Object { -not $_.Ok })[0]
    Assert-True ($failedCleanup.Reason -notmatch 'CleanSecret') '清理异常消息不得包含明文口令'

    # ===== 9) Read-BatSystemSecrets：必填校验与脱敏 =====
    $secrets = Read-BatSystemSecrets -Path $credFile
    Assert-Equal 'root' $secrets.sysUser '读取 system.sysUser'
    Assert-Equal $secret $secrets.sysPassword '读取 system.sysPassword'
    $badSecrets = Join-Path $tmp 'bad-secrets.json'
    ('{"system":{"sysUser":"root","sysPassword":""}}') | Set-Content -LiteralPath $badSecrets -Encoding UTF8
    $threw = $false
    try {
        Read-BatSystemSecrets -Path $badSecrets | Out-Null
    } catch {
        $threw = $true
        Assert-True ($_.Exception.Message -match 'CREDENTIAL_MISSING') '缺少系统口令应报 CREDENTIAL_MISSING'
    }
    Assert-True $threw '缺少系统口令应抛错'

    Write-Output 'test-orchestrator: PASS'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
