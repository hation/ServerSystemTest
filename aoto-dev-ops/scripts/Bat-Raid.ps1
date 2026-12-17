# scripts/Bat-Raid.ps1
# RAID 决策与建卷：根据存储清单与配置决定“直接使用/建卷/直装/阻断”，
# 并通过 Redfish 创建卷、等待卷就绪。
# 依赖 vendor 库的 Get-Rf / Post-Rf 与 Bat-Common 的 Write-BatLog（仅真实运行时使用）。

# 统一读取对象/字典属性；缺失时返回默认值。
function Get-BatRaidProperty {
    param($Object, [string]$Name, $Default = $null)
    if ($null -eq $Object) { return $Default }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $Default
    }
    if ($Object.PSObject.Properties.Name -contains $Name) { return $Object.$Name }
    return $Default
}

# 把可能为 $null / 单值 / 数组的输入规范化为去空数组。
function Get-BatRaidList {
    param($Value)
    return @($Value | Where-Object { $null -ne $_ })
}

# 驱动器稳定标识：优先 Id，其次 @odata.id 末段，最后 SerialNumber。
function Get-BatRaidDriveId {
    param($Drive)
    $id = [string](Get-BatRaidProperty -Object $Drive -Name 'Id' -Default '')
    if (-not [string]::IsNullOrWhiteSpace($id)) { return $id }
    $link = [string](Get-BatRaidProperty -Object $Drive -Name '@odata.id' -Default '')
    if (-not [string]::IsNullOrWhiteSpace($link)) {
        return ($link.TrimEnd('/') -split '/')[-1]
    }
    return [string](Get-BatRaidProperty -Object $Drive -Name 'SerialNumber' -Default '')
}

# 卷状态是否属于 OK|Enabled；兼容 Status 为字符串或 {State,Health} 对象。
function Test-BatRaidVolumeReady {
    param($Volume)
    $status = Get-BatRaidProperty -Object $Volume -Name 'Status'
    $state = [string](Get-BatRaidProperty -Object $Volume -Name 'VolumeState' -Default '')
    $texts = @()
    if ($status -is [string]) {
        $texts += $status
    } elseif ($null -ne $status) {
        $texts += [string](Get-BatRaidProperty -Object $status -Name 'State' -Default '')
        $texts += [string](Get-BatRaidProperty -Object $status -Name 'Health' -Default '')
    }
    $texts += $state
    foreach ($text in $texts) {
        if ($text -eq 'OK' -or $text -eq 'Enabled') { return $true }
    }
    return $false
}

function New-BatRaidDecision {
    param(
        [string]$Action,
        [string]$ControllerId,
        [string]$Level,
        $DriveIds,
        [string]$Reason = '',
        [string]$StoragePath = ''
    )
    $ids = @()
    foreach ($id in @($DriveIds)) {
        if ($null -ne $id) { $ids += [string]$id }
    }
    return [pscustomobject]@{
        Action       = $Action
        ControllerId = $ControllerId
        Level        = $Level
        DriveIds     = [string[]]$ids
        Reason       = $Reason
        StoragePath  = $StoragePath
    }
}

