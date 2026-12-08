# scripts/H3C-IpmiFru.ps1
# IPMI FRU 写入通道（中科可控 XorcoreBMC / OpenBMC 风格设备）
# 纯函数库：无 param() 块，被 H3C-Redfish-Lib.ps1 在末尾 dot-source。
#
# 设计要点：
#   - 不整块模板写 EEPROM；仅用 ipmitool fru edit 0 field <c|b|p> <0-9> "<value>" 按字段编辑，
#     由 ipmitool 自行重算区校验和，避免第三方工具用 2048 字节模板覆盖 1152 字节 FRU 产生的乱码。
#   - 写入前整块 fru read 备份，写入后 fru print 回读校验；任一步失败自动 fru write 恢复。
#   - configuration_model 在 IPMI 模式下只读。

$script:IpmiScriptRoot = $PSScriptRoot

$script:FruWriteMode = $null
$script:IpmiTool = $null
$script:IpmiAddress = $null
$script:IpmiPort = 623
$script:IpmiUser = $null
$script:IpmiPass = $null
$script:IpmiBackupDir = $null
$script:IpmiLastBackup = $null
$script:IpmiSn = $null

# 友好键 → ipmitool 字段坐标（IPMI FRU 单字段上限 63 字节，仅支持 ASCII）
$script:IpmiFieldMap = [ordered]@{
    'chassis_part_number'   = @{ Section = 'c'; Index = '0' }
    'chassis_serial_number' = @{ Section = 'c'; Index = '1' }
    'board_manufacturer'    = @{ Section = 'b'; Index = '0' }
    'board_product_name'    = @{ Section = 'b'; Index = '1' }
    'board_serial_number'   = @{ Section = 'b'; Index = '2' }
    'board_part_number'     = @{ Section = 'b'; Index = '3' }
    'product_manufacturer'  = @{ Section = 'p'; Index = '0' }
    'product_name'          = @{ Section = 'p'; Index = '1' }
    'product_part_number'   = @{ Section = 'p'; Index = '2' }
    'product_version'       = @{ Section = 'p'; Index = '3' }
    'product_serial_number' = @{ Section = 'p'; Index = '4' }
    'asset_tag'             = @{ Section = 'p'; Index = '5' }
}

# ipmitool fru print 输出标签 → 友好键
$script:IpmiPrintLabels = @{
    'Chassis Part Number'  = 'chassis_part_number'
    'Chassis Serial'       = 'chassis_serial_number'
    'Board Mfg'            = 'board_manufacturer'
    'Board Product'        = 'board_product_name'
    'Board Serial'         = 'board_serial_number'
    'Board Part Number'    = 'board_part_number'
    'Product Manufacturer' = 'product_manufacturer'
    'Product Name'         = 'product_name'
    'Product Part Number'  = 'product_part_number'
    'Product Version'      = 'product_version'
    'Product Serial'       = 'product_serial_number'
    'Product Asset Tag'    = 'asset_tag'
}

# 清空全部 IPMI 状态（Connect-HDM 切换设备时调用）。
function Reset-IpmiFruSession {
    $script:FruWriteMode = $null
    $script:IpmiTool = $null
    $script:IpmiAddress = $null
    $script:IpmiPort = 623
    $script:IpmiUser = $null
    $script:IpmiPass = $null
    $script:IpmiBackupDir = $null
    $script:IpmiLastBackup = $null
    $script:IpmiSn = $null
}

