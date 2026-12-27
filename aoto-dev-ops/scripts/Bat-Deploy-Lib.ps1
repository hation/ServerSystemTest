# 批量部署编排：逐台流水线、并发调度、状态落库、台账与清理。
# 共用函数（Bat-Common/Bat-Plan/Bat-Precheck/Bat-Raid/Bat-AnswerMedia/Bat-Media/Bat-Monitor）
# 由 Import-BatCommon 一并加载；本文件不自带 vendor 依赖。

$script:BatDeployProjectRoot = Split-Path -Parent $PSScriptRoot

# 查找 NFS 宿主 exe（Aoto-DevOps-Gui.exe，兼容旧名 AotoDevOpsGui.exe）：
# 显式传入且存在则用；否则依次在脚本目录（Batch-OSDeploy.ps1 所在目录）、scripts 目录、当前目录查找。
function Resolve-BatNfsHostExe {
    param(
        [string]$ExplicitPath = '',
        [string]$ProjectRoot = ''
    )
    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        if (Test-Path -LiteralPath $ExplicitPath -PathType Leaf) {
            return [System.IO.Path]::GetFullPath($ExplicitPath)
        }
    }

    $root = $ProjectRoot
    if ([string]::IsNullOrWhiteSpace($root)) { $root = $script:BatDeployProjectRoot }
    $searchDirs = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($root)) {
        $searchDirs.Add($root)
        $searchDirs.Add((Join-Path $root 'scripts'))
    }
    try {
        $cwd = (Get-Location).Path
        if (-not [string]::IsNullOrWhiteSpace($cwd)) { $searchDirs.Add($cwd) }
    } catch { }

    foreach ($dir in $searchDirs) {
        if ([string]::IsNullOrWhiteSpace($dir)) { continue }
        foreach ($name in @('Aoto-DevOps-Gui.exe', 'AotoDevOpsGui.exe')) {
            $candidate = Join-Path $dir $name
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                return [System.IO.Path]::GetFullPath($candidate)
            }
        }
    }
    return ''
}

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
    # JSON 形态：键名可带引号、值带引号（值内允许空格），先处理带引号值再走通用规则。
    $text = [regex]::Replace($text, '(?i)((?<![A-Za-z0-9_\-])(?:password|passwd|pwd|pass)["'']?\s*[:=]\s*")(?:[^"\\]|\\.)*(")', '$1***$2')
    $text = [regex]::Replace($text, '(?i)((?<![A-Za-z0-9_\-])(?:password|passwd|pwd|pass)["'']?\s*[:=]\s*'')(?:[^''\\]|\\.)*('')', '$1***$2')
    $text = [regex]::Replace($text, '(?i)((?<![A-Za-z0-9_\-])(?:password|passwd|pwd|pass)\s*[=:]\s*)\S+', '$1***')
    $text = [regex]::Replace($text, '([A-Za-z][A-Za-z0-9+.\-]*://[^:/@\s]+:)[^@/\s]+@', '$1***@')
    return $text
}

function ConvertTo-BatEvidenceText {
    # 证据统一为字符串：null -> ''；字符串原样；对象/字典压缩成单行 JSON。
    param($Evidence)
    if ($null -eq $Evidence) { return '' }
    if ($Evidence -is [string]) { return $Evidence }
    try { return ($Evidence | ConvertTo-Json -Compress -Depth 6) } catch { return [string]$Evidence }
}

function Set-BatPlanHostProperty {
    param(
        $HostEntry,
        [Parameter(Mandatory = $true)][string]$Name,
        $Value
    )
    if ($null -eq $HostEntry) { return }
    if ($HostEntry -is [System.Collections.IDictionary]) {
        $HostEntry[$Name] = $Value
        return
    }
    $HostEntry | Add-Member -MemberType NoteProperty -Name $Name -Value $Value -Force
}

