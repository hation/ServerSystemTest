# tests/test-fru-identity.ps1
# Task 6：SN 身份注册表库（scripts/H3C-Fru-Identity.ps1）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-identity.ps1
#
# 覆盖 14 组：
#   1. 空目录 Read → schemaVersion=1、devices/backups 为空；主文件不存在不报错、不创建文件/目录
#   2. Register-FruIdentityDevice 同 SN 两次 → 同一 identityId；serials 只有 1 条
#   3. 新 SN → 新 identityId；落盘文件存在且带 BOM；第二次保存后有 .bak；JSON 可解析
#   4. 主文件损坏 → 从 .bak 恢复、$script:FruIdentityWarning 非空；主/备都坏 → 空结构 + 告警
#   5. Register-FruIdentityBackup 同文件两次 → backups 只有 1 条（只存文件名）
#   6. Add-FruIdentitySerial：旧 SN 追加进 serials（linkedFrom/linkedAt），原 SN 记录保留；幂等
#   7. 旧 SN 已属另一 identityId → ok=false、reason 含「冲突」、注册表文本不变
#   8. 设备名明显不符（RISERA vs PSU1）未 -Force → ok=false；-Force → ok=true
#   9. Get-FruUnclaimedBackups：识别两种命名、排除 NOSN/IP/已认领 SN、分组统计
#  10. Get-FruIdentityFilePath → <dir>\fru-identity.json
#  11. Get-FruBackupMeta：.meta.json / <bin>.json / <bin 换 .json> / *-backup.json 内嵌；无元数据 → $null
#  12. Get-FruIdentityForDevice：按 SN 命中 + deviceId+deviceName 兜底 + 无命中 → $null
#  13. -Action Link 脚本入口：子进程 -Json 成功 exit 0 且 stdout 可解析；冲突/目录缺失 exit 1
#  14. 关联后备份文件名与长度不变、movedFiles 为空；sidecar identityId 指向本设备

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:identityScript = Join-Path $script:rootDir 'scripts\H3C-Fru-Identity.ps1'
$script:cleanupDirs = New-Object System.Collections.Generic.List[string]

# 新建临时目录（登记到清理列表；不触碰真实备份目录）
function New-TempDir {
    $d = Join-Path $env:TEMP ('fru-identity-test-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    [void]$script:cleanupDirs.Add($d)
    return $d
}

# 新建文件（-Bytes 写二进制，否则按 UTF-8 带 BOM 写文本）；可选 LastWriteTime
function New-TestFile {
    param(
        [string]$Dir,
        [string]$Name,
        [byte[]]$Bytes = $null,
        [string]$Text = $null,
        [datetime]$Time = [datetime]::MinValue
    )
    $p = Join-Path $Dir $Name
    if ($null -ne $Bytes) { [IO.File]::WriteAllBytes($p, $Bytes) }
    else { [IO.File]::WriteAllText($p, [string]$Text, (New-Object System.Text.UTF8Encoding($true))) }
    if ($Time -ne [datetime]::MinValue) { (Get-Item -LiteralPath $p).LastWriteTime = $Time }
    return $p
}

# 目录内 *.bin 的「文件名|长度」签名（关联动作不得改动备份镜像）
function Get-BinSignature {
    param([string]$Dir)
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-ChildItem -LiteralPath $Dir -File -Filter '*.bin' | Sort-Object Name)) {
        [void]$list.Add(('{0}|{1}' -f $f.Name, $f.Length))
    }
    return $list.ToArray()
}

# 直接读注册表落盘文件（用于验证磁盘内容）
function Read-RegistryJson {
    param([string]$Dir)
    $p = Join-Path $Dir 'fru-identity.json'
    Assert-Equal (Test-Path -LiteralPath $p -PathType Leaf) $true -Msg ('应生成 fru-identity.json（目录：{0}）' -f $Dir)
    $raw = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)
    return ($raw | ConvertFrom-Json)
}

# 按 identityId 取设备条目（取不到返回 $null）
function Get-DeviceEntry {
    param($Registry, [string]$Id)
    foreach ($d in @($Registry.devices)) {
        if ($null -eq $d) { continue }
        if ([string]$d.identityId -eq $Id) { return $d }
    }
    return $null
}

