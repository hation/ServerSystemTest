<#
.SYNOPSIS
    批量 BIOS 配置 / FRU 设置编排：串行逐台派发单机脚本，聚合 result.json / progress.json。

.DESCRIPTION
    仅做编排：把 hosts 列表逐台串行交给单机脚本执行。FRU 用 H3C-FRU.ps1；BIOS 先用
    H3C-Bios-Snapshot.ps1 快照、再 H3C-Config.ps1 应用。每台均作为独立 powershell 子进程
    串行调用（可施加超时），ok 一律以子进程退出码（0=成功）判定，不依赖子结果 JSON 的
    action 字段。

    BIOS 护栏：-Kind bios 时，若 config JSON 含非空 network/protocol/accounts 数组，
    直接以退出码 2 拒绝，且不启动任何子进程。

.PARAMETER Kind
    'bios' 或 'fru'。

.PARAMETER Hosts
    hosts 文件（JSON 字符串数组，或逐行一个地址）的绝对路径，重复项去重。

.PARAMETER ConfigPath
    -Kind bios：BIOS 配置 JSON 的绝对路径（经 BIOS 护栏校验）。

.PARAMETER FruSet
    -Kind fru：逗号分隔的 key=value 列表（如 'ProductName=X,SerialNumber=Y'）。

.PARAMETER User
    Redfish 用户。

.PARAMETER Pass
    Redfish 口令（与 -PasswordFile 二选一）。

.PARAMETER PasswordFile
    口令文件绝对路径（与 -Pass 二选一）。

.PARAMETER OutDir
    输出目录绝对路径：聚合 result.json、progress.json 及各台子目录。

.PARAMETER ScriptsDir
    含单机脚本（H3C-FRU.ps1 / H3C-Bios-Snapshot.ps1 / H3C-Config.ps1）的目录绝对路径。

.PARAMETER TimeoutSec
    单台子进程超时秒数（默认 900）。超时则终止该子进程并记该台失败（reason=timeout）。

.PARAMETER StopOnError
    遇首台失败即停止后续主机。

.PARAMETER Json
    额外向 stdout 打印聚合 JSON。

.OUTPUTS
    退出码：0=全部成功；1=存在失败；2=参数或环境错误。
#>
[CmdletBinding()]
param(
    [string]$Kind,
    [string]$Hosts,
    [string]$ConfigPath,
    [string]$FruSet,
    [string]$User,
    [string]$Pass,
    [string]$PasswordFile,
    [string]$OutDir,
    [string]$ScriptsDir,
    [int]$TimeoutSec = 900,
    [switch]$StopOnError,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$outDirRooted = (-not [string]::IsNullOrWhiteSpace($OutDir)) -and [System.IO.Path]::IsPathRooted($OutDir)

function Write-JsonNoBom {
    param([string]$Path, $Object)
    $json = $Object | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function New-ResultObject {
    param([string]$Kind, [string]$Command, [int]$Total, [int]$Ok, [int]$Failed, $Results, $Warnings)
    return [pscustomobject]@{
        command  = $Command
        kind     = $Kind
        total    = $Total
        ok       = $Ok
        failed   = $Failed
        results  = @($Results)
        warnings = @($Warnings)
    }
}

function Write-ResultFile {
    param($Object)
    if (-not $outDirRooted) { return }
    if (-not (Test-Path -LiteralPath $OutDir -PathType Container)) {
        New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
    }
    Write-JsonNoBom -Path (Join-Path $OutDir 'result.json') -Object $Object
}

function Write-ProgressFile {
    param([int]$Index, [int]$Total, [string]$HostName, [string]$Phase, [int]$Ok, [int]$Failed)
    if (-not $outDirRooted) { return }
    $obj = [pscustomobject]@{
        index  = $Index
        total  = $Total
        host   = $HostName
        phase  = $Phase
        ok     = $Ok
        failed = $Failed
    }
    Write-JsonNoBom -Path (Join-Path $OutDir 'progress.json') -Object $obj
}

function Read-BatchHosts {
    param([string]$Path)
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $parsed = $null
    try { $parsed = $raw | ConvertFrom-Json } catch { $parsed = $null }
    if ($null -ne $parsed) {
        $items = @($parsed)
    } else {
        $items = @($raw -split "`r?`n")
    }
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($item in $items) {
        if ($null -eq $item) { continue }
        $entry = ([string]$item).Trim()
        if ($entry -eq '') { continue }
        if (-not $list.Contains($entry)) { [void]$list.Add($entry) }
    }
    return $list.ToArray()
}

function Test-BiosConfigSafe {
    param([string]$Path)
    $cfg = (Get-Content -LiteralPath $Path -Raw -Encoding UTF8) | ConvertFrom-Json
    foreach ($field in @('network', 'protocol', 'accounts')) {
        $prop = $cfg.PSObject.Properties[$field]
        if ($null -eq $prop) { continue }
        $items = @($prop.Value | Where-Object { $null -ne $_ })
        if ($items.Count -gt 0) {
            throw "BIOS 配置含非空 '$field' 数组（批量 bios 仅接受 BIOS 专用字段，拒绝网络/协议/账号写入）"
        }
    }
}

# ---- 子进程调用辅助：以独立 powershell.exe 进程执行单机脚本，可施加超时并读子进程退出码 ----
$powershellExe = Join-Path $PSHOME 'powershell.exe'
if (-not (Test-Path -LiteralPath $powershellExe)) {
    $powershellExe = (Get-Command powershell.exe -ErrorAction Stop).Source
}

function Quote-Arg {
    param([string]$Value)
    if ($null -eq $Value -or $Value -eq '') { return '""' }
    if ($Value -notmatch '[ \t"]') { return $Value }
    # Windows 命令行 CRT 转义：整串加引号，引号前的反斜杠翻倍，内嵌引号用反斜杠转义
    $bs = [char]0x5C   # 反斜杠
    $dq = [char]0x22   # 双引号
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append($dq)
    $slashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq $bs) { $slashes++; continue }
        if ($ch -eq $dq) {
            [void]$sb.Append($bs, ($slashes * 2 + 1))
            [void]$sb.Append($dq)
        }
        else {
            if ($slashes -gt 0) { [void]$sb.Append($bs, $slashes) }
            [void]$sb.Append($ch)
        }
        $slashes = 0
    }
    if ($slashes -gt 0) { [void]$sb.Append($bs, ($slashes * 2)) }
    [void]$sb.Append($dq)
    return $sb.ToString()
}

