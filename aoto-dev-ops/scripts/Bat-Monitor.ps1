# scripts/Bat-Monitor.ps1
# 启动与安装监控：设置一次性 CD 引导、强制重启、采集 BMC 证据并判定安装完成，
# 以及 JSONL 台账的并发安全追加与容错读取。
# 依赖：Bat-Common 的 Write-BatLog；Redfish 调用 Get-Rf/Patch-Rf/Post-Rf 由 vendor 库提供
# （测试中由本文件之外的桩覆盖，不连接真实 BMC）。

# 设置一次性从 CD 引导并强制重启。
# BootMode 仅允许 UEFI/Legacy（大小写不敏感）；PATCH 失败时直接抛出且不发送重启。
function Start-BatInstall {
    param([string]$BootMode = 'UEFI')

    $mode = ''
    if (-not [string]::IsNullOrWhiteSpace($BootMode)) {
        $trimmed = $BootMode.Trim()
        if ([string]::Equals($trimmed, 'UEFI', [System.StringComparison]::OrdinalIgnoreCase)) {
            $mode = 'UEFI'
        } elseif ([string]::Equals($trimmed, 'Legacy', [System.StringComparison]::OrdinalIgnoreCase)) {
            $mode = 'Legacy'
        }
    }
    if ([string]::IsNullOrEmpty($mode)) {
        throw "不支持的引导模式：$BootMode（应为 UEFI 或 Legacy）"
    }

    $systemPath = '/redfish/v1/Systems/1'
    $bootBody = [pscustomobject]@{
        Boot = [pscustomobject]@{
            BootSourceOverrideEnabled = 'Once'
            BootSourceOverrideTarget  = 'Cd'
            BootSourceOverrideMode    = $mode
        }
    } | ConvertTo-Json -Compress -Depth 5

    Write-BatLog -Message ("设置一次性 CD 引导：BootMode={0}" -f $mode)
    try {
        Patch-Rf -Path $systemPath -Json $bootBody | Out-Null
    } catch {
        throw ("设置引导失败（BootOverride 阶段，已中止，未发送重启）：{0}" -f $_.Exception.Message)
    }

    $resetBody = [pscustomobject]@{ ResetType = 'ForceRestart' } | ConvertTo-Json -Compress
    try {
        Post-Rf -Path "$systemPath/Actions/ComputerSystem.Reset" -Json $resetBody | Out-Null
    } catch {
        throw ("重启失败（ComputerSystem.Reset 阶段，BootOverride 已设为 Once/Cd）：{0}" -f $_.Exception.Message)
    }
    Write-BatLog -Message '已设置一次性从 CD 引导并重启'
}

# 读取单台 BMC 的安装证据；字段缺失时以空字符串占位，不抛错。
# BootProgress 兼容对象（取 LastState）与字符串两种形态。
function Get-BatInstallEvidence {
    $doc = Get-Rf -Path '/redfish/v1/Systems/1'

    $powerState = ''
    $bootProgress = ''
    $bootProgressLastState = ''
    $bootOverrideEnabled = ''

    if ($null -ne $doc -and $doc -isnot [string]) {
        $names = @($doc.PSObject.Properties.Name)
        if ($names -contains 'PowerState') { $powerState = [string]$doc.PowerState }

        if ($names -contains 'BootProgress') {
            $bp = $doc.BootProgress
            if ($bp -is [string]) {
                $bootProgress = $bp
                $bootProgressLastState = $bp
            } elseif ($null -ne $bp) {
                $bpNames = @($bp.PSObject.Properties.Name)
                if ($bpNames -contains 'LastState') {
                    $bootProgressLastState = [string]$bp.LastState
                    $bootProgress = $bootProgressLastState
                }
            }
        }

        if ($names -contains 'Boot') {
            $boot = $doc.Boot
            if ($null -ne $boot -and $boot -isnot [string]) {
                $bootNames = @($boot.PSObject.Properties.Name)
                if ($bootNames -contains 'BootSourceOverrideEnabled') {
                    $bootOverrideEnabled = [string]$boot.BootSourceOverrideEnabled
                }
            }
        }
    }

    return [pscustomobject]@{
        PowerState            = $powerState
        BootProgress          = $bootProgress
        BootOverrideEnabled   = $bootOverrideEnabled
        BootProgressLastState = $bootProgressLastState
    }
}

