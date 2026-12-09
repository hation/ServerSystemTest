# 批量部署编排：逐台流水线、并发调度、状态落库、台账与清理。
# 共用函数（Bat-Common/Bat-Plan/Bat-Precheck/Bat-Raid/Bat-AnswerMedia/Bat-Media/Bat-Monitor）
# 由 Import-BatCommon 一并加载；本文件不自带 vendor 依赖。

$script:BatDeployProjectRoot = Split-Path -Parent $PSScriptRoot

function Get-BatDeployProperty {
    param(
        $Object,
        [Parameter(Mandatory = $true)][string]$Name,
        $Default = $null
    )
    if ($null -eq $Object) { return $Default }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $Default
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $Default }
    return $prop.Value
}

function Get-BatPlanDirectory {
    param(
        $Plan,
        [string]$PlanDir = ''
    )
    if (-not [string]::IsNullOrWhiteSpace($PlanDir)) {
        return [System.IO.Path]::GetFullPath($PlanDir)
    }
    $path = [string](Get-BatDeployProperty -Object $Plan -Name 'path' -Default '')
    if (-not [string]::IsNullOrWhiteSpace($path)) {
        return (Split-Path -Parent ([System.IO.Path]::GetFullPath($path)))
    }
    return (Get-Location).Path
}

function Test-BatAllowedHost {
    param($HostEntry)
    return ((Get-BatDeployProperty -Object $HostEntry -Name 'allowed' -Default $false) -eq $true)
}

function Test-BatHostNeedsRerun {
    param($HostEntry)
    $state = [string](Get-BatDeployProperty -Object $HostEntry -Name 'state' -Default '')
    return ($state -like 'FAILED*')
}

function Test-BatAllowReinstall {
    param($HostEntry)
    $value = Get-BatDeployProperty -Object $HostEntry -Name 'allowReinstall' -Default $true
    return ($value -ne $false)
}

function ConvertTo-BatRedactedMessage {
    param([AllowEmptyString()][string]$Message)
    if ([string]::IsNullOrEmpty($Message)) { return '' }
    $text = $Message
    if (Get-Command ConvertTo-BatRedactedUri -ErrorAction SilentlyContinue) {
        $text = ConvertTo-BatRedactedUri $text
    }
    $text = [regex]::Replace($text, '(?i)((?:password|passwd|pwd|pass)\s*[=:]\s*)\S+', '$1***')
    $text = [regex]::Replace($text, '([A-Za-z][A-Za-z0-9+.\-]*://[^:/@\s]+:)[^@/\s]+@', '$1***@')
    return $text
}

function Write-BatDeployJournal {
    param(
        [Parameter(Mandatory = $true)][string]$PlanDir,
        [Parameter(Mandatory = $true)][string]$Ip,
        [Parameter(Mandatory = $true)][string]$State,
        [string]$Reason = '',
        [int]$Attempt = 0
    )
    if (-not (Get-Command Add-BatJournal -ErrorAction SilentlyContinue)) { return }
    $record = [pscustomobject]@{
        ts      = (Get-Date).ToString('o')
        ip      = $Ip
        state   = $State
        reason  = $Reason
        attempt = $Attempt
    }
    try {
        Add-BatJournal -PlanDir $PlanDir -Record $record
    } catch {
        # 台账是辅助信息，写失败不阻断部署。
    }
}

function Add-BatHostAttempt {
    param($HostEntry)
    $current = [int](Get-BatDeployProperty -Object $HostEntry -Name 'attempts' -Default 0)
    $next = $current + 1
    if ($HostEntry -is [System.Collections.IDictionary]) {
        $HostEntry['attempts'] = $next
    } else {
        $HostEntry | Add-Member -MemberType NoteProperty -Name 'attempts' -Value $next -Force
    }
    return $next
}

function New-BatHostResult {
    param(
        [string]$Ip,
        [string]$State,
        [string]$Reason = '',
        [string]$StartedAt = '',
        [string]$FinishedAt = '',
        $Evidence = $null,
        [int]$Attempts = 1
    )
    return [pscustomobject]@{
        Ip         = $Ip
        State      = $State
        Reason     = $Reason
        StartedAt  = $StartedAt
        FinishedAt = $FinishedAt
        Evidence   = $Evidence
        Attempts   = $Attempts
    }
}

