# scripts/Bat-Precheck.ps1
# 预检、固件门槛与能力探测：固件版本、虚拟介质槽位、存储清单、电源状态。
# 依赖 vendor 库的 Connect-HDM / Get-Rf 与 Bat-Common 的 Write-BatLog。

# 从字典或对象读取配置项，缺失时返回默认值（FirmwareConfig/Credential 可能是 hashtable 或 pscustomobject）。
function Get-BatSettingValue {
    param($Config, [string]$Name, $Default = $null)
    if ($null -eq $Config) { return $Default }
    if ($Config -is [System.Collections.IDictionary]) {
        if ($Config.Contains($Name)) { return $Config[$Name] }
        return $Default
    }
    if ($Config.PSObject.Properties.Name -contains $Name) { return $Config.$Name }
    return $Default
}

# 读取 BMC/HDM 固件版本；资源缺字段时返回空字符串。
function Get-BatFirmwareVersion {
    param([string]$ManagerPath = '/redfish/v1/Managers/1')
    $doc = Get-Rf -Path $ManagerPath
    if ($null -eq $doc) { return '' }
    if ($doc.PSObject.Properties.Name -notcontains 'FirmwareVersion') { return '' }
    return ([string]$doc.FirmwareVersion).Trim()
}

# 固件门槛：按点分段数字比较；版本无法解析时保守拦截并记录 WARN。
function Test-BatFirmwareGate {
    param(
        [string]$Version,
        [string]$Min = '3.31'
    )
    $parsedVersion = $null
    $parsedMin = $null
    if (-not [version]::TryParse([string]$Version, [ref]$parsedVersion) -or
        -not [version]::TryParse([string]$Min, [ref]$parsedMin)) {
        Write-BatLog -Message ("固件版本无法解析（Version='{0}', Min='{1}'），按保守策略拦截" -f $Version, $Min) -Level WARN
        return $false
    }
    return ($parsedVersion -ge $parsedMin)
}

# 读取集合成员并逐个展开为完整资源；单个子资源失败时记录 WARN 并跳过，不影响整体。
function Get-BatCollectionObjects {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return @() }
    $collection = $null
    try {
        $collection = Get-Rf -Path $Path
    } catch {
        Write-BatLog -Message ("集合不可读：{0}（{1}）" -f $Path, $_.Exception.Message) -Level WARN
        return @()
    }
    if ($null -eq $collection -or $collection.PSObject.Properties.Name -notcontains 'Members') { return @() }
    $items = @()
    foreach ($member in @($collection.Members)) {
        if ($null -eq $member) { continue }
        $memberPath = [string]$member.'@odata.id'
        if ([string]::IsNullOrWhiteSpace($memberPath)) { continue }
        try {
            $doc = Get-Rf -Path $memberPath
            if ($null -ne $doc) { $items += $doc }
        } catch {
            Write-BatLog -Message ("子资源缺失：{0}（{1}）" -f $memberPath, $_.Exception.Message) -Level WARN
        }
    }
    return $items
}

# 从文档（及其回退文档）里取指定属性的 @odata.id 链接路径。
# 兼容单链接对象与链接数组（真机 Storage.Drives 为数组）；返回路径列表。
function Get-BatResourceLinks {
    param($Doc, [string]$Name, $FallbackDocs = @())
    foreach ($candidate in (@($Doc) + @($FallbackDocs))) {
        if ($null -eq $candidate) { continue }
        if ($candidate.PSObject.Properties.Name -notcontains $Name) { continue }
        $value = $candidate.$Name
        if ($null -eq $value) { continue }
        $paths = @()
        foreach ($item in @($value)) {
            if ($null -eq $item) { continue }
            if ($item.PSObject.Properties.Name -contains '@odata.id') {
                $paths += [string]$item.'@odata.id'
            }
        }
        if ($paths.Count -gt 0) { return $paths }
    }
    return @()
}

