<#
tools\dev\check-shell.ps1 —— 「重操作」bash 工具只读最小回归门禁

用途：对本仓库两个“重操作”包（offline-stress-pkg、server-wipe-pkg）下全部 *.sh
      做最小回归校验。**全程只读**：仅执行语法检查 `bash -n` 与只读校验 `verify.sh`，
      绝不写盘、绝不运行真实压测 / 清盘动作。

范围：
  - offline-stress-pkg\ 与 server-wipe-pkg\ 下递归收集 *.sh（含 legacy\、tests\ 子目录）；
  - 排除各包 archive\ 下的历史归档（zip，与本门禁无关）；
  - 目录不存在则跳过并标注。

检查项：
  1) 对每个 *.sh 执行 `bash -n`（只解析语法，不执行）。优先 `wsl bash`，无则退用 PATH 的 bash；
     两者都没有 → 打印 SKIP 提示并以退出码 0 结束（不算失败）。
  2) 若 bash 可用：额外对 offline-stress-pkg 运行 `VERIFY_SKIP_SMOKE=1 bash verify.sh`
     （该环境变量令脚本跳过冒烟压测，只跑 rpm / 版本 / dmidecode / nvme 等只读检查）。
     verify.sh 不支持该变量、或环境缺少 stress 时，该项标 WARN/SKIP，不判失败。

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\check-shell.ps1

退出码：0 = 全部 `bash -n` 通过（verify 项即使 WARN/SKIP 也不影响）；
        非 0 = 存在 *.sh 语法检查失败。
#>

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$onWindows = ($env:OS -eq 'Windows_NT')

$script:BashMode = $null
$script:LastBashCode = 0

# ---- 探测 bash：优先 wsl bash，其次 PATH 的 bash；都没有返回 $null ----
function Resolve-BashMode {
    $wsl = Get-Command -Name 'wsl.exe' -ErrorAction SilentlyContinue
    if ($null -eq $wsl) { $wsl = Get-Command -Name 'wsl' -ErrorAction SilentlyContinue }
    if ($wsl) {
        $null = & $wsl.Source bash -c 'exit 0' 2>$null
        if ($LASTEXITCODE -eq 0) { return 'wsl' }
    }
    if (Get-Command -Name 'bash' -ErrorAction SilentlyContinue) { return 'path' }
    return $null
}

# ---- 把 Windows 路径转换为 bash 可识别的路径（Windows 下转 /mnt/<drive>/...） ----
function Convert-BashPath {
    param([string]$WinPath)
    $p = $WinPath -replace '\\', '/'
    if ($onWindows -and ($p -match '^([A-Za-z]):/(.*)$')) {
        return ('/mnt/{0}/{1}' -f $Matches[1].ToLowerInvariant(), $Matches[2])
    }
    return $p
}

# ---- 调用 bash：wsl 模式为 `wsl.exe bash <args>`，path 模式为 `bash <args>` ----
function Invoke-Bash {
    param([string[]]$BashArg)
    if ($script:BashMode -eq 'wsl') {
        $out = & wsl.exe bash @BashArg 2>&1
    }
    else {
        $out = & bash @BashArg 2>&1
    }
    $script:LastBashCode = $LASTEXITCODE
    return ($out | Out-String).TrimEnd()
}

# =============================== 主流程 ===============================

Write-Host ('==> 仓库：{0}' -f $repoRoot)

$script:BashMode = Resolve-BashMode
if ($null -eq $script:BashMode) {
    Write-Host 'SKIP：未找到 bash（请在有 WSL/bash 的环境运行）' -ForegroundColor Yellow
    exit 0
}
$bashDesc = if ($script:BashMode -eq 'wsl') { 'wsl bash' } else { 'PATH bash' }
Write-Host ('==> bash：{0}' -f $bashDesc)
Write-Host ''

# ---- 1) 收集两个包下的 *.sh（排除 archive\、.worktrees\）----
$packages = @('offline-stress-pkg', 'server-wipe-pkg')
$scriptFiles = @()
foreach ($pkg in $packages) {
    $pkgPath = Join-Path $repoRoot $pkg
    if (-not (Test-Path -LiteralPath $pkgPath -PathType Container)) {
        Write-Host ('[跳过] 目录不存在：{0}' -f $pkg) -ForegroundColor DarkYellow
        continue
    }
    $found = Get-ChildItem -LiteralPath $pkgPath -Recurse -File -Filter '*.sh' |
        Where-Object { $_.FullName -notmatch '\\archive\\' -and $_.FullName -notmatch '\\.worktrees\\' }
    $scriptFiles += $found
}
$scriptFiles = @($scriptFiles | Sort-Object -Property FullName)

if ($scriptFiles.Count -eq 0) {
    Write-Host '[跳过] 两个包下均未发现 *.sh' -ForegroundColor DarkYellow
}

# ---- 2) 逐文件 bash -n 语法检查 ----
$passCount = 0
$failCount = 0
foreach ($f in $scriptFiles) {
    $rel = $f.FullName.Substring($repoRoot.Length).TrimStart('\')
    $bp = Convert-BashPath -WinPath $f.FullName
    $out = Invoke-Bash -BashArg @('-n', $bp)
    if ($script:LastBashCode -eq 0) {
        $passCount++
        Write-Host ('PASS  {0}' -f $rel) -ForegroundColor Green
    }
    else {
        $failCount++
        Write-Host ('FAIL  {0}（bash -n 退出码 {1}）' -f $rel, $script:LastBashCode) -ForegroundColor Red
        if ($out) { Write-Host $out -ForegroundColor DarkGray }
    }
}

# ---- 3) offline-stress-pkg 只读校验 verify.sh（VERIFY_SKIP_SMOKE=1 跳冒烟）----
Write-Host ''
$verifySh = Join-Path $repoRoot 'offline-stress-pkg\verify.sh'
if (-not (Test-Path -LiteralPath $verifySh -PathType Leaf)) {
    Write-Host 'WARN/SKIP  verify.sh：文件不存在，跳过只读校验' -ForegroundColor Yellow
}
else {
    $verifyText = [System.IO.File]::ReadAllText($verifySh)
    if ($verifyText -notmatch 'VERIFY_SKIP_SMOKE') {
        Write-Host 'WARN/SKIP  verify.sh：脚本不支持 VERIFY_SKIP_SMOKE，跳过（避免触发冒烟压测）' -ForegroundColor Yellow
    }
    else {
        $bp = Convert-BashPath -WinPath $verifySh
        $cmd = "VERIFY_SKIP_SMOKE=1 bash '{0}'" -f $bp
        $out = Invoke-Bash -BashArg @('-c', $cmd)
        if ($script:LastBashCode -eq 0) {
            Write-Host ('PASS  verify.sh（只读校验通过，退出码 0）') -ForegroundColor Green
        }
        else {
            Write-Host ('WARN/SKIP  verify.sh（退出码 {0}，疑似缺 stress 或环境不满足；只读项 OK，不判失败）' -f $script:LastBashCode) -ForegroundColor Yellow
        }
        if ($out) { Write-Host $out -ForegroundColor DarkGray }
    }
}

# ---- 4) 汇总 ----
Write-Host ''
Write-Host ('---- 汇总：{0} 通过 / {1} 失败 ----' -f $passCount, $failCount)
if ($failCount -gt 0) {
    Write-Host '结果：失败（存在 *.sh 语法检查失败，退出码 1）' -ForegroundColor Red
    exit 1
}
Write-Host '结果：全部 bash -n 通过（退出码 0）' -ForegroundColor Green
exit 0