function New-BatFailedResult {
    param(
        [string]$Ip,
        [string]$Code,
        [string]$Reason = '',
        [string]$StartedAt = '',
        $Evidence = $null,
        [int]$Attempts = 1
    )
    $state = 'FAILED'
    if (-not [string]::IsNullOrWhiteSpace($Code)) { $state = 'FAILED({0})' -f $Code }
    return New-BatHostResult -Ip $Ip -State $state -Reason $Reason -StartedAt $StartedAt `
        -FinishedAt ((Get-Date).ToString('o')) -Evidence $Evidence -Attempts $Attempts
}

function Set-BatPlanHostState {
    param(
        $HostEntry,
        [string]$State,
        [string]$Reason = ''
    )
    if ($null -eq $HostEntry) { return }
    if (Get-Command Set-BatHostState -ErrorAction SilentlyContinue) {
        Set-BatHostState -Plan @{ hosts = @($HostEntry) } -Ip ([string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default '')) -State $State -Reason $Reason
        return
    }
    if ($HostEntry -is [System.Collections.IDictionary]) {
        $HostEntry['state'] = $State
        $HostEntry['reason'] = $Reason
    } else {
        $HostEntry | Add-Member -MemberType NoteProperty -Name 'state' -Value $State -Force
        $HostEntry | Add-Member -MemberType NoteProperty -Name 'reason' -Value $Reason -Force
    }
}

function Apply-BatHostResult {
    param(
        $Plan,
        $Result,
        [string]$PlanDir = ''
    )
    if ($null -eq $Plan -or $null -eq $Result) { return }
    $entry = @($Plan.hosts) | Where-Object { [string](Get-BatDeployProperty -Object $_ -Name 'ip' -Default '') -eq [string]$Result.Ip } | Select-Object -First 1
    if ($null -eq $entry) { return }

    Set-BatPlanHostState -HostEntry $entry -State ([string]$Result.State) -Reason ([string]$Result.Reason)
    $attempt = Add-BatHostAttempt -HostEntry $entry
    Write-BatDeployJournal -PlanDir $PlanDir -Ip ([string]$Result.Ip) -State ([string]$Result.State) -Reason ([string]$Result.Reason) -Attempt $attempt
}

function Get-BatBatchStatus {
    param([Parameter(Mandatory = $true)]$Plan)
    $allowed = @($Plan.hosts | Where-Object { Test-BatAllowedHost $_ })
    $total = $allowed.Count
    $done = @($allowed | Where-Object { [string](Get-BatDeployProperty -Object $_ -Name 'state' -Default '') -eq 'DONE_UNVERIFIED' }).Count
    $failed = @($allowed | Where-Object { [string](Get-BatDeployProperty -Object $_ -Name 'state' -Default '') -like 'FAILED*' }).Count
    $skipped = [Math]::Max(0, $total - $done - $failed)
    return [pscustomobject]@{
        Total   = $total
        Done    = $done
        Failed  = $failed
        Skipped = $skipped
    }
}

function Read-BatSystemSecrets {
    param([Parameter(Mandatory = $true)][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw 'CREDENTIAL_MISSING: 凭据文件不存在'
    }
    try {
        $doc = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        throw ('CREDENTIAL_MISSING: 凭据文件不是合法 JSON：{0}' -f $_.Exception.Message)
    }
    $system = Get-BatDeployProperty -Object $doc -Name 'system' -Default $null
    if ($null -eq $system) { throw 'CREDENTIAL_MISSING: 缺少 system 凭据段' }

    function ConvertFrom-BatDpapi {
        param([string]$Value)
        if ([string]::IsNullOrEmpty($Value)) { return '' }
        if (-not $Value.StartsWith('dpapi:', [System.StringComparison]::OrdinalIgnoreCase)) { return $Value }
        $encoded = $Value.Substring(6)
        try {
            $bytes = [Convert]::FromBase64String($encoded)
            $plain = [System.Security.Cryptography.ProtectedData]::Unprotect($bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
            return [System.Text.Encoding]::UTF8.GetString($plain)
        } catch {
            throw 'CREDENTIAL_MISSING: system 口令无法解密'
        }
    }

    $sysUser = [string](Get-BatDeployProperty -Object $system -Name 'sysUser' -Default '')
    $sysPassword = ConvertFrom-BatDpapi ([string](Get-BatDeployProperty -Object $system -Name 'sysPassword' -Default ''))
    $rootPassword = ConvertFrom-BatDpapi ([string](Get-BatDeployProperty -Object $system -Name 'rootPassword' -Default ''))
    $sshPublicKey = [string](Get-BatDeployProperty -Object $system -Name 'sshPublicKey' -Default '')

    if ([string]::IsNullOrWhiteSpace($sysUser) -or [string]::IsNullOrWhiteSpace($sysPassword)) {
        throw 'CREDENTIAL_MISSING: 缺少 sysUser 或 sysPassword'
    }
    return [pscustomobject]@{
        sysUser      = $sysUser
        sysPassword  = $sysPassword
        rootPassword = $rootPassword
        sshPublicKey = $sshPublicKey
    }
}

function Invoke-BatBootOverrideReset {
    param([string]$SystemPath = '/redfish/v1/Systems/1')

    $headers = @()
    try {
        $getResp = Invoke-CurlRaw -Method 'GET' -Path $SystemPath
        if ($getResp.Status -eq -1 -or $getResp.Status -ge 400) {
            Write-BatLog -Level 'WARN' -Message '引导回落：读取 System 资源失败，跳过'
            return $false
        }
        $etag = ''
        foreach ($line in ([string]$getResp.Headers -split "\r?\n")) {
            if ($line -match '(?i)^ETag:\s*(.+)$') { $etag = $Matches[1].Trim(); break }
        }
        if (-not [string]::IsNullOrWhiteSpace($etag)) { $headers = @("If-Match: $etag") }

        $body = [pscustomobject]@{ Boot = [pscustomobject]@{ BootSourceOverrideEnabled = 'Disabled' } } | ConvertTo-Json -Compress -Depth 5
        $resp = Invoke-CurlRaw -Method 'PATCH' -Path $SystemPath -Json $body -Headers $headers

        if ($resp.Status -eq 400 -or $resp.Status -eq 412) {
            $getResp2 = Invoke-CurlRaw -Method 'GET' -Path $SystemPath
            $etag2 = ''
            foreach ($line in ([string]$getResp2.Headers -split "\r?\n")) {
                if ($line -match '(?i)^ETag:\s*(.+)$') { $etag2 = $Matches[1].Trim(); break }
            }
            $headers2 = @()
            if (-not [string]::IsNullOrWhiteSpace($etag2)) { $headers2 = @("If-Match: $etag2") }
            $resp = Invoke-CurlRaw -Method 'PATCH' -Path $SystemPath -Json $body -Headers $headers2
        }

        if ($resp.Status -eq 400 -or $resp.Status -eq 412) {
            $fallback = [pscustomobject]@{ Boot = [pscustomobject]@{ BootSourceOverrideTarget = 'Hdd' } } | ConvertTo-Json -Compress -Depth 5
            $resp = Invoke-CurlRaw -Method 'PATCH' -Path $SystemPath -Json $fallback -Headers $headers
        }

        if ($resp.Status -eq -1 -or $resp.Status -ge 400) {
            Write-BatLog -Level 'WARN' -Message ("引导回落失败：HTTP {0}" -f $resp.Status)
            return $false
        }
        Write-BatLog -Message '引导回落已清除 BootOverride'
        return $true
    } catch {
        Write-BatLog -Level 'WARN' -Message ("引导回落异常：{0}" -f (ConvertTo-BatRedactedMessage $_.Exception.Message))
        return $false
    }
}

function Get-BatShareNameFromUnc {
    param([string]$Unc)
    if ([string]::IsNullOrWhiteSpace($Unc)) { return 'OSDEPLOY' }
    $parts = @($Unc.Trim().TrimEnd('\').TrimEnd('/') -split '[\\/]' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($parts.Count -eq 0) { return 'OSDEPLOY' }
    return [string]$parts[$parts.Count - 1]
}

function Get-BatShareServerFromUnc {
    param([string]$Unc)
    if ([string]::IsNullOrWhiteSpace($Unc)) { return '' }
    if ($Unc -match '^[\\/]{2}([^\\/]+)') { return $Matches[1] }
    if ($Unc -match '^([^\\/]+)[\\/]') { return $Matches[1] }
    return ''
}

function Invoke-BatHostPipeline {
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [Parameter(Mandatory = $true)]$HostEntry,
        [string]$PlanDir = '',
        [switch]$Yes,
        [int]$InstallTimeoutSec = 3600
    )

    $dir = Get-BatPlanDirectory -Plan $Plan -PlanDir $PlanDir
    $ip = [string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default '')
    $started = (Get-Date).ToString('o')
    $result = New-BatHostResult -Ip $ip -State 'DONE_UNVERIFIED' -StartedAt $started -FinishedAt '' -Attempts 1

    try {
        # 1) 凭据
        $credRef = [string](Get-BatDeployProperty -Object $HostEntry -Name 'bmcCredRef' -Default '')
        if ([string]::IsNullOrWhiteSpace($credRef)) {
            return New-BatFailedResult -Ip $ip -Code 'CREDENTIAL_MISSING' -Reason 'bmcCredRef 为空' -StartedAt $started
        }
        try {
            $credentials = Read-BatCredentials -Path ([string]$Plan.credentialsFile)
        } catch {
            return New-BatFailedResult -Ip $ip -Code 'CREDENTIAL_MISSING' -Reason (ConvertTo-BatRedactedMessage $_.Exception.Message) -StartedAt $started
        }
        $cred = $null
        if ($credentials -is [System.Collections.IDictionary]) { $cred = $credentials[$credRef] }
        if ($null -eq $cred) {
            return New-BatFailedResult -Ip $ip -Code 'CREDENTIAL_MISSING' -Reason ("凭据条目不存在：{0}" -f $credRef) -StartedAt $started
        }
        $bmcUser = [string](Get-BatDeployProperty -Object $cred -Name 'user' -Default '')
        $bmcPass = [string](Get-BatDeployProperty -Object $cred -Name 'pass' -Default '')
        if ([string]::IsNullOrWhiteSpace($bmcUser) -or [string]::IsNullOrWhiteSpace($bmcPass)) {
            return New-BatFailedResult -Ip $ip -Code 'CREDENTIAL_MISSING' -Reason ("凭据条目不完整：{0}" -f $credRef) -StartedAt $started
        }
        $bmcCredential = @{ user = $bmcUser; pass = $bmcPass }

        # 2) 重装闸门
        if (-not (Test-BatAllowReinstall -HostEntry $HostEntry) -and -not $Yes) {
            return New-BatFailedResult -Ip $ip -Code 'NEEDS_CONFIRMATION' -Reason '主机标记为不可重装，需显式 -Yes' -StartedAt $started
        }

        # 3) 预检
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'PRECHECK' -Reason '' -Attempt 1
        $precheck = Invoke-BatPrecheck -HostEntry $HostEntry -Credential $bmcCredential -FirmwareConfig $Plan.firmware
        if (-not $precheck.Ok) {
            $reasonText = [string]$precheck.Reason
            $code = $reasonText
            $detail = [string]$precheck.Evidence
            if ($reasonText -match '^([A-Z][A-Z0-9_]+):\s*(.*)$') {
                $code = $Matches[1]
                $detail = $Matches[2]
            }
            return New-BatFailedResult -Ip $ip -Code $code -Reason $detail -StartedAt $started
        }

        # 4) RAID
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'RAID' -Reason '' -Attempt 1
        $diskIndex = [int](Get-BatDeployProperty -Object $HostEntry -Name 'diskIndex' -Default 0)
        $null = Invoke-BatRaidPrepare -Inventory $precheck.Storage -Config $Plan.raid -DiskIndex $diskIndex

        # 5) 应答镜像
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'ANSWER' -Reason '' -Attempt 1
        $share = Get-BatDeployProperty -Object $Plan -Name 'share' -Default $null
        $sharePath = [string](Get-BatDeployProperty -Object $share -Name 'path' -Default '')
        if ([string]::IsNullOrWhiteSpace($sharePath)) {
            return New-BatFailedResult -Ip $ip -Code 'SHARE_NOT_CONFIGURED' -Reason 'share.path 为空' -StartedAt $started
        }
        $answerName = 'answer-{0}-{1}.img' -f ([string](Get-BatDeployProperty -Object $Plan -Name 'planId' -Default 'plan')), $ip
        $answerPath = Join-Path $sharePath $answerName
        $secrets = Read-BatSystemSecrets -Path ([string]$Plan.credentialsFile)
        New-BatAnswerImage -Os ([string]$Plan.os) -Path $answerPath -HostConfig $HostEntry -Secrets $secrets

        # 6) 虚拟介质
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'MEDIA' -Reason '' -Attempt 1
        $unc = [string](Get-BatDeployProperty -Object $share -Name 'unc' -Default '')
        $shareName = Get-BatShareNameFromUnc -Unc $unc
        $serverIp = Get-BatShareServerFromUnc -Unc $unc
        $shareCred = $null
        if ($credentials -is [System.Collections.IDictionary]) { $shareCred = $credentials['share'] }
        if ($null -eq $shareCred) {
            return New-BatFailedResult -Ip $ip -Code 'CREDENTIAL_MISSING' -Reason '缺少 share 凭据条目' -StartedAt $started
        }
        $shareUser = [string](Get-BatDeployProperty -Object $shareCred -Name 'user' -Default '')
        $sharePass = [string](Get-BatDeployProperty -Object $shareCred -Name 'pass' -Default '')
        $null = Initialize-BatShare -Path $sharePath -ShareName $shareName -User $shareUser -Password $sharePass -ServerIp $serverIp

        $cdName = Split-Path -Leaf ([string]$Plan.iso)
        $cdUri = New-BatCifsUri -User $shareUser -Password $sharePass -Server $serverIp -Share $shareName -FileName $cdName
        $hdUri = New-BatCifsUri -User $shareUser -Password $sharePass -Server $serverIp -Share $shareName -FileName $answerName

        $mounted = New-Object System.Collections.Generic.List[string]
        try {
            Mount-BatVirtualMedia -Slot 'CD' -ImageUri $cdUri
            $mounted.Add('CD')
            Mount-BatVirtualMedia -Slot 'HD' -ImageUri $hdUri
            $mounted.Add('HD')
        } catch {
            $msg = ConvertTo-BatRedactedMessage $_.Exception.Message
            for ($i = $mounted.Count - 1; $i -ge 0; $i--) {
                try { Dismount-BatVirtualMedia -Slot $mounted[$i] } catch {
                    Write-BatLog -Level 'WARN' -Message ("挂载失败后卸载 {0} 失败：{1}" -f $mounted[$i], (ConvertTo-BatRedactedMessage $_.Exception.Message))
                }
            }
            return New-BatFailedResult -Ip $ip -Code 'MEDIA_MOUNT_FAILED' -Reason $msg -StartedAt $started
        }

        # 7) 启动与等待
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'START' -Reason '' -Attempt 1
        Start-BatInstall -BootMode 'UEFI'
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'WAIT' -Reason '' -Attempt 1
        $wait = Wait-BatInstallComplete -TimeoutSec $InstallTimeoutSec
        if (-not $wait.Ok) {
            # 超时保留介质与引导设置，便于现场排查（不自动卸载）。
            $code = [string]$wait.Reason
            if ([string]::IsNullOrWhiteSpace($code)) { $code = 'TIMEOUT' }
            return New-BatFailedResult -Ip $ip -Code $code -Reason '等待安装完成超时' -StartedAt $started -Evidence $wait.Evidence
        }

        # 8) 收尾（失败仅告警）
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'CLEANUP' -Reason '' -Attempt 1
        foreach ($slot in @('CD', 'HD')) {
            try { Dismount-BatVirtualMedia -Slot $slot } catch {
                Write-BatLog -Level 'WARN' -Message ("收尾卸载 {0} 失败：{1}" -f $slot, (ConvertTo-BatRedactedMessage $_.Exception.Message))
            }
        }
        $null = Invoke-BatBootOverrideReset

        $result.State = 'DONE_UNVERIFIED'
        $result.Evidence = $wait.Evidence
        $result.FinishedAt = (Get-Date).ToString('o')
        return $result
    } catch {
        $message = ConvertTo-BatRedactedMessage $_.Exception.Message
        if ($message -match '^([A-Z][A-Z0-9_]+):\s*(.*)$') {
            return New-BatFailedResult -Ip $ip -Code $Matches[1] -Reason $Matches[2] -StartedAt $started
        }
        return New-BatFailedResult -Ip $ip -Code '' -Reason $message -StartedAt $started
    }
}

function ConvertTo-BatRunnerResult {
    param(
        $Output,
        [string]$Ip,
        [string]$StartedAt
    )
    $candidate = @($Output) | Where-Object {
        $null -ne $_ -and $_.PSObject.Properties.Name -contains 'State'
    } | Select-Object -Last 1
    if ($null -ne $candidate) {
        return New-BatHostResult -Ip $Ip -State ([string]$candidate.State) `
            -Reason ([string](Get-BatDeployProperty -Object $candidate -Name 'Reason' -Default '')) `
            -StartedAt $StartedAt -FinishedAt ((Get-Date).ToString('o')) `
            -Evidence (Get-BatDeployProperty -Object $candidate -Name 'Evidence' -Default $null) -Attempts 1
    }
    return New-BatHostResult -Ip $Ip -State 'DONE_UNVERIFIED' -StartedAt $StartedAt -FinishedAt ((Get-Date).ToString('o')) -Attempts 1
}

