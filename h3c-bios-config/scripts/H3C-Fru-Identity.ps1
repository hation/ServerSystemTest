# scripts/H3C-Fru-Identity.ps1
# SN 身份注册表库（<备份目录>\fru-identity.json）：注册表读写、SN → identityId 解析、SN 关联与冲突检测，
# 供 H3C-FRU.ps1 与 GUI 共用；同时提供 -Action Link（关联旧 SN）与 -Action Migrate（存量迁移，本任务占位）入口。
#
# 设计要点：
#   - 身份以 FRU 序列号为标记，不用 host/IP（地址会变）；identityId 是本地 UUID，永不变化。
#   - 注册表与备份放同一目录，随目录搬迁；原子写入（临时文件 + Move-Item -Force），并保留 fru-identity.json.bak。
#   - 关联动作只改注册表与 sidecar 元数据，绝不移动/改名/删除任何备份文件。
#   - 被 dot-source（$Action 为空）时只定义函数：零输出、零文件写入。
#   - 时间格式统一 yyyy-MM-ddTHH:mm:ss（本地时间，无时区后缀）。
#
# 用法示例：
#   关联旧 SN：powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Fru-Identity.ps1 `
#       -Action Link -BackupDir C:\fru-backups -IdentityId <uuid> -OldSerial RIR401GN0534A01 -Yes -Json

[CmdletBinding()]
param(
    [ValidateSet('', 'Migrate', 'Link')][string]$Action = '',
    [string[]]$BackupDir = @(),
    [string]$IdentityId = '',
    [string]$OldSerial = '',
    [switch]$Force,
    [switch]$Apply,
    [switch]$Json,
    [switch]$Yes,
    [string]$OutDir
)

# 最近一次 Read-FruIdentityFile 的告警（注册表损坏/从备份恢复等）；每次读取前重置
$script:FruIdentityWarning = ''

# 注册表文件路径：<BackupDir>\fru-identity.json；BackupDir 为空时落到当前目录。
function Get-FruIdentityFilePath {
    param([string]$BackupDir)
    $dir = [string]$BackupDir
    if ([string]::IsNullOrWhiteSpace($dir)) { $dir = (Get-Location).Path }
    return (Join-Path ([IO.Path]::GetFullPath($dir)) 'fru-identity.json')
}

# 注册表统一时间串：yyyy-MM-ddTHH:mm:ss（本地时间，无时区后缀）
function Get-FruIdentityNow {
    return (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
}

# 把 JSON 文件读成对象；文件缺失/内容为空/解析失败一律返回 $null（不 throw）
function Read-FruIdentityJson {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try {
        $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return $null }
        if ($obj -is [string] -or $obj -is [System.ValueType]) { return $null }
        return $obj
    } catch {
        return $null
    }
}

