# tests/test-fru-identity.ps1
# Task 6：SN 身份注册表库（scripts/H3C-Fru-Identity.ps1）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-identity.ps1
#
# 覆盖 36 组：
#   1. 空目录 Read → schemaVersion=1、devices/backups 为空；主文件不存在不报错、不创建文件/目录
#   2. Register-FruIdentityDevice 同 SN 两次 → 同一 identityId；serials 只有 1 条
#   3. 新 SN → 新 identityId；落盘文件存在且带 BOM；第二次保存后有 .bak；JSON 可解析
#   4. 主文件损坏 → 从 .bak 恢复并重建主文件、损坏文件另存 .corrupt-*；主/备都坏 → 空结构 + 告警
#   5. Register-FruIdentityBackup 同文件两次 → backups 只有 1 条（只存文件名）
#   6. Add-FruIdentitySerial：旧 SN 追加进 serials（linkedFrom/linkedAt）；幂等；占位旧 SN 拒绝
#   7. 旧 SN 已属另一 identityId → ok=false、reason 含「冲突」、注册表文本不变
#   8. 设备名明显不符（RISERA vs PSU1）未 -Force → ok=false；-Force → ok=true
#   9. Get-FruUnclaimedBackups：识别两种命名、排除 NOSN/IP/已认领 SN、分组统计
#  10. Get-FruIdentityFilePath → <dir>\fru-identity.json
#  11. Get-FruBackupMeta：.meta.json / <bin>.json / <bin 换 .json> / *-backup.json 内嵌；损坏来源跳过
#  12. Get-FruIdentityForDevice：按 SN 命中 + deviceId+deviceName 兜底 + 无命中 → $null
#  13. -Action Link 脚本入口：成功/冲突/未确认取消/目录缺失；-Json、-OutDir、-Force 不绕过冲突
#  14. 关联后备份文件名+长度+sha256 不变、movedFiles 为空；<bin>.json sidecar 改指
#  15. 占位 SN（N/A / NOSN / IPv4）不作身份键：不进 serials、按槽位区分身份、无效槽位 throw
#  16. 注册表从备份恢复后 Add-FruIdentitySerial 拒绝新增写入（不固化残缺数据）、但重复关联已入链 SN 仍
#      返回 ok=true（告警门在幂等分支之后）；Register/Register-FruIdentityBackup 仅告警仍落盘
#  17. sidecar 的 <bin>.meta.json 与 *-backup.json 内嵌元数据在关联后改指
#  18. 写操作 -BackupDir 空白 throw、-File 空白 throw；字段无变化时不轮换 .bak
#  19. canonical 库加载后不残留 $identity* 变量，且调用方同名参数（-Action）被还原
#  20. Ruling-16/17：槽位兜底命中时新 SN 入链（无 linkedFrom、幂等）；同一 SN 跨设备 → throw 且注册表不变；
#      命中身份槽位无效（legacy）→ 正常复用
#  21. Ruling-18：槽位兜底叠 host 兼容判定 —— 同目录两台机器的同号槽位各自一条身份、同 host 仍复用、
#      lastHost 为空可复用并补写、两边都不带 host 视为同机、占位 SN 同样按 host 区分
#  22. Ruling-20：Get-FruIdentityForDevice 的槽位兜底也按 host 判定 —— 按 host 解析到各自身份、不带 host 且
#      lastHost 非空 → $null、lastHost 为空仍兼容旧调用、真实 SN 命中不受 host 影响、多候选优先完全相同
#  23. Ruling-21/22：同槽位候选选择在 Register 与 Get 间统一（多候选都取「lastHost 完全相同」那条，不带 host
#      都落到 lastHost 为空那条）；因主机不兼容新建身份时输出 Verbose 且不产生 Warning
#  24. 存量备份迁移（Task 7）：dry-run 零写盘；-Apply 写 sidecar/注册表/报告且不改名不删文件、镜像不变；幂等
#  25. 真实目录形态：FRU-<host>-dev<id>-<ts>.bin 的 SN/零件号取自同名 .txt；.patched 产物不参与迁移
#  26. 无信息 .bin → 未归属（带原因、不写 sidecar）
#  27. 旧命名 FRU-<SN>-<ts>.bin → 设备 0（Builtin FRU Device、legacy=true）
#  28. 跨目录同 SN → 冲突（dry-run 也检测），冲突文件不登记
#  29. -Action Migrate 子进程：-Json 契约、-OutDir 写 result.json、目录缺失/未指定目录 exit 1 + 中文 stderr
#  30. 迁移按 SN 复用现有身份（槽位不同也不 throw，备份跟随身份的设备号/设备名）
#  31. Ruling-25：迁移不写合成设备名（未知时留空），后续真实登记可自愈补填；0 号设备仍用 Builtin FRU Device
#  32. dry-run 真正零写盘：注册表损坏时 Read-FruIdentityFile -NoRepair 只读 .bak，不重建、不写 .corrupt-*
#  33. 已登记文件：sidecar 缺失 → 补写并计 skipped；文件被改过 → 刷新 sidecar 并计 registered
#  34. 幂等过滤先于冲突检测：同 SN 副本登记后不再判冲突（可收敛）
#  35. -Legacy 只对新建身份生效（既有在用身份不被标 legacy）
#  36. N-1 报告覆盖冲突/未归属（未归属原因、冲突序列号与文件）；N-2 sidecar 设备名随身份同步；
#      CLI 契约：-OutDir 不可创建不改退出码、目录不存在时 stdout 仍可解析且 success=false + reason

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