# 按链接展开资源：链接指向集合（含 Members）时展开成员，否则视为单个资源。
function Get-BatLinkedObjects {
    param([string[]]$Paths)
    $items = @()
    foreach ($path in @($Paths)) {
        if ([string]::IsNullOrWhiteSpace($path)) { continue }
        try {
            $doc = Get-Rf -Path $path
        } catch {
            Write-BatLog -Message ("子资源缺失：{0}（{1}）" -f $path, $_.Exception.Message) -Level WARN
            continue
        }
        if ($null -eq $doc) { continue }
        if ($doc.PSObject.Properties.Name -contains 'Members') {
            $items += @(Get-BatCollectionObjects -Path $path)
        } else {
            $items += $doc
        }
    }
    return $items
}

# 虚拟介质槽位：集合成员逐个读取；缺少 CD 或 HD 时返回空数组。
function Get-BatVirtualMediaSlots {
    $collection = $null
    try {
        $collection = Get-Rf -Path '/redfish/v1/Managers/1/VirtualMedia'
    } catch {
        Write-BatLog -Message ("读取虚拟介质集合失败：{0}" -f $_.Exception.Message) -Level WARN
        return @()
    }
    if ($null -eq $collection -or $collection.PSObject.Properties.Name -notcontains 'Members') { return @() }

    $slots = @()
    foreach ($member in @($collection.Members)) {
        if ($null -eq $member) { continue }
        $memberPath = [string]$member.'@odata.id'
        if ([string]::IsNullOrWhiteSpace($memberPath)) { continue }
        try {
            $doc = Get-Rf -Path $memberPath
        } catch {
            Write-BatLog -Message ("虚拟介质槽位缺失：{0}（{1}）" -f $memberPath, $_.Exception.Message) -Level WARN
            continue
        }
        if ($null -eq $doc) { continue }
        $slots += [pscustomobject]@{
            Id         = [string]$doc.Id
            Connected  = [bool]$doc.Connected
            MediaTypes = @($doc.MediaTypes)
        }
    }

    foreach ($required in @('CD', 'HD')) {
        if (@($slots | Where-Object { $_.Id -eq $required }).Count -eq 0) {
            Write-BatLog -Message ("缺少虚拟介质槽位：{0}" -f $required) -Level WARN
            return @()
        }
    }
    return $slots
}

# 存储清单：兼容 Storage / Storages 两种集合路径，展开每个控制器的 Volumes/Drives。
function Get-BatStorageInventory {
    $controllers = @()
    $collection = $null
    foreach ($candidate in @('/redfish/v1/Systems/1/Storage', '/redfish/v1/Systems/1/Storages')) {
        try {
            $doc = Get-Rf -Path $candidate
        } catch {
            continue
        }
        if ($null -ne $doc -and $doc.PSObject.Properties.Name -contains 'Members') {
            $collection = $doc
            break
        }
    }
    if ($null -eq $collection) {
        Write-BatLog -Message '未发现 Storage/Storages 集合' -Level WARN
        return [pscustomobject]@{ Controllers = @() }
    }

    foreach ($member in @($collection.Members)) {
        if ($null -eq $member) { continue }
        $storagePath = [string]$member.'@odata.id'
        if ([string]::IsNullOrWhiteSpace($storagePath)) { continue }
        $id = ($storagePath.TrimEnd('/') -split '/')[-1]
        try {
            $storage = Get-Rf -Path $storagePath
        } catch {
            Write-BatLog -Message ("存储控制器缺失：{0}（{1}）" -f $storagePath, $_.Exception.Message) -Level WARN
            continue
        }
        if ($null -eq $storage) { continue }

        $controllerDocs = @($storage.StorageControllers)
        $volumeLinks = Get-BatResourceLinks -Doc $storage -Name 'Volumes' -FallbackDocs $controllerDocs
        $driveLinks = Get-BatResourceLinks -Doc $storage -Name 'Drives' -FallbackDocs $controllerDocs
        $controllers += [pscustomobject]@{
            Id      = [string]$id
            Path    = $storagePath
            Volumes = @(Get-BatLinkedObjects -Paths $volumeLinks)
            Drives  = @(Get-BatLinkedObjects -Paths $driveLinks)
        }
    }
    return [pscustomobject]@{ Controllers = $controllers }
}

