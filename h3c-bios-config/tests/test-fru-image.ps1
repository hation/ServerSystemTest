# tests/test-fru-image.ps1
# FRU 镜像解析与改写（纯函数）测试：Get-IpmiFruImageModel / Get-IpmiFruImageValues /
# New-IpmiFruPatchedImage / Assert-IpmiFruImageIntegrity
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-image.ps1
#
# 覆盖：
#   a) 解析 board 4 字段 / product 6 字段，Offsets.Board=8、Offsets.Product=board+boardLen
#   b) 改短 board_serial_number：长度不变、回读新值、product 前移、product 值不变、完整性通过
#   c) 改长 board_manufacturer：product 后移、回读新值、product 值不变
#   d) 只改 product_name：board 区字节逐字节不变
#   e) 无 product 区的镜像改 board：header[4] 仍为 0
#   e2) 目标区不存在时拒绝写入：throw 含 '没有 board 区' / '没有 product 区'
#   f) 含 multi 区：改 board 后原 multi 区字节序列完整存在于新镜像
#   g) 字段加长超过镜像容量：throw 含 '超过'
#   h) 非 ASCII / 空值 / 1 字节字段值：throw（复用 Test-IpmiFruValue 消息；区编码器同样拒绝 1 字节字段）
#   i) board 区只有 2 字段时改 board_part_number：throw 含 '没有第 3 个字段'
#   j) 手工破坏 board 区校验和：解析 throw 含 '校验和'
#   k) 0xC1 歧义消解：长度字节 0xC1 的 1 字节字段正常解析、重建时原样写回；
#      其后残留 ASCII 残字节（区校验和自洽）仍 throw 含 '字段'
#   k2) 0xC1 结束标记 + 0x00 填充 + 残留字段头（C1 00 00 C2 58 58）：
#      Assert-IpmiFruImageIntegrity throw 含 '非填充数据'
#   l) 未修改区以 0xFF 填充：只改另一区应成功且未修改区逐字节不变
#   m) 非 ASCII 字段类型：throw 含 '不支持该 FRU 格式'
#   n) 真机（GreatWall RH5260 V6）等价结构：chassis/board/product 末尾「0xC1 0x20」厂商 1 字节字段
#   n1) 真机等价结构只改 product_name：chassis/board 区字节不变、1 字节字段仍存在、自检通过
#   n2) 真机等价结构改 board_serial_number：board 区 1 字节字段顺序与数据不变、自检通过

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'fru-fixtures.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-IpmiFru.ps1')

$script:LastThrownMessage = ''

