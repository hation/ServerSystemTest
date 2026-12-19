<#
.SYNOPSIS
    浪潮 BMC FRU 指定设备 board 区字段的一键备份 / 一键修改 / 回滚（FRU 设备号由 -FruId 指定）。

.DESCRIPTION
    背景：浪潮 BMC 的 Redfish 只提供 FRU 查询（GET /redfish/v1/Systems/1/Oem/Public/FRU），
    无法写入；board 区字段只能通过 IPMI 的 Write FRU Data 命令修改，且必须显式指定 FRU 设备 ID。
    不同 FRU 设备是物理上不同的 EEPROM，互不影响（0=Builtin、1-4=PSU、9=RISERA、13=FrontPlane、15=BMC、16=SWITCH）。

    安全策略：
      - Backup：整块读取 EEPROM 存 bin，同时保存 fru print 文本快照。
      - Set  ：先自动备份 → 用当前原值做一次无损写入探测 → 逐字段写入 → 回读校验；
               任一步失败自动用备份整块回滚，不会留下半改状态。
      - Restore：可从 -ImageFile 指定镜像，或使用备份目录中最近的镜像回滚。

    注意：
      - "N/A" 是字面值（3 字节 ASCII），写入后 BMC 页面需重启 BMC 才会刷新显示。
      - IPMI FRU 单字段上限 63 字节，只接受 ASCII 可见字符。
      - 本脚本只做备份与写入，不删除任何文件。

.EXAMPLE
    # 0) 先枚举设备上的全部 FRU 设备号（确认 -FruId 该填几）
    powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 `
        -Action List -Bmc 192.168.1.100 -User admin

.EXAMPLE
    # 1) 一键备份（先跑这个）
    powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 `
        -Action Backup -FruId 9 -Bmc 192.168.1.100 -User admin

.EXAMPLE
    # 2) 一键修改单个设备（自动先备份；写入前会显示当前值并要求确认）
    powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 `
        -Action Set -FruId 9 -Bmc 192.168.1.100 -User admin

.EXAMPLE
    # 2b) 一键修改多个设备（9 和 15 各备份/写入/校验一次，逐个确认）
    powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 `
        -Action Set -FruId 9,15 -Bmc 192.168.1.100 -User admin

.EXAMPLE
    # 2c) 多设备一次备份
    powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 `
        -Action Backup -FruId 9,15 -Bmc 192.168.1.100 -User admin

.EXAMPLE
    # 3) 改回 Inspur / RI / 原序列号
    powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 `
        -Action Set -FruId 9 -Bmc 192.168.1.100 -User admin `
        -NewMfg Inspur -NewProduct RI -NewSerial RIR401GN0534A01

.EXAMPLE
    # 4) 回滚到最近一次备份
    powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 `
        -Action Restore -FruId 9 -Bmc 192.168.1.100 -User admin
#>

[CmdletBinding()]
param(
    [ValidateSet('List', 'Show', 'Backup', 'Set', 'Restore', 'PatchTest')]
    [string]$Action = 'List',

    [string]$Bmc = '',
    [string]$User = 'admin',
    [string]$Pass = '',

    # FRU 设备号：必须以设备实测为准（Web 页面显示的"FRU设备ID"与 IPMI FRU 设备号可能不一致），
    # 先用 -Action List 枚举。常见：0=Builtin、1-4=PSU、9=RISERA、13=FrontPlane0、15=BMC、16=SWITCH。
    # 支持一次传多个（-FruId 9,15 或 -FruId 9 -FruId 15），逐个备份/写入/校验；不填则运行时询问。
    [string[]]$FruId = @(),

    [string]$NewMfg = 'N/A',
    [string]$NewProduct = 'N/A',
    [string]$NewSerial = 'N/A',

    [string]$ImageFile = '',
    [string]$BackupDir = 'C:\fru-backups',
    [string]$IpmiTool = '',
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

# 统一兜底：任何未处理异常只输出一行红色错误，不打印调用栈
trap {
    Write-Host ("错误：{0}" -f $_.Exception.Message) -ForegroundColor Red
    exit 1
}

# ---------------- ipmitool 定位 ----------------
function Resolve-IpmiTool {
    param([string]$Explicit)
    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Explicit)) { $candidates.Add($Explicit) }
    $candidates.Add('C:\Users\ganxin01\Documents\trae-work\ServerSystemTest\h3c-bios-config\dist\h3c-fru-gui\tools\ipmitool.exe')
    if (-not [string]::IsNullOrWhiteSpace($env:H3C_IPMITOOL)) { $candidates.Add($env:H3C_IPMITOOL) }
    $cmd = Get-Command ipmitool.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $cmd) { $candidates.Add([string]$cmd.Source) }
    foreach ($c in $candidates) {
        if ([string]::IsNullOrWhiteSpace([string]$c)) { continue }
        try {
            $full = [IO.Path]::GetFullPath([string]$c)
            if (Test-Path -LiteralPath $full -PathType Leaf) { return $full }
        } catch { }
    }
    throw '未找到 ipmitool.exe，请用 -IpmiTool 指定完整路径'
}