function Write-BatDeployJournal {
    param(
        [Parameter(Mandatory = $true)][string]$PlanDir,
        [Parameter(Mandatory = $true)][string]$Ip,
        [Parameter(Mandatory = $true)][string]$State,
        [string]$Reason = '',
        [int]$Attempt = 0,
        [string]$StartedAt = '',
        [string]$FinishedAt = '',
        [string]$Evidence = ''
    )
    if (-not (Get-Command Add-BatJournal -ErrorAction SilentlyContinue)) { return }
    # 统一二次脱敏：即使调用方传入未脱敏文本，journal 也不落地明文口令。
    $safeState = ConvertTo-BatRedactedMessage ([string]$State)
    $safeReason = ConvertTo-BatRedactedMessage ([string]$Reason)
    $safeStartedAt = ConvertTo-BatRedactedMessage ([string]$StartedAt)
    $safeFinishedAt = ConvertTo-BatRedactedMessage ([string]$FinishedAt)
    $safeEvidence = ConvertTo-BatRedactedMessage ([string]$Evidence)
    $record = [pscustomobject]@{
        ts         = (Get-Date).ToString('o')
        ip         = $Ip
        state      = $safeState
        reason     = $safeReason
        attempt    = $Attempt
        startedAt  = $safeStartedAt
        finishedAt = $safeFinishedAt
        evidence   = $safeEvidence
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

    # 写入计划与 journal 前统一脱敏，避免上游漏脱敏时把口令带到落盘文件。
    $safeState = ConvertTo-BatRedactedMessage ([string]$Result.State)
    $safeReason = ConvertTo-BatRedactedMessage ([string]$Result.Reason)
    $safeStartedAt = ConvertTo-BatRedactedMessage ([string](Get-BatDeployProperty -Object $Result -Name 'StartedAt' -Default ''))
    $safeFinishedAt = ConvertTo-BatRedactedMessage ([string](Get-BatDeployProperty -Object $Result -Name 'FinishedAt' -Default ''))
    $safeEvidence = ConvertTo-BatRedactedMessage (ConvertTo-BatEvidenceText (Get-BatDeployProperty -Object $Result -Name 'Evidence' -Default $null))
    Set-BatPlanHostState -HostEntry $entry -State $safeState -Reason $safeReason
    # 运行证据与耗时同样落盘到计划，供 summary 与事后审计使用（Spec 5.9）。
    Set-BatPlanHostProperty -HostEntry $entry -Name 'startedAt' -Value $safeStartedAt
    Set-BatPlanHostProperty -HostEntry $entry -Name 'finishedAt' -Value $safeFinishedAt
    Set-BatPlanHostProperty -HostEntry $entry -Name 'evidence' -Value $safeEvidence
    $attempt = Add-BatHostAttempt -HostEntry $entry
    Write-BatDeployJournal -PlanDir $PlanDir -Ip ([string]$Result.Ip) -State $safeState -Reason $safeReason -Attempt $attempt `
        -StartedAt $safeStartedAt -FinishedAt $safeFinishedAt -Evidence $safeEvidence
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
        # -NoMemo：写前重读 ETag，缓存里的旧 ETag 会让 PATCH 必然 412。
        $getResp = Invoke-CurlRaw -Method 'GET' -Path $SystemPath -NoMemo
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
            # -NoMemo：412 说明 ETag 已被刷新，重取必须发真实请求，否则重试仍是同一个旧 ETag。
            $getResp2 = Invoke-CurlRaw -Method 'GET' -Path $SystemPath -NoMemo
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
        [int]$InstallTimeoutSec = 3600,
        [string]$NfsHostExe = ''
    )

    $dir = Get-BatPlanDirectory -Plan $Plan -PlanDir $PlanDir
    $ip = [string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default '')
    $started = (Get-Date).ToString('o')
    # 本次流水线对应的尝试序号：与 Apply-BatHostResult 的 Add-BatHostAttempt 结果一致，避免中间/最终记录不一致。
    $attempt = [int](Get-BatDeployProperty -Object $HostEntry -Name 'attempts' -Default 0) + 1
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

        # 3) 预检（完成后记录固件版本与虚拟介质槽位证据）
        $precheck = Invoke-BatPrecheck -HostEntry $HostEntry -Credential $bmcCredential -FirmwareConfig $Plan.firmware
        $slotIds = @(@($precheck.Slots) | ForEach-Object { [string](Get-BatDeployProperty -Object $_ -Name 'Id' -Default '') })
        $precheckEvidence = ('firmware={0};slots={1}' -f [string]$precheck.Firmware, ($slotIds -join ','))
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'PRECHECK' -Reason ([string]$precheck.Reason) -Attempt $attempt -Evidence $precheckEvidence
        if (-not $precheck.Ok) {
            # 先脱敏再解析 code，避免异常/预检文本把口令带进状态与汇总。
            $reasonText = ConvertTo-BatRedactedMessage ([string]$precheck.Reason)
            $code = 'PRECHECK_FAILED'
            $detail = $reasonText
            if ($reasonText -match '^([A-Z][A-Z0-9_]+):\s*(.*)$') {
                $code = $Matches[1]
                $detail = $Matches[2]
            }
            return New-BatFailedResult -Ip $ip -Code $code -Reason $detail -StartedAt $started
        }

        # 4) RAID（完成后记录 action/卷证据）
        $diskIndex = [int](Get-BatDeployProperty -Object $HostEntry -Name 'diskIndex' -Default 0)
        $raidResult = Invoke-BatRaidPrepare -Inventory $precheck.Storage -Config $Plan.raid -DiskIndex $diskIndex
        $raidEvidence = ('action={0};volume={1};level={2}' -f [string]$raidResult.Action, [string]$raidResult.VolumeId, [string]$raidResult.Level)
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'RAID' -Attempt $attempt -Evidence $raidEvidence

        # 5) 应答镜像
        $share = Get-BatDeployProperty -Object $Plan -Name 'share' -Default $null
        $sharePath = [string](Get-BatDeployProperty -Object $share -Name 'path' -Default '')
        if ([string]::IsNullOrWhiteSpace($sharePath)) {
            return New-BatFailedResult -Ip $ip -Code 'SHARE_NOT_CONFIGURED' -Reason 'share.path 为空' -StartedAt $started
        }
        $answerName = 'answer-{0}-{1}.img' -f ([string](Get-BatDeployProperty -Object $Plan -Name 'planId' -Default 'plan')), $ip
        $answerPath = Join-Path $sharePath $answerName
        $secrets = Read-BatSystemSecrets -Path ([string]$Plan.credentialsFile)
        # 单台生效模板：host.templateFile > plan.templateFile > 按 plan.os 解析 OS 默认模板（兼容缺模板字段旧计划）。
        # 模板解析/渲染异常由流水线外层 try/catch 转该主机 FAILED，不改变错误处理结构。
        $hostTemplateFile = [string](Get-BatDeployProperty -Object $HostEntry -Name 'templateFile' -Default '')
        if ([string]::IsNullOrWhiteSpace($hostTemplateFile)) {
            $hostTemplateFile = [string](Get-BatDeployProperty -Object $Plan -Name 'templateFile' -Default '')
        }
        if ([string]::IsNullOrWhiteSpace($hostTemplateFile) -and (Get-Command Resolve-BatTemplate -ErrorAction SilentlyContinue)) {
            $hostTemplateFile = [string](Resolve-BatTemplate -Os ([string]$Plan.os) -Name '').Path
        }
        if (-not [string]::IsNullOrWhiteSpace($hostTemplateFile)) {
            New-BatAnswerImage -Os ([string]$Plan.os) -Path $answerPath -HostConfig $HostEntry -Secrets $secrets -TemplatePath $hostTemplateFile
        } else {
            # 模板系统未加载（如仅 dot-source 本模块的测试上下文）时保持旧调用形态，不传模板参数。
            New-BatAnswerImage -Os ([string]$Plan.os) -Path $answerPath -HostConfig $HostEntry -Secrets $secrets
        }
        Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'ANSWER' -Attempt $attempt -Evidence ('answer={0}' -f $answerName)

        # 6) 虚拟介质（按品牌能力选择 SMB 或 NFS 后端）
        $unc = [string](Get-BatDeployProperty -Object $share -Name 'unc' -Default '')
        $mediaBackend = [string](Get-BatDeployProperty -Object $precheck -Name 'MediaBackend' -Default '')
        if ([string]::IsNullOrWhiteSpace($mediaBackend)) { $mediaBackend = 'smb' }
        $mediaBackend = $mediaBackend.Trim().ToLowerInvariant()
        Write-BatLog -Message ("介质后端：{0}（品牌 {1}）" -f $mediaBackend, [string](Get-BatDeployProperty -Object $precheck -Name 'Brand' -Default ''))

        $cdName = Split-Path -Leaf ([string]$Plan.iso)
        $mounted = New-Object System.Collections.Generic.List[string]
        $nfsHostProcess = $null
        $nfsCdSlot = $null
        $nfsHdSlot = $null
        $nfsMountedSlots = New-Object System.Collections.Generic.List[object]
        $nfsPreserveMedia = $false
        try {
            if ($mediaBackend -eq 'nfs') {
                $resolvedNfsHostExe = Resolve-BatNfsHostExe -ExplicitPath $NfsHostExe
                if ([string]::IsNullOrWhiteSpace($resolvedNfsHostExe)) {
                    return New-BatFailedResult -Ip $ip -Code 'NFS_HOST_MISSING' -Reason '未找到 NFS 宿主程序（请传 -NfsHostExe 或确保 Aoto-DevOps-Gui.exe 位于脚本目录）' -StartedAt $started
                }
                $shareName = Get-BatShareNameFromUnc -Unc $unc
                $serverIp = Get-BatShareServerFromUnc -Unc $unc
                if ([string]::IsNullOrWhiteSpace($serverIp)) {
                    if (Get-Command Get-BatShareServerAddress -ErrorAction SilentlyContinue) {
                        $serverIp = [string](Get-BatShareServerAddress)
                    }
                }
                if ([string]::IsNullOrWhiteSpace($serverIp)) {
                    return New-BatFailedResult -Ip $ip -Code 'SHARE_NOT_CONFIGURED' -Reason '无法确定共享主机地址' -StartedAt $started
                }
                $nfsCdSlot = @(@($precheck.Slots) | Where-Object { $null -ne $_ -and [string](Get-BatDeployProperty -Object $_ -Name 'Role' -Default '') -ieq 'CD' } | Select-Object -First 1)
                $nfsHdSlot = @(@($precheck.Slots) | Where-Object { $null -ne $_ -and [string](Get-BatDeployProperty -Object $_ -Name 'Role' -Default '') -ieq 'HD' } | Select-Object -First 1)
                if ($nfsCdSlot.Count -eq 0 -or $nfsHdSlot.Count -eq 0) {
                    return New-BatFailedResult -Ip $ip -Code 'MEDIA_MOUNT_FAILED' -Reason '缺少 CD/HD 虚拟介质槽位' -StartedAt $started
                }
                $nfsCdSlot = $nfsCdSlot[0]
                $nfsHdSlot = $nfsHdSlot[0]
                $readyFile = Join-Path $dir ("nfs-ready-{0}.json" -f $ip)
                $logFile = Join-Path $dir ("nfs-{0}.log" -f $ip)
                Write-BatLog -Message ("启动 NFS 宿主：根={0}，导出={1}，允许来源={2}，绑定={3}" -f $sharePath, $shareName, $ip, $serverIp)
                $nfsHost = $null
                try {
                    $nfsHost = Start-BatNfsHost -ExePath $resolvedNfsHostExe -Root $sharePath -Export $shareName -AllowIp $ip -BindIp $serverIp -ReadyFile $readyFile -LogFile $logFile
                } catch {
                    return New-BatFailedResult -Ip $ip -Code 'NFS_HOST_START_FAILED' -Reason (ConvertTo-BatRedactedMessage $_.Exception.Message) -StartedAt $started
                }
                $nfsHostProcess = $nfsHost.Process
                Write-BatLog -Message ("NFS 宿主已就绪：槽位 CD={0}，HD={1}" -f `
                        [string](Get-BatDeployProperty -Object $nfsCdSlot -Name 'Id' -Default ''), `
                        [string](Get-BatDeployProperty -Object $nfsHdSlot -Name 'Id' -Default ''))
                try {
                    $cdUri = New-BatNfsUri -Server $serverIp -Export $shareName -FileName $cdName
                    $hdUri = New-BatNfsUri -Server $serverIp -Export $shareName -FileName $answerName
                } catch {
                    return New-BatFailedResult -Ip $ip -Code 'MEDIA_MOUNT_FAILED' -Reason (ConvertTo-BatRedactedMessage $_.Exception.Message) -StartedAt $started
                }
                try {
                    Mount-BatVirtualMedia -Slot 'CD' -ImageUri $cdUri `
                        -SlotId ([string](Get-BatDeployProperty -Object $nfsCdSlot -Name 'Id' -Default '')) `
                        -SlotPath ([string](Get-BatDeployProperty -Object $nfsCdSlot -Name 'Path' -Default '')) `
                        -ActionPath ([string](Get-BatDeployProperty -Object $nfsCdSlot -Name 'InsertAction' -Default '')) `
                        -EjectActionPath ([string](Get-BatDeployProperty -Object $nfsCdSlot -Name 'EjectAction' -Default '')) `
                        -Backend 'nfs'
                    $mounted.Add('CD')
                    $nfsMountedSlots.Add([pscustomobject]@{ Role = 'CD'; Slot = $nfsCdSlot })
                    Mount-BatVirtualMedia -Slot 'HD' -ImageUri $hdUri `
                        -SlotId ([string](Get-BatDeployProperty -Object $nfsHdSlot -Name 'Id' -Default '')) `
                        -SlotPath ([string](Get-BatDeployProperty -Object $nfsHdSlot -Name 'Path' -Default '')) `
                        -ActionPath ([string](Get-BatDeployProperty -Object $nfsHdSlot -Name 'InsertAction' -Default '')) `
                        -EjectActionPath ([string](Get-BatDeployProperty -Object $nfsHdSlot -Name 'EjectAction' -Default '')) `
                        -Backend 'nfs'
                    $mounted.Add('HD')
                    $nfsMountedSlots.Add([pscustomobject]@{ Role = 'HD'; Slot = $nfsHdSlot })
                } catch {
                    $msg = ConvertTo-BatRedactedMessage $_.Exception.Message
                    for ($i = $nfsMountedSlots.Count - 1; $i -ge 0; $i--) {
                        $entry = $nfsMountedSlots[$i]
                        $role = [string]$entry.Role
                        $slotInfo = $entry.Slot
                        try {
                            Dismount-BatVirtualMedia -Slot $role `
                                -SlotId ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Id' -Default '')) `
                                -SlotPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Path' -Default '')) `
                                -ActionPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'EjectAction' -Default '')) `
                                -Backend 'nfs'
                        } catch {
                            Write-BatLog -Level 'WARN' -Message ("挂载失败后卸载 {0} 失败：{1}" -f $role, (ConvertTo-BatRedactedMessage $_.Exception.Message))
                        }
                    }
                    $nfsMountedSlots.Clear()
                    return New-BatFailedResult -Ip $ip -Code 'MEDIA_MOUNT_FAILED' -Reason $msg -StartedAt $started
                }
            } else {
                $shareName = Get-BatShareNameFromUnc -Unc $unc
                $serverIp = Get-BatShareServerFromUnc -Unc $unc
                $shareCred = $null
                if ($credentials -is [System.Collections.IDictionary]) { $shareCred = $credentials['share'] }
                if ($null -eq $shareCred) {
                    return New-BatFailedResult -Ip $ip -Code 'CREDENTIAL_MISSING' -Reason '缺少 share 凭据条目' -StartedAt $started
                }
                $shareUser = [string](Get-BatDeployProperty -Object $shareCred -Name 'user' -Default '')
                $sharePass = [string](Get-BatDeployProperty -Object $shareCred -Name 'pass' -Default '')
                # Initialize-BatShare 返回的 UNC 才反映真实共享主机；share.unc 为空时用它兜底，
                # 仍解析不出主机则回退本机默认地址，最后仍为空才判 SHARE_NOT_CONFIGURED。
                $resolvedUnc = [string](Initialize-BatShare -Path $sharePath -ShareName $shareName -User $shareUser -Password $sharePass -ServerIp $serverIp)
                if (-not [string]::IsNullOrWhiteSpace($resolvedUnc)) { $unc = $resolvedUnc }
                $shareName = Get-BatShareNameFromUnc -Unc $unc
                $serverIp = Get-BatShareServerFromUnc -Unc $unc
                if ([string]::IsNullOrWhiteSpace($serverIp)) {
                    if (Get-Command Get-BatShareServerAddress -ErrorAction SilentlyContinue) {
                        $serverIp = [string](Get-BatShareServerAddress)
                    }
                }
                if ([string]::IsNullOrWhiteSpace($serverIp)) {
                    return New-BatFailedResult -Ip $ip -Code 'SHARE_NOT_CONFIGURED' -Reason '无法确定共享主机地址' -StartedAt $started
                }

                $cdUri = New-BatCifsUri -User $shareUser -Password $sharePass -Server $serverIp -Share $shareName -FileName $cdName
                $hdUri = New-BatCifsUri -User $shareUser -Password $sharePass -Server $serverIp -Share $shareName -FileName $answerName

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
            }
            Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'MEDIA' -Attempt $attempt -Evidence ('mounted={0};iso={1}' -f ((@($mounted)) -join ','), [string]$Plan.iso)

            # 7) 启动与等待
            $precheckBrand = [string](Get-BatDeployProperty -Object $precheck -Name 'Brand' -Default '')
            # XorcoreBMC 无 BootProgress：必须在 Start-BatInstall 启动主机之前预读 AuditLog 建立基线，
            # 否则第 1 次启动的 BIOS POST complete 会被并入基线，之后最多只计到 1 条新事件导致误 TIMEOUT。
            # 非 Xorcore 品牌不预读（保持既有行为与请求次数）。
            $auditBaseline = $null
            if ($precheckBrand.Trim() -ieq 'XorcoreBMC') {
                $preStartSnapshot = Get-BatAuditLogSnapshot -MaxEntries 20
                if ($preStartSnapshot.Ok) {
                    $auditBaseline = New-BatAuditLogBaseline -Snapshot $preStartSnapshot
                    Write-BatLog -Message ("安装启动前 AuditLog 基线已建立：{0} 条，最大 EventTimestamp={1}" -f @($preStartSnapshot.Entries).Count, [string]$auditBaseline.MaxTimestamp)
                } else {
                    Write-BatLog -Level 'WARN' -Message '安装启动前读取 AuditLog 建立基线失败（等待阶段将继续重试建立基线；若第 1 次启动的 BIOS POST complete 在基线建立前产生可能漏计导致超时）'
                }
            }
            Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'START' -Attempt $attempt
            Start-BatInstall -BootMode 'UEFI'
            Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'WAIT' -Attempt $attempt
            $wait = Wait-BatInstallComplete -TimeoutSec $InstallTimeoutSec -Brand $precheckBrand -AuditBaseline $auditBaseline
            if (-not $wait.Ok) {
                # 超时保留介质与引导设置，便于现场排查（不自动卸载）。
                if ($mediaBackend -eq 'nfs') { $nfsPreserveMedia = $true }
                $code = [string]$wait.Reason
                if ([string]::IsNullOrWhiteSpace($code)) { $code = 'TIMEOUT' }
                return New-BatFailedResult -Ip $ip -Code $code -Reason '等待安装完成超时' -StartedAt $started -Evidence $wait.Evidence
            }

            # 8) 收尾（失败仅告警，记录卸载结果作为证据）
            $dismounted = New-Object System.Collections.Generic.List[string]
            $dismountFailed = New-Object System.Collections.Generic.List[string]
            foreach ($slot in @('CD', 'HD')) {
                if ($mediaBackend -eq 'nfs') {
                    $slotInfo = $nfsHdSlot
                    if ($slot -eq 'CD') { $slotInfo = $nfsCdSlot }
                    try {
                        Dismount-BatVirtualMedia -Slot $slot `
                            -SlotId ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Id' -Default '')) `
                            -SlotPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Path' -Default '')) `
                            -ActionPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'EjectAction' -Default '')) `
                            -Backend 'nfs'
                        $dismounted.Add($slot)
                    } catch {
                        $dismountFailed.Add($slot)
                        Write-BatLog -Level 'WARN' -Message ("收尾卸载 {0} 失败：{1}" -f $slot, (ConvertTo-BatRedactedMessage $_.Exception.Message))
                    }
                } else {
                    try { Dismount-BatVirtualMedia -Slot $slot; $dismounted.Add($slot) } catch {
                        $dismountFailed.Add($slot)
                        Write-BatLog -Level 'WARN' -Message ("收尾卸载 {0} 失败：{1}" -f $slot, (ConvertTo-BatRedactedMessage $_.Exception.Message))
                    }
                }
            }
            # 收尾已尝试卸载所有槽位（无论成功失败），finally 不再重复回滚。
            $nfsMountedSlots.Clear()
            $null = Invoke-BatBootOverrideReset
            Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'CLEANUP' -Attempt $attempt -Evidence ('dismounted={0};failed={1}' -f ($dismounted -join ','), ($dismountFailed -join ','))

            $result.State = 'DONE_UNVERIFIED'
            $result.Evidence = $wait.Evidence
            $result.FinishedAt = (Get-Date).ToString('o')
            return $result
        } finally {
            # NFS 挂载成功后若后续步骤异常，先尽量回滚已挂载槽位（等待超时保留介质的语义除外）。
            if ($mediaBackend -eq 'nfs' -and -not $nfsPreserveMedia -and $nfsMountedSlots.Count -gt 0) {
                for ($i = $nfsMountedSlots.Count - 1; $i -ge 0; $i--) {
                    $entry = $nfsMountedSlots[$i]
                    $role = [string]$entry.Role
                    $slotInfo = $entry.Slot
                    try {
                        Dismount-BatVirtualMedia -Slot $role `
                            -SlotId ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Id' -Default '')) `
                            -SlotPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Path' -Default '')) `
                            -ActionPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'EjectAction' -Default '')) `
                            -Backend 'nfs'
                        Write-BatLog -Level 'WARN' -Message ("异常收尾已回滚虚拟介质：槽位 {0}" -f $role)
                    } catch {
                        Write-BatLog -Level 'WARN' -Message ("异常收尾回滚 {0} 失败：{1}" -f $role, (ConvertTo-BatRedactedMessage $_.Exception.Message))
                    }
                }
                $nfsMountedSlots.Clear()
            }
            if ($null -ne $nfsHostProcess) {
                Stop-BatNfsHost -Process $nfsHostProcess
                Write-BatLog -Message ("NFS 宿主已停止：PID={0}" -f [string](Get-BatDeployProperty -Object $nfsHostProcess -Name 'Id' -Default ''))
            }
        }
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
        # 并发路径下 worker 自带真实 StartedAt/FinishedAt，优先保留，主线程不再用 Get-Date 统一覆盖。
        $candidateStarted = [string](Get-BatDeployProperty -Object $candidate -Name 'StartedAt' -Default '')
        $candidateFinished = [string](Get-BatDeployProperty -Object $candidate -Name 'FinishedAt' -Default '')
        if ([string]::IsNullOrWhiteSpace($candidateStarted)) { $candidateStarted = $StartedAt }
        if ([string]::IsNullOrWhiteSpace($candidateFinished)) { $candidateFinished = (Get-Date).ToString('o') }
        return New-BatHostResult -Ip $Ip -State ([string]$candidate.State) `
            -Reason ([string](Get-BatDeployProperty -Object $candidate -Name 'Reason' -Default '')) `
            -StartedAt $candidateStarted -FinishedAt $candidateFinished `
            -Evidence (Get-BatDeployProperty -Object $candidate -Name 'Evidence' -Default $null) -Attempts 1
    }
    return New-BatHostResult -Ip $Ip -State 'FAILED(NO_RESULT)' -Reason '执行器未返回结果' -StartedAt $StartedAt -FinishedAt ((Get-Date).ToString('o')) -Attempts 1
}

