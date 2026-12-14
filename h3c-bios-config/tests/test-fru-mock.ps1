# tests/test-fru-mock.ps1
# FRU 镜像夹具与 mock ipmitool 多设备行为测试
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-mock.ps1
#
# 覆盖：
#   1. New-FruImageBytes 夹具编码（长度、头部版本、头/区校验和、区偏移、超长报错）
#   2. mock fru print（多设备分段 / 单设备 / 未知 id）
#   3. mock fru read/write（原始镜像读写、writeCount、设备间互不影响）
#   4. fru write 长度不符 / failWrite（exit 1 且镜像与计数不变）
#   5. corruptWrite（写入被篡改，print 可见）
#   6. raw 0x0a 0x10 [id]（每设备容量，缺 id 视为 0）与 raw 0x0a 0x11（真实读镜像 / 单次 ≤64 / 越界全 0xFF）
#   7. fru edit 不再支持
#   8. 单设备状态往返（回写后 devices 仍为 JSON 数组）

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'fru-fixtures.ps1')

$script:mockCmd = Join-Path $script:testRoot 'mock-ipmitool.cmd'
$script:tempDir = Join-Path $env:TEMP ('fru-mock-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $script:tempDir -Force | Out-Null
$script:statePath = Join-Path $script:tempDir 'ipmi-state.json'
$env:MOCK_IPMI_STATE = $script:statePath

# 调用 mock（经 .cmd 包装，与产品调用 ipmitool.exe 的方式一致）；返回 { ExitCode; Output }
function Invoke-MockIpmitool {
    param([string[]]$ArgList)
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = (& $script:mockCmd @ArgList 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $saved
    }
    return [pscustomobject]@{ ExitCode = $code; Output = $out }
}

# 按 'FRU Device Description : <name> (ID <n>)' 切段，返回 @{ Id; Name; Lines }
function Get-PrintSegments {
    param([string]$Text)
    $segments = New-Object System.Collections.Generic.List[object]
    $current = $null
    foreach ($line in @([string]$Text -split "\r?\n")) {
        if ($line -match '^FRU Device Description\s*:\s*(.*?)\s*\(ID\s+(\d+)\)\s*$') {
            $current = [pscustomobject]@{
                Id    = [int]$Matches[2]
                Name  = [string]$Matches[1]
                Lines = New-Object System.Collections.Generic.List[string]
            }
            [void]$segments.Add($current)
            continue
        }
        if ($null -ne $current) { [void]$current.Lines.Add($line) }
    }
    return , $segments.ToArray()
}

# 取某段内指定标签的值；标签不存在返回 ''
function Get-SegmentField {
    param($Segment, [string]$Label)
    if ($null -eq $Segment) { return '' }
    $pattern = '^\s*' + [regex]::Escape($Label) + '\s*:\s?(.*)$'
    foreach ($line in $Segment.Lines) {
        if ($line -match $pattern) { return ([string]$Matches[1]).TrimEnd("`r").TrimEnd() }
    }
    return ''
}

# 取某段内指定标签的整行原文（用于校验精确格式）；不存在返回 $null
function Get-SegmentLine {
    param($Segment, [string]$Label)
    if ($null -eq $Segment) { return $null }
    $pattern = '^\s*' + [regex]::Escape($Label) + '\s*:'
    foreach ($line in $Segment.Lines) {
        if ($line -match $pattern) { return $line }
    }
    return $null
}

# 取某段的标签名序列（按输出顺序）
function Get-SegmentLabels {
    param($Segment)
    $labels = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Segment) { return , $labels.ToArray() }
    foreach ($line in $Segment.Lines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -match '^\s*(.+?)\s*:') { [void]$labels.Add([string]$Matches[1]) }
    }
    return , $labels.ToArray()
}

