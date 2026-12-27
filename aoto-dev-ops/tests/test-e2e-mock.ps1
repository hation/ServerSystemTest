# tests/test-e2e-mock.ps1
# 端到端离线测试：全部通过 powershell -File 子进程调用入口，避免入口 exit 杀掉测试进程。
# 覆盖 11 组断言：prepare/discover/install/status/retry/cleanup/bmc-account/参数校验/pack。
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Bat-TestHelpers.ps1')

$root = Split-Path -Parent $PSScriptRoot
$entry = Join-Path $root 'Batch-OSDeploy.ps1'
$packScript = Join-Path $root 'pack.ps1'
$version = ((Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw) -replace '\s', '')

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('bat-e2e-' + [guid]::NewGuid().ToString('N'))
$outDir = Join-Path $tmp 'out'
$outDir2 = Join-Path $tmp 'out2'
$shareDir = Join-Path $tmp 'share'
$csvPath = Join-Path $tmp 'hosts.csv'
$profilePath = Join-Path $tmp 'deploy.json'
$credsPath = Join-Path $tmp 'credentials.json'
$secret = 'E2eSecret_9f3@X'
$script:procSeq = 0
$script:groupNo = 0

function Read-TextFile {
    param([string]$Path)
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        # 子进程（powershell.exe 重定向）默认以 UTF-8 输出中文，按 UTF-8 读取避免断言文本乱码。
        return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    }
    return ''
}

function Invoke-Child {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @()
    )
    $script:procSeq++
    $stdoutFile = Join-Path $tmp ("stdout-{0}.txt" -f $script:procSeq)
    $stderrFile = Join-Path $tmp ("stderr-{0}.txt" -f $script:procSeq)
    $process = Start-Process -FilePath $FilePath -ArgumentList $Arguments -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile
    return [pscustomobject]@{
        Code   = $process.ExitCode
        StdOut = (Read-TextFile -Path $stdoutFile)
        StdErr = (Read-TextFile -Path $stderrFile)
    }
}

function Invoke-Cli {
    param([string[]]$CliArgs)
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $entry, '-Command') + $CliArgs
    return (Invoke-Child -FilePath 'powershell' -Arguments $all)
}

function Start-Group {
    param([string]$Name)
    $script:groupNo++
    Write-Output ("== 第 {0} 组：{1}" -f $script:groupNo, $Name)
}

function Convert-OutputJson {
    param($Result, [string]$Label)
    try {
        return ($Result.StdOut | ConvertFrom-Json)
    } catch {
        Assert-True $false ("{0} 输出不是可解析 JSON：{1} / stdout={2} / stderr={3}" -f $Label, $_.Exception.Message, $Result.StdOut, $Result.StdErr)
        return $null
    }
}

