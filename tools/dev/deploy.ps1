<#
tools\dev\deploy.ps1 —— 安全部署到运行目录（占用检测 + 备份 + robocopy 覆盖）

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target fru
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target config -Force
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target aoto -ZipPath .\aoto-dev-ops\dist\aoto-dev-ops-gui.zip
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target barcode -DryRun
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target restore -DryRun

参数：
  -Target   fru / config / aoto / barcode / restore / all（默认 all，逗号分隔）
            all = fru + config + aoto；barcode 与 restore 只在显式指定时部署
            （barcode 需先跑 barcode-scan\gui\pack-gui.ps1，restore 需先跑 server-restore\gui\pack-gui.ps1），
            避免缺包时把既有三件套的部署一起挡掉
  -ZipPath  可选；指定后只部署该 zip（要求只有一个 target），默认用各工具 dist\ 下的使用版 zip
  -Force    强杀正在运行的对应进程（含残留的常驻 Session worker）后再部署
  -DryRun   只做前置检查、占用检测与常驻 worker 探测，打印将要执行的动作后退出：
            恒退出码 0，绝不复制文件，也绝不强杀进程（-Force 同时给出时只打印「将会强杀」）

行为：
  1) 前置检查 zip 是否存在；2) 查进程，未给 -Force 则直接退出（不碰文件）；
  2b) 目标含 fru/config 时探测常驻 worker（命令行含 Session-Host.ps1 的 powershell.exe）：
      其 GUI 进程仍存活 → 属于第 2 步的「进程占用」，沿用原有报错路径（不重复打印）；
      GUI 已退出 → 视为残留，打印黄色提示；-Force 时一并强杀（强杀 GUI 后变孤儿的 worker 也在这一步收掉）；
      管道名解析不到原 GUI PID → 无法判断归属，只黄色提示并跳过强杀（-Force 下同样跳过），需手工确认。
  3) -Force 时 Stop-Process 并等待退出（最长 10 秒）；4) 备份现有 exe 为 <name>.exe.bak（只留一份）；
  5) 解压到临时目录后 robocopy /E 覆盖；6) 打印 VERSION、exe LastWriteTime、进程状态。

退出码：0 成功 / 1 前置检查失败 / 2 进程占用 / 3 强杀超时 / 4 复制失败或部署后校验失败。
  -DryRun 恒为 0；残留常驻 worker 本身不改变退出码（只提示「需重启 GUI 或清理」）。
#>
param(
    [string[]]$Target = @('all'),
    [string]$ZipPath = '',
    [switch]$Force,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

$tools = [ordered]@{
    fru    = [pscustomobject]@{
        Key      = 'fru'
        Process  = 'H3C-FRU-Gui'
        Exe      = 'H3C-FRU-Gui.exe'
        Dest     = 'C:\h3c-fru-gui'
        Zip      = 'h3c-bios-config\dist\h3c-fru-gui.zip'
        Version  = 'h3c-bios-config\gui\VERSION'
    }
    config = [pscustomobject]@{
        Key      = 'config'
        Process  = 'H3C-Config-Gui'
        Exe      = 'H3C-Config-Gui.exe'
        Dest     = 'C:\h3c-config-gui'
        Zip      = 'h3c-bios-config\dist\h3c-config-gui.zip'
        Version  = 'h3c-bios-config\gui\VERSION'
    }
    aoto   = [pscustomobject]@{
        Key      = 'aoto'
        Process  = 'Aoto-DevOps-Gui'
        Exe      = 'Aoto-DevOps-Gui.exe'
        Dest     = 'C:\aoto-dev-ops-gui'
        Zip      = 'aoto-dev-ops\dist\aoto-dev-ops-gui.zip'
        Version  = 'aoto-dev-ops\VERSION'
    }
    barcode = [pscustomobject]@{
        Key      = 'barcode'
        Process  = 'Barcode-Scan-Gui'
        Exe      = 'Barcode-Scan-Gui.exe'
        Dest     = 'C:\barcode-scan-gui'
        Zip      = 'barcode-scan\dist\barcode-scan-gui.zip'
        Version  = 'barcode-scan\VERSION'
    }
    restore = [pscustomobject]@{
        Key      = 'restore'
        Process  = 'Server-Restore'
        Exe      = 'Server-Restore.exe'
        Dest     = 'C:\server-restore'
        Zip      = 'server-restore\dist\server-restore-gui.zip'
        Version  = 'server-restore\VERSION'
    }
}

function Resolve-Targets {
    param([string[]]$Raw)
    $valid = @('fru', 'config', 'aoto', 'barcode', 'restore', 'all')
    $list = @()
    foreach ($item in $Raw) {
        foreach ($part in ($item -split ',')) {
            $p = $part.Trim().ToLowerInvariant()
            if (-not $p) { continue }
            if ($valid -notcontains $p) {
                Write-Host ("未知 -Target：{0}（可选 fru/config/aoto/barcode/restore/all）" -f $part) -ForegroundColor Red
                exit 1
            }
            if ($p -eq 'all') { $list += @('fru', 'config', 'aoto') } else { $list += $p }
        }
    }
    $uniq = @($list | Select-Object -Unique)
    if ($uniq.Count -eq 0) { $uniq = @('fru', 'config', 'aoto') }
    return $uniq
}

function Get-Running {
    param([string]$ProcessName)
    return @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)
}

