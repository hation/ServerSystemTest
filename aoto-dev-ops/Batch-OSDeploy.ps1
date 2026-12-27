# Batch-OSDeploy.ps1
# 单入口：只做参数解析与分发，业务逻辑放在 scripts/。
# install/retry 支持 -NfsHostExe <Aoto-DevOps-Gui.exe>（XorcoreBMC NFS 宿主；未传时自动在脚本目录/scripts/当前目录查找）。
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Command,
    [Parameter(ValueFromRemainingArguments = $true)]$Rest
)

$root = Split-Path -Parent $PSCommandPath
$common = Join-Path $root 'scripts/Bat-Common.ps1'
if (-not (Test-Path -LiteralPath $common -PathType Leaf)) {
    [Console]::Error.WriteLine("缺少脚本库：$common")
    exit 1
}
. $common
Import-BatCommon -Root $root

$validCommands = @('help', 'discover', 'prepare', 'install', 'status', 'retry', 'cleanup', 'bmc-account', 'bios-apply', 'fru-set')
if ($validCommands -notcontains $Command) {
    Write-BatLog "未知命令：$Command（Unknown command: $Command）" 'ERROR'
    Write-BatLog '可用命令：help/discover/prepare/install/status/retry/cleanup/bmc-account/bios-apply/fru-set' 'ERROR'
    exit 2
}

try {
    $cli = ConvertFrom-BatCliArgs -Arguments $Rest
} catch {
    [Console]::Error.WriteLine(("用法错误：{0}" -f $_.Exception.Message))
    exit 2
}

$script:CliExitCode = 0

function Test-CliSwitch {
    param($Map, [string]$Name)
    return ($Map.ContainsKey($Name) -and $Map[$Name] -eq $true)
}

function Get-CliValue {
    param($Map, [string]$Name)
    if ($Map.ContainsKey($Name)) { return [string]$Map[$Name] }
    return ''
}

function Require-CliValue {
    param($Map, [string]$Name)
    $value = Get-CliValue -Map $Map -Name $Name
    if ([string]::IsNullOrWhiteSpace($value)) {
        throw ("缺少参数：-{0}" -f $Name)
    }
    return $value
}

function Get-IntCliValue {
    param($Map, [string]$Name, [int]$Default)
    if ($Map.ContainsKey($Name)) { return [int]$Map[$Name] }
    return $Default
}

function Import-BatVendorForRealRun {
    Import-BatVendorLib -Root $root
}

function Read-CliPlan {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw ("缺少参数：-Plan 指向的计划文件不存在：{0}" -f $Path)
    }
    return (Get-BatPlan -Path $Path)
}

function Get-CliPlanDir {
    param([string]$Path)
    return (Split-Path -Parent (Resolve-Path -LiteralPath $Path).Path)
}

function Get-CliHostRows {
    param($Plan)
    return @($Plan.hosts | Where-Object { Test-BatAllowedHost $_ } | ForEach-Object {
        [pscustomobject]@{
            ip       = [string](Get-BatDeployProperty -Object $_ -Name 'ip' -Default '')
            hostname = [string](Get-BatDeployProperty -Object $_ -Name 'hostname' -Default '')
            state    = [string](Get-BatDeployProperty -Object $_ -Name 'state' -Default '')
            reason   = [string](Get-BatDeployProperty -Object $_ -Name 'reason' -Default '')
            attempts = [int](Get-BatDeployProperty -Object $_ -Name 'attempts' -Default 0)
        }
    })
}

function Write-CliJson {
    param($Object)
    Write-Output ($Object | ConvertTo-Json -Depth 10)
}