# 设置对象属性（不存在则新增）：注册表来自手工编辑/迁移时可能缺字段，直接赋值会抛异常
function Set-FruIdentityProperty {
    param($Object, [string]$Name, $Value)
    if ($null -eq $Object) { return }
    if ($null -ne $Object.PSObject.Properties[$Name]) { $Object.$Name = $Value }
    else { $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

# 归一化注册表结构：devices/backups 恒为数组、schemaVersion 缺省补 1、每个设备的 serials 恒为数组
function New-FruIdentityObject {
    param([AllowNull()]$Source)
    $devices = @()
    $backups = @()
    $version = 1
    if ($null -ne $Source) {
        $v = 0
        try { $v = [int]$Source.schemaVersion } catch { $v = 0 }
        if ($v -gt 0) { $version = $v }
        foreach ($d in @($Source.devices)) {
            if ($null -eq $d) { continue }
            $serials = @()
            foreach ($s in @($d.serials)) { if ($null -ne $s) { $serials += $s } }
            Set-FruIdentityProperty -Object $d -Name 'serials' -Value $serials
            $devices += $d
        }
        foreach ($b in @($Source.backups)) { if ($null -ne $b) { $backups += $b } }
    }
    return [pscustomobject]@{
        schemaVersion = $version
        devices       = $devices
        backups       = $backups
    }
}

# 读注册表：主文件损坏时用 fru-identity.json.bak 恢复并设 $script:FruIdentityWarning；
# 主/备都不可用时返回空结构（不 throw）。目录不存在也返回空结构，且不创建任何目录/文件。
function Read-FruIdentityFile {
    param([string]$BackupDir)
    $script:FruIdentityWarning = ''
    $path = Get-FruIdentityFilePath -BackupDir $BackupDir
    $obj = $null
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $obj = Read-FruIdentityJson -Path $path
        if ($null -eq $obj) {
            $obj = Read-FruIdentityJson -Path ($path + '.bak')
            if ($null -ne $obj) {
                $script:FruIdentityWarning = '身份注册表损坏，已从备份 fru-identity.json.bak 恢复'
            } else {
                $script:FruIdentityWarning = '身份注册表损坏且没有可用备份，已按空注册表处理'
            }
        }
    }
    return (New-FruIdentityObject -Source $obj)
}

# 保存注册表（原子写）：目录不存在则创建；已有主文件先整份复制为 .bak；
# 先写 fru-identity.json.tmp 再 Move-Item -Force 覆盖，避免中途失败留下半个文件。
function Save-FruIdentityFile {
    param([string]$BackupDir, $Identity)
    if ($null -eq $Identity) { throw '未指定身份注册表内容，无法保存' }
    $path = Get-FruIdentityFilePath -BackupDir $BackupDir
    $dir = Split-Path -Parent $path
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir -PathType Container)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        Copy-Item -LiteralPath $path -Destination ($path + '.bak') -Force
    }
    $json = $Identity | ConvertTo-Json -Depth 8
    $tmp = $path + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($true)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

# 在注册表里按 SN 查设备条目（serials[] 命中即返回）；未命中/入参为空返回 $null
function Find-FruIdentityBySerial {
    param($Identity, [string]$Serial)
    if ($null -eq $Identity) { return $null }
    if ([string]::IsNullOrWhiteSpace($Serial)) { return $null }
    foreach ($d in @($Identity.devices)) {
        if ($null -eq $d) { continue }
        foreach ($s in @($d.serials)) {
            if ($null -eq $s) { continue }
            if ([string]$s.value -eq $Serial) { return $d }
        }
    }
    return $null
}

# 登记设备身份：同 SN 命中则复用 identityId 并刷新 currentSerial/deviceId/deviceName/lastHost；
# 新 SN 则新建 identityId（serials 1 条、legacy=$false）。内部 Read→改→Save，返回 identityId 字符串。
# -Serial 为空白时 throw（系统边界输入，拒绝写入无 SN 的身份）。
function Register-FruIdentityDevice {
    param(
        [string]$BackupDir,
        [string]$Serial,
        [int]$DeviceId = -1,
        [string]$DeviceName = '',
        [string]$BoardPartNumber = '',
        # $Host 是 PowerShell 只读自动变量，参数只能另起名并用别名保持 -Host 调用兼容
        [Alias('Host')][string]$LastHost = ''
    )
    if ([string]::IsNullOrWhiteSpace($Serial)) {
        throw '序列号不能为空，无法登记 FRU 设备身份'
    }
    $identity = Read-FruIdentityFile -BackupDir $BackupDir
    $hit = Find-FruIdentityBySerial -Identity $identity -Serial $Serial
    if ($null -ne $hit) {
        Set-FruIdentityProperty -Object $hit -Name 'currentSerial' -Value ([string]$Serial)
        if ($DeviceId -ge 0) { Set-FruIdentityProperty -Object $hit -Name 'deviceId' -Value ([int]$DeviceId) }
        if (-not [string]::IsNullOrWhiteSpace($DeviceName)) { Set-FruIdentityProperty -Object $hit -Name 'deviceName' -Value ([string]$DeviceName) }
        if (-not [string]::IsNullOrWhiteSpace($LastHost)) { Set-FruIdentityProperty -Object $hit -Name 'lastHost' -Value ([string]$LastHost) }
        if (-not [string]::IsNullOrWhiteSpace($BoardPartNumber)) { Set-FruIdentityProperty -Object $hit -Name 'boardPartNumber' -Value ([string]$BoardPartNumber) }
        Save-FruIdentityFile -BackupDir $BackupDir -Identity $identity
        return [string]$hit.identityId
    }
    $newId = [guid]::NewGuid().ToString()
    $entry = [pscustomobject]@{
        identityId      = $newId
        serials         = @([pscustomobject]@{ value = [string]$Serial; firstSeen = (Get-FruIdentityNow) })
        currentSerial   = [string]$Serial
        deviceId        = [int]$DeviceId
        deviceName      = [string]$DeviceName
        boardPartNumber = [string]$BoardPartNumber
        lastHost        = [string]$LastHost
        legacy          = $false
    }
    $identity.devices = @($identity.devices) + @($entry)
    Save-FruIdentityFile -BackupDir $BackupDir -Identity $identity
    return $newId
}