# 预检入口：连接、固件门槛、槽位、存储、电源状态。任何步骤失败都返回 Ok=$false 与原因。
function Invoke-BatPrecheck {
    param(
        [Parameter(Mandatory = $true)]$HostEntry,
        [Parameter(Mandatory = $true)]$Credential,
        $FirmwareConfig = $null
    )
    $result = [pscustomobject]@{
        Ok         = $false
        Reason     = ''
        Firmware   = ''
        Slots      = @()
        Storage    = [pscustomobject]@{ Controllers = @() }
        PowerState = $null
    }

    $ip = [string](Get-BatSettingValue -Config $HostEntry -Name 'ip' -Default '')
    if ([string]::IsNullOrWhiteSpace($ip)) {
        $result.Reason = '缺少主机 IP'
        return $result
    }
    $base = if ($ip -match '^[A-Za-z][A-Za-z0-9+.\-]*://') { $ip.TrimEnd('/') } else { 'https://' + $ip.TrimEnd('/') }
    $user = [string](Get-BatSettingValue -Config $Credential -Name 'user' -Default '')
    $pass = [string](Get-BatSettingValue -Config $Credential -Name 'pass' -Default '')

    try {
        Connect-HDM -Base $base -User $user -Pass $pass -NoSessionCache -NonInteractive -Quiet
    } catch {
        $result.Reason = $_.Exception.Message
        return $result
    }

    $minHdm = [string](Get-BatSettingValue -Config $FirmwareConfig -Name 'minHdm' -Default '3.31')
    if ([string]::IsNullOrWhiteSpace($minHdm)) { $minHdm = '3.31' }
    $onUnsupported = [string](Get-BatSettingValue -Config $FirmwareConfig -Name 'onUnsupported' -Default 'gate')
    if ([string]::IsNullOrWhiteSpace($onUnsupported)) { $onUnsupported = 'gate' }

    try {
        $result.Firmware = Get-BatFirmwareVersion
    } catch {
        Write-BatLog -Message ("读取固件版本失败：{0}" -f $_.Exception.Message) -Level WARN
    }

    if (-not (Test-BatFirmwareGate -Version $result.Firmware -Min $minHdm)) {
        if ($onUnsupported -eq 'fallback') {
            Write-BatLog -Message ("固件版本 {0} 低于门槛 {1}，按 fallback 策略继续" -f $result.Firmware, $minHdm) -Level WARN
        } else {
            $result.Reason = ('FIRMWARE_TOO_OLD: 固件版本 {0} 低于门槛 {1}' -f $result.Firmware, $minHdm)
        }
    }

    $result.Slots = @(Get-BatVirtualMediaSlots)
    try {
        $result.Storage = Get-BatStorageInventory
    } catch {
        Write-BatLog -Message ("读取存储清单失败：{0}" -f $_.Exception.Message) -Level WARN
    }
    try {
        $system = Get-Rf -Path '/redfish/v1/Systems/1'
        if ($null -ne $system -and $system.PSObject.Properties.Name -contains 'PowerState') {
            $result.PowerState = [string]$system.PowerState
        }
    } catch {
        Write-BatLog -Message ("读取电源状态失败：{0}" -f $_.Exception.Message) -Level WARN
    }

    if ([string]::IsNullOrEmpty($result.Reason) -and @($result.Slots).Count -eq 0) {
        $result.Reason = '缺少虚拟介质槽位'
    }
    $result.Ok = [string]::IsNullOrEmpty($result.Reason)
    return $result
}
