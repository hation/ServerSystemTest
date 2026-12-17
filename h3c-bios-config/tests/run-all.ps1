# tests/run-all.ps1
# 测试 runner：可配置并行（-Workers 1..16 / -Serial）+ 端口隔离 + 快速/过滤/增量通道（-Fast/-Filter/-Changed/-List）。
# 默认 Workers=4；全量回归由用户手动触发（无参数）。设计见 docs/superpowers/specs/2026-12-08-test-runner-speedup-design.md
# 端口：第 k 个测试用 19100+k-1（被占用时向后扫描，最多尝试 200 个），经环境变量 H3C_TEST_PORT 传给子进程，并行互不冲突。
# 端口冲突（输出含「已被占用」/ HttpListener 注册冲突 / Mock 服务器启动失败等）自动换端口重试 1 次。
# 每个测试结束回收该端口上的 mock 残留；启动前清理孤儿 mock（父进程已不存在的 Mock-Redfish-Server.ps1）。
# 失败语义：不做首停，全部跑完再汇总 FAILED 并 exit 1；测试文件缺失记 SKIP；空选择/非法 -Filter 通配 exit 1。

[CmdletBinding()]
param(
    [int]$Workers = 4,
    [switch]$Serial,
    [switch]$Fast,
    [string]$Filter = '',
    [switch]$Changed,
    [switch]$List
)

$script:testRoot = Split-Path -Parent $PSCommandPath
$script:productRoot = Split-Path -Parent $script:testRoot

# 固定顺序（与任务划分一致）；新增测试须同时加入本清单，否则不会被全量执行
$script:testFiles = @(
    'test-http-layer.ps1',
    'test-session-cache.ps1',
    'test-session-cache-script.ps1',
    'test-web-session-cache.ps1',
    'test-connect-cache.ps1',
    'test-discover.ps1',
    'test-discover-script.ps1',
    'test-discover-vendors.ps1',
    'test-auto-discover-e2e.ps1',
    'test-registry.ps1',
    'test-plan.ps1',
    'test-accounts.ps1',
    'test-apply.ps1',
    'test-step.ps1',
    'test-verdict.ps1',
    'test-check.ps1',
    'test-dhcp.ps1',
    'test-rev.ps1',
    'test-fru-mock.ps1',
    'test-fru-image.ps1',
    'test-fru.ps1',
    'test-fru-contract.ps1',
    'test-fru-ipmi.ps1',
    'test-fru-list.ps1',
    'test-fru-identity.ps1',
    'test-multibrand-fru.ps1',
    'test-bios-snapshot.ps1',
    'test-multibrand-snapshot.ps1',
    'test-doc-coverage.ps1',
    'test-brand-detect.ps1',
    'test-brand-resolver.ps1',
    'test-h3c-resolver-parity.ps1',
    'test-bios-profiles.ps1',
    'test-multibrand-bios.ps1',
    'test-multibrand-accounts.ps1',
    'test-multibrand-network.ps1',
    'test-config-preview.ps1',
    'test-config-apply.ps1',
    'test-xorcore-config.ps1',
    'test-session-host.ps1',
    'test-dhcp-discovery.ps1',
    'test-batch-apply.ps1'
)

# 快速通道：纯逻辑测试（无 mock），秒级反馈
$script:fastTests = @('test-session-cache.ps1', 'test-plan.ps1', 'test-verdict.ps1', 'test-doc-coverage.ps1', 'test-brand-detect.ps1', 'test-bios-profiles.ps1', 'test-batch-apply.ps1')

# 共享文件：任一变更即回退全量，避免漏测
$script:sharedTests = @('Mock-Redfish-Server.ps1', 'mock-ipmitool.ps1', 'mock-ipmitool.cmd', 'test-helpers.ps1', 'run-all.ps1')

# 端口冲突的典型输出（测试自身端口预检失败 / 子进程 bind 失败）
$script:portConflictPattern = '已被占用|Address already in use|Only one usage of each socket address|conflicts with an existing registration|being used by another process|Mock 服务器启动失败'