# 查找可用 ipmitool：显式参数 → $env:H3C_IPMITOOL → 包内 tools\ipmitool.exe →
# PATH 中的 ipmitool.exe → $HOME\Documents\trae-work\debug_tool\Fru_tools\ipmitool.exe。
# 全部按文件存在性校验；找不到返回 $null，不 throw。
function Resolve-IpmiToolPath {
    param([string]$Explicit)
    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Explicit)) { $candidates.Add($Explicit) }
    if (-not [string]::IsNullOrWhiteSpace($env:H3C_IPMITOOL)) { $candidates.Add($env:H3C_IPMITOOL) }
    if (-not [string]::IsNullOrWhiteSpace($script:IpmiScriptRoot)) {
        $candidates.Add((Join-Path $script:IpmiScriptRoot '..\tools\ipmitool.exe'))
    }
    $cmd = Get-Command ipmitool.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $cmd -and -not [string]::IsNullOrWhiteSpace([string]$cmd.Source)) {
        $candidates.Add([string]$cmd.Source)
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$HOME)) {
        $candidates.Add((Join-Path $HOME 'Documents\trae-work\debug_tool\Fru_tools\ipmitool.exe'))
    }
    foreach ($c in $candidates) {
        if ([string]::IsNullOrWhiteSpace([string]$c)) { continue }
        try {
            $full = [IO.Path]::GetFullPath([string]$c)
            if (Test-Path -LiteralPath $full -PathType Leaf) { return $full }
        } catch { }
    }
    return $null
}

# 截取输出预览（错误消息用，避免整段刷屏）。
function Get-IpmiPreview {
    param([AllowNull()][string]$Text, [int]$Max = 400)
    if ($null -eq $Text) { return '' }
    $t = ([string]$Text).Trim()
    if ($t.Length -le $Max) { return $t }
    return $t.Substring(0, $Max) + '...'
}

# 执行 ipmitool：固定连接前缀，返回 { ExitCode; Output }。不打印密码。
function Invoke-IpmiTool {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)
    if ([string]::IsNullOrWhiteSpace([string]$script:IpmiTool)) { throw 'IPMI 会话未初始化（缺少 ipmitool 路径）' }
    $fullArgs = @('-I', 'lanplus', '-H', [string]$script:IpmiAddress, '-p', [string]$script:IpmiPort,
                  '-U', [string]$script:IpmiUser, '-P', [string]$script:IpmiPass, '-N', '3', '-R', '2') + @($Arguments)
    # 调用方可能把 $ErrorActionPreference 设为 Stop：原生程序向 stderr 写任何内容都会被转成终止性错误，
    # 使下面的退出码分支失效。这里局部改为 Continue，并在 finally 恢复；退出码在调用后立即取。
    $savedEap = $ErrorActionPreference
    $output = ''
    $code = 1
    try {
        $ErrorActionPreference = 'Continue'
        $output = (& $script:IpmiTool @fullArgs 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $savedEap
    }
    return [pscustomobject]@{ ExitCode = $code; Output = $output }
}

# 校验单个字段值：非空/非全空白、仅 ASCII 可见字符（0x20-0x7E）、UTF-8 字节数 ≤ 63。
function Test-IpmiFruValue {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [AllowNull()][string]$Value
    )
    $v = [string]$Value
    if ([string]::IsNullOrWhiteSpace($v)) {
        throw ("FRU 字段 {0} 的值不能为空（IPMI 写入不支持空值）" -f $Key)
    }
    foreach ($ch in $v.ToCharArray()) {
        $code = [int][char]$ch
        if ($code -lt 0x20 -or $code -gt 0x7E) {
            throw ("FRU 字段 {0} 的值包含非 ASCII 可见字符（如中文）；IPMI 写入不支持中文，可能导致乱码" -f $Key)
        }
    }
    $bytes = [Text.Encoding]::UTF8.GetByteCount($v)
    if ($bytes -gt 63) {
        throw ("FRU 字段 {0} 的值长度 {1} 字节，超过 IPMI FRU 单字段 63 字节上限" -f $Key, $bytes)
    }
    return $true
}