function Invoke-SingleHostScript {
    param([string]$ScriptPath, [System.Collections.IDictionary]$Named, [int]$TimeoutSec)
    $tokens = New-Object System.Collections.ArrayList
    foreach ($t in @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath)) { [void]$tokens.Add([string]$t) }
    foreach ($k in $Named.Keys) {
        $v = $Named[$k]
        if ($v -is [bool]) { if ($v) { [void]$tokens.Add([string]$k) } }
        else { [void]$tokens.Add([string]$k); [void]$tokens.Add([string]$v) }
    }
    $argLine = (($tokens | ForEach-Object { Quote-Arg ([string]$_) }) -join ' ')

    # 用原生 System.Diagnostics.Process：Start-Process -PassThru 在非 -Wait 路径下取不到退出码
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $powershellExe
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    # 异步排空 stdout/stderr，避免管道写满导致子进程阻塞（内容无需保留）
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    try {
        if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
            try { $proc.Kill() } catch { }
            try { $proc.WaitForExit() } catch { }
            return [pscustomobject]@{ TimedOut = $true; ExitCode = $null }
        }
        # 确保异步读取完成，释放管道后再读退出码
        try { [void]$outTask.GetAwaiter().GetResult() } catch { }
        try { [void]$errTask.GetAwaiter().GetResult() } catch { }
        return [pscustomobject]@{ TimedOut = $false; ExitCode = $proc.ExitCode }
    }
    finally {
        $proc.Dispose()
    }
}

$cmd = if ($Kind -eq 'bios') { 'bios-apply' } elseif ($Kind -eq 'fru') { 'fru-set' } else { '' }
$hasPass = -not [string]::IsNullOrWhiteSpace($Pass)
$hasPassFile = -not [string]::IsNullOrWhiteSpace($PasswordFile)

# ---- 参数 / 环境校验 ----
$reasons = New-Object System.Collections.ArrayList