function Test-ProcessAlive {
    param([int]$ProcId)
    if ($ProcId -le 0) { return $false }
    $proc = Get-Process -Id $ProcId -ErrorAction SilentlyContinue
    return ($null -ne $proc)
}

# 常驻 Session worker 探测：GUI 的 ps1 执行器是一个长期存活的 powershell.exe
# （命令行形如 powershell.exe -File <安装目录>\scripts\Session-Host.ps1 -SessionPipe server-tools-ps-<guiPid>-<guid>）。
# GUI 正常退出会自己杀掉它；GUI 被强杀/崩溃时它会残留，继续持有旧脚本——这正是「部署后行为没变」的常见原因。
# 注意：这里只读 Win32_Process，不做任何修改；取不到命令行时退化为「未发现」，不阻断部署。
function Get-SessionWorkers {
    try {
        $procs = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop)
    }
    catch {
        Write-Host ("无法查询 powershell.exe 命令行（{0}），本次跳过常驻 worker 探测。" -f $_.Exception.Message) -ForegroundColor DarkGray
        return @()
    }

    $workers = @()
    foreach ($p in $procs) {
        $cmd = $p.CommandLine
        if (-not $cmd) { continue }
        if ($cmd.IndexOf('Session-Host.ps1', [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }

        # 管道名里的 PID 段就是启动该 worker 的 GUI PID；抓不到就留空（按「无主 worker」处理）
        $pipeName = $null
        $guiPid = $null
        $match = [regex]::Match($cmd, 'server-tools-ps-(\d+)-[0-9a-fA-F]+')
        if ($match.Success) {
            $pipeName = $match.Value
            $guiPid = [int]$match.Groups[1].Value
        }

        $workers += [pscustomobject]@{
            ProcessId = [int]$p.ProcessId
            PipeName  = $pipeName
            GuiPid    = $guiPid
        }
    }
    return $workers
}

function Format-PipeName {
    param([string]$PipeName)
    if ($PipeName) { return $PipeName }
    return '(未知)'
}

$targets = Resolve-Targets -Raw $Target

if ($ZipPath -and $targets.Count -gt 1) {
    Write-Host '-ZipPath 只能配合单个 -Target 使用。' -ForegroundColor Red
    exit 1
}

# ---- 1. 前置检查：zip 均存在（不做任何写操作）----
$zipMap = @{}
$precheckOk = $true
foreach ($t in $targets) {
    $cfg = $tools[$t]
    $zip = if ($ZipPath) { $ZipPath } else { Join-Path $repoRoot $cfg.Zip }
    if (-not (Test-Path -LiteralPath $zip -PathType Leaf)) {
        if ($DryRun) {
            # -DryRun 不因缺包中断：它的用途就是在不部署的前提下验证检查逻辑
            Write-Host ("[DryRun] 缺少 zip：{0}（真正部署时会以退出码 1 结束）" -f $zip) -ForegroundColor Yellow
            $precheckOk = $false
        }
        else {
            Write-Host ("缺少 zip：{0}（先运行对应的 pack 脚本）" -f $zip) -ForegroundColor Red
            exit 1
        }
    }
    $zipMap[$t] = $zip
}

# ---- 2. 进程检查：全部 target 先查，任何一个在跑就直接退出，不动文件 ----
$busy = @()
foreach ($t in $targets) {
    $procs = Get-Running -ProcessName $tools[$t].Process
    if ($procs.Count -gt 0) { $busy += [pscustomobject]@{ Target = $t; Procs = $procs } }
}

# ---- 2b. 常驻 Session worker 探测：GUI 已退出但 worker 还在 → 部署后旧脚本仍会被它使用 ----
$biosTargets = @($targets | Where-Object { $_ -eq 'fru' -or $_ -eq 'config' })
$guiHeldWorkers = @()   # GUI 还活着：占用检查已覆盖，这里不重复打印
$residualWorkers = @()  # GUI 已退出：残留
if ($biosTargets.Count -gt 0) {
    foreach ($w in @(Get-SessionWorkers)) {
        if ($w.GuiPid -and (Test-ProcessAlive -ProcId $w.GuiPid)) {
            $guiHeldWorkers += $w
        }
        else {
            $residualWorkers += $w
        }
    }
}

foreach ($w in $residualWorkers) {
    $guiText = if ($w.GuiPid) { "原 GUI PID=$($w.GuiPid) 已退出" } else { '未能识别所属 GUI' }
    Write-Host ("发现残留常驻 worker PID={0}（管道 {1}，{2}）：部署后旧脚本仍会被该常驻 worker 使用，需重启 GUI 或清理。" -f `
        $w.ProcessId, (Format-PipeName -PipeName $w.PipeName), $guiText) -ForegroundColor Yellow
}
if ($residualWorkers.Count -gt 0 -and -not $Force -and -not $DryRun) {
    Write-Host '提示：残留常驻 worker 不影响本次部署流程（退出码仍按占用/复制结果判定），但请重开 GUI 后再验证。' -ForegroundColor Yellow
}

if ($busy.Count -gt 0 -and -not $Force -and -not $DryRun) {
    foreach ($b in $busy) {
        $pids = ($b.Procs | ForEach-Object { $_.Id }) -join ', '
        Write-Host ("进程 {0} 正在运行 PID={1}，请先关闭或加 -Force" -f $tools[$b.Target].Process, $pids) -ForegroundColor Yellow
    }
    Write-Host '未改动任何文件（退出码 2）。' -ForegroundColor Yellow
    exit 2
}

# ---- 3. -Force：强杀并等待退出（最长 10 秒）----
# -DryRun 下只打印「将会强杀」，绝不动进程
if ($Force) {
    foreach ($t in $targets) {
        $name = $tools[$t].Process
        $procs = Get-Running -ProcessName $name
        if ($procs.Count -eq 0) { continue }
        if ($DryRun) {
            Write-Host ("[DryRun] 将强杀 {0}（PID={1}）" -f $name, (($procs | ForEach-Object { $_.Id }) -join ', ')) -ForegroundColor Yellow
            continue
        }
        Write-Host ("==> 强杀 {0}（PID={1}）..." -f $name, (($procs | ForEach-Object { $_.Id }) -join ', ')) -ForegroundColor Yellow
        foreach ($p in $procs) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        $deadline = (Get-Date).AddSeconds(10)
        while ((Get-Date) -lt $deadline) {
            if ((Get-Running -ProcessName $name).Count -eq 0) { break }
            Start-Sleep -Milliseconds 200
        }
        if ((Get-Running -ProcessName $name).Count -gt 0) {
            Write-Host ("进程 {0} 强杀后 10 秒内仍未退出（退出码 3）。" -f $name) -ForegroundColor Red
            exit 3
        }
    }

    # 强杀 GUI 后它来不及 Dispose，worker 会立刻变成孤儿并继续锁着旧脚本 → 覆盖前必须一并收掉。
    # 只处理「GUI 已不在」的 worker：仍被别的存活 GUI 持有的（例如部署 fru 时开着的 config GUI）一律跳过。
    foreach ($w in (@($guiHeldWorkers) + @($residualWorkers))) {
        # 解析不到原 GUI PID 时无法判断这个 worker 归谁：宁可漏杀也不能误杀（可能是别的 checkout 手工起的 worker）
        if (-not $w.GuiPid) {
            Write-Host ("无法从管道名解析原 GUI PID（worker PID={0}，管道 {1}），为避免误杀需手工确认，本次跳过强杀。" -f `
                $w.ProcessId, (Format-PipeName -PipeName $w.PipeName)) -ForegroundColor Yellow
            continue
        }
        if (Test-ProcessAlive -ProcId $w.GuiPid) { continue }
        if (-not (Test-ProcessAlive -ProcId $w.ProcessId)) { continue }
        if ($DryRun) {
            Write-Host ("[DryRun] 将强杀残留常驻 worker PID={0}（管道 {1}）" -f $w.ProcessId, (Format-PipeName -PipeName $w.PipeName)) -ForegroundColor Yellow
            continue
        }
        Write-Host ("==> 强杀残留常驻 worker PID={0}（管道 {1}）..." -f $w.ProcessId, (Format-PipeName -PipeName $w.PipeName)) -ForegroundColor Yellow
        # 失败容忍：worker 可能刚好自己退出，杀不掉不影响后续覆盖
        Stop-Process -Id $w.ProcessId -Force -ErrorAction SilentlyContinue
    }
}

