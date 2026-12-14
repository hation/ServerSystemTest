# scripts/H3C-Fru-Identity.ps1
# SN 身份注册表库（<备份目录>\fru-identity.json）：注册表读写、SN → identityId 解析、SN 关联与冲突检测，
# 供 H3C-FRU.ps1 与 GUI 共用；同时提供 -Action Link（关联旧 SN）与 -Action Migrate（存量迁移）入口。
#
# 设计要点：
#   - 身份以 FRU 序列号为标记，不用 host/IP（地址会变）；identityId 是本地 UUID，永不变化。
#   - 占位 SN（空白 / N/A / NOSN / IPv4 字面量）不作身份键：不写入 serials[]，只用设备号+设备名定位。
#   - 注册表与备份放同一目录，随目录搬迁；原子写入（临时文件 + Move-Item -Force），并保留 fru-identity.json.bak。
#   - 主文件损坏且 .bak 可用时，先把损坏文件另存为 fru-identity.json.corrupt-<ts>，再用 .bak 内容原子重建主文件。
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

# 身份链/备份元数据用的主机标记（Ruling-36）：去 http(s):// 前缀、去尾部 / 与路径、去 :端口、
# 非法字符替换为 -、小写、空白 → unknown。只用于身份登记/解析与展示，不参与旧备份的跨主机硬校验。
function Get-FruIdentityHostPart {
    param([string]$Address)
    $h = ([string]$Address).Trim()
    $h = $h -replace '(?i)^https?://', ''
    $h = $h.TrimEnd('/')
    $slash = $h.IndexOf('/')
    if ($slash -ge 0) { $h = $h.Substring(0, $slash) }
    if ($h.StartsWith('[')) {
        $end = $h.IndexOf(']')
        if ($end -gt 0) { $h = $h.Substring(1, $end - 1) } else { $h = $h.Trim('[', ']') }
    } elseif (($h.IndexOf(':') -ge 0) -and ($h.IndexOf(':') -eq $h.LastIndexOf(':'))) {
        # IPv4 / 主机名 + 端口：去掉 :端口 后缀（非方括号 IPv6 有多个冒号，原样保留）
        $h = $h.Substring(0, $h.IndexOf(':'))
    }
    $h = $h -replace '[^A-Za-z0-9\.\-_]', '-'
    if ([string]::IsNullOrWhiteSpace($h)) { $h = 'unknown' }
    return $h.ToLowerInvariant()
}

