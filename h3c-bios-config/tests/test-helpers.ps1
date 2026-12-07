# tests/test-helpers.ps1
# 轻量断言 helper：Assert-Equal <actual> <expected> [-Msg]
# 不等时输出错误并以非零退出码结束进程（测试脚本 dot-source 本文件）。

# 测试隔离：默认把会话缓存写到临时文件，避免污染真实 %LOCALAPPDATA%
if ([string]::IsNullOrWhiteSpace($env:H3C_SESSION_CACHE)) {
    $env:H3C_SESSION_CACHE = Join-Path $env:TEMP ('h3c-test-sessions-' + [guid]::NewGuid().ToString('N') + '.json')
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