# 检测 127.0.0.1:<Port> 是否可绑定（可用返回 $true）
function Test-PortFree {
    param([int]$Port)
    $listener = $null
    try {
        $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
        $listener.Start()
        return $true
    } catch {
        return $false
    } finally {
        if ($listener) { try { $listener.Stop() } catch { } }
    }
}

# 从 $Base 起向后扫描最多 200 个端口，跳过已分配与不可绑定的；全被占返回 0
function Get-FreePort {
    param([int]$Base, [hashtable]$Assigned)
    for ($i = 0; $i -lt 200; $i++) {
        $cand = $Base + $i
        if ($Assigned.ContainsKey($cand)) { continue }
        if (Test-PortFree -Port $cand) { return $cand }
    }
    return 0
}

# 解析 netstat 的 LISTENING 行，返回 端口(int) → PID(int) 映射；解析失败返回空表
function Get-ListeningPortMap {
    $map = @{}
    $lines = @()
    try { $lines = @(& netstat.exe -ano -p tcp 2>$null) } catch { return $map }
    foreach ($line in $lines) {
        if ($null -eq $line -or $line -notmatch 'LISTENING') { continue }
        $cols = @(($line.Trim()) -split '\s+')
        if ($cols.Count -lt 5) { continue }
        $local = $cols[1]
        $idx = $local.LastIndexOf(':')
        if ($idx -lt 0) { continue }
        $port = 0
        $procId = 0
        if (-not [int]::TryParse($local.Substring($idx + 1), [ref]$port)) { continue }
        if (-not [int]::TryParse($cols[4], [ref]$procId)) { continue }
        $map[$port] = $procId
    }
    return $map
}

# 判断进程是否为 Mock-Redfish-Server.ps1（命令行匹配，不区分大小写）；取不到/CIM 异常返回 $false
function Test-MockProcess {
    param([int]$ProcId)
    if ($ProcId -le 0) { return $false }
    try { $proc = Get-CimInstance Win32_Process -Filter ("ProcessId = {0}" -f $ProcId) -ErrorAction Stop } catch { return $false }
    if ($null -eq $proc -or [string]::IsNullOrEmpty($proc.CommandLine)) { return $false }
    return ($proc.CommandLine -match 'Mock-Redfish-Server\.ps1')
}

# 回收占用该端口的 mock 残留：确认是 mock 才杀，返回是否真的杀了进程。
# HttpListener 的监听套接字归 http.sys（netstat 里 PID 为 4，无命令行可校验），故优先按命令行
# （Mock-Redfish-Server.ps1 + -Port <端口>）且父进程已退出来定位；非 mock 绝不误杀。
function Clear-ResidualMock {
    param([int]$Port)
    if ($Port -le 0) { return $false }
    if (Test-PortFree -Port $Port) { return $false }
    # 主路径：按命令行定位（解决 HttpListener PID=4 无法校验的问题）
    try { $procs = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction Stop) } catch { $procs = @() }
    $portPattern = '-Port\s+' + $Port + '(\s|$)'
    $killed = $false
    foreach ($p in $procs) {
        $procId = [int]$p.ProcessId
        if ($procId -eq $PID) { continue }
        if ([string]::IsNullOrEmpty($p.CommandLine)) { continue }
        if ($p.CommandLine -notmatch 'Mock-Redfish-Server\.ps1') { continue }
        if ($p.CommandLine -notmatch $portPattern) { continue }
        # 父进程仍存活的 mock 属于正在运行的任务，绝不杀
        if (Get-Process -Id ([int]$p.ParentProcessId) -ErrorAction SilentlyContinue) { continue }
        try { & taskkill.exe /PID $procId /T /F 2>$null | Out-Null } catch { }
        try { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue } catch { }
        $killed = $true
    }
    if ($killed) {
        Start-Sleep -Milliseconds 100
        return $true
    }
    # 兜底：按 netstat 的 LISTENING PID（非 HttpListener 场景，如普通 TCP 监听）
    for ($i = 0; $i -lt 3; $i++) {
        $map = Get-ListeningPortMap
        if (-not $map.ContainsKey($Port)) {
            # 端口不在 LISTENING（TIME_WAIT/瞬时状态）：稍等再看
            Start-Sleep -Milliseconds 200
            continue
        }
        $procId = [int]$map[$Port]
        # 占用者不是 mock 时绝不能误杀别人的进程
        if (-not (Test-MockProcess -ProcId $procId)) { return $false }
        try { & taskkill.exe /PID $procId /T /F 2>$null | Out-Null } catch { }
        try { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue } catch { }
        Start-Sleep -Milliseconds 100
        return $true
    }
    return $false
}