# 执行 fru print 0 并解析为 12 个友好键的 ordered 字典（空字段为 ''）。
# 解析规则：按第一个冒号切分，只去掉冒号后的 1 个分隔空格，其余空格保留，行尾去掉 CR。
function Get-IpmiFruFields {
    $r = Invoke-IpmiTool -Arguments @('fru', 'print', '0')
    if ($r.ExitCode -ne 0) {
        throw ("读取 IPMI FRU 失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, (Get-IpmiPreview $r.Output))
    }
    $fields = [ordered]@{}
    foreach ($k in $script:IpmiFieldMap.Keys) { $fields[$k] = '' }
    $matched = 0
    foreach ($line in ([string]$r.Output -split "\r?\n")) {
        $idx = $line.IndexOf(':')
        if ($idx -lt 0) { continue }
        $label = $line.Substring(0, $idx).Trim()
        if (-not $script:IpmiPrintLabels.ContainsKey($label)) { continue }
        $val = $line.Substring($idx + 1)
        if ($val.StartsWith(' ')) { $val = $val.Substring(1) }
        $val = $val.TrimEnd("`r")
        if ($val.Trim().Length -eq 0) { $val = '' }
        $fields[$script:IpmiPrintLabels[$label]] = $val
        $matched++
    }
    if ($matched -eq 0) {
        throw ("解析 IPMI FRU 输出失败：未找到任何已知字段。输出预览：{0}" -f (Get-IpmiPreview $r.Output))
    }
    return $fields
}

# 读取 FRU EEPROM 容量（raw 0x0a 0x10 0x00；前两字节小端）。无法解析返回 $null，不 throw。
function Get-IpmiFruDeviceSize {
    try {
        $r = Invoke-IpmiTool -Arguments @('raw', '0x0a', '0x10', '0x00')
        if ($r.ExitCode -ne 0) { return $null }
        $tokens = [regex]::Matches([string]$r.Output, '(?i)\b[0-9a-f]{2}\b')
        if ($tokens.Count -lt 2) { return $null }
        $b0 = [Convert]::ToInt32($tokens[0].Value, 16)
        $b1 = [Convert]::ToInt32($tokens[1].Value, 16)
        $size = $b0 + ($b1 * 256)
        if ($size -le 0) { return $null }
        return $size
    } catch {
        return $null
    }
}

# 从 HDM 的 Base URL 提取 IPMI 连接用的纯主机/IP：
# 去 http(s)://、去尾部斜杠与路径、去端口后缀；方括号 IPv6 取括号内地址。
# 例：https://10.0.0.12:443/ → 10.0.0.12；http://bmc.local:8080 → bmc.local。
function Get-IpmiAddressFromBase {
    param([string]$Base)
    $h = ([string]$Base).Trim()
    $h = $h -replace '(?i)^https?://', ''
    $h = $h.TrimEnd('/')
    $slash = $h.IndexOf('/')
    if ($slash -ge 0) { $h = $h.Substring(0, $slash) }
    if ($h.StartsWith('[')) {
        $end = $h.IndexOf(']')
        if ($end -gt 0) { return $h.Substring(1, $end - 1) }
        return $h.Trim('[', ']')
    }
    $firstColon = $h.IndexOf(':')
    if ($firstColon -ge 0 -and $firstColon -eq $h.LastIndexOf(':')) {
        # IPv4 / 主机名 + 端口：去掉 :端口 后缀
        return $h.Substring(0, $firstColon)
    }
    # 非方括号 IPv6（多个冒号，无端口）原样返回
    return $h
}

# 备份文件名用的主机部分：去协议/尾斜杠，替换 Windows 文件名非法字符。
function Get-IpmiHostPart {
    $h = [string]$script:IpmiAddress
    $h = $h -replace '(?i)^https?://', ''
    $h = $h.TrimEnd('/')
    $h = $h -replace '[^A-Za-z0-9\.\-_]', '-'
    if ([string]::IsNullOrWhiteSpace($h)) { $h = 'unknown' }
    return $h.ToLowerInvariant()
}

# 备份文件名用的 SN 部分：非法字符清洗同 Get-IpmiHostPart（保留大小写）；SN 取不到或全空白回退主机部分
function Get-IpmiSnPart {
    if ([string]::IsNullOrWhiteSpace([string]$script:IpmiSn)) { return (Get-IpmiHostPart) }
    $sn = ([string]$script:IpmiSn) -replace '[^A-Za-z0-9\.\-_]', '-'
    return $sn
}

# 整块备份 FRU EEPROM 到 <BackupDir>\FRU-<SN>-<时间戳>.bin（SN 取不到时用主机名）。
# 若可读取设备容量且镜像长度不一致则 throw 中止。返回绝对路径并记录到 $script:IpmiLastBackup。
function Backup-IpmiFruImage {
    param([string]$BackupDir)
    if ([string]::IsNullOrWhiteSpace([string]$script:IpmiTool)) { throw 'IPMI 会话未初始化，无法备份 FRU' }
    if ([string]::IsNullOrWhiteSpace($BackupDir)) {
        $BackupDir = Join-Path (Get-Location) 'fru-backups'
    }
    $dir = [IO.Path]::GetFullPath($BackupDir)
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $tmp = Join-Path $env:TEMP ('ipmi-fru-read-' + [guid]::NewGuid().ToString('N') + '.bin')
    try {
        $r = Invoke-IpmiTool -Arguments @('fru', 'read', '0', $tmp)
        if ($r.ExitCode -ne 0) {
            throw ("IPMI FRU 备份读取失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, (Get-IpmiPreview $r.Output))
        }
        if (-not (Test-Path -LiteralPath $tmp -PathType Leaf)) {
            throw 'IPMI FRU 备份读取失败：未生成镜像文件'
        }
        $len = (Get-Item -LiteralPath $tmp).Length
        $size = Get-IpmiFruDeviceSize
        if ($null -ne $size -and $len -ne $size) {
            throw ("IPMI FRU 备份镜像长度 {0} 与设备容量 {1} 不一致，已中止备份" -f $len, $size)
        }
        $name = 'FRU-{0}-{1}.bin' -f (Get-IpmiSnPart), (Get-Date -Format 'yyyyMMddHHmmss')
        $target = Join-Path $dir $name
        Copy-Item -LiteralPath $tmp -Destination $target -Force
        $script:IpmiLastBackup = [IO.Path]::GetFullPath($target)
        return $script:IpmiLastBackup
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

# 判断 FRU 某个绝对偏移处是否为空区（读取 16 字节，全部为 0xFF 或读不到数据视为空）。
# 用于确认越界偏移处确实没有真实数据，避免修复头部时误清掉有效区。
function Test-IpmiFruAreaEmpty {
    param([Parameter(Mandatory = $true)][int]$Offset, [int]$Length = 16)
    $lo = $Offset -band 0xFF
    $hi = ($Offset -shr 8) -band 0xFF
    $r = Invoke-IpmiTool -Arguments @('raw', '0x0a', '0x11', '0x00', [string]$lo, [string]$hi, [string]$Length)
    if ($r.ExitCode -ne 0) { return $false }
    $tokens = [regex]::Matches([string]$r.Output, '(?i)\b[0-9a-f]{2}\b')
    if ($tokens.Count -lt 2) { return $false }
    # 响应首字节是返回字节数，其后才是数据
    for ($i = 1; $i -lt $tokens.Count; $i++) {
        if ([Convert]::ToInt32($tokens[$i].Value, 16) -ne 0xFF) { return $false }
    }
    return $true
}

# 修复 FRU 头部越界区偏移：字节 1-5 为内部/机箱/主板/产品/多记录区起始偏移（单位 8 字节），
# 若偏移超出镜像长度且该处实际为空（全 0xFF），将其清零并重算头部校验和（字节 7）。
# 典型场景：第三方工具用 2048 字节模板整块写入后，多记录区偏移残留 1728 > 1152，
# 导致 ipmitool fru edit 报 "Read FRU Area offset incorrect: 1728 > 1152" 拒绝写入。
# 只改头部偏移与校验和，不动任何字段数据。需要修复时返回修复后的临时镜像路径，否则返回 $null。
function Repair-IpmiFruImageHeader {
    param([Parameter(Mandatory = $true)][string]$ImagePath)
    if (-not (Test-Path -LiteralPath $ImagePath -PathType Leaf)) { return $null }
    $bytes = [IO.File]::ReadAllBytes($ImagePath)
    if ($bytes.Length -lt 8 -or $bytes[0] -ne 0x01) { return $null }
    $changed = $false
    for ($i = 1; $i -le 5; $i++) {
        if ($bytes[$i] -eq 0) { continue }
        $off = [int]$bytes[$i] * 8
        if ($off -lt $bytes.Length) { continue }
        if (-not (Test-IpmiFruAreaEmpty -Offset $off)) { continue }
        $bytes[$i] = 0
        $changed = $true
    }
    if (-not $changed) { return $null }
    $sum = 0
    for ($i = 0; $i -le 6; $i++) { $sum += $bytes[$i] }
    $bytes[7] = [byte]((0x100 - ($sum % 0x100)) % 0x100)
    $tmp = Join-Path $env:TEMP ('ipmi-fru-fixed-' + [guid]::NewGuid().ToString('N') + '.bin')
    [IO.File]::WriteAllBytes($tmp, $bytes)
    return $tmp
}

# 按字段编辑单字段（ipmitool 会自行重算区校验和）。先做值校验。
function Set-IpmiFruField {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value
    )
    $null = Test-IpmiFruValue -Key $Key -Value $Value
    if (-not $script:IpmiFieldMap.Contains($Key)) {
        throw ("未知的 FRU 字段：{0}" -f $Key)
    }
    $coord = $script:IpmiFieldMap[$Key]
    $r = Invoke-IpmiTool -Arguments @('fru', 'edit', '0', 'field', $coord.Section, $coord.Index, $Value)
    if ($r.ExitCode -ne 0) {
        # ipmitool 在字段长度变化（resize）时会先打印 "String size are not equal, resizing fru..."
        # 且实际写入成功后仍返回退出码 1（实测收缩字符串必现）。此处回读确认：
        # 值与目标一致即视为写入成功，避免误报失败并触发不必要的回滚。
        $cur = $null
        try { $cur = Get-IpmiFruFields } catch { $cur = $null }
        $ok = ($null -ne $cur -and $cur.Contains($Key) -and ([string]$cur[$Key] -ceq $Value))
        if (-not $ok) {
            throw ("写入 FRU 字段 {0} 失败（ipmitool 退出码 {1}）：{2}" -f $Key, $r.ExitCode, (Get-IpmiPreview $r.Output))
        }
    }
}

# 用镜像整块恢复 FRU EEPROM。校验文件存在，且已知容量时长度必须一致。
function Restore-IpmiFruImage {
    param([Parameter(Mandatory = $true)][string]$ImagePath)
    if (-not (Test-Path -LiteralPath $ImagePath -PathType Leaf)) {
        throw ("FRU 镜像文件不存在：{0}" -f $ImagePath)
    }
    $len = (Get-Item -LiteralPath $ImagePath).Length
    $size = Get-IpmiFruDeviceSize
    if ($null -ne $size -and $len -ne $size) {
        throw ("FRU 镜像长度 {0} 与设备容量 {1} 不一致，已中止恢复" -f $len, $size)
    }
    $full = [IO.Path]::GetFullPath($ImagePath)
    $r = Invoke-IpmiTool -Arguments @('fru', 'write', '0', $full)
    if ($r.ExitCode -ne 0) {
        throw ("IPMI FRU 恢复失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, (Get-IpmiPreview $r.Output))
    }
}

# 初始化 IPMI 会话：解析工具、保存连接参数、用 fru print 0 验证连通性，成功后设置 FruWriteMode='Ipmi'。
function Initialize-IpmiFruSession {
    param(
        [string]$Tool,
        [Parameter(Mandatory = $true)][string]$Address,
        [int]$Port = 623,
        [string]$User,
        [string]$Pass,
        [string]$BackupDir
    )
    $resolved = Resolve-IpmiToolPath -Explicit $Tool
    if ([string]::IsNullOrWhiteSpace([string]$resolved)) {
        throw '未找到 ipmitool.exe，请用 -IpmiTool 指定或设置环境变量 H3C_IPMITOOL'
    }
    $script:IpmiTool = $resolved
    $script:IpmiAddress = $Address
    if ($Port -gt 0) { $script:IpmiPort = $Port } else { $script:IpmiPort = 623 }
    $script:IpmiUser = $User
    $script:IpmiPass = $Pass
    $script:IpmiBackupDir = $BackupDir
    $script:IpmiLastBackup = $null
    try {
        $null = Get-IpmiFruFields
    } catch {
        Reset-IpmiFruSession
        throw
    }
    $script:FruWriteMode = 'Ipmi'
}

# 复制传入 FRU 的结构，用 IPMI EEPROM 实际值覆盖 12 个映射字段；configuration_model 保留原值。
# IPMI 读取失败时 throw，不静默回退。
function Merge-IpmiFruValues {
    param([AllowNull()]$Fru)
    $fields = Get-IpmiFruFields
    $devId = Get-FruFieldValue -Fru $Fru -Path @('device', 'id')
    if ($null -eq $devId) { $devId = 0 }
    $devName = Get-FruFieldValue -Fru $Fru -Path @('device', 'name')
    if ($null -eq $devName) { $devName = 'System' }
    $cfg = Get-FruFieldValue -Fru $Fru -Path @('product', 'configuration_model')
    if ($null -eq $cfg) { $cfg = '' }
    return [ordered]@{
        device  = [ordered]@{ id = $devId; name = [string]$devName }
        chassis = [ordered]@{
            part_number   = [string]$fields['chassis_part_number']
            serial_number = [string]$fields['chassis_serial_number']
        }
        board   = [ordered]@{
            manufacturer = [string]$fields['board_manufacturer']
            product_name = [string]$fields['board_product_name']
            serial_number = [string]$fields['board_serial_number']
            part_number   = [string]$fields['board_part_number']
        }
        product = [ordered]@{
            manufacturer        = [string]$fields['product_manufacturer']
            product_name        = [string]$fields['product_name']
            part_number         = [string]$fields['product_part_number']
            product_version     = [string]$fields['product_version']
            serial_number       = [string]$fields['product_serial_number']
            asset_tag           = [string]$fields['asset_tag']
            configuration_model = [string]$cfg
        }
    }
}

# 构造与原 New-FruPayload 相同形状的 ordered 字典（13 个 API 键）。
function New-IpmiFruPayload {
    param(
        [AllowNull()]$Fru,
        [Parameter(Mandatory = $true)]$Fields
    )
    $payload = [ordered]@{}
    foreach ($key in $script:FruFields.Keys) { $payload[$script:FruFields[$key].Api] = '' }
    foreach ($key in $script:FruFields.Keys) {
        if ($key -eq 'configuration_model') {
            $cfg = Get-FruFieldValue -Fru $Fru -Path @('product', 'configuration_model')
            if ($null -eq $cfg) { $cfg = '' }
            $payload[$script:FruFields[$key].Api] = [string]$cfg
            continue
        }
        $v = ''
        if ($Fields.Contains($key)) { $v = [string]$Fields[$key] }
        $payload[$script:FruFields[$key].Api] = $v
    }
    return $payload
}

# IPMI 模式下的 FRU 写入：校验 → 忽略未变化项 → 备份 → 按稳定顺序逐字段编辑 → 回读校验；
# 任一步失败自动恢复备份镜像，并在错误消息中说明恢复结果。
function Set-FruInfoIpmi {
    param(
        [AllowNull()]$Fru,
        [Parameter(Mandatory = $true)][hashtable]$Changes
    )
    if ($null -eq $Changes -or $Changes.Count -eq 0) { throw '未指定修改内容' }

    $normalized = [ordered]@{}
    foreach ($rawKey in $Changes.Keys) {
        $key = $null
        foreach ($k in $script:FruFields.Keys) {
            if ($k -ieq [string]$rawKey) { $key = $k; break }
        }
        if (-not $key) {
            throw ("未知的 FRU 字段：{0}。可用字段：{1}" -f $rawKey, ($script:FruFields.Keys -join ', '))
        }
        if ($key -eq 'configuration_model') {
            throw '字段 configuration_model（配置型号）在 IPMI 模式下只读，无法修改'
        }
        $val = [string]$Changes[$rawKey]
        $null = Test-IpmiFruValue -Key $key -Value $val
        $normalized[$key] = $val
    }

    $current = Get-IpmiFruFields
    $effective = [ordered]@{}
    foreach ($key in $script:FruFields.Keys) {
        if (-not $normalized.Contains($key)) { continue }
        $cur = ''
        if ($current.Contains($key)) { $cur = [string]$current[$key] }
        if ([string]$normalized[$key] -cne $cur) { $effective[$key] = [string]$normalized[$key] }
    }
    if ($effective.Count -eq 0) {
        return (New-IpmiFruPayload -Fru $Fru -Fields $current)
    }

    $backup = Backup-IpmiFruImage -BackupDir $script:IpmiBackupDir
    $fixedImage = $null
    try {
        # 部分设备 FRU 头部残留越界偏移（如第三方工具按 2048 字节模板写入后 multirecord=1728），
        # 会让 ipmitool fru edit 直接拒绝。先修复头部（仅清空确认无数据的越界偏移）再写回。
        $fixedImage = Repair-IpmiFruImageHeader -ImagePath $backup
        if ($fixedImage) {
            $rw = Invoke-IpmiTool -Arguments @('fru', 'write', '0', $fixedImage)
            if ($rw.ExitCode -ne 0) {
                throw ("FRU 头部修复写回失败（ipmitool 退出码 {0}）：{1}" -f $rw.ExitCode, (Get-IpmiPreview $rw.Output))
            }
        }
        foreach ($key in $script:FruFields.Keys) {
            if (-not $effective.Contains($key)) { continue }
            Set-IpmiFruField -Key $key -Value $effective[$key]
        }
        $verify = Get-IpmiFruFields
        foreach ($key in $effective.Keys) {
            $got = ''
            if ($verify.Contains($key)) { $got = [string]$verify[$key] }
            if ($got -cne [string]$effective[$key]) {
                throw ("回读校验失败：字段 {0} 期望 '{1}'，实际 '{2}'" -f $key, $effective[$key], $got)
            }
        }
        return (New-IpmiFruPayload -Fru $Fru -Fields $verify)
    } catch {
        $err = $_.Exception.Message
        $recovery = ''
        try {
            Restore-IpmiFruImage -ImagePath $backup
            $recovery = ("已自动尝试恢复为修改前镜像：{0}" -f $backup)
        } catch {
            $recovery = ("自动恢复失败，需手工恢复：{0}（{1}）" -f $backup, $_.Exception.Message)
        }
        throw ("IPMI FRU 写入失败：{0}；{1}" -f $err, $recovery)
    } finally {
        if ($fixedImage -and (Test-Path -LiteralPath $fixedImage)) {
            Remove-Item -LiteralPath $fixedImage -Force -ErrorAction SilentlyContinue
        }
    }
}