# ---- 3b. -DryRun：打印将要执行的动作后退出（不复制任何文件）----
if ($DryRun) {
    foreach ($t in $targets) {
        $cfg = $tools[$t]
        $procs = Get-Running -ProcessName $cfg.Process
        if ($procs.Count -eq 0) {
            Write-Host ("[DryRun] 占用检测：{0} 未运行" -f $cfg.Process) -ForegroundColor DarkGray
        }
        else {
            $action = if ($Force) { '将被强杀' } else { '真正部署时会以退出码 2 结束' }
            Write-Host ("[DryRun] 占用检测：{0} 正在运行 PID={1}（{2}）" -f $cfg.Process, (($procs | ForEach-Object { $_.Id }) -join ', '), $action) -ForegroundColor DarkGray
        }
    }
    if ($biosTargets.Count -eq 0) {
        Write-Host '[DryRun] 目标不含 fru/config，跳过常驻 worker 探测。' -ForegroundColor DarkGray
    }
    elseif ($guiHeldWorkers.Count -eq 0 -and $residualWorkers.Count -eq 0) {
        Write-Host '[DryRun] 未发现常驻 Session worker（命令行含 Session-Host.ps1 的 powershell.exe）。' -ForegroundColor DarkGray
    }
    else {
        # -DryRun -Force 时上面这段并不会真的杀 GUI，所以这里要说明：真实部署是「先强杀 GUI，GUI 一死它的 worker
        # 立刻成孤儿，紧接着在 3. 段被一并收掉」。只影响打印文案，不改 kill 逻辑与退出码。
        $forceNote = if ($Force) { '（真实部署会先强杀 GUI 再收 worker）' } else { '' }
        foreach ($w in $guiHeldWorkers) {
            Write-Host ("[DryRun] 常驻 worker PID={0}（管道 {1}）：归属 GUI PID={2} 仍存活，不做处理{3}。" -f `
                $w.ProcessId, (Format-PipeName -PipeName $w.PipeName), $w.GuiPid, $forceNote) -ForegroundColor DarkGray
        }
    }

    foreach ($t in $targets) {
        $cfg = $tools[$t]
        Write-Host ("[DryRun] 将部署 {0}：{1} -> {2}" -f $t, $zipMap[$t], $cfg.Dest) -ForegroundColor Cyan
        Write-Host ("[DryRun] 将备份：{0}\{1} -> {1}.bak，然后解压 + robocopy /E 覆盖" -f $cfg.Dest, $cfg.Exe) -ForegroundColor Cyan
    }
    Write-Host ("[DryRun] 前置检查：{0}；未复制任何文件、未强杀任何进程，退出码 0。" -f `
        $(if ($precheckOk) { '全部通过' } else { '有缺失 zip（真正部署会退出码 1）' })) -ForegroundColor Cyan
    exit 0
}

# ---- 4~6. 逐 target 部署 ----
$exitCode = 0
foreach ($t in $targets) {
    $cfg = $tools[$t]
    $zip = $zipMap[$t]
    Write-Host ("==> 部署 {0}：{1} -> {2}" -f $t, $zip, $cfg.Dest)

    $stage = Join-Path $env:TEMP ('deploy-' + $t + '-' + [guid]::NewGuid().ToString('N'))
    $copyFailed = $false
    $robocopyTail = ''
    try {
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $stage)

        # zip 内可能有一层同名子目录（h3c-fru-gui\ / h3c-config-gui\），aoto 包则是根级文件，两种都要兼容
        $srcRoot = $stage
        $topEntries = @(Get-ChildItem -LiteralPath $stage -Force)
        if ($topEntries.Count -eq 1 -and $topEntries[0].PSIsContainer) { $srcRoot = $topEntries[0].FullName }
        Write-Host ("    解压内容根：{0}" -f $srcRoot)

        if (-not (Test-Path -LiteralPath $cfg.Dest -PathType Container)) {
            New-Item -ItemType Directory -Force -Path $cfg.Dest | Out-Null
            Write-Host ("    已创建运行目录：{0}" -f $cfg.Dest)
        }

        # 备份：只保留一份 <name>.exe.bak
        $destExe = Join-Path $cfg.Dest $cfg.Exe
        if (Test-Path -LiteralPath $destExe -PathType Leaf) {
            $bak = $destExe + '.bak'
            if (Test-Path -LiteralPath $bak -PathType Leaf) { Remove-Item -LiteralPath $bak -Force }
            Copy-Item -LiteralPath $destExe -Destination $bak -Force
            Write-Host ("    已备份旧 exe：{0}" -f $bak)
        }
        else {
            Write-Host '    运行目录内无旧 exe（首次部署，跳过备份）'
        }

        # robocopy /E 覆盖（/R:1 /W:1 避免占用时长时间重试）
        $robocopyOut = & robocopy $srcRoot $cfg.Dest /E /NFL /NDL /NJH /NJS /NP /R:1 /W:1 2>&1 | Out-String
        $rc = $LASTEXITCODE
        if ($rc -ge 8) {
            $copyFailed = $true
            $robocopyTail = ($robocopyOut -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 8) -join "`n"
        }
        else {
            Write-Host ("    robocopy 完成（退出码 {0}，≤3 视为成功）" -f $rc)
        }
    }
    catch {
        $copyFailed = $true
        $robocopyTail = $_.Exception.Message
    }
    finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }

    if ($copyFailed) {
        Write-Host ("复制失败：{0} -> {1}（退出码 4）" -f $zip, $cfg.Dest) -ForegroundColor Red
        if ($robocopyTail) { Write-Host $robocopyTail -ForegroundColor DarkGray }
        Write-Host '提示：可能是目标 exe 仍被占用（关闭进程后重试，或用 -Force）。' -ForegroundColor Yellow
        $exitCode = 4
        continue
    }

    # ---- 6. 部署后校验 ----
    $destExe = Join-Path $cfg.Dest $cfg.Exe
    if (-not (Test-Path -LiteralPath $destExe -PathType Leaf)) {
        Write-Host ("部署后校验失败：缺少 {0}（退出码 4）" -f $destExe) -ForegroundColor Red
        $exitCode = 4
        continue
    }

    $destVersionFile = Join-Path $cfg.Dest 'VERSION'
    $destVersion = if (Test-Path -LiteralPath $destVersionFile -PathType Leaf) {
        (Get-Content -LiteralPath $destVersionFile -Raw).Trim()
    }
    else { '(缺少 VERSION)' }

    $repoVersion = ''
    $repoVersionFile = Join-Path $repoRoot $cfg.Version
    if (Test-Path -LiteralPath $repoVersionFile -PathType Leaf) {
        $repoVersion = (Get-Content -LiteralPath $repoVersionFile -Raw).Trim()
    }

    $exeTime = (Get-Item -LiteralPath $destExe).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
    $running = Get-Running -ProcessName $cfg.Process
    $procState = if ($running.Count -eq 0) { '已关闭' } else { '仍在运行 PID=' + (($running | ForEach-Object { $_.Id }) -join ', ') }

    Write-Host ("==> {0} 部署完成" -f $t) -ForegroundColor Green
    Write-Host ("    VERSION：{0}（仓库 VERSION：{1}）" -f $destVersion, $(if ($repoVersion) { $repoVersion } else { '未知' }))
    Write-Host ("    exe 时间：{0}" -f $exeTime)
    Write-Host ("    进程状态：{0}" -f $procState)
    Write-Host ("    目录：{0}" -f $cfg.Dest)
    Write-Host ''
}

if ($exitCode -ne 0) {
    Write-Host ("部署失败（退出码 {0}）" -f $exitCode) -ForegroundColor Red
    exit $exitCode
}
Write-Host '部署完成（退出码 0）' -ForegroundColor Green
exit 0
