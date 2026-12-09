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