# 断言代码块抛异常；可选断言异常消息包含指定子串
function Assert-Throws {
    param([scriptblock]$Block, [string]$Msg = '', [string]$MessageLike = '')
    $script:LastThrownMessage = ''
    $threw = $false
    try { & $Block } catch { $threw = $true; $script:LastThrownMessage = $_.Exception.Message }
    Assert-Equal $threw $true -Msg ("{0}（应抛异常但未抛）" -f $Msg)
    if ($MessageLike -and $script:LastThrownMessage) {
        Assert-Equal ([bool]$script:LastThrownMessage.Contains($MessageLike)) $true `
            -Msg ("{0}（异常消息应含 '{1}'，实际：{2}）" -f $Msg, $MessageLike, $script:LastThrownMessage)
    }
}

# 逐字节比较两个字节数组（首个不同偏移直接失败）
function Assert-BytesEqual {
    param([byte[]]$Actual, [byte[]]$Expected, [string]$Msg = '')
    Assert-Equal $Actual.Length $Expected.Length -Msg ("{0}（长度）" -f $Msg)
    for ($i = 0; $i -lt $Actual.Length; $i++) {
        if ($Actual[$i] -ne $Expected[$i]) {
            Write-Output ("Assert-BytesEqual 失败：{0}（首个不同偏移 {1}：实际 0x{2:X2}，期望 0x{3:X2}）" -f $Msg, $i, $Actual[$i], $Expected[$i])
            exit 1
        }
    }
}

# 判断 Needle 是否为 Haystack 的连续子序列
function Test-SubSequence {
    param([byte[]]$Haystack, [byte[]]$Needle)
    if ($Needle.Length -eq 0) { return $true }
    for ($i = 0; $i -le ($Haystack.Length - $Needle.Length); $i++) {
        $same = $true
        for ($j = 0; $j -lt $Needle.Length; $j++) {
            if ($Haystack[$i + $j] -ne $Needle[$j]) { $same = $false; break }
        }
        if ($same) { return $true }
    }
    return $false
}

# 取镜像切片（返回独立副本）
function Get-ByteSlice {
    param([byte[]]$Bytes, [int]$Offset, [int]$Count)
    $out = New-Object byte[] $Count
    if ($Count -gt 0) { [Array]::Copy($Bytes, $Offset, $out, 0, $Count) }
    return , $out
}

# 把区模型的字段列表解码为 ASCII 字符串数组
function Get-AreaFieldStrings {
    param($Area)
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($f in $Area.Fields) { [void]$list.Add([Text.Encoding]::ASCII.GetString($f)) }
    return , $list.ToArray()
}

# ==== a) 解析 board 4 字段 / product 6 字段 ====
Write-Output '=== a) 解析 board 4 字段 / product 6 字段 ==='
$board = @{ 0 = 'Inspur'; 1 = 'RI'; 2 = 'RIR401GN0534A01'; 3 = 'GZRI-03405-102' }
$product = @{ 0 = 'Inspur'; 1 = 'Builtin'; 2 = 'PPN0'; 3 = 'V1'; 4 = 'PSN0'; 5 = 'TAG0' }
$productKeys = @('product_manufacturer', 'product_name', 'product_part_number',
                 'product_version', 'product_serial_number', 'asset_tag')
$base = New-FruImageBytes -Board $board -Product $product -Length 256
$model = Get-IpmiFruImageModel -Bytes $base
Assert-Equal $model.Version 1 -Msg '头部版本应为 1'
Assert-Equal $model.Offsets.Internal 0 -Msg '无 internal 区时偏移应为 0'
Assert-Equal $model.Offsets.Chassis 0 -Msg '无 chassis 区时偏移应为 0'
Assert-Equal $model.Offsets.Board 8 -Msg '无 chassis 区时 board 区应从偏移 8 开始'
$boardLen = [int]$base[9] * 8
Assert-Equal $model.Board.Offset 8 -Msg 'model.Board.Offset'
Assert-Equal $model.Board.Length $boardLen -Msg 'model.Board.Length 应等于区长度字节 ×8'
Assert-Equal $model.Board.Version 1 -Msg 'board 区版本'
Assert-Equal $model.Board.Language 0 -Msg 'board 区语言码'
Assert-Equal (($model.Board.MfgDate | ForEach-Object { $_.ToString('X2') }) -join '') 'CEE1EA' -Msg 'board 制日期字节'
Assert-Equal $model.Board.Fields.Count 4 -Msg 'board 字段个数应为 4'
Assert-Equal ((Get-AreaFieldStrings -Area $model.Board) -join '|') 'Inspur|RI|RIR401GN0534A01|GZRI-03405-102' -Msg 'board 字段值'
$productOff = 8 + $boardLen
Assert-Equal $model.Offsets.Product $productOff -Msg 'product 偏移应为 board 偏移 + board 区长度'
Assert-Equal $model.Product.Offset $productOff -Msg 'model.Product.Offset'
Assert-Equal $model.Product.Fields.Count 6 -Msg 'product 字段个数应为 6'
Assert-Equal ((Get-AreaFieldStrings -Area $model.Product) -join '|') 'Inspur|Builtin|PPN0|V1|PSN0|TAG0' -Msg 'product 字段值'
$values = Get-IpmiFruImageValues -Bytes $base
Assert-Equal $values.Count 12 -Msg 'Get-IpmiFruImageValues 应返回 12 个友好键'
Assert-Equal $values['board_manufacturer'] 'Inspur' -Msg 'board_manufacturer'
Assert-Equal $values['board_product_name'] 'RI' -Msg 'board_product_name'
Assert-Equal $values['board_serial_number'] 'RIR401GN0534A01' -Msg 'board_serial_number'
Assert-Equal $values['board_part_number'] 'GZRI-03405-102' -Msg 'board_part_number'
Assert-Equal $values['product_name'] 'Builtin' -Msg 'product_name'
Assert-Equal $values['asset_tag'] 'TAG0' -Msg 'asset_tag'
Assert-Equal $values['chassis_part_number'] '' -Msg '无 chassis 区时 chassis_part_number 应为空'
Assert-Equal $values['chassis_serial_number'] '' -Msg '无 chassis 区时 chassis_serial_number 应为空'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $base) $true -Msg '原镜像完整性校验应通过'

# ==== b) 改短 board_serial_number ====
Write-Output '=== b) 改短 board_serial_number（长度不变 / product 前移） ==='
$short = New-IpmiFruPatchedImage -Bytes $base -FieldValues @{ board_serial_number = 'N/A' }
Assert-Equal $short.Length $base.Length -Msg '改写后镜像长度应与输入相同'
$shortModel = Get-IpmiFruImageModel -Bytes $short
Assert-Equal $shortModel.Offsets.Board 8 -Msg 'board 偏移应不变'
Assert-Equal ([bool]($shortModel.Offsets.Product -lt $productOff)) $true -Msg 'board 区变短后 product 偏移应前移'
Assert-Equal ([int]$short[4]) ([int](([int]$shortModel.Board.Offset + $shortModel.Board.Length) / 8)) -Msg 'header[4] 应等于「board 偏移 + 新 board 区长度」÷8'
$shortValues = Get-IpmiFruImageValues -Bytes $short
Assert-Equal $shortValues['board_serial_number'] 'N/A' -Msg '回读 board_serial_number 应为 N/A'
Assert-Equal $shortValues['board_manufacturer'] 'Inspur' -Msg 'board_manufacturer 应不变'
Assert-Equal $shortValues['board_part_number'] 'GZRI-03405-102' -Msg 'board_part_number 应不变'
foreach ($k in $productKeys) { Assert-Equal $shortValues[$k] $values[$k] -Msg ("product 字段 {0} 应不变" -f $k) }
Assert-Equal ((Get-AreaFieldStrings -Area $shortModel.Product) -join '|') 'Inspur|Builtin|PPN0|V1|PSN0|TAG0' -Msg 'product 区字段顺序与值不变'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $short) $true -Msg '改写后完整性校验应通过'

# ==== c) 改长 board_manufacturer ====
Write-Output '=== c) 改长 board_manufacturer（product 后移） ==='
$long = New-IpmiFruPatchedImage -Bytes $base -FieldValues @{ board_manufacturer = 'Inspur Technologies' }
Assert-Equal $long.Length $base.Length -Msg '改写后镜像长度应与输入相同'
$longModel = Get-IpmiFruImageModel -Bytes $long
Assert-Equal ([bool]($longModel.Offsets.Product -gt $productOff)) $true -Msg 'board 区变长后 product 偏移应后移'
Assert-Equal ([int]$long[4]) ([int](([int]$longModel.Board.Offset + $longModel.Board.Length) / 8)) -Msg 'header[4] 应等于「board 偏移 + 新 board 区长度」÷8'
$longValues = Get-IpmiFruImageValues -Bytes $long
Assert-Equal $longValues['board_manufacturer'] 'Inspur Technologies' -Msg '回读 board_manufacturer 应为新值'
Assert-Equal $longValues['board_serial_number'] 'RIR401GN0534A01' -Msg 'board_serial_number 应不变'
foreach ($k in $productKeys) { Assert-Equal $longValues[$k] $values[$k] -Msg ("product 字段 {0} 应不变" -f $k) }
Assert-Equal ((Get-AreaFieldStrings -Area $longModel.Product) -join '|') 'Inspur|Builtin|PPN0|V1|PSN0|TAG0' -Msg 'product 区字段值不变'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $long) $true -Msg '改写后完整性校验应通过'

# ==== d) 只改 product_name：board 区字节不变 ====
Write-Output '=== d) 只改 product_name：board 区字节逐字节不变 ==='
$prodOnly = New-IpmiFruPatchedImage -Bytes $base -FieldValues @{ product_name = 'BuiltinX' }
Assert-Equal $prodOnly.Length $base.Length -Msg '改写后镜像长度应与输入相同'
Assert-BytesEqual -Actual (Get-ByteSlice -Bytes $prodOnly -Offset 0 -Count $productOff) `
    -Expected (Get-ByteSlice -Bytes $base -Offset 0 -Count $productOff) `
    -Msg 'product 起点之前的字节（含头部与 board 区）应逐字节不变'
$prodOnlyModel = Get-IpmiFruImageModel -Bytes $prodOnly
Assert-Equal $prodOnlyModel.Offsets.Product $productOff -Msg 'product 偏移应不变'
$prodOnlyValues = Get-IpmiFruImageValues -Bytes $prodOnly
Assert-Equal $prodOnlyValues['product_name'] 'BuiltinX' -Msg '回读 product_name 应为新值'
Assert-Equal $prodOnlyValues['board_serial_number'] 'RIR401GN0534A01' -Msg 'board 字段应不变'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $prodOnly) $true -Msg '改写后完整性校验应通过'

# ==== e) 无 product 区的镜像改 board 字段 ====
Write-Output '=== e) 无 product 区的镜像改 board 字段 ==='
$noProduct = New-FruImageBytes -Board $board -Product $null -Length 256
Assert-Equal ([int]$noProduct[4]) 0 -Msg '夹具无 product 区时 header[4] 应为 0'
$noProdPatched = New-IpmiFruPatchedImage -Bytes $noProduct -FieldValues @{ board_serial_number = 'N/A' }
Assert-Equal ([int]$noProdPatched[4]) 0 -Msg '改写成功后 header[4] 仍应为 0'
Assert-Equal ([int]$noProdPatched[5]) 0 -Msg '无 multi 区时 header[5] 应保持 0'
Assert-Equal $noProdPatched.Length $noProduct.Length -Msg '改写后镜像长度应与输入相同'
$noProdValues = Get-IpmiFruImageValues -Bytes $noProdPatched
Assert-Equal $noProdValues['board_serial_number'] 'N/A' -Msg '回读 board_serial_number 应为 N/A'
Assert-Equal $noProdValues['product_manufacturer'] '' -Msg '无 product 区时 product_manufacturer 应为空'
Assert-Equal $noProdValues['product_name'] '' -Msg '无 product 区时 product_name 应为空'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $noProdPatched) $true -Msg '改写后完整性校验应通过'

# ==== e2) 目标区不存在时拒绝写入（不得臆造区） ====
Write-Output '=== e2) 目标区不存在时拒绝写入 ==='
$noBoard = New-FruImageBytes -Board $null -Product $product -Length 256
Assert-Equal ([int]$noBoard[3]) 0 -Msg '夹具无 board 区时 header[3] 应为 0'
Assert-Equal ([int]$noBoard[4]) 1 -Msg '夹具无 board 区时 product 应从偏移 8 开始'
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $noBoard -FieldValues @{ board_serial_number = 'N/A' } } `
    -Msg '无 board 区时写 board 字段应拒绝' -MessageLike '没有 board 区'
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $noProduct -FieldValues @{ product_name = 'X1' } } `
    -Msg '无 product 区时写 product 字段应拒绝' -MessageLike '没有 product 区'

# ==== f) 含 multi 区：改写后 multi 区字节仍完整存在 ====
Write-Output '=== f) 含 multi 区：改写 board 后 multi 区字节完整存在 ==='
$multi = [byte[]](0xC0, 0x03, 0x01, 0x02, 0x03, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x11, 0x22)
$withMulti = New-FruImageBytes -Board $board -Product $product -MultiRecord $multi -Length 256
$multiImage = New-IpmiFruPatchedImage -Bytes $withMulti -FieldValues @{ board_manufacturer = 'Inspur Technologies' }
Assert-Equal $multiImage.Length $withMulti.Length -Msg '改写后镜像长度应与输入相同'
Assert-Equal (Test-SubSequence -Haystack $multiImage -Needle $multi) $true -Msg '原 multi 区字节序列应完整出现在新镜像中'
$multiModel = Get-IpmiFruImageModel -Bytes $multiImage
Assert-Equal ([bool]($multiModel.Offsets.Multi -gt 0)) $true -Msg '新镜像应仍有 multi 区偏移'
Assert-Equal ([int]$multiImage[5]) ([int](($multiModel.Product.Offset + $multiModel.Product.Length) / 8)) -Msg 'header[5] 应等于「product 偏移 + 新 product 区长度」÷8'
Assert-BytesEqual -Actual (Get-ByteSlice -Bytes $multiImage -Offset $multiModel.Offsets.Multi -Count $multi.Length) `
    -Expected $multi -Msg '新 multi 偏移处应逐字节等于原 multi 区'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $multiImage) $true -Msg '改写后完整性校验应通过'

