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
#   f) 含 multi 区：改 board 后原 multi 区字节序列完整存在于新镜像
#   g) 字段加长超过镜像容量：throw 含 '超过'
#   h) 非 ASCII / 空值：throw（复用 Test-IpmiFruValue 消息）
#   i) board 区只有 2 字段时改 board_part_number：throw 含 '没有第 3 个字段'
#   j) 手工破坏 board 区校验和：解析 throw 含 '校验和'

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

# ==== k) 字段链自检：长度字节为 0xC1 的「1 字节字段」镜像，区校验和自洽也必须被识破 ====
Write-Output '=== k) 字段链自检（0xC1 吞字段） ==='
$buggy = [byte[]]$base.Clone()
$buggy[24] = 0xC1          # board 第 3 个字段（board_serial_number）的长度字节被写成结束标记
$buggy[25] = [byte][char]'X'  # 其后仍有原字段残字节，区校验和仍可自洽
$buggyAreaEnd = 8 + $boardLen
$buggySum = 0
for ($i = 8; $i -lt ($buggyAreaEnd - 1); $i++) { $buggySum += [int]$buggy[$i] }
$buggy[$buggyAreaEnd - 1] = [byte]((0x100 - ($buggySum % 0x100)) % 0x100)
Assert-Throws -Block { $null = Assert-IpmiFruImageIntegrity -Bytes $buggy } `
    -Msg '区校验和自洽但字段链被 0xC1 截断时应拒绝' -MessageLike '字段'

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

Write-Output 'ALL TESTS PASSED: test-fru-image.ps1'
exit 0
