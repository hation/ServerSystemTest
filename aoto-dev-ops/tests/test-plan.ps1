# tests/test-plan.ps1
# 计划、白名单与逐台凭据仓库的契约测试。
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"
. "$PSScriptRoot/../scripts/Bat-Plan.ps1"

$tmp = Join-Path $env:TEMP ("batplan-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    $csv = Join-Path $tmp 'hosts.csv'

    # 空文件
    Set-Content -LiteralPath $csv -Value '' -Encoding UTF8
    try {
        Import-BatHostsCsv -Path $csv | Out-Null
        Assert-True $false '空文件应抛错'
    } catch {
        Assert-True ($_.Exception.Message -match '为空或缺少表头') '空文件报错信息'
    }

    # 仅表头
    @'
ip,brand,hostname,diskIndex,allowReinstall,note
'@ | Set-Content -LiteralPath $csv -Encoding UTF8
    try {
        Import-BatHostsCsv -Path $csv | Out-Null
        Assert-True $false '仅表头应抛错'
    } catch {
        Assert-True ($_.Exception.Message -match '为空或缺少表头') '仅表头报错信息'
    }

    # 非法 IP
    @'
ip,brand,hostname,diskIndex,allowReinstall,note
192.168.1.999,H3C,node-bad,0,true,
'@ | Set-Content -LiteralPath $csv -Encoding UTF8
    try {
        Import-BatHostsCsv -Path $csv | Out-Null
        Assert-True $false '非法 IP 应抛错'
    } catch {
        Assert-True ($_.Exception.Message -match '非法 IP') '非法 IP 报错信息'
    }

    # 正常两行：note 含逗号、allowReinstall 布尔解析、diskIndex 缺省
    @'
ip,brand,hostname,diskIndex,allowReinstall,note
192.168.1.12,H3C,node-012,0,false,"机房A,第1排"
192.168.1.13,H3C,node-013,,true,可清空
'@ | Set-Content -LiteralPath $csv -Encoding UTF8

    $hosts = @(Import-BatHostsCsv -Path $csv)
    Assert-Equal 2 $hosts.Count '应读取两行'
    Assert-Equal '机房A,第1排' $hosts[0].note 'note 含逗号应完整保留'
    Assert-Equal $false $hosts[0].allowReinstall 'allowReinstall=false 应解析为布尔 false'
    Assert-Equal $true $hosts[1].allowReinstall 'allowReinstall=true 应解析为布尔 true'
    Assert-Equal 0 $hosts[1].diskIndex 'diskIndex 缺省应补 0'
    Assert-True (-not (Test-BatHostAllowed $hosts[0])) 'allowReinstall=false 仍可装，但需确认——allowed 由计划决定'

    # 凭据仓库：明文与 DPAPI
    $creds = Join-Path $tmp 'creds.json'
    '{"192.168.1.12":{"user":"admin","pass":"x"},"share":{"user":"osdeploy","pass":"p@ss"}}' | Set-Content -Path $creds -Encoding UTF8
    $c = Read-BatCredentials -Path $creds
    Assert-Equal 'admin' $c['192.168.1.12'].user '凭据按 ref 取用'
    Assert-Equal 'p@ss' $c['share'].pass '共享凭据按 ref 取用'

    # 凭据文件缺条目
    Assert-True ($null -eq $c['192.168.1.99']) '未收录的 ref 应为空'
    try {
        Get-BatCredential -Credentials $c -Ref '192.168.1.99' | Out-Null
        Assert-True $false '缺条目应抛错'
    } catch {
        Assert-True ($_.Exception.Message -match '缺少条目') '缺条目报错信息'
    }

    # DPAPI 解密
    Add-Type -AssemblyName System.Security
    $secretBytes = [System.Text.Encoding]::UTF8.GetBytes('s3cret')
    $prot = [System.Security.Cryptography.ProtectedData]::Protect($secretBytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    $b64 = [Convert]::ToBase64String($prot)
    $dpapiCreds = Join-Path $tmp 'creds-dpapi.json'
    ("{`"share`":{`"user`":`"osdeploy`",`"pass`":`"dpapi:$b64`"}}") | Set-Content -LiteralPath $dpapiCreds -Encoding UTF8
    $dc = Read-BatCredentials -Path $dpapiCreds
    Assert-Equal 's3cret' $dc['share'].pass 'DPAPI 值应解密'

    $badDpapiCreds = Join-Path $tmp 'creds-bad-dpapi.json'
    '{"share":{"user":"osdeploy","pass":"dpapi:AAAA"}}' | Set-Content -LiteralPath $badDpapiCreds -Encoding UTF8
    try {
        Read-BatCredentials -Path $badDpapiCreds | Out-Null
        Assert-True $false 'DPAPI 解密失败应抛错'
    } catch {
        Assert-True ($_.Exception.Message -match '解密失败') 'DPAPI 失败报错信息'
    }

    # 生成计划
    $plan = New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csv -Profile '' -CredentialsFile $creds -OutputDir $tmp
    Assert-Equal 2 @($plan.hosts).Count '计划只包含 csv 内主机'
    Assert-True ($plan.hosts[0].allowed) 'csv 内主机 allowed=true'
    Assert-True (-not (Test-BatHostAllowed ([pscustomobject]@{ allowed = $false }))) 'allowed=false 不执行'
    Assert-Equal 'kylin' $plan.os '计划记录 os'
    Assert-Equal '192.168.1.12' $plan.hosts[0].bmcCredRef 'bmcCredRef 默认取 IP'
    Assert-Equal $false $plan.hosts[0].allowReinstall 'allowReinstall 原样带进计划'
    Assert-Equal 'DISCOVERED' $plan.hosts[0].state '初始状态 DISCOVERED'
    Assert-Equal 0 $plan.hosts[0].attempts '初始 attempts=0'
    Assert-Equal 'RAID1' $plan.raid.level 'profile 为空时 raid.level 默认 RAID1'
    Assert-Equal '3.31' $plan.firmware.minHdm 'profile 为空时 firmware.minHdm 默认 3.31'
    Assert-Equal 'gate' $plan.firmware.onUnsupported 'profile 为空时 firmware.onUnsupported 默认 gate'
    Assert-Equal 'share' $plan.share.credentialRef 'share 凭据引用为 share'

    $planFile = Join-Path $tmp ('plan-' + $plan.planId + '.json')
    Assert-True (Test-Path -LiteralPath $planFile -PathType Leaf) '计划文件应写到 OutputDir/plan-<planId>.json'
    $raw = Get-Content -LiteralPath $planFile -Raw -Encoding UTF8
    Assert-True ($raw -notmatch '"pass"\s*:') '计划文件不得出现口令字段'
    Assert-True ($raw -notmatch '"user"\s*:') '计划文件不得出现 user 字段'

    # 读写往返
    $loaded = Get-BatPlan -Path $planFile
    Assert-Equal 2 @($loaded.hosts).Count 'Get-BatPlan 读回主机'
    $copy = Join-Path $tmp 'plan-copy.json'
    Save-BatPlan -Plan $loaded -Path $copy
    Assert-True (Test-Path -LiteralPath $copy -PathType Leaf) 'Save-BatPlan 写文件'
    Assert-Equal 'node-012' @(Get-BatPlan -Path $copy).hosts[0].hostname '往返保留 hostname'

    # 状态更新与待执行主机
    Set-BatHostState -Plan $plan -Ip '192.168.1.12' -State 'FAILED(TIMEOUT)' -Reason '超时'
    $h12 = @($plan.hosts | Where-Object { $_.ip -eq '192.168.1.12' })[0]
    Assert-Equal 'FAILED(TIMEOUT)' $h12.state 'Set-BatHostState 更新 state'
    Assert-Equal '超时' $h12.reason 'Set-BatHostState 更新 reason'
    Set-BatHostState -Plan $plan -Ip '192.168.1.13' -State 'DONE_UNVERIFIED'
    Assert-Equal 1 @(Get-BatHostsToRun -Plan $plan).Count '默认不返回 DONE_UNVERIFIED（FAILED 仍需重跑）'
    Assert-Equal '192.168.1.12' @(Get-BatHostsToRun -Plan $plan)[0].ip '默认保留 FAILED 主机待重跑'
    Assert-Equal 1 @(Get-BatHostsToRun -Plan $plan -OnlyFailed).Count '-OnlyFailed 只返回失败项'
    Assert-Equal '192.168.1.12' @(Get-BatHostsToRun -Plan $plan -OnlyFailed)[0].ip '-OnlyFailed 命中失败主机'
    Set-BatHostState -Plan $plan -Ip '192.168.1.12' -State 'DISCOVERED' -Reason ''
    Assert-Equal '' $h12.reason 'reason 写空即清空'
    Assert-Equal 1 @(Get-BatHostsToRun -Plan $plan).Count '非 DONE_UNVERIFIED 的 allowed 主机应返回'

    # 重复 IP 应报错
    @'
ip,brand,hostname,diskIndex,allowReinstall,note
192.168.1.12,H3C,node-012,0,true,
192.168.1.12,H3C,node-012,0,true,
'@ | Set-Content -LiteralPath $csv -Encoding UTF8
    try {
        Import-BatHostsCsv -Path $csv | Out-Null
        Assert-True $false '重复 IP 应抛错'
    } catch {
        Assert-True ($_.Exception.Message -match '重复') '重复 IP 报错信息'
    }

    Write-Output 'test-plan: PASS'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
