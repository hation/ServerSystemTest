# tests/fru-fixtures.ps1
# FRU 镜像夹具构造器（仅测试使用）。
#
# 从字段 hashtable 从零编码出真实 IPMI FRU EEPROM 镜像（不是产品代码，产品侧只解析/改写）：
#   - 区版本 1，区长度按 8 字节对齐，字段 lenByte = 0xC0|len + ASCII，0xC1 结束，
#     末字节为区和补码（整区字节和 mod 256 = 0）；
#   - 头部 [0]=1、[1..5] 为 internal/chassis/board/product/multi 偏移 ÷8（无区为 0）、
#     [7] 为 [0..6] 和的补码；多余空间填 0xFF。
#
# 字段 hashtable 键为字段索引 0..n（必须连续），值为 string 或 [byte[]]；
#   - string 值按 ASCII 可见字符校验（仅 0x20-0x7E，与产品 Test-IpmiFruValue 一致）；
#   - [byte[]] 值不做字符校验，仅供用例显式传入原始字节构造异常/特殊镜像（如非 ASCII 字节、
#     空字段、畸形字段头），正常夹具请一律用 string。
# -Product $null / -Chassis $null 表示没有该区。
# 本文件由测试 dot-source，无副作用。

# 字段编码为 ASCII 时的类型位（高 2 位）；字段结束标记
$script:FruFieldTypeAscii = 0xC0
$script:FruFieldEnd = 0xC1

# 把字段 hashtable 按索引升序展开为「lenByte + ASCII 数据」字节序列。
function ConvertTo-FruFieldBytes {
    param([hashtable]$Fields)
    $bytes = New-Object System.Collections.Generic.List[byte]
    if ($null -eq $Fields) { return , $bytes.ToArray() }

    $keys = @($Fields.Keys | ForEach-Object { [int]$_ } | Sort-Object)
    for ($i = 0; $i -lt $keys.Count; $i++) {
        if ($keys[$i] -ne $i) {
            throw ("FRU 字段索引必须从 0 连续编号（缺少索引 {0}）" -f $i)
        }
    }

    foreach ($k in $keys) {
        # 键可能是字符串（如 @{'0'='X'}）；两种写法都支持
        $v = $null
        if ($Fields.ContainsKey($k)) { $v = $Fields[$k] } else { $v = $Fields[[string]$k] }
        if ($null -eq $v) { throw ("FRU 字段 {0} 的值不能为 null" -f $k) }
        $data = $null
        if ($v -is [byte[]]) {
            # 显式原始字节：跳过 ASCII 校验，仅用于构造异常/特殊镜像（见文件头说明）
            $data = $v
        } elseif ($v -is [System.Array]) {
            # 同上：显式原始字节数组
            $data = [byte[]]$v
        } else {
            $text = [string]$v
            foreach ($ch in $text.ToCharArray()) {
                $code = [int][char]$ch
                if ($code -lt 0x20 -or $code -gt 0x7E) {
                    throw ("FRU 字段 {0} 的值包含非 ASCII 可见字符：'{1}'" -f $k, $text)
                }
            }
            $data = [Text.Encoding]::ASCII.GetBytes($text)
        }
        if ($data.Length -gt 63) {
            throw ("FRU 字段 {0} 长度 {1} 字节，超过 63 字节上限" -f $k, $data.Length)
        }
        $bytes.Add([byte]($script:FruFieldTypeAscii -bor $data.Length))
        foreach ($b in $data) { $bytes.Add([byte]$b) }
    }
    return , $bytes.ToArray()
}

# 组装一个 FRU 区：区头 + 字段 + 0xC1 + 0x00 补齐 + 区校验和；返回 8 字节对齐的区字节。
# 区头第 2 字节（索引 1）是区长度 ÷8，由本函数回填。
function New-FruAreaBytes {
    param([byte[]]$AreaHeader, [hashtable]$Fields)
    $list = New-Object System.Collections.Generic.List[byte]
    foreach ($b in $AreaHeader) { $list.Add([byte]$b) }
    foreach ($b in (ConvertTo-FruFieldBytes -Fields $Fields)) { $list.Add([byte]$b) }
    $list.Add([byte]$script:FruFieldEnd)

    # 补齐到「校验和前长度 + 1」为 8 的倍数
    while ((($list.Count + 1) % 8) -ne 0) { $list.Add([byte]0x00) }
    # 区长度字节参与区校验和，必须在算和之前回填
    $list[1] = [byte](($list.Count + 1) / 8)
    $sum = 0
    foreach ($b in $list) { $sum += [int]$b }
    $list.Add([byte]((0x100 - ($sum % 0x100)) % 0x100))

    $area = $list.ToArray()
    if ($area.Length -gt (255 * 8)) {
        throw ("FRU 区长度 {0} 字节超过 255×8 上限" -f $area.Length)
    }
    return , $area
}

