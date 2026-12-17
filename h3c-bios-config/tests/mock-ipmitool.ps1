# tests/mock-ipmitool.ps1
# 有状态的 ipmitool 模拟器：支持多设备 fru print/read/write 与 raw 0x0a 0x10 [id]。
# 状态文件路径由环境变量 MOCK_IPMI_STATE 指定（UTF-8 无 BOM JSON）：
#   { "devices": [ { "id": 9, "name": "RISERA", "image": "<base64>" } ],
#     "failWrite": false, "corruptWrite": false, "writeCount": 0 }
# 由 tests/mock-ipmitool.cmd 以 powershell.exe -File 调用。
# 行为契约见 docs/superpowers/plans/2026-12-14-fru-multi-device.md Task 1。

$ErrorActionPreference = 'Stop'

$statePath = $env:MOCK_IPMI_STATE
if ([string]::IsNullOrWhiteSpace($statePath)) {
    [Console]::Error.WriteLine('mock-ipmitool: environment variable MOCK_IPMI_STATE is not set')
    exit 1
}

# ipmitool fru print 的标签 → (区, 字段索引)；顺序与产品 $IpmiPrintLabels 一致（沿用旧 mock 有序表）
$script:Labels = @(
    @{ Label = 'Chassis Part Number'; Area = 'chassis'; Index = 0 }
    @{ Label = 'Chassis Serial'; Area = 'chassis'; Index = 1 }
    @{ Label = 'Board Mfg'; Area = 'board'; Index = 0 }
    @{ Label = 'Board Product'; Area = 'board'; Index = 1 }
    @{ Label = 'Board Serial'; Area = 'board'; Index = 2 }
    @{ Label = 'Board Part Number'; Area = 'board'; Index = 3 }
    @{ Label = 'Product Manufacturer'; Area = 'product'; Index = 0 }
    @{ Label = 'Product Name'; Area = 'product'; Index = 1 }
    @{ Label = 'Product Part Number'; Area = 'product'; Index = 2 }
    @{ Label = 'Product Version'; Area = 'product'; Index = 3 }
    @{ Label = 'Product Serial'; Area = 'product'; Index = 4 }
    @{ Label = 'Product Asset Tag'; Area = 'product'; Index = 5 }
)

function Write-ErrorLine {
    param([string]$Text)
    [Console]::Error.WriteLine('mock-ipmitool: ' + $Text)
}

function Show-Usage {
    Write-ErrorLine 'usage: mock-ipmitool [-I lanplus -H host -p port -U user -P pass -N n -R n] fru print [id] | fru read <id> <file> | fru write <id> <file> | raw 0x0a 0x10 [id]'
}

# 跳过连接选项及其值，返回子命令起始位置后的参数列表。
function Get-PositionalArgs {
    param([string[]]$Raw)
    $opts = @('-I', '-H', '-p', '-U', '-P', '-N', '-R', '-L', '-t', '-b', '-m')
    $pos = New-Object System.Collections.Generic.List[string]
    $i = 0
    while ($i -lt $Raw.Count) {
        $a = [string]$Raw[$i]
        if ($opts -contains $a) { $i += 2; continue }
        if ($a.StartsWith('-')) { $i += 1; continue }
        $pos.Add($a)
        $i++
    }
    return $pos.ToArray()
}

# 解析设备号：支持十进制与 0x 前缀
function ConvertTo-FruId {
    param([string]$Text)
    $t = ([string]$Text).Trim()
    if ($t -match '^(?i)0x([0-9a-f]+)$') { return [Convert]::ToInt32($Matches[1], 16) }
    try { return [Convert]::ToInt32($t, 10) } catch { throw ("invalid FRU device id: {0}" -f $Text) }
}

function ConvertTo-IntValue {
    param([string]$Text, [int]$Default = 0)
    $t = ([string]$Text).Trim()
    if ($t -match '^(?i)0x([0-9a-f]+)$') { return [Convert]::ToInt32($Matches[1], 16) }
    try { return [Convert]::ToInt32($t, 10) } catch { return $Default }
}

function Get-State {
    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) {
        Write-ErrorLine ("state file not found: {0}" -f $statePath)
        exit 1
    }
    $text = [IO.File]::ReadAllText($statePath, [Text.Encoding]::UTF8)
    $obj = $null
    try { $obj = $text | ConvertFrom-Json } catch { $obj = $null }
    if ($null -eq $obj) {
        Write-ErrorLine 'state JSON parse failed'
        exit 1
    }
    return $obj
}