function Invoke-BatInstall {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [int]$Concurrency = 8,
        [switch]$OnlyFailed,
        [switch]$StopOnError,
        [switch]$Yes,
        [int]$InstallTimeoutSec = 3600,
        [string]$PlanDir = '',
        [scriptblock]$HostRunner = $null
    )

    $dir = Get-BatPlanDirectory -Plan $Plan -PlanDir $PlanDir
    $selected = @($Plan.hosts | Where-Object {
            (Test-BatAllowedHost $_) -and ((-not $OnlyFailed) -or (Test-BatHostNeedsRerun $_))
        })

    $results = New-Object System.Collections.Generic.List[object]
    $resumed = 0

    $runOne = {
        param($HostEntry)
        $ip = [string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default '')
        $started = (Get-Date).ToString('o')
        if (-not (Test-BatAllowReinstall -HostEntry $HostEntry) -and -not $Yes) {
            return (New-BatFailedResult -Ip $ip -Code 'NEEDS_CONFIRMATION' -Reason '主机标记为不可重装，需显式 -Yes' -StartedAt $started)
        }
        try {
            if ($null -ne $HostRunner) {
                $output = @(& $HostRunner $HostEntry)
                return (ConvertTo-BatRunnerResult -Output $output -Ip $ip -StartedAt $started)
            }
            return (Invoke-BatHostPipeline -Plan $Plan -HostEntry $HostEntry -PlanDir $dir -Yes:$Yes -InstallTimeoutSec $InstallTimeoutSec)
        } catch {
            return (New-BatFailedResult -Ip $ip -Code '' -Reason (ConvertTo-BatRedactedMessage $_.Exception.Message) -StartedAt $started)
        }
    }

    if ($null -ne $HostRunner -or $Concurrency -le 1 -or $StopOnError) {
        $stop = $false
        foreach ($hostEntry in $selected) {
            if ($stop) { break }
            $result = & $runOne $hostEntry
            if ($null -eq $result) {
                $result = New-BatFailedResult -Ip ([string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')) -Code '' -Reason '执行器未返回结果'
            }
            $resumed++
            Apply-BatHostResult -Plan $Plan -Result $result -PlanDir $dir
            $results.Add($result)
            if ($StopOnError -and ([string]$result.State -like 'FAILED*')) { $stop = $true }
        }
    } else {
        # 并发：runspace 只执行流水线并返回结果；状态统一回主线程落库。
        $gated = New-Object System.Collections.Generic.List[object]
        $toRun = New-Object System.Collections.Generic.List[object]
        foreach ($hostEntry in $selected) {
            $ip = [string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')
            if (-not (Test-BatAllowReinstall -HostEntry $hostEntry) -and -not $Yes) {
                $gated.Add((New-BatFailedResult -Ip $ip -Code 'NEEDS_CONFIRMATION' -Reason '主机标记为不可重装，需显式 -Yes' -StartedAt ((Get-Date).ToString('o'))))
            } else {
                $toRun.Add($hostEntry)
            }
        }

        if ($toRun.Count -gt 0) {
            $projectRoot = $script:BatDeployProjectRoot
            $worker = {
                param($ProjectRoot, $PlanObject, $HostObject, $PlanDirectory, $TimeoutSec)
                . (Join-Path $ProjectRoot 'scripts/Bat-Common.ps1')
                Import-BatCommon -Root $ProjectRoot | Out-Null
                if (Get-Command Import-BatVendorLib -ErrorAction SilentlyContinue) {
                    try { Import-BatVendorLib -Root $ProjectRoot | Out-Null } catch { }
                }
                Invoke-BatHostPipeline -Plan $PlanObject -HostEntry $HostObject -PlanDir $PlanDirectory -InstallTimeoutSec $TimeoutSec
            }

            $pool = [runspacefactory]::CreateRunspacePool(1, $Concurrency)
            $pool.Open()
            $jobs = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($hostEntry in $toRun) {
                    $ps = [powershell]::Create()
                    $ps.RunspacePool = $pool
                    $null = $ps.AddScript($worker.ToString()).AddArgument($projectRoot).AddArgument($Plan).AddArgument($hostEntry).AddArgument($dir).AddArgument($InstallTimeoutSec)
                    $handle = $ps.BeginInvoke()
                    $jobs.Add([pscustomobject]@{ PowerShell = $ps; Handle = $handle; HostEntry = $hostEntry })
                }
                foreach ($job in $jobs) {
                    $ip = [string](Get-BatDeployProperty -Object $job.HostEntry -Name 'ip' -Default '')
                    try {
                        $output = @($job.PowerShell.EndInvoke($job.Handle))
                        $result = ConvertTo-BatRunnerResult -Output $output -Ip $ip -StartedAt ((Get-Date).ToString('o'))
                    } catch {
                        $result = New-BatFailedResult -Ip $ip -Code '' -Reason (ConvertTo-BatRedactedMessage $_.Exception.Message) -StartedAt ((Get-Date).ToString('o'))
                    } finally {
                        $job.PowerShell.Dispose()
                    }
                    $resumed++
                    Apply-BatHostResult -Plan $Plan -Result $result -PlanDir $dir
                    $results.Add($result)
                }
            } finally {
                $pool.Close()
                $pool.Dispose()
            }
        }

        foreach ($result in $gated) {
            $resumed++
            Apply-BatHostResult -Plan $Plan -Result $result -PlanDir $dir
            $results.Add($result)
        }
    }

    $status = Get-BatBatchStatus -Plan $Plan
    return [pscustomobject]@{
        Total    = $status.Total
        Done     = $status.Done
        Failed   = $status.Failed
        Skipped  = $status.Skipped
        Resumed  = $resumed
        Results  = $results.ToArray()
    }
}

function Invoke-BatCleanup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [switch]$Yes,
        [scriptblock]$HostRunner = $null
    )

    $hosts = @($Plan.hosts | Where-Object { Test-BatAllowedHost $_ })
    $results = New-Object System.Collections.Generic.List[object]
    $cleaned = 0
    $failed = 0

    foreach ($hostEntry in $hosts) {
        $ip = [string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')
        try {
            if ($null -ne $HostRunner) {
                & $HostRunner $hostEntry | Out-Null
            } else {
                Dismount-BatVirtualMedia -Slot 'CD'
                Dismount-BatVirtualMedia -Slot 'HD'
                $null = Invoke-BatBootOverrideReset
            }
            $cleaned++
            $results.Add([pscustomobject]@{ Ip = $ip; Ok = $true; Reason = '' })
        } catch {
            $failed++
            $results.Add([pscustomobject]@{
                    Ip     = $ip
                    Ok     = $false
                    Reason = (ConvertTo-BatRedactedMessage $_.Exception.Message)
                })
        }
    }

    return [pscustomobject]@{
        Cleaned = $cleaned
        Failed  = $failed
        Results = $results.ToArray()
    }
}