# 解析当前设备所属身份：先按 SN 精确查 serials[]；查不到且设备号有效、设备名非空时按
# deviceId + deviceName 完全相等兜底；仍无命中返回 $null。
function Get-FruIdentityForDevice {
    param(
        [string]$BackupDir,
        [string]$Serial,
        [int]$DeviceId = -1,
        [string]$DeviceName = ''
    )
    $identity = Read-FruIdentityFile -BackupDir $BackupDir
    $hit = Find-FruIdentityBySerial -Identity $identity -Serial $Serial
    if ($null -ne $hit) { return [string]$hit.identityId }
    if ($DeviceId -lt 0 -or [string]::IsNullOrWhiteSpace($DeviceName)) { return $null }
    foreach ($d in @($identity.devices)) {
        if ($null -eq $d) { continue }
        $dId = -1
        try { if ($null -ne $d.deviceId) { $dId = [int]$d.deviceId } } catch { $dId = -1 }
        if ($dId -ne $DeviceId) { continue }
        if ([string]$d.deviceName -eq $DeviceName) { return [string]$d.identityId }
    }
    return $null
}

# 登记一个备份文件到 backups[]（按文件名去重，已存在则不重复追加，幂等）；
# 追加项含 file/identityId/serialAtBackup/deviceId/deviceName/host/time（file 只存文件名）。
function Register-FruIdentityBackup {
    param(
        [string]$BackupDir,
        $Identity,
        [string]$File,
        [string]$IdentityId,
        [string]$Serial,
        [int]$DeviceId = -1,
        [string]$DeviceName = '',
        [Alias('Host')][string]$LastHost = ''
    )
    if ([string]::IsNullOrWhiteSpace($File)) { return }
    if ($null -eq $Identity) { $Identity = Read-FruIdentityFile -BackupDir $BackupDir }
    $name = Split-Path -Leaf $File
    foreach ($b in @($Identity.backups)) {
        if ($null -eq $b) { continue }
        if ([string]$b.file -eq $name) { return }
    }
    $entry = [pscustomobject]@{
        file           = $name
        identityId     = [string]$IdentityId
        serialAtBackup = [string]$Serial
        deviceId       = [int]$DeviceId
        deviceName     = [string]$DeviceName
        host           = [string]$LastHost
        time           = (Get-FruIdentityNow)
    }
    $Identity.backups = @($Identity.backups) + @($entry)
    Save-FruIdentityFile -BackupDir $BackupDir -Identity $Identity
}

# 更新某备份文件的 sidecar 元数据里的 identityId（<file>.meta.json / <file>.json / <file 换 .json> /
# *-backup.json 内嵌）。只改已存在的元数据；缺失或写失败静默忽略——sidecar 问题不得让关联失败。
function Update-FruBackupSidecarIdentity {
    param([string]$BackupDir, [string]$File, [string]$IdentityId)
    if ([string]::IsNullOrWhiteSpace($File)) { return }
    $dir = Split-Path -Parent (Get-FruIdentityFilePath -BackupDir $BackupDir)
    $full = Join-Path $dir $File
    $targets = @()
    if ($File -like '*-backup.json') {
        $targets += $full
    } else {
        $targets += ($full + '.meta.json')
        $targets += ($full + '.json')
        $jsonVariant = [IO.Path]::ChangeExtension($full, '.json')
        if ($jsonVariant -ne $full -and $jsonVariant -ne ($full + '.json')) { $targets += $jsonVariant }
    }
    foreach ($t in $targets) {
        if (-not (Test-Path -LiteralPath $t -PathType Leaf)) { continue }
        $obj = Read-FruIdentityJson -Path $t
        if ($null -eq $obj) { continue }
        try {
            Set-FruIdentityProperty -Object $obj -Name 'identityId' -Value ([string]$IdentityId)
            $json = $obj | ConvertTo-Json -Depth 6
            [IO.File]::WriteAllText($t, $json, (New-Object System.Text.UTF8Encoding($true)))
        } catch { }
    }
}