# RAID 决策：UseExisting / Create / DirectInstall / Blocked。
function Resolve-BatRaidAction {
    param(
        $Inventory,
        $Config,
        [int]$DiskIndex = 0
    )

    $level = [string](Get-BatRaidProperty -Object $Config -Name 'level' -Default 'RAID1')
    if ([string]::IsNullOrWhiteSpace($level)) { $level = 'RAID1' }
    $level = $level.ToUpperInvariant()

    # 仅显式假值（$false/'false'/'0'/'no'/''）视为不自动建卷，其余（含 'true'/'1'/'yes'）视为允许。
    $createRaw = Get-BatRaidProperty -Object $Config -Name 'createIfAbsent' -Default $true
    $createIfAbsent = $true
    if ($null -ne $createRaw) {
        $createText = ([string]$createRaw).Trim().ToLowerInvariant()
        if ($createText -in @('false', '0', 'no', '')) { $createIfAbsent = $false }
    }

    $controllers = @(Get-BatRaidList -Value (Get-BatRaidProperty -Object $Inventory -Name 'Controllers'))

    # 1) 已有可用卷 → 直接使用
    foreach ($controller in $controllers) {
        $volumes = @(Get-BatRaidList -Value (Get-BatRaidProperty -Object $controller -Name 'Volumes'))
        foreach ($volume in $volumes) {
            if (Test-BatRaidVolumeReady -Volume $volume) {
                $controllerId = [string](Get-BatRaidProperty -Object $controller -Name 'Id' -Default '')
                $controllerPath = [string](Get-BatRaidProperty -Object $controller -Name 'Path' -Default '')
                return New-BatRaidDecision -Action 'UseExisting' -ControllerId $controllerId -Level $level -DriveIds @() -StoragePath $controllerPath
            }
        }
    }

    # 2) 选出有盘的第一个控制器（无盘控制器跳过）
    $target = $null
    foreach ($controller in $controllers) {
        $drives = @(Get-BatRaidList -Value (Get-BatRaidProperty -Object $controller -Name 'Drives'))
        if ($drives.Count -gt 0) { $target = $controller; break }
    }
    if ($null -eq $target) {
        return New-BatRaidDecision -Action 'Blocked' -ControllerId '' -Level $level -DriveIds @() -Reason '未发现可用磁盘'
    }

    $targetId = [string](Get-BatRaidProperty -Object $target -Name 'Id' -Default '')
    $targetPath = [string](Get-BatRaidProperty -Object $target -Name 'Path' -Default '')
    $targetDrives = @(Get-BatRaidList -Value (Get-BatRaidProperty -Object $target -Name 'Drives'))
    $driveIds = @($targetDrives | ForEach-Object { Get-BatRaidDriveId -Drive $_ })

    # 5) 无控制器（Id 为空）的多盘场景：按 diskIndex 直装。
    # 注：Get-BatStorageInventory 不会产出空 Id；此分支仅适用于显式构造的空 Id 输入，按 brief 保留。
    if ([string]::IsNullOrWhiteSpace($targetId) -and $driveIds.Count -gt 1) {
        if ($DiskIndex -lt 0 -or $DiskIndex -ge $driveIds.Count) {
            return New-BatRaidDecision -Action 'Blocked' -ControllerId '' -Level $level -DriveIds @() -Reason 'diskIndex 越界'
        }
        return New-BatRaidDecision -Action 'DirectInstall' -ControllerId '' -Level $level -DriveIds @($driveIds[$DiskIndex])
    }

    # 3) 单盘 → 直装（含 HBA 直通）
    if ($driveIds.Count -eq 1) {
        return New-BatRaidDecision -Action 'DirectInstall' -ControllerId $targetId -Level $level -DriveIds @($driveIds[0]) -StoragePath $targetPath
    }

    # 4) 多盘：是否允许自动建卷
    if ($createIfAbsent -ne $true) {
        return New-BatRaidDecision -Action 'Blocked' -ControllerId $targetId -Level $level -DriveIds @() -Reason '无可用卷且未允许自动创建' -StoragePath $targetPath
    }

    $required = 0
    switch ($level) {
        'RAID1' { $required = 2 }
        'RAID5' { $required = 3 }
        'JBOD' { $required = 1 }
        default {
            return New-BatRaidDecision -Action 'Blocked' -ControllerId $targetId -Level $level -DriveIds @() -Reason ("不支持的 RAID 级别: {0}" -f $level) -StoragePath $targetPath
        }
    }
    if ($driveIds.Count -lt $required) {
        return New-BatRaidDecision -Action 'Blocked' -ControllerId $targetId -Level $level -DriveIds @() -Reason ("盘数不足以创建 {0}" -f $level) -StoragePath $targetPath
    }

    $selected = @()
    for ($i = 0; $i -lt $required; $i++) { $selected += $driveIds[$i] }
    return New-BatRaidDecision -Action 'Create' -ControllerId $targetId -Level $level -DriveIds $selected -StoragePath $targetPath
}

