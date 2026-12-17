# scripts/H3C-IpmiFru.ps1
# IPMI FRU 写入通道（中科可控 XorcoreBMC / OpenBMC 风格设备）
# 纯函数库：无 param() 块，被 H3C-Redfish-Lib.ps1 在末尾 dot-source。
#
# 设计要点：
#   - 不整块模板写 EEPROM：写入走「fru read 原始镜像 → 本地字段改写（重算区校验和）→ fru write 同长度镜像」，
#     改写后逐区自检，避免第三方工具用 2048 字节模板覆盖 1152 字节 FRU 产生的乱码。
#   - 写入前整块 fru read 备份，写入后再 fru read 回读解析并逐键比对；任一步失败自动 fru write 恢复。
#   - chassis 区与 configuration_model 在 IPMI 模式下只读。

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
# 会话内缓存的 fru print 设备列表（Get-IpmiFruDeviceName 用；Reset/Initialize 时清空）
$script:IpmiDeviceListCache = $null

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
    $script:IpmiDeviceListCache = $null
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

# 校验 FRU 设备号：ipmitool 的设备号为 1 字节，取值 0-255；越界直接 throw（避免拼出非法命令）。
function Assert-IpmiFruId {
    param([int]$FruId)
    if ($FruId -lt 0 -or $FruId -gt 255) {
        throw ("FRU 设备号 {0} 超出范围（0-255）" -f $FruId)
    }
}

