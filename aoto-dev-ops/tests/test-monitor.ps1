# tests/test-monitor.ps1
# 启动、安装监控状态机与 JSONL 台账（Bat-Monitor.ps1）契约测试。
# Redfish 调用均用本文件内的桩覆盖，不连接真实 BMC、不修改 Mock 服务。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-monitor.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"
. "$PSScriptRoot/../scripts/Bat-Monitor.ps1"

# 断言指定脚本块抛错；可选用 -Pattern 校验错误信息。
function Test-Throws {
    param(
        [scriptblock]$Action,
        [string]$Pattern = ''
    )
    try {
        & $Action | Out-Null
        return $false
    } catch {
        if ([string]::IsNullOrEmpty($Pattern)) { return $true }
        return ($_.Exception.Message -match $Pattern)
    }
}

# 桩：记录 Patch/Post 调用；Get 交给 handler。
$script:PatchCalls = New-Object System.Collections.Generic.List[object]
$script:PostCalls = New-Object System.Collections.Generic.List[object]
$script:PatchHandler = { param([string]$Path, [string]$Json) }
$script:PostHandler = { param([string]$Path, [string]$Json) }
$script:GetHandler = { param([string]$Path) $null }
$script:LastGetPath = ''

function Patch-Rf {
    param([string]$Path, [string]$Json)
    $script:PatchCalls.Add([pscustomobject]@{ Path = $Path; Json = $Json })
    & $script:PatchHandler $Path $Json
}

function Post-Rf {
    param([string]$Path, [string]$Json = '')
    $script:PostCalls.Add([pscustomobject]@{ Path = $Path; Json = $Json })
    & $script:PostHandler $Path $Json
}

function Get-Rf {
    param([string]$Path)
    $script:LastGetPath = $Path
    return (& $script:GetHandler $Path)
}

# ===== 1) Wait-BatInstallComplete：计划给定用例（修正 $i++ 子作用域不回写，改用 $script:i）=====
$script:seq = @(
    [pscustomobject]@{ PowerState = 'On';  BootProgressLastState = 'OSRunning'; BootOverrideEnabled = 'Disabled' },
    [pscustomobject]@{ PowerState = 'Off'; BootProgressLastState = 'OSRunning'; BootOverrideEnabled = 'Disabled' },
    [pscustomobject]@{ PowerState = 'On';  BootProgressLastState = 'OSRunning'; BootOverrideEnabled = 'Disabled' }
)
$script:i = 0
$r = Wait-BatInstallComplete -TimeoutSec 10 -Probe { $script:seq[[Math]::Min($script:i++, $script:seq.Count - 1)] } -Sleep { Start-Sleep -Milliseconds 1 }
Assert-True $r.Ok '出现 Off→On 且 BootOverride 回落、BootProgress 进入 OS 阶段应判定成功'
Assert-Equal 'OK' $r.Reason '成功时应给出 OK'
Assert-True ($null -ne $r.Evidence) '成功时应带最后一帧证据'
Assert-Equal 'On' $r.Evidence.PowerState '证据应含 PowerState'

$script:seq2 = @([pscustomobject]@{ PowerState = 'On'; BootProgressLastState = 'CDBoot'; BootOverrideEnabled = 'Disabled' })
$script:i = 0
$r2 = Wait-BatInstallComplete -TimeoutSec 3 -Probe { $script:seq2[[Math]::Min($script:i++, 0)] } -Sleep { Start-Sleep -Milliseconds 1 }
Assert-True (-not $r2.Ok) '仅 BootOverride 回落不能判完成'
Assert-Equal 'TIMEOUT' $r2.Reason '超时应给出原因'

# ===== 2) Wait-BatInstallComplete 补充 =====
# 2a) 出现过 Off，但最终仍停在 CDBoot：超时失败（验证 Off 状态是累计的）
$script:seq3 = @(
    [pscustomobject]@{ PowerState = 'Off'; BootProgressLastState = 'CDBoot'; BootOverrideEnabled = 'Enabled' },
    [pscustomobject]@{ PowerState = 'On';  BootProgressLastState = 'CDBoot'; BootOverrideEnabled = 'Disabled' }
)
$script:i = 0
$r3 = Wait-BatInstallComplete -TimeoutSec 2 -Probe { $script:seq3[[Math]::Min($script:i++, 1)] } -Sleep { Start-Sleep -Milliseconds 1 }
Assert-True (-not $r3.Ok) '出现过 Off 但最终仍在 CDBoot 不能判完成'
Assert-Equal 'TIMEOUT' $r3.Reason '停留在 CDBoot 应超时'