# ==== g) 字段加长导致超过镜像容量 ====
Write-Output '=== g) 字段加长导致超过镜像容量 ==='
$tight = New-FruImageBytes -Board $board -Product $product -Length 128
$bigName = 'A' * 63
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $tight -FieldValues @{ board_manufacturer = $bigName } } `
    -Msg 'board_manufacturer 加长到 63 字节应超出 128 字节容量' -MessageLike '超过'

# ==== h) 非 ASCII / 空值 ====
Write-Output '=== h) 非 ASCII / 空值应拒绝 ==='
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $base -FieldValues @{ board_manufacturer = '中文' } } `
    -Msg '非 ASCII 值应拒绝' -MessageLike '非 ASCII'
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $base -FieldValues @{ product_name = '' } } `
    -Msg '空值应拒绝' -MessageLike '不能为空'
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $base -FieldValues @{ board_serial_number = '   ' } } `
    -Msg '全空白值应拒绝' -MessageLike '不能为空'
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $base -FieldValues @{ board_serial_number = 'X' } } `
    -Msg '1 字节字段值（长度字节 0xC1 与结束标记冲突）应拒绝' -MessageLike '1 字节'
$oneByteFields = New-Object System.Collections.Generic.List[byte[]]
[void]$oneByteFields.Add([byte[]](0x41))
Assert-Throws -Block { $null = New-IpmiFruImageArea -HeaderBytes ([byte[]](0x01, 0x00, 0x00)) -Fields $oneByteFields } `
    -Msg '区编码器本身也必须拒绝 1 字节字段（长度字节 0xC1）' -MessageLike '0xC1'