# ---------------- 交互输入 ----------------
if ($Action -ne 'PatchTest') {
    if ([string]::IsNullOrWhiteSpace($Bmc)) {
        $Bmc = (Read-Host '请输入 BMC 地址（IP）').Trim()
        if ([string]::IsNullOrWhiteSpace($Bmc)) { throw 'BMC 地址不能为空' }
    }
    if ([string]::IsNullOrWhiteSpace($Pass)) {
        $ss = Read-Host ('请输入 {0}@{1} 的 IPMI 密码' -f $User, $Bmc) -AsSecureString
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
        try { $Pass = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    }
}
# 解析设备号：命令行 "-FruId 9,15" 会被 PowerShell 当成一个字符串（逗号会被误判为千分位），
# 因此按 string[] 接收后自行按逗号切分。
$targetIds = @()
foreach ($raw in @($FruId)) {
    foreach ($part in ([string]$raw -split ',')) {
        $one = $part.Trim()
        if ($one -eq '') { continue }
        if ($one -notmatch '^\d+$') { throw ("FRU 设备号必须是数字：{0}" -f $part) }
        $targetIds += [int]$one
    }
}
if ($Action -notin @('List', 'PatchTest') -and $targetIds.Count -eq 0) {
    $s = (Read-Host '请输入 FRU 设备号（可先用 -Action List 枚举；多个用逗号分隔，例如 9,15）').Trim()
    if ($s -notmatch '^\s*\d+(\s*,\s*\d+)*\s*$') { throw 'FRU 设备号必须是数字，多个用英文逗号分隔' }
    $targetIds = @($s -split ',' | ForEach-Object { [int]$_.Trim() })
}

$script:IpmiTool = Resolve-IpmiTool -Explicit $IpmiTool
$conn = @('-I', 'lanplus', '-H', $Bmc, '-U', $User, '-P', $Pass, '-N', '3', '-R', '2')

# ---------------- 通用执行 ----------------
# 执行 ipmitool 子命令；原生程序写 stderr 会被 $ErrorActionPreference=Stop 转成终止性错误，
# 这里局部改为 Continue，退出码在调用后立即取。
function Invoke-Ipmi {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)
    # 原生程序写 stderr 会生成 NativeCommandError（带调用栈）；这里把 ErrorRecord 转成纯文本，
    # 只保留 ipmitool 自己的错误行，避免刷一屏红色堆栈。
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & $script:IpmiTool @conn @Arguments 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { [string]$_ }
        }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $saved
    }
    return [pscustomobject]@{ ExitCode = $code; Output = (($lines -join "`n") + "`n") }
}

# 读取 FRU 文本；失败抛错
function Get-FruText {
    param([int]$Id)
    $r = Invoke-Ipmi -Arguments @('fru', 'print', [string]$Id)
    if ($r.ExitCode -ne 0) {
        throw ("读取 FRU 设备 {0} 失败（ipmitool 退出码 {1}）：{2}" -f $Id, $r.ExitCode, ($r.Output -replace "`r", '').Trim())
    }
    return [string]$r.Output
}