# 构造 FRU EEPROM 镜像字节。
function New-FruImageBytes {
    param(
        [hashtable]$Board,
        [hashtable]$Product,
        [hashtable]$Chassis,
        [byte[]]$MultiRecord = $null,
        [int]$Length = 256
    )

    # 区顺序必须按 IPMI 规范递增：chassis → board → product → multi
    $areas = @(
        @{ Name = 'Chassis'; Header = [byte[]](0x01, 0x00, 0x17); Fields = $Chassis }
        @{ Name = 'Board'; Header = [byte[]](0x01, 0x00, 0x00, 0xCE, 0xE1, 0xEA); Fields = $Board }
        @{ Name = 'Product'; Header = [byte[]](0x01, 0x00, 0x00); Fields = $Product }
    )

    $image = New-Object System.Collections.Generic.List[byte]
    for ($i = 0; $i -lt 8; $i++) { $image.Add([byte]0x00) }
    $offsets = @{ Chassis = 0; Board = 0; Product = 0; Multi = 0 }

    foreach ($area in $areas) {
        if ($null -eq $area.Fields) { continue }
        $offsets[$area.Name] = $image.Count
        foreach ($b in (New-FruAreaBytes -AreaHeader $area.Header -Fields $area.Fields)) {
            $image.Add([byte]$b)
        }
    }
    if ($null -ne $MultiRecord -and $MultiRecord.Length -gt 0) {
        $offsets['Multi'] = $image.Count
        foreach ($b in $MultiRecord) { $image.Add([byte]$b) }
    }

    if ($image.Count -gt $Length) {
        throw ("FRU 镜像所需长度 {0} 字节超过 -Length {1}" -f $image.Count, $Length)
    }
    foreach ($name in @('Chassis', 'Board', 'Product', 'Multi')) {
        $off = [int]$offsets[$name]
        if (($off % 8) -ne 0) {
            throw ("FRU {0} 区偏移 {1} 不是 8 的倍数" -f $name, $off)
        }
        if (($off / 8) -gt 255) {
            throw ("FRU {0} 区偏移 {1} 超出头部 1 字节可表示范围" -f $name, $off)
        }
    }

    $sum = 0
    $image[0] = [byte]0x01
    $image[1] = [byte]0x00
    $image[2] = [byte]([int]$offsets['Chassis'] / 8)
    $image[3] = [byte]([int]$offsets['Board'] / 8)
    $image[4] = [byte]([int]$offsets['Product'] / 8)
    $image[5] = [byte]([int]$offsets['Multi'] / 8)
    $image[6] = [byte]0x00
    for ($i = 0; $i -le 6; $i++) { $sum += [int]$image[$i] }
    $image[7] = [byte]((0x100 - ($sum % 0x100)) % 0x100)

    while ($image.Count -lt $Length) { $image.Add([byte]0xFF) }
    return , $image.ToArray()
}

# 构造 mock ipmitool 状态 JSON（字符串，无 BOM；由调用方落盘）。
# -Devices 元素：@{ Id=<int>; Name=<string>; Image=<byte[]> }
function New-MockIpmiStateJson {
    param([object[]]$Devices)

    $list = New-Object System.Collections.Generic.List[object]
    foreach ($d in @($Devices)) {
        if ($null -eq $d) { continue }
        $id = [int]$d.Id
        $name = [string]$d.Name
        $image = $d.Image
        if ($null -eq $image) { throw ("mock 设备 {0} 缺少 Image" -f $id) }
        if (-not ($image -is [byte[]])) { $image = [byte[]]$image }
        [void]$list.Add([ordered]@{
            id    = $id
            name  = $name
            image = [Convert]::ToBase64String($image)
        })
    }

    $state = [ordered]@{
        devices      = $list.ToArray()
        failWrite    = $false
        corruptWrite = $false
        writeCount   = 0
    }
    return ($state | ConvertTo-Json -Depth 8 -Compress)
}