# 执行 fru print <FruId> 并解析为 12 个友好键的 ordered 字典（空字段为 ''）。
# 解析规则：按第一个冒号切分，只去掉冒号后的 1 个分隔空格，其余空格保留，行尾去掉 CR。
function Get-IpmiFruFields {
    param([int]$FruId = 0)
    Assert-IpmiFruId -FruId $FruId
    $r = Invoke-IpmiTool -Arguments @('fru', 'print', [string]$FruId)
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

# 读取指定设备 FRU EEPROM 容量（raw 0x0a 0x10 <FruId>；前两字节小端）。
# FruId 越界（非 0-255）会 throw；仅采集/解析失败返回 $null。
function Get-IpmiFruDeviceSize {
    param([int]$FruId = 0)
    Assert-IpmiFruId -FruId $FruId
    try {
        $r = Invoke-IpmiTool -Arguments @('raw', '0x0a', '0x10', ('0x{0:x2}' -f $FruId))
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

# 执行 fru print（不带设备号）枚举全部 FRU 设备，按输出段解析出 id/name 与 6 个常用字段。
# 段头格式：'FRU Device Description : <name> (ID <id>)'（部分设备带 ', LUN <n>'）；
# 段内字段标签复用 $script:IpmiPrintLabels；无字段段仍返回该设备（字段为 ''）。
# 输出契约：逐个输出 0..n 个设备对象（单设备时是单个对象，不强制数组），调用方用 @() 包裹。
function Get-IpmiFruDeviceList {
    $r = Invoke-IpmiTool -Arguments @('fru', 'print')
    if ($r.ExitCode -ne 0) {
        throw ("枚举 IPMI FRU 设备失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, (Get-IpmiPreview $r.Output))
    }
    $list = New-Object System.Collections.Generic.List[object]
    $current = $null
    # 不强锚行尾：部分 BMC 会在 '(ID n)' 后追加文本（如 '(ID 9, LUN 0)' 之外的信息），
    # 锚定行尾会把这些设备整段静默丢弃。
    $headPattern = '^FRU Device Description\s*:\s*(?<name>.*?)\s*\((?:ID\s+(?<id>\d+))(?:,\s*LUN\s+\d+)?\)'
    foreach ($line in ([string]$r.Output -split "\r?\n")) {
        $head = [regex]::Match($line, $headPattern)
        if ($head.Success) {
            $current = [pscustomobject]@{
                id            = [int]$head.Groups['id'].Value
                name          = [string]$head.Groups['name'].Value
                boardMfg      = ''
                boardProduct  = ''
                boardSerial   = ''
                productMfg    = ''
                productName   = ''
                productSerial = ''
            }
            [void]$list.Add($current)
            continue
        }
        if ($null -eq $current) { continue }
        $idx = $line.IndexOf(':')
        if ($idx -lt 0) { continue }
        $label = $line.Substring(0, $idx).Trim()
        if (-not $script:IpmiPrintLabels.ContainsKey($label)) { continue }
        $val = $line.Substring($idx + 1)
        if ($val.StartsWith(' ')) { $val = $val.Substring(1) }
        $val = $val.TrimEnd("`r")
        if ($val.Trim().Length -eq 0) { $val = '' }
        switch ($script:IpmiPrintLabels[$label]) {
            'board_manufacturer'    { $current.boardMfg = $val }
            'board_product_name'    { $current.boardProduct = $val }
            'board_serial_number'   { $current.boardSerial = $val }
            'product_manufacturer'  { $current.productMfg = $val }
            'product_name'          { $current.productName = $val }
            'product_serial_number' { $current.productSerial = $val }
        }
    }
    if ($list.Count -eq 0) {
        throw ("解析 IPMI FRU 设备列表失败：未找到任何设备段。输出预览：{0}" -f (Get-IpmiPreview $r.Output))
    }
    # 常规输出契约：逐个输出 0..n 个设备对象（单设备时就是单个对象），
    # 调用方统一用 @(Get-IpmiFruDeviceList) 包裹以保证数组语义。
    return $list.ToArray()
}

# 取指定设备名（fru print 段头里的描述）；会话内缓存设备列表。
# 取不到（设备号不存在 / 名称全空白 / 枚举失败）返回 'System'，不 throw。
# 枚举失败不写缓存：瞬时失败不应让整个会话的 Get-IpmiFruDeviceName 恒返回 'System'，下次调用会重试。
function Get-IpmiFruDeviceName {
    param([int]$FruId = 0)
    if ($null -eq $script:IpmiDeviceListCache) {
        try {
            # 用 @() 包裹，缓存始终是数组（包括只有 1 台设备的情况）
            $enumerated = @(Get-IpmiFruDeviceList)
        } catch {
            return 'System'
        }
        $script:IpmiDeviceListCache = $enumerated
    }
    foreach ($d in @($script:IpmiDeviceListCache)) {
        if ($null -eq $d) { continue }
        if ([int]$d.id -ne $FruId) { continue }
        $name = [string]$d.name
        if ([string]::IsNullOrWhiteSpace($name)) { return 'System' }
        return $name
    }
    return 'System'
}

# ===== FRU 镜像（EEPROM 二进制）解析与改写 =====
# 镜像头部 8 字节：[0]=版本 1；[1..5]=internal/chassis/board/product/multi 区起始偏移（单位 8 字节，
# 0 表示缺区）；[6]=0；[7]=[0..6] 和的补码。各区首字节为版本、第 2 字节为区长度 ÷8、末字节为区校验和。

# 复制镜像切片，返回独立字节数组（避免调用方持有镜像引用）。
function Copy-IpmiFruImageRange {
    param([Parameter(Mandatory = $true)][byte[]]$Bytes, [int]$Offset, [int]$Count)
    $out = New-Object byte[] $Count
    if ($Count -gt 0) { [Array]::Copy($Bytes, $Offset, $out, 0, $Count) }
    return , $out
}

# 遍历 FRU 区字段链（0xC0|len + 数据，0xC1 结束），返回 @{ Fields; EndPosition; Ended }。
# 0xC1 既是结束标记又是长度 1 的长度字节：若其后已无字节，或后一字节是填充（0x00/0xFF），
# 视为结束标记；否则视为长度 1 的字段（真机 chassis/board/product 区末尾即有此类厂商数据）。
# -MaxEnd 为字段数据不得越过的上界：解析区模型与完整性自检都取区校验和前一字节。
# 字段类型不是 8-bit ASCII 或字段数据越界时 throw；不强制要求存在 0xC1（Ended 由
# Assert-IpmiFruImageIntegrity 在写入路径强制：Ended=$false 时由它报「未找到结束标记」）。
#
# 已知边界（上述消解规则的固有代价，行为不做特殊处理）：
#   - 末尾 1 字节字段的数据若恰为 0x00/0xFF，会被当结束标记，该字段即被吞掉（重建后从设备消失）；
#     「结束标记 + 填充」与「1 字节字段 + 填充型数据」在字节层不可区分。
#   - 此类字段出现在中段时整体拒绝（fail-closed）：0xC1 被当结束标记，其后到区校验和之间残留的
#     非填充字节由 Assert-IpmiFruImageIntegrity 报「非填充数据」，不会静默丢字段后继续写入。
#   - 用 0x20 空格填充结束标记之后空余空间的设备不受支持（0x20 非填充，会被当字段类型而抛
#     「字段类型 0x20 不受支持」）；真机实测为 0x00/0xFF 填充，暂不放松。
function Get-IpmiFruAreaFieldChain {
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [Parameter(Mandatory = $true)][int]$Offset,
        [Parameter(Mandatory = $true)][int]$MaxEnd,
        [Parameter(Mandatory = $true)][int]$FieldStart,
        [Parameter(Mandatory = $true)][string]$Name
    )
    $fields = New-Object System.Collections.Generic.List[byte[]]
    $pos = $Offset + $FieldStart
    $ended = $false
    while ($pos -lt $MaxEnd) {
        $b = [int]$Bytes[$pos]
        if ($b -eq 0xC1) {
            # 0xC1 歧义消解：后面没有字节可取，或下一字节是填充（0x00/0xFF）时才当结束标记
            if (($pos + 1) -ge $MaxEnd) { $ended = $true; $pos++; break }
            $next = [int]$Bytes[$pos + 1]
            if ($next -eq 0x00 -or $next -eq 0xFF) { $ended = $true; $pos++; break }
            # 长度 1 的字段：0xC1 后紧跟 1 字节数据（上面的边界检查已保证该数据字节在 -MaxEnd 内）
            [void]$fields.Add((Copy-IpmiFruImageRange -Bytes $Bytes -Offset ($pos + 1) -Count 1))
            $pos += 2
            continue
        }
        if (($b -band 0xC0) -ne 0xC0) {
            throw ("FRU {0} 区字段类型 0x{1:X2} 不受支持（仅支持 8-bit ASCII），不支持该 FRU 格式" -f $Name, $b)
        }
        $fieldLen = $b -band 0x3F
        $pos++
        if (($pos + $fieldLen) -gt $MaxEnd) {
            throw ("FRU {0} 区字段数据越过区尾/区校验和（偏移 {1}，长度 {2}），字段链不完整" -f $Name, $pos, $fieldLen)
        }
        [void]$fields.Add((Copy-IpmiFruImageRange -Bytes $Bytes -Offset $pos -Count $fieldLen))
        $pos += $fieldLen
    }
    return [pscustomobject]@{ Fields = $fields; EndPosition = $pos; Ended = $ended }
}

# 解析单个 FRU 区：校验版本/区长度/区校验和，自 -FieldStart 起读取 0xC0|len 字段直到 0xC1 或区校验和前一字节。
# 解析路径不强制要求 0xC1 结束标记：读到区校验和前一字节即返回（Ended=$false 也照常返回模型），
# 该约束由 Assert-IpmiFruImageIntegrity 在写入路径强制；读取（Show）场景保持宽容。
# -Limit 为区不得越过的上界（multi 区起始或镜像长度）。board 区额外返回制日期 3 字节（MfgDate）。
function Get-IpmiFruAreaModel {
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [Parameter(Mandatory = $true)][int]$Offset,
        [Parameter(Mandatory = $true)][int]$Limit,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][int]$FieldStart
    )
    $len = $Bytes.Length
    if ($Offset -lt 8 -or ($Offset + $FieldStart) -gt $len) {
        throw ("FRU {0} 区头超出镜像范围（偏移 {1}），不支持该 FRU 格式" -f $Name, $Offset)
    }
    $version = [int]$Bytes[$Offset]
    if ($version -ne 0x01) {
        throw ("FRU {0} 区版本 {1} 不受支持（仅支持 1），不支持该 FRU 格式" -f $Name, $version)
    }
    $areaLen = [int]$Bytes[$Offset + 1] * 8
    if ($areaLen -lt 8) {
        throw ("FRU {0} 区长度 {1} 字节非法，不支持该 FRU 格式" -f $Name, $areaLen)
    }
    $areaEnd = $Offset + $areaLen
    $maxEnd = [Math]::Min($len, $Limit)
    if ($areaEnd -gt $maxEnd) {
        throw ("FRU {0} 区（偏移 {1}，长度 {2}）超出可用范围（上限 {3}）" -f $Name, $Offset, $areaLen, $maxEnd)
    }
    $sum = 0
    for ($i = $Offset; $i -lt $areaEnd; $i++) { $sum += [int]$Bytes[$i] }
    if (($sum % 0x100) -ne 0) {
        throw ("FRU {0} 区校验和错误（偏移 {1}，长度 {2}）" -f $Name, $Offset, $areaLen)
    }
    # 字段数据不得覆盖区校验和（末字节）：否则「结束标记紧邻区校验和」时会把校验和当成 1 字节字段的值
    # 此处不校验 $chain.Ended（解析路径宽容），缺结束标记的镜像由 Assert-IpmiFruImageIntegrity 在写入路径拒绝
    $chain = Get-IpmiFruAreaFieldChain -Bytes $Bytes -Offset $Offset -MaxEnd ($areaEnd - 1) -FieldStart $FieldStart -Name $Name
    $fields = $chain.Fields
    if ($Name -eq 'board') {
        return [pscustomobject]@{
            Offset   = $Offset
            Length   = $areaLen
            Version  = $version
            Language = [int]$Bytes[$Offset + 2]
            MfgDate  = (Copy-IpmiFruImageRange -Bytes $Bytes -Offset ($Offset + 3) -Count 3)
            Fields   = $fields
        }
    }
    return [pscustomobject]@{
        Offset   = $Offset
        Length   = $areaLen
        Version  = $version
        Language = [int]$Bytes[$Offset + 2]
        Fields   = $fields
    }
}

# 解析 FRU 镜像为头部版本、各区偏移与 board/product 区模型；格式不支持或校验失败时 throw。
# 只暴露 board/product 区模型（chassis 区由 Get-IpmiFruImageValues 内部解析）。
function Get-IpmiFruImageModel {
    param([Parameter(Mandatory = $true)][byte[]]$Bytes)
    $len = $Bytes.Length
    if ($len -lt 8) {
        throw ("FRU 镜像长度 {0} 字节不足 8 字节头部，不支持该 FRU 格式" -f $len)
    }
    if ($Bytes[0] -ne 0x01) {
        throw ("FRU 头部版本 {0} 不受支持（仅支持 1），不支持该 FRU 格式" -f $Bytes[0])
    }
    $sum = 0
    for ($i = 0; $i -le 6; $i++) { $sum += [int]$Bytes[$i] }
    if ((($sum + [int]$Bytes[7]) % 0x100) -ne 0) {
        throw ("FRU 头部校验和错误（前 7 字节和 {0}，校验字节 {1}），不支持该 FRU 格式" -f $sum, $Bytes[7])
    }
    $offsets = [ordered]@{
        Internal = [int]$Bytes[1] * 8
        Chassis  = [int]$Bytes[2] * 8
        Board    = [int]$Bytes[3] * 8
        Product  = [int]$Bytes[4] * 8
        Multi    = [int]$Bytes[5] * 8
    }
    $last = -1
    # 前提：各区按 IPMI 规范顺序排列且不重叠；internal 区只需偏移有序（其内容格式与 board/product 不同，
    # 本函数不解析，也不参与字段改写），chassis/board/product 由 Get-IpmiFruAreaModel 完整校验。
    foreach ($name in @('Internal', 'Chassis', 'Board', 'Product', 'Multi')) {
        $off = [int]$offsets[$name]
        if ($off -eq 0) { continue }
        if ($off -lt $last) {
            throw ("FRU {0} 区偏移 {1} 小于前一个区，不支持该 FRU 格式" -f $name, $off)
        }
        if ($off -ge $len) {
            throw ("FRU {0} 区偏移 {1} 超出镜像长度 {2}，不支持该 FRU 格式" -f $name, $off, $len)
        }
        $last = $off
    }
    $limit = $len
    if ($offsets.Multi -gt 0) { $limit = $offsets.Multi }
    $board = $null
    if ($offsets.Board -gt 0) {
        $board = Get-IpmiFruAreaModel -Bytes $Bytes -Offset $offsets.Board -Limit $limit -Name 'board' -FieldStart 6
    }
    $product = $null
    if ($offsets.Product -gt 0) {
        $product = Get-IpmiFruAreaModel -Bytes $Bytes -Offset $offsets.Product -Limit $limit -Name 'product' -FieldStart 3
    }
    return [pscustomobject]@{
        Version = [int]$Bytes[0]
        Offsets = $offsets
        Board   = $board
        Product = $product
    }
}

# 把 FRU 镜像解析为 12 个友好键的 ordered 字典（缺失区/字段为 ''）。
function Get-IpmiFruImageValues {
    param([Parameter(Mandatory = $true)][byte[]]$Bytes)
    $model = Get-IpmiFruImageModel -Bytes $Bytes
    $chassis = $null
    if ($model.Offsets.Chassis -gt 0) {
        $limit = $Bytes.Length
        if ($model.Offsets.Multi -gt 0) { $limit = $model.Offsets.Multi }
        $chassis = Get-IpmiFruAreaModel -Bytes $Bytes -Offset $model.Offsets.Chassis -Limit $limit -Name 'chassis' -FieldStart 3
    }
    $values = [ordered]@{}
    foreach ($key in $script:IpmiFieldMap.Keys) { $values[$key] = '' }
    foreach ($key in $script:IpmiFieldMap.Keys) {
        $coord = $script:IpmiFieldMap[$key]
        $area = $null
        if ($coord.Section -eq 'c') { $area = $chassis }
        elseif ($coord.Section -eq 'b') { $area = $model.Board }
        elseif ($coord.Section -eq 'p') { $area = $model.Product }
        if ($null -eq $area) { continue }
        $idx = [int]$coord.Index
        if ($idx -ge $area.Fields.Count) { continue }
        $values[$key] = [Text.Encoding]::ASCII.GetString($area.Fields[$idx])
    }
    return $values
}

# 编码一个 FRU 区：调用方给定区头（含版本/语言/board 日期），字段按 0xC0|len + ASCII 追加，
# 0xC1 结束，0x00 补齐到 8 字节对齐，末字节为区校验和；区头第 2 字节（区长度 ÷8）由本函数回填。
# -AllowOneByteField 仅供「重建既有区」的内部路径使用：解析出的 1 字节字段（长度字节 0xC1，
# 真机厂商数据）必须原样写回；用户新写入的 1 字节值仍由 New-IpmiFruPatchedImage 拒绝。
function New-IpmiFruImageArea {
    param(
        [Parameter(Mandatory = $true)][byte[]]$HeaderBytes,
        [Parameter(Mandatory = $true)][System.Collections.Generic.List[byte[]]]$Fields,
        [switch]$AllowOneByteField
    )
    $list = New-Object System.Collections.Generic.List[byte]
    foreach ($b in $HeaderBytes) { $list.Add([byte]$b) }
    foreach ($f in $Fields) {
        # 长度字节为 0xC0|len：len=1 会编码成 0xC1（区字段结束标记），普通调用路径必须禁止
        if ($f.Length -eq 1 -and -not $AllowOneByteField) {
            throw ("FRU 字段值 '{0}' 仅 1 字节，长度字节会编码为 0xC1（区字段结束标记），不能写入" -f [Text.Encoding]::ASCII.GetString($f))
        }
        $list.Add([byte](0xC0 -bor $f.Length))
        foreach ($b in $f) { $list.Add([byte]$b) }
    }
    $list.Add([byte]0xC1)
    while ((($list.Count + 1) % 8) -ne 0) { $list.Add([byte]0x00) }
    if (($list.Count + 1) -gt (255 * 8)) {
        throw ("FRU 区长度 {0} 字节超过 255×8 上限" -f ($list.Count + 1))
    }
    $list[1] = [byte](($list.Count + 1) / 8)
    $sum = 0
    foreach ($b in $list) { $sum += [int]$b }
    $list.Add([byte]((0x100 - ($sum % 0x100)) % 0x100))
    return , $list.ToArray()
}

# 按友好键改写 board/product 区字段，返回与原镜像等长的新镜像（超出容量时 throw）。
# 只重建被修改的区，未修改区的字节原样保留；multi 区及其后尾部整段保留。
function New-IpmiFruPatchedImage {
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [Parameter(Mandatory = $true)][hashtable]$FieldValues
    )
    if ($null -eq $FieldValues -or $FieldValues.Count -eq 0) { throw '未指定要修改的 FRU 字段' }
    $wanted = [ordered]@{}
    foreach ($k in $FieldValues.Keys) {
        $key = [string]$k
        if (-not $script:IpmiFieldMap.Contains($key)) {
            throw ("未知的 FRU 字段：{0}" -f $key)
        }
        $val = [string]$FieldValues[$k]
        $null = Test-IpmiFruValue -Key $key -Value $val
        # 字段长度字节为 0xC0|len：len=1 时得 0xC1，与 IPMI FRU 的区字段结束标记同值，
        # 其他读取方（ipmitool/BMC 固件）会把它当「已结束」而静默吞掉后续字段（区校验和仍自洽），必须拒绝。
        if ([Text.Encoding]::ASCII.GetByteCount($val) -eq 1) {
            throw ("FRU 字段 {0} 的值 '{1}' 仅 1 字节，与区结束标记 0xC1 冲突（0xC1 是 IPMI FRU 的字段结束标记，不能作为字段长度字节）" -f $key, $val)
        }
        $wanted[$key] = $val
    }

    $model = Get-IpmiFruImageModel -Bytes $Bytes
    $len = $Bytes.Length
    # 先按目标键判定区是否存在：设备一个区都没有时也必须点明具体键（如「没有 product 区，无法写入 product_name」），
    # 不能笼统报「没有 board/product 区」
    foreach ($key in $wanted.Keys) {
        $section = $script:IpmiFieldMap[$key].Section
        if ($section -eq 'b' -and $null -eq $model.Board) { throw ("该设备没有 board 区，无法写入 {0}" -f $key) }
        if ($section -eq 'p' -and $null -eq $model.Product) { throw ("该设备没有 product 区，无法写入 {0}" -f $key) }
    }
    if ($null -eq $model.Board -and $null -eq $model.Product) {
        throw '该 FRU 镜像没有 board/product 区，无法改写'
    }

    $boardFields = New-Object System.Collections.Generic.List[byte[]]
    $productFields = New-Object System.Collections.Generic.List[byte[]]
    if ($null -ne $model.Board) {
        foreach ($f in $model.Board.Fields) { [void]$boardFields.Add($f) }
    }
    if ($null -ne $model.Product) {
        foreach ($f in $model.Product.Fields) { [void]$productFields.Add($f) }
    }

    $boardChanged = $false
    $productChanged = $false
    foreach ($key in $wanted.Keys) {
        $coord = $script:IpmiFieldMap[$key]
        $data = [Text.Encoding]::ASCII.GetBytes([string]$wanted[$key])
        if ($coord.Section -eq 'b') {
            if ($null -eq $model.Board) { throw ("该 FRU 镜像没有 board 区，无法写入 {0}" -f $key) }
            $idx = [int]$coord.Index
            if ($idx -ge $boardFields.Count) {
                throw ("board 区没有第 {0} 个字段（索引 {0}，共 {1} 个字段），无法写入 {2}" -f $idx, $boardFields.Count, $key)
            }
            $boardFields[$idx] = $data
            $boardChanged = $true
        } elseif ($coord.Section -eq 'p') {
            if ($null -eq $model.Product) { throw ("该 FRU 镜像没有 product 区，无法写入 {0}" -f $key) }
            $idx = [int]$coord.Index
            if ($idx -ge $productFields.Count) {
                throw ("product 区没有第 {0} 个字段（索引 {0}，共 {1} 个字段），无法写入 {2}" -f $idx, $productFields.Count, $key)
            }
            $productFields[$idx] = $data
            $productChanged = $true
        } else {
            throw ("chassis 区不支持写入（只读）：{0}" -f $key)
        }
    }

    $boardOff = [int]$model.Offsets.Board
    $productOff = [int]$model.Offsets.Product
    $multiOff = [int]$model.Offsets.Multi
    $newBoardArea = $null
    $boardDelta = 0
    if ($boardChanged) {
        $boardHeader = Copy-IpmiFruImageRange -Bytes $Bytes -Offset $boardOff -Count 6
        $newBoardArea = New-IpmiFruImageArea -HeaderBytes $boardHeader -Fields $boardFields -AllowOneByteField
        $boardDelta = $newBoardArea.Length - $model.Board.Length
    }
    $newProductArea = $null
    $productDelta = 0
    if ($productChanged) {
        $productHeader = Copy-IpmiFruImageRange -Bytes $Bytes -Offset $productOff -Count 3
        $newProductArea = New-IpmiFruImageArea -HeaderBytes $productHeader -Fields $productFields -AllowOneByteField
        $productDelta = $newProductArea.Length - $model.Product.Length
    }

    $out = New-Object System.Collections.Generic.List[byte]
    # 前提：board/product/multi 区在镜像中连续排列（IPMI 规范），故按「区起点 + 区长度」定位；
    # 未修改的 product 区按原区长度复制，区间若存在填充间隙会由末尾统一补 0xFF。
    if ($boardChanged) {
        $out.AddRange((Copy-IpmiFruImageRange -Bytes $Bytes -Offset 0 -Count $boardOff))
        $out.AddRange($newBoardArea)
        if ($productChanged) {
            $out.AddRange($newProductArea)
        } elseif ($productOff -gt 0) {
            # board 之外未修改的 product 区按原字节保留（不复制区后填充，尾部由末尾统一补齐）
            $out.AddRange((Copy-IpmiFruImageRange -Bytes $Bytes -Offset $productOff -Count $model.Product.Length))
        }
    } elseif ($productChanged) {
        $out.AddRange((Copy-IpmiFruImageRange -Bytes $Bytes -Offset 0 -Count $productOff))
        $out.AddRange($newProductArea)
    }
    if ($multiOff -gt 0) {
        $out.AddRange((Copy-IpmiFruImageRange -Bytes $Bytes -Offset $multiOff -Count ($len - $multiOff)))
    }

    if ($out.Count -gt $len) {
        # 前提：仅在存在 multi 区时复制尾部；镜像末尾连续 0xFF 视为填充，可被增长吃掉（溢出量不超过填充量时裁剪）。
        # 若 multi 记录本身以 0xFF 结尾也会被计入可裁剪量，但裁剪后统一补 0xFF，字节会回到同一相对位置。
        $excess = $out.Count - $len
        $trailingFill = 0
        if ($multiOff -gt 0) {
            for ($i = $len - 1; $i -ge $multiOff; $i--) {
                if ([int]$Bytes[$i] -ne 0xFF) { break }
                $trailingFill++
            }
        }
        if ($excess -gt $trailingFill) {
            throw ("FRU 镜像改写后长度 {0} 字节，超过原镜像容量 {1} 字节" -f $out.Count, $len)
        }
        $out.RemoveRange($out.Count - $excess, $excess)
    }
    while ($out.Count -lt $len) { $out.Add([byte]0xFF) }
    $result = $out.ToArray()

    $newBoardOff = $boardOff
    $newProductOff = 0
    if ($productOff -gt 0) { $newProductOff = $productOff + $boardDelta }
    $newMultiOff = 0
    if ($multiOff -gt 0) { $newMultiOff = $multiOff + $boardDelta + $productDelta }
    foreach ($pair in @(@('board', $newBoardOff), @('product', $newProductOff), @('multi', $newMultiOff))) {
        $offValue = [int]$pair[1]
        if ($offValue -gt 0 -and ([int]($offValue / 8)) -gt 255) {
            throw ("FRU {0} 区新偏移 {1} 字节超过头部 1 字节可表示范围（最大 2040 字节）" -f $pair[0], $offValue)
        }
    }
    $result[3] = [byte]([int]($newBoardOff / 8))
    $result[4] = [byte]([int]($newProductOff / 8))
    $result[5] = [byte]([int]($newMultiOff / 8))
    $sum = 0
    for ($i = 0; $i -le 6; $i++) { $sum += [int]$result[$i] }
    $result[7] = [byte]((0x100 - ($sum % 0x100)) % 0x100)
    $null = Assert-IpmiFruImageIntegrity -Bytes $result
    return , $result
}