# 按 value 取 serial 条目（取不到返回 $null）
function Get-SerialEntry {
    param($Device, [string]$Value)
    if ($null -eq $Device) { return $null }
    foreach ($s in @($Device.serials)) {
        if ($null -eq $s) { continue }
        if ([string]$s.value -eq $Value) { return $s }
    }
    return $null
}

# 读子进程输出文件：优先严格 UTF-8，异常时回退系统默认编码（与 tests/run-all.ps1 同策略）
function Read-TestTextFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($null -eq $bytes -or $bytes.Length -eq 0) { return '' }
    try { return (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes) }
    catch { return [Text.Encoding]::Default.GetString($bytes) }
}

# 子进程调用身份库脚本（stdout/stderr 重定向到文件后按 UTF-8 解码，避免控制台代码页干扰）
function Invoke-IdentityCli {
    param([string[]]$ArgList)
    $outFile = Join-Path $env:TEMP ('fru-identity-cli-' + [guid]::NewGuid().ToString('N') + '.out')
    $errFile = $outFile + '.err'
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:identityScript) + @($ArgList)
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $psArgs -PassThru -NoNewWindow `
        -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $p.EnableRaisingEvents = $true
    $p.WaitForExit()
    $code = $p.ExitCode
    $stdout = Read-TestTextFile -Path $outFile
    $stderr = Read-TestTextFile -Path $errFile
    Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $errFile -Force -ErrorAction SilentlyContinue
    return [pscustomobject]@{ ExitCode = $code; StdOut = $stdout; StdErr = $stderr }
}

# 从子进程 stdout 中截取 JSON 并解析
function ConvertFrom-CliJson {
    param([string]$Text)
    $start = $Text.IndexOf('{')
    $end = $Text.LastIndexOf('}')
    Assert-Equal ($start -ge 0 -and $end -gt $start) $true -Msg ('子进程 stdout 应包含 JSON：{0}' -f $Text)
    $json = $Text.Substring($start, $end - $start + 1)
    $obj = $null
    try { $obj = $json | ConvertFrom-Json } catch { $obj = $null }
    Assert-Equal ($null -ne $obj) $true -Msg ('子进程 stdout 的 JSON 应可解析：{0}' -f $json)
    return $obj
}

try {
    # ---- dot-source 身份库：应零输出、零文件写入 ----
    $probeDir = New-TempDir
    Assert-Equal (Test-Path -LiteralPath $script:identityScript -PathType Leaf) $true -Msg '身份库脚本应存在'
    . $script:identityScript
    Assert-Equal (@(Get-ChildItem -LiteralPath $probeDir -Force).Count) 0 -Msg 'dot-source 不应产生任何文件'
    Assert-Equal ([bool](Get-Command -Name Read-FruIdentityFile -ErrorAction SilentlyContinue)) $true -Msg 'dot-source 后应定义 Read-FruIdentityFile'
    Assert-Equal ([bool](Get-Command -Name Add-FruIdentitySerial -ErrorAction SilentlyContinue)) $true -Msg 'dot-source 后应定义 Add-FruIdentitySerial'

    # ---- 1. 空目录读取 ----
    Write-Output '--- 1. 空目录读取 ---'
    $dir1 = New-TempDir
    $empty = Read-FruIdentityFile -BackupDir $dir1
    Assert-Equal ([int]$empty.schemaVersion) 1 -Msg 'schemaVersion 应为 1'
    Assert-Equal (@($empty.devices).Count) 0 -Msg 'devices 应为空数组'
    Assert-Equal (@($empty.backups).Count) 0 -Msg 'backups 应为空数组'
    Assert-Equal ([string]$script:FruIdentityWarning) '' -Msg '文件不存在时不应告警'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $dir1 'fru-identity.json')) $false -Msg '读取不应创建注册表文件'
    $missingDir = Join-Path $dir1 'not-exists'
    $empty2 = Read-FruIdentityFile -BackupDir $missingDir
    Assert-Equal (@($empty2.devices).Count) 0 -Msg '目录不存在时也返回空结构'
    Assert-Equal (Test-Path -LiteralPath $missingDir) $false -Msg '读取不应创建目录'

    # ---- 2. 同 SN 复用身份 ----
    Write-Output '--- 2. 同 SN 复用身份 ---'
    $dir2 = New-TempDir
    $idA = Register-FruIdentityDevice -BackupDir $dir2 -Serial 'RIR401GN0534A01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $parsed2 = Read-RegistryJson -Dir $dir2
    Assert-Equal ($parsed2.devices -is [System.Array]) $true -Msg '单设备时 devices 仍应为 JSON 数组'
    $idB = Register-FruIdentityDevice -BackupDir $dir2 -Serial 'RIR401GN0534A01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$idA)) $false -Msg 'identityId 不应为空'
    Assert-Equal ($idA -eq $idB) $true -Msg '同 SN 应复用同一 identityId'
    $reg2 = Read-RegistryJson -Dir $dir2
    Assert-Equal (@($reg2.devices).Count) 1 -Msg '只应有一个设备条目'
    Assert-Equal (@($reg2.devices[0].serials).Count) 1 -Msg 'serials 只应有 1 条'
    Assert-Equal ([bool]$reg2.devices[0].legacy) $false -Msg '新登记设备 legacy 应为 false'
    Assert-Equal ([string]$reg2.devices[0].currentSerial) 'RIR401GN0534A01'
    Assert-Equal ([int]$reg2.devices[0].deviceId) 9
    Assert-Equal ([string]$reg2.devices[0].deviceName) 'RISERA'
    Assert-Equal ([string]$reg2.devices[0].lastHost) '192.168.1.2'
    $threw = $false
    try { $null = Register-FruIdentityDevice -BackupDir $dir2 -Serial '   ' -DeviceId 0 -DeviceName 'X' } catch { $threw = $true }
    Assert-Equal $threw $true -Msg '空白 SN 应 throw（拒绝写入无 SN 的身份）'

    # ---- 3. 新 SN 新身份、落盘与 .bak ----
    Write-Output '--- 3. 新 SN 新身份、落盘与 .bak ---'
    $idC = Register-FruIdentityDevice -BackupDir $dir2 -Serial 'SN-SECOND' -DeviceId 0 -DeviceName 'Builtin FRU Device'
    Assert-Equal ($idC -ne $idA) $true -Msg '新 SN 应生成新 identityId'
    $path2 = Join-Path $dir2 'fru-identity.json'
    Assert-Equal (Test-Path -LiteralPath $path2 -PathType Leaf) $true -Msg '应写入 fru-identity.json'
    Assert-Equal (Test-Path -LiteralPath ($path2 + '.bak') -PathType Leaf) $true -Msg '第二次保存后应保留 .bak'
    $bytes2 = [IO.File]::ReadAllBytes($path2)
    Assert-Equal (@($bytes2[0], $bytes2[1], $bytes2[2]) -join ',') '239,187,191' -Msg '注册表应为 UTF-8 带 BOM'
    $reg3 = Read-RegistryJson -Dir $dir2
    Assert-Equal (@($reg3.devices).Count) 2
    Assert-Equal (@($reg3.backups).Count) 0 -Msg '未登记备份时 backups 应为空数组'

    # ---- 4. 注册表损坏从 .bak 恢复 ----
    Write-Output '--- 4. 注册表损坏从 .bak 恢复 ---'
    $dir3 = New-TempDir
    $null = Register-FruIdentityDevice -BackupDir $dir3 -Serial 'SN-ALPHA' -DeviceId 9 -DeviceName 'RISERA'
    $null = Register-FruIdentityDevice -BackupDir $dir3 -Serial 'SN-BETA' -DeviceId 0 -DeviceName 'Builtin FRU Device'
    $path3 = Join-Path $dir3 'fru-identity.json'
    [IO.File]::WriteAllText($path3, '{ "schemaVersion": 1, "devices": [ 坏掉的 JSON', (New-Object System.Text.UTF8Encoding($true)))
    $recovered = Read-FruIdentityFile -BackupDir $dir3
    Assert-Equal (@($recovered.devices).Count) 1 -Msg '.bak 里应保留首次保存的 1 个设备'
    Assert-Equal ([string]$recovered.devices[0].currentSerial) 'SN-ALPHA'
    Assert-Equal ([string]$script:FruIdentityWarning -like '*损坏*') $true -Msg '主文件损坏应给出告警'
    [IO.File]::WriteAllText(($path3 + '.bak'), 'not json', (New-Object System.Text.UTF8Encoding($true)))
    $dead = Read-FruIdentityFile -BackupDir $dir3
    Assert-Equal (@($dead.devices).Count) 0 -Msg '主/备都坏时应返回空结构'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$script:FruIdentityWarning)) $false -Msg '主/备都坏时应给出告警'

    # ---- 5. 备份登记按文件名去重 ----
    Write-Output '--- 5. 备份登记按文件名去重 ---'
    $dir4 = New-TempDir
    $idD = Register-FruIdentityDevice -BackupDir $dir4 -Serial 'SN-DEV' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $bkName = 'FRU-SN-DEV-dev9-RISERA-20261214120000.bin'
    $ident4 = Read-FruIdentityFile -BackupDir $dir4
    Register-FruIdentityBackup -BackupDir $dir4 -Identity $ident4 -File (Join-Path $dir4 $bkName) -IdentityId $idD -Serial 'SN-DEV' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $ident4b = Read-FruIdentityFile -BackupDir $dir4
    Register-FruIdentityBackup -BackupDir $dir4 -Identity $ident4b -File $bkName -IdentityId $idD -Serial 'SN-DEV' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $reg4 = Read-RegistryJson -Dir $dir4
    Assert-Equal (@($reg4.backups).Count) 1 -Msg '同一文件重复登记应只有 1 条'
    Assert-Equal ([string]$reg4.backups[0].file) $bkName -Msg 'backups.file 只存文件名'
    Assert-Equal ([string]$reg4.backups[0].serialAtBackup) 'SN-DEV'
    Assert-Equal ([string]$reg4.backups[0].identityId) $idD
    Assert-Equal ([string]$reg4.backups[0].deviceName) 'RISERA'
    Assert-Equal ([int]$reg4.backups[0].deviceId) 9
    Assert-Equal ([string]$reg4.backups[0].host) '192.168.1.2'
    Assert-Equal ([string]$reg4.backups[0].time -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$') $true -Msg '备份登记时间格式应为 yyyy-MM-ddTHH:mm:ss'

    # ---- 6. 关联旧 SN（成功 + 幂等）----
    Write-Output '--- 6. 关联旧 SN（成功 + 幂等）---'
    $dir5 = New-TempDir
    $idE = Register-FruIdentityDevice -BackupDir $dir5 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $ident5 = Read-FruIdentityFile -BackupDir $dir5
    Register-FruIdentityBackup -BackupDir $dir5 -Identity $ident5 -File 'FRU-RIR401GN0534A01-dev9-RISERA-20261214120000.bin' -IdentityId '' -Serial 'RIR401GN0534A01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $link1 = Add-FruIdentitySerial -BackupDir $dir5 -IdentityId $idE -OldSerial 'RIR401GN0534A01'
    Assert-Equal ([bool]$link1.ok) $true -Msg ('关联应成功，实际原因：{0}' -f $link1.reason)
    Assert-Equal (@($link1.movedFiles).Count) 0 -Msg 'movedFiles 应为空（不移动/改名文件）'
    $reg5 = Read-RegistryJson -Dir $dir5
    $dev5 = Get-DeviceEntry -Registry $reg5 -Id $idE
    Assert-Equal (@($dev5.serials).Count) 2 -Msg 'serials 应为 2 条'
    $orig5 = Get-SerialEntry -Device $dev5 -Value 'N/A'
    Assert-Equal ($null -ne $orig5) $true -Msg '原 SN 记录应保留'
    Assert-Equal ([string]$orig5.linkedFrom) '' -Msg '原 SN 不应有 linkedFrom'
    $old5 = Get-SerialEntry -Device $dev5 -Value 'RIR401GN0534A01'
    Assert-Equal ($null -ne $old5) $true -Msg '旧 SN 应加入 serials'
    Assert-Equal ([string]$old5.linkedFrom) 'N/A' -Msg 'linkedFrom 应为关联时的 currentSerial'
    Assert-Equal ([string]$old5.linkedAt -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$') $true -Msg 'linkedAt 格式应为 yyyy-MM-ddTHH:mm:ss'
    $bk5 = @($reg5.backups)[0]
    Assert-Equal ([string]$bk5.identityId) $idE -Msg '旧 SN 名下备份的 identityId 应指向本设备'
    $link1b = Add-FruIdentitySerial -BackupDir $dir5 -IdentityId $idE -OldSerial 'RIR401GN0534A01'
    Assert-Equal ([bool]$link1b.ok) $true
    Assert-Equal ([string]$link1b.reason) '已关联' -Msg '重复关联应幂等'
    $reg5b = Read-RegistryJson -Dir $dir5
    Assert-Equal (@((Get-DeviceEntry -Registry $reg5b -Id $idE).serials).Count) 2 -Msg '重复关联不应重复追加'

    # ---- 7. 冲突：旧 SN 已属另一身份 ----
    Write-Output '--- 7. 冲突：旧 SN 已属另一身份 ---'
    $dir6 = New-TempDir
    $idF1 = Register-FruIdentityDevice -BackupDir $dir6 -Serial 'SN-ONE' -DeviceId 9 -DeviceName 'RISERA'
    $idF2 = Register-FruIdentityDevice -BackupDir $dir6 -Serial 'SN-TWO' -DeviceId 0 -DeviceName 'Builtin FRU Device'
    $path6 = Join-Path $dir6 'fru-identity.json'
    $before6 = [IO.File]::ReadAllText($path6, [Text.Encoding]::UTF8)
    $conflict = Add-FruIdentitySerial -BackupDir $dir6 -IdentityId $idF2 -OldSerial 'SN-ONE'
    Assert-Equal ([bool]$conflict.ok) $false -Msg '冲突时 ok 应为 false'
    Assert-Equal ([string]$conflict.reason -like '*冲突*') $true -Msg ('reason 应含「冲突」，实际：{0}' -f $conflict.reason)
    Assert-Equal ([string]$conflict.conflictIdentityId) $idF1 -Msg '冲突应回报对方 identityId'
    Assert-Equal (@($conflict.movedFiles).Count) 0
    $after6 = [IO.File]::ReadAllText($path6, [Text.Encoding]::UTF8)
    Assert-Equal ($after6 -ceq $before6) $true -Msg '冲突时注册表不应落盘修改'
    $noTarget = Add-FruIdentitySerial -BackupDir $dir6 -IdentityId 'no-such-id' -OldSerial 'SN-ONE'
    Assert-Equal ([bool]$noTarget.ok) $false
    Assert-Equal ([string]$noTarget.reason -like '*未找到*') $true -Msg ('身份不存在时 reason 应含「未找到」，实际：{0}' -f $noTarget.reason)

    # ---- 8. 设备名明显不符需 -Force ----
    Write-Output '--- 8. 设备名明显不符需 -Force ---'
    $dir7 = New-TempDir
    $idG = Register-FruIdentityDevice -BackupDir $dir7 -Serial 'SN-PSU' -DeviceId 15 -DeviceName 'PSU1' -Host '192.168.1.2'
    $ident7 = Read-FruIdentityFile -BackupDir $dir7
    Register-FruIdentityBackup -BackupDir $dir7 -Identity $ident7 -File 'FRU-SN-RISERA-dev9-RISERA-20261214120000.bin' -IdentityId '' -Serial 'SN-RISERA' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $denied = Add-FruIdentitySerial -BackupDir $dir7 -IdentityId $idG -OldSerial 'SN-RISERA'
    Assert-Equal ([bool]$denied.ok) $false -Msg '设备名不一致时默认禁止关联'
    Assert-Equal ([string]$denied.reason -like '*不一致*') $true -Msg ('reason 应含「不一致」，实际：{0}' -f $denied.reason)
    $forced = Add-FruIdentitySerial -BackupDir $dir7 -IdentityId $idG -OldSerial 'SN-RISERA' -Force
    Assert-Equal ([bool]$forced.ok) $true -Msg ('-Force 应允许关联，实际原因：{0}' -f $forced.reason)
    $reg7 = Read-RegistryJson -Dir $dir7
    Assert-Equal (@((Get-DeviceEntry -Registry $reg7 -Id $idG).serials).Count) 2

    # ---- 9. 未认领备份扫描 ----
    Write-Output '--- 9. 未认领备份扫描 ---'
    $dir8 = New-TempDir
    $null = Register-FruIdentityDevice -BackupDir $dir8 -Serial 'SN-KNOWN' -DeviceId 9 -DeviceName 'RISERA'
    $null = New-TestFile -Dir $dir8 -Name 'FRU-SN-NEW1-dev9-RISERA-20261214120000.bin' -Bytes ([byte[]](1..8)) -Time ([datetime]'2026-12-14 12:00:00')
    $null = New-TestFile -Dir $dir8 -Name 'FRU-SN-NEW1-dev9-RISERA-20261214130000.bin' -Bytes ([byte[]](1..8)) -Time ([datetime]'2026-12-14 13:00:00')
    $null = New-TestFile -Dir $dir8 -Name 'FRU-SN-NEW2-20261214110000.bin' -Bytes ([byte[]](1..8)) -Time ([datetime]'2026-12-14 11:00:00')
    $null = New-TestFile -Dir $dir8 -Name 'FRU-NOSN-dev9-RISERA-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $dir8 -Name 'FRU-192.168.1.2-dev9-RISERA-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $dir8 -Name 'FRU-SN-KNOWN-dev9-RISERA-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $dir8 -Name 'not-a-fru.bin' -Bytes ([byte[]](1..8))
    $groups = @(Get-FruUnclaimedBackups -BackupDir $dir8)
    Assert-Equal $groups.Count 2 -Msg '应只识别 2 个未认领 SN（排除 NOSN/IP/已认领/无时间戳）'
    $g1 = $null
    $g2 = $null
    foreach ($g in $groups) {
        if ([string]$g.serial -eq 'SN-NEW1') { $g1 = $g }
        if ([string]$g.serial -eq 'SN-NEW2') { $g2 = $g }
    }
    Assert-Equal ($null -ne $g1) $true -Msg '应识别 FRU-<SN>-dev<id>-<name>-<ts>.bin'
    Assert-Equal ([int]$g1.count) 2
    $ids1 = @($g1.deviceIds)
    Assert-Equal $ids1.Count 1
    Assert-Equal ([int]$ids1[0]) 9
    Assert-Equal (@($g1.files).Count) 2
    Assert-Equal ([string]$g1.lastTime) '2026-12-14T13:00:00' -Msg 'lastTime 应取组内最新修改时间'
    Assert-Equal ($null -ne $g2) $true -Msg '应识别 FRU-<SN>-<ts>.bin（旧命名）'
    Assert-Equal ([int]$g2.count) 1
    Assert-Equal (@($g2.deviceIds).Count) 0 -Msg '旧命名无设备号，deviceIds 应为空'
    Assert-Equal ([string]$g2.lastTime) '2026-12-14T11:00:00'
    Assert-Equal ([string]@($g2.files)[0]) 'FRU-SN-NEW2-20261214110000.bin'
    $groupsEmpty = @(Get-FruUnclaimedBackups -BackupDir (New-TempDir))
    Assert-Equal $groupsEmpty.Count 0 -Msg '无备份时应返回空集合'

    # ---- 10. 注册表路径 ----
    Write-Output '--- 10. 注册表路径 ---'
    $dir9 = New-TempDir
    $expectPath = [IO.Path]::GetFullPath((Join-Path $dir9 'fru-identity.json'))
    Assert-Equal ([string](Get-FruIdentityFilePath -BackupDir $dir9)) $expectPath -Msg '应为 <dir>\fru-identity.json'

    # ---- 11. 备份元数据读取 ----
    Write-Output '--- 11. 备份元数据读取 ---'
    $dir10 = New-TempDir
    $binA = New-TestFile -Dir $dir10 -Name 'FRU-a.bin' -Bytes ([byte[]](1..4))
    $null = New-TestFile -Dir $dir10 -Name 'FRU-a.bin.json' -Text (@{ identityId = 'ID-A'; serialAtBackup = 'SN-A'; deviceId = 9; deviceName = 'RISERA'; host = '192.168.1.2' } | ConvertTo-Json -Compress)
    $metaA = Get-FruBackupMeta -Path $binA
    Assert-Equal ([string]$metaA.identityId) 'ID-A'
    Assert-Equal ([string]$metaA.serialAtBackup) 'SN-A'
    Assert-Equal ([int]$metaA.deviceId) 9
    Assert-Equal ([string]$metaA.deviceName) 'RISERA'
    Assert-Equal ([string]$metaA.host) '192.168.1.2'
    $binB = New-TestFile -Dir $dir10 -Name 'FRU-b.bin' -Bytes ([byte[]](1..4))
    $null = New-TestFile -Dir $dir10 -Name 'FRU-b.bin.json' -Text (@{ identityId = 'ID-B-SIDECAR' } | ConvertTo-Json -Compress)
    $null = New-TestFile -Dir $dir10 -Name 'FRU-b.bin.meta.json' -Text (@{ identityId = 'ID-B-META'; serialAtBackup = 'SN-B'; deviceId = 15; deviceName = 'PSU1'; host = '10.0.0.10' } | ConvertTo-Json -Compress)
    $metaB = Get-FruBackupMeta -Path $binB
    Assert-Equal ([string]$metaB.identityId) 'ID-B-META' -Msg '.meta.json 应优先于 <bin>.json'
    $binC = New-TestFile -Dir $dir10 -Name 'FRU-c.bin' -Bytes ([byte[]](1..4))
    $null = New-TestFile -Dir $dir10 -Name 'FRU-c.json' -Text (@{ identityId = 'ID-C'; serialAtBackup = 'SN-C'; deviceId = 0; deviceName = 'Builtin FRU Device'; host = '10.0.0.10' } | ConvertTo-Json -Compress)
    $metaC = Get-FruBackupMeta -Path $binC
    Assert-Equal ([string]$metaC.identityId) 'ID-C' -Msg '应兼容 FRU-x.bin → FRU-x.json'
    $binE = New-TestFile -Dir $dir10 -Name 'FRU-e.bin' -Bytes ([byte[]](1..4))
    $null = New-TestFile -Dir $dir10 -Name 'FRU-e.bin.json' -Text (@{ identityId = 'ID-E' } | ConvertTo-Json -Compress)
    $metaE = Get-FruBackupMeta -Path $binE
    Assert-Equal ([int]$metaE.deviceId) -1 -Msg '缺 deviceId 时补 -1'
    Assert-Equal ([string]$metaE.deviceName) ''
    Assert-Equal ([string]$metaE.host) ''
    $fieldBackup = New-TestFile -Dir $dir10 -Name 'SN-D-dev9-RISERA-20261214120000-backup.json' -Text (@{ sn = 'SN-D'; identityId = 'ID-D'; deviceId = 9; deviceName = 'RISERA'; host = '192.168.1.2' } | ConvertTo-Json -Compress)
    $metaD = Get-FruBackupMeta -Path $fieldBackup
    Assert-Equal ([string]$metaD.identityId) 'ID-D'
    Assert-Equal ([string]$metaD.serialAtBackup) 'SN-D' -Msg '*-backup.json 的 sn 应降级为 serialAtBackup'
    Assert-Equal ([int]$metaD.deviceId) 9
    $binNone = New-TestFile -Dir $dir10 -Name 'FRU-none.bin' -Bytes ([byte[]](1..4))
    Assert-Equal (Get-FruBackupMeta -Path $binNone) $null -Msg '无元数据应返回 $null'
    $binBad = New-TestFile -Dir $dir10 -Name 'FRU-bad.bin' -Bytes ([byte[]](1..4))
    $null = New-TestFile -Dir $dir10 -Name 'FRU-bad.bin.json' -Text '{ broken json'
    Assert-Equal (Get-FruBackupMeta -Path $binBad) $null -Msg '元数据损坏应返回 $null（不 throw）'

    # ---- 12. 按设备解析身份（含兜底）----
    Write-Output '--- 12. 按设备解析身份（含兜底）---'
    $dir11 = New-TempDir
    $idH = Register-FruIdentityDevice -BackupDir $dir11 -Serial 'SN-DEV' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-DEV' -DeviceId 9 -DeviceName 'RISERA')) $idH -Msg '应按 SN 命中'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-UNKNOWN' -DeviceId 9 -DeviceName 'RISERA')) $idH -Msg '应按 deviceId+deviceName 兜底'
    Assert-Equal (Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-UNKNOWN' -DeviceId 15 -DeviceName 'PSU1') $null -Msg '无命中应返回 $null'
    Assert-Equal (Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-UNKNOWN' -DeviceId -1 -DeviceName 'RISERA') $null -Msg '设备号 -1 时不走兜底'

    # ---- 13. -Action Link 子进程入口 ----
    Write-Output '--- 13. -Action Link 子进程入口 ---'
    $dir12 = New-TempDir
    $idI = Register-FruIdentityDevice -BackupDir $dir12 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $ident12 = Read-FruIdentityFile -BackupDir $dir12
    Register-FruIdentityBackup -BackupDir $dir12 -Identity $ident12 -File 'FRU-RIR401GN0534A01-dev9-RISERA-20261214120000.bin' -IdentityId '' -Serial 'RIR401GN0534A01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $cli1 = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', $dir12, '-IdentityId', $idI, '-OldSerial', 'RIR401GN0534A01', '-Yes', '-Json')
    Assert-Equal ([int]$cli1.ExitCode) 0 -Msg ('成功关联应 exit 0，stderr：{0}' -f $cli1.StdErr)
    $json1 = ConvertFrom-CliJson -Text $cli1.StdOut
    Assert-Equal ([bool]$json1.ok) $true
    Assert-Equal ([string]$json1.action) 'Link'
    Assert-Equal ([string]$json1.identityId) $idI
    Assert-Equal ([string]$json1.oldSerial) 'RIR401GN0534A01'
    Assert-Equal ([int]$json1.linkedBackups) 1
    $dir13 = New-TempDir
    $idJ1 = Register-FruIdentityDevice -BackupDir $dir13 -Serial 'SN-OWNER' -DeviceId 9 -DeviceName 'RISERA'
    $idJ2 = Register-FruIdentityDevice -BackupDir $dir13 -Serial 'SN-OTHER' -DeviceId 0 -DeviceName 'Builtin FRU Device'
    $cli2 = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', $dir13, '-IdentityId', $idJ2, '-OldSerial', 'SN-OWNER', '-Yes', '-Json')
    Assert-Equal ([int]$cli2.ExitCode) 1 -Msg '冲突应 exit 1'
    $json2 = ConvertFrom-CliJson -Text $cli2.StdOut
    Assert-Equal ([bool]$json2.ok) $false
    Assert-Equal ([string]$json2.conflictIdentityId) $idJ1
    $cli3 = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', (Join-Path $dir13 'nope'), '-IdentityId', $idJ1, '-OldSerial', 'X', '-Yes')
    Assert-Equal ([int]$cli3.ExitCode) 1 -Msg '备份目录不存在应 exit 1'

    # ---- 14. 关联不改动备份文件 ----
    Write-Output '--- 14. 关联不改动备份文件 ---'
    $dir14 = New-TempDir
    $idK = Register-FruIdentityDevice -BackupDir $dir14 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $binName = 'FRU-SN-OLD-dev9-RISERA-20261214120000.bin'
    $binK = New-TestFile -Dir $dir14 -Name $binName -Bytes ([byte[]](1..64))
    $null = New-TestFile -Dir $dir14 -Name ($binName + '.json') -Text (@{ identityId = ''; serialAtBackup = 'SN-OLD'; deviceId = 9; deviceName = 'RISERA'; host = '192.168.1.2' } | ConvertTo-Json -Compress)
    $identK = Read-FruIdentityFile -BackupDir $dir14
    Register-FruIdentityBackup -BackupDir $dir14 -Identity $identK -File $binName -IdentityId '' -Serial 'SN-OLD' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $before14 = Get-BinSignature -Dir $dir14
    $res14 = Add-FruIdentitySerial -BackupDir $dir14 -IdentityId $idK -OldSerial 'SN-OLD'
    Assert-Equal ([bool]$res14.ok) $true -Msg ('关联应成功，实际原因：{0}' -f $res14.reason)
    Assert-Equal (@($res14.movedFiles).Count) 0
    $after14 = Get-BinSignature -Dir $dir14
    Assert-Equal $after14 $before14 -Msg '备份文件名与长度不应变化（不移动/不改名）'
    $meta14 = Get-FruBackupMeta -Path $binK
    Assert-Equal ([string]$meta14.identityId) $idK -Msg 'sidecar 的 identityId 应更新为本设备'
}
catch {
    Write-Output ('FAIL：{0}' -f $_.Exception.Message)
    Write-Output $_.ScriptStackTrace
    exit 1
}
finally {
    foreach ($d in $script:cleanupDirs) {
        Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Output 'ALL TESTS PASSED: test-fru-identity.ps1'
exit 0