# 把旧 SN 关联到指定身份（只追加不合并）：
#   1) 身份不存在 → ok=false、reason 含「未找到」；
#   2) 旧 SN 已在本身份 serials → ok=true、reason「已关联」（幂等）；
#   3) 旧 SN 已属其它身份 → ok=false、reason 含「冲突」并回报 conflictIdentityId，注册表不落盘；
#   4) 该 SN 名下备份的设备名（无则设备号）与本设备不一致 → 未 -Force 时 ok=false、reason 含「不一致」；
#   5) 通过：追加 { value; firstSeen; linkedFrom=本设备 currentSerial; linkedAt }，把该 SN 名下 backups[].identityId
#      指向本身份，落盘，并尽力更新相关 sidecar。movedFiles 恒为空（不改名/不移动任何文件）。
function Add-FruIdentitySerial {
    param(
        [string]$BackupDir,
        [string]$IdentityId,
        [string]$OldSerial,
        [switch]$Force
    )
    $result = [pscustomobject]@{ ok = $false; reason = ''; conflictIdentityId = ''; movedFiles = @() }
    if ([string]::IsNullOrWhiteSpace($IdentityId)) {
        $result.reason = '未指定身份（identityId 为空），无法关联旧序列号'
        return $result
    }
    if ([string]::IsNullOrWhiteSpace($OldSerial)) {
        $result.reason = '旧序列号为空，无法关联'
        return $result
    }
    $identity = Read-FruIdentityFile -BackupDir $BackupDir
    $target = $null
    foreach ($d in @($identity.devices)) {
        if ($null -eq $d) { continue }
        if ([string]$d.identityId -eq $IdentityId) { $target = $d; break }
    }
    if ($null -eq $target) {
        $result.reason = ('未找到身份 {0}，无法关联旧序列号' -f $IdentityId)
        return $result
    }
    foreach ($s in @($target.serials)) {
        if ($null -eq $s) { continue }
        if ([string]$s.value -eq $OldSerial) {
            $result.ok = $true
            $result.reason = '已关联'
            return $result
        }
    }
    $other = Find-FruIdentityBySerial -Identity $identity -Serial $OldSerial
    if ($null -ne $other -and [string]$other.identityId -ne $IdentityId) {
        $result.reason = ('旧序列号 {0} 已属于另一个设备身份，关联冲突，需人工处理' -f $OldSerial)
        $result.conflictIdentityId = [string]$other.identityId
        return $result
    }

    # 证据比对：只看该 SN 名下的备份记录，设备名（无则设备号）与本设备不一致即视为「设备名明显不符」
    $targetName = [string]$target.deviceName
    $targetId = -1
    try { if ($null -ne $target.deviceId) { $targetId = [int]$target.deviceId } } catch { $targetId = -1 }
    $mismatch = $false
    foreach ($b in @($identity.backups)) {
        if ($null -eq $b) { continue }
        if ([string]$b.serialAtBackup -ne $OldSerial) { continue }
        $entryName = [string]$b.deviceName
        if (-not [string]::IsNullOrWhiteSpace($entryName)) {
            if ($entryName -ne $targetName) { $mismatch = $true; break }
        } else {
            $entryId = -1
            try { if ($null -ne $b.deviceId) { $entryId = [int]$b.deviceId } } catch { $entryId = -1 }
            if ($entryId -lt 0 -or $entryId -ne $targetId) { $mismatch = $true; break }
        }
    }
    if ($mismatch -and -not $Force) {
        $result.reason = ('旧序列号 {0} 的备份记录与本设备（{1}#{2}）的设备名/设备号不一致，默认禁止关联（确认同一块板后可强制关联）' -f $OldSerial, $targetName, $targetId)
        return $result
    }

    $now = Get-FruIdentityNow
    $linkedFrom = [string]$target.currentSerial
    $newSerial = [pscustomobject]@{
        value      = [string]$OldSerial
        firstSeen  = $now
        linkedFrom = $linkedFrom
        linkedAt   = $now
    }
    Set-FruIdentityProperty -Object $target -Name 'serials' -Value (@($target.serials) + @($newSerial))

    $linkedFiles = @()
    foreach ($b in @($identity.backups)) {
        if ($null -eq $b) { continue }
        if ([string]$b.serialAtBackup -ne $OldSerial) { continue }
        Set-FruIdentityProperty -Object $b -Name 'identityId' -Value ([string]$IdentityId)
        $linkedFiles += [string]$b.file
    }
    Save-FruIdentityFile -BackupDir $BackupDir -Identity $identity
    foreach ($f in $linkedFiles) {
        Update-FruBackupSidecarIdentity -BackupDir $BackupDir -File $f -IdentityId $IdentityId
    }
    $result.ok = $true
    $result.reason = ('已把旧序列号 {0} 关联到本设备' -f $OldSerial)
    return $result
}