# ==== i) board 区字段不足 ====
Write-Output '=== i) board 区只有 2 个字段时改 board_part_number ==='
$twoFields = New-FruImageBytes -Board @{ 0 = 'Inspur'; 1 = 'RI' } -Product $null -Length 256
Assert-Throws -Block { $null = New-IpmiFruPatchedImage -Bytes $twoFields -FieldValues @{ board_part_number = 'PN' } } `
    -Msg '目标字段索引越界应拒绝' -MessageLike '没有第 3 个字段'

# ==== j) 区校验和损坏 ====
Write-Output '=== j) 手工破坏 board 区校验和 ==='
$corrupt = [byte[]]$base.Clone()
$checksumPos = 8 + $boardLen - 1
$corrupt[$checksumPos] = [byte](($corrupt[$checksumPos] + 1) % 256)
Assert-Throws -Block { $null = Get-IpmiFruImageModel -Bytes $corrupt } `
    -Msg 'board 区校验和损坏时解析应拒绝' -MessageLike '校验和'
Assert-Throws -Block { $null = Assert-IpmiFruImageIntegrity -Bytes $corrupt } `
    -Msg '完整性校验应发现区校验和错误' -MessageLike '校验和'
Assert-Throws -Block { $null = Get-IpmiFruImageValues -Bytes $corrupt } `
    -Msg '取值同样应拒绝损坏镜像' -MessageLike '校验和'