# 轮询 BMC 证据，直到安装完成或超时。
# 完成条件（循环内累计，不能只看最后一帧）：
#   1) 曾观察到 PowerState=Off（电源发生过重启）；
#   2) 当前 PowerState=On；
#   3) BootSourceOverrideEnabled 已回落为 Disabled；
#   4) BootProgressLastState 属于 OSRunning/OSBootComplete。
# Probe 抛错（BMC 瞬断）只记录一次 WARN 并继续轮询，直到墙钟 deadline。
function Wait-BatInstallComplete {
    param(
        [int]$TimeoutSec = 3600,
        [scriptblock]$Probe = $null,
        [scriptblock]$Sleep = $null
    )

    $deadline = (Get-Date).AddSeconds([Math]::Max(0, $TimeoutSec))
    $sleepBlock = if ($null -ne $Sleep) { $Sleep } else { { Start-Sleep -Seconds 30 } }
    $sawOff = $false
    $lastEvidence = $null
    $probeFailed = $false

    while ($true) {
        $evidence = $null
        try {
            $evidence = if ($null -ne $Probe) { & $Probe } else { Get-BatInstallEvidence }
            if ($probeFailed) {
                Write-BatLog -Message '安装状态探测已恢复，继续轮询'
                $probeFailed = $false
            }
        } catch {
            if (-not $probeFailed) {
                Write-BatLog -Level 'WARN' -Message ("安装状态探测失败（将按超时继续重试）：{0}" -f $_.Exception.Message)
                $probeFailed = $true
            }
            $evidence = $null
        }

        if ($null -ne $evidence) {
            $lastEvidence = $evidence
            $powerState = [string]$evidence.PowerState
            $override = [string]$evidence.BootOverrideEnabled
            $bpLastState = [string]$evidence.BootProgressLastState

            if ($powerState -eq 'Off') { $sawOff = $true }

            if ($sawOff -and $powerState -eq 'On' -and $override -eq 'Disabled' -and
                ($bpLastState -eq 'OSRunning' -or $bpLastState -eq 'OSBootComplete')) {
                Write-BatLog -Message '安装完成判定成立（电源已重启、BootOverride 回落、BootProgress 进入 OS 阶段）'
                return [pscustomobject]@{ Ok = $true; Reason = 'OK'; Evidence = $lastEvidence }
            }
        }

        if ((Get-Date) -ge $deadline) { break }
        & $sleepBlock
    }

    Write-BatLog -Level 'WARN' -Message ("等待安装完成超时（{0} 秒）" -f $TimeoutSec)
    return [pscustomobject]@{ Ok = $false; Reason = 'TIMEOUT'; Evidence = $lastEvidence }
}

# 台账文件路径：<PlanDir>/journal.jsonl。
function Get-BatJournalPath {
    param([Parameter(Mandatory = $true)][string]$PlanDir)
    if ([string]::IsNullOrWhiteSpace($PlanDir)) { throw '台账目录不能为空' }
    return (Join-Path $PlanDir 'journal.jsonl')
}

# 追加一条台账记录（单行 JSON）。
# 用命名互斥体（Local\BatJournal-<journal 全路径 SHA1>）保证多主机并发时每行完整不交错。
function Add-BatJournal {
    param(
        [Parameter(Mandatory = $true)][string]$PlanDir,
        [Parameter(Mandatory = $true)][AllowNull()]$Record
    )
    if ([string]::IsNullOrWhiteSpace($PlanDir)) { throw '台账目录不能为空' }
    if (-not (Test-Path -LiteralPath $PlanDir -PathType Container)) {
        New-Item -ItemType Directory -Path $PlanDir -Force | Out-Null
    }

    $journal = Get-BatJournalPath -PlanDir $PlanDir
    $fullPath = [System.IO.Path]::GetFullPath($journal)
    $line = ($Record | ConvertTo-Json -Compress -Depth 8) + "`n"
    $encoding = New-Object System.Text.UTF8Encoding($false)

    $sha1 = [System.Security.Cryptography.SHA1]::Create()
    try {
        $hashBytes = $sha1.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($fullPath))
    } finally {
        $sha1.Dispose()
    }
    $hash = ([System.BitConverter]::ToString($hashBytes) -replace '-', '')
    $mutexName = 'Local\BatJournal-' + $hash

    $mutex = New-Object System.Threading.Mutex($false, $mutexName)
    $acquired = $false
    try {
        try {
            $acquired = $mutex.WaitOne(5000)
        } catch [System.Threading.AbandonedMutexException] {
            # 上一个持有线程异常退出：当前线程已接管该互斥体。
            $acquired = $true
        }
        if (-not $acquired) {
            throw ("追加台账等待互斥体超时（5 秒）：{0}" -f $fullPath)
        }
        [System.IO.File]::AppendAllText($fullPath, $line, $encoding)
    } finally {
        if ($acquired) { [void]$mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

# 读取台账：文件不存在返回空数组；空行跳过；坏行跳过并记录带行号的 WARN。
function Read-BatJournal {
    param([Parameter(Mandatory = $true)][string]$PlanDir)

    $records = New-Object System.Collections.Generic.List[object]
    if ([string]::IsNullOrWhiteSpace($PlanDir)) { throw '台账目录不能为空' }

    $journal = Get-BatJournalPath -PlanDir $PlanDir
    if (-not (Test-Path -LiteralPath $journal -PathType Leaf)) {
        return (, @())
    }

    $encoding = New-Object System.Text.UTF8Encoding($false)
    $lines = [System.IO.File]::ReadAllLines([System.IO.Path]::GetFullPath($journal), $encoding)
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $text = ([string]$lines[$i]).Trim()
        if ([string]::IsNullOrEmpty($text)) { continue }
        try {
            $obj = $text | ConvertFrom-Json
        } catch {
            Write-BatLog -Level 'WARN' -Message ("台账第 {0} 行不是合法 JSON，已跳过：{1}" -f ($i + 1), $_.Exception.Message)
            continue
        }
        $records.Add($obj)
    }

    return (, $records.ToArray())
}