# 扫描 <BackupDir>\*.bin，按 SN 分组返回「未被任何在线身份认领」的备份：
#   @{ serial; count; lastTime; deviceIds=@(); files=@() }
# 命名兼容：FRU-<SN>-dev<id>-<name>-<ts>.bin（新）与 FRU-<SN|IP>-<ts>.bin（旧）；
# ident 为 NOSN/空/IPv4 一律跳过（IP 不是 SN）；已在注册表 devices[].serials[] 里的 SN 视为已认领。
# 输出契约：逐个输出分组对象（无结果为空），调用方用 @() 包裹。
function Get-FruUnclaimedBackups {
    param([string]$BackupDir)
    $dir = Split-Path -Parent (Get-FruIdentityFilePath -BackupDir $BackupDir)
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return }
    $identity = Read-FruIdentityFile -BackupDir $BackupDir
    $claimed = @{}
    foreach ($d in @($identity.devices)) {
        if ($null -eq $d) { continue }
        foreach ($s in @($d.serials)) {
            if ($null -eq $s) { continue }
            $v = [string]$s.value
            if ([string]::IsNullOrWhiteSpace($v)) { continue }
            $claimed[$v.ToLowerInvariant()] = $true
        }
    }
    $namedPattern = '^FRU-(?<ident>.+?)-dev(?<id>\d+)-(?<name>.*)-(?<ts>\d{14})\.bin$'
    $legacyPattern = '^FRU-(?<ident>.+)-(?<ts>\d{14})\.bin$'
    $acc = [ordered]@{}
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Filter '*.bin' | Sort-Object Name)) {
        $devId = -1
        $m = [regex]::Match($f.Name, $namedPattern)
        if ($m.Success) {
            $devId = [int]$m.Groups['id'].Value
        } else {
            $m = [regex]::Match($f.Name, $legacyPattern)
            if (-not $m.Success) { continue }
        }
        $ident = [string]$m.Groups['ident'].Value
        if ([string]::IsNullOrWhiteSpace($ident)) { continue }
        if ($ident -eq 'NOSN') { continue }
        if ($ident -match '^\d{1,3}(\.\d{1,3}){3}$') { continue }
        $key = $ident.ToLowerInvariant()
        if ($claimed.ContainsKey($key)) { continue }
        if (-not $acc.Contains($key)) {
            $acc[$key] = [pscustomobject]@{
                serial    = $ident
                count     = 0
                lastWrite = $f.LastWriteTime
                ids       = @()
                files     = @()
            }
        }
        $g = $acc[$key]
        $g.count = [int]$g.count + 1
        if ($f.LastWriteTime -gt $g.lastWrite) { $g.lastWrite = $f.LastWriteTime }
        if ($devId -ge 0) { $g.ids = @($g.ids) + @($devId) }
        $g.files = @($g.files) + @([string]$f.Name)
    }
    foreach ($key in $acc.Keys) {
        $g = $acc[$key]
        $ids = @()
        if (@($g.ids).Count -gt 0) { $ids = @($g.ids | Sort-Object -Unique) }
        [pscustomobject]@{
            serial    = [string]$g.serial
            count     = [int]$g.count
            lastTime  = $g.lastWrite.ToString('yyyy-MM-ddTHH:mm:ss')
            deviceIds = @($ids)
            files     = @(@($g.files) | Sort-Object)
        }
    }
}