# ==== k) 0xC1 歧义消解：长度字节为 0xC1 的「1 字节字段」不再被当成结束标记 ====
# 旧语义把 0xC1 一律当结束标记，此形态的镜像会让后续字段被静默吞掉，故原先在此断言 throw；
# 现按「0xC1 之后的字节是否为填充」消解（真机 chassis/board/product 区末尾即带这类厂商 1 字节字段），
# 合法编码应被完整解析，故断言改为「自检通过 + 后续字段与顺序不变」；截断残留（0xC1 后既非填充、
# 又非合法字段头）仍必须被拒绝，由本节末尾的 $buggy 用例守住。
Write-Output '=== k) 0xC1 歧义消解（1 字节字段不再吞后续字段） ==='
$oneByteMid = New-FruImageBytes -Board @{ 0 = 'Inspur'; 1 = 'RI'; 2 = 'X'; 3 = 'GZRI-03405-102' } -Product $product -Length 256
$oneByteMidModel = Get-IpmiFruImageModel -Bytes $oneByteMid
Assert-Equal $oneByteMidModel.Board.Fields.Count 4 -Msg '0xC1 0x58（1 字节字段）应被解析为字段，其后的字段不应被吞掉'
Assert-Equal ((Get-AreaFieldStrings -Area $oneByteMidModel.Board) -join '|') 'Inspur|RI|X|GZRI-03405-102' -Msg '含 1 字节字段的 board 字段值'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $oneByteMid) $true -Msg '1 字节字段镜像（0xC1 后紧邻非填充数据）完整性校验应通过'
$oneByteMidValues = Get-IpmiFruImageValues -Bytes $oneByteMid
Assert-Equal $oneByteMidValues['board_serial_number'] 'X' -Msg 'board_serial_number 应为该 1 字节字段的值'
$oneByteMidPatched = New-IpmiFruPatchedImage -Bytes $oneByteMid -FieldValues @{ board_manufacturer = 'Inspur Technologies' }
$oneByteMidPatchedModel = Get-IpmiFruImageModel -Bytes $oneByteMidPatched
Assert-Equal ((Get-AreaFieldStrings -Area $oneByteMidPatchedModel.Board) -join '|') 'Inspur Technologies|RI|X|GZRI-03405-102' `
    -Msg '重建 board 区时 1 字节字段应原样写回（0xC1 + 数据）、顺序不变'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $oneByteMidPatched) $true -Msg '重建后完整性校验应通过'
# 截断残留检测：0xC1 之后紧跟的是原字段的 ASCII 残字节（既非填充也非字段头），仍必须拒绝
$buggy = [byte[]]$base.Clone()
$buggy[24] = 0xC1          # board 第 3 个字段（board_serial_number）的长度字节被写成结束标记
$buggy[25] = [byte][char]'X'  # 其后仍有原字段残字节，区校验和仍可自洽
$buggyAreaEnd = 8 + $boardLen
$buggySum = 0
for ($i = 8; $i -lt ($buggyAreaEnd - 1); $i++) { $buggySum += [int]$buggy[$i] }
$buggy[$buggyAreaEnd - 1] = [byte]((0x100 - ($buggySum % 0x100)) % 0x100)
Assert-Throws -Block { $null = Assert-IpmiFruImageIntegrity -Bytes $buggy } `
    -Msg '区校验和自洽但 0xC1 之后残留非字段字节时应拒绝' -MessageLike '字段'

