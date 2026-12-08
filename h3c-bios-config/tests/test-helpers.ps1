# tests/test-helpers.ps1
# 轻量断言 helper：Assert-Equal <actual> <expected> [-Msg]
# 不等时输出错误并以非零退出码结束进程（测试脚本 dot-source 本文件）。

# runner 并行时显式设定控制台输出编码，避免子进程在无控制台/CP 非 65001 时写出 GBK 导致父进程解码乱码
if (-not [string]::IsNullOrWhiteSpace($env:H3C_TEST_PORT)) {
    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
}

# 测试隔离：默认把会话缓存写到临时文件，避免污染真实 %LOCALAPPDATA%
if ([string]::IsNullOrWhiteSpace($env:H3C_SESSION_CACHE)) {
    $env:H3C_SESSION_CACHE = Join-Path $env:TEMP ('h3c-test-sessions-' + [guid]::NewGuid().ToString('N') + '.json')
}

# 测试 mock 基址：runner 通过 H3C_TEST_PORT 为每个测试分配独立端口；直接单跑时回退 19080
function Get-TestMockBase {
    $port = 19080
    if (-not [string]::IsNullOrWhiteSpace($env:H3C_TEST_PORT)) { $port = [int]$env:H3C_TEST_PORT }
    return "http://127.0.0.1:$port"
}

function Assert-Equal {
    param(
        $Actual,
        $Expected,
        [string]$Msg = ''
    )
    $ok = $false
    if ($Actual -is [System.Array]) {
        $diff = @(Compare-Object -ReferenceObject $Actual -DifferenceObject $Expected)
        $ok = ($diff.Count -eq 0)
    } elseif ($null -eq $Actual -and $null -eq $Expected) {
        $ok = $true
    } else {
        $ok = ($Actual -eq $Expected)
    }
    if (-not $ok) {
        $prefix = if ($Msg) { "Assert-Equal 失败：$Msg" } else { 'Assert-Equal 失败' }
        Write-Output ("{0}`n  实际值:  {1}`n  期望值:  {2}" -f $prefix, ($Actual | Out-String).Trim(), ($Expected | Out-String).Trim())
        exit 1
    }
}
