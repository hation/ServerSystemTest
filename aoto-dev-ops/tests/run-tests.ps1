# tests/run-tests.ps1
# 测试 runner：按文件名遍历 tests/test-*.ps1 逐个执行，汇总 PASS/FAIL，任一失败 exit 1。
[CmdletBinding()]
param()

$testRoot = Split-Path -Parent $PSCommandPath
$files = @(Get-ChildItem -LiteralPath $testRoot -Filter 'test-*.ps1' -File | Sort-Object Name)

if ($files.Count -eq 0) {
    Write-Output 'WARNING: 未找到任何 tests/test-*.ps1'
    exit 1
}

$passed = 0
$failed = 0
$failedNames = New-Object System.Collections.Generic.List[string]

# ---- 前置护栏：shared/ 漂移校验（物化生成物须与 canonical 一致；失败计入汇总） ----
$repoRoot = Split-Path -Parent (Split-Path -Parent $testRoot)
$sharedSyncScript = Join-Path $repoRoot 'build\Test-SharedSync.ps1'
Write-Output '=== test-shared-sync ==='
if (Test-Path -LiteralPath $sharedSyncScript -PathType Leaf) {
    $syncOut = & powershell -NoProfile -ExecutionPolicy Bypass -File $sharedSyncScript 2>&1 | Out-String
    $syncCode = $LASTEXITCODE
    if (-not [string]::IsNullOrWhiteSpace($syncOut)) { Write-Output $syncOut.TrimEnd() }
    if ($syncCode -eq 0) {
        $passed++
        Write-Output 'PASS'
    } else {
        $failed++
        [void]$failedNames.Add('test-shared-sync')
        Write-Output ("FAIL (exit={0})" -f $syncCode)
    }
} else {
    Write-Output ("WARNING: 未找到 {0}，跳过 shared 漂移校验" -f $sharedSyncScript)
}
Write-Output ''

foreach ($file in $files) {
    Write-Output ("=== {0} ===" -f $file.Name)
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $file.FullName 2>&1 | Out-String
    $code = $LASTEXITCODE
    if (-not [string]::IsNullOrWhiteSpace($out)) { Write-Output $out.TrimEnd() }
    if ($code -eq 0) {
        $passed++
        Write-Output 'PASS'
    } else {
        $failed++
        [void]$failedNames.Add($file.Name)
        Write-Output ("FAIL (exit={0})" -f $code)
    }
    Write-Output ''
}

$executed = $passed + $failed
if ($failed -gt 0) {
    Write-Output ("FAILED: {0}/{1} 通过（失败：{2}）" -f $passed, $executed, ($failedNames -join ', '))
    exit 1
}
Write-Output ("PASS: {0}/{1} 全部通过" -f $passed, $executed)
exit 0