# ==== k2) 结束标记 + 0x00 填充 + 残留字段头：命中「非填充数据」分支 ====
# 与 k) 末尾的 $buggy 不同：那里 0xC1 之后紧跟 ASCII 残字节，会先在「字段类型不受支持」处失败；
# 这里先放 2 字节 0x00 填充让 0xC1 稳定被判为结束标记，再由残留字段头 C2 58 58 命中
# Assert-IpmiFruImageIntegrity 的「结束标记之后存在非填充数据」分支（区校验和保持自洽）。
Write-Output '=== k2) 结束标记 + 0x00 填充 + 残留字段头 ==='
$residual = [byte[]]$base.Clone()
$residual[58] = 0xC2   # board 区：偏移 55 为结束标记，56/57 为 0x00 填充，58 起为残留字段头
$residual[59] = 0x58
$residual[60] = 0x58
$residualAreaEnd = 8 + $boardLen
$residualSum = 0
for ($i = 8; $i -lt ($residualAreaEnd - 1); $i++) { $residualSum += [int]$residual[$i] }
$residual[$residualAreaEnd - 1] = [byte]((0x100 - ($residualSum % 0x100)) % 0x100)
Assert-Equal ([int]$residual[55]) 0xC1 -Msg '夹具偏移 55 应为 board 区结束标记 0xC1'
Assert-Equal ([int]$residual[58]) 0xC2 -Msg '夹具偏移 58 应为残留字段头 0xC2'
Assert-Throws -Block { $null = Assert-IpmiFruImageIntegrity -Bytes $residual } `
    -Msg '结束标记之后既非填充也非合法字段链时应拒绝' -MessageLike '非填充数据'

# ==== l) 未修改区以 0xFF 填充：只改另一区应成功且未修改区逐字节不变 ====
Write-Output '=== l) 未修改区 0xFF 填充（只改 product） ==='
$ffPadded = [byte[]]$base.Clone()
for ($i = 56; $i -lt 63; $i++) { $ffPadded[$i] = 0xFF }   # board 区 0xC1 之后（偏移 56..62）改为 0xFF 填充
$ffSum = 0
for ($i = 8; $i -lt (8 + $boardLen - 1); $i++) { $ffSum += [int]$ffPadded[$i] }
$ffPadded[8 + $boardLen - 1] = [byte]((0x100 - ($ffSum % 0x100)) % 0x100)
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $ffPadded) $true -Msg '0xFF 填充的镜像完整性校验应通过（填充可为 0x00 或 0xFF）'
$ffPatched = New-IpmiFruPatchedImage -Bytes $ffPadded -FieldValues @{ product_name = 'BuiltinY' }
Assert-Equal $ffPatched.Length $ffPadded.Length -Msg '改写后长度应与输入相同'
Assert-BytesEqual -Actual (Get-ByteSlice -Bytes $ffPatched -Offset 8 -Count $boardLen) `
    -Expected (Get-ByteSlice -Bytes $ffPadded -Offset 8 -Count $boardLen) `
    -Msg '未修改的 board 区（0xFF 填充）应逐字节不变'
$ffValues = Get-IpmiFruImageValues -Bytes $ffPatched
Assert-Equal $ffValues['product_name'] 'BuiltinY' -Msg '回读 product_name 应为新值'
Assert-Equal $ffValues['board_serial_number'] 'RIR401GN0534A01' -Msg 'board 字段应不变'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $ffPatched) $true -Msg '改写后完整性校验应通过'

# ==== m) 非 ASCII 字段类型：消息契约「不支持该 FRU 格式」 ====
Write-Output '=== m) 非 ASCII 字段类型（消息契约） ==='
$badType = [byte[]]$base.Clone()
$badType[14] = 0x82   # board 第 1 个字段的类型/长度字节改为 6-bit ASCII（非 8-bit ASCII）
$badTypeSum = 0
for ($i = 8; $i -lt (8 + $boardLen - 1); $i++) { $badTypeSum += [int]$badType[$i] }
$badType[8 + $boardLen - 1] = [byte]((0x100 - ($badTypeSum % 0x100)) % 0x100)
Assert-Throws -Block { $null = Get-IpmiFruImageModel -Bytes $badType } `
    -Msg '非 ASCII 字段类型应拒绝，且消息含「不支持该 FRU 格式」' -MessageLike '不支持该 FRU 格式'

