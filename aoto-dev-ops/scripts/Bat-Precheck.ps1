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

# 品牌能力：按品牌决定介质后端、固件门槛与虚拟介质槽位匹配方式。
# XorcoreBMC 走只读 NFS 介质且不设固件门槛；其余品牌保持 H3C 的 SMB/3.31/Id 逻辑。
function Get-BatBrandCapabilities {
    param([AllowEmptyString()][string]$BrandName = '')
    $brand = ''
    if (-not [string]::IsNullOrWhiteSpace($BrandName)) { $brand = $BrandName.Trim() }
    if ($brand -ieq 'XorcoreBMC') {
        return [pscustomobject]@{
            Brand        = 'XorcoreBMC'
            MediaBackend = 'nfs'
            MinHdm       = ''
            SlotMatch    = 'mediaTypes'
        }
    }
    return [pscustomobject]@{
        Brand        = $brand
        MediaBackend = 'smb'
        MinHdm       = '3.31'
        SlotMatch    = 'id'
    }
}

# 虚拟介质槽位：集合成员逐个读取；按 SlotMatch（id/mediaTypes）映射 CD/HD 角色，
# 返回 Role/Id/Path/Connected/Inserted/MediaTypes/InsertAction/EjectAction；缺少 CD 或 HD 时返回空数组。
# -AllowPartial：清理场景容错，只返回实际存在的 CD/HD 角色槽位（缺一不返回空数组）。
function Get-BatVirtualMediaSlots {
    param(
        [string]$SlotMatch = 'id',
        [switch]$AllowPartial
    )
    $mode = 'id'
    if (-not [string]::IsNullOrWhiteSpace($SlotMatch)) {
        $trimmed = $SlotMatch.Trim()
        if ($trimmed -ieq 'mediaTypes') {
            $mode = 'mediaTypes'
        } elseif ($trimmed -ieq 'id') {
            $mode = 'id'
        } else {
            throw ("不支持的虚拟介质槽位匹配方式：{0}（应为 id 或 mediaTypes）" -f $SlotMatch)
        }
    }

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

        $id = [string](Get-BatSettingValue -Config $doc -Name 'Id' -Default '')
        if ([string]::IsNullOrWhiteSpace($id)) {
            $segments = @($memberPath.TrimEnd('/') -split '/')
            if ($segments.Count -gt 0) { $id = [string]$segments[$segments.Count - 1] }
        }
        $rawMediaTypes = Get-BatSettingValue -Config $doc -Name 'MediaTypes' -Default $null
        $mediaTypes = @()
        if ($null -ne $rawMediaTypes) { $mediaTypes = @($rawMediaTypes) }

        $role = ''
        if ($mode -eq 'mediaTypes') {
            if ($mediaTypes -contains 'CD') { $role = 'CD' }
            elseif ($mediaTypes -contains 'USBStick') { $role = 'HD' }
        } else {
            if ($id -ieq 'CD') { $role = 'CD' }
            elseif ($id -ieq 'HD') { $role = 'HD' }
        }
        if ([string]::IsNullOrWhiteSpace($role)) { continue }

        $insertAction = ''
        $ejectAction = ''
        $actions = Get-BatSettingValue -Config $doc -Name 'Actions' -Default $null
        if ($null -ne $actions) {
            $insertEntry = Get-BatSettingValue -Config $actions -Name '#VirtualMedia.InsertMedia' -Default $null
            if ($null -ne $insertEntry) {
                $target = [string](Get-BatSettingValue -Config $insertEntry -Name 'target' -Default '')
                if (-not [string]::IsNullOrWhiteSpace($target)) { $insertAction = $target }
            }
            $ejectEntry = Get-BatSettingValue -Config $actions -Name '#VirtualMedia.EjectMedia' -Default $null
            if ($null -ne $ejectEntry) {
                $target = [string](Get-BatSettingValue -Config $ejectEntry -Name 'target' -Default '')
                if (-not [string]::IsNullOrWhiteSpace($target)) { $ejectAction = $target }
            }
        }
        if ([string]::IsNullOrWhiteSpace($insertAction)) { $insertAction = "$memberPath/Actions/VirtualMedia.InsertMedia" }
        if ([string]::IsNullOrWhiteSpace($ejectAction)) { $ejectAction = "$memberPath/Actions/VirtualMedia.EjectMedia" }

        $slots += [pscustomobject]@{
            Role         = $role
            Id           = $id
            Path         = $memberPath
            Connected    = [bool](Get-BatSettingValue -Config $doc -Name 'Connected' -Default $false)
            Inserted     = [bool](Get-BatSettingValue -Config $doc -Name 'Inserted' -Default $false)
            MediaTypes   = $mediaTypes
            InsertAction = $insertAction
            EjectAction  = $ejectAction
        }
    }

    if (-not $AllowPartial) {
        foreach ($required in @('CD', 'HD')) {
            if (@($slots | Where-Object { $_.Role -eq $required }).Count -eq 0) {
                Write-BatLog -Message ("缺少虚拟介质槽位：{0}" -f $required) -Level WARN
                return @()
            }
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
        Ok           = $false
        Reason       = ''
        Firmware     = ''
        Brand        = ''
        MediaBackend = 'smb'
        SlotMatch    = 'id'
        Slots        = @()
        Storage      = [pscustomobject]@{ Controllers = @() }
        PowerState   = $null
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

    $brandName = ''
    if (Get-Command Get-RfCurrentBrandName -ErrorAction SilentlyContinue) {
        try { $brandName = [string](Get-RfCurrentBrandName) } catch { $brandName = '' }
    }
    $capabilities = Get-BatBrandCapabilities -BrandName $brandName
    $result.Brand = [string]$capabilities.Brand
    $result.MediaBackend = [string]$capabilities.MediaBackend
    $result.SlotMatch = [string]$capabilities.SlotMatch

    $minHdm = [string](Get-BatSettingValue -Config $FirmwareConfig -Name 'minHdm' -Default '3.31')
    if ([string]::IsNullOrWhiteSpace($minHdm)) { $minHdm = '3.31' }
    $onUnsupported = [string](Get-BatSettingValue -Config $FirmwareConfig -Name 'onUnsupported' -Default 'gate')
    if ([string]::IsNullOrWhiteSpace($onUnsupported)) { $onUnsupported = 'gate' }

    try {
        $result.Firmware = Get-BatFirmwareVersion
    } catch {
        Write-BatLog -Message ("读取固件版本失败：{0}" -f $_.Exception.Message) -Level WARN
    }

    if ([string]::IsNullOrWhiteSpace([string]$capabilities.MinHdm)) {
        Write-BatLog -Message ("品牌 {0} 跳过固件门槛校验（实际固件 {1}）" -f $result.Brand, $result.Firmware) -Level INFO
    } elseif (-not (Test-BatFirmwareGate -Version $result.Firmware -Min $minHdm)) {
        if ($onUnsupported -eq 'fallback') {
            Write-BatLog -Message ("固件版本 {0} 低于门槛 {1}，按 fallback 策略继续" -f $result.Firmware, $minHdm) -Level WARN
        } else {
            $result.Reason = ('FIRMWARE_TOO_OLD: 固件版本 {0} 低于门槛 {1}' -f $result.Firmware, $minHdm)
        }
    }

    $result.Slots = @(Get-BatVirtualMediaSlots -SlotMatch $result.SlotMatch)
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