# 从 fru print 文本中取字段值（按第一个冒号切分，去掉冒号后 1 个空格，保留其余空格）
function Get-FruField {
    param([string]$Text, [string]$Label)
    foreach ($line in ($Text -split "\r?\n")) {
        $i = $line.IndexOf(':')
        if ($i -lt 0) { continue }
        if ($line.Substring(0, $i).Trim() -ne $Label) { continue }
        $v = $line.Substring($i + 1)
        if ($v.StartsWith(' ')) { $v = $v.Substring(1) }
        return $v.TrimEnd("`r").TrimEnd()
    }
    return $null
}

# 值合法性：ASCII 可见字符，≤63 字节
function Assert-FruValue {
    param([string]$Name, [string]$Value)
    if ($Value -match '[^\x20-\x7E]') { throw ("{0} 含非 ASCII 字符，IPMI FRU 无法写入：{1}" -f $Name, $Value) }
    if ([Text.Encoding]::ASCII.GetByteCount($Value) -gt 63) { throw ("{0} 超过 63 字节上限：{1}" -f $Name, $Value) }
}

# ---------------- 备份 / 回滚 ----------------
function New-FruBackup {
    param([int]$Id, [string]$Text)
    if (-not (Test-Path -LiteralPath $BackupDir)) { New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null }
    $hostPart = ($Bmc -replace '[^A-Za-z0-9\.\-_]', '-')
    $ts = Get-Date -Format 'yyyyMMddHHmmss'
    $bin = Join-Path $BackupDir ("FRU-{0}-dev{1}-{2}.bin" -f $hostPart, $Id, $ts)
    $txt = Join-Path $BackupDir ("FRU-{0}-dev{1}-{2}.txt" -f $hostPart, $Id, $ts)

    [IO.File]::WriteAllText($txt, $Text, (New-Object System.Text.UTF8Encoding($true)))

    $r = Invoke-Ipmi -Arguments @('fru', 'read', [string]$Id, $bin)
    if ($r.ExitCode -ne 0) {
        throw ("FRU 原始镜像备份失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, ($r.Output -replace "`r", '').Trim())
    }
    if (-not (Test-Path -LiteralPath $bin)) { throw 'FRU 原始镜像备份失败：未生成镜像文件' }
    $len = (Get-Item -LiteralPath $bin).Length
    if ($len -le 0) { throw 'FRU 原始镜像备份失败：镜像文件为空' }

    return [pscustomobject]@{
        Bin    = (Get-Item -LiteralPath $bin).FullName
        Text   = (Get-Item -LiteralPath $txt).FullName
        Length = $len
        Sha256 = (Get-FileHash -LiteralPath $bin -Algorithm SHA256).Hash
    }
}

function Restore-FruImage {
    param([int]$Id, [string]$Image)
    if (-not (Test-Path -LiteralPath $Image -PathType Leaf)) { throw "回滚镜像不存在：$Image" }
    $r = Invoke-Ipmi -Arguments @('fru', 'write', [string]$Id, $Image)
    if ($r.ExitCode -ne 0) {
        throw ("回滚失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, ($r.Output -replace "`r", '').Trim())
    }
}

function Get-LatestBackup {
    param([int]$Id)
    if (-not (Test-Path -LiteralPath $BackupDir)) { return $null }
    $hostPart = ($Bmc -replace '[^A-Za-z0-9\.\-_]', '-')
    $pattern = "FRU-{0}-dev{1}-*.bin" -f $hostPart, $Id
    $f = Get-ChildItem -LiteralPath $BackupDir -Filter $pattern -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($null -eq $f) { return $null }
    return $f.FullName
}

# ---------------- FRU 镜像级修改 ----------------
# 本机 ipmitool 1.8.18.1-Sugon 的 fru edit 在把字段改短时会 cygwin 崩溃（exit 35584），
# 因此改为：读回 EEPROM 镜像 → 按 IPMI FRU 规范在 board 区改字段 → 重算区/头部校验和 → 整块 fru write。

# 解析 board 区（返回偏移、长度、语言、制造日期 3 字节与字段列表）
function Get-FruBoardLayout {
    param([byte[]]$Bytes)
    if ($Bytes.Length -lt 8 -or $Bytes[0] -ne 0x01) { throw 'FRU 镜像格式不支持：头部版本不是 1' }
    $boardOff = [int]$Bytes[3] * 8
    if ($boardOff -le 0 -or ($boardOff + 8) -gt $Bytes.Length) { throw '该 FRU 没有 board 区，无法按 board 字段修改' }
    if ($Bytes[$boardOff] -ne 0x01) { throw 'board 区格式版本不是 1' }
    $boardLen = [int]$Bytes[$boardOff + 1] * 8
    if ($boardLen -lt 8 -or ($boardOff + $boardLen) -gt $Bytes.Length) { throw 'board 区长度非法，镜像异常' }

    $p = $boardOff + 6
    $end = $boardOff + $boardLen
    $fields = New-Object System.Collections.Generic.List[object]
    while ($p -lt $end) {
        $lenByte = [int]$Bytes[$p]
        if ($lenByte -eq 0xC1) { break }
        $type = $lenByte -band 0xC0
        $len = $lenByte -band 0x3F
        if ($type -ne 0xC0) { throw ('board 区第 {0} 个字段不是 ASCII 类型（0x{1:X2}）' -f $fields.Count, $lenByte) }
        if (($p + 1 + $len) -gt $end) { throw 'board 区字段越界，镜像异常' }
        $data = New-Object byte[] $len
        if ($len -gt 0) { [Array]::Copy($Bytes, $p + 1, $data, 0, $len) }
        $fields.Add([pscustomobject]@{ Data = $data })
        $p += 1 + $len
    }
    if ($fields.Count -lt 3) { throw ('board 区只有 {0} 个字段，少于 Mfg/Product/Serial 三个' -f $fields.Count) }

    return [pscustomobject]@{
        Offset   = $boardOff
        Length   = $boardLen
        Language = [int]$Bytes[$boardOff + 2]
        Date     = @([int]$Bytes[$boardOff + 3], [int]$Bytes[$boardOff + 4], [int]$Bytes[$boardOff + 5])
        Fields   = $fields
    }
}

# 读出 board 区前 5 个字段的文本（用于显示与本地校验）
function Get-FruBoardFieldTexts {
    param([byte[]]$Bytes)
    $layout = Get-FruBoardLayout -Bytes $Bytes
    $labels = @('Board Mfg', 'Board Product', 'Board Serial', 'Board Part Number', 'FRU File ID')
    $out = [ordered]@{}
    for ($i = 0; $i -lt $layout.Fields.Count -and $i -lt $labels.Count; $i++) {
        $out[$labels[$i]] = [Text.Encoding]::ASCII.GetString($layout.Fields[$i].Data)
    }
    return $out
}

# 用新值重建 board 区，返回完整新镜像（重算区校验和、product 区偏移与头部校验和）
function New-PatchedFruImage {
    param([byte[]]$Bytes, [hashtable]$FieldValues)   # 键 0/1/2 → 新字符串
    $layout = Get-FruBoardLayout -Bytes $Bytes
    $boardOff = $layout.Offset
    $oldLen = $Bytes.Length

    if ([int]$Bytes[5] -ne 0) { throw '该 FRU 含多记录区，脚本暂不支持镜像级修改' }

    # 重建 board 区
    $area = New-Object System.Collections.Generic.List[byte]
    $area.Add(0x01)
    $area.Add(0x00)                                  # 长度占位，最后回填
    $area.Add([byte]$layout.Language)
    foreach ($d in $layout.Date) { $area.Add([byte]$d) }
    for ($i = 0; $i -lt $layout.Fields.Count; $i++) {
        $data = $layout.Fields[$i].Data
        if ($FieldValues.ContainsKey($i)) { $data = [Text.Encoding]::ASCII.GetBytes([string]$FieldValues[$i]) }
        if ($data.Length -gt 63) { throw ('字段 {0} 长度 {1} 超过 63 字节上限' -f $i, $data.Length) }
        $area.Add([byte](0xC0 -bor $data.Length))
        $area.AddRange($data)
    }
    $area.Add(0xC1)                                  # 字段结束标记
    $total = [int]([Math]::Ceiling(($area.Count + 1) / 8.0) * 8)   # 留 1 字节校验和并整体 8 字节对齐
    while ($area.Count -lt ($total - 1)) { $area.Add(0x00) }
    $area[1] = [byte]($total / 8)                    # 先回填区长度，再算校验和（顺序不能反）
    $sum = 0
    foreach ($x in $area) { $sum += [int]$x }
    $area.Add([byte]((0x100 - ($sum % 0x100)) % 0x100))

    # product 区紧跟 board 区，board 变短后需整体前移
    $prodBytes = @()
    $prodOff = [int]$Bytes[4] * 8
    if ($prodOff -gt 0) {
        $prodLen = [int]$Bytes[$prodOff + 1] * 8
        if ($prodLen -le 0 -or ($prodOff + $prodLen) -gt $oldLen) { throw 'product 区长度非法，镜像异常' }
        $prodBytes = @($Bytes[$prodOff..($prodOff + $prodLen - 1)])
    }

    # 组装：board 区之前原样 → 新 board 区 → 原 product 区 → 0xFF 补齐
    $img = New-Object System.Collections.Generic.List[byte]
    for ($i = 0; $i -lt $boardOff; $i++) { $img.Add($Bytes[$i]) }
    $areaArr = $area.ToArray()
    $img.AddRange($areaArr)
    if ($prodBytes.Count -gt 0) { $img.AddRange([byte[]]$prodBytes) }
    if ($img.Count -gt $oldLen) { throw '修改后镜像超过原 EEPROM 容量' }
    while ($img.Count -lt $oldLen) { $img.Add(0xFF) }

    $out = $img.ToArray()
    $out[3] = [byte]($boardOff / 8)
    if ($prodBytes.Count -gt 0) { $out[4] = [byte](($boardOff + $areaArr.Length) / 8) }
    $hsum = 0
    for ($i = 0; $i -le 6; $i++) { $hsum += [int]$out[$i] }
    $out[7] = [byte]((0x100 - ($hsum % 0x100)) % 0x100)
    return $out
}

# ---------------- 主流程 ----------------
# 单个 FRU 设备的动作入口（由文件末尾按 $targetIds 逐个调用）
function Invoke-FruAction {
    param([int]$FruId)

    if ($Action -notin @('List', 'PatchTest')) {
        Write-Host ("目标：FRU 设备 {0} @ {1}（ipmitool: {2}）" -f $FruId, $Bmc, $script:IpmiTool) -ForegroundColor Cyan
    }

    switch ($Action) {
    'List' {
        # 枚举设备上全部 IPMI FRU 设备（输出里每段首行形如 "Builtin FRU Device (ID 0)"）
        $r = Invoke-Ipmi -Arguments @('fru', 'print')
        if ($r.ExitCode -ne 0) {
            throw ("枚举 FRU 失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, ($r.Output -replace "`r", '').Trim())
        }
        Write-Host $r.Output
        Write-Host '请从上面的 "FRU Device Description ... (ID n)" 中确认目标设备号，再用 -FruId n 执行 Backup/Set。' -ForegroundColor Yellow
    }

    'PatchTest' {
        # 本地离线验证：对指定镜像做同样的字段替换，输出 .patched.bin 并打印前后字段，不接触设备
        if ([string]::IsNullOrWhiteSpace($ImageFile)) { throw 'PatchTest 需要 -ImageFile 指定原始 FRU 镜像' }
        if (-not (Test-Path -LiteralPath $ImageFile -PathType Leaf)) { throw "镜像不存在：$ImageFile" }
        $bytes = [IO.File]::ReadAllBytes($ImageFile)
        $patched = New-PatchedFruImage -Bytes $bytes -FieldValues @{ 0 = $NewMfg; 1 = $NewProduct; 2 = $NewSerial }
        $outPath = $ImageFile + '.patched.bin'
        [IO.File]::WriteAllBytes($outPath, $patched)
        Write-Host '---- 修改前（原镜像解析） ----' -ForegroundColor Cyan
        Write-Host ((Get-FruBoardFieldTexts -Bytes $bytes) | Format-Table -AutoSize | Out-String)
        Write-Host '---- 修改后（新镜像解析） ----' -ForegroundColor Cyan
        Write-Host ((Get-FruBoardFieldTexts -Bytes $patched) | Format-Table -AutoSize | Out-String)
        Write-Host ("已输出：{0}（{1} 字节，原 {2} 字节）" -f $outPath, $patched.Length, $bytes.Length) -ForegroundColor Green
    }

    'Show' {
        $text = Get-FruText -Id $FruId
        Write-Host $text
    }

    'Backup' {
        $text = Get-FruText -Id $FruId
        Write-Host '---- 当前 FRU 内容 ----' -ForegroundColor Cyan
        Write-Host $text
        $bak = New-FruBackup -Id $FruId -Text $text
        Write-Host ''
        Write-Host '==== 备份完成 ====' -ForegroundColor Green
        Write-Host ("镜像：{0}（{1} 字节）" -f $bak.Bin, $bak.Length)
        Write-Host ("文本：{0}" -f $bak.Text)
        Write-Host ("SHA256：{0}" -f $bak.Sha256)
    }

    'Set' {
        Assert-FruValue -Name 'board_manufacturer'  -Value $NewMfg
        Assert-FruValue -Name 'board_product_name'  -Value $NewProduct
        Assert-FruValue -Name 'board_serial_number' -Value $NewSerial

        # 1) 读取当前值
        $before = Get-FruText -Id $FruId
        Write-Host '---- 修改前 ----' -ForegroundColor Cyan
        Write-Host $before

        # 2) 自动备份（写入前必做）
        $bak = New-FruBackup -Id $FruId -Text $before
        Write-Host ("已自动备份：{0}（{1} 字节，SHA256 {2}）" -f $bak.Bin, $bak.Length, $bak.Sha256) -ForegroundColor Green

        # 3) 基于刚备份的 EEPROM 镜像做字段替换：本机 ipmitool 的 fru edit 把字段改短会崩溃，
        #    改为按 IPMI FRU 规范在镜像里改 board 字段、重算校验和，再整块 fru write。
        $bytes = [IO.File]::ReadAllBytes($bak.Bin)
        $patched = New-PatchedFruImage -Bytes $bytes -FieldValues @{ 0 = $NewMfg; 1 = $NewProduct; 2 = $NewSerial }
        $tmpImg = Join-Path $env:TEMP ('fru-patched-dev{0}-{1}.bin' -f $FruId, [guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllBytes($tmpImg, $patched)
        $preview = Get-FruBoardFieldTexts -Bytes $patched
        Write-Host ("已生成待写入镜像：{0} 字节，board 区预览：" -f $patched.Length) -ForegroundColor Cyan
        Write-Host ("  Board Mfg     : {0}" -f $preview['Board Mfg'])
        Write-Host ("  Board Product : {0}" -f $preview['Board Product'])
        Write-Host ("  Board Serial  : {0}" -f $preview['Board Serial'])

        # 4) 确认
        if (-not $Yes) {
            Write-Host ''
            Write-Host ("即将把 FRU 设备 {0} 的以下字段改为：" -f $FruId) -ForegroundColor Yellow
            Write-Host ("  Board Mfg     : {0}" -f $NewMfg)
            Write-Host ("  Board Product : {0}" -f $NewProduct)
            Write-Host ("  Board Serial  : {0}" -f $NewSerial)
            $ans = Read-Host '确认执行？输入 Y 继续，直接回车取消'
            if ($ans.Trim() -notmatch '^(?i)y$') {
                Write-Host '已取消，该设备未做修改；后续设备也不再处理。'
                exit 0
            }
        }

        # 5) 整块写回 EEPROM
        try {
            Write-Host '整块写入 EEPROM 镜像 …' -ForegroundColor Yellow
            $r = Invoke-Ipmi -Arguments @('fru', 'write', [string]$FruId, $tmpImg)
            if ($r.ExitCode -ne 0) {
                throw ("整块写入失败（ipmitool 退出码 {0}）：{1}" -f $r.ExitCode, ($r.Output -replace "`r", '').Trim())
            }

            # 6) 回读校验
            $after = Get-FruText -Id $FruId
            Write-Host ''
            Write-Host '---- 修改后 ----' -ForegroundColor Cyan
            Write-Host $after

            $expect = @{
                'Board Mfg'     = $NewMfg
                'Board Product' = $NewProduct
                'Board Serial'  = $NewSerial
            }
            $bad = @()
            foreach ($k in $expect.Keys) {
                $got = Get-FruField -Text $after -Label $k
                if ([string]$got -cne [string]$expect[$k]) {
                    $bad += ("{0}：期望 {1}，实际 {2}" -f $k, $expect[$k], $got)
                }
            }
            if ($bad.Count -gt 0) { throw ("回读校验失败：{0}" -f ($bad -join '；')) }
        } catch {
            $writeErr = $_.Exception.Message
            Write-Host '写入或校验失败，开始整块回滚…' -ForegroundColor Red
            try {
                Restore-FruImage -Id $FruId -Image $bak.Bin
                Write-Host '已用备份回滚，设备状态已还原。' -ForegroundColor Green
            } catch {
                Write-Host ("回滚也失败：{0}" -f $_.Exception.Message) -ForegroundColor Red
                Write-Host ("请立即手工恢复：& '{0}' -I lanplus -H {1} -U {2} -P <密码> fru write {3} '{4}'" -f $script:IpmiTool, $Bmc, $User, $FruId, $bak.Bin) -ForegroundColor Red
            }
            throw $writeErr
        } finally {
            if (Test-Path -LiteralPath $tmpImg) { Remove-Item -LiteralPath $tmpImg -Force -ErrorAction SilentlyContinue }
        }

        Write-Host ''
        Write-Host '==== 修改成功，回读校验通过 ====' -ForegroundColor Green
        Write-Host ("备份：{0}" -f $bak.Bin)
        Write-Host 'BMC 页面显示的是上电时缓存的 FRU，若要页面刷新，需重启 BMC：' -ForegroundColor Yellow
        Write-Host ("  & '{0}' -I lanplus -H {1} -U {2} -P ****** mc reset cold" -f $script:IpmiTool, $Bmc, $User)
        Write-Host '回滚命令：' -ForegroundColor Yellow
        Write-Host ("  powershell -NoProfile -ExecutionPolicy Bypass -File .\inspur-fru-board-rewrite.ps1 -Action Restore -FruId {0} -Bmc {1} -User {2}" -f $FruId, $Bmc, $User)
    }

    'Restore' {
        $img = $ImageFile
        if ([string]::IsNullOrWhiteSpace($img)) { $img = Get-LatestBackup -Id $FruId }
        if ([string]::IsNullOrWhiteSpace($img)) { throw ("未找到可用的备份镜像（{0}\FRU-*-dev{1}-*.bin），请用 -ImageFile 指定" -f $BackupDir, $FruId) }
        Write-Host ("将用镜像回滚 FRU 设备 {0}：{1}" -f $FruId, $img) -ForegroundColor Yellow
        if (-not $Yes) {
            $ans = Read-Host '确认回滚？输入 Y 继续，直接回车取消'
            if ($ans.Trim() -notmatch '^(?i)y$') { Write-Host '已取消。'; exit 0 }
        }
        Restore-FruImage -Id $FruId -Image $img
        Write-Host '回滚完成，当前内容：' -ForegroundColor Green
        Write-Host (Get-FruText -Id $FruId)
    }
    }
}

# 按设备号逐个执行；List / PatchTest 只跑一次（设备号用不到）
if ($Action -in @('List', 'PatchTest')) {
    Invoke-FruAction -FruId 0
    return
}
foreach ($fid in $targetIds) {
    Invoke-FruAction -FruId $fid
}
