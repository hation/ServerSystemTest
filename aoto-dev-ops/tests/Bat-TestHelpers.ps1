# tests/Bat-TestHelpers.ps1
# 轻量断言 helper：Assert-Equal <actual> <expected> [-Msg] / Assert-True <condition> [-Msg]
# 断言失败时输出错误并以非零退出码结束进程（测试脚本 dot-source 本文件）。

function Assert-True {
    param(
        $Condition,
        [string]$Msg = ''
    )
    if (-not $Condition) {
        $prefix = if ($Msg) { "Assert-True 失败：$Msg" } else { 'Assert-True 失败' }
        Write-Output $prefix
        exit 1
    }
}

function Assert-Equal {
    param(
        $Actual,
        $Expected,
        [string]$Msg = ''
    )
    $ok = $false
    if ($null -eq $Actual -and $null -eq $Expected) {
        $ok = $true
    } elseif ($Actual -is [System.Array] -and $Expected -is [System.Array]) {
        $ok = (@(Compare-Object -ReferenceObject $Actual -DifferenceObject $Expected).Count -eq 0)
    } else {
        $ok = ($Actual -eq $Expected)
    }
    if (-not $ok) {
        $prefix = if ($Msg) { "Assert-Equal 失败：$Msg" } else { 'Assert-Equal 失败' }
        Write-Output ("{0}`n  实际值:  {1}`n  期望值:  {2}" -f $prefix, ($Actual | Out-String).Trim(), ($Expected | Out-String).Trim())
        exit 1
    }
}