# ==== n) 真机（GreatWall RH5260 V6）等价结构：区末尾「0xC1 0x20」厂商 1 字节字段 ====
# 用代码等价复现真机 1152 字节镜像（chassis 3 个、board 2 个、product 4 个「0xC1 0x20」字段；
# 区按 8 字节对齐、末字节为区校验和），不把二进制真机镜像放进仓库：
#   chassis 区：2 个 N/A + 3 个 0xC1 0x20，末尾 0xC1 后跟 0x00 填充；
#   board 区：4 个可写字段 + N/A + 2 个 0xC1 0x20，末尾 0xC1 后跟 0x00 填充；
#   product 区：6 个可写字段 + N/A + 4 个 0xC1 0x20，末尾 0xC1 紧邻区校验和（两条消解分支都覆盖）。
function New-FruVendorOneByteImage {
    param([int]$Length = 1152)
    $space = [byte[]](0x20)
    $chassisArea = @{ 0 = 'N/A'; 1 = 'N/A'; 2 = $space; 3 = $space; 4 = $space }
    $boardArea = @{ 0 = 'GreatWall'; 1 = '52DC16'; 2 = '24004356ASK0293'; 3 = '24004356'
                    4 = 'N/A'; 5 = $space; 6 = $space }
    $productArea = @{ 0 = 'GreatWall'; 1 = 'RH5260 V6'; 2 = '5492035'; 3 = 'Dharma'
                      4 = 'CL5492035261900004'; 5 = '9800214304173300'; 6 = 'N/A'
                      7 = $space; 8 = $space; 9 = $space; 10 = $space }
    return New-FruImageBytes -Chassis $chassisArea -Board $boardArea -Product $productArea -Length $Length
}

Write-Output '=== n) 真机等价结构（0xC1 0x20 厂商字段） ==='
$vendorImage = New-FruVendorOneByteImage
Assert-Equal $vendorImage.Length 1152 -Msg '真机等价夹具长度应为 1152 字节'
$vendorModel = Get-IpmiFruImageModel -Bytes $vendorImage
Assert-Equal $vendorModel.Offsets.Chassis 8 -Msg 'chassis 区偏移'
Assert-Equal $vendorModel.Offsets.Board 32 -Msg 'board 区偏移'
Assert-Equal $vendorModel.Offsets.Product 96 -Msg 'product 区偏移'
$vendorChassis = Get-IpmiFruAreaModel -Bytes $vendorImage -Offset 8 -Limit 1152 -Name 'chassis' -FieldStart 3
Assert-Equal $vendorChassis.Fields.Count 5 -Msg 'chassis 区应为 2 个 N/A + 3 个 0xC1 0x20 字段'
Assert-Equal $vendorModel.Board.Fields.Count 7 -Msg 'board 区应为 4 个可写字段 + N/A + 2 个 0xC1 0x20 字段'
Assert-Equal $vendorModel.Product.Fields.Count 11 -Msg 'product 区应为 6 个可写字段 + N/A + 4 个 0xC1 0x20 字段'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $vendorImage) $true -Msg '真机等价镜像的自检应通过（厂商 1 字节字段不再被判为非填充数据）'
$vendorValues = Get-IpmiFruImageValues -Bytes $vendorImage
Assert-Equal $vendorValues['chassis_part_number'] 'N/A' -Msg 'chassis_part_number'
Assert-Equal $vendorValues['board_manufacturer'] 'GreatWall' -Msg 'board_manufacturer'
Assert-Equal $vendorValues['board_serial_number'] '24004356ASK0293' -Msg 'board_serial_number'
Assert-Equal $vendorValues['product_name'] 'RH5260 V6' -Msg 'product_name'
Assert-Equal $vendorValues['product_serial_number'] 'CL5492035261900004' -Msg 'product_serial_number'
Assert-Equal $vendorValues['asset_tag'] '9800214304173300' -Msg 'asset_tag'