# 2b) Probe 前两次抛错（BMC 瞬断）后成功完成：应容忍异常并最终判定成功
$script:flaky = 0
$flakyProbe = {
    $script:flaky++
    if ($script:flaky -le 2) { throw '模拟 BMC 瞬断' }
    if ($script:flaky -eq 3) {
        return [pscustomobject]@{ PowerState = 'Off'; BootProgressLastState = 'CDBoot'; BootOverrideEnabled = 'Enabled' }
    }
    return [pscustomobject]@{ PowerState = 'On'; BootProgressLastState = 'OSBootComplete'; BootOverrideEnabled = 'Disabled' }
}
$r4 = Wait-BatInstallComplete -TimeoutSec 10 -Probe $flakyProbe -Sleep { Start-Sleep -Milliseconds 1 }
Assert-True $r4.Ok 'Probe 瞬断后应继续轮询并完成'
Assert-Equal 'OK' $r4.Reason '瞬断恢复后应给出 OK'
Assert-Equal 'OSBootComplete' $r4.Evidence.BootProgressLastState '证据应保留最后成功帧'

# ===== 3) Start-BatInstall =====
# 3a) UEFI：PATCH 一次性 Cd/UEFI，随后 POST ForceRestart
$script:PatchCalls.Clear()
$script:PostCalls.Clear()
$script:PatchHandler = { param([string]$Path, [string]$Json) }
$script:PostHandler = { param([string]$Path, [string]$Json) }
Start-BatInstall -BootMode 'UEFI'
Assert-Equal 1 $script:PatchCalls.Count 'UEFI 应只发一次 PATCH'
Assert-Equal '/redfish/v1/Systems/1' $script:PatchCalls[0].Path 'PATCH 路径应为 Systems/1'
Assert-True ($script:PatchCalls[0].Json -match '"BootSourceOverrideEnabled":"Once"') 'PATCH 应设置 Once'
Assert-True ($script:PatchCalls[0].Json -match '"BootSourceOverrideTarget":"Cd"') 'PATCH 目标应为 Cd'
Assert-True ($script:PatchCalls[0].Json -match '"BootSourceOverrideMode":"UEFI"') 'PATCH 模式应为 UEFI'
Assert-Equal 1 $script:PostCalls.Count '应发一次 Reset POST'
Assert-Equal '/redfish/v1/Systems/1/Actions/ComputerSystem.Reset' $script:PostCalls[0].Path 'Reset 路径正确'
Assert-True ($script:PostCalls[0].Json -match '"ResetType":"ForceRestart"') 'ResetType 应为 ForceRestart'

# 3b) Legacy（大小写不敏感）
$script:PatchCalls.Clear()
$script:PostCalls.Clear()
Start-BatInstall -BootMode 'legacy'
Assert-True ($script:PatchCalls[0].Json -match '"BootSourceOverrideMode":"Legacy"') 'Legacy 应写入 Legacy 模式'

# 3c) 非法 BootMode：抛错且零 PATCH/POST
$script:PatchCalls.Clear()
$script:PostCalls.Clear()
Assert-True (Test-Throws { Start-BatInstall -BootMode 'BIOS' }) '非法 BootMode 应抛错'
Assert-Equal 0 $script:PatchCalls.Count '非法模式不得发送 PATCH'
Assert-Equal 0 $script:PostCalls.Count '非法模式不得发送 POST'

# 3d) PATCH 抛错：不得发送 Reset，错误信息说明引导设置阶段
$script:PatchCalls.Clear()
$script:PostCalls.Clear()
$script:PatchHandler = { param([string]$Path, [string]$Json) throw '模拟 PATCH 失败' }
$patchError = ''
try {
    Start-BatInstall -BootMode 'UEFI'
} catch {
    $patchError = $_.Exception.Message
}
Assert-True (-not [string]::IsNullOrEmpty($patchError)) 'PATCH 失败应抛错'
Assert-True ($patchError -match '引导') '错误信息应说明引导设置阶段'
Assert-Equal 0 $script:PostCalls.Count 'PATCH 失败时不得发送重启'
$script:PatchHandler = { param([string]$Path, [string]$Json) }

# ===== 4) Get-BatInstallEvidence =====
$script:GetHandler = {
    param([string]$Path)
    return [pscustomobject]@{
        PowerState   = 'On'
        BootProgress = [pscustomobject]@{ LastState = 'OSRunning' }
        Boot         = [pscustomobject]@{ BootSourceOverrideEnabled = 'Disabled' }
    }
}
$ev = Get-BatInstallEvidence
Assert-Equal '/redfish/v1/Systems/1' $script:LastGetPath '应读取 Systems/1'
Assert-Equal 'On' $ev.PowerState 'PowerState 应取自顶层'
Assert-Equal 'OSRunning' $ev.BootProgress 'BootProgress 应取 LastState'
Assert-Equal 'Disabled' $ev.BootOverrideEnabled 'BootOverrideEnabled 应取自 Boot'
Assert-Equal 'OSRunning' $ev.BootProgressLastState 'BootProgressLastState 应取自 BootProgress.LastState'

