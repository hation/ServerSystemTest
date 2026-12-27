# scripts/Bat-Monitor.ps1
# 启动与安装监控：设置一次性 CD 引导、强制重启、采集 BMC 证据并判定安装完成，
# 以及 JSONL 台账的并发安全追加与容错读取。
# 依赖：Bat-Common 的 Write-BatLog；Redfish 调用 Invoke-CurlRaw/Get-Rf/Post-Rf 由 vendor 库提供
# （测试中由本文件之外的桩覆盖，不连接真实 BMC）。

# 设置一次性从 CD 引导并强制重启。
# BootMode 仅允许 UEFI/Legacy（大小写不敏感）。
# BootOverride 写入按 vendor Set-FruInfoStandard 范式：GET 取 ETag（有则带 If-Match，无则不带），
# 首次 412 重取 ETag 重试一次；GET/PATCH 失败直接抛出且不发送重启。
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

    $patch = $null
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        # -NoMemo：写前重读 ETag，走进程内 GET 缓存会拿到旧 ETag（必然 412，且 412 重试也会重复命中）。
        $getResp = Invoke-CurlRaw -Method 'GET' -Path $systemPath -NoMemo
        if ($getResp.Status -eq -1) {
            throw ("设置引导失败（BootOverride 阶段读取 ETag 时无法连接 BMC，已中止，未发送重启）：{0}" -f $getResp.Body)
        }
        if ($getResp.Status -ge 400) {
            throw ("设置引导失败（BootOverride 阶段读取 ETag 失败，HTTP {0}，已中止，未发送重启）：{1}" -f $getResp.Status, $getResp.Body)
        }

        # 逐行匹配响应头中的 ETag；无 ETag 时不带 If-Match（兼容不返回 ETag 的固件）。
        $etag = ''
        foreach ($line in ([string]$getResp.Headers -split "\r?\n")) {
            if ($line -match '(?i)^ETag:\s*(.+)$') { $etag = $Matches[1].Trim(); break }
        }
        $headers = @()
        if (-not [string]::IsNullOrWhiteSpace($etag)) { $headers = @("If-Match: $etag") }

        $patch = Invoke-CurlRaw -Method 'PATCH' -Path $systemPath -Json $bootBody -Headers $headers
        if ($patch.Status -eq 412 -and $attempt -lt 2) { continue }
        break
    }

    if ($null -eq $patch) {
        throw '设置引导失败（BootOverride 阶段未能发出 PATCH 请求，已中止，未发送重启）'
    }
    if ($patch.Status -eq -1) {
        throw ("设置引导失败（BootOverride 阶段无法连接 BMC，已中止，未发送重启）：{0}" -f $patch.Body)
    }
    if ($patch.Status -ge 400) {
        throw ("设置引导失败（BootOverride 阶段 PATCH 返回 HTTP {0}，已中止，未发送重启）：{1}" -f $patch.Status, $patch.Body)
    }

    $resetBody = [pscustomobject]@{ ResetType = 'ForceRestart' } | ConvertTo-Json -Compress
    try {
        Post-Rf -Path "$systemPath/Actions/ComputerSystem.Reset" -Json $resetBody | Out-Null
    } catch {
        throw ("重启失败（ComputerSystem.Reset 阶段，BootOverride 已设为 Once/Cd）：{0}" -f $_.Exception.Message)
    }
    Write-BatLog -Message '已设置一次性从 CD 引导并重启'
}

