# tests/run-all.ps1
# 全量回归 runner：顺序运行全部 tests/test-*.ps1（Task 9）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1
#
# 每个测试以独立子进程运行（powershell.exe -File），互不污染函数/变量/环境变量；
# Mock 服务器端口 19080 在子进程退出后即释放，顺序串行执行无端口冲突。
# 任一测试失败：输出该测试的退出码与输出详情，以非零退出码结束；
# 测试文件不存在（精简部署/克隆缺少可选特性测试）：输出 SKIP 后继续，不计入失败；
# 全部通过：输出汇总 N/N PASS。

$ErrorActionPreference = 'Stop'

$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

# 固定顺序（与任务划分一致）
$script:testFiles = @(
    'test-http-layer.ps1',
    'test-session-cache.ps1',
    'test-connect-cache.ps1',
    'test-discover.ps1',
    'test-discover-script.ps1',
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
    'test-fru.ps1',
    'test-fru-contract.ps1',
    'test-fru-ipmi.ps1'
)

$script:passed = 0
$script:failed = 0
$script:skipped = 0

foreach ($name in $script:testFiles) {
    $path = Join-Path $script:testRoot $name
    # 精简部署/克隆可能缺少某些测试文件：输出 SKIP 后继续，不当作失败
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        $script:skipped++
        Write-Output ("SKIP: {0}（文件不存在）" -f $name)
        Write-Output ''
        continue
    }
    Write-Output ("=== 运行 {0} ===" -f $name)
    $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $path | Out-String)
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        $script:passed++
        Write-Output $out.Trim()
        Write-Output ("OK: {0} (exit 0)" -f $name)
    } else {
        $script:failed++
        Write-Output ('--- 失败详情：{0} (exit {1}) ---' -f $name, $code)
        Write-Output $out.Trim()
        Write-Output ('--- 结束：{0} ---' -f $name)
        break
    }
    Write-Output ''
}

$total = @($script:testFiles).Count - $script:skipped
if ($script:failed -gt 0) {
    Write-Output ("FAILED: {0}/{1} 通过（首个失败：退出码非零）" -f $script:passed, $total)
    exit 1
} else {
    $summary = ("PASS: {0}/{1} 全部通过" -f $script:passed, $total)
    if ($script:skipped -gt 0) { $summary += ("（跳过 {0} 个不存在的测试文件）" -f $script:skipped) }
    Write-Output $summary
    exit 0
}
