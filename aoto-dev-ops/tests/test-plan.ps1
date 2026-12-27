# tests/test-plan.ps1
# 计划、白名单与逐台凭据仓库的契约测试。
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"
. "$PSScriptRoot/../scripts/Bat-AnswerMedia.ps1"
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

    # Windows 计划：imageName 默认值与逐台下发
    $planWin = New-BatPlan -Os windows -Iso 'D:\iso\win.iso' -HostsCsv $csv -Profile '' -OutputDir $tmp
    Assert-Equal $planWin.windows.imageName 'Windows Server 2022 SERVERSTANDARD' 'windows.imageName 默认 Standard'
    Assert-Equal $planWin.hosts[0].imageName 'Windows Server 2022 SERVERSTANDARD' 'os=windows 时每台主机带 imageName'
    Assert-True ($null -eq $plan.hosts[0].PSObject.Properties['imageName']) '非 windows 计划不写 host.imageName'

    # 安装模板机制：计划级模板（-Template > profile.templates.<os> > OS 默认）
    Assert-Equal 'kylin-v10sp3-desktop' $plan.template '默认 Kylin 计划应记录默认模板 id'
    Assert-True ([string]$plan.templateFile -like '*kylin-v10sp3-desktop.template') '默认 Kylin 计划 templateFile 应指向桌面模板'
    Assert-True (Test-Path -LiteralPath $plan.templateFile -PathType Leaf) '默认模板文件应真实存在'
    $planPropNames = @($plan.PSObject.Properties.Name)
    Assert-Equal ($planPropNames.IndexOf('iso') + 1) $planPropNames.IndexOf('template') 'template 字段应插在 iso 之后'
    Assert-Equal ($planPropNames.IndexOf('template') + 1) $planPropNames.IndexOf('templateFile') 'templateFile 应紧跟在 template 之后'

    $planMin = New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csv -Profile '' -OutputDir $tmp -Template 'kylin-v10sp3-minimal'
    Assert-Equal 'kylin-v10sp3-minimal' $planMin.template '-Template 应覆盖计划级模板 id'
    Assert-True ([string]$planMin.templateFile -like '*kylin-v10sp3-minimal.template') '-Template 的 templateFile 应指向 minimal 模板'

    $profileTpl = Join-Path $tmp 'deploy-templates.json'
    '{"templates":{"kylin":"kylin-v10sp3-minimal"}}' | Set-Content -LiteralPath $profileTpl -Encoding UTF8
    $planProf = New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csv -Profile $profileTpl -OutputDir $tmp
    Assert-Equal 'kylin-v10sp3-minimal' $planProf.template 'profile.templates.kylin 应作为计划级模板'
    $planProfCli = New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csv -Profile $profileTpl -OutputDir $tmp -Template 'kylin-v10sp3-desktop'
    Assert-Equal 'kylin-v10sp3-desktop' $planProfCli.template '同时传 -Template 时 -Template 优先于 profile.templates'

    # hosts.csv template 列：只覆盖填了该列的行，未填行不写模板字段
    $csvTpl = Join-Path $tmp 'hosts-tpl.csv'
    @'
ip,brand,hostname,diskIndex,allowReinstall,note,template
192.168.1.21,H3C,node-021,0,true,,kylin-v10sp3-minimal
192.168.1.22,H3C,node-022,0,true,,
'@ | Set-Content -LiteralPath $csvTpl -Encoding UTF8
    $planTplHosts = New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csvTpl -Profile '' -OutputDir $tmp
    Assert-Equal 'kylin-v10sp3-minimal' $planTplHosts.hosts[0].template 'hosts.csv template 列应写入 host.template'
    Assert-True ([string]$planTplHosts.hosts[0].templateFile -like '*kylin-v10sp3-minimal.template') 'host.templateFile 应指向 minimal 模板'
    Assert-True (Test-Path -LiteralPath $planTplHosts.hosts[0].templateFile -PathType Leaf) 'host 模板文件应存在'
    Assert-True ($null -eq $planTplHosts.hosts[1].PSObject.Properties['template']) '未填 template 列的行不应带 template 字段'

    # 非法模板：计划级非法 id、跨 OS id、hosts.csv 行非法模板
    $threw = $false
    $msg = ''
    try { New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csv -Profile '' -OutputDir $tmp -Template 'no-such' | Out-Null } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-True $threw '非法模板 id 应抛错'
    Assert-True ($msg -match '未找到模板') '非法模板 id 报错应含"未找到模板"'
    $threw = $false
    $msg = ''
    try { New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csv -Profile '' -OutputDir $tmp -Template 'windows-server2022' | Out-Null } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-True $threw '跨 OS 模板应抛错'
    Assert-True ($msg -match '未找到模板') '跨 OS 模板报错应含"未找到模板"'
    $csvTplBad = Join-Path $tmp 'hosts-tpl-bad.csv'
    @'