if ($Kind -notin @('bios', 'fru')) {
    [void]$reasons.Add("-Kind 必须为 'bios' 或 'fru'（当前 '$Kind'）")
}
if ([string]::IsNullOrWhiteSpace($Hosts)) {
    [void]$reasons.Add('-Hosts 必填（hosts 文件绝对路径）')
} elseif (-not [System.IO.Path]::IsPathRooted($Hosts)) {
    [void]$reasons.Add("-Hosts 必须是绝对路径（$Hosts）")
} elseif (-not (Test-Path -LiteralPath $Hosts -PathType Leaf)) {
    [void]$reasons.Add("-Hosts 文件不存在（$Hosts）")
}
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    [void]$reasons.Add('-OutDir 必填（输出目录绝对路径）')
} elseif (-not [System.IO.Path]::IsPathRooted($OutDir)) {
    [void]$reasons.Add("-OutDir 必须是绝对路径（$OutDir）")
}
if ([string]::IsNullOrWhiteSpace($ScriptsDir)) {
    [void]$reasons.Add('-ScriptsDir 必填（含单机脚本的目录绝对路径）')
} elseif (-not [System.IO.Path]::IsPathRooted($ScriptsDir)) {
    [void]$reasons.Add("-ScriptsDir 必须是绝对路径（$ScriptsDir）")
} elseif (-not (Test-Path -LiteralPath $ScriptsDir -PathType Container)) {
    [void]$reasons.Add("-ScriptsDir 目录不存在（$ScriptsDir）")
}
if ([string]::IsNullOrWhiteSpace($User)) {
    [void]$reasons.Add('-User 必填')
}
if ($hasPass -and $hasPassFile) {
    [void]$reasons.Add('-Pass 与 -PasswordFile 只能二选一')
} elseif (-not $hasPass -and -not $hasPassFile) {
    [void]$reasons.Add('-Pass 或 -PasswordFile 必须提供其一')
} elseif ($hasPassFile) {
    if (-not [System.IO.Path]::IsPathRooted($PasswordFile)) {
        [void]$reasons.Add("-PasswordFile 必须是绝对路径（$PasswordFile）")
    } elseif (-not (Test-Path -LiteralPath $PasswordFile -PathType Leaf)) {
        [void]$reasons.Add("-PasswordFile 文件不存在（$PasswordFile）")
    }
}
if ($TimeoutSec -le 0) {
    [void]$reasons.Add("-TimeoutSec 必须为正整数（$TimeoutSec）")
}

if ($Kind -eq 'bios') {
    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        [void]$reasons.Add('-ConfigPath 在 -Kind bios 时必填（绝对路径）')
    } elseif (-not [System.IO.Path]::IsPathRooted($ConfigPath)) {
        [void]$reasons.Add("-ConfigPath 必须是绝对路径（$ConfigPath）")
    } elseif (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        [void]$reasons.Add("-ConfigPath 文件不存在（$ConfigPath）")
    }
} elseif ($Kind -eq 'fru') {
    if ([string]::IsNullOrWhiteSpace($FruSet)) {
        [void]$reasons.Add('-FruSet 在 -Kind fru 时必填（逗号分隔 key=value）')
    }
}

if ($reasons.Count -gt 0) {
    foreach ($why in $reasons) { [Console]::Error.WriteLine('Invoke-HdmBatchApply 参数/环境错误：' + $why) }
    $obj = New-ResultObject -Kind $Kind -Command $cmd -Total 0 -Ok 0 -Failed 0 -Results @() -Warnings $reasons
    Write-ResultFile $obj
    if ($Json) { Write-Output ($obj | ConvertTo-Json -Depth 8) }
    exit 2
}

# ---- BIOS 护栏：含非空 network/protocol/accounts → exit 2，且在任何子进程启动之前 ----
if ($Kind -eq 'bios') {
    try {
        Test-BiosConfigSafe -Path $ConfigPath
    } catch {
        $why = $_.Exception.Message
        [Console]::Error.WriteLine('Invoke-HdmBatchApply BIOS 护栏拦截：' + $why)
        $obj = New-ResultObject -Kind $Kind -Command $cmd -Total 0 -Ok 0 -Failed 0 -Results @() -Warnings @($why)
        Write-ResultFile $obj
        if ($Json) { Write-Output ($obj | ConvertTo-Json -Depth 8) }
        exit 2
    }
}

# ---- 单机脚本路径 ----
$fruScript = Join-Path $ScriptsDir 'H3C-FRU.ps1'
$snapScript = Join-Path $ScriptsDir 'H3C-Bios-Snapshot.ps1'
$cfgScript = Join-Path $ScriptsDir 'H3C-Config.ps1'
foreach ($pair in @(
        @{ name = 'H3C-FRU.ps1'; path = $fruScript; need = ($Kind -eq 'fru') },
        @{ name = 'H3C-Bios-Snapshot.ps1'; path = $snapScript; need = ($Kind -eq 'bios') },
        @{ name = 'H3C-Config.ps1'; path = $cfgScript; need = ($Kind -eq 'bios') })) {
    if ($pair.need -and -not (Test-Path -LiteralPath $pair.path -PathType Leaf)) {
        $why = "-ScriptsDir 缺少单机脚本 $($pair.name)（$($pair.path)）"
        [Console]::Error.WriteLine('Invoke-HdmBatchApply 参数/环境错误：' + $why)
        $obj = New-ResultObject -Kind $Kind -Command $cmd -Total 0 -Ok 0 -Failed 0 -Results @() -Warnings @($why)
        Write-ResultFile $obj
        if ($Json) { Write-Output ($obj | ConvertTo-Json -Depth 8) }
        exit 2
    }
}

# ---- 主机列表 ----
$hostList = @(Read-BatchHosts -Path $Hosts)
if ($hostList.Count -eq 0) {
    $why = "-Hosts 未解析出任何主机（$Hosts）"
    [Console]::Error.WriteLine('Invoke-HdmBatchApply 参数/环境错误：' + $why)
    $obj = New-ResultObject -Kind $Kind -Command $cmd -Total 0 -Ok 0 -Failed 0 -Results @() -Warnings @($why)
    Write-ResultFile $obj
    if ($Json) { Write-Output ($obj | ConvertTo-Json -Depth 8) }
    exit 2
}