# 判断是否「占位 SN」（不能作为身份键）：空白、N/A、NOSN、IPv4 字面量。
# 占位 SN 会被多台设备共用（如两块板都改成 N/A），一旦进 serials[] 会让按 SN 反查串号。
function Test-FruPlaceholderSerial {
    param([string]$Serial)
    $s = ([string]$Serial).Trim()
    if ([string]::IsNullOrWhiteSpace($s)) { return $true }
    if ($s -ieq 'N/A') { return $true }
    if ($s -ieq 'NOSN') { return $true }
    if ($s -match '^\d{1,3}(\.\d{1,3}){3}$') { return $true }
    return $false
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

# 主文件损坏、.bak 可用时用它修复主文件：先把损坏主文件另存为 fru-identity.json.corrupt-<yyyyMMddHHmmss>
# （重名时追加 -1/-2…，绝不覆盖已有文件），再用 .bak 字节原子重建主文件（写 .tmp 后 Move-Item -Force）。
# 这样 .bak 始终是可用快照，不会被后续保存把「损坏内容」转存进 .bak。任何失败都不 throw，返回 $false。
function Repair-FruIdentityPrimaryFromBackup {
    param([string]$Path, [string]$BackupPath)
    try {
        if (-not (Test-Path -LiteralPath $BackupPath -PathType Leaf)) { return $false }
        $suffix = Get-Date -Format 'yyyyMMddHHmmss'
        $corruptPath = $Path + '.corrupt-' + $suffix
        $index = 1
        while (Test-Path -LiteralPath $corruptPath) {
            $corruptPath = $Path + '.corrupt-' + $suffix + '-' + $index
            $index++
        }
        Copy-Item -LiteralPath $Path -Destination $corruptPath -Force
        $tmp = $Path + '.tmp'
        [IO.File]::WriteAllBytes($tmp, [IO.File]::ReadAllBytes($BackupPath))
        Move-Item -LiteralPath $tmp -Destination $Path -Force
        return $true
    } catch {
        return $false
    }
}

# 读注册表：主文件损坏时用 fru-identity.json.bak 恢复（同时重建主文件）并设 $script:FruIdentityWarning；
# 主/备都不可用时返回空结构（不 throw）。目录不存在也返回空结构，且不创建任何目录/文件。
# -NoRepair（只读场景，如迁移 dry-run）：主文件损坏时只读 .bak 并告警，不重建主文件、不写 .corrupt-*，
# 保证「只读」调用零写盘；默认 false 时行为与既有完全一致。
function Read-FruIdentityFile {
    param([string]$BackupDir, [switch]$NoRepair)
    $script:FruIdentityWarning = ''
    $path = Get-FruIdentityFilePath -BackupDir $BackupDir
    $obj = $null
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $obj = Read-FruIdentityJson -Path $path
        if ($null -eq $obj) {
            $bakPath = $path + '.bak'
            $bakObj = Read-FruIdentityJson -Path $bakPath
            if ($null -ne $bakObj) {
                $obj = $bakObj
                if ($NoRepair) {
                    $script:FruIdentityWarning = '身份注册表损坏，已只读使用备份 fru-identity.json.bak（未重建主文件）'
                } else {
                    # 重建失败不影响本次读取：仍返回 .bak 内容并保留告警
                    $null = Repair-FruIdentityPrimaryFromBackup -Path $path -BackupPath $bakPath
                    $script:FruIdentityWarning = '身份注册表损坏，已从备份 fru-identity.json.bak 恢复'
                }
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
    if ([string]::IsNullOrWhiteSpace([string]$BackupDir)) {
        throw '未指定备份目录（-BackupDir 为空），无法保存身份注册表'
    }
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

# 在注册表里按 SN 查设备条目（serials[] 命中即返回）；未命中/入参为空/占位 SN 返回 $null
function Find-FruIdentityBySerial {
    param($Identity, [string]$Serial)
    if ($null -eq $Identity) { return $null }
    if ([string]::IsNullOrWhiteSpace($Serial)) { return $null }
    # 占位 SN 不是身份键：不做 SN 匹配（否则 N/A 会把多台设备串成一个身份）
    if (Test-FruPlaceholderSerial -Serial $Serial) { return $null }
    foreach ($d in @($Identity.devices)) {
        if ($null -eq $d) { continue }
        foreach ($s in @($d.serials)) {
            if ($null -eq $s) { continue }
            if ([string]$s.value -eq $Serial) { return $d }
        }
    }
    return $null
}

# 按「设备号 + 设备名」精确匹配设备条目（两者都有效才算命中）；未命中返回 $null
function Find-FruIdentityByDevice {
    param($Identity, [int]$DeviceId, [string]$DeviceName)
    if ($null -eq $Identity) { return $null }
    if ($DeviceId -lt 0 -or [string]::IsNullOrWhiteSpace($DeviceName)) { return $null }
    foreach ($d in @($Identity.devices)) {
        if ($null -eq $d) { continue }
        $dId = -1
        try { if ($null -ne $d.deviceId) { $dId = [int]$d.deviceId } } catch { $dId = -1 }
        if ($dId -ne $DeviceId) { continue }
        if ([string]$d.deviceName -eq $DeviceName) { return $d }
    }
    return $null
}

# 槽位兜底的「主机兼容」判定（Ruling-18）：同一备份目录会同时纳管多台机器，dev9/RISERA、dev15/BMC
# 这类槽位在每台机器上都重复。命中身份的 lastHost 为空（来源不明，沿用旧行为）或与本次 -Host 相同
# （Trim 后不区分大小写；两边都空视为相同）才视为同一台机器；lastHost 非空且与本次不同 → 另一台机器。
function Test-FruIdentityHostCompatible {
    param([string]$HitHost, [string]$InputHost)
    $hit = ([string]$HitHost).Trim()
    if ([string]::IsNullOrWhiteSpace($hit)) { return $true }
    $input = ([string]$InputHost).Trim()
    if ([string]::IsNullOrWhiteSpace($input)) { return $false }
    return ($hit -ieq $input)
}

# 同槽位候选选择（Ruling-21，Register 与 Get-FruIdentityForDevice 共用，避免两处策略不一致）：
# 候选 = deviceId+deviceName 完全相同且 host 兼容（Test-FruIdentityHostCompatible 通过）；
# 多个候选优先 lastHost 与本次 -Host 完全相同（Trim 后 -ieq）的那条，仍多个按注册表顺序取第一条；
# 无候选返回 $null（由调用方新建身份或判为未知，绝不 throw —— 备份不能被挡）。
function Select-FruIdentityByDeviceAndHost {
    # $Host 是 PowerShell 只读自动变量，参数只能另起名并用别名保持 -Host 调用兼容
    param($Identity, [int]$DeviceId, [string]$DeviceName, [Alias('Host')][string]$HostName)
    if ($null -eq $Identity) { return $null }
    if ($DeviceId -lt 0 -or [string]::IsNullOrWhiteSpace($DeviceName)) { return $null }
    $inputHost = ([string]$HostName).Trim()
    $selected = $null
    foreach ($d in @($Identity.devices)) {
        if ($null -eq $d) { continue }
        $dId = -1
        try { if ($null -ne $d.deviceId) { $dId = [int]$d.deviceId } } catch { $dId = -1 }
        if ($dId -ne $DeviceId) { continue }
        if ([string]$d.deviceName -ne $DeviceName) { continue }
        if (-not (Test-FruIdentityHostCompatible -HitHost ([string]$d.lastHost) -InputHost $HostName)) { continue }
        if (([string]$d.lastHost).Trim() -ieq $inputHost) { return $d }
        if ($null -eq $selected) { $selected = $d }
    }
    return $selected
}

# 登记设备身份：内部 Read→改→Save，返回 identityId 字符串。
# 匹配顺序：真实 SN 先按 SN 查，未命中再按 deviceId+deviceName+主机兼容兜底（同一台机器的同一槽位不新建
# 身份，并把该 SN 入链）；占位 SN（空白/N/A/NOSN/IPv4）跳过 SN 匹配、只按槽位查，且不写入 serials[]
# （currentSerial 照写）。槽位兜底命中身份的 lastHost 非空且与本次 -Host 不同 → 视为另一台机器的同号槽位，
# 新建身份（不 throw，备份不能被挡）；候选选择由 Select-FruIdentityByDeviceAndHost 统一（优先 lastHost 与本次
# 完全相同的那条），因主机不兼容而新建身份时输出一条 Verbose 留痕（Ruling-22）。
# -Serial 为空白时 throw；占位 SN 且设备号/设备名无效时 throw（无法识别设备）。
# 真实 SN 命中某身份但两侧槽位都有效却不一致 → throw（同一 SN 出现在两台设备，注册表不落盘）。
# 注册表刚从备份恢复时输出告警但仍落盘（不阻断，避免备份链断掉）；字段无变化时不保存（不轮换 .bak）。
# -Legacy（存量迁移用，默认 false）：只在**新建**身份时把 legacy 置 $true；命中既有身份时不改 legacy
# （避免把在用的活身份标成 legacy）。其余行为不变。
function Register-FruIdentityDevice {
    param(
        [string]$BackupDir,
        [string]$Serial,
        [int]$DeviceId = -1,
        [string]$DeviceName = '',
        [string]$BoardPartNumber = '',
        # $Host 是 PowerShell 只读自动变量，参数只能另起名并用别名保持 -Host 调用兼容
        [Alias('Host')][string]$LastHost = '',
        [switch]$Legacy
    )
    if ([string]::IsNullOrWhiteSpace([string]$BackupDir)) {
        throw '未指定备份目录（-BackupDir 为空），无法登记设备身份'
    }
    if ([string]::IsNullOrWhiteSpace($Serial)) {
        throw '序列号不能为空，无法登记 FRU 设备身份'
    }
    $isPlaceholder = Test-FruPlaceholderSerial -Serial $Serial
    $identity = Read-FruIdentityFile -BackupDir $BackupDir
    if (-not [string]::IsNullOrWhiteSpace([string]$script:FruIdentityWarning)) {
        Write-Warning ('身份注册表已从备份恢复：{0}' -f $script:FruIdentityWarning)
    }

    $matchedBy = ''
    $hit = $null
    if (-not $isPlaceholder) {
        $hit = Find-FruIdentityBySerial -Identity $identity -Serial $Serial
        if ($null -ne $hit) { $matchedBy = 'serial' }
    }
    if ($null -eq $hit) {
        # Ruling-18：槽位兜底必须叠主机兼容判定，否则两台机器的 dev9/RISERA 会被合并成一条身份链
        $hit = Select-FruIdentityByDeviceAndHost -Identity $identity -DeviceId $DeviceId -DeviceName $DeviceName -Host $LastHost
        if ($null -ne $hit) { $matchedBy = 'device' }
    }
    if ($null -eq $hit -and $DeviceId -ge 0 -and -not [string]::IsNullOrWhiteSpace($DeviceName)) {
        # Ruling-22：同槽位已有身份但因主机不兼容被跳过时留痕（新建身份不可避免，但要提示重名槽位已存在）
        $skippedHosts = @()
        foreach ($d in @($identity.devices)) {
            if ($null -eq $d) { continue }
            $dId = -1
            try { if ($null -ne $d.deviceId) { $dId = [int]$d.deviceId } } catch { $dId = -1 }
            if ($dId -ne $DeviceId) { continue }
            if ([string]$d.deviceName -ne $DeviceName) { continue }
            $skippedHosts += ([string]$d.lastHost)
        }
        if (@($skippedHosts).Count -gt 0) {
            Write-Verbose ('同槽位设备 {0}(ID {1}) 已有身份，但主机不兼容（已登记 lastHost={2}，本次 Host={3}），改为新建身份' -f $DeviceName, $DeviceId, ((@($skippedHosts) -join '/')), $LastHost)
        }
    }
    if ($null -eq $hit -and $isPlaceholder -and ($DeviceId -lt 0 -or [string]::IsNullOrWhiteSpace($DeviceName))) {
        throw ('无法识别设备：序列号 {0} 是占位值，不能作为身份键；请提供真实序列号，或同时提供设备号与设备名' -f $Serial)
    }
    # Ruling-17：SN 命中某身份，但本次入参与该身份的槽位信息都有效且彼此不一致
    # → 同一 SN 出现在两台设备上，直接拒绝（注册表不落盘，currentSerial/lastHost 等都不改）。
    # 两侧槽位一致（同一台设备再登记）或命中身份槽位无效（迁移/legacy）→ 正常复用。
    if ($matchedBy -eq 'serial') {
        $hitId = -1
        try { if ($null -ne $hit.deviceId) { $hitId = [int]$hit.deviceId } } catch { $hitId = -1 }
        $hitName = [string]$hit.deviceName
        $inputSlotValid = ($DeviceId -ge 0 -and -not [string]::IsNullOrWhiteSpace($DeviceName))
        $hitSlotValid = ($hitId -ge 0 -and -not [string]::IsNullOrWhiteSpace($hitName))
        if ($inputSlotValid -and $hitSlotValid -and ($hitId -ne $DeviceId -or $hitName -ne $DeviceName)) {
            throw ('序列号 {0} 已登记在设备 {1}(ID {2}) 名下，本次却出现在设备 {3}(ID {4})：同一序列号出现在两台设备，请人工核查后再登记' -f $Serial, $hitName, $hitId, $DeviceName, $DeviceId)
        }
    }

    if ($null -ne $hit) {
        $changed = $false
        if ([string]$hit.currentSerial -ne [string]$Serial) {
            Set-FruIdentityProperty -Object $hit -Name 'currentSerial' -Value ([string]$Serial)
            $changed = $true
        }
        if ($DeviceId -ge 0) {
            $currentId = -1
            try { if ($null -ne $hit.deviceId) { $currentId = [int]$hit.deviceId } } catch { $currentId = -1 }
            if ($currentId -ne $DeviceId) {
                Set-FruIdentityProperty -Object $hit -Name 'deviceId' -Value ([int]$DeviceId)
                $changed = $true
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($DeviceName) -and [string]$hit.deviceName -ne $DeviceName) {
            Set-FruIdentityProperty -Object $hit -Name 'deviceName' -Value ([string]$DeviceName)
            $changed = $true
        }
        if (-not [string]::IsNullOrWhiteSpace($LastHost) -and [string]$hit.lastHost -ne $LastHost) {
            Set-FruIdentityProperty -Object $hit -Name 'lastHost' -Value ([string]$LastHost)
            $changed = $true
        }
        if (-not [string]::IsNullOrWhiteSpace($BoardPartNumber) -and [string]$hit.boardPartNumber -ne $BoardPartNumber) {
            Set-FruIdentityProperty -Object $hit -Name 'boardPartNumber' -Value ([string]$BoardPartNumber)
            $changed = $true
        }
        # -Legacy 只对「新建身份」生效：命中既有身份时不改 legacy（避免把在用的活身份标成 legacy）
        # Ruling-16：靠槽位兜底命中时把本次真实 SN 也记入身份链（它就是新 currentSerial，
        # 不是被关联的旧 SN，故不带 linkedFrom/linkedAt）；同值已在链上则不重复追加。
        if ($matchedBy -eq 'device' -and -not $isPlaceholder) {
            $serialKnown = $false
            foreach ($s in @($hit.serials)) {
                if ($null -eq $s) { continue }
                if ([string]$s.value -eq $Serial) { $serialKnown = $true; break }
            }
            if (-not $serialKnown) {
                $appendSerial = [pscustomobject]@{ value = [string]$Serial; firstSeen = (Get-FruIdentityNow) }
                Set-FruIdentityProperty -Object $hit -Name 'serials' -Value (@($hit.serials) + @($appendSerial))
                $changed = $true
            }
        }
        if ($changed) { Save-FruIdentityFile -BackupDir $BackupDir -Identity $identity }
        return [string]$hit.identityId
    }

    $newId = [guid]::NewGuid().ToString()
    $serials = @()
    if (-not $isPlaceholder) {
        $serials = @([pscustomobject]@{ value = [string]$Serial; firstSeen = (Get-FruIdentityNow) })
    }
    $entry = [pscustomobject]@{
        identityId      = $newId
        serials         = $serials
        currentSerial   = [string]$Serial
        deviceId        = [int]$DeviceId
        deviceName      = [string]$DeviceName
        boardPartNumber = [string]$BoardPartNumber
        lastHost        = [string]$LastHost
        legacy          = [bool]$Legacy
    }
    $identity.devices = @($identity.devices) + @($entry)
    Save-FruIdentityFile -BackupDir $BackupDir -Identity $identity
    return $newId
}

# 解析当前设备所属身份：真实 SN 先按 SN 精确查 serials[]（host 不参与 SN 匹配）；占位 SN 或查不到时按
# deviceId + deviceName + 主机兼容兜底（Ruling-20，判定与 Register-FruIdentityDevice 一致）：
# 命中多个兼容候选时优先 lastHost 与本次完全相同的那个，仍多个按注册表顺序取第一个；都不兼容返回 $null。
function Get-FruIdentityForDevice {
    param(
        [string]$BackupDir,
        [string]$Serial,
        [int]$DeviceId = -1,
        [string]$DeviceName = '',
        # $Host 是 PowerShell 只读自动变量，参数只能另起名并用别名保持 -Host 调用兼容
        [Alias('Host')][string]$LastHost = ''
    )
    $identity = Read-FruIdentityFile -BackupDir $BackupDir
    $hit = Find-FruIdentityBySerial -Identity $identity -Serial $Serial
    if ($null -ne $hit) { return [string]$hit.identityId }
    # 槽位兜底与 Register-FruIdentityDevice 共用同一套候选选择（Ruling-21），避免两处策略不一致
    $hit = Select-FruIdentityByDeviceAndHost -Identity $identity -DeviceId $DeviceId -DeviceName $DeviceName -Host $LastHost
    if ($null -ne $hit) { return [string]$hit.identityId }
    return $null
}

# 登记一个备份文件到 backups[]（按文件名去重，已存在则不重复追加，幂等）；
# 追加项含 file/identityId/serialAtBackup/deviceId/deviceName/host/time（file 只存文件名）。
# -File 为空白时 throw（备份登记必须有落盘文件名）；-BackupDir 为空白时 throw。
# 注册表刚从备份恢复时输出告警（Identity 由调用方传入时同样告警）但仍落盘（不阻断，避免备份链断掉）。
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
    if ([string]::IsNullOrWhiteSpace([string]$BackupDir)) {
        throw '未指定备份目录（-BackupDir 为空），无法登记备份'
    }
    if ([string]::IsNullOrWhiteSpace($File)) {
        throw '备份文件名不能为空，无法登记备份'
    }
    if ($null -eq $Identity) {
        $Identity = Read-FruIdentityFile -BackupDir $BackupDir
    }
    # 告警与 Identity 来源无关：调用方传入对象（其此前已 Read 过）时同样提示一次，仍落盘
    if (-not [string]::IsNullOrWhiteSpace([string]$script:FruIdentityWarning)) {
        Write-Warning ('身份注册表已从备份恢复：{0}' -f $script:FruIdentityWarning)
    }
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
# *-backup.json 内嵌）。只改已存在的元数据；缺失或写失败都不影响 ok 结果，仅用 Write-Verbose 说明。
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
        } catch {
            Write-Verbose ('更新 sidecar 元数据失败（不影响关联结果）：{0}：{1}' -f $t, $_.Exception.Message)
        }
    }
}

# 把旧 SN 关联到指定身份（只追加不合并）：
#   0) -BackupDir 为空 → throw；-OldSerial 为占位 SN（空白/N/A/NOSN/IPv4）→ ok=false、reason 含「占位」，
#      不落盘（占位值不是身份键，进 serials[] 会让按 SN 反查串号）；
#   1) 身份不存在 → ok=false、reason 含「未找到」；
#   2) 旧 SN 已在本身份 serials → ok=true、reason「已关联」（幂等；恢复态下同样返回成功且不写盘）；
#   3) 注册表刚从备份恢复（告警非空）→ ok=false、reason 含「注册表已从备份恢复」，不落盘
#      （放在幂等分支之后：只有新增写入才会固化残缺数据，重复关联本身不写盘）；
#   4) 旧 SN 已属其它身份 → ok=false、reason 含「冲突」并回报 conflictIdentityId，注册表不落盘；
#   5) 该 SN 名下备份的设备名（无则设备号）与本设备不一致 → 未 -Force 时 ok=false、reason 含「不一致」；
#   6) 通过：追加 { value; firstSeen; linkedFrom=本设备 currentSerial; linkedAt }，把该 SN 名下 backups[].identityId
#      指向本身份，落盘，并尽力更新相关 sidecar。movedFiles 恒为空（不改名/不移动任何文件）。
function Add-FruIdentitySerial {
    param(
        [string]$BackupDir,
        [string]$IdentityId,
        [string]$OldSerial,
        [switch]$Force
    )
    $result = [pscustomobject]@{ ok = $false; reason = ''; conflictIdentityId = ''; movedFiles = @() }
    if ([string]::IsNullOrWhiteSpace([string]$BackupDir)) {
        throw '未指定备份目录（-BackupDir 为空），无法关联旧序列号'
    }
    if ([string]::IsNullOrWhiteSpace($IdentityId)) {
        $result.reason = '未指定身份（identityId 为空），无法关联旧序列号'
        return $result
    }
    if ([string]::IsNullOrWhiteSpace($OldSerial)) {
        $result.reason = '旧序列号为空，无法关联'
        return $result
    }
    if (Test-FruPlaceholderSerial -Serial $OldSerial) {
        $result.reason = ('旧序列号 {0} 是占位值（空白/N/A/NOSN/IP 地址），不能作为身份键关联' -f $OldSerial)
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
    # 恢复告警门放在幂等分支之后：重复关联不写盘，可以照常返回成功；只有新增写入才需要拦。
    if (-not [string]::IsNullOrWhiteSpace([string]$script:FruIdentityWarning)) {
        # 注册表刚从 .bak 恢复：此时写回会固化成残缺数据，直接拒绝（要求人工核对后重试）
        $result.reason = ('身份注册表已从备份恢复（{0}），为避免固化残缺数据本次不写入' -f $script:FruIdentityWarning)
        return $result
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

# 读某备份文件的元数据（sidecar 或 *-backup.json 内嵌），无元数据返回 $null。
# 取值顺序（第一个可解析的来源生效）：<Path>.meta.json → <Path>.json → <Path 换成 .json> → -Path 自身（*-backup.json）；
# 某个来源 JSON 损坏时跳过它继续看下一个（与 sidecar 更新逻辑一致），全部不可用才返回 $null。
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
        if ($null -eq $obj) {
            Write-Verbose ('备份元数据损坏，跳过该来源：{0}' -f $c)
            continue
        }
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

# ===== 存量备份迁移（Task 7）=====

# 读同名 .txt（FRU 信息转储）解析 Board Serial / Product Serial / Board Part Number；
# 文件缺失或读取失败返回三个空串（不 throw）；Product Serial 常缺，由调用方回退 Board Serial。
function Get-FruMigrationTxtInfo {
    param([string]$Path)
    $info = [pscustomobject]@{ boardSerial = ''; productSerial = ''; boardPartNumber = '' }
    if ([string]::IsNullOrWhiteSpace($Path)) { return $info }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $info }
    $lines = @()
    try { $lines = @([IO.File]::ReadAllLines($Path, [Text.Encoding]::UTF8)) } catch { return $info }
    foreach ($line in $lines) {
        $text = ([string]$line).Trim()
        if ([string]::IsNullOrWhiteSpace($text)) { continue }
        $idx = $text.IndexOf(':')
        if ($idx -le 0) { continue }
        $label = $text.Substring(0, $idx).Trim()
        $value = $text.Substring($idx + 1).Trim()
        if ($label -ieq 'Board Serial' -and [string]::IsNullOrWhiteSpace($info.boardSerial)) { $info.boardSerial = $value }
        elseif ($label -ieq 'Product Serial' -and [string]::IsNullOrWhiteSpace($info.productSerial)) { $info.productSerial = $value }
        elseif ($label -ieq 'Board Part Number' -and [string]::IsNullOrWhiteSpace($info.boardPartNumber)) { $info.boardPartNumber = $value }
    }
    return $info
}

# 从在线设备对象读一个字段（pscustomobject 与哈希表都支持，按候选字段名顺序取第一个存在的）；取不到返回空串
function Get-FruMigrationDeviceField {
    param($Device, [string[]]$Names)
    if ($null -eq $Device) { return '' }
    foreach ($n in @($Names)) {
        if ($Device -is [System.Collections.IDictionary]) {
            if ($Device.Contains($n)) { return [string]$Device[$n] }
        } else {
            if ($null -ne $Device.PSObject.Properties[$n]) { return [string]$Device.$n }
        }
    }
    return ''
}

# 归一化迁移用的在线设备枚举（字段 id/deviceId、name/deviceName、host、boardSerial/serial、productSerial），
# 只用于判定归属，不落盘；无设备号时记 -1（不参与 host+deviceId 匹配）。
function ConvertTo-FruMigrationDeviceList {
    param($OnlineDevices)
    $list = @()
    foreach ($d in @($OnlineDevices)) {
        if ($null -eq $d) { continue }
        $idText = Get-FruMigrationDeviceField -Device $d -Names @('id', 'deviceId')
        $id = -1
        if (-not [string]::IsNullOrWhiteSpace($idText)) {
            try { $id = [int]$idText } catch { $id = -1 }
        }
        $list += [pscustomobject]@{
            id            = [int]$id
            name          = [string](Get-FruMigrationDeviceField -Device $d -Names @('name', 'deviceName'))
            host          = [string](Get-FruMigrationDeviceField -Device $d -Names @('host'))
            boardSerial   = [string](Get-FruMigrationDeviceField -Device $d -Names @('boardSerial', 'serial'))
            productSerial = [string](Get-FruMigrationDeviceField -Device $d -Names @('productSerial'))
        }
    }
    return $list
}

# 扫描备份目录，按文件名（不读二进制）生成迁移候选并判定归属：
#   a) FRU-<ident>-dev<id>[-<name>]-<ts>.bin（本次原型产物，SN/零件号取自同名 .txt）
#   b) FRU-<ident>-<ts>.bin（旧命名，ident 为 SN 或 IP）
#   c) <ident>-<ts>-backup.json（字段备份，读内嵌 serialAtBackup/sn 与 host）
# 排除：含 .patched. 的产物、*.meta.json、*.txt、身份注册表本体及其 .bak/.tmp/.corrupt-*。
# 归属：先与 -OnlineDevices 匹配（host+deviceId 唯一命中、SN 精确唯一命中，多个命中记 conflict），
# 未命中再按文件名信息（dev<id> → 该槽位；无 dev<id> → 设备 0 + legacy）。
# 返回候选对象：dir/file/name/kind/ident/serial/host/deviceId/deviceName/boardPartNumber/legacy/length/ticks/time/status/reason。
function Get-FruMigrationCandidates {
    param([string[]]$BackupDirs, $OnlineDevices = @())
    $devices = @(ConvertTo-FruMigrationDeviceList -OnlineDevices $OnlineDevices)
    $namedPattern = '^FRU-(?<ident>.+?)-dev(?<id>\d+)-(?<name>.*?)-?(?<ts>\d{14})\.bin$'
    $legacyBinPattern = '^FRU-(?<ident>.+)-(?<ts>\d{14})\.bin$'
    $fieldJsonPattern = '^(?<ident>.+)-(?<ts>\d{14})-backup\.json$'
    foreach ($dir in @($BackupDirs)) {
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -File | Sort-Object Name)) {
            $name = [string]$f.Name
            # 文件名判定一律不区分大小写（避免 .BIN/.Patched. 之类落进分支后正则失配）
            $lowerName = $name.ToLowerInvariant()
            if ($lowerName.Contains('.patched.')) { continue }
            if ($name -like '*.meta.json') { continue }
            if ($name -like '*.txt') { continue }
            if ($name -like 'fru-identity.json*') { continue }
            $kind = ''
            $ident = ''
            $devSlot = -1
            $nameSeg = ''
            if ($name -like '*.bin') {
                $m = [regex]::Match($name, $namedPattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase)
                if (-not $m.Success) { $m = [regex]::Match($name, $legacyBinPattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
                if ($m.Success) {
                    $kind = 'FruBin'
                    $ident = [string]$m.Groups['ident'].Value
                    if ($m.Groups['id'].Success) {
                        $devSlot = [int]$m.Groups['id'].Value
                        $nameSeg = [string]$m.Groups['name'].Value
                    }
                } else {
                    $kind = 'Unknown'
                }
            } elseif ($name -like '*-backup.json') {
                $m = [regex]::Match($name, $fieldJsonPattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase)
                if (-not $m.Success) { continue }
                $kind = 'FieldJson'
                $ident = [string]$m.Groups['ident'].Value
            } else {
                continue
            }

            $isIp = ([string]$ident -match '^\d{1,3}(\.\d{1,3}){3}$')
            $serial = ''
            $hostName = ''
            $boardPart = ''
            $status = 'ok'
            $reason = ''
            $deviceId = 0
            $deviceName = 'Builtin FRU Device'
            $legacy = $true
            if ($kind -eq 'Unknown') {
                $status = 'unassigned'
                $reason = '备份文件名不含序列号/设备号信息，无法自动归属，需人工确认'
            } elseif ($kind -eq 'FieldJson') {
                $json = Read-FruIdentityJson -Path ([string]$f.FullName)
                if ($null -eq $json) {
                    $status = 'unassigned'
                    $reason = '字段备份 JSON 内容无法解析，无法自动归属'
                } else {
                    $serial = [string]$json.serialAtBackup
                    if ([string]::IsNullOrWhiteSpace($serial)) { $serial = [string]$json.sn }
                    $hostName = [string]$json.host
                    $boardPart = [string]$json.boardPartNumber
                }
            } else {
                $txt = Get-FruMigrationTxtInfo -Path ([IO.Path]::ChangeExtension([string]$f.FullName, '.txt'))
                $boardPart = [string]$txt.boardPartNumber
                $txtSerial = [string]$txt.boardSerial
                if ([string]::IsNullOrWhiteSpace($txtSerial)) { $txtSerial = [string]$txt.productSerial }
                if ($isIp) {
                    $hostName = [string]$ident
                    $serial = $txtSerial
                } elseif (Test-FruPlaceholderSerial -Serial $ident) {
                    $serial = $txtSerial
                } else {
                    $serial = [string]$ident
                }
            }
            if ($status -eq 'ok' -and $isIp -and [string]::IsNullOrWhiteSpace($hostName)) { $hostName = [string]$ident }
            if ($status -eq 'ok' -and $devSlot -ge 0) {
                $deviceId = [int]$devSlot
                $legacy = $false
                $deviceName = [string]$nameSeg
                # Ruling-25：不得写合成设备名（如 FRU 9）——真实设备名未知时留空串，
                # 后续在线登记命中该身份（槽位无效）时会按既有逻辑补填真实设备名（RISERA 等）自愈
                if ([string]::IsNullOrWhiteSpace($deviceName) -and $deviceId -eq 0) { $deviceName = 'Builtin FRU Device' }
            }

            $hasRealSerial = (-not [string]::IsNullOrWhiteSpace($serial)) -and (-not (Test-FruPlaceholderSerial -Serial $serial))
            if ($status -eq 'ok' -and @($devices).Count -gt 0) {
                $hostKey = ([string]$hostName).Trim()
                $hits = @()
                if (-not [string]::IsNullOrWhiteSpace($hostKey) -and $deviceId -ge 0) {
                    $hits = @($devices | Where-Object { ([string]$_.host).Trim() -ieq $hostKey -and [int]$_.id -eq $deviceId })
                    if (@($hits).Count -gt 1) {
                        $status = 'conflict'
                        $reason = ('主机 {0} 的设备 {1} 在在线枚举中有 {2} 条记录，无法唯一归属' -f $hostKey, $deviceId, @($hits).Count)
                    }
                }
                if ($status -eq 'ok' -and @($hits).Count -eq 0 -and $hasRealSerial) {
                    $hits = @($devices | Where-Object { (([string]$_.boardSerial).Trim() -ieq $serial) -or (([string]$_.productSerial).Trim() -ieq $serial) })
                    if (@($hits).Count -gt 1) {
                        $status = 'conflict'
                        $reason = ('序列号 {0} 在在线枚举中匹配到 {1} 台设备，无法唯一归属' -f $serial, @($hits).Count)
                    }
                }
                if ($status -eq 'ok' -and @($hits).Count -eq 1) {
                    $hit = @($hits)[0]
                    if ([int]$hit.id -ge 0) { $deviceId = [int]$hit.id }
                    if (-not [string]::IsNullOrWhiteSpace([string]$hit.name)) { $deviceName = [string]$hit.name }
                    if ([string]::IsNullOrWhiteSpace($hostName) -and -not [string]::IsNullOrWhiteSpace([string]$hit.host)) { $hostName = [string]$hit.host }
                }
            }
            if ($status -eq 'ok' -and -not $hasRealSerial) {
                if ($devSlot -lt 0 -and [string]::IsNullOrWhiteSpace([string]$hostName)) {
                    # 文件名序列号是占位值（NOSN / N/A 等）且不含设备号、也无主机 → 无法归属
                    $status = 'unassigned'
                    $reason = ('文件名序列号 {0} 不是有效序列号，且不含设备号，无法归属' -f $ident)
                } elseif ([string]::IsNullOrWhiteSpace([string]$deviceName)) {
                    # 占位/空序列号必须有设备名才能定位身份（Register 对占位 SN 要求设备号+设备名有效）
                    $status = 'unassigned'
                    $reason = ('文件名序列号 {0} 不是有效序列号，且无法确定设备名，无法归属' -f $ident)
                }
            }

            [pscustomobject]@{
                dir             = [string]$dir
                file            = [string]$f.FullName
                name            = [string]$name
                kind            = [string]$kind
                ident           = [string]$ident
                serial          = [string]$serial
                host            = [string]$hostName
                deviceId        = [int]$deviceId
                deviceName      = [string]$deviceName
                boardPartNumber = [string]$boardPart
                legacy          = [bool]$legacy
                length          = [long]$f.Length
                ticks           = [long]$f.LastWriteTimeUtc.Ticks
                time            = $f.LastWriteTime.ToString('yyyy-MM-ddTHH:mm:ss')
                status          = [string]$status
                reason          = [string]$reason
            }
        }
    }
}

# 迁移幂等 / sidecar 状态判定（只读，一律 -NoRepair：dry-run 绝不能修复注册表）：
#   'new'      未按文件名登记，sidecar 也不匹配 → 需要登记
#   'skipped'  已登记且 sidecar 与当前文件一致；或未登记但 sidecar 已记录同一文件（长度+时间一致）
#   'sidecar'  已登记但 sidecar 缺失、或 identityId/deviceId/deviceName 与身份条目不一致
#              → 补写 sidecar，仍计入 skipped（覆盖「迁移后真实登记补名」场景）
#   'refresh'  已登记且 sidecar identityId 一致、但 length/lastWriteUtc 与当前文件不同（文件被改过）
#              → 用当前值刷新 sidecar（注册表条目不变），计入 registered
function Get-FruMigrationState {
    param($Candidate)
    if ($null -eq $Candidate) { return 'skipped' }
    $identity = Read-FruIdentityFile -BackupDir ([string]$Candidate.dir) -NoRepair
    $entry = $null
    foreach ($b in @($identity.backups)) {
        if ($null -eq $b) { continue }
        if ([string]$b.file -eq [string]$Candidate.name) { $entry = $b; break }
    }
    $metaPath = ([string]$Candidate.file) + '.meta.json'
    $meta = $null
    if (Test-Path -LiteralPath $metaPath -PathType Leaf) { $meta = Read-FruIdentityJson -Path $metaPath }
    $sameLength = $false
    $sameTicks = $false
    if ($null -ne $meta) {
        $sameLength = ([string]$meta.length -eq [string]([long]$Candidate.length))
        $sameTicks = ([string]$meta.lastWriteUtc -eq [string]([long]$Candidate.ticks))
    }
    if ($null -eq $entry) {
        if ($null -ne $meta -and $sameLength -and $sameTicks) { return 'skipped' }
        return 'new'
    }
    if ($null -eq $meta) { return 'sidecar' }
    if ([string]$meta.identityId -ne [string]$entry.identityId) { return 'sidecar' }
    # 设备号/设备名以「身份条目」为准（注册表 backups[] 记录的是登记当时的快照）：
    # 迁移后真实登记补名（如 '' → RISERA）会让 sidecar 与身份不一致，需补写
    $identityEntry = $null
    foreach ($d in @($identity.devices)) {
        if ($null -eq $d) { continue }
        if ([string]$d.identityId -eq [string]$entry.identityId) { $identityEntry = $d; break }
    }
    $expectedIdText = ''
    $expectedName = [string]$entry.deviceName
    if ($null -ne $identityEntry) {
        $expectedName = [string]$identityEntry.deviceName
        try { if ($null -ne $identityEntry.deviceId) { $expectedIdText = [string]([int]$identityEntry.deviceId) } } catch { $expectedIdText = '' }
    } else {
        try { if ($null -ne $entry.deviceId) { $expectedIdText = [string]([int]$entry.deviceId) } } catch { $expectedIdText = '' }
    }
    $metaIdText = ''
    try { if ($null -ne $meta.deviceId) { $metaIdText = [string]([int]$meta.deviceId) } } catch { $metaIdText = '' }
    if ($metaIdText -ne $expectedIdText) { return 'sidecar' }
    if (([string]$meta.deviceName) -ne $expectedName) { return 'sidecar' }
    if (-not $sameLength -or -not $sameTicks) { return 'refresh' }
    return 'skipped'
}

# 按注册表条目补写/刷新候选的 sidecar（只写 <file>.meta.json，绝不改备份文件本身）；返回注册表条目。
function Update-FruMigrationSidecarFromRegistry {
    param($Candidate)
    if ($null -eq $Candidate) { return $null }
    $identity = Read-FruIdentityFile -BackupDir ([string]$Candidate.dir) -NoRepair
    $entry = $null
    foreach ($b in @($identity.backups)) {
        if ($null -eq $b) { continue }
        if ([string]$b.file -eq [string]$Candidate.name) { $entry = $b; break }
    }
    if ($null -eq $entry) { return $null }
    # 设备号/设备名取「身份条目」最新值（迁移后真实登记可能已补名，如 '' → RISERA）
    $deviceId = -1
    $deviceName = [string]$entry.deviceName
    try { if ($null -ne $entry.deviceId) { $deviceId = [int]$entry.deviceId } } catch { $deviceId = -1 }
    foreach ($d in @($identity.devices)) {
        if ($null -eq $d) { continue }
        if ([string]$d.identityId -ne [string]$entry.identityId) { continue }
        $deviceName = [string]$d.deviceName
        try { if ($null -ne $d.deviceId) { $deviceId = [int]$d.deviceId } } catch { }
        break
    }
    $hostText = [string]$entry.host
    if ([string]::IsNullOrWhiteSpace($hostText)) {
        foreach ($d in @($identity.devices)) {
            if ($null -eq $d) { continue }
            if ([string]$d.identityId -ne [string]$entry.identityId) { continue }
            $hostText = [string]$d.lastHost
            break
        }
    }
    Write-FruMigrationSidecar -Path ([string]$Candidate.file) -IdentityId ([string]$entry.identityId) `
        -Serial ([string]$entry.serialAtBackup) -DeviceId $deviceId -DeviceName $deviceName `
        -Host $hostText -FileLength ([long]$Candidate.length) -LastWriteTicks ([long]$Candidate.ticks)
    return $entry
}

# 写迁移 sidecar <file>.meta.json（UTF-8 BOM）：identityId/serialAtBackup/deviceId/deviceName/host/
# migratedAt/length/lastWriteUtc；已存在且 identityId+length+lastWriteUtc 全相同则不重写（幂等）。
function Write-FruMigrationSidecar {
    param(
        [string]$Path,
        [string]$IdentityId,
        [string]$Serial,
        [int]$DeviceId = -1,
        [string]$DeviceName = '',
        # $Host 是 PowerShell 只读自动变量，参数只能另起名并用别名保持 -Host 调用兼容
        [Alias('Host')][string]$HostName = '',
        [long]$FileLength = 0,
        [long]$LastWriteTicks = 0
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    $metaPath = $Path + '.meta.json'
    if (Test-Path -LiteralPath $metaPath -PathType Leaf) {
        $existing = Read-FruIdentityJson -Path $metaPath
        if ($null -ne $existing) {
            # 幂等键必须覆盖全部身份字段：设备名/设备号可能在迁移后被真实登记更新（N-2）
            $sameId = ([string]$existing.identityId -eq $IdentityId)
            $sameLength = ([string]$existing.length -eq [string]$FileLength)
            $sameTicks = ([string]$existing.lastWriteUtc -eq [string]$LastWriteTicks)
            $sameSerial = ([string]$existing.serialAtBackup -eq [string]$Serial)
            $sameDevice = ([string]$existing.deviceName -eq [string]$DeviceName)
            $existingIdText = ''
            try { if ($null -ne $existing.deviceId) { $existingIdText = [string]([int]$existing.deviceId) } } catch { $existingIdText = '' }
            $sameDeviceId = ($existingIdText -eq [string]$DeviceId)
            $sameHost = ([string]$existing.host -eq [string]$HostName)
            if ($sameId -and $sameLength -and $sameTicks -and $sameSerial -and $sameDevice -and $sameDeviceId -and $sameHost) { return }
        }
    }
    $body = [ordered]@{
        identityId     = [string]$IdentityId
        serialAtBackup = [string]$Serial
        deviceId       = [int]$DeviceId
        deviceName     = [string]$DeviceName
        host           = [string]$HostName
        migratedAt     = (Get-FruIdentityNow)
        length         = [long]$FileLength
        lastWriteUtc   = [string]$LastWriteTicks
    }
    [IO.File]::WriteAllText($metaPath, ($body | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
}

# 写迁移报告 fru-identity-migration-<yyyyMMddHHmmss>.md（UTF-8 BOM，落在首个存在的备份目录）：
# 扫描目录、统计、按 host/设备列出文件与时间、冲突与未归属清单（含原因）。返回报告完整路径。
function Write-FruMigrationReport {
    param(
        [string]$Dir,
        [string[]]$ScannedDirs,
        [string[]]$MissingDirs,
        [int]$Scanned,
        [int]$Registered,
        [int]$Skipped,
        $RegisteredCandidates,
        $Conflicts,
        $Unassigned
    )
    $stamp = Get-Date -Format 'yyyyMMddHHmmss'
    $path = Join-Path $Dir ('fru-identity-migration-' + $stamp + '.md')
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# FRU 存量备份迁移报告')
    $lines.Add('')
    $lines.Add(('- 生成时间：{0}' -f (Get-FruIdentityNow)))
    $lines.Add('- 模式：-Apply（已写入身份注册表与 sidecar，未改名、未删除任何备份文件）')
    $lines.Add('')
    $lines.Add('## 扫描目录')
    foreach ($d in @($ScannedDirs)) { $lines.Add(('- {0}' -f [string]$d)) }
    if (@($MissingDirs).Count -gt 0) {
        $lines.Add('')
        $lines.Add('### 目录不存在（已跳过）')
        foreach ($d in @($MissingDirs)) { $lines.Add(('- {0}' -f [string]$d)) }
    }
    $lines.Add('')
    $lines.Add('## 统计')
    $lines.Add(('- 扫描备份文件：{0}' -f $Scanned))
    $lines.Add(('- 新增登记：{0}' -f $Registered))
    $lines.Add(('- 跳过（已登记）：{0}' -f $Skipped))
    $lines.Add(('- 冲突：{0}' -f @($Conflicts).Count))
    $lines.Add(('- 未归属：{0}' -f @($Unassigned).Count))
    $lines.Add('')
    $lines.Add('## 按设备清单')
    $groups = [ordered]@{}
    foreach ($c in @($RegisteredCandidates)) {
        if ($null -eq $c) { continue }
        $hostText = ([string]$c.host).Trim()
        if ([string]::IsNullOrWhiteSpace($hostText)) { $hostText = '未知主机' }
        $deviceText = ([string]$c.deviceName).Trim()
        if ([string]::IsNullOrWhiteSpace($deviceText)) { $deviceText = '设备名未知' }
        $key = ('{0} / {1}(ID {2})' -f $hostText, $deviceText, [int]$c.deviceId)
        if (-not $groups.Contains($key)) { $groups[$key] = @() }
        $groups[$key] = @($groups[$key]) + @($c)
    }
    if ($groups.Count -eq 0) { $lines.Add('- 无') }
    foreach ($key in @($groups.Keys)) {
        $lines.Add('')
        $lines.Add(('### {0}' -f [string]$key))
        foreach ($c in @($groups[$key])) {
            $lines.Add(('- {0}（{1} 字节，{2}，SN={3}）' -f [string]$c.name, [long]$c.length, [string]$c.time, [string]$c.serial))
        }
    }
    $lines.Add('')
    $lines.Add('## 冲突清单（未登记，需人工指定归属）')
    if (@($Conflicts).Count -eq 0) {
        $lines.Add('- 无')
    } else {
        foreach ($c in @($Conflicts)) {
            $lines.Add(('- 序列号 {0}：{1}' -f [string]$c.serial, [string]$c.reason))
            foreach ($f in @($c.files)) { $lines.Add(('  - {0}' -f [string]$f)) }
        }
    }
    $lines.Add('')
    $lines.Add('## 未归属清单（需人工确认）')
    if (@($Unassigned).Count -eq 0) {
        $lines.Add('- 无')
    } else {
        foreach ($u in @($Unassigned)) {
            $lines.Add(('- {0}：{1}' -f [string]$u.file, [string]$u.reason))
        }
    }
    [IO.File]::WriteAllText($path, (($lines -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($true)))
    return $path
}

# 存量备份迁移（Task 7）：把既有备份一次性纳入 SN 身份链。
# 流程：扫描 → 归属 / 未归属 → 幂等/sidecar 状态分类（先于冲突检测）→ 跨目录同 SN 冲突 →
# （-Apply）按 SN 复用或新建身份、登记 backups[]、写 <file>.meta.json、写迁移报告。
# 默认 dry-run（零写盘：不建目录、不写注册表/sidecar/报告，且只读注册表用 -NoRepair 绝不修复重建）。
# 归属：有真实 SN 且该目录注册表已按 SN 命中身份时直接复用（不按候选槽位重登记，避免 Ruling-17 throw）；
# 设备名未知时留空串（Ruling-25，不写合成名），后续在线登记会补填真实设备名。
# 跨目录同 SN 判冲突（同一目录内多份同 SN 备份属正常增量）；无法归属进 unassigned。
# 返回 [pscustomobject]@{ scanned; registered; skipped; unassigned; conflicts; reportPath }；
# dry-run 时 registered 为「预计登记数」、reportPath 为 ''；-Apply 时只要有新增/冲突/未归属就写报告。
# 目录全部不存在时 throw（由调用方转 exit 1）。
function Invoke-FruIdentityMigration {
    param(
        [string[]]$BackupDirs = @(),
        [switch]$Apply,
        $OnlineDevices = @()
    )
    $dirs = @()
    $missingDirs = @()
    foreach ($d in @($BackupDirs)) {
        # powershell -File 无法把 "a,b" 绑定成数组（始终是单个字符串），故在函数内归一化逗号分隔；
        # CLI 只把 -BackupDir 原样传进来，不做自己的拆分。
        foreach ($part in ([string]$d).Split(',')) {
            $text = ([string]$part).Trim()
            if ([string]::IsNullOrWhiteSpace($text)) { continue }
            if (Test-Path -LiteralPath $text -PathType Container) {
                $full = [IO.Path]::GetFullPath($text)
                if (-not (@($dirs) -contains $full)) { $dirs += $full }
            } else {
                $missingDirs += $text
            }
        }
    }
    if (@($dirs).Count -eq 0) {
        if (@($missingDirs).Count -eq 0) { throw '未指定备份目录（-BackupDir 为空），无法迁移存量备份' }
        throw ('备份目录不存在：{0}' -f (@($missingDirs) -join '、'))
    }

    $candidates = @(Get-FruMigrationCandidates -BackupDirs $dirs -OnlineDevices $OnlineDevices)

    # 先做幂等 / sidecar 状态分类（M-3：已登记文件不参与冲突检测，避免「两目录同 SN 副本」永远无法收敛）；
    # 只读阶段一律 -NoRepair，dry-run 绝不修复注册表。
    $unassigned = @()
    $resolutionConflicts = @()
    $pendingNew = @()
    $sidecarFix = @()
    $sidecarRefresh = @()
    $skipped = 0
    foreach ($c in $candidates) {
        if ([string]$c.status -eq 'unassigned') {
            $unassigned += [pscustomobject]@{ file = [string]$c.name; dir = [string]$c.dir; kind = [string]$c.kind; reason = [string]$c.reason }
            continue
        }
        $state = [string](Get-FruMigrationState -Candidate $c)
        if ($state -eq 'skipped') { $skipped++; continue }
        if ($state -eq 'sidecar') { $sidecarFix += $c; $skipped++; continue }
        if ($state -eq 'refresh') { $sidecarRefresh += $c; continue }
        if ([string]$c.status -eq 'conflict') { $resolutionConflicts += $c; continue }
        $pendingNew += $c
    }

    # 跨目录同 SN → 冲突（仅针对尚未登记的文件；dry-run 也必须检测）
    $serialDirs = @{}
    foreach ($c in $pendingNew) {
        if ([string]::IsNullOrWhiteSpace([string]$c.serial)) { continue }
        $key = ([string]$c.serial).Trim().ToLowerInvariant()
        if (-not $serialDirs.ContainsKey($key)) { $serialDirs[$key] = New-Object System.Collections.Generic.List[string] }
        $list = $serialDirs[$key]
        if (-not $list.Contains([string]$c.dir)) { [void]$list.Add([string]$c.dir) }
    }
    $conflictCandidates = @($resolutionConflicts)
    $pending = @()
    foreach ($c in $pendingNew) {
        if ([string]::IsNullOrWhiteSpace([string]$c.serial)) { $pending += $c; continue }
        $key = ([string]$c.serial).Trim().ToLowerInvariant()
        $list = $serialDirs[$key]
        if ($list.Count -le 1) { $pending += $c; continue }
        $c.status = 'conflict'
        $c.reason = ('序列号 {0} 同时出现在 {1} 个备份目录，无法自动归属' -f [string]$c.serial, $list.Count)
        $conflictCandidates += $c
    }

    $conflicts = @()
    $conflictIndex = @{}
    foreach ($c in $conflictCandidates) {
        $key = ([string]$c.serial).Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($key)) { $key = 'file:' + [string]$c.name }
        if (-not $conflictIndex.ContainsKey($key)) {
            $entry = [pscustomobject]@{
                serial = [string]$c.serial
                reason = [string]$c.reason
                files  = New-Object System.Collections.Generic.List[string]
                dirs   = New-Object System.Collections.Generic.List[string]
            }
            $conflictIndex[$key] = $entry
            $conflicts += $entry
        }
        $group = $conflictIndex[$key]
        if (-not $group.files.Contains([string]$c.name)) { [void]$group.files.Add([string]$c.name) }
        if (-not $group.dirs.Contains([string]$c.dir)) { [void]$group.dirs.Add([string]$c.dir) }
    }

    $registered = 0
    $registeredList = @()
    if ($Apply) {
        # M-1：已登记但 sidecar 缺失/不一致 → 只补写 sidecar（不改备份文件），仍计入 skipped
        foreach ($c in $sidecarFix) {
            $null = Update-FruMigrationSidecarFromRegistry -Candidate $c
        }
        # M-2：已登记但文件被改过（长度/修改时间变化）→ 用当前值刷新 sidecar，计入 registered
        foreach ($c in $sidecarRefresh) {
            $null = Update-FruMigrationSidecarFromRegistry -Candidate $c
            $registeredList += $c
            $registered++
        }
        foreach ($c in $pending) {
            $dir = [string]$c.dir
            $serialText = [string]$c.serial
            $hasRealSerial = (-not [string]::IsNullOrWhiteSpace($serialText)) -and (-not (Test-FruPlaceholderSerial -Serial $serialText))
            $identity = Read-FruIdentityFile -BackupDir $dir
            $entry = $null
            if ($hasRealSerial) { $entry = Find-FruIdentityBySerial -Identity $identity -Serial $serialText }
            $identityId = ''
            if ($null -ne $entry) {
                # 先按 SN 复用现有身份：不再调 Register（否则同一 SN 换槽位会被 Ruling-17 拒绝）；
                # M-4：既有身份不改 legacy（避免把在用的活身份标成 legacy）
                $identityId = [string]$entry.identityId
            } else {
                # 空白 SN 用 NOSN 占位（与备份命名一致）：Register 不接受空白序列号
                $registerSerial = $serialText
                if ([string]::IsNullOrWhiteSpace($registerSerial)) { $registerSerial = 'NOSN' }
                $identityId = [string](Register-FruIdentityDevice -BackupDir $dir -Serial $registerSerial -DeviceId ([int]$c.deviceId) `
                        -DeviceName ([string]$c.deviceName) -BoardPartNumber ([string]$c.boardPartNumber) -Host ([string]$c.host) -Legacy:([bool]$c.legacy))
                $identity = Read-FruIdentityFile -BackupDir $dir
                foreach ($d in @($identity.devices)) {
                    if ($null -eq $d) { continue }
                    if ([string]$d.identityId -eq $identityId) { $entry = $d; break }
                }
            }
            # 备份条目跟随「身份条目」的设备号/设备名（不一定是候选按文件名推导的值）
            $deviceId = [int]$c.deviceId
            $deviceName = [string]$c.deviceName
            if ($null -ne $entry) {
                try {
                    if ($null -ne $entry.deviceId -and [int]$entry.deviceId -ge 0) { $deviceId = [int]$entry.deviceId }
                } catch { $deviceId = [int]$c.deviceId }
                if (-not [string]::IsNullOrWhiteSpace([string]$entry.deviceName)) { $deviceName = [string]$entry.deviceName }
            }
            Register-FruIdentityBackup -BackupDir $dir -File ([string]$c.name) -IdentityId $identityId -Serial $serialText `
                -DeviceId $deviceId -DeviceName $deviceName -Host ([string]$c.host)
            Write-FruMigrationSidecar -Path ([string]$c.file) -IdentityId $identityId -Serial $serialText `
                -DeviceId $deviceId -DeviceName $deviceName -Host ([string]$c.host) `
                -FileLength ([long]$c.length) -LastWriteTicks ([long]$c.ticks)
            $registeredList += $c
            $registered++
        }
    } else {
        $registered = @($pending).Count + @($sidecarRefresh).Count
        $registeredList = @($pending) + @($sidecarRefresh)
    }

    $scannedCount = @($candidates).Count
    $reportPath = ''
    # N-1：有新增、或存在冲突、或存在未归属（三类都需留档/人工处理）才写报告；
    # 完全幂等重跑（三者皆空）不写，避免报告堆积。M-6：报告写失败只告警，不改变迁移结果。
    $needReport = ($registered -gt 0) -or (@($conflicts).Count -gt 0) -or (@($unassigned).Count -gt 0)
    if ($Apply -and $needReport) {
        try {
            $reportPath = [string](Write-FruMigrationReport -Dir ([string](@($dirs)[0])) -ScannedDirs $dirs -MissingDirs $missingDirs `
                    -Scanned ([int]$scannedCount) -Registered ([int]$registered) -Skipped ([int]$skipped) `
                    -RegisteredCandidates $registeredList -Conflicts $conflicts -Unassigned $unassigned)
        } catch {
            Write-Warning ('迁移报告写入失败（迁移结果已生效，不影响注册表）：{0}' -f $_.Exception.Message)
            $reportPath = ''
        }
    }
    return [pscustomobject]@{
        scanned    = [int]$scannedCount
        registered = [int]$registered
        skipped    = [int]$skipped
        unassigned = @($unassigned)
        conflicts  = @($conflicts)
        reportPath = [string]$reportPath
    }
}

# ===== 命令行入口（被 dot-source 时 $Action 为空，以下分支都不执行）=====

# 构造 -Action Link 的结果对象（GUI 契约字段固定）
function New-FruIdentityLinkBody {
    param(
        [bool]$Ok,
        [string]$IdentityId,
        [string]$OldSerial,
        [string]$Reason,
        [string]$ConflictIdentityId = '',
        [int]$LinkedBackups = 0
    )
    return [ordered]@{
        success            = $Ok
        action             = 'Link'
        identityId         = $IdentityId
        oldSerial          = $OldSerial
        ok                 = $Ok
        reason             = $Reason
        conflictIdentityId = $ConflictIdentityId
        linkedBackups      = $LinkedBackups
    }
}

# 输出 -Action Link 的结果：可选写 <OutDir>\result.json；-Json 时 stdout 输出 JSON，否则输出中文摘要
function Write-FruIdentityLinkOutput {
    param($Body, [string]$OutDir, [switch]$Json)
    if (-not [string]::IsNullOrWhiteSpace($OutDir)) {
        try {
            if (-not (Test-Path -LiteralPath $OutDir -PathType Container)) {
                New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
            }
            [IO.File]::WriteAllText((Join-Path $OutDir 'result.json'), ($Body | ConvertTo-Json -Compress -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
        } catch {
            Write-Verbose ('写入 result.json 失败（忽略）：{0}' -f $_.Exception.Message)
        }
    }
    if ($Json) {
        Write-Output ($Body | ConvertTo-Json -Compress -Depth 6)
        return
    }
    $reason = [string]$Body['reason']
    if ([bool]$Body['ok']) {
        Write-Output ('关联成功：{0}' -f $reason)
    } elseif (-not [string]::IsNullOrWhiteSpace([string]$Body['conflictIdentityId'])) {
        Write-Output ('关联失败：{0}（冲突身份：{1}）' -f $reason, [string]$Body['conflictIdentityId'])
    } else {
        Write-Output ('关联失败：{0}' -f $reason)
    }
}

# -Action Link：把旧 SN 关联到指定身份（GUI/脚本共用）。
# -Yes 时才直接执行，否则 Read-Host 人工确认（非 y/yes 视为取消）；-Json 输出结构化结果；
# 取消/冲突/异常一律 ok=false + exit 1（-OutDir 时同样写 result.json，异常另写中文 stderr）。
if ($Action -eq 'Link') {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $dir = ''
    foreach ($d in @($BackupDir)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$d)) { $dir = [string]$d; break }
    }
    try {
        if ([string]::IsNullOrWhiteSpace($dir)) { throw '未指定备份目录（-BackupDir）' }
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw ('备份目录不存在：{0}' -f $dir) }

        $confirmed = [bool]$Yes
        if (-not $confirmed) {
            $answer = ''
            try { $answer = [string](Read-Host ('确认把旧序列号 {0} 关联到身份 {1}？（y/N）' -f $OldSerial, $IdentityId)) } catch { $answer = '' }
            $confirmed = ($answer.Trim() -match '^(?i:y|yes)$')
        }
        if ($confirmed) {
            $res = Add-FruIdentitySerial -BackupDir $dir -IdentityId $IdentityId -OldSerial $OldSerial -Force:$Force
        } else {
            $res = [pscustomobject]@{ ok = $false; reason = '已取消：未确认关联'; conflictIdentityId = ''; movedFiles = @() }
        }

        # linkedBackups 语义：关联后该 SN 名下的备份总数（含本次改指与原本就指向本身份的条目）
        $linked = 0
        $identity = Read-FruIdentityFile -BackupDir $dir
        foreach ($b in @($identity.backups)) {
            if ($null -eq $b) { continue }
            if ([string]$b.serialAtBackup -eq [string]$OldSerial) { $linked++ }
        }
        $body = New-FruIdentityLinkBody -Ok ([bool]$res.ok) -IdentityId $IdentityId -OldSerial $OldSerial `
            -Reason ([string]$res.reason) -ConflictIdentityId ([string]$res.conflictIdentityId) -LinkedBackups ([int]$linked)
        Write-FruIdentityLinkOutput -Body $body -OutDir $OutDir -Json:$Json
        if (-not $res.ok) { exit 1 }
        exit 0
    } catch {
        $reason = $_.Exception.Message
        [Console]::Error.WriteLine(('错误：{0}' -f $reason))
        $body = New-FruIdentityLinkBody -Ok $false -IdentityId $IdentityId -OldSerial $OldSerial -Reason $reason
        Write-FruIdentityLinkOutput -Body $body -OutDir $OutDir -Json:$Json
        exit 1
    }
}

# 输出 -Action Migrate 的结果：可选写 <OutDir>\result.json；-Json 时 stdout 输出 JSON，否则输出中文摘要
function Write-FruIdentityMigrateOutput {
    param($Body, [string]$OutDir, [switch]$Json)
    if (-not [string]::IsNullOrWhiteSpace($OutDir)) {
        try {
            if (-not (Test-Path -LiteralPath $OutDir -PathType Container)) {
                New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
            }
            [IO.File]::WriteAllText((Join-Path $OutDir 'result.json'), ($Body | ConvertTo-Json -Compress -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
        } catch {
            Write-Verbose ('写入 result.json 失败（忽略）：{0}' -f $_.Exception.Message)
        }
    }
    if ($Json) {
        Write-Output ($Body | ConvertTo-Json -Compress -Depth 6)
        return
    }
    if (-not [bool]$Body['success']) {
        Write-Output ('迁移失败：{0}' -f [string]$Body['reason'])
        return
    }
    $mode = '预演（dry-run，未写盘）'
    if ([bool]$Body['apply']) { $mode = '已执行（-Apply）' }
    Write-Output ('迁移{0}：扫描 {1} 个备份文件，登记 {2} 个，跳过 {3} 个，冲突 {4} 个，未归属 {5} 个' -f `
            $mode, [int]$Body['scanned'], [int]$Body['registered'], [int]$Body['skipped'], @($Body['conflicts']).Count, @($Body['unassigned']).Count)
    if (-not [string]::IsNullOrWhiteSpace([string]$Body['reportPath'])) {
        Write-Output ('迁移报告：{0}' -f [string]$Body['reportPath'])
    }
}

# -Action Migrate：存量备份迁移（默认 dry-run；-Apply 才写注册表/sidecar/报告，绝不改名或删除备份文件）。
# -BackupDir 直接接收 PowerShell 数组参数（如 -BackupDir 'C:\a','C:\b'）；未指定/全部不存在 → 中文 stderr + exit 1；
# 冲突与未归属属数据状态（success=true，退出码 0），只有真正的异常才 exit 1。
if ($Action -eq 'Migrate') {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $body = [ordered]@{
        success    = $false
        action     = 'Migrate'
        scanned    = 0
        registered = 0
        skipped    = 0
        unassigned = @()
        conflicts  = @()
        reportPath = ''
        apply      = [bool]$Apply
        reason     = ''
    }
    try {
        $res = Invoke-FruIdentityMigration -BackupDirs $BackupDir -Apply:$Apply
        $body.success = $true
        $body.scanned = [int]$res.scanned
        $body.registered = [int]$res.registered
        $body.skipped = [int]$res.skipped
        $body.unassigned = @($res.unassigned)
        $body.conflicts = @($res.conflicts)
        $body.reportPath = [string]$res.reportPath
        Write-FruIdentityMigrateOutput -Body $body -OutDir $OutDir -Json:$Json
        exit 0
    } catch {
        $reason = $_.Exception.Message
        $body.reason = $reason
        [Console]::Error.WriteLine(('错误：{0}' -f $reason))
        Write-FruIdentityMigrateOutput -Body $body -OutDir $OutDir -Json:$Json
        exit 1
    }
}
