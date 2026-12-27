# tests/test-orchestrator.ps1
# 批量编排、状态落库、汇总与清理（Bat-Deploy-Lib.ps1 / Bat-Report.ps1）契约测试。
# 全部使用 HostRunner/函数桩，不访问网络、不启动 Mock、不残留临时文件。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-orchestrator.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"
. "$PSScriptRoot/../scripts/Bat-Precheck.ps1"
. "$PSScriptRoot/../scripts/Bat-Monitor.ps1"
. "$PSScriptRoot/../scripts/Bat-Media.ps1"
. "$PSScriptRoot/../scripts/Bat-Deploy-Lib.ps1"
. "$PSScriptRoot/../scripts/Bat-Report.ps1"
. "$PSScriptRoot/../scripts/Bat-AnswerMedia.ps1"

$tmp = Join-Path $env:TEMP ('batorch-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$script:testTmp = $tmp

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

# 每份计划使用独立目录：journal 相互隔离，且不会写到仓库/当前工作目录。
function New-TestPlan {
    param([object[]]$Hosts, [string]$CredentialsFile = '')
    $planDir = Join-Path $script:testTmp ('plan-' + [guid]::NewGuid().ToString('N'))
    return [pscustomobject]@{
        planId          = 'test-plan'
        os              = 'kylin'
        iso             = 'D:\iso\os.iso'
        credentialsFile = $CredentialsFile
        share           = [pscustomobject]@{ path = ''; unc = '' }
        raid            = [pscustomobject]@{ level = 'RAID1' }
        firmware        = [pscustomobject]@{ minHdm = '3.31'; onUnsupported = 'gate' }
        path            = (Join-Path $planDir 'plan.json')
        hosts           = @($Hosts)
    }
}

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
        return [pscustomobject]@{ State = 'DONE_UNVERIFIED'; Reason = ''; Evidence = $null }
    }
    $r = Invoke-BatInstall -Plan $plan -Concurrency 1 -HostRunner $runner

    Assert-Equal $script:calls.Count 2 '只调用 allowed=true 的主机'
    Assert-True (-not $script:calls.Contains('10.0.0.2')) 'allowed=false 主机不得被调用'
    Assert-Equal (@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.2' })[0].state) 'DISCOVERED' 'allowed=false 主机状态保持不变'
    Assert-True ((@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.1' })[0].state) -like 'FAILED*') '单台异常应标记 FAILED*'
    Assert-Equal (@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.3' })[0].state) 'DONE_UNVERIFIED' '其他主机应继续执行'
    Assert-Equal (@($plan.hosts | Where-Object { $_.ip -eq '10.0.0.1' })[0].attempts) 1 '主线程应累加 attempts'
    $failedResult = @($r.Results | Where-Object { $_.Ip -eq '10.0.0.1' })[0]
    Assert-True ($failedResult.Reason -notmatch 'TopSecret') '异常消息不得包含明文口令'
    Assert-True ($failedResult.Reason -match '\*\*\*') '异常消息中口令应被脱敏'

    # ===== 2) -OnlyFailed 只重试失败项；Resumed 统计实际执行数 =====
    $plan2 = New-TestPlan -Hosts @(
        (New-TestHost '10.0.0.11' $true 'FAILED(TIMEOUT)'),
        (New-TestHost '10.0.0.12' $true 'DISCOVERED')
    )
    $script:calls2 = New-Object System.Collections.Generic.List[string]
    $runner2 = {
        param($h)
        [void]$script:calls2.Add([string]$h.ip)
        return [pscustomobject]@{ State = 'DONE_UNVERIFIED'; Reason = ''; Evidence = $null }
    }
    $r2 = Invoke-BatInstall -Plan $plan2 -OnlyFailed -Concurrency 1 -HostRunner $runner2
    Assert-Equal $script:calls2.Count 1 '-OnlyFailed 只调用失败主机'
    Assert-Equal $script:calls2[0] '10.0.0.11' '-OnlyFailed 命中失败主机'
    Assert-Equal $r2.Resumed 1 'Resumed 应等于本次实际执行数'
    Assert-Equal (@($plan2.hosts | Where-Object { $_.ip -eq '10.0.0.12' })[0].state) 'DISCOVERED' '非失败项不重跑'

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
        return [pscustomobject]@{ State = 'DONE_UNVERIFIED'; Reason = ''; Evidence = $null }
    }
    $r3 = Invoke-BatInstall -Plan $plan3 -StopOnError -Concurrency 1 -HostRunner $runner3
    Assert-Equal $script:calls3.Count 1 'StopOnError 后不再启动后续主机'
    Assert-Equal $r3.Resumed 1 'StopOnError 时 Resumed 为实际执行数'
    Assert-Equal (@($plan3.hosts | Where-Object { $_.ip -eq '10.0.0.22' })[0].state) 'DISCOVERED' '未执行主机状态不变'

    # ===== 4) allowReinstall=false 的 -Yes 闸门 =====
    $plan4 = New-TestPlan -Hosts @((New-TestHost '10.0.0.31' $true 'DISCOVERED' $false))
    $script:calls4 = New-Object System.Collections.Generic.List[string]
    $runner4 = {
        param($h)
        [void]$script:calls4.Add([string]$h.ip)
        return [pscustomobject]@{ State = 'DONE_UNVERIFIED'; Reason = ''; Evidence = $null }
    }

    $r4a = Invoke-BatInstall -Plan $plan4 -Concurrency 1 -HostRunner $runner4
    Assert-Equal $script:calls4.Count 0 '未加 -Yes 时不得执行不可重装主机'
    Assert-Equal (@($plan4.hosts | Where-Object { $_.ip -eq '10.0.0.31' })[0].state) 'FAILED(NEEDS_CONFIRMATION)' '未确认时应标记 FAILED(NEEDS_CONFIRMATION)'
    Assert-Equal @($r4a.Results).Count 1 '闸门失败也应产生结果'
    Assert-Equal $r4a.Resumed 0 '闸门拒绝不得计入 Resumed'

    $r4b = Invoke-BatInstall -Plan $plan4 -Concurrency 1 -HostRunner $runner4 -Yes -PlanDir $script:testTmp
    Assert-Equal $script:calls4.Count 1 '加 -Yes 后应执行'
    Assert-Equal (@($plan4.hosts | Where-Object { $_.ip -eq '10.0.0.31' })[0].state) 'DONE_UNVERIFIED' '加 -Yes 后应完成'
    Assert-Equal $r4b.Resumed 1 '-Yes 重跑时 Resumed=1'

    # ===== 5) journal.jsonl 记录 ip/state/attempt =====
    $journalPath = Join-Path (Split-Path -Parent $plan4.path) 'journal.jsonl'
    Assert-True (Test-Path -LiteralPath $journalPath -PathType Leaf) '应写入 journal.jsonl'
    $journalLines = @(Get-Content -LiteralPath $journalPath -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    Assert-True ($journalLines.Count -ge 1) 'journal 至少一条记录'
    $record = $journalLines[0] | ConvertFrom-Json
    Assert-Equal $record.ip '10.0.0.31' 'journal 记录 ip'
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
    Assert-Equal $status.Total 3 'Total 只统计 allowed 主机'
    Assert-Equal $status.Done 1 'Done 统计 DONE_UNVERIFIED'
    Assert-Equal $status.Failed 1 'Failed 统计 FAILED*'
    Assert-Equal $status.Skipped 1 'Skipped 为剩余 allowed 主机'

    # ===== 7) 汇总契约：summary.csv / summary.md、返回顺序、表头、转义、脱敏 =====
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
    $plan6.hosts[1].reason = "等待安装完成超时|需现场确认`n第二行"
    $plan6.hosts[1].hostname = '=1+1'

    $outDir = Join-Path $tmp 'out'
    $paths = @(Write-BatSummary -Plan $plan6 -OutputDir $outDir)
    Assert-Equal $paths.Count 2 'Write-BatSummary 应返回 2 个路径'
    $csvPath = [string]$paths[0]
    $mdPath = [string]$paths[1]
    Assert-Equal (Split-Path -Leaf $csvPath) 'summary.csv' '返回数组第 1 项应为 summary.csv'
    Assert-Equal (Split-Path -Leaf $mdPath) 'summary.md' '返回数组第 2 项应为 summary.md'
    Assert-True (Test-Path -LiteralPath $csvPath -PathType Leaf) '应生成 summary.csv'
    Assert-True (Test-Path -LiteralPath $mdPath -PathType Leaf) '应生成 summary.md'

    $csvLines = @(Get-Content -LiteralPath $csvPath -Encoding UTF8)
    Assert-Equal $csvLines[0] 'ip,brand,hostname,state,reason,startedAt,finishedAt,evidence' 'CSV 表头逐字匹配'
    $csvRaw = Get-Content -LiteralPath $csvPath -Raw -Encoding UTF8
    Assert-True ($csvRaw -match '"node,061"') '含逗号字段应被引号转义'
    Assert-True ($csvRaw.Contains("'=1+1")) 'CSV 应以 = 开头的值前置单引号防公式注入'
    Assert-True ($csvRaw -notmatch [regex]::Escape($secret)) 'CSV 不得包含口令'

    # CSV 公式注入：= + - @ 前置单引号；普通文本不变。
    Assert-Equal (ConvertTo-BatCsvField '=1+1') "'=1+1" '= 开头应前置单引号'
    Assert-Equal (ConvertTo-BatCsvField '+1') "'+1" '+ 开头应前置单引号'
    Assert-Equal (ConvertTo-BatCsvField '-1') "'-1" '- 开头应前置单引号'
    Assert-Equal (ConvertTo-BatCsvField '@x') "'@x" '@ 开头应前置单引号'
    Assert-Equal (ConvertTo-BatCsvField 'normal') 'normal' '普通文本不应被改写'
    Assert-Equal (ConvertTo-BatCsvField "`t=1+1") "'`t=1+1" '前导制表符 + = 也应前置单引号'
    Assert-True ((ConvertTo-BatCsvField "`r=1+1").Contains("'`r=1+1")) '前导回车 + = 也应前置单引号（含 CSV 引号转义）'
    Assert-Equal (ConvertTo-BatCsvField ' =1+1') "' =1+1" '前导空格 + = 也应前置单引号'

    $mdRaw = Get-Content -LiteralPath $mdPath -Raw -Encoding UTF8
    Assert-True ($mdRaw -match 'DONE_UNVERIFIED') 'summary.md 应提到 DONE_UNVERIFIED'
    Assert-True ($mdRaw -match 'DHCP') 'summary.md 应提示到 DHCP/交换机查询新 IP'
    Assert-True ($mdRaw.Contains('等待安装完成超时\|需现场确认<br>第二行')) 'MD 表格应转义竖线并把换行转为 <br>'
    Assert-True ($mdRaw -notmatch [regex]::Escape($secret)) 'summary.md 不得包含口令'

    # ===== 8) 清理（HostRunner 分支）：只触达 allowed 主机；单台失败不阻断 =====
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
    $cleanupRunner = {
        param($h)
        Dismount-BatVirtualMedia -Slot 'CD'
        Dismount-BatVirtualMedia -Slot 'HD'
        $null = Invoke-BatBootOverrideReset
    }
    $cleanup = Invoke-BatCleanup -Plan $plan7 -Yes -HostRunner $cleanupRunner
    Assert-Equal $cleanup.Cleaned 1 '成功清理 1 台'
    Assert-Equal $cleanup.Failed 1 '失败清理 1 台'
    Assert-Equal @($cleanup.Results).Count 2 '只返回 allowed 主机结果'
    Assert-True (-not (@($cleanup.Results) | Where-Object { $_.Ip -eq '10.0.0.72' })) 'allowed=false 主机不清理'
    Assert-Equal ($script:cleanupLog -join ',') 'CD,HD,reset,CD,HD' '清理顺序：卸载 CD/HD、回落引导，失败不阻断下一台'
    $failedCleanup = @($cleanup.Results | Where-Object { -not $_.Ok })[0]
    Assert-True ($failedCleanup.Reason -notmatch 'CleanSecret') '清理异常消息不得包含明文口令'

    # ===== 9) Read-BatSystemSecrets：必填校验、脱敏与 DPAPI 解密 =====
    $secrets = Read-BatSystemSecrets -Path $credFile
    Assert-Equal $secrets.sysUser 'root' '读取 system.sysUser'
    Assert-Equal $secrets.sysPassword $secret '读取 system.sysPassword'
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

    Add-Type -AssemblyName System.Security
    $dpapiPlain = 'Dpapi!Secret#42'
    $dpapiCipher = [System.Security.Cryptography.ProtectedData]::Protect(
        [System.Text.Encoding]::UTF8.GetBytes($dpapiPlain), $null,
        [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    $dpapiFile = Join-Path $tmp 'dpapi-secrets.json'
    [pscustomobject]@{
        system = [pscustomobject]@{
            sysUser      = 'root'
            sysPassword  = ('dpapi:' + [Convert]::ToBase64String($dpapiCipher))
            rootPassword = 'plain-root-pass'
        }
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $dpapiFile -Encoding UTF8
    $dpapiSecrets = Read-BatSystemSecrets -Path $dpapiFile
    Assert-Equal $dpapiSecrets.sysPassword $dpapiPlain 'DPAPI 密文应被解密'
    Assert-Equal $dpapiSecrets.rootPassword 'plain-root-pass' '非 dpapi 口令应原样返回'

    # ===== 10) 清理（默认路径）：按 bmcCredRef 逐台建连、失败隔离、删除应答盘 =====
    $plan8 = New-TestPlan -Hosts @(
        (New-TestHost '10.0.0.81' $true 'FAILED(TIMEOUT)'),
        (New-TestHost '10.0.0.82' $true 'FAILED(TIMEOUT)')
    )
    $plan8.planId = 'cleanup-plan'
    $plan8.share.path = $tmp
    $plan8.hosts[0].bmcCredRef = 'cred81'
    $plan8.hosts[1].bmcCredRef = 'cred82'
    $answer81 = Join-Path $tmp 'answer-cleanup-plan-10.0.0.81.img'
    $answer82 = Join-Path $tmp 'answer-cleanup-plan-10.0.0.82.img'
    'dummy' | Set-Content -LiteralPath $answer81 -Encoding UTF8
    'dummy' | Set-Content -LiteralPath $answer82 -Encoding UTF8

    function Read-BatCredentials {
        param([string]$Path)
        return @{
            'cred81' = @{ user = 'u81'; pass = 'p81' }
            'cred82' = @{ user = 'u82'; pass = 'p82' }
        }
    }
    $script:connectLog = New-Object System.Collections.Generic.List[string]
    $script:disconnectCount = 0
    function Connect-HDM {
        param([string]$Base, [string]$User, [string]$Pass, [switch]$NoSessionCache, [switch]$NonInteractive, [switch]$Quiet)
        [void]$script:connectLog.Add($Base)
        if ($Base -eq '10.0.0.82') { throw 'connect 失败 password=CleanSecret2' }
    }
    function Disconnect-HDM { $script:disconnectCount++ }
    $script:dismountCount = 0
    function Dismount-BatVirtualMedia {
        param([string]$Slot)
        $script:dismountCount++
        return $null
    }
    function Invoke-BatBootOverrideReset {
        param([string]$SystemPath = '/redfish/v1/Systems/1')
        return $true
    }

    $cleanup2 = Invoke-BatCleanup -Plan $plan8
    Assert-Equal $cleanup2.Cleaned 1 '默认路径应清理成功 1 台'
    Assert-Equal $cleanup2.Failed 1 '默认路径单台失败应计入 Failed'
    Assert-Equal ($script:connectLog -join ',') '10.0.0.81,10.0.0.82' '应按每台主机地址建连'
    Assert-Equal $script:disconnectCount 2 '每台主机都应在 finally 中断开会话'
    Assert-True (-not (Test-Path -LiteralPath $answer81)) '成功主机应答盘应被删除'
    Assert-True (-not (Test-Path -LiteralPath $answer82)) '失败主机应答盘也应尽力删除'
    Assert-True ($script:connectLog[0] -eq '10.0.0.81') '建连地址应来自主机 IP'
    $failed82 = @($cleanup2.Results | Where-Object { $_.Ip -eq '10.0.0.82' })[0]
    Assert-Equal $failed82.State 'FAILED(CLEANUP_FAILED)' '默认路径失败状态应为 FAILED(CLEANUP_FAILED)'
    Assert-True ($failed82.Reason -notmatch 'CleanSecret2') '默认路径失败原因不得包含明文口令'
    $plan8Journal = Join-Path (Split-Path -Parent $plan8.path) 'journal.jsonl'
    $plan8Records = @(Get-Content -LiteralPath $plan8Journal -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.ip -eq '10.0.0.82' })
    Assert-True ($plan8Records.Count -ge 1) '失败主机应写入 journal'
    Assert-True ([string]$plan8Records[-1].state -like 'FAILED*') '失败主机 journal 状态应为 FAILED*'

    # ===== 11) 执行器无输出：FAILED(NO_RESULT) =====
    $plan9 = New-TestPlan -Hosts @((New-TestHost '10.0.0.91'))
    $r9 = Invoke-BatInstall -Plan $plan9 -Concurrency 1 -HostRunner { param($h) return $null }
    $result9 = @($r9.Results)[0]
    Assert-Equal $result9.State 'FAILED(NO_RESULT)' '执行器无输出应标记 FAILED(NO_RESULT)'

    # ===== 12) 预检失败：先脱敏再解析 code；无 code 前缀则 FAILED(PRECHECK_FAILED) =====
    function Read-BatCredentials {
        param([string]$Path)
        return @{ '10.0.0.101' = @{ user = 'bu'; pass = 'TopSecret!' } }
    }
    $script:precheckMode = 'plain'
    function Invoke-BatPrecheck {
        param($HostEntry, $Credential, $FirmwareConfig)
        $reason = 'BMC 认证失败 password=TopSecret!'
        if ($script:precheckMode -eq 'coded') { $reason = 'FIRMWARE_TOO_OLD: 版本过低 password=TopSecret!' }
        return [pscustomobject]@{
            Ok      = $false
            Reason  = $reason
            Firmware = ''
            Slots   = @()
            Storage = [pscustomobject]@{ Controllers = @() }
        }
    }
    $plan10 = New-TestPlan -Hosts @((New-TestHost '10.0.0.101'))
    $r10a = Invoke-BatHostPipeline -Plan $plan10 -HostEntry $plan10.hosts[0] -PlanDir $tmp
    Assert-Equal $r10a.State 'FAILED(PRECHECK_FAILED)' '无 code 前缀时应标记 FAILED(PRECHECK_FAILED)'
    Assert-True ($r10a.Reason -notmatch 'TopSecret') '预检失败原因不得包含明文口令'
    Assert-True ($r10a.Reason -match '\*\*\*') '预检失败原因中口令应被替换为 ***'

    $script:precheckMode = 'coded'
    $plan10.hosts[0].attempts = 1   # 模拟已完成一次尝试，第二次流水线应使用 attempt=2
    $r10b = Invoke-BatHostPipeline -Plan $plan10 -HostEntry $plan10.hosts[0] -PlanDir $tmp
    Assert-Equal $r10b.State 'FAILED(FIRMWARE_TOO_OLD)' '带 code 前缀时应用该 code'
    Assert-True ($r10b.Reason -notmatch 'TopSecret') '带 code 的失败原因不得包含明文口令'
    Assert-True ($r10b.Reason -match '\*\*\*') '带 code 的失败原因中口令应被替换为 ***'

    # M3：中间 journal 使用本次 attempt，且预检记录带证据；与最终记录 attempt 一致
    $journal10 = @(Get-Content -LiteralPath (Join-Path $tmp 'journal.jsonl') -Encoding UTF8 |
        ForEach-Object { $_ | ConvertFrom-Json } |
        Where-Object { [string]$_.ip -eq '10.0.0.101' })
    $pre10 = @($journal10 | Where-Object { [string]$_.state -eq 'PRECHECK' })
    Assert-Equal $pre10.Count 2 '两次尝试都应写入 PRECHECK journal'
    Assert-Equal ([int]$pre10[0].attempt) 1 '首次 PRECHECK journal attempt 应为 1'
    Assert-Equal ([int]$pre10[1].attempt) 2 '重试 PRECHECK journal attempt 应为 2'
    foreach ($rec in $pre10) {
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$rec.evidence)) 'PRECHECK journal 应带 evidence'
    }

    # ===== 13) share.unc 为空：用 Initialize-BatShare 返回的 UNC；再回退本机地址；最后 SHARE_NOT_CONFIGURED =====
    $plan11 = New-TestPlan -Hosts @((New-TestHost '10.0.0.111'))
    $plan11.planId = 'unc-plan'
    $plan11.share.path = $tmp
    $plan11.share.unc = ''
    function Read-BatCredentials {
        param([string]$Path)
        return @{
            '10.0.0.111' = @{ user = 'bu'; pass = 'bp' }
            'share'      = @{ user = 'su'; pass = 'sp' }
        }
    }
    function Invoke-BatPrecheck {
        param($HostEntry, $Credential, $FirmwareConfig)
        return [pscustomobject]@{
            Ok      = $true
            Reason  = ''
            Firmware = ''
            Slots   = @()
            Storage = [pscustomobject]@{ Controllers = @() }
        }
    }
    function Invoke-BatRaidPrepare { param($Inventory, $Config, [int]$DiskIndex = 0) return $null }
    function Read-BatSystemSecrets { param([string]$Path) return [pscustomobject]@{ sysUser = 'root'; sysPassword = 'x'; rootPassword = 'x'; sshPublicKey = '' } }
    function New-BatAnswerImage {
        param($Os, $Path, $HostConfig, $Secrets, [string]$TemplatePath = '')
        $script:answerTemplatePath = $TemplatePath
        return $null
    }
    $script:mediaUris = New-Object System.Collections.Generic.List[string]
    function Mount-BatVirtualMedia {
        param([string]$Slot, [string]$ImageUri)
        [void]$script:mediaUris.Add($ImageUri)
        throw '媒体挂载中止'
    }

    $script:shareInitUnc = '\\10.9.9.9\SHR'
    function Initialize-BatShare {
        param($Path, $ShareName, $User, $Password, $ServerIp)
        return $script:shareInitUnc
    }
    $script:shareServerMode = 'ip'
    function Get-BatShareServerAddress {
        if ($script:shareServerMode -eq 'empty') { return '' }
        return '10.8.8.8'
    }

    $r11a = Invoke-BatHostPipeline -Plan $plan11 -HostEntry $plan11.hosts[0] -PlanDir $tmp
    Assert-Equal $r11a.State 'FAILED(MEDIA_MOUNT_FAILED)' '介质挂载失败应标记 FAILED(MEDIA_MOUNT_FAILED)'
    Assert-True ($script:mediaUris.Count -ge 1) '应尝试生成 cifs URI'
    Assert-True ($script:mediaUris[0].Contains('@10.9.9.9/SHR/')) 'share.unc 为空时应使用 Initialize-BatShare 返回的 UNC 主机段'

    $script:shareInitUnc = ''
    $script:shareServerMode = 'ip'
    $r11b = Invoke-BatHostPipeline -Plan $plan11 -HostEntry $plan11.hosts[0] -PlanDir $tmp
    Assert-Equal $r11b.State 'FAILED(MEDIA_MOUNT_FAILED)' '回退地址后仍应进入介质挂载'
    Assert-True ($script:mediaUris[-1].Contains('@10.8.8.8/OSDEPLOY/')) '解析不出 UNC 主机时应回退本机默认地址'

    $script:shareServerMode = 'empty'
    $r11c = Invoke-BatHostPipeline -Plan $plan11 -HostEntry $plan11.hosts[0] -PlanDir $tmp
    Assert-Equal $r11c.State 'FAILED(SHARE_NOT_CONFIGURED)' 'UNC 与本机地址都为空时应标记 FAILED(SHARE_NOT_CONFIGURED)'

    # ===== 13b) 应答镜像模板：host.templateFile > plan.templateFile > OS 默认模板（旧计划兜底）=====
    $planTplFile = Join-Path $tmp 'plan-template.template'
    $hostTplFile = Join-Path $tmp 'host-template.template'

    # 计划带 templateFile、host 无 → mock 收到计划级模板文件
    $plan11t = New-TestPlan -Hosts @((New-TestHost '10.0.0.111'))
    $plan11t.share.path = $tmp
    $plan11t | Add-Member -MemberType NoteProperty -Name 'templateFile' -Value $planTplFile -Force
    $r11t = Invoke-BatHostPipeline -Plan $plan11t -HostEntry $plan11t.hosts[0] -PlanDir $tmp
    Assert-Equal $script:answerTemplatePath $planTplFile 'host 无 templateFile 时应使用计划级模板文件'

    # host 带 templateFile → mock 收到 host 级模板文件（覆盖计划级）
    $plan11h = New-TestPlan -Hosts @((New-TestHost '10.0.0.111'))
    $plan11h.share.path = $tmp
    $plan11h | Add-Member -MemberType NoteProperty -Name 'templateFile' -Value $planTplFile -Force
    $plan11h.hosts[0] | Add-Member -MemberType NoteProperty -Name 'templateFile' -Value $hostTplFile -Force
    $r11h = Invoke-BatHostPipeline -Plan $plan11h -HostEntry $plan11h.hosts[0] -PlanDir $tmp
    Assert-Equal $script:answerTemplatePath $hostTplFile 'host 带 templateFile 时应覆盖计划级模板文件'

    # 计划与 host 都无 templateFile（旧计划）→ 按 plan.os 解析 OS 默认模板
    $plan11d = New-TestPlan -Hosts @((New-TestHost '10.0.0.111'))
    $plan11d.share.path = $tmp
    $r11d = Invoke-BatHostPipeline -Plan $plan11d -HostEntry $plan11d.hosts[0] -PlanDir $tmp
    Assert-True ($script:answerTemplatePath -like '*kylin-v10sp3-desktop.template') ("旧计划应回退 OS 默认模板（实际：{0}）" -f $script:answerTemplatePath)


    # ===== 14) worker 转发 -Yes；并行辅助保持顺序且确实并发 =====
    $script:workerYes = $null
    function Invoke-BatHostPipeline {
        param($Plan, $HostEntry, $PlanDir, [switch]$Yes, [int]$InstallTimeoutSec = 3600, [string]$NfsHostExe = '')
        $script:workerYes = [bool]$Yes
        return [pscustomobject]@{ Ip = [string]$HostEntry.ip; State = 'DONE_UNVERIFIED'; Reason = ''; Evidence = $null }
    }
    $workerHost = New-TestHost '10.0.0.121'
    $workerPlan = New-TestPlan -Hosts @($workerHost)
    $null = Invoke-BatHostWorker -Plan $workerPlan -HostEntry $workerHost -Yes
    Assert-Equal $script:workerYes $true 'worker 必须把 -Yes 传给 Invoke-BatHostPipeline'
    $null = Invoke-BatHostWorker -Plan $workerPlan -HostEntry $workerHost
    Assert-Equal $script:workerYes $false '未传 -Yes 时 worker 不得伪造确认'

    $workerBlock = {
        param($Prefix, $Item)
        Start-Sleep -Milliseconds 300
        return ('{0}:{1}' -f $Prefix, $Item)
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $parallel = @(Invoke-BatParallelWork -Items @(1, 2, 3, 4) -WorkerScript $workerBlock -WorkerArgs @('p') -Concurrency 4)
    $sw.Stop()
    Assert-Equal ($parallel -join ',') 'p:1,p:2,p:3,p:4' '并行结果顺序应与输入一致'
    Assert-True ($sw.ElapsedMilliseconds -lt 2000) ('并发执行应快于顺序执行（实际 {0}ms）' -f $sw.ElapsedMilliseconds)

    # ===== 15) 并行 helper 单机异常隔离：一个 job 抛错不影响其他槽位，异常消息脱敏 =====
    $faultBlock = {
        param($Prefix, $Item)
        if ($Item -eq 2) { throw 'worker boom password=ParSecret' }
        return ('{0}:{1}' -f $Prefix, $Item)
    }
    $fault = @(Invoke-BatParallelWork -Items @(1, 2, 3, 4) -WorkerScript $faultBlock -WorkerArgs @('p') -Concurrency 4)
    Assert-Equal $fault.Count 4 '单台异常不得丢失槽位'
    Assert-Equal ([string]$fault[0]) 'p:1' '异常前的结果应保留'
    Assert-Equal ([string]$fault[2]) 'p:3' '异常后的结果应继续返回'
    Assert-Equal ([string]$fault[3]) 'p:4' '异常后的结果应继续返回'
    Assert-Equal ([string]$fault[1].State) 'FAILED(WORKER_ERROR)' '异常槽位状态应为 FAILED(WORKER_ERROR)'
    Assert-True ([string]$fault[1].Reason -match 'WORKER_ERROR') '异常槽位原因应带 WORKER_ERROR 前缀'
    Assert-True ([string]$fault[1].Reason -notmatch 'ParSecret') '异常槽位原因不得包含明文口令'
    Assert-True ([string]$fault[1].Reason -match '\*\*\*') '异常槽位原因中口令应被脱敏'

    # ===== 16) 空输出哨兵：worker 返回 0 个对象时仍占位，长度等于输入长度 =====
    $emptyBlock = {
        param($Prefix, $Item)
        if ($Item -eq 2) { return }
        return ('x:{0}' -f $Item)
    }
    $empty = @(Invoke-BatParallelWork -Items @(1, 2, 3) -WorkerScript $emptyBlock -WorkerArgs @('e') -Concurrency 3)
    Assert-Equal $empty.Count 3 '空输出不得丢失槽位'
    Assert-Equal ([string]$empty[0]) 'x:1' '空输出前的槽位应保留'
    Assert-Equal ([string]$empty[1].State) 'FAILED(NO_RESULT)' '空输出槽位状态应带 NO_RESULT code'
    Assert-Equal ([string]$empty[1].Reason) 'NO_RESULT' '空输出槽位应写入 NO_RESULT 哨兵'
    Assert-Equal ([string]$empty[2]) 'x:3' '空输出后的槽位应保留'

    # ===== 17) journal 二次脱敏：调用方未脱敏时落盘仍无口令 =====
    $plan12 = New-TestPlan -Hosts @((New-TestHost '10.0.0.131'))
    $leakyResult = [pscustomobject]@{
        Ip         = '10.0.0.131'
        State      = 'FAILED(TIMEOUT)'
        Reason     = '登录失败 password=JournalSecret'
        StartedAt  = (Get-Date).ToString('o')
        FinishedAt = (Get-Date).ToString('o')
        Evidence   = $null
        Attempts   = 1
    }
    Apply-BatHostResult -Plan $plan12 -Result $leakyResult -PlanDir $tmp
    $leakyHost = @($plan12.hosts | Where-Object { $_.ip -eq '10.0.0.131' })[0]
    Assert-True ([string]$leakyHost.reason -notmatch 'JournalSecret') '写入计划的原因应被二次脱敏'
    Assert-True ([string]$leakyHost.reason -match '\*\*\*') '写入计划的原因应出现 ***'
    $tmpJournal = Join-Path $tmp 'journal.jsonl'
    $tmpRecords = @(Get-Content -LiteralPath $tmpJournal -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.ip -eq '10.0.0.131' })
    Assert-True ($tmpRecords.Count -ge 1) '应写入 journal 记录'
    Assert-True ([string]$tmpRecords[-1].reason -notmatch 'JournalSecret') 'journal 原因不得包含明文口令'
    Assert-True ([string]$tmpRecords[-1].reason -match '\*\*\*') 'journal 原因应出现 ***'

    # JSON 形态口令（双引号/单引号键与值）也必须脱敏。
    $jsonRedacted = ConvertTo-BatRedactedMessage '{"user":"ops","password":"TopSecret1"}'
    Assert-True ($jsonRedacted -notmatch 'TopSecret1') '双引号 JSON 口令应被脱敏'
    Assert-True ($jsonRedacted -match '\*\*\*') '双引号 JSON 口令应替换为 ***'
    $singleRedacted = ConvertTo-BatRedactedMessage "{'user':'ops','passwd':'TopSecret2'}"
    Assert-True ($singleRedacted -notmatch 'TopSecret2') '单引号 JSON 口令应被脱敏'
    Assert-True ($singleRedacted -match '\*\*\*') '单引号 JSON 口令应替换为 ***'
    # 左边界回归：普通文本不能被误脱敏，但真正的 password= 仍必须脱敏。
    Assert-Equal (ConvertTo-BatRedactedMessage 'bypass=1') 'bypass=1' 'bypass=1 不应被误脱敏'
    Assert-Equal (ConvertTo-BatRedactedMessage 'compass: north') 'compass: north' 'compass: north 不应被误脱敏'
    $plainRedacted = ConvertTo-BatRedactedMessage 'password=TopSecret5'
    Assert-True ($plainRedacted -notmatch 'TopSecret5') 'password= 口令应被脱敏'
    Assert-True ($plainRedacted -match '\*\*\*') 'password= 口令应替换为 ***'

    # ===== 18) Invoke-BatInstall -Concurrency 2：runspace 逐台返回独立结果，单台失败不整批中断 =====
    # 两台都在进入网络前失败（一个 bmcCredRef 为空、一个凭据缺失），用于验证 runspace 结果按主机返回。
    $plan13 = New-TestPlan -CredentialsFile $credFile -Hosts @(
        (New-TestHost '10.0.0.141'),
        (New-TestHost '10.0.0.142')
    )
    $plan13.hosts[0].bmcCredRef = ''
    $plan13.hosts[1].bmcCredRef = 'not-exists'
    $r13 = Invoke-BatInstall -Plan $plan13 -Concurrency 2
    Assert-Equal @($r13.Results).Count 2 'runspace 并发下两台都应返回结果'
    Assert-Equal $r13.Resumed 2 '两台都应计入实际执行数'
    $ips13 = @($r13.Results | ForEach-Object { [string]$_.Ip }) -join ','
    Assert-Equal $ips13 '10.0.0.141,10.0.0.142' '并发结果顺序应与计划一致'
    Assert-True ([string](@($plan13.hosts | Where-Object { $_.ip -eq '10.0.0.141' })[0].state) -like 'FAILED*') '失败主机 1 应落库 FAILED*'
    Assert-True ([string](@($plan13.hosts | Where-Object { $_.ip -eq '10.0.0.142' })[0].state) -like 'FAILED*') '失败主机 2 应落库 FAILED*'

    # ===== 19) 顺序分支参数逐位绑定（回归 Critical）：@callArgs 必须真正 splatting =====
    # 修复前 `@(@($WorkerArgs) + @($list[$i]))` 会把整个数组塞给第一个位置参数，
    # 其余参数为 $null，worker 直接抛错并落成 WORKER_ERROR。
    $bindBlock = {
        param($ProjectRoot, $PlanObject, $PlanDirectory, $YesFlag, $TimeoutSec, $HostObject)
        if ($null -eq $PlanObject -or $null -eq $HostObject) { throw 'Cannot find drive: 参数未逐位绑定' }
        return [pscustomobject]@{
            State   = 'BOUND'
            Root    = [string]$ProjectRoot
            PlanId  = [string]$PlanObject.planId
            Ip      = [string]$HostObject.ip
            Yes     = [bool]$YesFlag
            Timeout = [int]$TimeoutSec
        }
    }
    $bindHost = [pscustomobject]@{ ip = '10.0.0.151' }
    $bindPlan = [pscustomobject]@{ planId = 'bind-plan' }
    # 单例 + Concurrency 2 会走顺序分支（$list.Count -eq 1），正是修复点。
    $bound = @(Invoke-BatParallelWork -Items @($bindHost) -WorkerScript $bindBlock -WorkerArgs @('/root', $bindPlan, '/dir', $true, 60) -Concurrency 2)
    Assert-Equal $bound.Count 1 '单例也应返回 1 个结果'
    Assert-Equal ([string]$bound[0].State) 'BOUND' '参数应逐位绑定，不得落成 WORKER_ERROR'
    Assert-Equal ([string]$bound[0].Root) '/root' '第一个位置参数应为 ProjectRoot'
    Assert-Equal ([string]$bound[0].PlanId) 'bind-plan' '第二个位置参数应为计划对象'
    Assert-Equal ([string]$bound[0].Ip) '10.0.0.151' '最后一个位置参数应为主机对象'
    Assert-Equal $bound[0].Yes $true '-Yes 应绑定为布尔值'
    Assert-Equal $bound[0].Timeout 60 '超时参数应绑定为整数'

    # ===== 20) journal 兜底脱敏：直接调用写入函数，调用方未脱敏时也不落明文 =====
    $plan14Dir = Join-Path $tmp ('journal-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $plan14Dir -Force | Out-Null
    Write-BatDeployJournal -PlanDir $plan14Dir -Ip '10.0.0.161' -State 'FAILED(TIMEOUT)' -Reason '登录失败 password=TopSecret123' -Attempt 1
    $journal14 = Join-Path $plan14Dir 'journal.jsonl'
    Assert-True (Test-Path -LiteralPath $journal14 -PathType Leaf) '应写出 journal.jsonl'
    $records14 = @(Get-Content -LiteralPath $journal14 -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_ | ConvertFrom-Json })
    Assert-Equal $records14.Count 1 '应写入一条 journal'
    Assert-True ([string]$records14[-1].reason -notmatch 'TopSecret123') 'journal 写入应自行兜底脱敏'
    Assert-True ([string]$records14[-1].reason -match '\*\*\*') 'journal 兜底脱敏应出现 ***'

    # ===== 21) 并发分支：闸门结果与执行结果按计划索引回填，Results 顺序与计划一致 =====
    $plan15 = New-TestPlan -CredentialsFile $credFile -Hosts @(
        (New-TestHost '10.0.0.171' $true 'DISCOVERED' $false),
        (New-TestHost '10.0.0.172'),
        (New-TestHost '10.0.0.173')
    )
    $plan15.hosts[0].bmcCredRef = 'gated'
    $plan15.hosts[1].bmcCredRef = ''
    $plan15.hosts[2].bmcCredRef = 'not-exists'
    $r15 = Invoke-BatInstall -Plan $plan15 -Concurrency 2
    Assert-Equal @($r15.Results).Count 3 '三台都应返回结果（含闸门拦截）'
    $ips15 = @($r15.Results | ForEach-Object { [string]$_.Ip }) -join ','
    Assert-Equal $ips15 '10.0.0.171,10.0.0.172,10.0.0.173' 'Results 顺序应与计划一致（闸门结果回填原索引）'
    Assert-Equal ([string](@($r15.Results)[0]).State) 'FAILED(NEEDS_CONFIRMATION)' '闸门拦截结果应排在计划索引 0'
    Assert-True ([string](@($r15.Results)[1]).State -like 'FAILED*') '执行失败结果应排在计划索引 1'
    Assert-Equal $r15.Resumed 2 '闸门拦截不计入 Resumed'

    Write-Output 'test-orchestrator: PASS'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