# ---- 串行逐台执行 ----
$total = $hostList.Count
$results = New-Object System.Collections.ArrayList
$warnings = New-Object System.Collections.ArrayList
$okCount = 0
$failCount = 0
$idx = 0

try {
    foreach ($h in $hostList) {
        $idx++
        $hostOut = Join-Path $OutDir $h
        if (-not (Test-Path -LiteralPath $hostOut -PathType Container)) {
            New-Item -ItemType Directory -Path $hostOut -Force | Out-Null
        }
        Write-ProgressFile -Index $idx -Total $total -HostName $h -Phase 'start' -Ok $okCount -Failed $failCount

        $hostOk = $false
        $reason = ''
        try {
            if ($Kind -eq 'fru') {
                $tmpFru = Join-Path $OutDir ('fru-' + $h + '.json')
                $setMap = [ordered]@{}
                foreach ($token in ($FruSet -split ',')) {
                    $t = $token.Trim()
                    if ($t -eq '') { continue }
                    $eq = $t.IndexOf('=')
                    if ($eq -gt 0) { $setMap[$t.Substring(0, $eq).Trim()] = $t.Substring($eq + 1).Trim() }
                }
                Write-JsonNoBom -Path $tmpFru -Object ([pscustomobject]$setMap)
                $named = [ordered]@{
                    '-Action' = 'Set'; '-JsonFile' = $tmpFru; '-Base' = ("https://$h"); '-User' = $User
                    '-Json' = $true; '-Yes' = $true; '-Force' = $true; '-OutDir' = $hostOut
                }
                if ($hasPass) { $named['-Pass'] = $Pass } else { $named['-PasswordFile'] = $PasswordFile }
                $run = Invoke-SingleHostScript -ScriptPath $fruScript -Named $named -TimeoutSec $TimeoutSec
                if ($run.TimedOut) { $reason = 'timeout' }
                elseif ($run.ExitCode -eq 0) { $hostOk = $true }
                else { $reason = 'exit ' + $run.ExitCode }
            }
            else {
                $snap = Join-Path $OutDir ('snap-' + $h + '.json')
                $named = [ordered]@{
                    '-Action' = 'Snapshot'; '-SnapshotPath' = $snap; '-Base' = ("https://$h"); '-User' = $User
                    '-Json' = $true; '-Yes' = $true; '-OutDir' = $hostOut
                }
                if ($hasPass) { $named['-Pass'] = $Pass } else { $named['-PasswordFile'] = $PasswordFile }
                $run = Invoke-SingleHostScript -ScriptPath $snapScript -Named $named -TimeoutSec $TimeoutSec
                if ($run.TimedOut) { $reason = 'timeout' }
                elseif ($run.ExitCode -ne 0) { $reason = 'exit ' + $run.ExitCode }
                else {
                    $named = [ordered]@{
                        '-Action' = 'Apply'; '-ConfigPath' = $ConfigPath; '-BackupPath' = $snap; '-Base' = ("https://$h"); '-User' = $User
                        '-Json' = $true; '-Yes' = $true; '-OutDir' = $hostOut
                    }
                    if ($hasPass) { $named['-Pass'] = $Pass } else { $named['-PasswordFile'] = $PasswordFile }
                    $run = Invoke-SingleHostScript -ScriptPath $cfgScript -Named $named -TimeoutSec $TimeoutSec
                    if ($run.TimedOut) { $reason = 'timeout' }
                    elseif ($run.ExitCode -eq 0) { $hostOk = $true }
                    else { $reason = 'exit ' + $run.ExitCode }
                }
            }
        }
        catch {
            $reason = 'error: ' + $_.Exception.Message
        }

        if ($hostOk) { $okCount++ } else { $failCount++ }
        [void]$results.Add([pscustomobject]@{ host = $h; ok = $hostOk; reason = $reason })
        Write-ProgressFile -Index $idx -Total $total -HostName $h -Phase 'done' -Ok $okCount -Failed $failCount

        if (-not $hostOk -and $StopOnError) { break }
    }
}
finally {
    $result = New-ResultObject -Kind $Kind -Command $cmd -Total $total -Ok $okCount -Failed $failCount -Results $results -Warnings $warnings
    Write-ResultFile $result
    if ($Json) { Write-Output ($result | ConvertTo-Json -Depth 8) }
}

Write-Output ('batch ' + $cmd + ': total=' + $total + ' ok=' + $okCount + ' failed=' + $failCount)
exit $(if ($failCount -eq 0) { 0 } else { 1 })
