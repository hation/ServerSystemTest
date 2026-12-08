# tests/mock-ipmitool.ps1
# 有状态的 ipmitool 模拟器：支持 fru print/read/write/edit 与 raw 0x0a 0x10 0x00。
# 状态文件路径由环境变量 MOCK_IPMI_STATE 指定（UTF-8 无 BOM JSON）。
# 由 tests/mock-ipmitool.cmd 以 powershell.exe -File 调用。

$ErrorActionPreference = 'Stop'

$statePath = $env:MOCK_IPMI_STATE
if ([string]::IsNullOrWhiteSpace($statePath)) {
    [Console]::Error.WriteLine('mock-ipmitool: 环境变量 MOCK_IPMI_STATE 未设置')
    exit 1
}

function Get-DefaultFields {
    return [ordered]@{
        chassis_part_number   = 'N/A'
        chassis_serial_number = 'N/A'
        board_manufacturer    = ''
        board_product_name    = '52DB16'
        board_serial_number   = '24002949FH908815'
        board_part_number     = '24002949'
        product_manufacturer  = ''
        product_name          = '2U Rack Server'
        product_part_number   = '98002003'
        product_version       = 'Dhyana2'
        product_serial_number = '9800200308400719'
        asset_tag             = 'N/A'
    }
}