# 单台 worker：runspace 与测试都调用它，保证 -Yes 等参数原样转发。
function Invoke-BatHostWorker {
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [Parameter(Mandatory = $true)]$HostEntry,
        [string]$PlanDir = '',
        [switch]$Yes,
        [int]$InstallTimeoutSec = 3600,
        [string]$NfsHostExe = ''
    )
    return Invoke-BatHostPipeline -Plan $Plan -HostEntry $HostEntry -PlanDir $PlanDir -Yes:$Yes -InstallTimeoutSec $InstallTimeoutSec -NfsHostExe $NfsHostExe
}

# 空输出槽位的哨兵：worker 未返回任何对象时仍占位，保证结果长度等于输入长度。
# 状态带 NO_RESULT code，与顺序路径 ConvertTo-BatRunnerResult 的 FAILED(NO_RESULT) 一致。
function New-BatEmptyWorkResult {
    return [pscustomobject]@{ State = 'FAILED(NO_RESULT)'; Reason = 'NO_RESULT' }
}

# 单台 worker 异常的占位结果：保持槽位，避免整批丢弃已成功结果。
# 注意：$SlotIndex 是输入中的槽位下标，不是真实 IP；Ip 字段仅作占位，
# 调用方（Invoke-BatInstall）会用真实主机 IP 覆盖，切勿把它当作可路由地址。
function New-BatWorkerErrorResult {
    param(
        [int]$SlotIndex,
        [AllowEmptyString()][string]$Message = ''
    )
    $safe = ConvertTo-BatRedactedMessage $Message
    if ([string]::IsNullOrWhiteSpace($safe)) { $safe = 'worker 执行失败' }
    return [pscustomobject]@{
        Ip     = [string]$SlotIndex
        State  = 'FAILED(WORKER_ERROR)'
        Reason = ('WORKER_ERROR: {0}' -f $safe)
    }
}