# 目录内 *.bin 的「文件名|长度|sha256」签名（关联动作不得改动备份镜像）
function Get-BinSignature {
    param([string]$Dir)
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-ChildItem -LiteralPath $Dir -File -Filter '*.bin' | Sort-Object Name)) {
        $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        [void]$list.Add(('{0}|{1}|{2}' -f $f.Name, $f.Length, $hash))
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

# 运行指定 ps1（stdout/stderr 重定向到文件后按 UTF-8 解码，避免控制台代码页干扰）；
# -StdinText 用于喂给子进程 Read-Host（空串表示 stdin 立即 EOF）
function Invoke-PsScriptFile {
    param([string]$ScriptPath, [string[]]$ArgList = @(), [string]$StdinText = '')
    $outFile = Join-Path $env:TEMP ('fru-identity-cli-' + [guid]::NewGuid().ToString('N') + '.out')
    $errFile = $outFile + '.err'
    $inFile = $outFile + '.in'
    [IO.File]::WriteAllText($inFile, ([string]$StdinText + [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($false)))
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath) + @($ArgList)
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $psArgs -PassThru -NoNewWindow `
        -RedirectStandardInput $inFile -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $p.EnableRaisingEvents = $true
    $p.WaitForExit()
    $code = $p.ExitCode
    $stdout = Read-TestTextFile -Path $outFile
    $stderr = Read-TestTextFile -Path $errFile
    foreach ($f in @($outFile, $errFile, $inFile)) {
        Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    }
    return [pscustomobject]@{ ExitCode = $code; StdOut = $stdout; StdErr = $stderr }
}

# 子进程调用身份库脚本
function Invoke-IdentityCli {
    param([string[]]$ArgList, [string]$StdinText = '')
    return (Invoke-PsScriptFile -ScriptPath $script:identityScript -ArgList $ArgList -StdinText $StdinText)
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
    # ---- dot-source 身份库：应零输出、零文件写入（以临时目录为 cwd，相对路径写入也会被检出）----
    $probeDir = New-TempDir
    Assert-Equal (Test-Path -LiteralPath $script:identityScript -PathType Leaf) $true -Msg '身份库脚本应存在'
    Push-Location -LiteralPath $probeDir
    try {
        . $script:identityScript
        Assert-Equal (@(Get-ChildItem -LiteralPath $probeDir -Force).Count) 0 -Msg 'dot-source 不应产生任何文件'
    } finally {
        Pop-Location
    }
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

    # ---- 4. 注册表损坏从 .bak 恢复（并重建主文件，不毁 .bak）----
    Write-Output '--- 4. 注册表损坏从 .bak 恢复 ---'
    $dir3 = New-TempDir
    $null = Register-FruIdentityDevice -BackupDir $dir3 -Serial 'SN-ALPHA' -DeviceId 9 -DeviceName 'RISERA'
    $null = Register-FruIdentityDevice -BackupDir $dir3 -Serial 'SN-BETA' -DeviceId 0 -DeviceName 'Builtin FRU Device'
    $path3 = Join-Path $dir3 'fru-identity.json'
    $corruptText = '{ "schemaVersion": 1, "devices": [ 坏掉的 JSON'
    [IO.File]::WriteAllText($path3, $corruptText, (New-Object System.Text.UTF8Encoding($true)))
    $recovered = Read-FruIdentityFile -BackupDir $dir3
    Assert-Equal ([int]$recovered.devices.Count) 1 -Msg '.bak 里应保留首次保存的 1 个设备'
    Assert-Equal ([string]$recovered.devices[0].currentSerial) 'SN-ALPHA'
    Assert-Equal ([string]$script:FruIdentityWarning -like '*损坏*') $true -Msg '主文件损坏应给出告警'
    # M1：主文件用 .bak 内容重建（合法 JSON 且与 .bak 逐字节一致），损坏主文件另存为 .corrupt-*
    $rebuiltRaw = [IO.File]::ReadAllText($path3, [Text.Encoding]::UTF8)
    $bakRaw = [IO.File]::ReadAllText($path3 + '.bak', [Text.Encoding]::UTF8)
    Assert-Equal ($rebuiltRaw -ceq $bakRaw) $true -Msg '主文件应由 .bak 内容重建'
    Assert-Equal ([int]($rebuiltRaw | ConvertFrom-Json).devices.Count) 1 -Msg '重建后的主文件应为合法 JSON'
    $corruptFiles = @(Get-ChildItem -LiteralPath $dir3 -File -Filter 'fru-identity.json.corrupt-*' | Sort-Object Name)
    Assert-Equal $corruptFiles.Count 1 -Msg '损坏主文件应另存为 fru-identity.json.corrupt-<ts>'
    Assert-Equal ([IO.File]::ReadAllText($corruptFiles[0].FullName, [Text.Encoding]::UTF8)) $corruptText -Msg '.corrupt 文件应保留原始损坏内容'
    # 回归（评审复现路径）：再次损坏主文件后登记设备 → 应告警、从 .bak 恢复并落盘，且 .bak 仍是可用快照
    [IO.File]::WriteAllText($path3, $corruptText, (New-Object System.Text.UTF8Encoding($true)))
    $mixed = @(Register-FruIdentityDevice -BackupDir $dir3 -Serial 'SN-GAMMA' -DeviceId 15 -DeviceName 'PSU1' 3>&1)
    $warnRecords = @($mixed | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    Assert-Equal ($warnRecords.Count -ge 1) $true -Msg '注册表从备份恢复时 Register 应输出告警'
    Assert-Equal ([string]($warnRecords -join ' ') -like '*身份注册表已从备份恢复*') $true -Msg ('告警应含「身份注册表已从备份恢复」，实际：{0}' -f ($warnRecords -join ' '))
    Assert-Equal (@($mixed | Where-Object { $_ -is [string] }).Count) 1 -Msg 'Register 仍应返回 identityId'
    $bakParsed = [IO.File]::ReadAllText($path3 + '.bak', [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([int]$bakParsed.devices.Count) 1 -Msg '.bak 应为恢复后（1 个设备）的可用快照'
    Assert-Equal ([string]$bakParsed.devices[0].currentSerial) 'SN-ALPHA'
    Assert-Equal ([int](Read-RegistryJson -Dir $dir3).devices.Count) 2 -Msg '主文件应含新登记设备'
    # 主/备都坏 → 空结构 + 告警，不 throw
    [IO.File]::WriteAllText($path3, 'not json', (New-Object System.Text.UTF8Encoding($true)))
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

    # ---- 6. 关联旧 SN（成功 + 幂等；占位 SN 不进 serials）----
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
    Assert-Equal (@($dev5.serials).Count) 1 -Msg '占位 SN（N/A）不得进 serials，只应新增旧 SN 1 条'
    Assert-Equal ([string]$dev5.currentSerial) 'N/A' -Msg 'currentSerial 应保留占位值'
    Assert-Equal ($null -eq (Get-SerialEntry -Device $dev5 -Value 'N/A')) $true -Msg '占位 SN 不应写入 serials'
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
    Assert-Equal (@((Get-DeviceEntry -Registry $reg5b -Id $idE).serials).Count) 1 -Msg '重复关联不应重复追加'
    # N2：占位 SN 不能作为「被关联的旧 SN」（N/A 进链会让按 SN 反查串号）
    $placeholderLink = Add-FruIdentitySerial -BackupDir $dir5 -IdentityId $idE -OldSerial 'N/A'
    Assert-Equal ([bool]$placeholderLink.ok) $false -Msg 'OldSerial 为占位值时应拒绝关联'
    Assert-Equal ([string]($placeholderLink.reason -like '*占位*')) $true -Msg ('reason 应含「占位」，实际：{0}' -f $placeholderLink.reason)
    Assert-Equal (@($placeholderLink.movedFiles).Count) 0
    Assert-Equal ([int](@((Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir5) -Id $idE).serials).Count)) 1 -Msg '占位 SN 不得写入 serials'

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
    # 损坏来源应跳过继续下一个来源
    $binG = New-TestFile -Dir $dir10 -Name 'FRU-g.bin' -Bytes ([byte[]](1..4))
    $null = New-TestFile -Dir $dir10 -Name 'FRU-g.bin.meta.json' -Text '{ broken json'
    $null = New-TestFile -Dir $dir10 -Name 'FRU-g.bin.json' -Text (@{ identityId = 'ID-G'; serialAtBackup = 'SN-G'; deviceId = 9; deviceName = 'RISERA'; host = '10.0.0.10' } | ConvertTo-Json -Compress)
    Assert-Equal ([string](Get-FruBackupMeta -Path $binG).identityId) 'ID-G' -Msg '损坏的 .meta.json 应跳过，继续读 <bin>.json'

    # ---- 12. 按设备解析身份（含兜底）----
    Write-Output '--- 12. 按设备解析身份（含兜底）---'
    $dir11 = New-TempDir
    $idH = Register-FruIdentityDevice -BackupDir $dir11 -Serial 'SN-DEV' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-DEV' -DeviceId 9 -DeviceName 'RISERA')) $idH -Msg '应按 SN 命中'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-UNKNOWN' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2')) $idH -Msg '应按 deviceId+deviceName+host 兜底'
    Assert-Equal (Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-UNKNOWN' -DeviceId 15 -DeviceName 'PSU1') $null -Msg '无命中应返回 $null'
    Assert-Equal (Get-FruIdentityForDevice -BackupDir $dir11 -Serial 'SN-UNKNOWN' -DeviceId -1 -DeviceName 'RISERA') $null -Msg '设备号 -1 时不走兜底'

    # ---- 13. -Action Link 子进程入口 ----
    Write-Output '--- 13. -Action Link 子进程入口 ---'
    $dir12 = New-TempDir
    $idI = Register-FruIdentityDevice -BackupDir $dir12 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $ident12 = Read-FruIdentityFile -BackupDir $dir12
    Register-FruIdentityBackup -BackupDir $dir12 -Identity $ident12 -File 'FRU-RIR401GN0534A01-dev9-RISERA-20261214120000.bin' -IdentityId '' -Serial 'RIR401GN0534A01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $outDir12 = Join-Path $dir12 'out'
    $cli1 = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', $dir12, '-IdentityId', $idI, '-OldSerial', 'RIR401GN0534A01', '-Yes', '-Json', '-OutDir', $outDir12)
    Assert-Equal ([int]$cli1.ExitCode) 0 -Msg ('成功关联应 exit 0，stderr：{0}' -f $cli1.StdErr)
    $json1 = ConvertFrom-CliJson -Text $cli1.StdOut
    Assert-Equal ([bool]$json1.ok) $true
    Assert-Equal ([string]$json1.action) 'Link'
    Assert-Equal ([string]$json1.identityId) $idI
    Assert-Equal ([string]$json1.oldSerial) 'RIR401GN0534A01'
    Assert-Equal ([int]$json1.linkedBackups) 1
    # -OutDir：应生成 result.json，action=Link
    $resultJson = Join-Path $outDir12 'result.json'
    Assert-Equal (Test-Path -LiteralPath $resultJson -PathType Leaf) $true -Msg '-OutDir 时应生成 result.json'
    $resultObj = [IO.File]::ReadAllText($resultJson, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([string]$resultObj.action) 'Link'
    Assert-Equal ([bool]$resultObj.ok) $true
    # 不带 -Yes 且 stdin 回答 n → 取消，exit 1，注册表不变
    $linkBefore = [IO.File]::ReadAllText((Join-Path $dir12 'fru-identity.json'), [Text.Encoding]::UTF8)
    $cliCancel = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', $dir12, '-IdentityId', $idI, '-OldSerial', 'SN-CANCEL', '-Json') -StdinText 'n'
    Assert-Equal ([int]$cliCancel.ExitCode) 1 -Msg '未确认关联应 exit 1'
    $jsonCancel = ConvertFrom-CliJson -Text $cliCancel.StdOut
    Assert-Equal ([bool]$jsonCancel.ok) $false
    Assert-Equal ([string]$jsonCancel.reason -like '*已取消*') $true -Msg ('reason 应含「已取消」，实际：{0}' -f $jsonCancel.reason)
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $dir12 'fru-identity.json'), [Text.Encoding]::UTF8) -ceq $linkBefore) $true -Msg '取消时注册表不应变化'
    $dir13 = New-TempDir
    $idJ1 = Register-FruIdentityDevice -BackupDir $dir13 -Serial 'SN-OWNER' -DeviceId 9 -DeviceName 'RISERA'
    $idJ2 = Register-FruIdentityDevice -BackupDir $dir13 -Serial 'SN-OTHER' -DeviceId 0 -DeviceName 'Builtin FRU Device'
    $cli2 = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', $dir13, '-IdentityId', $idJ2, '-OldSerial', 'SN-OWNER', '-Yes', '-Json')
    Assert-Equal ([int]$cli2.ExitCode) 1 -Msg '冲突应 exit 1'
    $json2 = ConvertFrom-CliJson -Text $cli2.StdOut
    Assert-Equal ([bool]$json2.ok) $false
    Assert-Equal ([string]$json2.conflictIdentityId) $idJ1
    # -Force 不能绕过「已属他人」的冲突
    $conflictBefore = [IO.File]::ReadAllText((Join-Path $dir13 'fru-identity.json'), [Text.Encoding]::UTF8)
    $cliForce = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', $dir13, '-IdentityId', $idJ2, '-OldSerial', 'SN-OWNER', '-Yes', '-Force', '-Json')
    Assert-Equal ([int]$cliForce.ExitCode) 1 -Msg '-Force 不应绕过冲突'
    $jsonForce = ConvertFrom-CliJson -Text $cliForce.StdOut
    Assert-Equal ([bool]$jsonForce.ok) $false
    Assert-Equal ([string]$jsonForce.conflictIdentityId) $idJ1
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $dir13 'fru-identity.json'), [Text.Encoding]::UTF8) -ceq $conflictBefore) $true -Msg '冲突时注册表不应变化'
    $cli3 = Invoke-IdentityCli -ArgList @('-Action', 'Link', '-BackupDir', (Join-Path $dir13 'nope'), '-IdentityId', $idJ1, '-OldSerial', 'X', '-Yes')
    Assert-Equal ([int]$cli3.ExitCode) 1 -Msg '备份目录不存在应 exit 1'
    Assert-Equal ([string]$cli3.StdErr -like '*备份目录不存在*') $true -Msg ('stderr 应含中文「备份目录不存在」，实际：{0}' -f $cli3.StdErr)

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
    Assert-Equal $after14 $before14 -Msg '备份文件名/长度/sha256 不应变化（不移动/不改名/不改内容）'
    $meta14 = Get-FruBackupMeta -Path $binK
    Assert-Equal ([string]$meta14.identityId) $idK -Msg 'sidecar 的 identityId 应更新为本设备'

    # ---- 15. 占位 SN 不作身份键（M3）----
    Write-Output '--- 15. 占位 SN 不作身份键 ---'
    $dir15 = New-TempDir
    $idP1 = Register-FruIdentityDevice -BackupDir $dir15 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA'
    $idP2 = Register-FruIdentityDevice -BackupDir $dir15 -Serial 'N/A' -DeviceId 15 -DeviceName 'PSU1'
    Assert-Equal ($idP1 -ne $idP2) $true -Msg '不同设备槽位的占位 SN 应各自一个身份'
    $regP = Read-RegistryJson -Dir $dir15
    $devP1 = Get-DeviceEntry -Registry $regP -Id $idP1
    $devP2 = Get-DeviceEntry -Registry $regP -Id $idP2
    Assert-Equal (@($devP1.serials).Count) 0 -Msg '占位 SN 不得写入 serials'
    Assert-Equal (@($devP2.serials).Count) 0
    Assert-Equal ([string]$devP1.currentSerial) 'N/A' -Msg 'currentSerial 照写占位值'
    Assert-Equal ([int]$devP1.deviceId) 9
    Assert-Equal ([int]$devP2.deviceId) 15
    Assert-Equal (Find-FruIdentityBySerial -Identity $regP -Serial 'N/A') $null -Msg '占位 SN 不做 SN 匹配'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir15 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA')) $idP1 -Msg '占位 SN 应按槽位命中'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir15 -Serial 'N/A' -DeviceId 15 -DeviceName 'PSU1')) $idP2
    Assert-Equal ([string](Register-FruIdentityDevice -BackupDir $dir15 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA')) $idP1 -Msg '同槽位占位 SN 应复用身份'
    Assert-Equal ([int](Read-RegistryJson -Dir $dir15).devices.Count) 2 -Msg '复用不应新建身份'
    # NOSN 同样是占位值
    $idP3 = Register-FruIdentityDevice -BackupDir $dir15 -Serial 'NOSN' -DeviceId 3 -DeviceName 'NIC1'
    Assert-Equal (@((Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir15) -Id $idP3).serials).Count) 0 -Msg 'NOSN 不得写入 serials'
    # 占位 SN 且槽位无效 → throw 中文
    foreach ($badSerial in @('N/A', 'NOSN', '192.168.1.2')) {
        $threwP = $false
        try { $null = Register-FruIdentityDevice -BackupDir $dir15 -Serial $badSerial -DeviceId -1 -DeviceName '' } catch { $threwP = $true }
        Assert-Equal $threwP $true -Msg ('占位 SN {0} 且无设备号/设备名时应 throw' -f $badSerial)
    }
    # 真实 SN 未命中但槽位命中 → 复用同一身份（不新建；按 Ruling-16 新 SN 应入链，serials 变 2 条）
    $dir16 = New-TempDir
    $idS1 = Register-FruIdentityDevice -BackupDir $dir16 -Serial 'SN-REAL1' -DeviceId 3 -DeviceName 'NIC1'
    $idS2 = Register-FruIdentityDevice -BackupDir $dir16 -Serial 'SN-REAL2' -DeviceId 3 -DeviceName 'NIC1'
    Assert-Equal ($idS1 -eq $idS2) $true -Msg '同槽位真实 SN 变化不应新建身份'
    Assert-Equal ([int](Read-RegistryJson -Dir $dir16).devices.Count) 1
    Assert-Equal ([int]((Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir16) -Id $idS1).serials.Count)) 2 -Msg '按槽位复用时应把新真实 SN 入链（Ruling-16）'

    # ---- 16. 注册表从备份恢复后的写保护（M2）----
    Write-Output '--- 16. 注册表从备份恢复后的写保护 ---'
    $dir17 = New-TempDir
    $idW = Register-FruIdentityDevice -BackupDir $dir17 -Serial 'SN-W' -DeviceId 9 -DeviceName 'RISERA'
    $null = Register-FruIdentityDevice -BackupDir $dir17 -Serial 'SN-W2' -DeviceId 15 -DeviceName 'PSU1'
    $path17 = Join-Path $dir17 'fru-identity.json'
    [IO.File]::WriteAllText($path17, 'broken main', (New-Object System.Text.UTF8Encoding($true)))
    $resW = Add-FruIdentitySerial -BackupDir $dir17 -IdentityId $idW -OldSerial 'SN-OLD'
    Assert-Equal ([bool]$resW.ok) $false -Msg '注册表刚从备份恢复时不应写入'
    Assert-Equal ([string]$resW.reason -like '*注册表已从备份恢复*') $true -Msg ('reason 应含「注册表已从备份恢复」，实际：{0}' -f $resW.reason)
    Assert-Equal (@($resW.movedFiles).Count) 0
    $regW = Read-RegistryJson -Dir $dir17
    $devW = Get-DeviceEntry -Registry $regW -Id $idW
    Assert-Equal ([int]$devW.serials.Count) 1 -Msg '拒绝写入后 serials 不应被追加'
    Assert-Equal ($null -eq (Get-SerialEntry -Device $devW -Value 'SN-OLD')) $true -Msg '旧 SN 不得写入注册表'
    Assert-Equal ([int]$regW.devices.Count) 1 -Msg '注册表内容应保持 .bak 恢复后的状态'
    # Register 仅告警仍落盘（备份链不断）
    $null = Register-FruIdentityDevice -BackupDir $dir17 -Serial 'N/A' -DeviceId 0 -DeviceName 'Builtin FRU Device' -WarningAction SilentlyContinue
    Assert-Equal ([int](Read-RegistryJson -Dir $dir17).devices.Count) 2 -Msg 'Register 告警后仍应落盘'
    # N3：恢复告警门在「已关联」幂等分支之后 —— 恢复态下重复关联已入链的 SN 仍 ok=true「已关联」且不写盘
    [IO.File]::WriteAllText($path17, 'broken for idempotent', (New-Object System.Text.UTF8Encoding($true)))
    $resW2 = Add-FruIdentitySerial -BackupDir $dir17 -IdentityId $idW -OldSerial 'SN-W'
    Assert-Equal ([bool]$resW2.ok) $true -Msg ('恢复态下重复关联已入链 SN 应返回成功（告警门应在幂等分支之后），实际原因：{0}' -f $resW2.reason)
    Assert-Equal ([string]$resW2.reason) '已关联'
    $regW2 = Read-RegistryJson -Dir $dir17
    $devW2 = Get-DeviceEntry -Registry $regW2 -Id $idW
    Assert-Equal ([int]$devW2.serials.Count) 1 -Msg '幂等返回不应重复追加 serials'
    Assert-Equal (@($regW2.backups).Count) 0 -Msg '幂等返回不应写盘'
    # N4：调用方传入 Identity 时同样输出恢复告警（仍落盘）
    [IO.File]::WriteAllText($path17, 'broken for caller-supplied', (New-Object System.Text.UTF8Encoding($true)))
    $identW = Read-FruIdentityFile -BackupDir $dir17
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$script:FruIdentityWarning)) $false -Msg '读损坏主文件后应有恢复告警'
    $mixedW = @(Register-FruIdentityBackup -BackupDir $dir17 -Identity $identW -File 'FRU-SN-W-dev9-RISERA-20261214120000.bin' -IdentityId $idW -Serial 'SN-W' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2' 3>&1)
    $warnW = @($mixedW | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    Assert-Equal ($warnW.Count -ge 1) $true -Msg '调用方传入 Identity 时也应输出恢复告警'
    Assert-Equal ([string]($warnW -join ' ') -like '*身份注册表已从备份恢复*') $true -Msg ('告警应含「身份注册表已从备份恢复」，实际：{0}' -f ($warnW -join ' '))
    $regW3 = Read-RegistryJson -Dir $dir17
    Assert-Equal (@($regW3.backups).Count) 1 -Msg '告警后备份仍应落盘登记'
    Assert-Equal ([string](@($regW3.backups)[0].file)) 'FRU-SN-W-dev9-RISERA-20261214120000.bin'

    # ---- 17. sidecar 另两种来源在关联后改指（m13）----
    Write-Output '--- 17. sidecar：.meta.json 与 *-backup.json 内嵌 ---'
    $dir18 = New-TempDir
    $idL = Register-FruIdentityDevice -BackupDir $dir18 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA'
    $binM = New-TestFile -Dir $dir18 -Name 'FRU-SN-M-dev9-RISERA-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $dir18 -Name 'FRU-SN-M-dev9-RISERA-20261214120000.bin.meta.json' -Text (@{ identityId = ''; serialAtBackup = 'SN-M'; deviceId = 9; deviceName = 'RISERA'; host = '192.168.1.2' } | ConvertTo-Json -Compress)
    $fieldPath = New-TestFile -Dir $dir18 -Name 'SN-F-dev9-RISERA-20261214120000-backup.json' -Text (@{ sn = 'SN-F'; identityId = ''; deviceId = 9; deviceName = 'RISERA'; host = '192.168.1.2' } | ConvertTo-Json -Compress)
    $identL = Read-FruIdentityFile -BackupDir $dir18
    Register-FruIdentityBackup -BackupDir $dir18 -Identity $identL -File 'FRU-SN-M-dev9-RISERA-20261214120000.bin' -IdentityId '' -Serial 'SN-M' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $identL2 = Read-FruIdentityFile -BackupDir $dir18
    Register-FruIdentityBackup -BackupDir $dir18 -Identity $identL2 -File 'SN-F-dev9-RISERA-20261214120000-backup.json' -IdentityId '' -Serial 'SN-F' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $resM = Add-FruIdentitySerial -BackupDir $dir18 -IdentityId $idL -OldSerial 'SN-M'
    Assert-Equal ([bool]$resM.ok) $true -Msg ('SN-M 关联应成功，实际原因：{0}' -f $resM.reason)
    $resF = Add-FruIdentitySerial -BackupDir $dir18 -IdentityId $idL -OldSerial 'SN-F'
    Assert-Equal ([bool]$resF.ok) $true -Msg ('SN-F 关联应成功，实际原因：{0}' -f $resF.reason)
    Assert-Equal ([string](Get-FruBackupMeta -Path $binM).identityId) $idL -Msg '<bin>.meta.json 的 identityId 应改指本设备'
    Assert-Equal ([string](Get-FruBackupMeta -Path $fieldPath).identityId) $idL -Msg '*-backup.json 内嵌的 identityId 应改指本设备'

    # ---- 18. 写操作参数校验与不轮换 .bak（m3/m4/m7）----
    Write-Output '--- 18. 写操作参数校验 ---'
    $dir19 = New-TempDir
    $threwDir = $false
    try { $null = Register-FruIdentityDevice -BackupDir '' -Serial 'SN-X' -DeviceId 0 -DeviceName 'Builtin FRU Device' } catch { $threwDir = $true }
    Assert-Equal $threwDir $true -Msg 'Register 在 -BackupDir 空白时应 throw'
    $threwDir2 = $false
    try { $null = Add-FruIdentitySerial -BackupDir '  ' -IdentityId 'x' -OldSerial 'y' } catch { $threwDir2 = $true }
    Assert-Equal $threwDir2 $true -Msg 'Add-FruIdentitySerial 在 -BackupDir 空白时应 throw'
    $threwDir3 = $false
    try { $null = Register-FruIdentityBackup -BackupDir '' -File 'a.bin' -IdentityId 'x' -Serial 'y' -DeviceId 0 -DeviceName 'z' } catch { $threwDir3 = $true }
    Assert-Equal $threwDir3 $true -Msg 'Register-FruIdentityBackup 在 -BackupDir 空白时应 throw'
    $threwFile = $false
    try { $null = Register-FruIdentityBackup -BackupDir $dir19 -File '' -IdentityId 'x' -Serial 'y' -DeviceId 0 -DeviceName 'z' } catch { $threwFile = $true }
    Assert-Equal $threwFile $true -Msg 'Register-FruIdentityBackup 在 -File 空白时应 throw'
    # 字段无变化的重复 Register 不应保存（不轮换 .bak）
    $idN = Register-FruIdentityDevice -BackupDir $dir19 -Serial 'SN-N' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $dir19 'fru-identity.json.bak')) $false -Msg '首次保存不应产生 .bak'
    $null = Register-FruIdentityDevice -BackupDir $dir19 -Serial 'SN-N' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $dir19 'fru-identity.json.bak')) $false -Msg '字段无变化时应跳过保存（不轮换 .bak）'
    Assert-Equal ([string]$idN) ([string](Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir19) -Id $idN).identityId)
    # 字段变化时才保存
    $null = Register-FruIdentityDevice -BackupDir $dir19 -Serial 'SN-N' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.9'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $dir19 'fru-identity.json.bak')) $true -Msg '字段变化应保存并生成 .bak'
    Assert-Equal ([string](Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir19) -Id $idN).lastHost) '10.0.0.9'

    # ---- 19. canonical 库加载后不残留 $identity* 变量（M4）----
    Write-Output '--- 19. canonical 加载变量清理 ---'
    $libPath = Join-Path $script:rootDir 'scripts\H3C-Redfish-Lib.ps1'
    Assert-Equal (Test-Path -LiteralPath $libPath -PathType Leaf) $true -Msg '物化后的 H3C-Redfish-Lib.ps1 应存在（需先跑 build/Sync-Shared.ps1）'
    $probeScript = New-TestFile -Dir $probeDir -Name 'probe-lib-vars.ps1' -Text (@(
            ('$Action = ''Show'''),
            ('$Force = $true'),
            ('. "{0}"' -f $libPath),
            ('$left = @(Get-Variable -Name ''identity*'' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Sort-Object)'),
            ('Write-Output (''LEFT='' + ($left -join ''|''))'),
            ('Write-Output (''ACTION='' + $Action)'),
            ('Write-Output (''FORCE='' + [string]$Force)'),
            ('Write-Output (''HASFN='' + [string][bool](Get-Command -Name Read-FruIdentityFile -ErrorAction SilentlyContinue))')
        ) -join [Environment]::NewLine)
    $probeResult = Invoke-PsScriptFile -ScriptPath $probeScript
    Assert-Equal ([int]$probeResult.ExitCode) 0 -Msg ('探针脚本应成功，stderr：{0}' -f $probeResult.StdErr)
    Assert-Equal ([string]($probeResult.StdOut -notmatch 'LEFT=\S')) $true -Msg ('加载后不应残留 $identity* 变量，实际输出：{0}' -f $probeResult.StdOut)
    Assert-Equal ([string]($probeResult.StdOut -match 'ACTION=Show')) $true -Msg ('调用方 $Action 应被还原，实际输出：{0}' -f $probeResult.StdOut)
    Assert-Equal ([string]($probeResult.StdOut -match 'FORCE=True')) $true -Msg ('调用方 $Force 应被还原')
    Assert-Equal ([string]($probeResult.StdOut -match 'HASFN=True')) $true -Msg 'canonical 应加载身份库函数'

    # ---- 20. Ruling-16/17：新 SN 入链 与 跨设备 SN 冲突拦截 ----
    Write-Output '--- 20. 新 SN 入链与跨设备 SN 冲突 ---'
    $dir20 = New-TempDir
    $idR1 = Register-FruIdentityDevice -BackupDir $dir20 -Serial 'SN-REAL-1' -DeviceId 9 -DeviceName 'RISERA'
    $idR2 = Register-FruIdentityDevice -BackupDir $dir20 -Serial 'SN-REAL-2' -DeviceId 9 -DeviceName 'RISERA'
    Assert-Equal ($idR1 -eq $idR2) $true -Msg '同槽位换 SN 应复用同一身份'
    $reg20 = Read-RegistryJson -Dir $dir20
    $dev20 = Get-DeviceEntry -Registry $reg20 -Id $idR1
    Assert-Equal (@($dev20.serials).Count) 2 -Msg '新真实 SN 应追加进 serials'
    $s20a = Get-SerialEntry -Device $dev20 -Value 'SN-REAL-1'
    $s20b = Get-SerialEntry -Device $dev20 -Value 'SN-REAL-2'
    Assert-Equal ($null -ne $s20a) $true -Msg '原 SN 应保留在 serials'
    Assert-Equal ($null -ne $s20b) $true -Msg '新 SN 应写入 serials'
    Assert-Equal ([string]$s20b.linkedFrom) '' -Msg '新 currentSerial 入链不应带 linkedFrom'
    Assert-Equal ([string]$s20b.linkedAt) '' -Msg '新 currentSerial 入链不应带 linkedAt'
    Assert-Equal ([string]$s20b.firstSeen -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$') $true -Msg 'firstSeen 格式应为 yyyy-MM-ddTHH:mm:ss'
    Assert-Equal ([string]$dev20.currentSerial) 'SN-REAL-2'
    # 同 SN 再登记一次 → 幂等，不重复追加
    $idR2b = Register-FruIdentityDevice -BackupDir $dir20 -Serial 'SN-REAL-2' -DeviceId 9 -DeviceName 'RISERA'
    Assert-Equal ($idR2b -eq $idR1) $true
    Assert-Equal ([int]((Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir20) -Id $idR1).serials.Count)) 2 -Msg '重复登记不应重复追加 serials'
    # 同槽位第 3 个真实 SN → 再追加一条（共 3 条）
    $idR3 = Register-FruIdentityDevice -BackupDir $dir20 -Serial 'SN-REAL-3' -DeviceId 9 -DeviceName 'RISERA'
    Assert-Equal ($idR3 -eq $idR1) $true -Msg '同槽位第三次登记仍复用同一身份'
    $dev20c = Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir20) -Id $idR1
    Assert-Equal ([int]$dev20c.serials.Count) 3 -Msg 'SN-REAL-3 应追加进 serials'
    Assert-Equal ($null -ne (Get-SerialEntry -Device $dev20c -Value 'SN-REAL-3')) $true
    Assert-Equal ([string]$dev20c.currentSerial) 'SN-REAL-3'
    # Ruling-17：同一真实 SN 出现在另一台设备 → throw 且注册表逐字节不变
    $dir21 = New-TempDir
    $null = Register-FruIdentityDevice -BackupDir $dir21 -Serial 'SN-DUP' -DeviceId 9 -DeviceName 'RISERA'
    $path21 = Join-Path $dir21 'fru-identity.json'
    $before21 = [IO.File]::ReadAllText($path21, [Text.Encoding]::UTF8)
    $conflictMsg = ''
    try { $null = Register-FruIdentityDevice -BackupDir $dir21 -Serial 'SN-DUP' -DeviceId 15 -DeviceName 'BMC' } catch { $conflictMsg = $_.Exception.Message }
    Assert-Equal ([string]::IsNullOrWhiteSpace($conflictMsg)) $false -Msg '跨设备同 SN 应 throw'
    Assert-Equal ([string]($conflictMsg -like '*SN-DUP*')) $true -Msg ('错误消息应含 SN，实际：{0}' -f $conflictMsg)
    Assert-Equal ([string]($conflictMsg -like '*RISERA*')) $true -Msg ('错误消息应含已登记设备名，实际：{0}' -f $conflictMsg)
    Assert-Equal ([string]($conflictMsg -like '*BMC*')) $true -Msg ('错误消息应含本次设备名，实际：{0}' -f $conflictMsg)
    Assert-Equal ([string]($conflictMsg -like '*人工核查*')) $true -Msg ('错误消息应提示人工核查，实际：{0}' -f $conflictMsg)
    Assert-Equal ([IO.File]::ReadAllText($path21, [Text.Encoding]::UTF8) -ceq $before21) $true -Msg '冲突时注册表不应落盘'
    # 同槽位再登记（两侧槽位一致）→ 正常复用，不 throw
    $idDupSame = Register-FruIdentityDevice -BackupDir $dir21 -Serial 'SN-DUP' -DeviceId 9 -DeviceName 'RISERA'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$idDupSame)) $false -Msg '两侧槽位一致时应正常复用'
    Assert-Equal ([int](Read-RegistryJson -Dir $dir21).devices.Count) 1
    # 命中身份槽位无效（legacy / 迁移场景）→ 正常复用，不 throw，并补填槽位
    $dir22 = New-TempDir
    $legacyRegistry = [ordered]@{
        schemaVersion = 1
        devices       = @([ordered]@{
                identityId      = 'legacy-id-0001'
                serials         = @([ordered]@{ value = 'SN-LEGACY'; firstSeen = '2026-12-01T00:00:00' })
                currentSerial   = 'SN-LEGACY'
                deviceId        = -1
                deviceName      = ''
                boardPartNumber = ''
                lastHost        = ''
                legacy          = $true
            })
        backups       = @()
    }
    [IO.File]::WriteAllText((Join-Path $dir22 'fru-identity.json'), ($legacyRegistry | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($true)))
    $idLegacy = Register-FruIdentityDevice -BackupDir $dir22 -Serial 'SN-LEGACY' -DeviceId 15 -DeviceName 'BMC'
    Assert-Equal ([string]$idLegacy) 'legacy-id-0001' -Msg '命中身份槽位无效时应正常复用（不 throw）'
    $dev22 = Get-DeviceEntry -Registry (Read-RegistryJson -Dir $dir22) -Id 'legacy-id-0001'
    Assert-Equal ([int]$dev22.deviceId) 15 -Msg '复用时应补填 deviceId'
    Assert-Equal ([string]$dev22.deviceName) 'BMC' -Msg '复用时应补填 deviceName'
    Assert-Equal ([int]$dev22.serials.Count) 1 -Msg 'SN 已在链上，不应重复追加'

    # ---- 21. 槽位兜底按主机区分（Ruling-18）----
    Write-Output '--- 21. 槽位兜底按主机区分 ---'
    $dir23 = New-TempDir
    # 同一备份目录纳管两台机器，同号槽位 dev9/RISERA 各一条身份（不得合并）
    $idH1 = Register-FruIdentityDevice -BackupDir $dir23 -Serial 'SN-M-A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10'
    $idH2 = Register-FruIdentityDevice -BackupDir $dir23 -Serial 'SN-M-B' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    Assert-Equal ($idH1 -ne $idH2) $true -Msg '不同主机的同号槽位不应复用同一身份'
    $reg23 = Read-RegistryJson -Dir $dir23
    Assert-Equal ([int]$reg23.devices.Count) 2 -Msg '两台机器应各有一条身份'
    $devH1 = Get-DeviceEntry -Registry $reg23 -Id $idH1
    $devH2 = Get-DeviceEntry -Registry $reg23 -Id $idH2
    Assert-Equal (@($devH1.serials).Count) 1 -Msg '各自绑定自己的 SN，不应互串'
    Assert-Equal (@($devH2.serials).Count) 1
    Assert-Equal ([string](@($devH1.serials)[0].value)) 'SN-M-A'
    Assert-Equal ([string](@($devH2.serials)[0].value)) 'SN-M-B'
    Assert-Equal ([string]$devH1.lastHost) '10.0.0.10'
    Assert-Equal ([string]$devH2.lastHost) '192.168.1.2'
    # 同 host 同槽位换 SN → 仍回到各自的身份（Ruling-16 不回归）
    $idH1b = Register-FruIdentityDevice -BackupDir $dir23 -Serial 'SN-M-A2' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10'
    Assert-Equal ($idH1b -eq $idH1) $true -Msg '同 host 同槽位换 SN 应复用同一身份'
    $reg23b = Read-RegistryJson -Dir $dir23
    Assert-Equal ([int]$reg23b.devices.Count) 2 -Msg '同 host 复用不应新建身份'
    Assert-Equal ([int](@((Get-DeviceEntry -Registry $reg23b -Id $idH1).serials).Count)) 2 -Msg '新 SN 应入链（Ruling-16）'
    Assert-Equal ([int](@((Get-DeviceEntry -Registry $reg23b -Id $idH2).serials).Count)) 1 -Msg '另一台机器不受影响'
    # 占位 SN 路径同样按 host 区分
    $idPH1 = Register-FruIdentityDevice -BackupDir $dir23 -Serial 'N/A' -DeviceId 15 -DeviceName 'BMC' -Host '10.0.0.10'
    $idPH2 = Register-FruIdentityDevice -BackupDir $dir23 -Serial 'N/A' -DeviceId 15 -DeviceName 'BMC' -Host '192.168.1.2'
    Assert-Equal ($idPH1 -ne $idPH2) $true -Msg '占位 SN 的同号槽位也应按 host 区分'
    $reg23c = Read-RegistryJson -Dir $dir23
    Assert-Equal ([int]$reg23c.devices.Count) 4 -Msg '占位 SN 的两台机器应各有一条身份'
    Assert-Equal (@((Get-DeviceEntry -Registry $reg23c -Id $idPH1).serials).Count) 0 -Msg '占位 SN 仍不进 serials'

    # 命中身份 lastHost 为空、本次带 Host → 复用并补写 lastHost
    $dir24 = New-TempDir
    $idE1 = Register-FruIdentityDevice -BackupDir $dir24 -Serial 'SN-EMPTY-1' -DeviceId 9 -DeviceName 'RISERA'
    $idE2 = Register-FruIdentityDevice -BackupDir $dir24 -Serial 'SN-EMPTY-2' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10'
    Assert-Equal ($idE1 -eq $idE2) $true -Msg '已登记身份 lastHost 为空时应复用'
    $reg24 = Read-RegistryJson -Dir $dir24
    Assert-Equal ([int]$reg24.devices.Count) 1
    Assert-Equal ([string](Get-DeviceEntry -Registry $reg24 -Id $idE1).lastHost) '10.0.0.10' -Msg '复用时补写 lastHost'
    Assert-Equal ([int](@((Get-DeviceEntry -Registry $reg24 -Id $idE1).serials).Count)) 2

    # 两边都不带 -Host（都空）→ 视为同一台机器，复用（现有调用方行为不回归）
    $dir25 = New-TempDir
    $idN1 = Register-FruIdentityDevice -BackupDir $dir25 -Serial 'SN-NOHOST-1' -DeviceId 9 -DeviceName 'RISERA'
    $idN2 = Register-FruIdentityDevice -BackupDir $dir25 -Serial 'SN-NOHOST-2' -DeviceId 9 -DeviceName 'RISERA'
    Assert-Equal ($idN1 -eq $idN2) $true -Msg '两边都没有 host 时应视为同一台机器'
    Assert-Equal ([int](Read-RegistryJson -Dir $dir25).devices.Count) 1

    # ---- 22. Get-FruIdentityForDevice 槽位兜底纳入主机判定（Ruling-20）----
    Write-Output '--- 22. 身份解析的槽位兜底纳入主机判定 ---'
    $dir26 = New-TempDir
    $idG1 = Register-FruIdentityDevice -BackupDir $dir26 -Serial 'SN-G-A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10'
    $idG2 = Register-FruIdentityDevice -BackupDir $dir26 -Serial 'SN-G-B' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    Assert-Equal ($idG1 -ne $idG2) $true -Msg '准备：两台机器的同号槽位应各自一条身份'
    # a) 占位 SN 强制走槽位兜底 → 按 host 解析到各自的身份
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir26 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10')) $idG1 -Msg '应按 host 解析到第一台机器的身份'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir26 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2')) $idG2 -Msg '应按 host 解析到第二台机器的身份'
    # b) 不带 -Host、命中身份 lastHost 非空 → $null（与 Register 判定一致，保守）
    Assert-Equal ($null -eq (Get-FruIdentityForDevice -BackupDir $dir26 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA')) $true -Msg '不带 host 时不应命中已登记 host 的槽位'
    Assert-Equal ($null -eq (Get-FruIdentityForDevice -BackupDir $dir26 -Serial 'SN-UNKNOWN' -DeviceId 9 -DeviceName 'RISERA')) $true -Msg '真实 SN 未命中且不带 host 时也应返回 $null'
    Assert-Equal ($null -eq (Get-FruIdentityForDevice -BackupDir $dir26 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '172.16.0.1')) $true -Msg '不兼容的 host 应返回 $null'
    # c) 身份 lastHost 为空 → 不带 -Host 也能命中（旧调用向后兼容）
    $dir27 = New-TempDir
    $idG3 = Register-FruIdentityDevice -BackupDir $dir27 -Serial 'SN-G-C' -DeviceId 9 -DeviceName 'RISERA'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir27 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA')) $idG3 -Msg 'lastHost 为空时旧调用（不带 -Host）应仍能命中'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir27 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10')) $idG3 -Msg 'lastHost 为空时带 host 也应命中'
    # d) 真实 SN + 不同 -Host / 不同槽位仍按 SN 命中（host 不参与 SN 匹配）
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir26 -Serial 'SN-G-A' -DeviceId 15 -DeviceName 'BMC' -Host '192.168.1.2')) $idG1 -Msg '真实 SN 命中时 host/槽位不参与匹配'
    # e) 多个兼容候选（一个 lastHost 空、一个与本次相同）→ 优先 lastHost 完全相同的那条
    $dir28 = New-TempDir
    $manualRegistry = [ordered]@{
        schemaVersion = 1
        devices       = @(
            [ordered]@{ identityId = 'slot-empty-host'; serials = @(); currentSerial = 'N/A'; deviceId = 9; deviceName = 'RISERA'; boardPartNumber = ''; lastHost = ''; legacy = $true },
            [ordered]@{ identityId = 'slot-host-a'; serials = @(); currentSerial = 'N/A'; deviceId = 9; deviceName = 'RISERA'; boardPartNumber = ''; lastHost = '10.0.0.10'; legacy = $false }
        )
        backups       = @()
    }
    [IO.File]::WriteAllText((Join-Path $dir28 'fru-identity.json'), ($manualRegistry | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($true)))
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir28 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10')) 'slot-host-a' -Msg '多个兼容候选时应优先 lastHost 完全相同的那条'
    Assert-Equal ([string](Get-FruIdentityForDevice -BackupDir $dir28 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '172.16.0.1')) 'slot-empty-host' -Msg '没有完全相同候选时取注册表顺序第一个兼容候选'

    # ---- 23. 同槽位候选选择在登记与解析间统一（Ruling-21/22）----
    Write-Output '--- 23. 同槽位候选选择统一与跳过留痕 ---'
    $dir29 = New-TempDir
    $twinRegistry = [ordered]@{
        schemaVersion = 1
        devices       = @(
            [ordered]@{ identityId = 'twin-empty-host'; serials = @(); currentSerial = 'N/A'; deviceId = 9; deviceName = 'RISERA'; boardPartNumber = ''; lastHost = ''; legacy = $true },
            [ordered]@{ identityId = 'twin-host-a'; serials = @(); currentSerial = 'N/A'; deviceId = 9; deviceName = 'RISERA'; boardPartNumber = ''; lastHost = '10.0.0.10'; legacy = $false }
        )
        backups       = @()
    }
    [IO.File]::WriteAllText((Join-Path $dir29 'fru-identity.json'), ($twinRegistry | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($true)))
    # a) 带精确 host：Get 与 Register 必须落到同一条身份（Ruling-21）
    $getId29 = [string](Get-FruIdentityForDevice -BackupDir $dir29 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10')
    Assert-Equal $getId29 'twin-host-a' -Msg 'Get 多候选应取 lastHost 完全相同的那条'
    $regId29 = [string](Register-FruIdentityDevice -BackupDir $dir29 -Serial 'SN-TWIN-A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10')
    Assert-Equal $regId29 $getId29 -Msg 'Register 与 Get 的多候选选择应一致（精确 host）'
    $reg29 = Read-RegistryJson -Dir $dir29
    Assert-Equal ([int](@((Get-DeviceEntry -Registry $reg29 -Id 'twin-host-a').serials).Count)) 1 -Msg 'Register 应把新 SN 入链到精确 host 那条'
    Assert-Equal ([int](@((Get-DeviceEntry -Registry $reg29 -Id 'twin-empty-host').serials).Count)) 0 -Msg '另一条身份不应被写入'
    # b) 不带 host：两条都落到 lastHost 为空那条（Get 命中、Register 复用），ID 必须一致
    $getId29b = [string](Get-FruIdentityForDevice -BackupDir $dir29 -Serial 'N/A' -DeviceId 9 -DeviceName 'RISERA')
    Assert-Equal $getId29b 'twin-empty-host' -Msg 'Get 不带 host 时应落到 lastHost 为空那条（两边都空视为相同）'
    $regId29b = [string](Register-FruIdentityDevice -BackupDir $dir29 -Serial 'SN-TWIN-B' -DeviceId 9 -DeviceName 'RISERA')
    Assert-Equal $regId29b $getId29b -Msg 'Register 与 Get 的不带 host 选择应一致（legacy 那条）'
    $reg29b = Read-RegistryJson -Dir $dir29
    Assert-Equal ([int]$reg29b.devices.Count) 2 -Msg '不带 host 时不应新建身份'
    Assert-Equal ([string](Get-DeviceEntry -Registry $reg29b -Id 'twin-empty-host').lastHost) '' -Msg '不带 host 不应补写 lastHost'

    # N9：同槽位被主机不兼容跳过时输出 Verbose（含槽位名/已登记 lastHost/本次 Host），且不产生 Warning
    # 说明：身份库函数是普通函数（未 CmdletBinding），-Verbose 开关不会改变 $VerbosePreference，故用偏好变量捕获
    $dir30 = New-TempDir
    $idV1 = [string](Register-FruIdentityDevice -BackupDir $dir30 -Serial 'SN-V-A' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10')
    $oldVerbose = $VerbosePreference
    $VerbosePreference = 'Continue'
    try {
        $mixedV = @(Register-FruIdentityDevice -BackupDir $dir30 -Serial 'SN-V-B' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2' 4>&1)
    } finally {
        $VerbosePreference = $oldVerbose
    }
    $verboseV = @($mixedV | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] })
    $warnV = @($mixedV | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    $idsV = @($mixedV | Where-Object { $_ -is [string] })
    Assert-Equal (@($idsV).Count) 1 -Msg 'Register 仍应只返回 identityId'
    Assert-Equal ($idsV[0] -ne $idV1) $true -Msg 'host 不兼容应新建身份'
    Assert-Equal (@($verboseV).Count -ge 1) $true -Msg '主机不兼容跳过同槽位时应输出 Verbose 留痕'
    $verboseText = (@($verboseV) -join ' ')
    Assert-Equal ([string]($verboseText -like '*主机*')) $true -Msg ('Verbose 应含「主机」，实际：{0}' -f $verboseText)
    Assert-Equal ([string]($verboseText -like '*RISERA*')) $true -Msg ('Verbose 应含槽位设备名，实际：{0}' -f $verboseText)
    Assert-Equal ([string]($verboseText -like '*10.0.0.10*')) $true -Msg ('Verbose 应含被跳过身份的 lastHost，实际：{0}' -f $verboseText)
    Assert-Equal ([string]($verboseText -like '*192.168.1.2*')) $true -Msg ('Verbose 应含本次 Host，实际：{0}' -f $verboseText)
    Assert-Equal (@($warnV).Count) 0 -Msg '跳过同槽位不应产生 Warning'
    # 有兼容候选命中的路径不应输出「跳过」提示
    $VerbosePreference = 'Continue'
    try {
        $mixedV2 = @(Register-FruIdentityDevice -BackupDir $dir30 -Serial 'SN-V-C' -DeviceId 9 -DeviceName 'RISERA' -Host '10.0.0.10' 4>&1)
    } finally {
        $VerbosePreference = $oldVerbose
    }
    Assert-Equal (@($mixedV2 | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }).Count) 0 -Msg '有兼容候选时不应输出跳过提示'

    # ---- 24. 存量备份迁移：dry-run 零写盘、-Apply 写 sidecar/注册表/报告、幂等 ----
    Write-Output '--- 24. 存量备份迁移 dry-run 与 -Apply ---'
    $txtRisera = @(
        ' Board Mfg Date        : Tue Apr  8 01:50:00 2025'
        ' Board Mfg             : Inspur'
        ' Board Product         : RI'
        ' Board Serial          : RIR401GN0534A01'
        ' Board Part Number     : GZRI-03405-102'
    ) -join [Environment]::NewLine
    $txtBmc = @(
        ' Board Mfg Date        : Tue Apr  8 01:50:00 2025'
        ' Board Mfg             : Inspur'
        ' Board Product         : BMC'
        ' Board Serial          : CAR413GK0133B90'
        ' Board Part Number     : GZBM-01102-101'
    ) -join [Environment]::NewLine
    $mig1 = New-TempDir
    $mig1Name = 'FRU-192.168.1.2-dev9-20261214120000.bin'
    $mig1Bin = New-TestFile -Dir $mig1 -Name $mig1Name -Bytes ([byte[]](1..16))
    $null = New-TestFile -Dir $mig1 -Name 'FRU-192.168.1.2-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $online1 = @([pscustomobject]@{ id = 9; name = 'RISERA'; host = '192.168.1.2'; boardSerial = 'N/A'; productSerial = 'N/A' })
    $namesBefore1 = @(Get-ChildItem -LiteralPath $mig1 -File | Sort-Object Name | ForEach-Object { $_.Name })
    $sigBefore1 = @(Get-BinSignature -Dir $mig1)
    $dry1 = Invoke-FruIdentityMigration -BackupDirs @($mig1) -OnlineDevices $online1
    Assert-Equal ([int]$dry1.scanned) 1 -Msg 'dry-run 应只扫描 1 个备份文件（.txt 不计入）'
    Assert-Equal ([int]$dry1.registered) 1 -Msg 'dry-run 应报告预计登记 1 个文件'
    Assert-Equal ([int]$dry1.skipped) 0
    Assert-Equal (@($dry1.unassigned).Count) 0
    Assert-Equal (@($dry1.conflicts).Count) 0
    Assert-Equal ([string]$dry1.reportPath) '' -Msg 'dry-run 不得写迁移报告'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig1 'fru-identity.json')) $false -Msg 'dry-run 不得写注册表'
    Assert-Equal (@(Get-ChildItem -LiteralPath $mig1 -File -Filter '*.meta.json').Count) 0 -Msg 'dry-run 不得写 sidecar'
    Assert-Equal (@(Get-ChildItem -LiteralPath $mig1 -File -Filter '*.md').Count) 0 -Msg 'dry-run 不得写报告文件'

    $apply1 = Invoke-FruIdentityMigration -BackupDirs @($mig1) -OnlineDevices $online1 -Apply
    Assert-Equal ([int]$apply1.scanned) 1
    Assert-Equal ([int]$apply1.registered) 1
    Assert-Equal ([int]$apply1.skipped) 0
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$apply1.reportPath)) $false -Msg '-Apply 应返回报告路径'
    Assert-Equal (Test-Path -LiteralPath ([string]$apply1.reportPath) -PathType Leaf) $true -Msg '报告文件应落盘'
    Assert-Equal (([IO.Path]::GetFileName([string]$apply1.reportPath)) -match '^fru-identity-migration-\d{14}\.md$') $true -Msg '报告文件名应为 fru-identity-migration-<ts>.md'
    $reg1m = Read-RegistryJson -Dir $mig1
    Assert-Equal ([int]$reg1m.devices.Count) 1
    $dev1m = @($reg1m.devices)[0]
    Assert-Equal ([int]$dev1m.deviceId) 9
    Assert-Equal ([string]$dev1m.deviceName) 'RISERA' -Msg '设备名应取自在线设备枚举'
    Assert-Equal ([string]$dev1m.lastHost) '192.168.1.2'
    Assert-Equal ([bool]$dev1m.legacy) $false -Msg '新命名（带 dev<id>）不应标记 legacy'
    Assert-Equal (@($dev1m.serials).Count) 1
    Assert-Equal ([string](@($dev1m.serials)[0].value)) 'RIR401GN0534A01' -Msg 'SN 应取自同名 .txt 的 Board Serial'
    Assert-Equal ([string]$dev1m.boardPartNumber) 'GZRI-03405-102' -Msg 'Board Part Number 应取自同名 .txt'
    Assert-Equal ([int]$reg1m.backups.Count) 1
    $bk1m = @($reg1m.backups)[0]
    Assert-Equal ([string]$bk1m.file) $mig1Name
    Assert-Equal ([string]$bk1m.identityId) ([string]$dev1m.identityId)
    Assert-Equal ([string]$bk1m.serialAtBackup) 'RIR401GN0534A01'
    Assert-Equal ([int]$bk1m.deviceId) 9
    Assert-Equal ([string]$bk1m.deviceName) 'RISERA'
    Assert-Equal ([string]$bk1m.host) '192.168.1.2'
    # sidecar 字段齐全且与注册表一致
    $meta1Path = $mig1Bin + '.meta.json'
    Assert-Equal (Test-Path -LiteralPath $meta1Path -PathType Leaf) $true -Msg '-Apply 应写 <file>.meta.json'
    $meta1Bytes = [IO.File]::ReadAllBytes($meta1Path)
    Assert-Equal (@($meta1Bytes[0], $meta1Bytes[1], $meta1Bytes[2]) -join ',') '239,187,191' -Msg 'sidecar 应为 UTF-8 带 BOM'
    $meta1 = [IO.File]::ReadAllText($meta1Path, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([string]$meta1.identityId) ([string]$dev1m.identityId)
    Assert-Equal ([string]$meta1.serialAtBackup) 'RIR401GN0534A01'
    Assert-Equal ([int]$meta1.deviceId) 9
    Assert-Equal ([string]$meta1.deviceName) 'RISERA'
    Assert-Equal ([string]$meta1.host) '192.168.1.2'
    Assert-Equal ([string]$meta1.migratedAt -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$') $true -Msg 'sidecar.migratedAt 格式应为 yyyy-MM-ddTHH:mm:ss'
    $mig1Item = Get-Item -LiteralPath $mig1Bin
    Assert-Equal ([long]$meta1.length) ([long]$mig1Item.Length)
    Assert-Equal ([string]$meta1.lastWriteUtc) ([string]$mig1Item.LastWriteTimeUtc.Ticks)
    Assert-Equal (Test-Path -LiteralPath ([string]$apply1.reportPath) -PathType Leaf) $true
    $reportText1 = [IO.File]::ReadAllText([string]$apply1.reportPath, [Text.Encoding]::UTF8)
    Assert-Equal ([string]($reportText1 -like '*存量备份迁移*')) $true -Msg '报告应含标题'
    Assert-Equal ([string]($reportText1 -like ('*' + $mig1Name + '*'))) $true -Msg '报告应列出被迁移文件'
    # 不删不改名、镜像内容不变
    Assert-Equal (@($namesBefore1 | Where-Object { -not (Test-Path -LiteralPath (Join-Path $mig1 $_)) }).Count) 0 -Msg '迁移不得删除或改名任何既有文件'
    Assert-Equal ((@(Get-BinSignature -Dir $mig1) -join ';')) ($sigBefore1 -join ';') -Msg '.bin 内容与长度不应改变'
    # 幂等：再跑一次 -Apply
    $again1 = Invoke-FruIdentityMigration -BackupDirs @($mig1) -OnlineDevices $online1 -Apply
    Assert-Equal ([int]$again1.registered) 0 -Msg '重复 -Apply 不应重复登记'
    Assert-Equal ([int]$again1.skipped) 1 -Msg '重复 -Apply 应全部计入 skipped'
    $reg1mB = Read-RegistryJson -Dir $mig1
    Assert-Equal ([int]$reg1mB.backups.Count) 1 -Msg '重复 -Apply 不应重复追加 backups'
    Assert-Equal ([int]$reg1mB.devices.Count) 1 -Msg '重复 -Apply 不应新建身份'

    # ---- 25. 真实目录形态：同名 .txt 补 SN、.patched 产物不参与迁移 ----
    Write-Output '--- 25. 真实目录形态与 .patched 排除 ---'
    $mig2 = New-TempDir
    $null = New-TestFile -Dir $mig2 -Name 'FRU-192.168.1.2-dev9-20261214125305.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig2 -Name 'FRU-192.168.1.2-dev9-20261214125305.txt' -Text ($txtRisera + [Environment]::NewLine)
    $null = New-TestFile -Dir $mig2 -Name 'FRU-192.168.1.2-dev15-20261214125546.bin' -Bytes ([byte[]](1..16))
    $null = New-TestFile -Dir $mig2 -Name 'FRU-192.168.1.2-dev15-20261214125546.txt' -Text ($txtBmc + [Environment]::NewLine)
    $null = New-TestFile -Dir $mig2 -Name 'FRU-192.168.1.2-dev9-20261214125614.bin.patched.bin' -Bytes ([byte[]](1..8))
    $online2 = @(
        [pscustomobject]@{ id = 9; name = 'RISERA'; host = '192.168.1.2' },
        [pscustomobject]@{ id = 15; name = 'BMC'; host = '192.168.1.2' }
    )
    $dry2 = Invoke-FruIdentityMigration -BackupDirs @($mig2) -OnlineDevices $online2
    Assert-Equal ([int]$dry2.scanned) 2 -Msg '.patched.bin 不应计入扫描结果'
    Assert-Equal ([int]$dry2.registered) 2
    $apply2 = Invoke-FruIdentityMigration -BackupDirs @($mig2) -OnlineDevices $online2 -Apply
    Assert-Equal ([int]$apply2.registered) 2
    $reg2m = Read-RegistryJson -Dir $mig2
    Assert-Equal ([int]$reg2m.devices.Count) 2
    Assert-Equal ([int]$reg2m.backups.Count) 2
    $dev9m = $null
    $dev15m = $null
    foreach ($d in @($reg2m.devices)) {
        if ($null -eq $d) { continue }
        if ([int]$d.deviceId -eq 9) { $dev9m = $d }
        elseif ([int]$d.deviceId -eq 15) { $dev15m = $d }
    }
    Assert-Equal ([string]$dev9m.deviceName) 'RISERA'
    Assert-Equal ([string]$dev15m.deviceName) 'BMC'
    Assert-Equal ([string](@($dev9m.serials)[0].value)) 'RIR401GN0534A01'
    Assert-Equal ([string](@($dev15m.serials)[0].value)) 'CAR413GK0133B90'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig2 'FRU-192.168.1.2-dev9-20261214125614.bin.patched.bin.meta.json')) $false -Msg '.patched 产物不应生成 sidecar'
    Assert-Equal (@(Get-ChildItem -LiteralPath $mig2 -File -Filter '*.meta.json').Count) 2

    # ---- 26. 无信息 .bin → 未归属（不写 sidecar）----
    Write-Output '--- 26. 无信息 .bin 归入未归属 ---'
    $mig3 = New-TempDir
    $null = New-TestFile -Dir $mig3 -Name 'random.bin' -Bytes ([byte[]](9..16))
    $dry3 = Invoke-FruIdentityMigration -BackupDirs @($mig3)
    Assert-Equal ([int]$dry3.scanned) 1
    Assert-Equal ([int]$dry3.registered) 0
    Assert-Equal (@($dry3.unassigned).Count) 1 -Msg '无法识别命名的 .bin 应进未归属'
    Assert-Equal ([string](@($dry3.unassigned)[0].file)) 'random.bin'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string](@($dry3.unassigned)[0].reason))) $false -Msg '未归属条目应带中文原因'
    $apply3 = Invoke-FruIdentityMigration -BackupDirs @($mig3) -Apply
    Assert-Equal (@($apply3.unassigned).Count) 1
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig3 'random.bin.meta.json')) $false -Msg '未归属文件不得写 sidecar'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig3 'fru-identity.json')) $false -Msg '无登记项时不应写注册表'

    # ---- 27. 旧命名 FRU-<SN>-<ts>.bin → 设备 0（legacy）----
    Write-Output '--- 27. 旧命名 SN 备份归入设备 0（legacy）---'
    $mig4 = New-TempDir
    $null = New-TestFile -Dir $mig4 -Name 'FRU-SN-LEGACY-01-20261214120000.bin' -Bytes ([byte[]](1..8))
    $apply4 = Invoke-FruIdentityMigration -BackupDirs @($mig4) -Apply
    Assert-Equal ([int]$apply4.registered) 1
    $reg4m = Read-RegistryJson -Dir $mig4
    Assert-Equal ([int]$reg4m.devices.Count) 1
    $dev4m = @($reg4m.devices)[0]
    Assert-Equal ([bool]$dev4m.legacy) $true -Msg '旧命名迁移应标记 legacy'
    Assert-Equal ([int]$dev4m.deviceId) 0
    Assert-Equal ([string]$dev4m.deviceName) 'Builtin FRU Device'
    Assert-Equal ([string]$dev4m.lastHost) ''
    Assert-Equal ([string](@($dev4m.serials)[0].value)) 'SN-LEGACY-01'
    $bk4m = @($reg4m.backups)[0]
    Assert-Equal ([string]$bk4m.serialAtBackup) 'SN-LEGACY-01'
    Assert-Equal ([int]$bk4m.deviceId) 0
    Assert-Equal ([string]$bk4m.deviceName) 'Builtin FRU Device'
    $again4 = Invoke-FruIdentityMigration -BackupDirs @($mig4) -Apply
    Assert-Equal ([int]$again4.registered) 0
    Assert-Equal ([int]$again4.skipped) 1

    # ---- 28. 跨目录同 SN → 冲突且不登记（dry-run 也检测）----
    Write-Output '--- 28. 跨目录同 SN 冲突 ---'
    $mig5 = New-TempDir
    $mig6 = New-TempDir
    $null = New-TestFile -Dir $mig5 -Name 'FRU-10.0.0.10-dev9-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig5 -Name 'FRU-10.0.0.10-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $null = New-TestFile -Dir $mig6 -Name 'FRU-192.168.1.2-dev9-20261214130000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig6 -Name 'FRU-192.168.1.2-dev9-20261214130000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $dry5 = Invoke-FruIdentityMigration -BackupDirs @($mig5, $mig6)
    Assert-Equal ([int]$dry5.scanned) 2
    Assert-Equal (@($dry5.conflicts).Count) 1 -Msg '同一 SN 出现在两个目录应报冲突'
    Assert-Equal ([string](@($dry5.conflicts)[0].serial)) 'RIR401GN0534A01'
    Assert-Equal (@((@($dry5.conflicts)[0]).files).Count) 2 -Msg '冲突条目应列出涉及文件'
    Assert-Equal ([int]$dry5.registered) 0 -Msg '冲突文件不得登记'
    $apply5 = Invoke-FruIdentityMigration -BackupDirs @($mig5, $mig6) -Apply
    Assert-Equal (@($apply5.conflicts).Count) 1
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig5 'FRU-10.0.0.10-dev9-20261214120000.bin.meta.json')) $false -Msg '冲突文件不得写 sidecar'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig6 'FRU-192.168.1.2-dev9-20261214130000.bin.meta.json')) $false
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig5 'fru-identity.json')) $false -Msg '冲突时不登记，不写注册表'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig6 'fru-identity.json')) $false

    # ---- 29. -Action Migrate 子进程入口（-Json / -OutDir / 目录缺失）----
    Write-Output '--- 29. -Action Migrate 子进程入口 ---'
    $mig7 = New-TempDir
    $null = New-TestFile -Dir $mig7 -Name 'FRU-192.168.1.2-dev9-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig7 -Name 'FRU-192.168.1.2-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $cli7 = Invoke-IdentityCli -ArgList @('-Action', 'Migrate', '-BackupDir', $mig7, '-Json')
    Assert-Equal ([int]$cli7.ExitCode) 0 -Msg ('dry-run 迁移应成功退出，stderr：{0}' -f $cli7.StdErr)
    $json7 = ConvertFrom-CliJson -Text $cli7.StdOut
    Assert-Equal ([bool]$json7.success) $true
    Assert-Equal ([string]$json7.action) 'Migrate'
    Assert-Equal ([int]$json7.scanned) 1
    Assert-Equal ([int]$json7.registered) 1
    Assert-Equal ([int]$json7.skipped) 0
    Assert-Equal (@($json7.unassigned).Count) 0
    Assert-Equal (@($json7.conflicts).Count) 0
    Assert-Equal ([string]$json7.reportPath) ''
    Assert-Equal ([bool]$json7.apply) $false
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig7 'fru-identity.json')) $false -Msg 'CLI dry-run 不得写盘'
    # -Apply + -OutDir → result.json 落盘
    $out7 = New-TempDir
    $cli7b = Invoke-IdentityCli -ArgList @('-Action', 'Migrate', '-BackupDir', $mig7, '-Apply', '-Json', '-OutDir', $out7)
    Assert-Equal ([int]$cli7b.ExitCode) 0 -Msg ('-Apply 应成功退出，stderr：{0}' -f $cli7b.StdErr)
    $result7 = Join-Path $out7 'result.json'
    Assert-Equal (Test-Path -LiteralPath $result7 -PathType Leaf) $true -Msg '-OutDir 应生成 result.json'
    $json7b = [IO.File]::ReadAllText($result7, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([bool]$json7b.apply) $true
    Assert-Equal ([int]$json7b.registered) 1
    Assert-Equal (Test-Path -LiteralPath ([string]$json7b.reportPath) -PathType Leaf) $true -Msg '-Apply 应写迁移报告'
    # 逗号分隔多目录
    $mig8 = New-TempDir
    $null = New-TestFile -Dir $mig8 -Name 'FRU-SN-MULTI-01-20261214120000.bin' -Bytes ([byte[]](1..8))
    $cli7c = Invoke-IdentityCli -ArgList @('-Action', 'Migrate', '-BackupDir', ($mig7 + ',' + $mig8), '-Json')
    Assert-Equal ([int]$cli7c.ExitCode) 0 -Msg ('多目录应成功退出，stderr：{0}' -f $cli7c.StdErr)
    $json7c = ConvertFrom-CliJson -Text $cli7c.StdOut
    Assert-Equal ([int]$json7c.scanned) 2 -Msg '逗号分隔的多目录都应被扫描'
    # 目录全部不存在 → exit 1 + 中文 stderr
    $missing7 = Join-Path $mig7 'not-exists-dir'
    $cli7d = Invoke-IdentityCli -ArgList @('-Action', 'Migrate', '-BackupDir', $missing7, '-Json')
    Assert-Equal ([int]$cli7d.ExitCode) 1 -Msg '备份目录全部不存在时应 exit 1'
    Assert-Equal ([string]($cli7d.StdErr -like '*备份目录不存在*')) $true -Msg ('stderr 应含「备份目录不存在」，实际：{0}' -f $cli7d.StdErr)
    # 未指定 -BackupDir → exit 1
    $cli7e = Invoke-IdentityCli -ArgList @('-Action', 'Migrate', '-Json')
    Assert-Equal ([int]$cli7e.ExitCode) 1 -Msg '未指定 -BackupDir 应 exit 1'
    Assert-Equal ([string]($cli7e.StdErr -like '*未指定备份目录*')) $true -Msg ('stderr 应含「未指定备份目录」，实际：{0}' -f $cli7e.StdErr)

    # ---- 30. 迁移按 SN 复用现有身份（不因 Ruling-17 throw）----
    Write-Output '--- 30. 迁移按 SN 复用现有身份 ---'
    $mig9 = New-TempDir
    $preId9 = [string](Register-FruIdentityDevice -BackupDir $mig9 -Serial 'SN-REUSE-01' -DeviceId 15 -DeviceName 'PSU1' -Host '192.168.1.2')
    $null = New-TestFile -Dir $mig9 -Name 'FRU-SN-REUSE-01-dev9-RISERA-20261214120000.bin' -Bytes ([byte[]](1..8))
    $apply9 = Invoke-FruIdentityMigration -BackupDirs @($mig9) -Apply
    Assert-Equal ([int]$apply9.registered) 1 -Msg '同 SN 已登记（槽位不同）时应复用身份而不是 throw'
    $reg9m = Read-RegistryJson -Dir $mig9
    Assert-Equal ([int]$reg9m.devices.Count) 1 -Msg '不应新建身份'
    $bk9m = @($reg9m.backups)[0]
    Assert-Equal ([string]$bk9m.identityId) $preId9
    Assert-Equal ([int]$bk9m.deviceId) 15 -Msg '备份应跟随身份的设备号（不是文件名里的 9）'
    Assert-Equal ([string]$bk9m.deviceName) 'PSU1'
    $meta9m = [IO.File]::ReadAllText((Join-Path $mig9 'FRU-SN-REUSE-01-dev9-RISERA-20261214120000.bin.meta.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([string]$meta9m.identityId) $preId9
    Assert-Equal ([int]$meta9m.deviceId) 15

    # ---- 31. Ruling-25：迁移不写合成设备名，后续在线登记可自愈 ----
    Write-Output '--- 31. 迁移不写合成设备名（Ruling-25）---'
    $mig10 = New-TempDir
    $null = New-TestFile -Dir $mig10 -Name 'FRU-192.168.1.2-dev9-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig10 -Name 'FRU-192.168.1.2-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $apply10 = Invoke-FruIdentityMigration -BackupDirs @($mig10) -Apply
    Assert-Equal ([int]$apply10.registered) 1
    $reg10 = Read-RegistryJson -Dir $mig10
    $dev10 = @($reg10.devices)[0]
    Assert-Equal ([string]$dev10.deviceName) '' -Msg '设备名未知时不得写合成名（如 FRU 9）'
    Assert-Equal ([int]$dev10.deviceId) 9
    Assert-Equal ([bool]$dev10.legacy) $false
    $migId10 = [string]$dev10.identityId
    # 之后真实登记同 SN（带真实设备名）→ 不得 throw，复用同一身份并补填设备名（自愈）
    $threw10 = $false
    $liveId10 = ''
    try {
        $liveId10 = [string](Register-FruIdentityDevice -BackupDir $mig10 -Serial 'RIR401GN0534A01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2')
    } catch { $threw10 = $true }
    Assert-Equal $threw10 $false -Msg '迁移留下空设备名的身份应能在真实登记时自愈（不得 throw）'
    Assert-Equal $liveId10 $migId10 -Msg '真实登记应复用迁移时创建的身份'
    $reg10b = Read-RegistryJson -Dir $mig10
    Assert-Equal ([int]$reg10b.devices.Count) 1
    $dev10b = Get-DeviceEntry -Registry $reg10b -Id $migId10
    Assert-Equal ([string]$dev10b.deviceName) 'RISERA' -Msg '真实设备名应被补填'
    Assert-Equal (@($dev10b.serials).Count) 1 -Msg '自愈后 serials 仍只 1 条'
    Assert-Equal ([string]$dev10b.lastHost) '192.168.1.2'
    # 0 号设备仍用 Builtin FRU Device
    $mig11 = New-TempDir
    $null = New-TestFile -Dir $mig11 -Name 'FRU-SN-ZERO-01-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = Invoke-FruIdentityMigration -BackupDirs @($mig11) -Apply
    Assert-Equal ([string](@((Read-RegistryJson -Dir $mig11).devices)[0].deviceName)) 'Builtin FRU Device' -Msg '0 号设备仍用 Builtin FRU Device'

    # ---- 32. dry-run 真正零写盘：注册表损坏时不重建（-NoRepair）----
    Write-Output '--- 32. dry-run 只读（-NoRepair）---'
    $mig12 = New-TempDir
    $null = Register-FruIdentityDevice -BackupDir $mig12 -Serial 'SN-OLD-01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $null = Register-FruIdentityDevice -BackupDir $mig12 -Serial 'SN-NEW-01' -DeviceId 15 -DeviceName 'BMC' -Host '192.168.1.2'
    $null = New-TestFile -Dir $mig12 -Name 'FRU-SN-NEW-01-20261214120000.bin' -Bytes ([byte[]](1..8))
    $path12 = Join-Path $mig12 'fru-identity.json'
    Assert-Equal (Test-Path -LiteralPath ($path12 + '.bak') -PathType Leaf) $true -Msg '准备：应有 .bak'
    $corruptText12 = '{ "schemaVersion": 1, "devices": [ 坏掉的 JSON'
    [IO.File]::WriteAllText($path12, $corruptText12, (New-Object System.Text.UTF8Encoding($true)))
    $corruptBytes12 = [IO.File]::ReadAllBytes($path12)
    $read12 = Read-FruIdentityFile -BackupDir $mig12 -NoRepair
    Assert-Equal ([int]$read12.devices.Count) 1 -Msg '-NoRepair 应读 .bak 内容'
    Assert-Equal ([string]$read12.devices[0].currentSerial) 'SN-OLD-01'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$script:FruIdentityWarning)) $false -Msg '-NoRepair 仍应给出告警'
    Assert-Equal (@(Get-ChildItem -LiteralPath $mig12 -File -Filter 'fru-identity.json.corrupt-*').Count) 0 -Msg '-NoRepair 不得写 .corrupt-*'
    Assert-Equal ((@([IO.File]::ReadAllBytes($path12)) -join ',')) ($corruptBytes12 -join ',') -Msg '-NoRepair 不得改写主文件'
    $dry12 = Invoke-FruIdentityMigration -BackupDirs @($mig12)
    Assert-Equal ([int]$dry12.scanned) 1
    Assert-Equal ([int]$dry12.registered) 1 -Msg 'dry-run 仍应按 .bak 内容判定待登记'
    Assert-Equal (@(Get-ChildItem -LiteralPath $mig12 -File -Filter 'fru-identity.json.corrupt-*').Count) 0 -Msg 'dry-run 不得写 .corrupt-*'
    Assert-Equal ((@([IO.File]::ReadAllBytes($path12)) -join ',')) ($corruptBytes12 -join ',') -Msg 'dry-run 后主文件字节应保持不变'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $mig12 'FRU-SN-NEW-01-20261214120000.bin.meta.json')) $false -Msg 'dry-run 不得写 sidecar'

    # ---- 33. 已登记文件的 sidecar 补写（M-1）与刷新（M-2）----
    Write-Output '--- 33. sidecar 补写与刷新 ---'
    $mig13 = New-TempDir
    $mig13Bin = New-TestFile -Dir $mig13 -Name 'FRU-192.168.1.2-dev9-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig13 -Name 'FRU-192.168.1.2-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $null = Invoke-FruIdentityMigration -BackupDirs @($mig13) -Apply
    $meta13 = $mig13Bin + '.meta.json'
    Assert-Equal (Test-Path -LiteralPath $meta13 -PathType Leaf) $true
    Remove-Item -LiteralPath $meta13 -Force
    # a) 注册表已登记、sidecar 缺失 → 补写，计入 skipped，不改备份文件
    $sigBefore13 = @(Get-BinSignature -Dir $mig13)
    $res13 = Invoke-FruIdentityMigration -BackupDirs @($mig13) -Apply
    Assert-Equal ([int]$res13.registered) 0 -Msg '仅补写 sidecar 不应计入 registered'
    Assert-Equal ([int]$res13.skipped) 1
    Assert-Equal ([string]$res13.reportPath) '' -Msg '无新增时不写迁移报告（M-5）'
    Assert-Equal (Test-Path -LiteralPath $meta13 -PathType Leaf) $true -Msg '缺失的 sidecar 应被补写'
    $reg13 = Read-RegistryJson -Dir $mig13
    $meta13b = [IO.File]::ReadAllText($meta13, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([string]$meta13b.identityId) ([string](@($reg13.devices)[0].identityId)) -Msg '补写的 sidecar 应与注册表一致'
    Assert-Equal ([long]$meta13b.length) ([long](Get-Item -LiteralPath $mig13Bin).Length)
    Assert-Equal ((@(Get-BinSignature -Dir $mig13) -join ';')) ($sigBefore13 -join ';') -Msg '补写 sidecar 不得改动备份文件'
    # b) 文件被改过（长度/时间变化）→ 刷新 sidecar，计入 registered，注册表条目不变
    [IO.File]::WriteAllBytes($mig13Bin, [byte[]](1..12))
    (Get-Item -LiteralPath $mig13Bin).LastWriteTime = [datetime]'2026-12-14 23:00:00'
    $res13b = Invoke-FruIdentityMigration -BackupDirs @($mig13) -Apply
    Assert-Equal ([int]$res13b.registered) 1 -Msg '文件被改过应刷新 sidecar 并计入 registered'
    Assert-Equal ([int]$res13b.skipped) 0
    $meta13c = [IO.File]::ReadAllText($meta13, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([long]$meta13c.length) 12 -Msg 'sidecar.length 应刷新为当前长度'
    Assert-Equal ([string]$meta13c.lastWriteUtc) ([string]((Get-Item -LiteralPath $mig13Bin).LastWriteTimeUtc.Ticks))
    Assert-Equal ([int](Read-RegistryJson -Dir $mig13).backups.Count) 1 -Msg '刷新 sidecar 不应新增 backups 条目'

    # ---- 34. 幂等过滤先于冲突检测（同 SN 副本可收敛，M-3）----
    Write-Output '--- 34. 同 SN 副本登记后不再冲突 ---'
    $mig14 = New-TempDir
    $mig15 = New-TempDir
    $null = New-TestFile -Dir $mig14 -Name 'FRU-192.168.1.2-dev9-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig14 -Name 'FRU-192.168.1.2-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $null = Invoke-FruIdentityMigration -BackupDirs @($mig14) -Apply
    Copy-Item -LiteralPath (Join-Path $mig14 'FRU-192.168.1.2-dev9-20261214120000.bin') -Destination $mig15 -Force
    Copy-Item -LiteralPath (Join-Path $mig14 'FRU-192.168.1.2-dev9-20261214120000.txt') -Destination $mig15 -Force
    $res14 = Invoke-FruIdentityMigration -BackupDirs @($mig14, $mig15) -Apply
    Assert-Equal (@($res14.conflicts).Count) 0 -Msg '已登记副本不应再被判冲突'
    Assert-Equal ([int]$res14.skipped) 1 -Msg '目录 A 的已登记文件应计为 skipped'
    Assert-Equal ([int]$res14.registered) 1 -Msg '目录 B 的新副本应正常登记'
    Assert-Equal ([int](Read-RegistryJson -Dir $mig15).backups.Count) 1

    # ---- 35. -Legacy 只对新建身份生效（M-4）----
    Write-Output '--- 35. legacy 只对新建身份生效 ---'
    $mig16 = New-TempDir
    $liveId16 = [string](Register-FruIdentityDevice -BackupDir $mig16 -Serial 'SN-LIVE-01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2')
    $null = New-TestFile -Dir $mig16 -Name 'FRU-SN-LIVE-01-20261214120000.bin' -Bytes ([byte[]](1..8))
    $res16 = Invoke-FruIdentityMigration -BackupDirs @($mig16) -Apply
    Assert-Equal ([int]$res16.registered) 1
    $reg16 = Read-RegistryJson -Dir $mig16
    $dev16 = Get-DeviceEntry -Registry $reg16 -Id $liveId16
    Assert-Equal ([bool]$dev16.legacy) $false -Msg '既有在用身份不得被迁移标成 legacy'
    Assert-Equal ([string]$dev16.deviceName) 'RISERA' -Msg '既有身份的槽位信息不应被改动'
    Assert-Equal ([int]$dev16.deviceId) 9
    Assert-Equal ([int]$reg16.backups.Count) 1 -Msg '旧格式文件仍应登记 backups[]'
    # Register 直接带 -Legacy 命中既有身份同样不得置 true
    $same16 = [string](Register-FruIdentityDevice -BackupDir $mig16 -Serial 'SN-LIVE-01' -DeviceId 9 -DeviceName 'RISERA' -Legacy)
    Assert-Equal $same16 $liveId16
    Assert-Equal ([bool](Get-DeviceEntry -Registry (Read-RegistryJson -Dir $mig16) -Id $liveId16).legacy) $false -Msg '-Legacy 命中既有身份不得置 true'
    # 新建身份仍按 -Legacy 置 true
    $mig17 = New-TempDir
    $null = New-TestFile -Dir $mig17 -Name 'FRU-SN-NEWLEG-01-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = Invoke-FruIdentityMigration -BackupDirs @($mig17) -Apply
    Assert-Equal ([bool](@((Read-RegistryJson -Dir $mig17).devices)[0].legacy)) $true -Msg '旧格式新建身份仍应标记 legacy'

    # ---- 36. N-1 报告覆盖冲突/未归属；N-2 sidecar 同步设备名；CLI 契约护栏 ----
    Write-Output '--- 36. 报告覆盖冲突/未归属 与 sidecar 设备名同步 ---'
    # a) 未归属也要留档：只有 random.bin 时 -Apply 仍生成报告，且报告含原因
    $mig18 = New-TempDir
    $null = New-TestFile -Dir $mig18 -Name 'random.bin' -Bytes ([byte[]](9..16))
    $res18 = Invoke-FruIdentityMigration -BackupDirs @($mig18) -Apply
    Assert-Equal ([int]$res18.registered) 0
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$res18.reportPath)) $false -Msg '未归属场景也应写报告（N-1）'
    Assert-Equal (Test-Path -LiteralPath ([string]$res18.reportPath) -PathType Leaf) $true
    $report18 = [IO.File]::ReadAllText([string]$res18.reportPath, [Text.Encoding]::UTF8)
    Assert-Equal ([string]($report18 -like '*未归属清单*')) $true -Msg '报告应含未归属清单'
    Assert-Equal ([string]($report18 -like '*random.bin*')) $true -Msg '报告应列出未归属文件'
    Assert-Equal ([string]($report18 -like '*无法自动归属*')) $true -Msg '报告应写明未归属原因'
    # b) 冲突也要留档
    $mig19 = New-TempDir
    $mig20 = New-TempDir
    $null = New-TestFile -Dir $mig19 -Name 'FRU-10.0.0.10-dev9-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig19 -Name 'FRU-10.0.0.10-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $null = New-TestFile -Dir $mig20 -Name 'FRU-192.168.1.2-dev9-20261214130000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig20 -Name 'FRU-192.168.1.2-dev9-20261214130000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $res19 = Invoke-FruIdentityMigration -BackupDirs @($mig19, $mig20) -Apply
    Assert-Equal (@($res19.conflicts).Count) 1
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$res19.reportPath)) $false -Msg '冲突场景也应写报告（N-1）'
    $report19 = [IO.File]::ReadAllText([string]$res19.reportPath, [Text.Encoding]::UTF8)
    Assert-Equal ([string]($report19 -like '*冲突清单*')) $true -Msg '报告应含冲突清单'
    Assert-Equal ([string]($report19 -like '*RIR401GN0534A01*')) $true -Msg '报告应写明冲突序列号'
    Assert-Equal ([string]($report19 -like '*FRU-10.0.0.10-dev9-20261214120000.bin*')) $true -Msg '报告应列出冲突文件'
    # c) N-2：迁移（设备名未知）→ 真实登记补名 → 再 -Apply 应把 sidecar 的 deviceName 同步为 RISERA
    $mig21 = New-TempDir
    $mig21Bin = New-TestFile -Dir $mig21 -Name 'FRU-192.168.1.2-dev9-20261214120000.bin' -Bytes ([byte[]](1..8))
    $null = New-TestFile -Dir $mig21 -Name 'FRU-192.168.1.2-dev9-20261214120000.txt' -Text ($txtRisera + [Environment]::NewLine)
    $null = Invoke-FruIdentityMigration -BackupDirs @($mig21) -Apply
    $meta21 = $mig21Bin + '.meta.json'
    $meta21Before = [IO.File]::ReadAllText($meta21, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([string]$meta21Before.deviceName) '' -Msg '准备：迁移时设备名未知，sidecar 应为空'
    $null = Register-FruIdentityDevice -BackupDir $mig21 -Serial 'RIR401GN0534A01' -DeviceId 9 -DeviceName 'RISERA' -Host '192.168.1.2'
    $idBefore21 = [string](@((Read-RegistryJson -Dir $mig21).devices)[0].identityId)
    $res21 = Invoke-FruIdentityMigration -BackupDirs @($mig21) -Apply
    Assert-Equal ([int]$res21.skipped) 1 -Msg '设备名同步应归入 skipped（N-2）'
    Assert-Equal ([int]$res21.registered) 0
    $meta21After = [IO.File]::ReadAllText($meta21, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert-Equal ([string]$meta21After.deviceName) 'RISERA' -Msg 'sidecar 应同步身份的最新设备名'
    Assert-Equal ([int]$meta21After.deviceId) 9
    Assert-Equal ([string]$meta21After.identityId) $idBefore21
    $reg21 = Read-RegistryJson -Dir $mig21
    Assert-Equal ([int]$reg21.backups.Count) 1 -Msg '注册表条目不应变化'
    Assert-Equal ([string](@($reg21.devices)[0].deviceName)) 'RISERA'
    # 再跑一次完全幂等：无新增/冲突/未归属 → 不写报告
    $res21b = Invoke-FruIdentityMigration -BackupDirs @($mig21) -Apply
    Assert-Equal ([int]$res21b.skipped) 1
    Assert-Equal ([string]$res21b.reportPath) '' -Msg '完全幂等重跑不应堆积报告'
    # d) -OutDir 无法创建时：result.json 写失败不得改变退出码（M-6 护栏）。
    #    注意：迁移报告写在首个备份目录、与 -OutDir 无关，故 reportPath 仍非空（按现有实现断言实际行为）。
    $mig22 = New-TempDir
    $null = New-TestFile -Dir $mig22 -Name 'FRU-SN-OUTDIR-01-20261214120000.bin' -Bytes ([byte[]](1..8))
    $blocker36 = New-TestFile -Dir $mig22 -Name 'outdir-blocker.txt' -Text 'x'
    $badOut36 = Join-Path $blocker36 'sub'
    $cli36 = Invoke-IdentityCli -ArgList @('-Action', 'Migrate', '-BackupDir', $mig22, '-Apply', '-Json', '-OutDir', $badOut36)
    Assert-Equal ([int]$cli36.ExitCode) 0 -Msg ('-OutDir 不可写不得改变退出码，stderr：{0}' -f $cli36.StdErr)
    $json36 = ConvertFrom-CliJson -Text $cli36.StdOut
    Assert-Equal ([bool]$json36.success) $true
    Assert-Equal (Test-Path -LiteralPath $badOut36) $false -Msg '无法创建的 -OutDir 不应被创建'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$json36.reportPath)) $false -Msg '报告落在备份目录，与 -OutDir 无关'
    # e) -BackupDir 目录不存在 + -Json：stdout 仍可解析且 success=false、reason 非空
    $cli37 = Invoke-IdentityCli -ArgList @('-Action', 'Migrate', '-BackupDir', (Join-Path $mig22 'no-such-dir'), '-Json')
    Assert-Equal ([int]$cli37.ExitCode) 1
    $json37 = ConvertFrom-CliJson -Text $cli37.StdOut
    Assert-Equal ([bool]$json37.success) $false -Msg '目录不存在应返回 success=false'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$json37.reason)) $false -Msg '失败时应带 reason'
    Assert-Equal ([string]($json37.reason -like '*备份目录不存在*')) $true -Msg 'reason 应说明目录不存在'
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