$script:GetHandler = { param([string]$Path) [pscustomobject]@{ Id = '1' } }
$evEmpty = Get-BatInstallEvidence
Assert-Equal '' $evEmpty.PowerState '缺字段时 PowerState 为空'
Assert-Equal '' $evEmpty.BootProgress '缺字段时 BootProgress 为空'
Assert-Equal '' $evEmpty.BootOverrideEnabled '缺字段时 BootOverrideEnabled 为空'
Assert-Equal '' $evEmpty.BootProgressLastState '缺字段时 BootProgressLastState 为空'

# ===== 5) 台账 Add-BatJournal / Read-BatJournal =====
$journalDir = Join-Path $env:TEMP ('bat-journal-' + [guid]::NewGuid().ToString('N'))
try {
    Add-BatJournal -PlanDir $journalDir -Record ([pscustomobject]@{ Host = '10.0.0.1'; State = 'BOOTING'; Seq = 1 })
    Add-BatJournal -PlanDir $journalDir -Record ([pscustomobject]@{ Host = '10.0.0.2'; State = 'DONE_UNVERIFIED'; Seq = 2 })
    $items = Read-BatJournal -PlanDir $journalDir
    Assert-Equal 2 @($items).Count '应读回两条记录'
    Assert-Equal '10.0.0.1' $items[0].Host '第一条 Host 一致'
    Assert-Equal 'DONE_UNVERIFIED' $items[1].State '第二条 State 一致'
    Assert-Equal 2 $items[1].Seq '第二条 Seq 一致'

    # 手工追加坏行：应跳过且仍读回两条
    $journalFile = Join-Path $journalDir 'journal.jsonl'
    [System.IO.File]::AppendAllText($journalFile, "这不是 JSON`n", (New-Object System.Text.UTF8Encoding($false)))
    $badItems = Read-BatJournal -PlanDir $journalDir
    Assert-Equal 2 @($badItems).Count '坏行应被跳过'

    # 文件不存在：返回空数组而不是 null
    $noJournalDir = Join-Path $env:TEMP ('bat-journal-empty-' + [guid]::NewGuid().ToString('N'))
    $emptyItems = Read-BatJournal -PlanDir $noJournalDir
    Assert-True ($null -ne $emptyItems) '文件不存在应返回空数组而不是 null'
    Assert-True ($emptyItems -is [array]) '文件不存在应返回数组'
    Assert-Equal 0 @($emptyItems).Count '空数组长度为 0'
} finally {
    Remove-Item -LiteralPath $journalDir -Recurse -Force -ErrorAction SilentlyContinue
}

# 5b) 并发：4 个 runspace 各写 5 条，读回 20 条且每行可解析（验证命名互斥体）
$concurrentDir = Join-Path $env:TEMP ('bat-journal-conc-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $concurrentDir -Force | Out-Null
    $commonPath = (Resolve-Path -LiteralPath "$PSScriptRoot/../scripts/Bat-Common.ps1").Path
    $monitorPath = (Resolve-Path -LiteralPath "$PSScriptRoot/../scripts/Bat-Monitor.ps1").Path

    $pool = [runspacefactory]::CreateRunspacePool(1, 4)
    $pool.Open()
    $jobs = @()
    try {
        for ($w = 0; $w -lt 4; $w++) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript({
                param($common, $monitor, $dir, $worker)
                $ErrorActionPreference = 'Stop'
                . $common
                . $monitor
                for ($k = 0; $k -lt 5; $k++) {
                    Add-BatJournal -PlanDir $dir -Record ([pscustomobject]@{ Worker = $worker; Seq = $k })
                }
            }).AddArgument($commonPath).AddArgument($monitorPath).AddArgument($concurrentDir).AddArgument($w)
            $jobs += $ps
        }
        foreach ($ps in $jobs) {
            try {
                [void]$ps.Invoke()
            } catch {
                throw ("并发写入失败：{0}" -f $_.Exception.Message)
            }
            if ($ps.HadErrors) {
                $messages = @($ps.Streams.Error | ForEach-Object { $_.ToString() }) -join '; '
                throw ("并发写入失败：{0}" -f $messages)
            }
            $ps.Dispose()
        }
    } finally {
        $pool.Close()
        $pool.Dispose()
    }

    $journalFile = Join-Path $concurrentDir 'journal.jsonl'
    $lines = @([System.IO.File]::ReadAllLines($journalFile))
    Assert-Equal 20 $lines.Count '并发追加应产生 20 行'
    $parsed = 0
    foreach ($line in $lines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $null = $line | ConvertFrom-Json
        $parsed++
    }
    Assert-Equal 20 $parsed '并发写入的每一行都应可解析'
    $allItems = Read-BatJournal -PlanDir $concurrentDir
    Assert-Equal 20 @($allItems).Count '应读回 20 条'
} finally {
    Remove-Item -LiteralPath $concurrentDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host 'test-monitor PASS'
exit 0