# 并行辅助：Items 逐项交给 WorkerScript，当前项作为最后一个参数传入，
# 结果保持与 Items 相同的顺序；Concurrency <= 1 时退化为顺序执行。
# 每个槽位独立隔离：单台异常写入 WORKER_ERROR 占位、空输出写入 NO_RESULT 哨兵，
# 都不影响其他槽位，且异常路径同样 Dispose 该 job。
function Invoke-BatParallelWork {
    param(
        [AllowNull()][object[]]$Items,
        [Parameter(Mandatory = $true)][scriptblock]$WorkerScript,
        [object[]]$WorkerArgs = @(),
        [int]$Concurrency = 8
    )

    $list = @(@($Items) | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { return @() }
    if ($Concurrency -le 1 -or $list.Count -eq 1) {
        $ordered = New-Object 'object[]' $list.Count
        for ($i = 0; $i -lt $list.Count; $i++) {
            try {
                # 必须用变量 splatting 逐位绑定；@(...) 只是数组表达式，会把整个数组塞给第一个位置参数。
                $callArgs = @(@($WorkerArgs) + @($list[$i]))
                $output = @(& $WorkerScript @callArgs)
                if ($output.Count -eq 0) {
                    $ordered[$i] = New-BatEmptyWorkResult
                } elseif ($output.Count -eq 1) {
                    $ordered[$i] = $output[0]
                } else {
                    $ordered[$i] = $output
                }
            } catch {
                $ordered[$i] = New-BatWorkerErrorResult -SlotIndex $i -Message $_.Exception.Message
            }
        }
        return $ordered
    }

    $pool = $null
    $jobs = New-Object System.Collections.Generic.List[object]
    try {
        $pool = [runspacefactory]::CreateRunspacePool(1, $Concurrency)
        $pool.Open()
        foreach ($item in $list) {
            $ps = [powershell]::Create()
            try {
                $ps.RunspacePool = $pool
                $null = $ps.AddScript([string]$WorkerScript)
                foreach ($arg in @(@($WorkerArgs) + @($item))) { $null = $ps.AddArgument($arg) }
                $handle = $ps.BeginInvoke()
                $jobs.Add([pscustomobject]@{ PowerShell = $ps; Handle = $handle; Index = $jobs.Count })
            } catch {
                # BeginInvoke/AddArgument 失败时，本 job 尚未登记，需就地释放，避免泄漏 runspace。
                try { $ps.Dispose() } catch { }
                throw
            }
        }

        $ordered = New-Object 'object[]' $list.Count
        foreach ($job in $jobs) {
            # 每个 job 单独 try/catch：单台异常只影响自己的槽位，其他结果照常返回。
            try {
                $output = @($job.PowerShell.EndInvoke($job.Handle))
                if ($output.Count -eq 0) {
                    $ordered[$job.Index] = New-BatEmptyWorkResult
                } elseif ($output.Count -eq 1) {
                    $ordered[$job.Index] = $output[0]
                } else {
                    $ordered[$job.Index] = $output
                }
            } catch {
                $ordered[$job.Index] = New-BatWorkerErrorResult -SlotIndex $job.Index -Message $_.Exception.Message
            } finally {
                if ($null -ne $job.PowerShell) {
                    try { $job.PowerShell.Dispose() } catch { }
                }
            }
        }
        return $ordered
    } finally {
        # 兜底释放：BeginInvoke 循环中途失败时，已登记但尚未 EndInvoke 的 job 也要回收。
        foreach ($job in $jobs) {
            if ($null -ne $job.PowerShell) {
                try { $job.PowerShell.Dispose() } catch { }
            }
        }
        if ($null -ne $pool) {
            try { $pool.Close() } catch { }
            try { $pool.Dispose() } catch { }
        }
    }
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
        [string]$NfsHostExe = '',
        [scriptblock]$HostRunner = $null
    )

    $dir = Get-BatPlanDirectory -Plan $Plan -PlanDir $PlanDir
    $selected = @($Plan.hosts | Where-Object {
            (Test-BatAllowedHost $_) -and ((-not $OnlyFailed) -or (Test-BatHostNeedsRerun $_))
        })

    $results = New-Object System.Collections.Generic.List[object]
    $resumed = 0

    $newGateResult = {
        param($HostEntry)
        New-BatFailedResult -Ip ([string](Get-BatDeployProperty -Object $HostEntry -Name 'ip' -Default '')) -Code 'NEEDS_CONFIRMATION' -Reason '主机标记为不可重装，需显式 -Yes' -StartedAt ((Get-Date).ToString('o'))
    }

    if ($null -ne $HostRunner -or $Concurrency -le 1 -or $StopOnError) {
        $stop = $false
        foreach ($hostEntry in $selected) {
            if ($stop) { break }
            $ip = [string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')
            $started = (Get-Date).ToString('o')

            if (-not (Test-BatAllowReinstall -HostEntry $hostEntry) -and -not $Yes) {
                # 闸门拒绝不进入执行，也不计入 Resumed。
                $result = & $newGateResult $hostEntry
            } else {
                $resumed++
                try {
                    if ($null -ne $HostRunner) {
                        $output = @(& $HostRunner $hostEntry)
                        $result = ConvertTo-BatRunnerResult -Output $output -Ip $ip -StartedAt $started
                    } else {
                        $result = Invoke-BatHostWorker -Plan $Plan -HostEntry $hostEntry -PlanDir $dir -Yes:$Yes -InstallTimeoutSec $InstallTimeoutSec -NfsHostExe $NfsHostExe
                    }
                } catch {
                    $result = New-BatFailedResult -Ip $ip -Code '' -Reason (ConvertTo-BatRedactedMessage $_.Exception.Message) -StartedAt $started
                }
            }
            if ($null -eq $result) {
                $result = New-BatFailedResult -Ip $ip -Code 'NO_RESULT' -Reason '执行器未返回结果' -StartedAt $started
            }
            Apply-BatHostResult -Plan $Plan -Result $result -PlanDir $dir
            $results.Add($result)
            if ($StopOnError -and ([string]$result.State -like 'FAILED*')) { $stop = $true }
        }
    } else {
        # 并发：runspace 只执行 worker 并返回结果；状态统一回主线程落库。
        # 按计划中的选中顺序建立槽位：闸门结果与执行结果都回填到自己的索引，
        # 最终 Results 顺序与 Plan.hosts（allowed）保持一致。
        $selectedList = @($selected)
        $slots = New-Object 'object[]' $selectedList.Count
        $toRun = New-Object System.Collections.Generic.List[object]
        for ($i = 0; $i -lt $selectedList.Count; $i++) {
            $hostEntry = $selectedList[$i]
            if (-not (Test-BatAllowReinstall -HostEntry $hostEntry) -and -not $Yes) {
                # 闸门拒绝不进入执行，也不计入 Resumed。
                $slots[$i] = & $newGateResult $hostEntry
            } else {
                $toRun.Add([pscustomobject]@{ Index = $i; Host = $hostEntry })
            }
        }

        if ($toRun.Count -gt 0) {
            $projectRoot = $script:BatDeployProjectRoot
            $worker = {
                param($ProjectRoot, $PlanObject, $PlanDirectory, $YesFlag, $TimeoutSec, $NfsHostExePath, $HostObject)
                . (Join-Path $ProjectRoot 'scripts/Bat-Common.ps1')
                Import-BatCommon -Root $ProjectRoot | Out-Null
                if (Get-Command Import-BatVendorLib -ErrorAction SilentlyContinue) {
                    try { Import-BatVendorLib -Root $ProjectRoot | Out-Null } catch { }
                }
                Invoke-BatHostWorker -Plan $PlanObject -HostEntry $HostObject -PlanDir $PlanDirectory -Yes:$YesFlag -InstallTimeoutSec $TimeoutSec -NfsHostExe $NfsHostExePath
            }

            $runItems = @($toRun | ForEach-Object { $_.Host })
            $outputs = @()
            $parallelError = ''
            try {
                $outputs = @(Invoke-BatParallelWork -Items $runItems -WorkerScript $worker -WorkerArgs @($projectRoot, $Plan, $dir, [bool]$Yes, $InstallTimeoutSec, $NfsHostExe) -Concurrency $Concurrency)
            } catch {
                $parallelError = ConvertTo-BatRedactedMessage $_.Exception.Message
            }

            for ($j = 0; $j -lt $toRun.Count; $j++) {
                $hostEntry = $toRun[$j].Host
                $slotIndex = [int]$toRun[$j].Index
                $ip = [string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')
                if ($j -lt $outputs.Count) {
                    # 时间戳以 worker 返回为准（ConvertTo-BatRunnerResult 优先保留自带 StartedAt/FinishedAt）。
                    $result = ConvertTo-BatRunnerResult -Output @($outputs[$j]) -Ip $ip -StartedAt ''
                } else {
                    $reason = '并发执行未返回结果'
                    if (-not [string]::IsNullOrWhiteSpace($parallelError)) { $reason = $parallelError }
                    $result = New-BatFailedResult -Ip $ip -Code 'PARALLEL_FAILED' -Reason $reason -StartedAt ((Get-Date).ToString('o'))
                }
                $resumed++
                $slots[$slotIndex] = $result
            }
        }

        for ($i = 0; $i -lt $selectedList.Count; $i++) {
            $result = $slots[$i]
            if ($null -eq $result) { continue }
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

# 断开 BMC 会话：vendor 未提供 Disconnect-HDM，因此清空与 Connect-HDM 一致的
# 会话状态变量（Base/BaseUser/BasePass/RfRes/Token/AuthMode），避免下一台复用上一台凭据。
function Disconnect-BatSession {
    if (Get-Command Disconnect-HDM -ErrorAction SilentlyContinue) {
        try {
            Disconnect-HDM
            return
        } catch {
            Write-BatLog -Level 'WARN' -Message ('断开 BMC 会话失败：{0}' -f (ConvertTo-BatRedactedMessage $_.Exception.Message))
            return
        }
    }
    foreach ($name in @('Base', 'BaseUser', 'BasePass', 'RfRes', 'Token', 'AuthMode')) {
        try { Set-Variable -Name ('script:' + $name) -Value $null -ErrorAction Stop } catch { }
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
    $dir = Get-BatPlanDirectory -Plan $Plan

    $share = Get-BatDeployProperty -Object $Plan -Name 'share' -Default $null
    $sharePath = [string](Get-BatDeployProperty -Object $share -Name 'path' -Default '')
    $planId = [string](Get-BatDeployProperty -Object $Plan -Name 'planId' -Default 'plan')

    # 凭据只读取一次；读取失败仍然逐台记录失败，而不是整批崩溃。
    $credentials = $null
    $credentialsError = ''
    if ($null -eq $HostRunner) {
        $credPath = [string](Get-BatDeployProperty -Object $Plan -Name 'credentialsFile' -Default '')
        try {
            $credentials = Read-BatCredentials -Path $credPath
        } catch {
            $credentialsError = ConvertTo-BatRedactedMessage $_.Exception.Message
        }
    }

    foreach ($hostEntry in $hosts) {
        $ip = [string](Get-BatDeployProperty -Object $hostEntry -Name 'ip' -Default '')
        $attempt = Add-BatHostAttempt -HostEntry $hostEntry

        # 应答盘含系统口令：无论 BMC 清理成败都尽力删除；失败仅告警。ISO 不在此处删除。
        if (-not [string]::IsNullOrWhiteSpace($sharePath)) {
            $answerPath = Join-Path $sharePath ('answer-{0}-{1}.img' -f $planId, $ip)
            if (Test-Path -LiteralPath $answerPath -PathType Leaf) {
                try {
                    Remove-Item -LiteralPath $answerPath -Force
                } catch {
                    Write-BatLog -Level 'WARN' -Message ("删除应答盘失败：{0}（{1}）" -f $answerPath, (ConvertTo-BatRedactedMessage $_.Exception.Message))
                }
            }
        }

        try {
            if ($null -ne $HostRunner) {
                & $HostRunner $hostEntry | Out-Null
            } else {
                if ($null -eq $credentials) {
                    throw ('CREDENTIAL_MISSING: 无法读取凭据文件：{0}' -f $credentialsError)
                }
                $ref = [string](Get-BatDeployProperty -Object $hostEntry -Name 'bmcCredRef' -Default '')
                if ([string]::IsNullOrWhiteSpace($ref)) { $ref = $ip }
                if (-not $credentials.ContainsKey($ref)) {
                    throw ('CREDENTIAL_MISSING: 凭据文件缺少条目 {0}' -f $ref)
                }
                $cred = $credentials[$ref]
                $user = [string](Get-BatDeployProperty -Object $cred -Name 'user' -Default '')
                $pass = [string](Get-BatDeployProperty -Object $cred -Name 'pass' -Default '')
                try {
                    Connect-HDM -Base $ip -User $user -Pass $pass -NoSessionCache -NonInteractive -Quiet
                    $brandName = ''
                    if (Get-Command Get-RfCurrentBrandName -ErrorAction SilentlyContinue) {
                        try { $brandName = [string](Get-RfCurrentBrandName) } catch { $brandName = '' }
                    }
                    $mediaBackend = 'smb'
                    $slotMatch = 'id'
                    if (Get-Command Get-BatBrandCapabilities -ErrorAction SilentlyContinue) {
                        $capabilities = Get-BatBrandCapabilities -BrandName $brandName
                        $mediaBackend = [string]$capabilities.MediaBackend
                        $slotMatch = [string]$capabilities.SlotMatch
                    }
                    if ($mediaBackend -ieq 'nfs') {
                        # 清理容错：只枚举实际存在的 CD/USBStick 槽位逐个 Eject，缺一个角色不影响已存在槽位卸载。
                        $slots = @(Get-BatVirtualMediaSlots -SlotMatch $slotMatch -AllowPartial)
                        $slotErrors = New-Object System.Collections.Generic.List[string]
                        if ($slots.Count -eq 0) {
                            $slotErrors.Add('未发现 CD/HD 虚拟介质槽位')
                        }
                        foreach ($slotInfo in $slots) {
                            $role = [string](Get-BatDeployProperty -Object $slotInfo -Name 'Role' -Default '')
                            try {
                                Dismount-BatVirtualMedia -Slot $role `
                                    -SlotId ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Id' -Default '')) `
                                    -SlotPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'Path' -Default '')) `
                                    -ActionPath ([string](Get-BatDeployProperty -Object $slotInfo -Name 'EjectAction' -Default '')) `
                                    -Backend 'nfs'
                            } catch {
                                $slotErrors.Add(("{0}: {1}" -f $role, (ConvertTo-BatRedactedMessage $_.Exception.Message)))
                            }
                        }
                        # 单槽失败不阻断后续槽位与引导回落清理；全部尝试后再汇总失败。
                        $null = Invoke-BatBootOverrideReset
                        if ($slotErrors.Count -gt 0) {
                            throw ('收尾卸载失败：{0}' -f ($slotErrors -join '；'))
                        }
                    } else {
                        Dismount-BatVirtualMedia -Slot 'CD'
                        Dismount-BatVirtualMedia -Slot 'HD'
                        $null = Invoke-BatBootOverrideReset
                    }
                } finally {
                    Disconnect-BatSession
                }
            }
            $cleaned++
            Write-BatDeployJournal -PlanDir $dir -Ip $ip -State 'CLEANED' -Reason '' -Attempt $attempt
            $results.Add([pscustomobject]@{ Ip = $ip; Ok = $true; State = 'CLEANED'; Reason = '' })
        } catch {
            $failed++
            $reason = ConvertTo-BatRedactedMessage $_.Exception.Message
            $state = 'FAILED(CLEANUP_FAILED)'
            if ($reason -match '^([A-Z][A-Z0-9_]+):') { $state = 'FAILED({0})' -f $Matches[1] }
            Write-BatDeployJournal -PlanDir $dir -Ip $ip -State $state -Reason $reason -Attempt $attempt
            $results.Add([pscustomobject]@{
                    Ip     = $ip
                    Ok     = $false
                    State  = $state
                    Reason = $reason
                })
        }
    }

    return [pscustomobject]@{
        Cleaned = $cleaned
        Failed  = $failed
        Results = $results.ToArray()
    }
}