try {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
    New-Item -ItemType Directory -Path $outDir2 -Force | Out-Null
    New-Item -ItemType Directory -Path $shareDir -Force | Out-Null

    $csvLines = @(
        'ip,brand,hostname,diskIndex,allowReinstall,note',
        '192.0.2.11,H3C,node-011,0,true,e2e',
        '192.0.2.12,H3C,node-012,0,true,e2e'
    )
    [System.IO.File]::WriteAllLines($csvPath, $csvLines, (New-Object System.Text.UTF8Encoding($false)))

    $profileObject = @{
        share    = @{ path = $shareDir; unc = ''; credentialRef = 'share' }
        raid     = @{ mode = 'auto'; level = 'RAID1'; createIfAbsent = $true }
        firmware = @{ minHdm = '3.40'; onUnsupported = 'gate' }
        callback = $null
    }
    $profileObject | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $profilePath -Encoding UTF8

    $credentialObject = @{
        '192.0.2.11' = @{ user = 'admin'; pass = 'BmcPass_011' }
        '192.0.2.12' = @{ user = 'admin'; pass = 'BmcPass_012' }
        share        = @{ user = 'osdeploy'; pass = 'SharePass_1' }
        system       = @{ sysUser = 'root'; sysPassword = $secret; rootPassword = $secret; sshPublicKey = '' }
    }
    $credentialObject | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $credsPath -Encoding UTF8

    # 第 1 组：prepare -Mock 只生成计划，不校验 ISO 存在性。
    Start-Group 'prepare -Mock 生成计划'
    $prepare = Invoke-Cli @('prepare', '-Os', 'kylin', '-Iso', (Join-Path $tmp 'none.iso'), '-Hosts', $csvPath, '-Profile', $profilePath, '-CredentialsFile', $credsPath, '-OutputDir', $outDir, '-Mock')
    Assert-Equal $prepare.Code 0 ("prepare -Mock 应成功 / stderr={0}" -f $prepare.StdErr)
    $planFile = @(Get-ChildItem -LiteralPath $outDir -Filter 'plan-*.json' -File)
    Assert-True ($planFile.Count -eq 1) 'prepare 应生成 1 个计划文件'
    $planPath = $planFile[0].FullName
    $planRaw = Get-Content -LiteralPath $planPath -Raw -Encoding UTF8
    Assert-True (-not $planRaw.Contains($secret)) '计划文件不得包含哨兵口令'
    $planObject = $planRaw | ConvertFrom-Json
    Assert-Equal @($planObject.hosts).Count 2 '计划应包含 2 台主机'
    Assert-True (@($planObject.hosts | Where-Object { $_.allowed -ne $true }).Count -eq 0) '计划主机应全部 allowed'
    Assert-Equal 'kylin-v10sp3-desktop' ([string]$planObject.template) '默认 Kylin 计划应记录默认模板 id'
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$planObject.templateFile)) '默认 Kylin 计划应记录 templateFile'

    # prepare -Template 用例：显式模板 id 写入 plan.template。
    $outDirTpl = Join-Path $tmp 'out-tpl'
    New-Item -ItemType Directory -Path $outDirTpl -Force | Out-Null
    $prepareTpl = Invoke-Cli @('prepare', '-Os', 'kylin', '-Iso', (Join-Path $tmp 'none.iso'), '-Hosts', $csvPath, '-Profile', $profilePath, '-CredentialsFile', $credsPath, '-OutputDir', $outDirTpl, '-Template', 'kylin-v10sp3-minimal', '-Mock')
    Assert-Equal $prepareTpl.Code 0 ("prepare -Mock -Template 应成功 / stderr={0}" -f $prepareTpl.StdErr)
    $planTplFile = @(Get-ChildItem -LiteralPath $outDirTpl -Filter 'plan-*.json' -File)
    Assert-True ($planTplFile.Count -eq 1) '带 -Template 的 prepare 应生成 1 个计划文件'
    $planTpl = (Get-Content -LiteralPath $planTplFile[0].FullName -Raw -Encoding UTF8) | ConvertFrom-Json
    Assert-Equal 'kylin-v10sp3-minimal' ([string]$planTpl.template) '带 -Template 的计划应记录模板 id'
    Assert-True ([string]$planTpl.templateFile -like '*kylin-v10sp3-minimal.template') '带 -Template 的计划应记录 minimal 模板文件路径'

    # 第 2 组：非 Mock 时 ISO 不存在应失败（退出码 2），且不生成计划。
    Start-Group 'prepare 非 Mock 校验 ISO 缺失'
    $prepareBad = Invoke-Cli @('prepare', '-Os', 'kylin', '-Iso', (Join-Path $tmp 'missing.iso'), '-Hosts', $csvPath, '-Profile', $profilePath, '-CredentialsFile', $credsPath, '-OutputDir', $outDir2)
    Assert-Equal $prepareBad.Code 2 ('ISO 缺失应返回 2 / stdout={0} / stderr={1}' -f $prepareBad.StdOut, $prepareBad.StdErr)
    Assert-True ((($prepareBad.StdOut + $prepareBad.StdErr) -match 'ISO')) '错误信息应提示 ISO'
    Assert-Equal @(Get-ChildItem -LiteralPath $outDir2 -Filter 'plan-*.json' -File).Count 0 '校验失败时不应生成计划'

    # 第 3 组：install -MockRuntime -Concurrency 2，结果 DONE_UNVERIFIED 且不触达 BMC。
    Start-Group 'install -MockRuntime 生成 DONE_UNVERIFIED'
    $install = Invoke-Cli @('install', '-Plan', $planPath, '-MockRuntime', '-Concurrency', '2')
    Assert-Equal $install.Code 0 ("install -MockRuntime 应成功 / stderr={0}" -f $install.StdErr)
    $summaryCsv = Join-Path $outDir 'summary.csv'
    $summaryMd = Join-Path $outDir 'summary.md'
    $journalPath = Join-Path $outDir 'journal.jsonl'
    Assert-True (Test-Path -LiteralPath $summaryCsv) '应生成 summary.csv'
    Assert-True (Test-Path -LiteralPath $summaryMd) '应生成 summary.md'
    Assert-True (Test-Path -LiteralPath $journalPath) '应生成 journal.jsonl'
    $summaryRows = @(Import-Csv -LiteralPath $summaryCsv)
    Assert-Equal @($summaryRows | Where-Object { $_.state -eq 'DONE_UNVERIFIED' }).Count 2 '两台主机都应为 DONE_UNVERIFIED'
    $journalLines = @(Get-Content -LiteralPath $journalPath -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    Assert-Equal @($journalLines | ForEach-Object { ($_ | ConvertFrom-Json) } | Where-Object { $_.state -eq 'DONE_UNVERIFIED' }).Count 2 'journal 应记录两台 DONE_UNVERIFIED'
    $savedPlan = (Get-Content -LiteralPath $planPath -Raw -Encoding UTF8) | ConvertFrom-Json
    Assert-Equal @($savedPlan.hosts | Where-Object { $_.state -eq 'DONE_UNVERIFIED' }).Count 2 '计划状态应持久化为 DONE_UNVERIFIED'
    # 运行证据与耗时必须落盘到计划与 summary（Spec 5.9），且 summary 的 evidence 有模拟关键字。
    foreach ($savedHost in @($savedPlan.hosts)) {
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$savedHost.startedAt)) ("计划主机 {0} 应记录 startedAt" -f $savedHost.ip)
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$savedHost.finishedAt)) ("计划主机 {0} 应记录 finishedAt" -f $savedHost.ip)
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$savedHost.evidence)) ("计划主机 {0} 应记录 evidence" -f $savedHost.ip)
    }
    foreach ($summaryRow in @($summaryRows)) {
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$summaryRow.startedAt)) ("summary 主机 {0} 应记录 startedAt" -f $summaryRow.ip)
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$summaryRow.finishedAt)) ("summary 主机 {0} 应记录 finishedAt" -f $summaryRow.ip)
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$summaryRow.evidence)) ("summary 主机 {0} 应记录 evidence" -f $summaryRow.ip)
        Assert-True ([string]$summaryRow.evidence -match '(?i)mock|powerstate') ("summary 主机 {0} 的 evidence 应含模拟证据关键字" -f $summaryRow.ip)
    }
    # $planRaw 是安装前快照，需再读安装后的计划，确保落盘的 evidence/reason 也纳入哨兵扫描。
    $planRawAfter = Get-Content -LiteralPath $planPath -Raw -Encoding UTF8
    $leakText = $planRaw + $planRawAfter + (Get-Content -LiteralPath $summaryCsv -Raw -Encoding UTF8) + (Get-Content -LiteralPath $summaryMd -Raw -Encoding UTF8) + (Get-Content -LiteralPath $journalPath -Raw -Encoding UTF8)
    Assert-True (-not $leakText.Contains($secret)) '计划/汇总/台账均不得包含哨兵口令'

    # 第 4 组：status -Json 输出可解析 JSON，done=2。
    Start-Group 'status -Json 统计正确'
    $statusRun = Invoke-Cli @('status', '-Plan', $planPath, '-Json')
    Assert-Equal $statusRun.Code 0 ("status 应成功 / stderr={0}" -f $statusRun.StdErr)
    $statusJson = Convert-OutputJson -Result $statusRun -Label 'status'
    Assert-Equal ([int]$statusJson.total) 2 'status.total 应为 2'
    Assert-Equal ([int]$statusJson.done) 2 'status.done 应为 2'
    Assert-Equal ([int]$statusJson.failed) 0 'status.failed 应为 0'
    Assert-True ([int]$statusJson.journalCount -ge 2) 'status.journalCount 应至少为 2'

    # 第 5 组：retry -Json 只跑失败的那一台，另一台状态不变。
    Start-Group 'retry -Json 只重试失败主机'
    $planForRetry = (Get-Content -LiteralPath $planPath -Raw -Encoding UTF8) | ConvertFrom-Json
    $planForRetry.hosts[0].state = 'FAILED(TIMEOUT)'
    $planForRetry.hosts[0].reason = 'e2e 注入超时'
    $otherAttempts = [int]$planForRetry.hosts[1].attempts
    $planForRetry | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $planPath -Encoding UTF8
    $retry = Invoke-Cli @('retry', '-Plan', $planPath, '-MockRuntime', '-Yes', '-Json')
    Assert-Equal $retry.Code 0 ("retry 应成功 / stderr={0}" -f $retry.StdErr)
    $retryJson = Convert-OutputJson -Result $retry -Label 'retry'
    Assert-Equal @($retryJson.results).Count 1 'retry 只应执行 1 台失败主机'
    Assert-Equal ([string]@($retryJson.results)[0].ip) '192.0.2.11' 'retry 应只执行失败的那台'
    Assert-Equal ([string]@($retryJson.results)[0].state) 'DONE_UNVERIFIED' '重试后应为 DONE_UNVERIFIED'
    $afterRetry = (Get-Content -LiteralPath $planPath -Raw -Encoding UTF8) | ConvertFrom-Json
    Assert-Equal ([string]$afterRetry.hosts[0].state) 'DONE_UNVERIFIED' '失败主机恢复为 DONE_UNVERIFIED'
    Assert-Equal ([string]$afterRetry.hosts[1].state) 'DONE_UNVERIFIED' '另一台状态不应变化'
    Assert-Equal ([int]$afterRetry.hosts[1].attempts) $otherAttempts '另一台 attempts 不应变化'

    # 第 6 组：cleanup -Mock 只删除本地应答镜像。
    Start-Group 'cleanup -Mock 删除本地应答镜像'
    $planId = [string]$afterRetry.planId
    $answerOne = Join-Path $shareDir ("answer-{0}-192.0.2.11.img" -f $planId)
    $answerTwo = Join-Path $shareDir ("answer-{0}-192.0.2.12.img" -f $planId)
    Set-Content -LiteralPath $answerOne -Value 'dummy' -Encoding ASCII
    Set-Content -LiteralPath $answerTwo -Value 'dummy' -Encoding ASCII
    $cleanup = Invoke-Cli @('cleanup', '-Plan', $planPath, '-Mock')
    Assert-Equal $cleanup.Code 0 ("cleanup -Mock 应成功 / stderr={0}" -f $cleanup.StdErr)
    Assert-True (-not (Test-Path -LiteralPath $answerOne)) '应删除 192.0.2.11 的应答镜像'
    Assert-True (-not (Test-Path -LiteralPath $answerTwo)) '应删除 192.0.2.12 的应答镜像'

    # 第 7 组：bmc-account -Mock 覆盖 allowed 主机且不泄露新口令。
    Start-Group 'bmc-account -Mock 覆盖主机且脱敏'
    $bmc = Invoke-Cli @('bmc-account', '-Plan', $planPath, '-Action', 'EnsureOps', '-User', 'opsadmin', '-NewPass', $secret, '-Yes', '-Mock', '-Json')
    Assert-Equal $bmc.Code 0 ("bmc-account -Mock 应成功 / stderr={0}" -f $bmc.StdErr)
    $bmcJson = Convert-OutputJson -Result $bmc -Label 'bmc-account'
    Assert-Equal ([int]$bmcJson.total) 2 'bmc-account 应覆盖 2 台 allowed 主机'
    Assert-Equal ([int]$bmcJson.ok) 2 'bmc-account 应全部成功'
    Assert-True (-not (($bmc.StdOut + $bmc.StdErr).Contains($secret))) 'bmc-account 输出不得包含新口令'

    # 第 8 组：discover -Mock 输出候选且不生成计划。
    Start-Group 'discover -Mock 输出候选'
    $plansBefore = @(Get-ChildItem -LiteralPath $outDir -Filter 'plan-*.json' -File).Count
    $discover = Invoke-Cli @('discover', '-Mock')
    Assert-Equal $discover.Code 0 ("discover -Mock 应成功 / stderr={0}" -f $discover.StdErr)
    Assert-True ($discover.StdOut.Contains('192.0.2.11')) 'discover 应输出 192.0.2.11'
    Assert-True ($discover.StdOut.Contains('192.0.2.12')) 'discover 应输出 192.0.2.12'
    Assert-Equal @(Get-ChildItem -LiteralPath $outDir -Filter 'plan-*.json' -File).Count $plansBefore 'discover 不应生成计划文件'

    # 第 9 组：install 缺少 -Plan 应返回 2。
    Start-Group 'install 缺少 -Plan 返回 2'
    $noPlan = Invoke-Cli @('install', '-MockRuntime')
    Assert-Equal $noPlan.Code 2 'install 缺少 -Plan 应返回 2'
    $noPlanText = $noPlan.StdOut + $noPlan.StdErr
    Assert-True ($noPlanText -match '缺少参数') '错误信息应包含"缺少参数"'
    Assert-True ($noPlanText -match 'Plan') '错误信息应指明 -Plan'

    # 第 10 组：pack.ps1 生成两个 zip，含 templates、排除 tests/docs。
    Start-Group 'pack.ps1 生成两个 zip'
    $packRun = Invoke-Child -FilePath 'powershell' -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $packScript)
    Assert-Equal $packRun.Code 0 ("pack 应成功 / stdout={0} / stderr={1}" -f $packRun.StdOut, $packRun.StdErr)
    $distDir = Join-Path $root 'dist'
    $zipPlain = Join-Path $distDir 'h3c-batch-osdeploy.zip'
    $zipVersion = Join-Path $distDir ("h3c-batch-osdeploy-v{0}.zip" -f $version)
    Assert-True (Test-Path -LiteralPath $zipPlain) '应生成 h3c-batch-osdeploy.zip'
    Assert-True (Test-Path -LiteralPath $zipVersion) '应生成带版本号的 zip'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zipPlain)
    try {
        $entryNames = @($archive.Entries | ForEach-Object { $_.FullName })
    } finally {
        $archive.Dispose()
    }
    Assert-True ($entryNames -contains 'Batch-OSDeploy.ps1') 'zip 根目录应包含 Batch-OSDeploy.ps1'
    Assert-True ($entryNames -contains 'README.md') 'zip 应包含 README.md'
    Assert-True ($entryNames -contains 'docs/operation-manual.md') 'zip 应包含 docs/operation-manual.md'
    Assert-True (@($entryNames | Where-Object { $_ -like 'templates/*' }).Count -ge 1) 'zip 应包含 templates/'
    Assert-True ($entryNames -contains 'templates/kylin-v10sp3-desktop.template') 'zip 应包含 kylin-v10sp3-desktop.template'
    Assert-True ($entryNames -contains 'templates/kylin-v10sp3-minimal.template') 'zip 应包含 kylin-v10sp3-minimal.template'
    Assert-True ($entryNames -contains 'templates/windows-server2022.template') 'zip 应包含 windows-server2022.template'
    Assert-Equal @($entryNames | Where-Object { $_ -like 'tests/*' }).Count 0 'zip 不应包含 tests/'
    Assert-Equal @($entryNames | Where-Object { $_ -like 'docs/superpowers/*' }).Count 0 'zip 不应包含 docs/superpowers/'
    Assert-Equal @($entryNames | Where-Object { $_ -like 'dist/*' -or $_ -like 'outputs/*' }).Count 0 'zip 不应包含 dist/ 或 outputs/'

    # 第 11 组：help、未知参数、缺值参数与大小写不敏感。
    Start-Group 'help/未知参数/缺值参数/大小写'
    $help = Invoke-Cli @('help')
    Assert-Equal $help.Code 0 'help 应返回 0'
    Assert-True (($help.StdOut -match 'discover') -and ($help.StdOut -match 'prepare') -and ($help.StdOut -match 'bmc-account')) 'help 应列出主要子命令'
    $unknown = Invoke-Cli @('status', '-Plan', $planPath, '-NoSuchFlag')
    Assert-Equal $unknown.Code 2 '未知参数应返回 2'
    Assert-True ((($unknown.StdOut + $unknown.StdErr) -match '未知参数')) '未知参数应给出提示'
    $missing = Invoke-Cli @('status', '-Plan')
    Assert-Equal $missing.Code 2 '缺值参数应返回 2'
    Assert-True ((($missing.StdOut + $missing.StdErr) -match '缺少参数')) '缺值参数应给出提示'
    $lower = Invoke-Cli @('status', '-plan', $planPath, '-json')
    Assert-Equal $lower.Code 0 '参数名应大小写不敏感'
    $lowerJson = Convert-OutputJson -Result $lower -Label 'status(lower)'
    Assert-Equal ([int]$lowerJson.done) 2 '大小写不敏感调用应得到相同结果'

    # -MockRuntime 仅允许 install/retry；bmc-account -Mock 也必须校验 -Concurrency 为 1。
    Assert-True ($help.StdOut -match '等价 -MockRuntime') 'help 应说明 -Mock 在 install/retry 上等价 -MockRuntime'
    $badRuntime = Invoke-Cli @('cleanup', '-Plan', $planPath, '-MockRuntime')
    Assert-Equal $badRuntime.Code 2 '-MockRuntime 用于 cleanup 应返回 2'
    Assert-True ((($badRuntime.StdOut + $badRuntime.StdErr) -match 'MockRuntime')) '错误信息应指明 -MockRuntime 仅支持 install/retry'
    $badConcurrency = Invoke-Cli @('bmc-account', '-Plan', $planPath, '-Action', 'EnsureOps', '-User', 'opsadmin', '-NewPass', $secret, '-Yes', '-Mock', '-Concurrency', '2')
    Assert-Equal $badConcurrency.Code 2 'bmc-account -Mock -Concurrency 2 应返回 2'
    Assert-True (-not (($badConcurrency.StdOut + $badConcurrency.StdErr).Contains($secret))) '校验失败信息不得回显新口令'

    # 文档存在性与关键内容（README 前置条件/bmc-account；手册回滚/DONE_UNVERIFIED）。
    $readmeText = [System.IO.File]::ReadAllText((Join-Path $root 'README.md'), [System.Text.Encoding]::UTF8)
    $manualText = [System.IO.File]::ReadAllText((Join-Path $root 'docs/operation-manual.md'), [System.Text.Encoding]::UTF8)
    Assert-True ($readmeText.Contains('前置条件')) 'README 应包含“前置条件”'
    Assert-True ($readmeText.Contains('bmc-account')) 'README 应包含“bmc-account”'
    Assert-True ($manualText.Contains('回滚')) '操作手册应包含“回滚”'
    Assert-True ($manualText.Contains('DONE_UNVERIFIED')) '操作手册应包含“DONE_UNVERIFIED”'

    Assert-Equal $script:groupNo 11 '应执行 11 组断言'
    Write-Output ("e2e PASS：{0} 组断言全部通过" -f $script:groupNo)
    exit 0
} finally {
    if (Test-Path -LiteralPath $tmp) {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