function Invoke-DiscoverCommand {
    param($Map, [bool]$Json, [bool]$Mock)

    # -Brands 仅在显式传入时原样透传给组件（组件自行拆分并做大小写不敏感过滤）。
    $brandsRaw = Get-CliValue -Map $Map -Name 'Brands'
    $subnetsRaw = Get-CliValue -Map $Map -Name 'Subnets'
    $portsRaw = Get-CliValue -Map $Map -Name 'Ports'
    $timeoutSec = Get-IntCliValue -Map $Map -Name 'TimeoutSec' -Default 0

    $ports = @(443, 80)
    if (-not [string]::IsNullOrWhiteSpace($portsRaw)) {
        $parsedPorts = New-Object System.Collections.ArrayList
        foreach ($token in @($portsRaw -split '[,;\s]+')) {
            if ([string]::IsNullOrWhiteSpace($token)) { continue }
            $port = 0
            if (-not [int]::TryParse($token.Trim(), [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
                throw ("参数 -Ports 需要 1-65535 的端口：{0}" -f $token)
            }
            [void]$parsedPorts.Add($port)
        }
        if ($parsedPorts.Count -eq 0) { throw '参数 -Ports 不能为空' }
        $ports = @($parsedPorts.ToArray())
    }

    if ($Mock) {
        $candidates = @(
            [pscustomobject]@{ ip = '192.0.2.11'; port = 443; brand = 'H3C'; base = 'https://192.0.2.11'; source = 'mock'; authRequired = $false },
            [pscustomobject]@{ ip = '192.0.2.12'; port = 443; brand = 'H3C'; base = 'https://192.0.2.12'; source = 'mock'; authRequired = $false }
        )
        $scanned = @($candidates | ForEach-Object {
            [pscustomobject]@{
                target = ("{0}:{1}" -f $_.ip, $_.port)
                ip     = $_.ip
                port   = $_.port
                state  = 'open'
                brand  = $_.brand
                reason = ''
            }
        })
        $hosts = @($scanned | ForEach-Object { [string]$_.ip } | Sort-Object -Unique).Count
        $openCount = @($scanned | Where-Object { $_.state -eq 'open' }).Count
        $result = [pscustomobject][ordered]@{
            command    = 'discover'
            ranges     = @()
            candidates = @($candidates)
            scanned    = @($scanned)
            summary    = [ordered]@{
                hosts      = $hosts
                targets    = $scanned.Count
                open       = $openCount
                candidates = $candidates.Count
                elapsedSec = 0
            }
        }
        if ($Json) {
            Write-CliJson $result
        } else {
            Write-Output ("发现候选 BMC：{0} 台" -f $candidates.Count)
            foreach ($candidate in $candidates) {
                Write-Output ("  {0}  {1}  {2}" -f $candidate.ip, $candidate.brand, $candidate.base)
            }
            Write-Output ("扫描目标 {0} 个（{1} 个 IP），端口开放 {2} 个。" -f $scanned.Count, $hosts, $openCount)
        }
        $script:CliExitCode = if ($candidates.Count -eq 0) { 1 } else { 0 }
        return
    }

    # 与 install/cleanup/bmc-account 一致：真实发现前先加载 vendor，缺失时 fail-fast（退出码 2）。
    Import-BatVendorForRealRun
    $component = Join-Path $root 'components/HdmDiscovery/Invoke-HdmDiscovery.ps1'
    if (-not (Test-Path -LiteralPath $component -PathType Leaf)) {
        throw '前置条件不满足：缺少 HDM 发现组件'
    }
    $user = Require-CliValue -Map $Map -Name 'User'
    $pass = Get-CliValue -Map $Map -Name 'Pass'

    # 组件的 Ranges/Ports 是数组参数，在 -File 子进程里无法用逗号串正确绑定（"443,80" 会被解析成 44380）；
    # 这里写一次性 runner，在子进程内以数组方式调用组件，避免改动组件契约。
    $tmpDir = Join-Path $env:TEMP ('aoto-hdm-cli-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    $runnerPath = Join-Path $tmpDir 'runner.ps1'
    $configPath = Join-Path $tmpDir 'config.json'
    $stdoutPath = Join-Path $tmpDir 'stdout.txt'
    $stderrPath = Join-Path $tmpDir 'stderr.txt'
    $previousPass = [Environment]::GetEnvironmentVariable('AOTO_HDM_PASS', 'Process')
    $code = 2
    $stdout = ''
    $stderr = ''
    try {
        $runner = @'
param([string]$ConfigPath)
$config = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
$scanArgs = @{
    User    = [string]$config.user
    PassEnv = [string]$config.passEnv
    Json    = $true
}
$ranges = @(([string]$config.rangesCsv) -split '[,;]' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
if ($ranges.Count -gt 0) { $scanArgs['Ranges'] = $ranges }
$ports = @()
foreach ($token in @(([string]$config.portsCsv) -split '[,;]')) {
    $text = $token.Trim()
    if ($text -eq '') { continue }
    $ports += [int]$text
}
if ($ports.Count -gt 0) { $scanArgs['Ports'] = $ports }
$brands = @(([string]$config.brandsCsv) -split '[,;]' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
if ($brands.Count -gt 0) { $scanArgs['Brands'] = $brands }
$timeout = 0
if ([int]::TryParse([string]$config.timeoutSec, [ref]$timeout) -and $timeout -gt 0) { $scanArgs['TimeoutSec'] = $timeout }
& ([string]$config.component) @scanArgs
exit $LASTEXITCODE
'@
        [System.IO.File]::WriteAllText($runnerPath, $runner, (New-Object System.Text.UTF8Encoding($true)))
        $config = [ordered]@{
            component  = $component
            rangesCsv  = $subnetsRaw
            portsCsv   = ($ports -join ',')
            brandsCsv  = $brandsRaw
            user       = $user
            passEnv    = 'AOTO_HDM_PASS'
            timeoutSec = $timeoutSec
        }
        [System.IO.File]::WriteAllText($configPath, ($config | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($true)))

        # 口令只经环境变量进入子进程，绝不出现在 runner 参数或落盘配置中。
        $env:AOTO_HDM_PASS = $pass
        $argumentText = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $runnerPath),
            '-ConfigPath', ('"{0}"' -f $configPath)
        ) -join ' '
        $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argumentText -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
        $code = [int]$proc.ExitCode
        if (Test-Path -LiteralPath $stdoutPath) { $stdout = [System.IO.File]::ReadAllText($stdoutPath) }
        if (Test-Path -LiteralPath $stderrPath) { $stderr = [System.IO.File]::ReadAllText($stderrPath) }
    } finally {
        if ($null -ne $previousPass) { $env:AOTO_HDM_PASS = $previousPass } else { Remove-Item -Path 'Env:AOTO_HDM_PASS' -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    if ($code -eq 2) {
        # 组件参数/前置错误：stderr 原样回显（不含口令），退出码 2。
        if (-not [string]::IsNullOrEmpty($stderr)) { [Console]::Error.Write($stderr) }
        $script:CliExitCode = 2
        return
    }

    if ($Json) {
        Write-Output $stdout.TrimEnd()
        $script:CliExitCode = $code
        return
    }

    $jsonStart = $stdout.IndexOf('{')
    if ($jsonStart -lt 0) { throw '发现组件未返回 JSON' }
    $result = $stdout.Substring($jsonStart) | ConvertFrom-Json
    $candidates = @($result.candidates)
    if ($candidates.Count -gt 0) {
        Write-Output '发现候选：'
        foreach ($candidate in $candidates) {
            $authText = if ($candidate.authRequired) { '需登录' } else { '免登录' }
            Write-Output ("  {0}:{1}  {2}  {3}  {4}" -f $candidate.ip, $candidate.port, $candidate.brand, $candidate.source, $authText)
        }
    } else {
        Write-Output '未发现 BMC 候选。'
    }
    Write-Output ("扫描目标 {0} 个（{1} 个 IP），端口开放 {2} 个，耗时 {3} 秒。" -f [int]$result.summary.targets, [int]$result.summary.hosts, [int]$result.summary.open, $result.summary.elapsedSec)
    if ($code -eq 1) {
        Write-BatLog '未发现任何候选 BMC，请检查管理网连通性、扫描范围与凭据' 'ERROR'
    }
    $script:CliExitCode = $code
}

function Invoke-PrepareCommand {
    param($Map, [bool]$Json, [bool]$Mock)

    $os = Require-CliValue -Map $Map -Name 'Os'
    $iso = Require-CliValue -Map $Map -Name 'Iso'
    $hostsCsv = Require-CliValue -Map $Map -Name 'Hosts'
    $outputDir = Require-CliValue -Map $Map -Name 'OutputDir'
    $profile = Get-CliValue -Map $Map -Name 'Profile'
    $credentialsFile = Get-CliValue -Map $Map -Name 'CredentialsFile'
    $template = Get-CliValue -Map $Map -Name 'Template'

    if (-not $Mock) {
        if (-not (Test-Path -LiteralPath $iso -PathType Leaf)) {
            throw ("前置条件不满足：ISO 不存在：{0}" -f $iso)
        }
        if (-not [string]::IsNullOrWhiteSpace($profile) -and -not (Test-Path -LiteralPath $profile -PathType Leaf)) {
            throw ("前置条件不满足：profile 不存在：{0}" -f $profile)
        }
        if (-not [string]::IsNullOrWhiteSpace($credentialsFile) -and -not (Test-Path -LiteralPath $credentialsFile -PathType Leaf)) {
            throw ("前置条件不满足：凭据文件不存在：{0}" -f $credentialsFile)
        }
    }

    $plan = New-BatPlan -Os $os -Iso $iso -HostsCsv $hostsCsv -Profile $profile -CredentialsFile $credentialsFile -OutputDir $outputDir -Template $template
    if (-not $Mock) {
        # Spec 5.5：ISO 必须位于共享目录内（部署时只按文件名拼 cifs URI）。
        Assert-BatIsoInSharePath -IsoPath $iso -SharePath ([string]$plan.share.path)
        if ($os -ieq 'windows') {
            # 挂载 ISO 读取 install.wim 索引，校验 profile.windows.imageName（需管理员权限）。
            $imageNames = @(Get-BatWindowsImageNames -IsoPath $iso)
            Assert-BatWindowsImageName -Names $imageNames -ImageName ([string]$plan.windows.imageName)
        }
    }
    $planDir = (Resolve-Path -LiteralPath $outputDir).Path
    $planPath = Join-Path $planDir ("plan-{0}.json" -f $plan.planId)
    $status = Get-BatBatchStatus -Plan $plan
    $hostCount = @($plan.hosts).Count

    if ($Json) {
        Write-CliJson ([pscustomobject]@{
            command  = 'prepare'
            planId   = [string]$plan.planId
            planPath = $planPath
            hosts    = $hostCount
            allowed  = $status.Total
        })
    } else {
        Write-Output ("安装计划已生成：{0}" -f $planPath)
        Write-Output ("主机数：{0}（allowed {1}）" -f $hostCount, $status.Total)
        Write-Output '本命令只生成计划，不会生成应答盘或创建共享；install 阶段再按计划执行。'
    }
    $script:CliExitCode = 0
}

function Invoke-InstallCommand {
    param($Map, [bool]$Json, [bool]$MockRuntime, [string]$CommandName = 'install', [bool]$ForceOnlyFailed = $false)

    $planPath = Require-CliValue -Map $Map -Name 'Plan'
    $plan = Read-CliPlan -Path $planPath
    $planDir = Get-CliPlanDir -Path $planPath
    $concurrency = Get-IntCliValue -Map $Map -Name 'Concurrency' -Default 8
    if ($concurrency -lt 1) { throw '参数 -Concurrency 必须大于等于 1' }
    $timeoutSec = Get-IntCliValue -Map $Map -Name 'InstallTimeoutSec' -Default 3600
    if ($timeoutSec -lt 60) { throw '参数 -InstallTimeoutSec 不能小于 60' }
    $yes = [bool](Test-CliSwitch -Map $Map -Name 'Yes')
    $stopOnError = [bool](Test-CliSwitch -Map $Map -Name 'StopOnError')
    $onlyFailed = $ForceOnlyFailed -or [bool](Test-CliSwitch -Map $Map -Name 'OnlyFailed')
    $nfsHostExe = Get-CliValue -Map $Map -Name 'NfsHostExe'

    $runner = $null
    if ($MockRuntime) {
        $runner = {
            param($HostEntry)
            $ip = [string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default '')
            $now = (Get-Date).ToString('o')
            return [pscustomobject]@{
                Ip         = $ip
                Ok         = $true
                State      = 'DONE_UNVERIFIED'
                Reason     = ''
                Evidence   = 'MOCK_RUNTIME: 模拟安装完成，未触达 BMC（需现场抽查）'
                StartedAt  = $now
                FinishedAt = $now
            }
        }
    } else {
        Import-BatVendorForRealRun
    }

    $result = Invoke-BatInstall -Plan $plan -Concurrency $concurrency -OnlyFailed:$onlyFailed -StopOnError:$stopOnError -Yes:$yes -InstallTimeoutSec $timeoutSec -PlanDir $planDir -NfsHostExe $nfsHostExe -HostRunner $runner
    Save-BatPlan -Plan $plan -Path $planPath
    $summaryPaths = @(Write-BatSummary -Plan $plan -OutputDir $planDir)
    $status = Get-BatBatchStatus -Plan $plan
    $resumed = @($result.Results).Count

    if ($Json) {
        $rows = @($result.Results | ForEach-Object {
            $state = [string]$_.State
            [pscustomobject]@{
                ip     = [string]$_.Ip
                state  = $state
                reason = [string]$_.Reason
                ok     = ($state -eq 'DONE_UNVERIFIED')
            }
        })
        Write-CliJson ([pscustomobject]@{
            command    = $CommandName
            planId     = [string](Get-BatDeployProperty -Object $plan -Name 'planId' -Default '')
            planPath   = $planPath
            total      = $status.Total
            done       = $status.Done
            failed     = $status.Failed
            skipped    = $status.Skipped
            resumed    = $resumed
            results    = $rows
            summaryCsv = [string]$summaryPaths[0]
            summaryMd  = [string]$summaryPaths[1]
        })
    } else {
        Write-Output ("{0} 结束：total={1} done={2} failed={3} skipped={4} resumed={5}" -f $CommandName, $status.Total, $status.Done, $status.Failed, $status.Skipped, $resumed)
        Write-Output ("汇总：{0}" -f $summaryPaths[0])
        Write-Output ("      {0}" -f $summaryPaths[1])
    }
    $script:CliExitCode = if ($status.Failed -gt 0) { 1 } else { 0 }
}

function Invoke-StatusCommand {
    param($Map, [bool]$Json)

    $planPath = Require-CliValue -Map $Map -Name 'Plan'
    $plan = Read-CliPlan -Path $planPath
    $planDir = Get-CliPlanDir -Path $planPath
    $status = Get-BatBatchStatus -Plan $plan
    $journalCount = 0
    try {
        # Read-BatJournal 用一元逗号返回数组，先赋值再计数，避免 @(调用) 把整个数组当成单个元素。
        $journalRecords = Read-BatJournal -PlanDir $planDir
        $journalCount = @($journalRecords).Count
    } catch {
        $journalCount = 0
    }
    $hosts = @(Get-CliHostRows -Plan $plan)

    if ($Json) {
        Write-CliJson ([pscustomobject]@{
            command      = 'status'
            planId       = [string](Get-BatDeployProperty -Object $plan -Name 'planId' -Default '')
            planPath     = $planPath
            total        = $status.Total
            done         = $status.Done
            failed       = $status.Failed
            skipped      = $status.Skipped
            journalCount = $journalCount
            hosts        = $hosts
        })
    } else {
        Write-Output ("计划 {0}：total={1} done={2} failed={3} skipped={4} journal={5}" -f `
            [string](Get-BatDeployProperty -Object $plan -Name 'planId' -Default ''), $status.Total, $status.Done, $status.Failed, $status.Skipped, $journalCount)
        foreach ($hostRow in $hosts) {
            Write-Output ("  {0}  {1}  {2}" -f $hostRow.ip, $hostRow.state, $hostRow.reason)
        }
    }
    $script:CliExitCode = if ($status.Failed -gt 0) { 1 } else { 0 }
}

function Invoke-CleanupCommand {
    param($Map, [bool]$Json, [bool]$Mock)

    $planPath = Require-CliValue -Map $Map -Name 'Plan'
    $plan = Read-CliPlan -Path $planPath
    $planDir = Get-CliPlanDir -Path $planPath

    if ($Mock) {
        $planId = [string](Get-BatDeployProperty -Object $plan -Name 'planId' -Default '')
        $sharePath = [string](Get-BatDeployProperty -Object $plan.share -Name 'path' -Default '')
        $results = New-Object System.Collections.Generic.List[object]
        $cleaned = 0
        $failed = 0
        foreach ($hostEntry in @($plan.hosts | Where-Object { Test-BatAllowedHost $_ })) {
            $ip = [string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')
            $ok = $true
            $reason = ''
            if (-not [string]::IsNullOrWhiteSpace($sharePath)) {
                $answerPath = Join-Path $sharePath ("answer-{0}-{1}.img" -f $planId, $ip)
                if (Test-Path -LiteralPath $answerPath -PathType Leaf) {
                    try {
                        Remove-Item -LiteralPath $answerPath -Force -ErrorAction Stop
                    } catch {
                        $ok = $false
                        $reason = $_.Exception.Message
                    }
                }
            }
            $state = if ($ok) { 'CLEANED' } else { 'FAILED(CLEANUP_FAILED)' }
            if ($ok) { $cleaned++ } else { $failed++ }
            Write-BatDeployJournal -PlanDir $planDir -Ip $ip -State $state -Reason $reason -Attempt 0
            $results.Add([pscustomobject]@{ Ip = $ip; Ok = $ok; State = $state; Reason = $reason })
        }
        $result = [pscustomobject]@{ Cleaned = $cleaned; Failed = $failed; Results = $results.ToArray() }
    } else {
        Import-BatVendorForRealRun
        $yes = [bool](Test-CliSwitch -Map $Map -Name 'Yes')
        $result = Invoke-BatCleanup -Plan $plan -Yes:$yes
    }

    if ($Json) {
        Write-CliJson ([pscustomobject]@{
            command = 'cleanup'
            planId  = [string](Get-BatDeployProperty -Object $plan -Name 'planId' -Default '')
            cleaned = [int]$result.Cleaned
            failed  = [int]$result.Failed
            results = @($result.Results)
        })
    } else {
        Write-Output ("清理结束：cleaned={0} failed={1}" -f [int]$result.Cleaned, [int]$result.Failed)
        foreach ($row in @($result.Results)) {
            Write-Output ("  {0}  {1}  {2}" -f [string]$row.Ip, [string]$row.State, [string]$row.Reason)
        }
    }
    $script:CliExitCode = if ([int]$result.Failed -gt 0) { 1 } else { 0 }
}

function Invoke-BmcAccountCommand {
    param($Map, [bool]$Json, [bool]$Mock)

    $planPath = Require-CliValue -Map $Map -Name 'Plan'
    $plan = Read-CliPlan -Path $planPath
    $action = Require-CliValue -Map $Map -Name 'Action'
    $user = Require-CliValue -Map $Map -Name 'User'
    $newPass = Require-CliValue -Map $Map -Name 'NewPass'
    $role = Get-CliValue -Map $Map -Name 'Role'
    if ([string]::IsNullOrWhiteSpace($role)) { $role = 'Administrator' }
    $concurrency = Get-IntCliValue -Map $Map -Name 'Concurrency' -Default 1
    # 账号变更不支持并发；Mock 路径也必须执行同一校验，避免参数被静默忽略。
    if ($concurrency -ne 1) {
        throw ("批量 BMC 账号变更当前仅支持顺序执行，-Concurrency 必须为 1（收到 {0}）" -f $concurrency)
    }
    $stopOnError = [bool](Test-CliSwitch -Map $Map -Name 'StopOnError')
    $yes = [bool](Test-CliSwitch -Map $Map -Name 'Yes')

    if ($action -ne 'EnsureOps') {
        throw ("不支持的 BMC 账号动作：{0}（当前仅支持 EnsureOps）" -f $action)
    }
    if (-not $yes) {
        throw '批量 BMC 账号变更需要显式 -Yes 确认'
    }

    if ($Mock) {
        $rows = @($plan.hosts | Where-Object { Test-BatAllowedHost $_ } | ForEach-Object {
            [pscustomobject]@{
                Ip     = [string](Get-BatDeployProperty -Object $_ -Name 'ip' -Default '')
                Ok     = $true
                Action = 'created'
                Reason = ''
            }
        })
        $result = [pscustomobject]@{ Total = $rows.Count; Ok = $rows.Count; Failed = 0; Results = $rows }
    } else {
        Import-BatVendorForRealRun
        $result = Invoke-BatBmcAccount -Plan $plan -Action $action -User $user -Password $newPass -Role $role -Concurrency $concurrency -StopOnError:$stopOnError -Yes:$true
    }

    if ($Json) {
        Write-CliJson ([pscustomobject]@{
            command = 'bmc-account'
            planId  = [string](Get-BatDeployProperty -Object $plan -Name 'planId' -Default '')
            action  = $action
            role    = $role
            total   = [int]$result.Total
            ok      = [int]$result.Ok
            failed  = [int]$result.Failed
            results = @($result.Results)
        })
    } else {
        Write-Output ("BMC 账号 {0} 结束：total={1} ok={2} failed={3}" -f $action, [int]$result.Total, [int]$result.Ok, [int]$result.Failed)
        foreach ($row in @($result.Results)) {
            Write-Output ("  {0}  {1}  {2}" -f [string]$row.Ip, [string]$row.Action, [string]$row.Reason)
        }
    }
    $script:CliExitCode = if ([int]$result.Failed -gt 0) { 1 } else { 0 }
}

function Invoke-BatchApplyCommand {
    param($Map, [bool]$Json, [bool]$Mock, [string]$Kind)

    $planPath = Require-CliValue -Map $Map -Name 'Plan'
    $plan = Read-CliPlan -Path $planPath
    $planDir = Get-CliPlanDir -Path $planPath
    $user = Require-CliValue -Map $Map -Name 'User'
    $pass = Get-CliValue -Map $Map -Name 'Pass'
    $outputDir = Get-CliValue -Map $Map -Name 'OutputDir'
    if ([string]::IsNullOrWhiteSpace($outputDir)) {
        $outputDir = Join-Path $planDir 'batch-apply'
    }

    $command = if ($Kind -eq 'bios') { 'bios-apply' } else { 'fru-set' }

    $configPath = ''
    $fruSet = ''
    if ($Kind -eq 'bios') {
        $configPath = Require-CliValue -Map $Map -Name 'ConfigPath'
        # BIOS 护栏：在任何编排/子进程启动之前拒绝含网络/协议/账号字段的配置（错误文案含字段名）。
        $config = (Get-Content -LiteralPath $configPath -Raw -Encoding UTF8) | ConvertFrom-Json
        foreach ($field in @('network', 'protocol', 'accounts')) {
            $prop = $config.PSObject.Properties[$field]
            if ($null -eq $prop) { continue }
            $items = @($prop.Value | Where-Object { $null -ne $_ })
            if ($items.Count -gt 0) {
                throw ("BIOS 配置含非空 '{0}' 数组（批量 bios-apply 仅接受 BIOS 专用字段，拒绝网络/协议/账号写入）" -f $field)
            }
        }
    } else {
        $fruSet = Require-CliValue -Map $Map -Name 'FruSet'
    }

    $hosts = @(Get-CliHostRows -Plan $plan | ForEach-Object { [string]$_.ip } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    if ($Mock) {
        $results = @($hosts | ForEach-Object { [pscustomobject]@{ host = $_; ok = $true; reason = '' } })
        $result = [pscustomobject]@{
            command = $command
            kind    = $Kind
            total   = $hosts.Count
            ok      = $hosts.Count
            failed  = 0
            results = $results
        }
    } else {
        Import-BatVendorForRealRun
        if (-not (Test-Path -LiteralPath $outputDir -PathType Container)) {
            New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
        }
        $component = Join-Path $root 'components/HdmBatch/Invoke-HdmBatchApply.ps1'
        if (-not (Test-Path -LiteralPath $component -PathType Leaf)) {
            throw '前置条件不满足：缺少 HdmBatch 批量编排组件'
        }
        $hostsPath = Join-Path $outputDir 'hosts.json'
        [System.IO.File]::WriteAllText($hostsPath, ($hosts | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))

        $componentArgs = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $component,
            '-Kind', $Kind, '-Hosts', $hostsPath, '-User', $user,
            '-Pass', $pass, '-OutDir', $outputDir,
            '-ScriptsDir', (Join-Path $root 'vendor')
        )
        if ($Kind -eq 'bios') {
            $componentArgs += @('-ConfigPath', $configPath)
        } else {
            $componentArgs += @('-FruSet', $fruSet)
        }
        & powershell.exe @componentArgs

        $resultPath = Join-Path $outputDir 'result.json'
        if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) {
            throw ('批量编排未生成结果文件：{0}' -f $resultPath)
        }
        $result = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }

    if ($Json) {
        Write-CliJson ([pscustomobject]@{
            command = $command
            kind    = $Kind
            total   = [int]$result.total
            ok      = [int]$result.ok
            failed  = [int]$result.failed
            results = @($result.results)
        })
    } else {
        Write-Output ("{0} 结束：total={1} ok={2} failed={3}" -f $command, [int]$result.total, [int]$result.ok, [int]$result.failed)
        foreach ($row in @($result.results)) {
            Write-Output ("  {0}  {1}  {2}" -f [string]$row.host, [string]$row.ok, [string]$row.reason)
        }
    }
    $script:CliExitCode = if ([int]$result.failed -gt 0) { 1 } else { 0 }
}

$jsonMode = [bool](Test-CliSwitch -Map $cli -Name 'Json')
if ($jsonMode) { Set-BatLogQuiet -Quiet $true }
$mockMode = [bool](Test-CliSwitch -Map $cli -Name 'Mock')
$mockRuntimeFlag = [bool](Test-CliSwitch -Map $cli -Name 'MockRuntime')
# -MockRuntime 只对安装类命令有意义；其他命令传入视为用法错误。
if ($mockRuntimeFlag -and @('install', 'retry') -notcontains $Command) {
    [Console]::Error.WriteLine(("用法错误：-MockRuntime 仅支持 install/retry（收到命令 {0}）" -f $Command))
    exit 2
}
# install/retry 上 -Mock 是 -MockRuntime 的兼容别名；其余命令仍按各自的离线模拟处理。
$mockRuntimeMode = $mockRuntimeFlag -or $mockMode

try {
    switch ($Command) {
        'help' { Show-BatHelp; $script:CliExitCode = 0 }
        'discover' { Invoke-DiscoverCommand -Map $cli -Json $jsonMode -Mock $mockMode }
        'prepare' { Invoke-PrepareCommand -Map $cli -Json $jsonMode -Mock $mockMode }
        'install' { Invoke-InstallCommand -Map $cli -Json $jsonMode -MockRuntime $mockRuntimeMode -CommandName 'install' }
        'status' { Invoke-StatusCommand -Map $cli -Json $jsonMode }
        'retry' { Invoke-InstallCommand -Map $cli -Json $jsonMode -MockRuntime $mockRuntimeMode -CommandName 'retry' -ForceOnlyFailed $true }
        'cleanup' { Invoke-CleanupCommand -Map $cli -Json $jsonMode -Mock $mockMode }
        'bmc-account' { Invoke-BmcAccountCommand -Map $cli -Json $jsonMode -Mock $mockMode }
        'bios-apply' { Invoke-BatchApplyCommand -Map $cli -Json $jsonMode -Mock $mockMode -Kind 'bios' }
        'fru-set' { Invoke-BatchApplyCommand -Map $cli -Json $jsonMode -Mock $mockMode -Kind 'fru' }
    }
} catch {
    Write-BatLog ("{0} 失败：{1}" -f $Command, $_.Exception.Message) 'ERROR'
    $script:CliExitCode = 2
}
exit $script:CliExitCode