# 清理孤儿 mock：父进程已不存在的 Mock-Redfish-Server.ps1（父进程仍在的绝不杀），返回清理个数
function Clear-OrphanMocks {
    try { $procs = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction Stop) } catch { return 0 }
    $count = 0
    foreach ($p in $procs) {
        $procId = [int]$p.ProcessId
        if ($procId -eq $PID) { continue }
        if ([string]::IsNullOrEmpty($p.CommandLine)) { continue }
        if ($p.CommandLine -notmatch 'Mock-Redfish-Server\.ps1') { continue }
        # 父进程仍存活（不限 powershell.exe，cmd.exe 等也算）则不是孤儿，绝不杀
        if (Get-Process -Id ([int]$p.ParentProcessId) -ErrorAction SilentlyContinue) { continue }
        try { Stop-Process -Id $procId -Force -ErrorAction Stop; $count++ } catch { }
    }
    return $count
}

# 取某路径中指定目录段之后的部分（兼容仓库根相对/产品根相对/反斜杠）
function Get-SegmentRelative {
    param([string]$Path, [string]$Segment)
    $p = $Path -replace '\\', '/'
    $lower = $p.ToLowerInvariant()
    if ($lower.StartsWith($Segment + '/')) { return $p.Substring($Segment.Length + 1) }
    $marker = '/' + $Segment + '/'
    $idx = $lower.IndexOf($marker)
    if ($idx -ge 0) { return $p.Substring($idx + $marker.Length) }
    return $null
}

# 在所有测试文件中按文件名子串检索引用了该脚本的测试
function Find-TestsReferencing {
    param([string]$FileName)
    $hits = New-Object System.Collections.Generic.List[string]
    $needle = $FileName.ToLowerInvariant()
    foreach ($t in $script:testFiles) {
        $p = Join-Path $script:testRoot $t
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { continue }
        $content = Get-Content -LiteralPath $p -Raw -Encoding UTF8
        if ($content -and $content.ToLowerInvariant().Contains($needle)) { [void]$hits.Add($t) }
    }
    return $hits
}

# -Changed 映射：输入变更路径（仓库根相对，含未跟踪），返回测试文件名数组；无法精确映射时回退全量。
# 空输入返回空数组（表示无变更）。
function Get-TestsForChangedPaths {
    param([string[]]$Paths)
    if ($null -eq $Paths -or $Paths.Count -eq 0) { return @() }

    $selected = New-Object System.Collections.Generic.List[string]
    $needFull = $false

    foreach ($raw in $Paths) {
        if ([string]::IsNullOrWhiteSpace($raw)) { continue }
        $np = ($raw -replace '\\', '/').Trim().Trim('"')
        if ($np.StartsWith('./')) { $np = $np.Substring(2) }

        $testRel = Get-SegmentRelative -Path $np -Segment 'tests'
        $scriptRel = Get-SegmentRelative -Path $np -Segment 'scripts'

        if ($null -ne $testRel) {
            if ($testRel.Contains('/')) { $needFull = $true; break }              # tests/sample-data/* 等
            if ($script:sharedTests -contains $testRel) { $needFull = $true; break }
            if ($script:testFiles -contains $testRel) { [void]$selected.Add($testRel) }
            else { $needFull = $true; break }                                     # 未知 tests 文件，保守回退
        } elseif ($null -ne $scriptRel) {
            if ($scriptRel.Contains('/') -or -not $scriptRel.ToLowerInvariant().EndsWith('.ps1')) {
                $needFull = $true; break                                          # scripts 子目录/非 .ps1，保守回退
            }
            if ($scriptRel -like '*Lib*.ps1') { $needFull = $true; break }         # 基础库（*Lib*.ps1）被多脚本间接依赖，正文检索会漏
            $hits = @(Find-TestsReferencing -FileName $scriptRel)
            if ($hits.Count -eq 0) { $needFull = $true; break }                   # 0 命中回退全量
            foreach ($h in $hits) { if (-not $selected.Contains($h)) { [void]$selected.Add($h) } }
        } else {
            $needFull = $true; break                                              # 其他未知路径回退全量
        }
    }

    if ($needFull) { return @($script:testFiles) }
    # 大小写不敏感（与上面的 -contains 语义一致）
    return @($script:testFiles | Where-Object { $selected -contains $_ })
}