# 校验镜像完整性：头部版本/校验和、区偏移递增、各区版本与区校验和；通过返回 $true，否则 throw。
function Assert-IpmiFruImageIntegrity {
    param([Parameter(Mandatory = $true)][byte[]]$Bytes)
    $len = $Bytes.Length
    if ($len -lt 8) { throw ("FRU 镜像长度 {0} 字节不足 8 字节头部" -f $len) }
    if ($Bytes[0] -ne 0x01) { throw ("FRU 头部版本 {0} 不受支持（仅支持 1）" -f $Bytes[0]) }
    $sum = 0
    for ($i = 0; $i -le 6; $i++) { $sum += [int]$Bytes[$i] }
    if ((($sum + [int]$Bytes[7]) % 0x100) -ne 0) {
        throw ("FRU 头部校验和错误（前 7 字节和 {0}，校验字节 {1}）" -f $sum, $Bytes[7])
    }
    $offsets = [ordered]@{
        Internal = [int]$Bytes[1] * 8
        Chassis  = [int]$Bytes[2] * 8
        Board    = [int]$Bytes[3] * 8
        Product  = [int]$Bytes[4] * 8
        Multi    = [int]$Bytes[5] * 8
    }
    $limit = $len
    if ($offsets.Multi -gt 0) { $limit = $offsets.Multi }
    $last = -1
    foreach ($name in @('Internal', 'Chassis', 'Board', 'Product', 'Multi')) {
        $off = [int]$offsets[$name]
        if ($off -eq 0) { continue }
        if ($off -lt $last) { throw ("FRU {0} 区偏移 {1} 未按顺序排列（应不小于前一个区）" -f $name, $off) }
        if ($off -ge $len) { throw ("FRU {0} 区偏移 {1} 超出镜像长度 {2}" -f $name, $off, $len) }
        $last = $off
        if ($name -eq 'Multi') { continue }
        if (($off + 2) -gt $len) { throw ("FRU {0} 区头超出镜像范围（偏移 {1}）" -f $name, $off) }
        if ([int]$Bytes[$off] -ne 0x01) { throw ("FRU {0} 区版本 {1} 不受支持（仅支持 1）" -f $name, $Bytes[$off]) }
        $areaLen = [int]$Bytes[$off + 1] * 8
        if ($areaLen -lt 8) { throw ("FRU {0} 区长度 {1} 字节非法" -f $name, $areaLen) }
        $areaEnd = $off + $areaLen
        if ($areaEnd -gt $limit -or $areaEnd -gt $len) {
            throw ("FRU {0} 区（偏移 {1}，长度 {2}）超出可用范围" -f $name, $off, $areaLen)
        }
        $s = 0
        for ($i = $off; $i -lt $areaEnd; $i++) { $s += [int]$Bytes[$i] }
        if (($s % 0x100) -ne 0) { throw ("FRU {0} 区校验和错误（偏移 {1}，长度 {2}）" -f $name, $off, $areaLen) }
    }
    # 字段级自检：区字段链必须能在区校验和之前读到 0xC1 结束标记，且 0xC1 之后到校验和之前只能是填充
    # （0x00 或 0xFF：未修改的区原样复制，设备侧可能用 0xFF 填充；截断残留的是 ASCII/长度字节，仍会被抓）。
    # 0xC1 的结束标记/长度 1 歧义由 Get-IpmiFruAreaFieldChain 按其后字节消解（后接填充才算结束），
    # 故「1 字节字段」本身不再被误判为截断，而同一位置遗留的后续字段字节仍会在此被抓。
    $fieldStarts = @{ Chassis = 3; Board = 6; Product = 3 }
    foreach ($name in @('Chassis', 'Board', 'Product')) {
        $off = [int]$offsets[$name]
        if ($off -eq 0) { continue }
        $areaEnd = $off + ([int]$Bytes[$off + 1] * 8)
        $lastByte = $areaEnd - 1
        $chain = Get-IpmiFruAreaFieldChain -Bytes $Bytes -Offset $off -MaxEnd $lastByte `
            -FieldStart ([int]$fieldStarts[$name]) -Name $name
        if (-not $chain.Ended) {
            throw ("FRU {0} 区未找到字段结束标记 0xC1，字段解析未覆盖到区校验和前一字节" -f $name)
        }
        for ($i = $chain.EndPosition; $i -lt $lastByte; $i++) {
            $pad = [int]$Bytes[$i]
            if ($pad -ne 0x00 -and $pad -ne 0xFF) {
                throw ("FRU {0} 区结束标记 0xC1 之后存在非填充数据 0x{1:X2}（偏移 {2}），字段解析未恰好覆盖到区校验和前一字节" -f $name, $pad, $i)
            }
        }
    }
    return $true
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

# 备份文件名用的 SN 部分：非法字符清洗同 Get-IpmiHostPart（保留大小写）；SN 取不到或全空白用 NOSN 占位段
# （不再回退主机名：host 会变，且多设备备份同名风险高；解析侧按 dev<id> 段区分设备）
function Get-IpmiSnPart {
    if ([string]::IsNullOrWhiteSpace([string]$script:IpmiSn)) { return 'NOSN' }
    $sn = ([string]$script:IpmiSn).Trim() -replace '[^A-Za-z0-9\.\-_]', '-'
    if ([string]::IsNullOrWhiteSpace($sn)) { return 'NOSN' }
    return $sn
}

# 身份链/备份元数据用的主机标记：优先身份库的归一化实现（去端口），身份库缺失时退回 Get-IpmiHostPart（不 throw）
function Get-IpmiIdentityHostPart {
    try {
        if (Get-Command -Name 'Get-FruIdentityHostPart' -ErrorAction SilentlyContinue) {
            $v = [string](Get-FruIdentityHostPart -Address ([string]$script:IpmiAddress))
            if (-not [string]::IsNullOrWhiteSpace($v)) { return $v }
        }
    } catch { }
    return (Get-IpmiHostPart)
}

# 整块备份指定设备的 FRU EEPROM 到 <BackupDir>\FRU-<SN|NOSN>-dev<设备号>[-<设备名>]-<时间戳>.bin，
# 并在旁写同名 .json 元数据（serialAtBackup/deviceId/deviceName/host/identityId/length/sha256/time），
# 同时把设备与备份登记到 <BackupDir>\fru-identity.json（SN 身份链，供恢复时判定归属）。
# -DeviceName 为空白时取 fru print 里的设备名；文件名在名称为空或占位名 System 时省略名称段
# （身份与 sidecar 仍保留原始设备名）。占位/空白 SN 以 'NOSN' 作为登记用序列号，按槽位建立/复用身份。
# 同秒目标文件已存在时等 200ms 重新取时间戳（最多重试 5 次），绝不覆盖既有备份；仍冲突才 throw。
# 身份登记与 sidecar/登记失败只 Write-Warning，不阻断镜像备份。
# 若可读取设备容量且镜像长度不一致则 throw 中止。返回绝对路径并记录到 $script:IpmiLastBackup。
function Backup-IpmiFruImage {
    param(
        [string]$BackupDir,
        [int]$FruId = 0,
        [string]$DeviceName = ''
    )
    if ([string]::IsNullOrWhiteSpace([string]$script:IpmiTool)) { throw 'IPMI 会话未初始化，无法备份 FRU' }
    Assert-IpmiFruId -FruId $FruId
    if ([string]::IsNullOrWhiteSpace($BackupDir)) {
        $BackupDir = Join-Path (Get-Location) 'fru-backups'
    }
    $dir = [IO.Path]::GetFullPath($BackupDir)
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $tmp = Join-Path $env:TEMP ('ipmi-fru-read-' + [guid]::NewGuid().ToString('N') + '.bin')
    try {
        $r = Invoke-IpmiTool -Arguments @('fru', 'read', [string]$FruId, $tmp)
        if ($r.ExitCode -ne 0) {
            throw ("IPMI FRU 备份读取失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, (Get-IpmiPreview $r.Output))
        }
        if (-not (Test-Path -LiteralPath $tmp -PathType Leaf)) {
            throw 'IPMI FRU 备份读取失败：未生成镜像文件'
        }
        $len = (Get-Item -LiteralPath $tmp).Length
        $size = Get-IpmiFruDeviceSize -FruId $FruId
        if ($null -ne $size -and $len -ne $size) {
            throw ("IPMI FRU 备份镜像长度 {0} 与设备容量 {1} 不一致，已中止备份" -f $len, $size)
        }
        # 设备名：入参优先，空白时回退 fru print 的名称；原始名用于身份/sidecar，清洗后仅用于文件名段
        $devName = ([string]$DeviceName).Trim()
        if ([string]::IsNullOrWhiteSpace($devName)) { $devName = [string](Get-IpmiFruDeviceName -FruId $FruId) }
        $nameSeg = ''
        if (-not [string]::IsNullOrWhiteSpace($devName) -and $devName -ine 'System') {
            $nameSeg = ($devName -replace '[^A-Za-z0-9\.\-_]', '-').Trim('-')
            if ($nameSeg.Length -gt 40) { $nameSeg = $nameSeg.Substring(0, 40).Trim('-') }
        }
        $segments = @('FRU', (Get-IpmiSnPart), ('dev' + [string]$FruId))
        if (-not [string]::IsNullOrWhiteSpace($nameSeg)) { $segments += $nameSeg }
        # 同秒冲突：等 200ms 重新取时间戳（最多重试 5 次，约 1 秒），保持 14 位时间戳格式，绝不覆盖
        $target = ''
        $lastTry = ''
        for ($attempt = 0; $attempt -le 5; $attempt++) {
            if ($attempt -gt 0) { Start-Sleep -Milliseconds 200 }
            $lastTry = Join-Path $dir ((($segments -join '-') + '-' + (Get-Date -Format 'yyyyMMddHHmmss')) + '.bin')
            if (-not (Test-Path -LiteralPath $lastTry)) { $target = $lastTry; break }
        }
        if ([string]::IsNullOrWhiteSpace($target)) {
            throw ("FRU 备份文件名冲突：同一秒内已存在同名备份，重试 5 次仍未获得新时间戳，已中止备份：{0}" -f $lastTry)
        }
        # 身份登记（Ruling-35）：真实 SN 原值作身份键；空白/占位 SN（空白/N/A/NOSN/IPv4）用 'NOSN' 按槽位登记
        $hostPart = Get-IpmiIdentityHostPart
        $snRaw = ([string]$script:IpmiSn).Trim()
        $isPlaceholder = $true
        if (-not [string]::IsNullOrWhiteSpace($snRaw)) {
            try { $isPlaceholder = [bool](Test-FruPlaceholderSerial -Serial $snRaw) } catch { $isPlaceholder = $false }
        }
        $realSn = ''
        $regSerial = 'NOSN'
        if (-not $isPlaceholder) { $realSn = $snRaw; $regSerial = $snRaw }
        $identityId = ''
        try {
            $identityId = [string](Register-FruIdentityDevice -BackupDir $dir -Serial $regSerial -DeviceId $FruId -DeviceName $devName -Host $hostPart)
        } catch {
            $identityId = ''
            Write-Warning ('FRU 备份身份登记失败（不影响备份）：{0}' -f $_.Exception.Message)
        }
        Copy-Item -LiteralPath $tmp -Destination $target
        # 镜像落盘成功即更新最近备份：sidecar/登记失败不得让调用方拿到旧备份路径
        $script:IpmiLastBackup = [IO.Path]::GetFullPath($target)
        try {
            # sidecar 元数据：与镜像同目录、同名再拼 .json（Get-FruBackupMeta 按此命名读取）
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $shaText = ([BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($target))) -replace '-', '')
            } finally {
                $sha.Dispose()
            }
            $meta = [ordered]@{
                serialAtBackup = [string]$realSn
                deviceId       = [int]$FruId
                deviceName     = [string]$devName
                host           = [string]$hostPart
                identityId     = [string]$identityId
                length         = [int](Get-Item -LiteralPath $target).Length
                sha256         = [string]$shaText
                time           = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss')
            }
            [IO.File]::WriteAllText(($target + '.json'), ($meta | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($true)))
        } catch {
            Write-Warning ('FRU 备份元数据写入失败（不影响镜像备份）：{0}' -f $_.Exception.Message)
        }
        try {
            Register-FruIdentityBackup -BackupDir $dir -File $target -IdentityId $identityId -Serial $realSn -DeviceId $FruId -DeviceName $devName -Host $hostPart
        } catch {
            Write-Warning ('FRU 备份登记失败（不影响备份）：{0}' -f $_.Exception.Message)
        }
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

# 把字段改写一次性写入指定设备的 FRU EEPROM，并回读镜像逐键比对。
# -BackupImage 为 Backup-IpmiFruImage 产出的原始镜像；流程：读取 → New-IpmiFruPatchedImage →
# 临时镜像 fru write → 再 fru read → Get-IpmiFruImageValues → 与改写后镜像期望值逐键比对。
# 任一步失败 throw（回滚由调用方 Set-FruInfoIpmi 负责）；成功返回回读解析出的 12 键 ordered 字典。
function Set-IpmiFruImageFields {
    param(
        [int]$FruId = 0,
        [Parameter(Mandatory = $true)][hashtable]$Changes,
        [Parameter(Mandatory = $true)][string]$BackupImage,
        # 可选状态字典：本函数在真正发出 fru write 前置 WriteAttempted=true，
        # 供调用方区分「本地改写/校验失败（设备未动）」与「已写设备、必须回滚」
        [hashtable]$State = $null
    )
    Assert-IpmiFruId -FruId $FruId
    if ($null -eq $Changes -or $Changes.Count -eq 0) { throw '未指定要修改的 FRU 字段' }
    if (-not (Test-Path -LiteralPath $BackupImage -PathType Leaf)) {
        throw ("FRU 备份镜像不存在：{0}" -f $BackupImage)
    }
    $bytes = [IO.File]::ReadAllBytes($BackupImage)
    $patched = New-IpmiFruPatchedImage -Bytes $bytes -FieldValues $Changes
    # 期望值取自本地改写后的镜像：回读必须与「打算写入的镜像」逐键一致，而不只是被改字段一致，
    # 否则设备侧对该镜像任何其它字段的破坏都会被漏掉
    $expected = Get-IpmiFruImageValues -Bytes $patched
    $writeFile = Join-Path $env:TEMP ('ipmi-fru-write-' + [guid]::NewGuid().ToString('N') + '.bin')
    $readFile = Join-Path $env:TEMP ('ipmi-fru-verify-' + [guid]::NewGuid().ToString('N') + '.bin')
    try {
        [IO.File]::WriteAllBytes($writeFile, $patched)
        if ($null -ne $State) { $State['WriteAttempted'] = $true }
        $w = Invoke-IpmiTool -Arguments @('fru', 'write', [string]$FruId, $writeFile)
        if ($w.ExitCode -ne 0) {
            throw ("写入 FRU 镜像失败（ipmitool 退出码 {0}）：{1}" -f $w.ExitCode, (Get-IpmiPreview $w.Output))
        }
        $r = Invoke-IpmiTool -Arguments @('fru', 'read', [string]$FruId, $readFile)
        if ($r.ExitCode -ne 0) {
            throw ("写入后回读 FRU 镜像失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, (Get-IpmiPreview $r.Output))
        }
        if (-not (Test-Path -LiteralPath $readFile -PathType Leaf)) {
            throw '写入后回读 FRU 镜像失败：未生成镜像文件'
        }
        # 回读镜像本身解析失败（区校验和/偏移/字段链被破坏）同样属于「回读校验失败」
        $actual = $null
        try {
            $actual = Get-IpmiFruImageValues -Bytes ([IO.File]::ReadAllBytes($readFile))
        } catch {
            throw ("回读校验失败：{0}" -f $_.Exception.Message)
        }
        foreach ($key in $script:IpmiFieldMap.Keys) {
            $want = ''
            if ($expected.Contains($key)) { $want = [string]$expected[$key] }
            $got = ''
            if ($actual.Contains($key)) { $got = [string]$actual[$key] }
            if ($got -cne $want) {
                throw ("回读校验失败：字段 {0} 期望 '{1}'，实际 '{2}'" -f $key, $want, $got)
            }
        }
        return $actual
    } finally {
        if (Test-Path -LiteralPath $writeFile) { Remove-Item -LiteralPath $writeFile -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $readFile) { Remove-Item -LiteralPath $readFile -Force -ErrorAction SilentlyContinue }
    }
}

# 用镜像整块恢复指定设备的 FRU EEPROM。校验文件存在，且已知容量时长度必须一致。
function Restore-IpmiFruImage {
    param(
        [Parameter(Mandatory = $true)][string]$ImagePath,
        [int]$FruId = 0
    )
    if (-not (Test-Path -LiteralPath $ImagePath -PathType Leaf)) {
        throw ("FRU 镜像文件不存在：{0}" -f $ImagePath)
    }
    Assert-IpmiFruId -FruId $FruId
    $len = (Get-Item -LiteralPath $ImagePath).Length
    $size = Get-IpmiFruDeviceSize -FruId $FruId
    if ($null -ne $size -and $len -ne $size) {
        throw ("FRU 镜像长度 {0} 与设备容量 {1} 不一致，已中止恢复" -f $len, $size)
    }
    $full = [IO.Path]::GetFullPath($ImagePath)
    $r = Invoke-IpmiTool -Arguments @('fru', 'write', [string]$FruId, $full)
    if ($r.ExitCode -ne 0) {
        throw ("IPMI FRU 恢复失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, (Get-IpmiPreview $r.Output))
    }
}

# 初始化 IPMI 会话：解析工具、保存连接参数、用 fru print <FruId> 验证连通性，成功后设置 FruWriteMode='Ipmi'。
function Initialize-IpmiFruSession {
    param(
        [string]$Tool,
        [Parameter(Mandatory = $true)][string]$Address,
        [int]$Port = 623,
        [string]$User,
        [string]$Pass,
        [string]$BackupDir,
        [int]$FruId = 0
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
    $script:IpmiDeviceListCache = $null
    try {
        $null = Get-IpmiFruFields -FruId $FruId
    } catch {
        Reset-IpmiFruSession
        throw
    }
    $script:FruWriteMode = 'Ipmi'
}

# 复制传入 FRU 的结构，用指定设备 EEPROM 的实际值覆盖 12 个映射字段；configuration_model 保留原值。
# -Fru 为 $null 时 device.id 用 -FruId、device.name 用 -DeviceName（为空则 'System'）。
# IPMI 读取失败时 throw，不静默回退。
function Merge-IpmiFruValues {
    param(
        [AllowNull()]$Fru,
        [int]$FruId = 0,
        [string]$DeviceName = ''
    )
    $fields = Get-IpmiFruFields -FruId $FruId
    $devId = Get-FruFieldValue -Fru $Fru -Path @('device', 'id')
    if ($null -eq $devId) { $devId = $FruId }
    $devName = Get-FruFieldValue -Fru $Fru -Path @('device', 'name')
    if ($null -eq $devName) {
        if (-not [string]::IsNullOrWhiteSpace($DeviceName)) { $devName = $DeviceName } else { $devName = 'System' }
    }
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

# IPMI 模式下的 FRU 写入：校验 → 忽略未变化项 → 备份 → 镜像级改写（fru write + 回读逐键比对）；
# 已写设备后失败才用备份镜像恢复（纯本地校验失败不动设备），并在错误消息中说明恢复结果。
function Set-FruInfoIpmi {
    param(
        [AllowNull()]$Fru,
        [Parameter(Mandatory = $true)][hashtable]$Changes,
        [int]$FruId = 0,
        [string]$DeviceName = ''
    )
    if ($null -eq $Changes -or $Changes.Count -eq 0) { throw '未指定修改内容' }
    Assert-IpmiFruId -FruId $FruId

    $normalized = @{}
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
        # 镜像改写只重建 board/product 区，chassis 区字节原样保留：chassis 键必须在任何写入前拒绝
        if ($key -eq 'chassis_part_number' -or $key -eq 'chassis_serial_number') {
            throw ("chassis 区不支持写入（只读）：{0}" -f $key)
        }
        $val = [string]$Changes[$rawKey]
        $null = Test-IpmiFruValue -Key $key -Value $val
        $normalized[$key] = $val
    }

    $current = Get-IpmiFruFields -FruId $FruId
    $effective = @{}
    foreach ($key in $script:FruFields.Keys) {
        if (-not $normalized.ContainsKey($key)) { continue }
        $cur = ''
        if ($current.Contains($key)) { $cur = [string]$current[$key] }
        if ([string]$normalized[$key] -cne $cur) { $effective[$key] = [string]$normalized[$key] }
    }
    if ($effective.Count -eq 0) {
        return (New-IpmiFruPayload -Fru $Fru -Fields $current)
    }

    $backup = Backup-IpmiFruImage -BackupDir $script:IpmiBackupDir -FruId $FruId -DeviceName $DeviceName
    $writeState = @{ WriteAttempted = $false }
    try {
        $verify = Set-IpmiFruImageFields -FruId $FruId -Changes $effective -BackupImage $backup -State $writeState
        return (New-IpmiFruPayload -Fru $Fru -Fields $verify)
    } catch {
        $err = $_.Exception.Message
        if (-not [bool]$writeState['WriteAttempted']) {
            # 失败发生在本地改写/校验阶段（目标区不存在、字段索引越界、1 字节冲突等），设备从未被写：
            # 不要发出回滚写（会白写一次 EEPROM），也不应提示「需手工恢复」
            throw ("IPMI FRU 写入失败：{0}；未写入设备，无需恢复" -f $err)
        }
        $recovery = ''
        try {
            Restore-IpmiFruImage -ImagePath $backup -FruId $FruId
            $recovery = ("已自动尝试恢复为修改前镜像：{0}" -f $backup)
        } catch {
            $recovery = ("已自动尝试恢复失败，需手工恢复：{0}（{1}）" -f $backup, $_.Exception.Message)
        }
        throw ("IPMI FRU 写入失败：{0}；{1}" -f $err, $recovery)
    }
}