# n1) 只改 product_name（长度变化）：自检通过、回读正确、chassis 与 board 区字节完全不变
$vendorProdPatched = New-IpmiFruPatchedImage -Bytes $vendorImage -FieldValues @{ product_name = 'RH5260 V61' }
Assert-Equal $vendorProdPatched.Length $vendorImage.Length -Msg '改 product_name 后镜像长度应不变'
Assert-BytesEqual -Actual (Get-ByteSlice -Bytes $vendorProdPatched -Offset 0 -Count 96) `
    -Expected (Get-ByteSlice -Bytes $vendorImage -Offset 0 -Count 96) `
    -Msg '只改 product_name 时 chassis 区与 board 区字节应逐字节不变'
$vendorProdValues = Get-IpmiFruImageValues -Bytes $vendorProdPatched
Assert-Equal $vendorProdValues['product_name'] 'RH5260 V61' -Msg '回读 product_name 应为新值'
Assert-Equal $vendorProdValues['asset_tag'] '9800214304173300' -Msg 'product 区其余字段应不变'
$vendorProdModel = Get-IpmiFruImageModel -Bytes $vendorProdPatched
Assert-Equal $vendorProdModel.Product.Fields.Count 11 -Msg '改写后 product 区 0xC1 0x20 字段仍应存在'
Assert-Equal ([int]$vendorProdModel.Product.Fields[10][0]) 0x20 -Msg 'product 区末尾 1 字节字段数据应仍为 0x20'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $vendorProdPatched) $true -Msg '改 product_name 后自检应通过'

# n2) 改 board_serial_number：board 区末尾 1 字节字段仍存在、数据 0x20、顺序不变
$vendorBoardPatched = New-IpmiFruPatchedImage -Bytes $vendorImage -FieldValues @{ board_serial_number = '24004356-TEST' }
Assert-Equal $vendorBoardPatched.Length $vendorImage.Length -Msg '改 board_serial_number 后镜像长度应不变'
$vendorBoardModel = Get-IpmiFruImageModel -Bytes $vendorBoardPatched
Assert-Equal $vendorBoardModel.Board.Fields.Count 7 -Msg '改 board_serial_number 后 board 区末尾 1 字节字段仍应存在'
Assert-Equal ([int]$vendorBoardModel.Board.Fields[4][0]) 0x4E -Msg 'board 区第 5 个字段应仍为 N/A（顺序不变）'
Assert-Equal ([int]$vendorBoardModel.Board.Fields[5][0]) 0x20 -Msg 'board 区第 6 个字段数据应仍为 0x20'
Assert-Equal ([int]$vendorBoardModel.Board.Fields[6][0]) 0x20 -Msg 'board 区第 7 个字段数据应仍为 0x20'
$vendorBoardValues = Get-IpmiFruImageValues -Bytes $vendorBoardPatched
Assert-Equal $vendorBoardValues['board_serial_number'] '24004356-TEST' -Msg '回读 board_serial_number 应为新值'
Assert-Equal $vendorBoardValues['product_name'] 'RH5260 V6' -Msg 'board 改写后 product_name 应不变'
Assert-BytesEqual -Actual (Get-ByteSlice -Bytes $vendorBoardPatched -Offset 8 -Count 24) `
    -Expected (Get-ByteSlice -Bytes $vendorImage -Offset 8 -Count 24) `
    -Msg '只改 board_serial_number 时 chassis 区字节应逐字节不变'
Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $vendorBoardPatched) $true -Msg '改 board_serial_number 后自检应通过'

Write-Output 'ALL TESTS PASSED: test-fru-image.ps1'
exit 0
