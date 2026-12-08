# tests/test-h3c-resolver-parity.ps1
# Task 6 静态回归：H3C 入口脚本业务代码改用统一资源解析（$script:RfRes），不再含硬编码路径。
# 并做一次 H3C Mock 只读冒烟：只读脚本仍能完成读取（证明资源解析结果可用）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-h3c-resolver-parity.ps1
#
# 断言：
#   1. 六个入口脚本的非注释业务代码不含 /redfish/v1/Systems/1、/redfish/v1/Managers/1、/redfish/v1/Chassis/1 字面量
#      （H3C-Redfish-Lib.ps1 不在扫描范围内）。
#   2. H3C Mock 下 H3C-CheckAll.ps1 与 H3C-Bios-Snapshot.ps1 -Action Snapshot 仍能完成只读操作（退出 0、无 PATCH/POST）。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:scriptsDir = Join-Path $script:rootDir 'scripts'
$script:manifestPath = Join-Path $script:scriptsDir 'bios-targets.json'
$MockBase = Get-TestMockBase

$script:entryScripts = @(
    'H3C-Apply-All.ps1',
    'H3C-CheckAll.ps1',
    'H3C-Step.ps1',
    'H3C-Step-Rev.ps1',
    'H3C-SetBmcDhcp.ps1',
    'H3C-Bios-Snapshot.ps1'
)
$script:hardcodedPatterns = @(
    '/redfish/v1/Systems/1',
    '/redfish/v1/Managers/1',
    '/redfish/v1/Chassis/1'
)

# ==== 1. 静态检查：业务代码（排除整行注释）不得含硬编码路径 ====
$violations = New-Object System.Collections.ArrayList
foreach ($name in $script:entryScripts) {
    $path = Join-Path $script:scriptsDir $name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        [void]$violations.Add(("{0}：文件不存在" -f $name))
        continue
    }
    $hits = Select-String -LiteralPath $path -Pattern $script:hardcodedPatterns -SimpleMatch
    foreach ($h in $hits) {
        if ($h.Line.TrimStart().StartsWith('#')) { continue }
        [void]$violations.Add(("{0}:{1}: {2}" -f $name, $h.LineNumber, $h.Line.Trim()))
    }
}
if ($violations.Count -gt 0) {
    Write-Output 'FAIL: 以下入口脚本业务代码仍含硬编码 Redfish 路径（应改用 $script:RfRes）：'
    foreach ($v in $violations) { Write-Output ("  {0}" -f $v) }
    exit 1
}

# ==== 2. H3C Mock 只读冒烟：只读脚本仍能完成读取 ====
function Invoke-EntryScript {
    param([string]$File, [string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $script:scriptsDir $File)) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Assert-NoWrite {
    param([string]$Msg)
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8 -ErrorAction SilentlyContinue)
    $writes = @($log | Where-Object { $_ -like 'PATCH *' -or $_ -like 'POST *' })
    if ($writes.Count -gt 0) {
        Write-Output ("FAIL: {0} 应只读，但日志含写操作：{1}" -f $Msg, ($writes -join ' | '))
        exit 1
    }
}

$tmpCheckCsv = Join-Path $env:TEMP ('parity-check-' + [guid]::NewGuid().ToString('N') + '.csv')
$tmpSnap = Join-Path $env:TEMP ('parity-snap-' + [guid]::NewGuid().ToString('N') + '.json')

try {
    # 2a. H3C-CheckAll.ps1（只读）
    Start-Mock -AuthMode Basic
    $r1 = Invoke-EntryScript 'H3C-CheckAll.ps1' @(
        '-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
        '-MemoryInterleave', 'Socket', '-ManifestPath', $script:manifestPath, '-OutCsv', $tmpCheckCsv
    )
    Assert-Equal $r1.ExitCode 0 -Msg ("H3C-CheckAll.ps1 只读运行应退出 0（输出：{0}）" -f $r1.Output)
    Assert-NoWrite 'H3C-CheckAll.ps1'

    # 2b. H3C-Bios-Snapshot.ps1 -Action Snapshot（只读）
    Start-Mock -AuthMode Basic
    $r2 = Invoke-EntryScript 'H3C-Bios-Snapshot.ps1' @(
        '-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
        '-Action', 'Snapshot', '-SnapshotPath', $tmpSnap
    )
    Assert-Equal $r2.ExitCode 0 -Msg ("H3C-Bios-Snapshot.ps1 Snapshot 应退出 0（输出：{0}）" -f $r2.Output)
    Assert-NoWrite 'H3C-Bios-Snapshot.ps1 -Action Snapshot'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $tmpCheckCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmpSnap -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-h3c-resolver-parity.ps1 全部通过'