# 收集 git 变更路径（status 含未跟踪 + diff HEAD）。
# git status 失败（无 git / 非仓库 / 非零退出码）返回 $null 表示「无法判断」，由调用方回退全量；
# git diff 失败（如无提交历史）按容错忽略。
function Get-GitChangedPaths {
    $paths = New-Object System.Collections.Generic.List[string]
    try {
        $statusLines = & git -C $script:productRoot status --porcelain 2>$null
        if ($LASTEXITCODE -ne 0) { return $null }
        foreach ($line in @($statusLines)) {
            if ([string]::IsNullOrWhiteSpace($line) -or $line.Length -le 3) { continue }
            $rest = $line.Substring(3).Trim()
            if ($rest -match '^(.*?) -> (.*)$') {
                [void]$paths.Add($Matches[1].Trim().Trim('"'))
                [void]$paths.Add($Matches[2].Trim().Trim('"'))
            } else {
                [void]$paths.Add($rest.Trim('"'))
            }
        }
    } catch { return $null }
    try {
        $diffLines = & git -C $script:productRoot diff --name-only HEAD 2>$null
        foreach ($d in @($diffLines)) {
            if (-not [string]::IsNullOrWhiteSpace($d)) { [void]$paths.Add($d.Trim()) }
        }
    } catch { }

    $seen = @{}
    $unique = New-Object System.Collections.Generic.List[string]
    foreach ($p in $paths) {
        if (-not $seen.ContainsKey($p)) { $seen[$p] = $true; [void]$unique.Add($p) }
    }
    # 逗号确保返回数组对象本身：空变更不会被管道折叠成 $null（$null 专指「无法判断」）
    return ,$unique.ToArray()
}

# 读子进程输出文件：优先严格 UTF-8（含非法字节会抛异常），异常时回退系统默认编码
function Read-TextFileAuto {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    try { $bytes = [System.IO.File]::ReadAllBytes($Path) } catch { return '' }
    if ($null -eq $bytes -or $bytes.Length -eq 0) { return '' }
    try {
        $enc = New-Object System.Text.UTF8Encoding($false, $true)
        return $enc.GetString($bytes)
    } catch {
        return [System.Text.Encoding]::Default.GetString($bytes)
    }
}

# 被 dot-source 时只加载函数/常量，不执行测试（供映射规则单验）
if ($MyInvocation.InvocationName -eq '.') { return }

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