ip,brand,hostname,diskIndex,allowReinstall,note,template
192.168.1.31,H3C,node-031,0,true,,kylin-v10sp3-minimal
192.168.1.32,H3C,node-032,0,true,,no-such-template
'@ | Set-Content -LiteralPath $csvTplBad -Encoding UTF8
    $threw = $false
    $msg = ''
    try { New-BatPlan -Os kylin -Iso 'D:\iso\k.iso' -HostsCsv $csvTplBad -Profile '' -OutputDir $tmp | Out-Null } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-True $threw 'hosts.csv 行非法模板应抛错'
    Assert-True ($msg -match '第 3 行') '行非法模板报错应含行号'
    Assert-True ($msg -match '192\.168\.1\.32') '行非法模板报错应含 IP'

    # Windows 计划默认模板
    $planWinDefault = New-BatPlan -Os windows -Iso 'D:\iso\win.iso' -HostsCsv $csv -Profile '' -OutputDir $tmp
    Assert-Equal 'windows-server2022' $planWinDefault.template 'Windows 计划默认模板应为 windows-server2022'
    Assert-True ([string]$planWinDefault.templateFile -like '*windows-server2022.template') 'Windows plan templateFile 应指向 server2022 模板'
    Assert-True (Test-Path -LiteralPath $planWinDefault.templateFile -PathType Leaf) 'Windows 默认模板文件应存在'

    # ISO 必须位于 share.path 目录内
    $shareA = Join-Path $tmp 'shareA'
    $shareB = Join-Path $tmp 'shareB'
    New-Item -ItemType Directory -Path $shareA -Force | Out-Null
    New-Item -ItemType Directory -Path $shareB -Force | Out-Null
    $isoInA = Join-Path $shareA 'Kylin.iso'
    Set-Content -LiteralPath $isoInA -Value 'iso' -Encoding ASCII
    $threw = $false
    try { Assert-BatIsoInSharePath -IsoPath $isoInA -SharePath $shareA } catch { $threw = $true }
    Assert-True (-not $threw) 'ISO 位于 share.path 内应通过'
    $threw = $false
    try { Assert-BatIsoInSharePath -IsoPath $isoInA -SharePath $shareA.ToUpperInvariant() } catch { $threw = $true }
    Assert-True (-not $threw) 'share.path 比较应忽略大小写'
    $threw = $false
    $msg = ''
    try { Assert-BatIsoInSharePath -IsoPath $isoInA -SharePath $shareB } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-True $threw 'ISO 不在 share.path 内应抛错'
    Assert-True ($msg -match '共享目录') 'ISO 不在共享目录的报错应说明原因'
    $threw = $false
    $msg = ''
    try { Assert-BatIsoInSharePath -IsoPath $isoInA -SharePath '' } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-True $threw 'share.path 为空应抛错'
    Assert-True ($msg -match 'share\.path') 'share.path 为空的报错应点名配置项'

    # dism 输出解析（英文/中文）与镜像索引校验
    $enText = @'
Index : 1
Name : Windows Server 2022 SERVERSTANDARD
Description : Windows Server 2022 SERVERSTANDARD
'@
    $enNames = @(ConvertFrom-BatWimInfoText -Text $enText)
    Assert-Equal $enNames.Count 1 '英文 dism 输出应解析 1 个名称'
    Assert-Equal $enNames[0] 'Windows Server 2022 SERVERSTANDARD' '英文名称解析正确'
    $zhText = @'
索引: 1
名称: Windows Server 2022 SERVERDATACENTER
索引: 2
名称: Windows Server 2022 SERVERSTANDARD
'@
    $zhNames = @(ConvertFrom-BatWimInfoText -Text $zhText)
    Assert-Equal $zhNames.Count 2 '中文 dism 输出应解析 2 个名称'
    Assert-Equal $zhNames[0] 'Windows Server 2022 SERVERDATACENTER' '中文名称解析正确'
    $threw = $false
    try { Assert-BatWindowsImageName -Names $zhNames -ImageName 'windows server 2022 serverstandard' } catch { $threw = $true }
    Assert-True (-not $threw) '镜像名匹配应忽略大小写'
    $threw = $false
    $msg = ''
    try { Assert-BatWindowsImageName -Names $zhNames -ImageName 'Windows Server 2022 SERVERCORE' } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-True $threw '镜像名未命中应抛错'
    Assert-True ($msg -match '可用索引') '未命中报错应列出可用索引'
    Assert-True ($msg -match 'SERVERDATACENTER') '可用索引列表应包含已有名称'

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