function Save-State {
    param($State)
    $json = $State | ConvertTo-Json -Depth 8 -Compress
    [IO.File]::WriteAllText($statePath, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# 取设备列表（已按 id 升序），镜像解码为 byte[]
function Get-DeviceList {
    param($State)
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($d in @($State.devices)) {
        if ($null -eq $d) { continue }
        $image = [byte[]]@()
        $b64 = [string]$d.image
        if (-not [string]::IsNullOrWhiteSpace($b64)) { $image = [Convert]::FromBase64String($b64) }
        [void]$list.Add([pscustomobject]@{
            Id    = [int]$d.id
            Name  = [string]$d.name
            Image = $image
        })
    }
    return , @($list.ToArray() | Sort-Object Id)
}

function Get-Device {
    param($Devices, [int]$FruId)
    foreach ($d in @($Devices)) {
        if ($null -ne $d -and $d.Id -eq $FruId) { return $d }
    }
    return $null
}

# 按头部偏移解出某区的 ASCII 字段列表（字段不足时不臆造，返回实际个数）。
# board 字段自区头 +6（版本/长度/语言/3 字节日期），chassis/product 自 +3。
function Get-AreaFieldValues {
    param([byte[]]$Bytes, [string]$Area)
    $values = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Bytes -or $Bytes.Length -lt 8) { return , $values.ToArray() }

    $offsetByte = 0
    $fieldsStart = 3
    if ($Area -eq 'chassis') {
        $offsetByte = 2
        $fieldsStart = 3
    } elseif ($Area -eq 'board') {
        $offsetByte = 3
        $fieldsStart = 6
    } elseif ($Area -eq 'product') {
        $offsetByte = 4
        $fieldsStart = 3
    } else {
        return , $values.ToArray()
    }

    $offset = [int]$Bytes[$offsetByte] * 8
    if ($offset -le 0 -or ($offset + 2) -gt $Bytes.Length) { return , $values.ToArray() }
    $areaLength = [int]$Bytes[$offset + 1] * 8
    if ($areaLength -le 0) { return , $values.ToArray() }
    $areaEnd = [Math]::Min($offset + $areaLength, $Bytes.Length)
    $limit = $areaEnd - 1   # 末字节为区校验和

    $i = $offset + $fieldsStart
    while ($i -lt $limit) {
        $lenByte = [int]$Bytes[$i]
        # 此处刻意与产品解析器不同：mock 模拟真 ipmitool/BMC 的严格语义（0xC1 一律当结束标记），
        # 产品侧为兼容厂商 1 字节字段而按「0xC1 之后是否填充」做宽容解析（见 scripts/H3C-IpmiFru.ps1）。
        if ($lenByte -eq 0xC1) { break }
        if (($lenByte -shr 6) -ne 3) { break }
        $len = $lenByte -band 0x3F
        $i++
        if ($len -le 0) {
            [void]$values.Add('')
            continue
        }
        if (($i + $len) -gt $limit) { break }
        [void]$values.Add([Text.Encoding]::ASCII.GetString($Bytes, $i, $len))
        $i += $len
    }
    return , $values.ToArray()
}

# 输出一台设备的 fru print 段落（描述行 + 12 个标签行，空值冒号后两个空格）
function Write-FruSegment {
    param($Device)
    $chassisFields = Get-AreaFieldValues -Bytes $Device.Image -Area 'chassis'
    $boardFields = Get-AreaFieldValues -Bytes $Device.Image -Area 'board'
    $productFields = Get-AreaFieldValues -Bytes $Device.Image -Area 'product'

    Write-Output ('FRU Device Description : {0} (ID {1})' -f $Device.Name, $Device.Id)
    foreach ($item in $script:Labels) {
        $fields = $productFields
        if ($item.Area -eq 'chassis') { $fields = $chassisFields }
        elseif ($item.Area -eq 'board') { $fields = $boardFields }
        $arr = @($fields)
        $val = ''
        if ($arr.Count -gt $item.Index) { $val = [string]$arr[$item.Index] }
        if ($val.Length -eq 0) {
            Write-Output (' {0,-22}:  ' -f $item.Label)
        } else {
            Write-Output (' {0,-22}: {1}' -f $item.Label, $val)
        }
    }
}

# corruptWrite 注入：把镜像 board 区第一个字段的首字节改成 'X'
function Set-BoardFirstFieldByteX {
    param([byte[]]$Bytes)
    $copy = [byte[]]$Bytes.Clone()
    if ($copy.Length -lt 8) { return , $copy }
    $boardOffset = [int]$copy[3] * 8
    if ($boardOffset -le 0) { return , $copy }
    $i = $boardOffset + 6
    if (($i + 1) -ge $copy.Length) { return , $copy }
    $lenByte = [int]$copy[$i]
    if ($lenByte -eq 0xC1 -or ($lenByte -shr 6) -ne 3) { return , $copy }
    if (($lenByte -band 0x3F) -le 0) { return , $copy }
    $copy[$i + 1] = [byte]0x58
    return , $copy
}

$pos = Get-PositionalArgs -Raw @($args)
if ($pos.Count -eq 0) { Show-Usage; exit 1 }

switch ($pos[0]) {
    'fru' {
        if ($pos.Count -lt 2) { Show-Usage; exit 1 }
        $sub = [string]$pos[1]
        switch ($sub) {
            'print' {
                if ($env:MOCK_IPMI_STDERR -eq '1') {
                    [Console]::Error.WriteLine('Warning: test warning')
                }
                $state = Get-State
                $devices = Get-DeviceList -State $state
                if ($pos.Count -ge 3) {
                    $id = ConvertTo-FruId -Text $pos[2]
                    $dev = Get-Device -Devices $devices -FruId $id
                    if ($null -eq $dev) {
                        Write-ErrorLine ("unknown FRU device id {0}" -f $id)
                        exit 1
                    }
                    Write-FruSegment -Device $dev
                    exit 0
                }
                if ($devices.Count -eq 0) {
                    Write-ErrorLine 'no FRU devices in state'
                    exit 1
                }
                foreach ($d in $devices) { Write-FruSegment -Device $d }
                exit 0
            }
            'read' {
                if ($pos.Count -lt 4) { Show-Usage; exit 1 }
                $id = ConvertTo-FruId -Text $pos[2]
                $file = [string]$pos[3]
                $state = Get-State
                $dev = Get-Device -Devices (Get-DeviceList -State $state) -FruId $id
                if ($null -eq $dev) {
                    Write-ErrorLine ("unknown FRU device id {0}" -f $id)
                    exit 1
                }
                [IO.File]::WriteAllBytes($file, $dev.Image)
                exit 0
            }
            'write' {
                if ($pos.Count -lt 4) { Show-Usage; exit 1 }
                $id = ConvertTo-FruId -Text $pos[2]
                $file = [string]$pos[3]
                $state = Get-State
                $dev = Get-Device -Devices (Get-DeviceList -State $state) -FruId $id
                if ($null -eq $dev) {
                    Write-ErrorLine ("unknown FRU device id {0}" -f $id)
                    exit 1
                }
                if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
                    Write-ErrorLine ("image file not found: {0}" -f $file)
                    exit 1
                }
                $bytes = [IO.File]::ReadAllBytes($file)
                if ($bytes.Length -ne $dev.Image.Length) {
                    Write-ErrorLine ("image length {0} does not match FRU device {1} size {2}" -f $bytes.Length, $id, $dev.Image.Length)
                    exit 1
                }
                if ([bool]$state.failWrite) {
                    Write-ErrorLine 'injected write failure (failWrite=true)'
                    exit 1
                }
                if ([bool]$state.corruptWrite) { $bytes = Set-BoardFirstFieldByteX -Bytes $bytes }
                foreach ($d in @($state.devices)) {
                    if ([int]$d.id -eq $id) { $d.image = [Convert]::ToBase64String($bytes) }
                }
                $state.writeCount = [int]$state.writeCount + 1
                Save-State -State $state
                exit 0
            }
            'edit' {
                [Console]::Error.WriteLine('fru edit is not supported')
                exit 1
            }
            default { Show-Usage; exit 1 }
        }
    }
    'raw' {
        if ($pos.Count -ge 3 -and [string]$pos[1] -eq '0x0a' -and [string]$pos[2] -eq '0x10') {
            $id = 0
            if ($pos.Count -ge 4) { $id = ConvertTo-FruId -Text $pos[3] }
            $state = Get-State
            $dev = Get-Device -Devices (Get-DeviceList -State $state) -FruId $id
            if ($null -eq $dev) {
                Write-ErrorLine ("unknown FRU device id {0}" -f $id)
                exit 1
            }
            $len = $dev.Image.Length
            Write-Output (' {0:x2} {1:x2}' -f ($len -band 0xFF), (($len -shr 8) -band 0xFF))
            exit 0
        }
        # 兼容：raw 0x0a 0x11 <id> <lo> <hi> <len> 读取 FRU 区字节（真实读镜像；越界/无数据返回 0xFF）
        if ($pos.Count -ge 7 -and [string]$pos[1] -eq '0x0a' -and [string]$pos[2] -eq '0x11') {
            $id = ConvertTo-FruId -Text $pos[3]
            $lo = ConvertTo-IntValue -Text $pos[4]
            $hi = ConvertTo-IntValue -Text $pos[5]
            $len = ConvertTo-IntValue -Text $pos[6]
            # 与真机 ipmitool 一致：单次最多返回 64 字节，负数按 0
            if ($len -lt 0) { $len = 0 }
            if ($len -gt 64) { $len = 64 }
            $state = Get-State
            $dev = Get-Device -Devices (Get-DeviceList -State $state) -FruId $id
            if ($null -eq $dev) {
                Write-ErrorLine ("unknown FRU device id {0}" -f $id)
                exit 1
            }
            $offset = $lo + ($hi * 256)
            # 偏移越界视为空区：全部返回 0xFF（Test-IpmiFruAreaEmpty 依赖该语义）
            $inRange = ($offset -ge 0 -and $offset -lt $dev.Image.Length)
            $parts = New-Object System.Collections.Generic.List[string]
            $parts.Add(('{0:x2}' -f $len))
            for ($i = 0; $i -lt $len; $i++) {
                $index = $offset + $i
                if ($inRange -and $index -lt $dev.Image.Length) {
                    $parts.Add(('{0:x2}' -f [int]$dev.Image[$index]))
                } else {
                    $parts.Add('ff')
                }
            }
            Write-Output (' ' + ($parts -join ' '))
            exit 0
        }
        Show-Usage
        exit 1
    }
    default {
        Show-Usage
        exit 1
    }
}