# ---- 选择逻辑：基础清单 →（-Changed 映射）→（-Fast 固定）→（-Filter 过滤）----
# 注：-Fast 直接固定 3 个纯逻辑测试，忽略 -Changed；其后仍可被 -Filter 进一步过滤。
if ($Fast) {
    $selected = @($script:fastTests)
} else {
    $selected = @($script:testFiles)
    if ($Changed) {
        $changedPaths = Get-GitChangedPaths
        if ($null -eq $changedPaths) {
            # git 状态不可用（无 git / 非仓库 / 命令失败）：无法判断变更，保守回退全量
            Write-Warning 'git 状态不可用，无法判断变更文件，回退全量测试'
            $selected = @($script:testFiles)
        } else {
            $selected = @(Get-TestsForChangedPaths -Paths $changedPaths)
            if ($selected.Count -eq 0) {
                Write-Output '（-Changed 未映射到任何测试，无需执行）'
                exit 0
            }
        }
    }
}
if (-not [string]::IsNullOrWhiteSpace($Filter)) {
    $patterns = @($Filter.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    # 通配模式预校验（构造不报错，IsMatch 时才编译校验）：非法模式（如未闭合的 '['）给出受控错误
    foreach ($pat in $patterns) {
        try {
            $wp = New-Object System.Management.Automation.WildcardPattern($pat)
            $null = $wp.IsMatch('')
        } catch {
            Write-Error ("无效的 -Filter 通配模式：'{0}'（请检查 [ ] * ? 等通配符是否配对）" -f $pat) -ErrorAction Continue
            exit 1
        }
    }
    $selected = @($selected | Where-Object {
        $n = $_
        @($patterns | Where-Object { $n -like $_ }).Count -gt 0
    })
}
if ($selected.Count -eq 0) {
    # -Filter 无命中属于输入错误，不能静默成功
    Write-Error ("没有匹配的测试：-Filter '{0}' 未命中任何测试（可用 -List 查看全部测试名）" -f $Filter) -ErrorAction Continue
    exit 1
}

$total = $selected.Count

# -List：只打印将运行的测试（带序号），不执行
if ($List) {
    $k = 0
    foreach ($name in $selected) {
        $k++
        Write-Output ("[{0}] {1}" -f $k, $name)
    }
    exit 0
}

# -List 不校验 Workers；真正执行前才校验
if ($Workers -lt 1 -or $Workers -gt 16) {
    Write-Error "Workers 必须在 1..16 之间（当前 $Workers）" -ErrorAction Continue
    exit 1
}
$maxParallel = if ($Serial) { 1 } else { $Workers }

# 启动前清理上次遗留的孤儿 mock（父进程已不存在的），避免端口被长期占用
$orphanCleaned = Clear-OrphanMocks
if ($orphanCleaned -gt 0) {
    Write-Output ("NOTE: 已清理 {0} 个上次遗留的孤儿 mock 进程" -f $orphanCleaned)
}

# ---- 前置护栏：shared/ 漂移校验（物化生成物须与 canonical 一致；失败计入失败汇总） ----
$sharedSyncFailed = $false
$sharedSyncScript = Join-Path (Split-Path -Parent $script:productRoot) 'build\Test-SharedSync.ps1'
Write-Output '=== test-shared-sync（shared 漂移校验） ==='
if (Test-Path -LiteralPath $sharedSyncScript -PathType Leaf) {
    $syncOut = & powershell -NoProfile -ExecutionPolicy Bypass -File $sharedSyncScript 2>&1 | Out-String
    $syncCode = $LASTEXITCODE
    if (-not [string]::IsNullOrWhiteSpace($syncOut)) { Write-Output $syncOut.TrimEnd() }
    if ($syncCode -eq 0) {
        Write-Output 'PASS'
    } else {
        $sharedSyncFailed = $true
        Write-Output ("FAIL (exit={0})" -f $syncCode)
    }
} else {
    Write-Output ("WARNING: 未找到 {0}，跳过 shared 漂移校验" -f $sharedSyncScript)
}
Write-Output ''

# ---- 端口分配：第 i 个（0 基）从 19100+i 起，向后扫描最多 200 个；保证互不相同 ----
$assignedPorts = @{}
$jobs = New-Object System.Collections.ArrayList
$k = 0
foreach ($name in $selected) {
    $k++
    $path = Join-Path $script:testRoot $name
    $job = [pscustomobject]@{
        Index = $k; Name = $name; Path = $path; Port = 0
        Process = $null; OutFile = $null; ErrFile = $null
        Started = $null; ExitCode = $null; Seconds = 0.0; Output = ''; Skip = $false; Retried = $false
    }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        $job.Skip = $true
        [void]$jobs.Add($job)
        continue
    }
    $base = 19100 + ($k - 1)
    $port = Get-FreePort -Base $base -Assigned $assignedPorts
    if ($port -eq 0) {
        Write-Error ("无法为 {0} 分配端口（起始 {1}，已尝试 200 个）" -f $name, $base)
        exit 1
    }
    $assignedPorts[$port] = $true
    $job.Port = $port
    [void]$jobs.Add($job)
}