# 读某备份文件的元数据（sidecar 或 *-backup.json 内嵌），无元数据/解析失败返回 $null。
# 取值顺序（第一个存在的来源生效）：<Path>.meta.json → <Path>.json → <Path 换成 .json> → -Path 自身（*-backup.json）。
# 返回对象至少含 identityId / serialAtBackup（源自 serialAtBackup，旧字段 sn 降级）/ deviceId（缺 -1）/ deviceName / host。
function Get-FruBackupMeta {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    $full = [IO.Path]::GetFullPath($Path)
    $candidates = @()
    if ($full -like '*-backup.json') {
        $candidates += $full
    } else {
        $candidates += ($full + '.meta.json')
        $candidates += ($full + '.json')
        $jsonVariant = [IO.Path]::ChangeExtension($full, '.json')
        if ($jsonVariant -ne $full -and $jsonVariant -ne ($full + '.json')) { $candidates += $jsonVariant }
    }
    foreach ($c in $candidates) {
        if (-not (Test-Path -LiteralPath $c -PathType Leaf)) { continue }
        $obj = Read-FruIdentityJson -Path $c
        if ($null -eq $obj) { return $null }
        $serial = [string]$obj.serialAtBackup
        if ([string]::IsNullOrWhiteSpace($serial)) { $serial = [string]$obj.sn }
        $devId = -1
        try { if ($null -ne $obj.deviceId) { $devId = [int]$obj.deviceId } } catch { $devId = -1 }
        return [pscustomobject]@{
            identityId     = [string]$obj.identityId
            serialAtBackup = $serial
            deviceId       = $devId
            deviceName     = [string]$obj.deviceName
            host           = [string]$obj.host
        }
    }
    return $null
}

# ===== 命令行入口（被 dot-source 时 $Action 为空，以下分支都不执行）=====

# -Action Link：把旧 SN 关联到指定身份（GUI/脚本共用；-Json 输出结构化结果，ok=false 时 exit 1）
if ($Action -eq 'Link') {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $dir = ''
    foreach ($d in @($BackupDir)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$d)) { $dir = [string]$d; break }
    }
    if ([string]::IsNullOrWhiteSpace($dir)) {
        [Console]::Error.WriteLine('错误：未指定备份目录（-BackupDir）')
        exit 1
    }
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
        [Console]::Error.WriteLine(('错误：备份目录不存在：{0}' -f $dir))
        exit 1
    }
    $res = Add-FruIdentitySerial -BackupDir $dir -IdentityId $IdentityId -OldSerial $OldSerial -Force:$Force
    $linked = 0
    $identity = Read-FruIdentityFile -BackupDir $dir
    foreach ($b in @($identity.backups)) {
        if ($null -eq $b) { continue }
        if ([string]$b.serialAtBackup -eq [string]$OldSerial) { $linked++ }
    }
    $body = [ordered]@{
        success            = [bool]$res.ok
        action             = 'Link'
        identityId         = [string]$IdentityId
        oldSerial          = [string]$OldSerial
        ok                 = [bool]$res.ok
        reason             = [string]$res.reason
        conflictIdentityId = [string]$res.conflictIdentityId
        linkedBackups      = [int]$linked
    }
    if (-not [string]::IsNullOrWhiteSpace($OutDir)) {
        if (-not (Test-Path -LiteralPath $OutDir -PathType Container)) {
            New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
        }
        [IO.File]::WriteAllText((Join-Path $OutDir 'result.json'), ($body | ConvertTo-Json -Compress -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
    }
    if ($Json) {
        Write-Output ($body | ConvertTo-Json -Compress -Depth 6)
    } elseif ($res.ok) {
        Write-Output ('关联成功：{0}' -f $res.reason)
    } elseif (-not [string]::IsNullOrWhiteSpace([string]$res.conflictIdentityId)) {
        Write-Output ('关联失败：{0}（冲突身份：{1}）' -f $res.reason, $res.conflictIdentityId)
    } else {
        Write-Output ('关联失败：{0}' -f $res.reason)
    }
    if (-not $res.ok) { exit 1 }
    exit 0
}

# -Action Migrate：存量备份迁移（Task 7 实现），本任务只保留入口守卫
if ($Action -eq 'Migrate') {
    [Console]::Error.WriteLine('迁移功能将在后续任务提供')
    exit 1
}
