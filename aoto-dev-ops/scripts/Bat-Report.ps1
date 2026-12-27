# 批量部署结果汇总：写 summary.csv 与 summary.md（脱敏，不含任何口令）。
# summary.csv 仅包含计划内主机；summary.md 给出计数、失败建议与 DONE_UNVERIFIED 抽查提示。
# Write-BatSummary 返回字符串数组，固定顺序为 @($csvPath, $mdPath)。

function ConvertTo-BatCsvField {
    param([AllowNull()][string]$Value)
    if ($null -eq $Value) { return '' }
    $text = $Value
    # Excel 公式注入防护：以 = + - @ 开头的值前置单引号，使其按文本展示。
    # 前置制表符/回车/空格常被 Excel 忽略后仍按公式解析，因此一并纳入判断。
    if ($text -match '^[ \t\r]*[=+@\-]') { $text = "'" + $text }
    if ($text -match '[",\r\n]') {
        return '"' + ($text -replace '"', '""') + '"'
    }
    return $text
}

# Markdown 表格单元格：统一处理空值、竖线与换行，避免破坏表结构。
function ConvertTo-BatMarkdownCell {
    param([AllowNull()][string]$Value)
    if ($null -eq $Value) { return '' }
    $text = $Value -replace '<', '&lt;' -replace '>', '&gt;'
    $text = $text -replace '\|', '\|'
    $text = $text -replace '\r?\n', '<br>'
    return $text
}

function Format-BatEvidenceText {
    param($Evidence)
    if ($null -eq $Evidence) { return '' }
    if ($Evidence -is [string]) { return $Evidence }
    try { return ($Evidence | ConvertTo-Json -Compress -Depth 8) } catch { return [string]$Evidence }
}

# 汇总写盘前的兜底脱敏；脱敏函数不在此文件时保持原样，避免单独使用本文件报错。
function ConvertTo-BatSummarySafeText {
    param([AllowNull()][string]$Text)
    if ($null -eq $Text) { return '' }
    if (Get-Command ConvertTo-BatRedactedMessage -ErrorAction SilentlyContinue) {
        return (ConvertTo-BatRedactedMessage $Text)
    }
    return $Text
}

function Get-BatSummaryStatus {
    param($Plan)
    if (Get-Command Get-BatBatchStatus -ErrorAction SilentlyContinue) {
        return Get-BatBatchStatus -Plan $Plan
    }
    $allowed = @($Plan.hosts | Where-Object { $_.allowed -eq $true })
    $done = @($allowed | Where-Object { [string]$_.state -eq 'DONE_UNVERIFIED' }).Count
    $failed = @($allowed | Where-Object { [string]$_.state -like 'FAILED*' }).Count
    return [pscustomobject]@{
        Total   = $allowed.Count
        Done    = $done
        Failed  = $failed
        Skipped = [Math]::Max(0, $allowed.Count - $done - $failed)
    }
}

function Get-BatFailureAction {
    param([string]$State)
    switch -Wildcard ($State) {
        'FAILED(NEEDS_CONFIRMATION)' { return '确认该主机允许重装后，追加 -Yes 重新执行。' }
        'FAILED(CREDENTIAL_MISSING)' { return '检查 credentialsFile 中 bmcCredRef 对应的条目是否完整、能否解密。' }
        'FAILED(FIRMWARE_TOO_OLD)' { return '先升级 HDM/BMC 固件到计划要求版本，再重新执行。' }
        'FAILED(TIMEOUT)' { return '检查 BMC 电源状态、引导项与现场 PXE/ISO 启动；超时后介质和引导设置会保留，便于排查。' }
        'FAILED(MEDIA_MOUNT_FAILED)' { return 'H3C（SMB）：检查 SMB 共享、445 端口、共享账号口令以及 cifs URI 可达性。XorcoreBMC（NFS）：检查控制机防火墙是否放行 TCP/UDP 端口 111/2049/20048；导出名取 share.unc 末段（缺省 OSDEPLOY），绑定 IP 应为与 BMC 同网段的控制机 IP，share.unc 应填写控制机 IP；文件名仅允许字母、数字、点、下划线、短横线，空格/中文会挂载失败。' }
        'FAILED(NFS_HOST_MISSING)' { return '未找到 NFS 宿主程序：请通过 -NfsHostExe 传入 Aoto-DevOps-Gui.exe 绝对路径，或确保 Aoto-DevOps-Gui.exe 与 Batch-OSDeploy.ps1 位于同一目录。' }
        'FAILED(NFS_HOST_START_FAILED)' { return 'NFS 宿主启动失败：检查 TCP/UDP 端口 111/2049/20048 是否被其他程序占用或被防火墙拦截，查看计划目录下 nfs-<ip>.log 与 nfs-ready-<ip>.json；确认 share.path 导出根存在且导出名合法。' }
        'FAILED(SHARE_NOT_CONFIGURED)' { return '检查计划中的 share.path / share.unc 配置。' }
        'FAILED(RAID_*)' { return '检查服务器磁盘槽位、RAID 配置和存储控制器状态。' }
        'FAILED*' { return '查看日志与 journal.jsonl 定位失败原因后单独重跑。' }
        default { return '' }
    }
}