# 读取对象属性（缺失返回默认值）；不依赖 Bat-Deploy-Lib，便于 Bat-Monitor 单独加载与测试。
function Get-BatMonitorField {
    param(
        $Object,
        [Parameter(Mandatory = $true)][string]$Name,
        $Default = ''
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

# 解析 AuditLog 的 EventTimestamp（ISO8601 带时区/微秒）；解析失败返回 $null。
function ConvertTo-BatAuditTimestamp {
    param([AllowEmptyString()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    $parsed = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse($Value, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsed)) {
        return $parsed
    }
    return $null
}

# 读取 AuditLog 最新若干条（Members 只有 @odata.id，需逐条 GET 取字段）。
# 真机 Members 最新在前，只读前 MaxEntries（默认 20）条；20 条窗口需覆盖单次轮询间隔内新增事件。
# 只采集 EventTimestamp（稳定）；严禁读取/使用 Created（每次读取都变，等于读取时刻）。
# 集合 GET 失败返回 Ok=$false（由调用方重试）；单条 404/异常跳过不抛错；最多读取 MaxEntries 个成员。
function Get-BatAuditLogSnapshot {
    param([int]$MaxEntries = 20)

    $limit = [Math]::Max(1, $MaxEntries)
    $collectionPath = '/redfish/v1/Managers/1/LogServices/AuditLog/Entries'
    $collection = $null
    try {
        $collection = Get-Rf -Path $collectionPath -NoMemo
    } catch {
        return [pscustomobject]@{ Ok = $false; Entries = @() }
    }
    if ($null -eq $collection -or $collection -is [string]) {
        return [pscustomobject]@{ Ok = $false; Entries = @() }
    }
    if ($collection.PSObject.Properties.Name -notcontains 'Members') {
        return [pscustomobject]@{ Ok = $true; Entries = @() }
    }

    $entries = New-Object System.Collections.Generic.List[object]
    $members = @($collection.Members)
    for ($i = 0; $i -lt $members.Count -and $i -lt $limit; $i++) {
        $member = $members[$i]
        if ($null -eq $member) { continue }
        $memberPath = [string](Get-BatMonitorField -Object $member -Name '@odata.id' -Default '')
        if ([string]::IsNullOrWhiteSpace($memberPath)) { continue }
        $doc = $null
        try {
            $doc = Get-Rf -Path $memberPath -NoMemo
        } catch {
            continue
        }
        if ($null -eq $doc -or $doc -is [string]) { continue }
        $entries.Add([pscustomobject]@{
                EventTimestamp = [string](Get-BatMonitorField -Object $doc -Name 'EventTimestamp' -Default '')
                Message        = [string](Get-BatMonitorField -Object $doc -Name 'Message' -Default '')
                Severity       = [string](Get-BatMonitorField -Object $doc -Name 'Severity' -Default '')
            })
    }
    return [pscustomobject]@{ Ok = $true; Entries = $entries.ToArray() }
}

# 从 AuditLog 快照建立基线：记录全部 EventTimestamp 集合与最大 EventTimestamp。
# 最大值优先按时间解析比较；仅当尚未解析出任何时间戳时才退回 ordinal 字符串比较，不可解析字符串不覆盖已解析出的最大值。
function New-BatAuditLogBaseline {
    param($Snapshot)
    $timestamps = New-Object 'System.Collections.Generic.HashSet[string]'
    $maxTimestamp = ''
    $maxParsed = $null
    if ($null -ne $Snapshot) {
        foreach ($entry in @($Snapshot.Entries)) {
            $ts = [string]$entry.EventTimestamp
            if ([string]::IsNullOrWhiteSpace($ts)) { continue }
            [void]$timestamps.Add($ts)
            $parsed = ConvertTo-BatAuditTimestamp -Value $ts
            if ($null -ne $parsed) {
                if ($null -eq $maxParsed -or $parsed -gt $maxParsed) {
                    $maxParsed = $parsed
                    $maxTimestamp = $ts
                }
            } elseif ($null -eq $maxParsed -and ([string]::IsNullOrEmpty($maxTimestamp) -or [string]::CompareOrdinal($ts, $maxTimestamp) -gt 0)) {
                $maxTimestamp = $ts
            }
        }
    }
    return [pscustomobject]@{
        Timestamps   = $timestamps
        MaxTimestamp = $maxTimestamp
        MaxParsed    = $maxParsed
    }
}

# 从一次快照筛选相对基线新增的 BIOS POST complete 事件：Message Trim 后精确匹配（'BIOS POST begin' 等不计数），
# EventTimestamp 不在基线集合且晚于基线最大时间（解析失败时仅按集合去重）。
function Get-BatAuditLogNewPostComplete {
    param($Snapshot, $Baseline)
    $timestamps = New-Object System.Collections.Generic.List[string]
    if ($null -ne $Snapshot) {
        foreach ($entry in @($Snapshot.Entries)) {
            if (([string]$entry.Message).Trim() -ne 'BIOS POST complete') { continue }
            $ts = [string]$entry.EventTimestamp
            if ([string]::IsNullOrWhiteSpace($ts)) { continue }
            if ($null -ne $Baseline -and $null -ne $Baseline.Timestamps -and $Baseline.Timestamps.Contains($ts)) { continue }
            $parsed = ConvertTo-BatAuditTimestamp -Value $ts
            if ($null -ne $Baseline -and $null -ne $Baseline.MaxParsed -and $null -ne $parsed -and $parsed -le $Baseline.MaxParsed) { continue }
            $timestamps.Add($ts)
        }
    }
    return $timestamps.ToArray()
}

# 组装回退判据下的证据对象（保留既有字段，附加 AuditLog 计数与判定说明）。
function New-BatInstallEvidenceView {
    param(
        $Evidence,
        [bool]$HasBootProgress = $false,
        [int]$PostCompleteCount = 0,
        [string]$LatestPostTimestamp = '',
        [string]$Criterion = '',
        [string]$Brand = ''
    )
    return [pscustomobject]@{
        PowerState                          = [string](Get-BatMonitorField -Object $Evidence -Name 'PowerState' -Default '')
        BootProgress                        = [string](Get-BatMonitorField -Object $Evidence -Name 'BootProgress' -Default '')
        BootOverrideEnabled                 = [string](Get-BatMonitorField -Object $Evidence -Name 'BootOverrideEnabled' -Default '')
        BootOverrideTarget                  = [string](Get-BatMonitorField -Object $Evidence -Name 'BootOverrideTarget' -Default '')
        BootProgressLastState               = [string](Get-BatMonitorField -Object $Evidence -Name 'BootProgressLastState' -Default '')
        HasBootProgress                     = $HasBootProgress
        AuditLogPostCompleteCount           = $PostCompleteCount
        AuditLogLatestPostCompleteTimestamp = $LatestPostTimestamp
        CompletionCriterion                 = $Criterion
        Brand                               = $Brand
    }
}

# 读取单台 BMC 的安装证据；字段缺失时以空字符串占位，不抛错。
# BootProgress 兼容对象（取 LastState）与字符串两种形态；额外采集 BootSourceOverrideTarget
# 便于现场判断引导目标是否仍为 Cd（不参与完成判定）。
# HasBootProgress 标记 Systems/1 是否返回了非空 BootProgress（XorcoreBMC 真机不返回）。
# -NoMemo：本函数被 Wait-BatInstallComplete 逐轮采样，装机是设备侧异步推进（PowerState/BootProgress
# 都在变），进程内没有写操作能触发清缓存，走缓存会让整个等待循环永远看到第一次采到的值。
function Get-BatInstallEvidence {
    $doc = Get-Rf -Path '/redfish/v1/Systems/1' -NoMemo

    $powerState = ''
    $bootProgress = ''
    $bootProgressLastState = ''
    $bootOverrideEnabled = ''
    $bootOverrideTarget = ''
    $hasBootProgress = $false

    if ($null -ne $doc -and $doc -isnot [string]) {
        $names = @($doc.PSObject.Properties.Name)
        if ($names -contains 'PowerState') { $powerState = [string]$doc.PowerState }

        if ($names -contains 'BootProgress') {
            $bp = $doc.BootProgress
            if ($bp -is [string]) {
                $bootProgress = $bp
                $bootProgressLastState = $bp
                if (-not [string]::IsNullOrWhiteSpace($bp)) { $hasBootProgress = $true }
            } elseif ($null -ne $bp) {
                $bpNames = @($bp.PSObject.Properties.Name)
                if ($bpNames -contains 'LastState') {
                    $bootProgressLastState = [string]$bp.LastState
                    $bootProgress = $bootProgressLastState
                    if (-not [string]::IsNullOrWhiteSpace($bootProgressLastState)) { $hasBootProgress = $true }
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
                if ($bootNames -contains 'BootSourceOverrideTarget') {
                    $bootOverrideTarget = [string]$boot.BootSourceOverrideTarget
                }
            }
        }
    }

    return [pscustomobject]@{
        PowerState            = $powerState
        BootProgress          = $bootProgress
        BootOverrideEnabled   = $bootOverrideEnabled
        BootOverrideTarget    = $bootOverrideTarget
        BootProgressLastState = $bootProgressLastState
        HasBootProgress       = $hasBootProgress
    }
}

# 轮询 BMC 证据，直到安装完成或超时。
# 判定优先级：
#   A. Systems/1 返回了非空 BootProgress 字段（H3C 等）时，沿用原判据（循环内累计，不能只看最后一帧）：
#      1) 曾观察到 PowerState=Off（电源发生过重启，对所有帧无条件累计）；
#      2) 当前 PowerState=On；
#      3) BootSourceOverrideEnabled 已回落为 Disabled；
#      4) BootProgressLastState 属于 OSRunning/OSBootComplete。
#   B. BootProgress 字段缺失/为 null/空（XorcoreBMC 真机不返回该字段）时启用 AuditLog 回退判据：
#      - 建立基线（最大 EventTimestamp 与基线时间戳集合）：优先使用调用方传入的 -AuditBaseline
#        （Invoke-BatHostPipeline 在 Start-BatInstall 启动主机前预读并传入，避免第 1 次启动的 POST complete 被并入基线）；
#        未传入时 XorcoreBMC 在等待开始预读，其它品牌在首次发现缺失时预读；
#      - 每轮读取最新若干条，筛选 Message Trim 后精确等于 'BIOS POST complete' 且不在基线集合/晚于基线最大时间的新事件，
#        按 EventTimestamp 去重计数（严禁使用 Created：每次读取都会变，等于读取时刻）；
#      - 新增 >= 2 且 PowerState=On 且 BootSourceOverrideEnabled=Disabled（字段缺失/为空视为满足）判完成。
# -Brand 由 Invoke-BatHostPipeline 传入预检品牌，用于判定说明与日志。
# -AuditBaseline 可选：非 null 时直接作为基线并跳过内部预读（保留直接调用函数时的旧行为）。
# Probe 抛错（BMC 瞬断）只记录一次 WARN 并继续轮询，直到墙钟 deadline。
function Wait-BatInstallComplete {
    param(
        [int]$TimeoutSec = 3600,
        [scriptblock]$Probe = $null,
        [scriptblock]$Sleep = $null,
        [AllowEmptyString()][string]$Brand = '',
        [AllowNull()]$AuditBaseline = $null
    )

    $deadline = (Get-Date).AddSeconds([Math]::Max(0, $TimeoutSec))
    $sleepBlock = if ($null -ne $Sleep) { $Sleep } else { { Start-Sleep -Seconds 30 } }
    $sawOff = $false
    $lastEvidence = $null
    $probeFailed = $false

    $brandText = ''
    if (-not [string]::IsNullOrWhiteSpace($Brand)) { $brandText = $Brand.Trim() }
    $brandIsXorcore = ($brandText -ieq 'XorcoreBMC')
    $brandLabel = if ([string]::IsNullOrEmpty($brandText)) { '未知品牌' } else { $brandText }

    $auditMaxEntries = 20
    $fallbackActive = $false
    # 注意：PowerShell 变量大小写不敏感，内部基线对象不得命名为 $auditBaseline（会与参数 $AuditBaseline 冲突）。
    $auditBaselineData = $null
    $auditBaselineReady = $false
    $baselineWarned = $false
    $pollWarned = $false
    $newPostCompleteTimestamps = New-Object 'System.Collections.Generic.HashSet[string]'
    $latestPostTimestamp = ''
    $latestPostParsed = $null
    $lastHasBootProgress = $false
    $criterionText = ''

    # 调用方（Invoke-BatHostPipeline）可在启动主机前预读 AuditLog 并通过 -AuditBaseline 传入，直接采用并跳过内部预读；
    # 直接调用本函数且品牌为 XorcoreBMC 时，预读放在等待开始，避免首次 Systems/1 读取较慢时把第 1 次启动的
    # BIOS POST complete 误计入基线（预读放在等待开始或由调用方在启动主机前传入基线）。
    if ($null -ne $AuditBaseline) {
        $auditBaselineData = $AuditBaseline
        $auditBaselineReady = $true
    } elseif ($brandIsXorcore) {
        $preSnapshot = Get-BatAuditLogSnapshot -MaxEntries $auditMaxEntries
        if ($preSnapshot.Ok) {
            $auditBaselineData = New-BatAuditLogBaseline -Snapshot $preSnapshot
            $auditBaselineReady = $true
            Write-BatLog -Message ("AuditLog 基线已建立：{0} 条，最大 EventTimestamp={1}" -f @($preSnapshot.Entries).Count, [string]$auditBaselineData.MaxTimestamp)
        } elseif (-not $baselineWarned) {
            Write-BatLog -Level 'WARN' -Message '读取 AuditLog 建立基线失败（将继续重试）'
            $baselineWarned = $true
        }
    }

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
            $powerState = [string](Get-BatMonitorField -Object $evidence -Name 'PowerState' -Default '')
            $override = [string](Get-BatMonitorField -Object $evidence -Name 'BootOverrideEnabled' -Default '')
            $bpLastState = [string](Get-BatMonitorField -Object $evidence -Name 'BootProgressLastState' -Default '')
            $bpValue = [string](Get-BatMonitorField -Object $evidence -Name 'BootProgress' -Default '')

            # 优先读 HasBootProgress（真实证据对象带该字段）；旧探测桩缺该字段时按 BootProgress/BootProgressLastState 非空推断。
            $hasFlag = $false
            if ($evidence -is [System.Collections.IDictionary]) {
                $hasFlag = $evidence.Contains('HasBootProgress')
            } else {
                $hasFlag = (@($evidence.PSObject.Properties.Name) -contains 'HasBootProgress')
            }
            $hasBootProgress = $false
            if ($hasFlag) {
                $hasBootProgress = [bool](Get-BatMonitorField -Object $evidence -Name 'HasBootProgress' -Default $false)
            } else {
                $hasBootProgress = (-not [string]::IsNullOrWhiteSpace($bpValue)) -or (-not [string]::IsNullOrWhiteSpace($bpLastState))
            }
            $lastHasBootProgress = $hasBootProgress

            # 对所有帧无条件累计“曾观察到 Off”：H3C 在 PowerState=Off 的那一帧 BootProgress 可能缺失/为空，
            # 若放在分支 A 内会漏计，导致后续 On+OSRunning 帧误判 TIMEOUT。
            if ($powerState -eq 'Off') { $sawOff = $true }

            if ($hasBootProgress) {
                # A. 原 BootProgress 判据保持不变（H3C 等）。
                if ($sawOff -and $powerState -eq 'On' -and $override -eq 'Disabled' -and
                    ($bpLastState -eq 'OSRunning' -or $bpLastState -eq 'OSBootComplete')) {
                    Write-BatLog -Message '安装完成判定成立（电源已重启、BootOverride 回落、BootProgress 进入 OS 阶段）'
                    return [pscustomobject]@{ Ok = $true; Reason = 'OK'; Evidence = $lastEvidence }
                }
            } else {
                # B. 无 BootProgress：启用 AuditLog BIOS POST complete 回退判据。
                if (-not $fallbackActive) {
                    $fallbackActive = $true
                    if ($brandIsXorcore) {
                        $criterionText = 'XorcoreBMC 无 BootProgress，按 AuditLog BIOS POST complete 新增 2 次判定'
                    } else {
                        $criterionText = ('{0} 未返回 BootProgress，按 AuditLog BIOS POST complete 新增 2 次判定' -f $brandLabel)
                    }
                    Write-BatLog -Message ("未返回 BootProgress，启用 AuditLog 回退判据（品牌 {0}）" -f $brandLabel)
                }

                if (-not $auditBaselineReady) {
                    $snapshot = Get-BatAuditLogSnapshot -MaxEntries $auditMaxEntries
                    if ($snapshot.Ok) {
                        $auditBaselineData = New-BatAuditLogBaseline -Snapshot $snapshot
                        $auditBaselineReady = $true
                        Write-BatLog -Message ("AuditLog 基线已建立：{0} 条，最大 EventTimestamp={1}" -f @($snapshot.Entries).Count, [string]$auditBaselineData.MaxTimestamp)
                    } elseif (-not $baselineWarned) {
                        Write-BatLog -Level 'WARN' -Message '读取 AuditLog 建立基线失败（将继续重试）'
                        $baselineWarned = $true
                    }
                } else {
                    $snapshot = Get-BatAuditLogSnapshot -MaxEntries $auditMaxEntries
                    if ($snapshot.Ok) {
                        foreach ($ts in @(Get-BatAuditLogNewPostComplete -Snapshot $snapshot -Baseline $auditBaselineData)) {
                            if (-not [string]::IsNullOrWhiteSpace($ts)) { [void]$newPostCompleteTimestamps.Add($ts) }
                        }
                        foreach ($ts in @($newPostCompleteTimestamps)) {
                            $parsed = ConvertTo-BatAuditTimestamp -Value $ts
                            if ($null -ne $parsed) {
                                if ($null -eq $latestPostParsed -or $parsed -gt $latestPostParsed) {
                                    $latestPostParsed = $parsed
                                    $latestPostTimestamp = $ts
                                }
                            } elseif ([string]::IsNullOrEmpty($latestPostTimestamp) -or [string]::CompareOrdinal($ts, $latestPostTimestamp) -gt 0) {
                                $latestPostTimestamp = $ts
                            }
                        }

                        $newCount = $newPostCompleteTimestamps.Count
                        $overrideSatisfied = ([string]::IsNullOrWhiteSpace($override)) -or ($override -eq 'Disabled')
                        if ($newCount -ge 2 -and $powerState -eq 'On' -and $overrideSatisfied) {
                            Write-BatLog -Message ("安装完成判定成立（{0}；PowerState={1}，BootOverrideEnabled={2}，新增 POST complete 次数={3}，最新 EventTimestamp={4}）" -f `
                                    $criterionText, $powerState, $override, $newCount, $latestPostTimestamp)
                            $successView = New-BatInstallEvidenceView -Evidence $lastEvidence -HasBootProgress $lastHasBootProgress `
                                -PostCompleteCount $newCount -LatestPostTimestamp $latestPostTimestamp -Criterion $criterionText -Brand $brandText
                            return [pscustomobject]@{ Ok = $true; Reason = 'OK'; Evidence = $successView }
                        }
                    } elseif (-not $pollWarned) {
                        Write-BatLog -Level 'WARN' -Message '读取 AuditLog 失败（将继续轮询）'
                        $pollWarned = $true
                    }
                }
            }
        }

        if ((Get-Date) -ge $deadline) { break }
        & $sleepBlock
    }

    if ($fallbackActive) {
        $newCount = $newPostCompleteTimestamps.Count
        $evidenceSummary = if ($null -ne $lastEvidence) {
            "PowerState={0}; BootOverrideEnabled={1}; BootProgressLastState={2}; 新增 POST complete 次数={3}; 最新 EventTimestamp={4}; BootProgress字段返回={5}" -f `
                ([string](Get-BatMonitorField -Object $lastEvidence -Name 'PowerState' -Default '')), `
                ([string](Get-BatMonitorField -Object $lastEvidence -Name 'BootOverrideEnabled' -Default '')), `
                ([string](Get-BatMonitorField -Object $lastEvidence -Name 'BootProgressLastState' -Default '')), `
                $newCount, $latestPostTimestamp, $lastHasBootProgress
        } else {
            ("无证据（探测从未成功）；新增 POST complete 次数={0}; 最新 EventTimestamp={1}; BootProgress字段返回={2}" -f $newCount, $latestPostTimestamp, $lastHasBootProgress)
        }
        Write-BatLog -Level 'WARN' -Message ("等待安装完成超时（{0} 秒）；最后证据：{1}" -f $TimeoutSec, $evidenceSummary)
        $timeoutView = New-BatInstallEvidenceView -Evidence $lastEvidence -HasBootProgress $lastHasBootProgress `
            -PostCompleteCount $newCount -LatestPostTimestamp $latestPostTimestamp -Criterion $criterionText -Brand $brandText
        return [pscustomobject]@{ Ok = $false; Reason = 'TIMEOUT'; Evidence = $timeoutView }
    }

    $evidenceSummary = if ($null -ne $lastEvidence) {
        "PowerState={0}; BootOverrideEnabled={1}; BootProgressLastState={2}" -f `
            ([string]$lastEvidence.PowerState), ([string]$lastEvidence.BootOverrideEnabled), ([string]$lastEvidence.BootProgressLastState)
    } else {
        '无证据（探测从未成功）'
    }
    Write-BatLog -Level 'WARN' -Message ("等待安装完成超时（{0} 秒）；最后证据：{1}" -f $TimeoutSec, $evidenceSummary)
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