function Save-State {
    param($State)
    $json = $State | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($statePath, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-State {
    $defaults = Get-DefaultFields
    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) {
        $state = [ordered]@{ fields = $defaults; failField = ''; editCount = 0 }
        Save-State $state
        return $state
    }
    $text = [IO.File]::ReadAllText($statePath, [Text.Encoding]::UTF8)
    $obj = $null
    try { $obj = $text | ConvertFrom-Json } catch { $obj = $null }
    $fields = Get-DefaultFields
    if ($null -ne $obj) {
        $fieldsProp = $obj.PSObject.Properties | Where-Object { $_.Name -eq 'fields' } | Select-Object -First 1
        if ($null -ne $fieldsProp -and $null -ne $fieldsProp.Value) {
            foreach ($k in @($fields.Keys)) {
                $p = $fieldsProp.Value.PSObject.Properties | Where-Object { $_.Name -eq $k } | Select-Object -First 1
                if ($null -ne $p) { $fields[$k] = [string]$p.Value }
            }
        }
    }
    $fail = ''
    if ($null -ne $obj) {
        $fp = $obj.PSObject.Properties | Where-Object { $_.Name -eq 'failField' } | Select-Object -First 1
        if ($null -ne $fp -and $null -ne $fp.Value) { $fail = [string]$fp.Value }
    }
    $editCount = 0
    if ($null -ne $obj) {
        $ep = $obj.PSObject.Properties | Where-Object { $_.Name -eq 'editCount' } | Select-Object -First 1
        if ($null -ne $ep -and $null -ne $ep.Value) { $editCount = [int]$ep.Value }
    }
    return [ordered]@{ fields = $fields; failField = $fail; editCount = $editCount }
}

function Show-Usage {
    [Console]::Error.WriteLine('usage: mock-ipmitool [-I lanplus -H host -p port -U user -P pass -N n -R n] fru print|read|write|edit ... | raw 0x0a 0x10 0x00')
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

function Get-FieldKeyByCoord {
    param([string]$Section, [string]$Index)
    $map = @{
        'c0' = 'chassis_part_number';  'c1' = 'chassis_serial_number'
        'b0' = 'board_manufacturer';   'b1' = 'board_product_name'
        'b2' = 'board_serial_number';  'b3' = 'board_part_number'
        'p0' = 'product_manufacturer'; 'p1' = 'product_name'
        'p2' = 'product_part_number';  'p3' = 'product_version'
        'p4' = 'product_serial_number'; 'p5' = 'asset_tag'
    }
    $coord = ($Section + $Index).ToLowerInvariant()
    if (-not $map.ContainsKey($coord)) { return $null }
    return $map[$coord]
}

$pos = Get-PositionalArgs -Raw @($args)
if ($pos.Count -eq 0) { Show-Usage; exit 1 }

switch ($pos[0]) {
    'fru' {
        if ($pos.Count -lt 3 -or [string]$pos[2] -ne '0') { Show-Usage; exit 1 }
        $sub = [string]$pos[1]
        switch ($sub) {
            'print' {
                if ($env:MOCK_IPMI_STDERR -eq '1') {
                    [Console]::Error.WriteLine('Warning: test warning')
                }
                $state = Get-State
                $labels = [ordered]@{
                    chassis_part_number   = 'Chassis Part Number'
                    chassis_serial_number = 'Chassis Serial'
                    board_manufacturer    = 'Board Mfg'
                    board_product_name    = 'Board Product'
                    board_serial_number   = 'Board Serial'
                    board_part_number     = 'Board Part Number'
                    product_manufacturer  = 'Product Manufacturer'
                    product_name          = 'Product Name'
                    product_part_number   = 'Product Part Number'
                    product_version       = 'Product Version'
                    product_serial_number = 'Product Serial'
                    asset_tag             = 'Product Asset Tag'
                }
                Write-Output 'FRU Device Description : Builtin FRU Device (ID 0)'
                foreach ($k in $labels.Keys) {
                    $val = [string]$state.fields[$k]
                    if ($val.Length -eq 0) {
                        Write-Output (' {0,-22}:  ' -f $labels[$k])
                    } else {
                        Write-Output (' {0,-22}: {1}' -f $labels[$k], $val)
                    }
                }
                exit 0
            }
            'read' {
                if ($pos.Count -lt 4) { Show-Usage; exit 1 }
                $file = [string]$pos[3]
                $state = Get-State
                $text = ([ordered]@{ fields = $state.fields } | ConvertTo-Json -Depth 6)
                $bytes = [Text.Encoding]::UTF8.GetBytes($text)
                if ($bytes.Length -gt 1152) {
                    [Console]::Error.WriteLine('mock-ipmitool: state JSON 超过 1152 字节')
                    exit 1
                }
                $image = New-Object byte[] 1152
                [Array]::Copy($bytes, $image, $bytes.Length)
                [IO.File]::WriteAllBytes($file, $image)
                exit 0
            }
            'write' {
                if ($pos.Count -lt 4) { Show-Usage; exit 1 }
                $file = [string]$pos[3]
                if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
                    [Console]::Error.WriteLine("mock-ipmitool: 镜像不存在：$file")
                    exit 1
                }
                $bytes = [IO.File]::ReadAllBytes($file)
                if ($bytes.Length -ne 1152) {
                    [Console]::Error.WriteLine(("mock-ipmitool: 镜像长度 {0}，应为 1152" -f $bytes.Length))
                    exit 1
                }
                $end = $bytes.Length
                for ($i = 0; $i -lt $bytes.Length; $i++) {
                    if ($bytes[$i] -eq 0) { $end = $i; break }
                }
                $text = [Text.Encoding]::UTF8.GetString($bytes, 0, $end)
                $obj = $null
                try { $obj = $text | ConvertFrom-Json } catch { $obj = $null }
                if ($null -eq $obj -or $null -eq $obj.fields) {
                    [Console]::Error.WriteLine('mock-ipmitool: 镜像 JSON 解析失败')
                    exit 1
                }
                $state = Get-State
                $incoming = Get-DefaultFields
                foreach ($k in @($incoming.Keys)) {
                    $p = $obj.fields.PSObject.Properties | Where-Object { $_.Name -eq $k } | Select-Object -First 1
                    if ($null -ne $p) { $incoming[$k] = [string]$p.Value }
                }
                $state.fields = $incoming
                Save-State $state
                exit 0
            }
            'edit' {
                if ($pos.Count -lt 7 -or [string]$pos[3] -ne 'field') { Show-Usage; exit 1 }
                $section = [string]$pos[4]
                $index = [string]$pos[5]
                $value = [string]$pos[6]
                $key = Get-FieldKeyByCoord -Section $section -Index $index
                if (-not $key) {
                    [Console]::Error.WriteLine(("mock-ipmitool: 未知字段坐标 {0}{1}" -f $section, $index))
                    exit 1
                }
                $state = Get-State
                $coord = ($section + $index).ToLowerInvariant()
                if ([string]$state.failField -eq $coord) {
                    [Console]::Error.WriteLine(("mock-ipmitool: 已注入故障 failField={0}" -f $coord))
                    exit 1
                }
                $oldValue = [string]$state.fields[$key]
                $state.fields[$key] = $value
                $state.editCount = [int]$state.editCount + 1
                Save-State $state
                # 模拟真机 ipmitool：长度变化（resize）时实际写入成功但返回退出码 1
                if ($env:MOCK_IPMI_RESIZE_EXIT -eq '1' -and $oldValue.Length -ne $value.Length) {
                    [Console]::Error.WriteLine('String size are not equal, resizing fru to fit new string')
                    exit 1
                }
                exit 0
            }
            default { Show-Usage; exit 1 }
        }
    }
    'raw' {
        if ($pos.Count -ge 4 -and [string]$pos[1] -eq '0x0a' -and [string]$pos[2] -eq '0x10' -and [string]$pos[3] -eq '0x00') {
            Write-Output ' 80 04 00'
            exit 0
        }
        # FRU 区域读取：raw 0x0a 0x11 0x00 <lo> <hi> <len>，模拟空区（全 0xFF）
        if ($pos.Count -ge 7 -and [string]$pos[1] -eq '0x0a' -and [string]$pos[2] -eq '0x11' -and [string]$pos[3] -eq '0x00') {
            $len = 16
            try { $len = [Convert]::ToInt32([string]$pos[6], 10) } catch { $len = 16 }
            if ($len -lt 0) { $len = 0 }
            if ($len -gt 64) { $len = 64 }
            $parts = New-Object System.Collections.Generic.List[string]
            $parts.Add(('{0:x2}' -f $len))
            for ($i = 0; $i -lt $len; $i++) { $parts.Add('ff') }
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