# 创建卷：POST 后返回卷 Id（响应 Id 或 @odata.id 末段）。
function New-BatRaidVolume {
    param(
        [Parameter(Mandatory = $true)][string]$ControllerId,
        [Parameter(Mandatory = $true)][string]$Level,
        [Parameter(Mandatory = $true)][string[]]$DriveIds,
        [string]$StoragePath = ''
    )

    $levelText = $Level.ToUpperInvariant()
    $driveLinks = @()
    foreach ($driveId in @($DriveIds)) {
        $id = [string]$driveId
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        $link = if ($id.StartsWith('/')) { $id } else { '/redfish/v1/Chassis/1/Drives/' + $id }
        $driveLinks += [pscustomobject]@{ '@odata.id' = $link }
    }

    $body = [pscustomobject]@{
        Name     = 'bat-' + (Get-Date).ToString('yyyyMMddHHmmss')
        RAIDType = $levelText
        Drives   = @($driveLinks)
    }
    $json = $body | ConvertTo-Json -Depth 6 -Compress
    $basePath = if (-not [string]::IsNullOrWhiteSpace($StoragePath)) { $StoragePath.TrimEnd('/') } else { "/redfish/v1/Systems/1/Storage/$ControllerId" }
    $path = $basePath + '/Volumes'

    $response = Post-Rf -Path $path -Json $json

    $volumeId = [string](Get-BatRaidProperty -Object $response -Name 'Id' -Default '')
    if ([string]::IsNullOrWhiteSpace($volumeId)) {
        $link = [string](Get-BatRaidProperty -Object $response -Name '@odata.id' -Default '')
        if (-not [string]::IsNullOrWhiteSpace($link)) {
            $volumeId = ($link.TrimEnd('/') -split '/')[-1]
        }
    }
    if ([string]::IsNullOrWhiteSpace($volumeId)) {
        throw '无法获取新建卷 Id（POST 未返回 Id/@odata.id）'
    }
    return $volumeId
}

# 轮询卷状态直到 OK|Enabled；单次读取失败记 WARN 后继续；超时返回 $false。
function Wait-BatRaidVolume {
    param(
        [Parameter(Mandatory = $true)][string]$ControllerId,
        [Parameter(Mandatory = $true)][string]$VolumeId,
        [int]$TimeoutSec = 900,
        [string]$StoragePath = ''
    )

    $interval = 3
    $envInterval = [string]$env:BAT_RAID_POLL_SECONDS
    if (-not [string]::IsNullOrWhiteSpace($envInterval)) {
        $parsed = 0
        if ([int]::TryParse($envInterval, [ref]$parsed) -and $parsed -ge 0) { $interval = $parsed }
    }

    $basePath = if (-not [string]::IsNullOrWhiteSpace($StoragePath)) { $StoragePath.TrimEnd('/') } else { "/redfish/v1/Systems/1/Storage/$ControllerId" }
    $path = "$basePath/Volumes/$VolumeId"
    $deadline = (Get-Date).AddSeconds($TimeoutSec)

    while ($true) {
        $doc = $null
        try {
            # -NoMemo：建卷后卷状态由设备侧异步推进（Rebuild/初始化），缓存会让轮询永远停在首次读到的状态。
            $doc = Get-Rf -Path $path -NoMemo
        } catch {
            Write-BatLog -Message ("卷状态读取失败：{0}（{1}）" -f $path, $_.Exception.Message) -Level WARN
        }
        if ($null -ne $doc -and (Test-BatRaidVolumeReady -Volume $doc)) { return $true }
        if ((Get-Date) -ge $deadline) { return $false }
        if ($interval -gt 0) {
            Start-Sleep -Seconds $interval
        } else {
            Start-Sleep -Milliseconds 50
        }
    }
}

# RAID 编排：决策 → （必要时建卷并等待）→ 返回带 VolumeId 的最终结果。
function Invoke-BatRaidPrepare {
    param(
        $Inventory,
        $Config,
        [int]$DiskIndex = 0
    )

    $decision = Resolve-BatRaidAction -Inventory $Inventory -Config $Config -DiskIndex $DiskIndex
    if ($decision.Action -eq 'Blocked') {
        throw ("RAID_BLOCKED: {0}" -f $decision.Reason)
    }

    $volumeId = ''
    if ($decision.Action -eq 'Create') {
        try {
            $volumeId = New-BatRaidVolume -ControllerId $decision.ControllerId -Level $decision.Level -DriveIds $decision.DriveIds -StoragePath $decision.StoragePath
        } catch {
            throw ("RAID_CREATE_FAILED: {0}" -f $_.Exception.Message)
        }
        if (-not (Wait-BatRaidVolume -ControllerId $decision.ControllerId -VolumeId $volumeId -StoragePath $decision.StoragePath)) {
            throw 'RAID_CREATE_FAILED: 建卷超时'
        }
    }

    return [pscustomobject]@{
        Action       = $decision.Action
        ControllerId = $decision.ControllerId
        Level        = $decision.Level
        DriveIds     = $decision.DriveIds
        VolumeId     = [string]$volumeId
        StoragePath  = [string]$decision.StoragePath
        Reason       = $decision.Reason
    }
}