function Read-StateJson {
    return ([IO.File]::ReadAllText($script:statePath, [Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Write-StateJson {
    param($State)
    $json = ($State | ConvertTo-Json -Depth 8 -Compress)
    [IO.File]::WriteAllText($script:statePath, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# 就地修改 mock 状态里的布尔开关（failWrite / corruptWrite）
function Set-StateFlag {
    param([string]$Name, [bool]$Value)
    $s = Read-StateJson
    $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
    Write-StateJson -State $s
}

# 取 mock 状态里某设备的镜像字节
function Get-StateImageBytes {
    param([int]$Id)
    foreach ($d in @((Read-StateJson).devices)) {
        if ([int]$d.id -eq $Id) { return , [Convert]::FromBase64String([string]$d.image) }
    }
    return $null
}

# 解析 raw 0x0a 0x10 输出（前两字节小端）为容量
function ConvertFrom-RawSize {
    param([string]$Text)
    $tokens = [regex]::Matches([string]$Text, '(?i)\b[0-9a-f]{2}\b')
    if ($tokens.Count -lt 2) { return -1 }
    $b0 = [Convert]::ToInt32($tokens[0].Value, 16)
    $b1 = [Convert]::ToInt32($tokens[1].Value, 16)
    return ($b0 + ($b1 * 256))
}

# ==== 1. 夹具构造 ====
Write-Output '=== 1. New-FruImageBytes 夹具编码 ==='
$dev0Image = New-FruImageBytes -Board @{0='Inspur';1='Server';2='SN0';3='PN0'} `
                               -Product @{0='Inspur';1='Builtin';2='PPN0';3='V1';4='PSN0';5='TAG0'} `
                               -Chassis @{0='CPN0';1='CSN0'} -Length 128
$dev9Image = New-FruImageBytes -Board @{0='Inspur';1='RI';2='RIR401GN0534A01';3='GZRI-03405-102'} `
                               -Product $null -Length 256
Assert-Equal $dev0Image.Length 128 -Msg '带 chassis/board/product 的镜像长度'
Assert-Equal $dev9Image.Length 256 -Msg '夹具长度'
Assert-Equal ([int]$dev9Image[0]) 1 -Msg '头部版本应为 1'
Assert-Equal (([int]$dev9Image[7] + ($dev9Image[0..6] | Measure-Object -Sum).Sum) % 256) 0 -Msg '头校验和自洽'
Assert-Equal ([int]$dev9Image[2]) 0 -Msg '无 chassis 区时 chassis 偏移应为 0'
Assert-Equal ([int]$dev9Image[3]) 1 -Msg '无 chassis 区时 board 区偏移应为 8（1×8）'
Assert-Equal ([int]$dev9Image[4]) 0 -Msg '无 product 区时 product 偏移应为 0'
Assert-Equal ([int]$dev0Image[2]) 1 -Msg 'chassis 区应从偏移 8 开始'
Assert-Equal ([int]$dev0Image[3]) 3 -Msg 'chassis 区 16 字节，board 应从 24 开始（3×8）'
$boardOff = [int]$dev9Image[3] * 8
$boardLen = [int]$dev9Image[$boardOff + 1] * 8
Assert-Equal $boardLen 56 -Msg 'board 区 4 字段应按 8 字节对齐为 56 字节'
$boardSum = 0
for ($i = $boardOff; $i -lt ($boardOff + $boardLen); $i++) { $boardSum += [int]$dev9Image[$i] }
Assert-Equal ($boardSum % 256) 0 -Msg 'board 区校验和自洽'
$boardChecksum = [int]$dev9Image[$boardOff + $boardLen - 1]
$boardOthersSum = $boardSum - $boardChecksum
Assert-Equal $boardChecksum ((256 - ($boardOthersSum % 256)) % 256) -Msg 'board 区末字节应为区校验和'
$tooLong = $false
try { $null = New-FruImageBytes -Board @{0='A'} -Product $null -Length 8 } catch { $tooLong = $true }
Assert-Equal $tooLong $true -Msg '所需长度超过 -Length 应报错'

# ==== 2. fru print 多设备 ====
Write-Output '=== 2. mock fru print 多设备 ==='
$stateJson = New-MockIpmiStateJson -Devices @(
    @{ Id = 0; Name = 'Builtin FRU Device'; Image = $dev0Image },
    @{ Id = 9; Name = 'RISERA'; Image = $dev9Image }
)
[IO.File]::WriteAllText($script:statePath, $stateJson, (New-Object System.Text.UTF8Encoding($false)))
$stateBytes = [IO.File]::ReadAllBytes($script:statePath)
$hasBom = ($stateBytes.Length -ge 3 -and $stateBytes[0] -eq 0xEF -and $stateBytes[1] -eq 0xBB -and $stateBytes[2] -eq 0xBF)
Assert-Equal $hasBom $false -Msg '状态 JSON 应无 BOM'
$state = Read-StateJson
Assert-Equal (@($state.devices).Count) 2 -Msg '状态应含 2 个设备'
Assert-Equal $state.failWrite $false -Msg 'failWrite 默认应为 false'
Assert-Equal $state.corruptWrite $false -Msg 'corruptWrite 默认应为 false'
Assert-Equal ([int]$state.writeCount) 0 -Msg 'writeCount 默认应为 0'

$printAll = Invoke-MockIpmitool @('fru', 'print')
Assert-Equal $printAll.ExitCode 0 -Msg ('fru print 应成功，输出：' + $printAll.Output)
$segments = Get-PrintSegments -Text $printAll.Output
Assert-Equal $segments.Count 2 -Msg 'fru print 应按 id 升序输出 2 段'
Assert-Equal $segments[0].Id 0 -Msg '第一段应为设备 0'
Assert-Equal $segments[1].Id 9 -Msg '第二段应为设备 9'
Assert-Equal $segments[0].Name 'Builtin FRU Device' -Msg '设备 0 名称'
Assert-Equal $segments[1].Name 'RISERA' -Msg '设备 9 名称'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Chassis Part Number') 'CPN0' -Msg '设备 0 Chassis Part Number'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Chassis Serial') 'CSN0' -Msg '设备 0 Chassis Serial'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Board Mfg') 'Inspur' -Msg '设备 0 Board Mfg'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Board Product') 'Server' -Msg '设备 0 Board Product'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Board Serial') 'SN0' -Msg '设备 0 Board Serial'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Board Part Number') 'PN0' -Msg '设备 0 Board Part Number'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Product Manufacturer') 'Inspur' -Msg '设备 0 Product Manufacturer'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Product Name') 'Builtin' -Msg '设备 0 Product Name'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Product Part Number') 'PPN0' -Msg '设备 0 Product Part Number'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Product Version') 'V1' -Msg '设备 0 Product Version'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Product Serial') 'PSN0' -Msg '设备 0 Product Serial'
Assert-Equal (Get-SegmentField -Segment $segments[0] -Label 'Product Asset Tag') 'TAG0' -Msg '设备 0 Product Asset Tag'
Assert-Equal (Get-SegmentField -Segment $segments[1] -Label 'Board Mfg') 'Inspur' -Msg '设备 9 Board Mfg'
Assert-Equal (Get-SegmentField -Segment $segments[1] -Label 'Board Serial') 'RIR401GN0534A01' -Msg '设备 9 Board Serial'
Assert-Equal (Get-SegmentField -Segment $segments[1] -Label 'Board Part Number') 'GZRI-03405-102' -Msg '设备 9 Board Part Number'
Assert-Equal (Get-SegmentField -Segment $segments[1] -Label 'Product Name') '' -Msg '设备 9 无 product 区，Product Name 应为空'
Assert-Equal (Get-SegmentField -Segment $segments[1] -Label 'Chassis Part Number') '' -Msg '设备 9 无 chassis 区，Chassis Part Number 应为空'

$expectedLabels = @(
    'Chassis Part Number', 'Chassis Serial',
    'Board Mfg', 'Board Product', 'Board Serial', 'Board Part Number',
    'Product Manufacturer', 'Product Name', 'Product Part Number', 'Product Version', 'Product Serial', 'Product Asset Tag'
)
$dev0Labels = Get-SegmentLabels -Segment $segments[0]
Assert-Equal $dev0Labels.Count 12 -Msg '每段应输出 12 个标签行'
Assert-Equal ($dev0Labels -join '|') ($expectedLabels -join '|') -Msg '标签集合与顺序应与产品 $IpmiPrintLabels 一致'
Assert-Equal ((Get-SegmentLabels -Segment $segments[1]) -join '|') ($expectedLabels -join '|') -Msg '无 product 区的设备也应输出完整 12 个标签'
Assert-Equal (Get-SegmentLine -Segment $segments[0] -Label 'Board Mfg') (' {0,-22}: {1}' -f 'Board Mfg', 'Inspur') -Msg '非空字段行应精确为「空格+标签补到 22 列+冒号空格+值」'
Assert-Equal (Get-SegmentLine -Segment $segments[1] -Label 'Product Name') (' {0,-22}:  ' -f 'Product Name') -Msg '空值行冒号后应恰好两个空格'
Assert-Equal (Get-SegmentLine -Segment $segments[1] -Label 'Chassis Serial') (' {0,-22}:  ' -f 'Chassis Serial') -Msg '无 chassis 区时 Chassis Serial 空值行格式应精确'
Assert-Equal ([bool]((Get-SegmentLine -Segment $segments[1] -Label 'Product Version').EndsWith(':  '))) $true -Msg '空值行应以「冒号+两个空格」结尾'

$print9 = Invoke-MockIpmitool @('fru', 'print', '9')
Assert-Equal $print9.ExitCode 0 -Msg ('fru print 9 应成功，输出：' + $print9.Output)
$seg9 = Get-PrintSegments -Text $print9.Output
Assert-Equal $seg9.Count 1 -Msg 'fru print 9 应只输出 1 段'
Assert-Equal $seg9[0].Name 'RISERA' -Msg 'fru print 9 设备名应为 RISERA'

$printUnknown = Invoke-MockIpmitool @('fru', 'print', '7')
Assert-Equal $printUnknown.ExitCode 1 -Msg ('未知设备 id 的 fru print 应 exit 1，输出：' + $printUnknown.Output)

# ==== 3. fru read / write ====
Write-Output '=== 3. mock fru read / write ==='
$readFile = Join-Path $script:tempDir 'dev9-read.bin'
$readResult = Invoke-MockIpmitool @('fru', 'read', '9', $readFile)
Assert-Equal $readResult.ExitCode 0 -Msg ('fru read 9 应成功，输出：' + $readResult.Output)
$readBytes = [IO.File]::ReadAllBytes($readFile)
Assert-Equal $readBytes.Length 256 -Msg 'fru read 应写出该设备的原始镜像字节'
Assert-Equal ([Convert]::ToBase64String($readBytes)) ([Convert]::ToBase64String($dev9Image)) -Msg 'fru read 内容应与设备镜像一致'

$newDev9 = New-FruImageBytes -Board @{0='Updated';1='RI';2='NEWSN';3='GZRI-03405-102'} -Product $null -Length 256
$writeFile = Join-Path $script:tempDir 'dev9-write.bin'
[IO.File]::WriteAllBytes($writeFile, $newDev9)
$writeResult = Invoke-MockIpmitool @('fru', 'write', '9', $writeFile)
Assert-Equal $writeResult.ExitCode 0 -Msg ('fru write 9 应成功，输出：' + $writeResult.Output)
$segAfterWrite = (Get-PrintSegments -Text (Invoke-MockIpmitool @('fru', 'print', '9')).Output)[0]
Assert-Equal (Get-SegmentField -Segment $segAfterWrite -Label 'Board Mfg') 'Updated' -Msg 'write 后 Board Mfg 应为新值'
Assert-Equal (Get-SegmentField -Segment $segAfterWrite -Label 'Board Serial') 'NEWSN' -Msg 'write 后 Board Serial 应为新值'
$stateAfterWrite = Read-StateJson
Assert-Equal ([int]$stateAfterWrite.writeCount) 1 -Msg 'write 成功后 writeCount 应为 1'
Assert-Equal ([Convert]::ToBase64String((Get-StateImageBytes -Id 9))) ([Convert]::ToBase64String($newDev9)) -Msg '设备 9 镜像应被更新'
Assert-Equal ([Convert]::ToBase64String((Get-StateImageBytes -Id 0))) ([Convert]::ToBase64String($dev0Image)) -Msg '设备 0 镜像不应受影响'

# ==== 4. 长度不符 / failWrite ====
Write-Output '=== 4. fru write 长度不符与 failWrite ==='
$beforeB64 = [Convert]::ToBase64String((Get-StateImageBytes -Id 9))
$shortFile = Join-Path $script:tempDir 'dev9-short.bin'
[IO.File]::WriteAllBytes($shortFile, (New-FruImageBytes -Board @{0='A'} -Product $null -Length 128))
$shortResult = Invoke-MockIpmitool @('fru', 'write', '9', $shortFile)
Assert-Equal $shortResult.ExitCode 1 -Msg ('长度不符的 fru write 应 exit 1，输出：' + $shortResult.Output)
Assert-Equal ([Convert]::ToBase64String((Get-StateImageBytes -Id 9))) $beforeB64 -Msg '长度不符时镜像不应变化'

Set-StateFlag -Name 'failWrite' -Value $true
$failFile = Join-Path $script:tempDir 'dev9-fail.bin'
$failImage = New-FruImageBytes -Board @{0='FAILED';1='RI';2='NEWSN';3='GZRI-03405-102'} -Product $null -Length 256
[IO.File]::WriteAllBytes($failFile, $failImage)
$failResult = Invoke-MockIpmitool @('fru', 'write', '9', $failFile)
Assert-Equal $failResult.ExitCode 1 -Msg ('failWrite=true 的 fru write 应 exit 1，输出：' + $failResult.Output)
Assert-Equal ([Convert]::ToBase64String((Get-StateImageBytes -Id 9))) $beforeB64 -Msg 'failWrite 时镜像不应变化'
$stateAfterFail = Read-StateJson
Assert-Equal ([int]$stateAfterFail.writeCount) 1 -Msg 'failWrite 时 writeCount 不应增加'
Set-StateFlag -Name 'failWrite' -Value $false

# ==== 5. corruptWrite ====
Write-Output '=== 5. corruptWrite 写入被篡改 ==='
Set-StateFlag -Name 'corruptWrite' -Value $true
$corruptFile = Join-Path $script:tempDir 'dev9-corrupt.bin'
$corruptImage = New-FruImageBytes -Board @{0='Inspur';1='RI';2='NEWSN';3='GZRI-03405-102'} -Product $null -Length 256
[IO.File]::WriteAllBytes($corruptFile, $corruptImage)
$corruptResult = Invoke-MockIpmitool @('fru', 'write', '9', $corruptFile)
Assert-Equal $corruptResult.ExitCode 0 -Msg ('corruptWrite 时 write 仍应成功，输出：' + $corruptResult.Output)
$segCorrupt = (Get-PrintSegments -Text (Invoke-MockIpmitool @('fru', 'print', '9')).Output)[0]
Assert-Equal (Get-SegmentField -Segment $segCorrupt -Label 'Board Mfg') 'Xnspur' -Msg 'corruptWrite 应把 board 区首字段首字节改成 X'
$stateAfterCorrupt = Read-StateJson
Assert-Equal ([int]$stateAfterCorrupt.writeCount) 2 -Msg 'corruptWrite 成功后 writeCount 应 +1'
Set-StateFlag -Name 'corruptWrite' -Value $false

# ==== 6. raw 0x0a 0x10 [id] ====
Write-Output '=== 6. raw 0x0a 0x10 [id] ==='
$raw9 = Invoke-MockIpmitool @('raw', '0x0a', '0x10', '0x09')
Assert-Equal $raw9.ExitCode 0 -Msg ('raw 0x0a 0x10 0x09 应成功，输出：' + $raw9.Output)
Assert-Equal ([bool](($raw9.Output.Trim()) -match '^00 01$')) $true -Msg ('256 字节应输出 00 01（实际：' + $raw9.Output.Trim() + '）')
Assert-Equal (ConvertFrom-RawSize -Text $raw9.Output) 256 -Msg '设备 9 容量应等于其镜像长度'
$rawDefault = Invoke-MockIpmitool @('raw', '0x0a', '0x10')
Assert-Equal $rawDefault.ExitCode 0 -Msg ('raw 0x0a 0x10 应成功，输出：' + $rawDefault.Output)
Assert-Equal (ConvertFrom-RawSize -Text $rawDefault.Output) 128 -Msg '缺 id 应视为设备 0（128 字节）'

# 区字节读取（raw 0x0a 0x11）：真实读镜像 + 单次 ≤64 字节 + 越界全 0xFF
$rawBoard = Invoke-MockIpmitool @('raw', '0x0a', '0x11', '0x00', '8', '0', '2')
Assert-Equal $rawBoard.ExitCode 0 -Msg ('raw 0x0a 0x11 应成功，输出：' + $rawBoard.Output)
$rawBoardTokens = @([regex]::Matches($rawBoard.Output, '(?i)\b[0-9a-f]{2}\b') | ForEach-Object { $_.Value })
Assert-Equal $rawBoardTokens.Count 3 -Msg 'raw 0x0a 0x11 输出应为「计数 + len 个字节」'
Assert-Equal (($rawBoardTokens[1..2]) -join ' ') '01 02' -Msg '偏移 8 应读出 chassis 区头（版本 01、区长度 02）'
$rawClamp = Invoke-MockIpmitool @('raw', '0x0a', '0x11', '0x09', '0', '0', '200')
Assert-Equal $rawClamp.ExitCode 0 -Msg ('超长 len 应被钳制而非报错，输出：' + $rawClamp.Output)
$rawClampTokens = @([regex]::Matches($rawClamp.Output, '(?i)\b[0-9a-f]{2}\b'))
Assert-Equal ($rawClampTokens.Count - 1) 64 -Msg 'len 200 应钳制为 64 字节'
Assert-Equal $rawClampTokens[0].Value '40' -Msg '返回计数应为 0x40（64）'
$rawOob = Invoke-MockIpmitool @('raw', '0x0a', '0x11', '0x09', '192', '6', '16')
Assert-Equal $rawOob.ExitCode 0 -Msg ('越界偏移应返回全 0xFF，输出：' + $rawOob.Output)
$rawOobTokens = @([regex]::Matches($rawOob.Output, '(?i)\b[0-9a-f]{2}\b') | ForEach-Object { $_.Value })
$rawOobData = @($rawOobTokens | Select-Object -Skip 1)
Assert-Equal $rawOobData.Count 16 -Msg '越界读取仍应返回请求的 16 字节'
Assert-Equal (@($rawOobData | Where-Object { $_ -notmatch '^ff$' }).Count) 0 -Msg '越界读取数据应全为 ff'

# ==== 7. fru edit 不再支持 ====
Write-Output '=== 7. fru edit 不再支持 ==='
$editResult = Invoke-MockIpmitool @('fru', 'edit', '0', 'field', 'b', '0', 'X')
Assert-Equal $editResult.ExitCode 1 -Msg ('fru edit 应 exit 1，输出：' + $editResult.Output)
Assert-Equal ([bool]($editResult.Output -match 'fru edit is not supported')) $true -Msg ('应提示 fru edit 不再支持，输出：' + $editResult.Output)

# ==== 8. 单设备状态往返（PS 5.1 单元素数组不得退化）====
Write-Output '=== 8. 单设备状态往返 ==='
$soloImage = New-FruImageBytes -Board @{0='Solo';1='RI';2='SN9';3='PN9'} -Product $null -Length 256
$soloJson = New-MockIpmiStateJson -Devices @(@{ Id = 9; Name = 'RISERA'; Image = $soloImage })
[IO.File]::WriteAllText($script:statePath, $soloJson, (New-Object System.Text.UTF8Encoding($false)))
$soloWrite = New-FruImageBytes -Board @{0='SoloX';1='RI';2='SN9';3='PN9'} -Product $null -Length 256
$soloFile = Join-Path $script:tempDir 'dev9-solo.bin'
[IO.File]::WriteAllBytes($soloFile, $soloWrite)
$soloResult = Invoke-MockIpmitool @('fru', 'write', '9', $soloFile)
Assert-Equal $soloResult.ExitCode 0 -Msg ('单设备状态 fru write 应成功，输出：' + $soloResult.Output)
$soloRawText = [IO.File]::ReadAllText($script:statePath, [Text.Encoding]::UTF8)
Assert-Equal ([bool]$soloRawText.StartsWith('{"devices":[{"')) $true -Msg ('回写后 devices 仍应为 JSON 数组（实际开头：' + $soloRawText.Substring(0, 20) + '）')
$soloState = Read-StateJson
Assert-Equal (@($soloState.devices).Count) 1 -Msg '单设备状态回写后应仍解析出 1 个设备'
Assert-Equal ([int]$soloState.devices[0].id) 9 -Msg '单设备状态回写后设备 id 应保留'
Assert-Equal ([int]$soloState.writeCount) 1 -Msg '单设备状态 writeCount 应为 1'
Assert-Equal ([Convert]::ToBase64String((Get-StateImageBytes -Id 9))) ([Convert]::ToBase64String($soloWrite)) -Msg '单设备状态回写后镜像应为新镜像'
$soloSeg = (Get-PrintSegments -Text (Invoke-MockIpmitool @('fru', 'print', '9')).Output)[0]
Assert-Equal (Get-SegmentField -Segment $soloSeg -Label 'Board Mfg') 'SoloX' -Msg '单设备状态回写后 print 应显示新值'

Remove-Item Env:MOCK_IPMI_STATE -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $script:tempDir -Recurse -Force -ErrorAction SilentlyContinue
Write-Output 'ALL TESTS PASSED: test-fru-mock.ps1'
exit 0