# ---- 工作池执行 ----
$tempFiles = New-Object System.Collections.Generic.List[string]
$running = New-Object System.Collections.ArrayList
$pending = New-Object System.Collections.Queue
foreach ($job in $jobs) { if (-not $job.Skip) { $pending.Enqueue($job) } }

$passed = 0
$failed = 0
$skipped = 0
$cleanedCount = 0
$retriedCount = 0
$failedNames = New-Object System.Collections.Generic.List[string]
$exitCode = 0

try {
    while ($pending.Count -gt 0 -or $running.Count -gt 0) {
        # 补位启动，维持不超过 maxParallel 个在跑进程
        while ($running.Count -lt $maxParallel -and $pending.Count -gt 0) {
            $job = $pending.Dequeue()
            $job.OutFile = Join-Path $env:TEMP ('runall-' + [guid]::NewGuid().ToString('N') + '.out')
            $job.ErrFile = Join-Path $env:TEMP ('runall-' + [guid]::NewGuid().ToString('N') + '.err')
            [void]$tempFiles.Add($job.OutFile)
            [void]$tempFiles.Add($job.ErrFile)
            $job.Started = Get-Date
            $argString = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $job.Path
            # 启动前设置端口，子进程继承后立即切换/清除（父进程串行启动，快照安全）
            $env:H3C_TEST_PORT = "$($job.Port)"
            # 不用 -WindowStyle Hidden：它会新建 936 代码页控制台，使测试内部嵌套子进程的 UTF-8 输出被
            # GBK 误解码（吞字节）；-NoNewWindow 共享父进程 UTF-8 控制台，保证整棵进程树编码一致。
            $job.Process = Start-Process -FilePath 'powershell.exe' -ArgumentList $argString `
                -PassThru -NoNewWindow -RedirectStandardOutput $job.OutFile -RedirectStandardError $job.ErrFile
            # PS 5.1 已知行为：需启用事件以保留进程句柄，否则 WaitForExit 后 ExitCode 为 null
            $job.Process.EnableRaisingEvents = $true
            Remove-Item Env:H3C_TEST_PORT -ErrorAction SilentlyContinue
            [void]$running.Add($job)
        }

        $exitedAny = $false
        foreach ($job in @($running)) {
            if ($job.Process.WaitForExit(200)) {
                $job.ExitCode = $job.Process.ExitCode
                $job.Seconds = ((Get-Date) - $job.Started).TotalSeconds
                $stdout = Read-TextFileAuto -Path $job.OutFile
                $stderr = Read-TextFileAuto -Path $job.ErrFile
                $job.Output = ($stdout + "`n" + $stderr).TrimEnd()
                $running.Remove($job)
                $exitedAny = $true
                # 测试进程退出后回收该端口上的 mock 残留（测试崩溃时 mock 孙进程会遗留）
                if (Clear-ResidualMock -Port $job.Port) { $cleanedCount++ }
                # 端口冲突：换新端口重试一次
                if ($job.ExitCode -ne 0 -and -not $job.Retried -and $job.Output -match $script:portConflictPattern) {
                    $newPort = Get-FreePort -Base (19100 + ($job.Index - 1)) -Assigned $assignedPorts
                    if ($newPort -gt 0) {
                        $oldPort = $job.Port
                        [void]$assignedPorts.Remove($oldPort)
                        $assignedPorts[$newPort] = $true
                        $job.Port = $newPort
                        $job.Retried = $true
                        $job.ExitCode = $null
                        $job.Output = ''
                        $job.Seconds = 0.0
                        $pending.Enqueue($job)
                        $retriedCount++
                    }
                }
            }
        }
        if (-not $exitedAny -and $running.Count -gt 0) { Start-Sleep -Milliseconds 100 }
    }

    # ---- 按原始顺序分块打印 ----
    foreach ($job in ($jobs | Sort-Object Index)) {
        if ($job.Skip) {
            $skipped++
            Write-Output ("SKIP: {0}（文件不存在）" -f $job.Name)
            Write-Output ''
            continue
        }
        $secs = [math]::Round($job.Seconds, 1)
        $isFail = ($job.ExitCode -ne 0)
        $retryTag = if ($job.Retried) { ', retried' } else { '' }
        $failTag = if ($isFail) { ', FAIL' } else { '' }
        Write-Output ("=== [{0}/{1}] {2} (exit={3}, {4}s, port={5}{6}{7}) ===" -f `
            $job.Index, $total, $job.Name, $job.ExitCode, $secs, $job.Port, $retryTag, $failTag)
        if ($job.Output) { Write-Output $job.Output }
        Write-Output ''
        if ($isFail) { $failed++; [void]$failedNames.Add($job.Name) } else { $passed++ }
    }

    $executed = $passed + $failed
    # 前置 shared 漂移校验失败也计入失败汇总（附在失败名单最前）
    $allFailedNames = @()
    if ($sharedSyncFailed) { $allFailedNames += 'test-shared-sync' }
    $allFailedNames += $failedNames
    if ($failed -gt 0 -or $sharedSyncFailed) {
        Write-Output ("FAILED: {0}/{1} 通过（失败：{2}）" -f $passed, $executed, ($allFailedNames -join ', '))
        $exitCode = 1
    } elseif ($executed -eq 0) {
        # 全部 SKIP（或空选择）不算成功，避免假阳性
        Write-Output ("WARNING: 没有实际执行任何测试（跳过 {0} 个不存在的测试文件）" -f $skipped)
        $exitCode = 1
    } else {
        $msg = ("PASS: {0}/{1} 全部通过" -f $passed, $executed)
        if ($skipped -gt 0) { $msg += ("（跳过 {0} 个不存在的测试文件）" -f $skipped) }
        Write-Output $msg
        $exitCode = 0
    }
    if ($retriedCount -gt 0) {
        Write-Output ("NOTE: {0} 个测试因端口冲突自动换端口重试" -f $retriedCount)
    }
    if ($cleanedCount -gt 0) {
        Write-Output ("NOTE: 已回收 {0} 个测试遗留的 mock 进程" -f $cleanedCount)
    }
} finally {
    # 中断/异常时结束仍在跑的测试进程树（/T 覆盖测试内部拉起的 mock 孙进程）
    $hadRunning = $running.Count -gt 0
    foreach ($job in @($running)) {
        if (-not $job.Process) { continue }
        $procId = $job.Process.Id
        try { if (-not $job.Process.HasExited) { & taskkill.exe /PID $procId /T /F 2>$null | Out-Null } } catch { }
        # 兜底：taskkill 不可用时仍直接结束直接子进程
        try { if (-not $job.Process.HasExited) { $job.Process.Kill() } } catch { }
    }
    # 进程退出后句柄释放需要时间，稍等再删临时文件
    if ($hadRunning) { Start-Sleep -Milliseconds 300 }
    # 兜底：测试进程已退出但 mock 孙进程仍残留时，按已分配端口再回收一次
    foreach ($p in @($assignedPorts.Keys)) {
        [void](Clear-ResidualMock -Port ([int]$p))
    }
    Remove-Item Env:H3C_TEST_PORT -ErrorAction SilentlyContinue
    foreach ($f in $tempFiles) { Remove-Item -LiteralPath $f -ErrorAction SilentlyContinue }
}

exit $exitCode