function Write-BatSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [Parameter(Mandatory = $true)][string]$OutputDir
    )

    if (-not (Test-Path -LiteralPath $OutputDir -PathType Container)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }
    $fullDir = (Resolve-Path -LiteralPath $OutputDir).Path
    $csvPath = Join-Path $fullDir 'summary.csv'
    $mdPath = Join-Path $fullDir 'summary.md'

    $hosts = @($Plan.hosts)
    $header = 'ip,brand,hostname,state,reason,startedAt,finishedAt,evidence'
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add($header)

    foreach ($h in $hosts) {
        $fields = @(
            [string]$h.ip,
            [string]$h.brand,
            [string]$h.hostname,
            [string]$h.state,
            (ConvertTo-BatSummarySafeText ([string](Get-BatDeployProperty -Object $h -Name 'reason' -Default ''))),
            [string](Get-BatDeployProperty -Object $h -Name 'startedAt' -Default ''),
            [string](Get-BatDeployProperty -Object $h -Name 'finishedAt' -Default ''),
            (ConvertTo-BatSummarySafeText (Format-BatEvidenceText (Get-BatDeployProperty -Object $h -Name 'evidence' -Default $null)))
        )
        $escaped = @($fields | ForEach-Object { ConvertTo-BatCsvField $_ })
        $lines.Add(($escaped -join ','))
    }

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($csvPath, (($lines -join "`r`n") + "`r`n"), $encoding)

    $status = Get-BatSummaryStatus -Plan $Plan
    $md = New-Object System.Collections.Generic.List[string]
    $md.Add('# 批量 OS 部署汇总')
    $md.Add('')
    $md.Add(('- 生成时间：{0}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')))
    $md.Add(('- 计划：{0}' -f [string](Get-BatDeployProperty -Object $Plan -Name 'planId' -Default '')))
    $md.Add(('- 系统：{0}' -f [string](Get-BatDeployProperty -Object $Plan -Name 'os' -Default '')))
    $md.Add(('- ISO：{0}' -f [string](Get-BatDeployProperty -Object $Plan -Name 'iso' -Default '')))
    $md.Add('')
    $md.Add('## 结果计数')
    $md.Add('')
    $md.Add(('- 计划总数：{0}' -f $status.Total))
    $md.Add(('- DONE_UNVERIFIED：{0}' -f $status.Done))
    $md.Add(('- FAILED：{0}' -f $status.Failed))
    $md.Add(('- 未执行/跳过：{0}' -f $status.Skipped))
    $md.Add('')
    $md.Add('## 提示')
    $md.Add('')
    $md.Add('- `DONE_UNVERIFIED` 需现场抽查：登录系统确认安装完成、驱动与业务配置正常。')
    $md.Add('- 新系统 IP 请到 DHCP/交换机查询，不要直接沿用 BMC 地址。')
    $md.Add('')
    $md.Add('## 主机结果')
    $md.Add('')
    $md.Add('| IP | 品牌 | 主机名 | 状态 | 原因 |')
    $md.Add('| --- | --- | --- | --- | --- |')
    foreach ($h in $hosts) {
        $md.Add(('| {0} | {1} | {2} | {3} | {4} |' -f `
                    (ConvertTo-BatMarkdownCell ([string]$h.ip)), `
                    (ConvertTo-BatMarkdownCell ([string]$h.brand)), `
                    (ConvertTo-BatMarkdownCell ([string]$h.hostname)), `
                    (ConvertTo-BatMarkdownCell ([string]$h.state)), `
                    (ConvertTo-BatMarkdownCell (ConvertTo-BatSummarySafeText ([string]$h.reason)))))
    }
    $md.Add('')
    $md.Add('## 失败项与建议动作')
    $md.Add('')
    $failedHosts = @($hosts | Where-Object { [string]$_.state -like 'FAILED*' })
    if ($failedHosts.Count -eq 0) {
        $md.Add('- 无失败主机。')
    } else {
        foreach ($h in $failedHosts) {
            $action = Get-BatFailureAction -State ([string]$h.state)
            $md.Add(('- {0}：{1} {2} 建议：{3}' -f `
                        (ConvertTo-BatMarkdownCell ([string]$h.ip)), `
                        (ConvertTo-BatMarkdownCell ([string]$h.state)), `
                        (ConvertTo-BatMarkdownCell (ConvertTo-BatSummarySafeText ([string]$h.reason))), `
                        (ConvertTo-BatMarkdownCell ([string]$action))))
        }
    }
    $md.Add('')
    $md.Add(('- 明细见 `{0}`。' -f $csvPath))

    [System.IO.File]::WriteAllText($mdPath, (($md -join "`r`n") + "`r`n"), $encoding)

    return @($csvPath, $mdPath)
}
