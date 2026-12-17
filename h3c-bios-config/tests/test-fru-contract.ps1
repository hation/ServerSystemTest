# tests/test-fru-contract.ps1
# Task 1 契约测试：GUI 契约补丁（-Yes / -OutDir / -BackupFile + progress.jsonl / result.json / 报告落盘）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-contract.ps1
#
# 覆盖（简报 Step 1 六条 + 附加）：
#   1. -Yes 且密码缺失 → 输出明确认证/连接错误（v1.1：空 Pass 放行进 Connect-HDM 后失败）并 exit 1，不出现挂起（带超时检测）
#   2. 脚本文件首 3 字节 EF BB BF（UTF-8 BOM）
#   3. 打码正则：(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+) → ${1}***（引号/无引号两种样本）
#   4. param 块含 -Yes / -OutDir / -BackupFile
#   5. Show 带 -OutDir（mock）→ fru-<ts>.json / fru-<ts>.txt / progress.jsonl / result.json 且 success=true
#   6. Set 带 -BackupFile（mock，改 asset_tag）→ 备份文件为扁平 API 键 JSON（含 host、sn 字段 +
#      serialAtBackup/deviceId/deviceName/identityId 身份元数据），result verify=passed，备份可被 -JsonFile
#      消费完成恢复（action=Restore）
#   7. 跨主机恢复被拒绝（Bmc mock + JsonFile host 不一致 → exit 1 且含"禁止跨主机恢复"）
#   8. SN 不匹配恢复被拒绝（host 一致但 SN 不同且无 identityId，旧格式仍按 SN 硬校验 → exit 1 且含"产品序列号"）
#   9. -JsonFile 携带其它设备的 identityId → 拒绝恢复（exit 1 且含"备份属于其它设备"），设备未被写入
#  10. 身份按「槽位+归一化主机」命中当前设备、sn 为旧值 → 允许恢复（sn 降级为告警，不阻断）
# 另验证：失败路径（无密码）也写 result.json（success=false）——全退出路径必写 result.json 硬性要求。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')

$MockBase = Get-TestMockBase
$script:rootDir = Split-Path -Parent $script:testRoot
$script:fruScript = Join-Path $script:rootDir 'scripts\H3C-FRU.ps1'

# 以子进程运行入口脚本，返回 {ExitCode, Output}
function Invoke-FruScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:fruScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 带超时的子进程调用（检测挂起；用于 -Yes 无密码场景）。
# 注：Start-Process -PassThru 在 PS5.1 下 ExitCode 属性为空，改用 ProcessStartInfo 直连取真实退出码。
function Invoke-FruScriptTimed {
    param([string[]]$ArgList, [int]$TimeoutSec = 60)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:fruScript) + $ArgList) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    try {
        if (-not $p.WaitForExit($TimeoutSec * 1000)) {
            try { $p.Kill() } catch { }
            throw ("子进程在 {0} 秒内未退出（疑似挂起）：{1}" -f $TimeoutSec, $psi.Arguments)
        }
        $out = ''
        if ($null -ne $p.StandardOutput) { $out += $p.StandardOutput.ReadToEnd() }
        if ($null -ne $p.StandardError) { $out += $p.StandardError.ReadToEnd() }
        return [pscustomobject]@{ ExitCode = $p.ExitCode; Output = $out }
    } finally {
        $p.Dispose()
    }
}

# 写一份最小身份注册表（<Dir>\fru-identity.json，schemaVersion=1），模拟「该目录已登记过一台设备」
function Write-TestIdentityRegistry {
    param([string]$Dir, [string]$IdentityId, [string]$Serial, [int]$DeviceId, [string]$DeviceName, [string]$HostName = '')
    $entry = @{
        identityId      = $IdentityId
        serials         = @(@{ value = $Serial; firstSeen = '2026-12-14T12:00:00' })
        currentSerial   = $Serial
        deviceId        = $DeviceId
        deviceName      = $DeviceName
        boardPartNumber = ''
        lastHost        = $HostName
        legacy          = $false
    }
    $reg = @{ schemaVersion = 1; devices = @($entry); backups = @() }
    [IO.File]::WriteAllText((Join-Path $Dir 'fru-identity.json'), ($reg | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
}

# ==== 1. 脚本文件首 3 字节 UTF-8 BOM ====
$bytes = [IO.File]::ReadAllBytes($script:fruScript)
Assert-Equal ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) $true -Msg '脚本文件首 3 字节应为 EF BB BF（UTF-8 BOM）'

# ==== 2. param 块含 -Yes / -OutDir / -BackupFile ====
$scriptText = [IO.File]::ReadAllText($script:fruScript, [Text.Encoding]::UTF8)
$m = [regex]::Match($scriptText, '(?s)param\((?<body>.*?)\r?\n\)')
Assert-Equal $m.Success $true -Msg '脚本应包含 param 块'
$paramBody = $m.Groups['body'].Value
Assert-Equal ($paramBody -match '\[switch\]\$Yes') $true -Msg 'param 块应含 [switch]$Yes'
Assert-Equal ($paramBody -match '\[string\]\$OutDir') $true -Msg 'param 块应含 [string]$OutDir'
Assert-Equal ($paramBody -match '\[string\]\$BackupFile') $true -Msg 'param 块应含 [string]$BackupFile'

# ==== 3. 打码正则（GUI 三处共用）：(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+) → ${1}*** ====
$maskPattern = "(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+)"
$maskedQuoted = ('... -Pass ''a b c'' -Action Show' -replace $maskPattern, '${1}***')
Assert-Equal ($maskedQuoted -match 'a b c') $false -Msg '带引号密码打码后不应泄漏'
Assert-Equal ($maskedQuoted -match '-Pass \*\*\*') $true -Msg "带引号密码打码后应为 -Pass ***（实际：$maskedQuoted）"
$maskedPlain = ('... -Pass secret123 -Action Show' -replace $maskPattern, '${1}***')
Assert-Equal ($maskedPlain -match 'secret123') $false -Msg '无引号密码打码后不应泄漏'
Assert-Equal ($maskedPlain -match '-Pass \*\*\*') $true -Msg "无引号密码打码后应为 -Pass ***（实际：$maskedPlain）"

# ==== 4. -Yes 且密码缺失 → 报错不挂起，exit 1；失败路径也写 result.json ====
# v1.1（fix round 1）：密码门禁已删、Connect-HDM 的 $Pass 加 [AllowEmptyString()]，空 Pass 放行进入
# Connect-HDM 函数体 → Basic 探测失败报错（离线目标不可达 →"HDM 连接失败"；可达但拒绝空凭据 →
# "认证失败"）。v1.0 的"密码不能为空"本地门禁消息不再出现，属 v1.1 行为变化的必然结果。
$noPassFile = Join-Path $env:TEMP ('no-such-passwords-' + [guid]::NewGuid().ToString('N') + '.json')
$outDirFail = Join-Path $env:TEMP ('fru-fail-out-' + [guid]::NewGuid().ToString('N'))
try {
    # -PasswordFile 指向不存在的路径：显式绕开仓库根 passwords.json，否则测不到"密码缺失"分支
    $r = Invoke-FruScriptTimed @('-Base', 'https://127.0.0.1:1', '-User', 'admin', '-PasswordFile', $noPassFile, '-Action', 'Show', '-Yes', '-OutDir', $outDirFail) -TimeoutSec 60
    Assert-Equal $r.ExitCode 1 -Msg "无密码 + -Yes 应 exit 1（输出：$($r.Output)）"
    Assert-Equal ($r.Output -match '认证失败|HDM 连接失败') $true -Msg "无密码 + -Yes 输出应含明确认证/连接错误（输出：$($r.Output)）"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDirFail 'result.json')) $true -Msg '失败路径也应写 result.json'
    $result = Get-Content -LiteralPath (Join-Path $outDirFail 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $false -Msg '失败路径 result.success 应为 false'
    $progress = @(Get-Content -LiteralPath (Join-Path $outDirFail 'progress.jsonl') -Encoding UTF8)
    # 只取 stage 行：progress.jsonl 现在也会追加 {"type":"timer"} 耗时行（T1.1），不参与阶段序列断言
    $stages = @($progress | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.type -eq 'stage' } | ForEach-Object { $_.data.stage })
    Assert-Equal ($stages -join ',') 'connect' -Msg "失败路径 progress 至少应含 connect（实际：$($stages -join ',')）"
} finally {
    Remove-Item -Force -LiteralPath $noPassFile -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $outDirFail -ErrorAction SilentlyContinue
}

# ==== 5. Show 带 -OutDir：报告 + progress + result ====
Start-Mock -AuthMode Basic
$outDirShow = Join-Path $env:TEMP ('fru-show-out-' + [guid]::NewGuid().ToString('N'))
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-OutDir', $outDirShow)
    Assert-Equal $r.ExitCode 0 -Msg "Show -OutDir 子进程退出码（输出：$($r.Output)）"
    $jsonFiles = @(Get-ChildItem -LiteralPath $outDirShow -Filter 'fru-*.json' -File)
    $txtFiles = @(Get-ChildItem -LiteralPath $outDirShow -Filter 'fru-*.txt' -File)
    Assert-Equal $jsonFiles.Count 1 -Msg 'Show -OutDir 应生成 1 个 fru-<ts>.json'
    Assert-Equal $txtFiles.Count 1 -Msg 'Show -OutDir 应生成 1 个 fru-<ts>.txt'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDirShow 'progress.jsonl')) $true -Msg 'Show 应生成 progress.jsonl'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDirShow 'result.json')) $true -Msg 'Show 应生成 result.json'

    $result = Get-Content -LiteralPath (Join-Path $outDirShow 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true -Msg 'Show result.success 应为 true'
    Assert-Equal $result.action 'Show' -Msg 'Show result.action'
    Assert-Equal $result.mode 'Web' -Msg "Show result.mode（Legacy mock 应为 Web，实际：$($result.mode)）"
    Assert-Equal $result.vendor 'H3C' -Msg "Show result.vendor（Legacy mock 应为 H3C，实际：$($result.vendor)）"
    Assert-Equal (@($result.writable).Count) 13 -Msg "Show result.writable 应为 13 个字段（实际：$( @($result.writable).Count )）"
    Assert-Equal (@($result.fields).Count) 13 -Msg "Show result.fields 应为 13 项（实际：$( @($result.fields).Count )）"

    $jsonReport = Get-Content -LiteralPath $jsonFiles[0].FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal (@($jsonReport).Count) 1 -Msg 'fru-<ts>.json 应为设备数组'
    $txtReport = [IO.File]::ReadAllText($txtFiles[0].FullName)
    Assert-Equal ($txtReport -match '=== FRU 信息') $true -Msg 'fru-<ts>.txt 应含 FRU 报告文本'

    $progress = @(Get-Content -LiteralPath (Join-Path $outDirShow 'progress.jsonl') -Encoding UTF8)
    # 同上：timer 行不参与阶段序列断言
    $stages = @($progress | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.type -eq 'stage' } | ForEach-Object { $_.data.stage })
    Assert-Equal ($stages -join ',') 'connect,query,done' -Msg "Show progress 阶段应为 connect,query,done（实际：$($stages -join ',')）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirShow -ErrorAction SilentlyContinue
}

# ==== 6. Set 带 -BackupFile：备份文件 + result + 恢复往返 ====
Start-Mock -AuthMode Basic
$outDirSet = Join-Path $env:TEMP ('fru-set-out-' + [guid]::NewGuid().ToString('N'))
$outDirRestore = Join-Path $env:TEMP ('fru-restore-out-' + [guid]::NewGuid().ToString('N'))
# 备份文件与身份注册表同目录（恢复时按备份文件所在目录查身份链），避免污染 %TEMP% 根
$backupDirSet = Join-Path $env:TEMP ('fru-set-backup-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $backupDirSet -Force | Out-Null
$backupFile = Join-Path $backupDirSet 'fru-backup.json'
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-Set', 'asset_tag=MOCK-ASSET-2', '-Force', '-Yes', '-OutDir', $outDirSet, '-BackupFile', $backupFile)
    Assert-Equal $r.ExitCode 0 -Msg "Set -BackupFile 子进程退出码（输出：$($r.Output)）"
    Assert-Equal (Test-Path -LiteralPath $backupFile) $true -Msg 'Set 应生成备份文件'

    # 备份 = 当前可写字段现值的扁平 API 键 JSON + host（规范化主机名）+ sn（产品序列号）
    $backup = Get-Content -LiteralPath $backupFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([string]$backup.asset_tag_string) 'MOCK-ASSET' -Msg '备份应含 asset_tag_string 当前值'
    Assert-Equal ([string]$backup.serial_number_string) 'MOCK-SN-0' -Msg '备份应含 serial_number_string 当前值'
    Assert-Equal ([string]$backup.host) ([uri]$MockBase).Authority -Msg "备份应含规范化 host（实际：$($backup.host)）"
    Assert-Equal ([string]$backup.sn) 'MOCK-SN-0' -Msg '备份应含 sn 字段（当前设备 SN）'
    # 身份链元数据（spec §5.6.2）：serialAtBackup/deviceId/deviceName/identityId
    Assert-Equal ([string]$backup.serialAtBackup) 'MOCK-SN-0' -Msg '备份应含 serialAtBackup（备份时 SN）'
    Assert-Equal ([int]$backup.deviceId) 0 -Msg '备份应含 deviceId（当前设备号）'
    Assert-Equal ([string]$backup.deviceName) 'System Board' -Msg "备份应含 deviceName（实际：$($backup.deviceName)）"
    Assert-Equal ([bool](-not [string]::IsNullOrWhiteSpace([string]$backup.identityId))) $true -Msg '备份应含非空 identityId（身份链已登记）'
    $regSet = Get-Content -LiteralPath (Join-Path $backupDirSet 'fru-identity.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $regSetIds = @($regSet.devices | ForEach-Object { [string]$_.identityId })
    Assert-Equal ($regSetIds -contains [string]$backup.identityId) $true -Msg '备份 identityId 应能在同目录 fru-identity.json 的 devices 找到'
    $regSetDev = @($regSet.devices | Where-Object { [string]$_.identityId -eq [string]$backup.identityId })
    Assert-Equal ([string]$regSetDev[0].lastHost) '127.0.0.1' -Msg "注册表 lastHost 应为归一化主机（去端口，Ruling-36，实际：$($regSetDev[0].lastHost)）"

    $result = Get-Content -LiteralPath (Join-Path $outDirSet 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true -Msg 'Set result.success'
    Assert-Equal $result.verify 'passed' -Msg 'Set result.verify'
    Assert-Equal $result.action 'Set' -Msg 'Set result.action'
    Assert-Equal (@($result.written).Count) 1 -Msg "Set result.written 应 1 项（实际：$( @($result.written).Count )）"
    Assert-Equal $result.written[0].key 'asset_tag' -Msg 'Set written[0].key'
    Assert-Equal $result.written[0].old 'MOCK-ASSET' -Msg 'Set written[0].old'
    Assert-Equal $result.written[0].new 'MOCK-ASSET-2' -Msg 'Set written[0].new'
    Assert-Equal ([string]$result.backupFile) ([IO.Path]::GetFullPath($backupFile)) -Msg 'result.backupFile 应为绝对路径'

    $progress = @(Get-Content -LiteralPath (Join-Path $outDirSet 'progress.jsonl') -Encoding UTF8)
    # 同上：timer 行不参与阶段序列断言
    $stages = @($progress | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.type -eq 'stage' } | ForEach-Object { $_.data.stage })
    Assert-Equal ($stages -join ',') 'connect,query,backup,write,verify,done' -Msg "Set progress 阶段顺序（实际：$($stages -join ',')）"

    # 恢复往返：备份文件（host 一致）经 -JsonFile 消费，写回原值并 verify=passed、action=Restore
    $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                             '-JsonFile', $backupFile, '-Force', '-Yes', '-OutDir', $outDirRestore)
    Assert-Equal $r2.ExitCode 0 -Msg "Restore（-JsonFile 备份）子进程退出码（输出：$($r2.Output)）"
    $result2 = Get-Content -LiteralPath (Join-Path $outDirRestore 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result2.action 'Restore' -Msg 'Restore result.action 应为 Restore'
    Assert-Equal $result2.verify 'passed' -Msg 'Restore result.verify'
    Assert-Equal $result2.success $true -Msg 'Restore result.success'
    Assert-Equal $result2.written[0].new 'MOCK-ASSET' -Msg 'Restore 应写回 MOCK-ASSET'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirSet, $outDirRestore, $backupDirSet -ErrorAction SilentlyContinue
    Remove-Item -Force -LiteralPath $backupFile -ErrorAction SilentlyContinue
}

# ==== 7. 跨主机恢复被拒绝（Bmc mock + JsonFile host 不一致） ====
Start-Mock -AuthMode Basic -FruGen Bmc
$outDirXHost = Join-Path $env:TEMP ('fru-xhost-out-' + [guid]::NewGuid().ToString('N'))
$xHostBackup = Join-Path $env:TEMP ('fru-xhost-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    # 备份文件 host 指向另一台 HDM（协议前缀/尾斜杠均可，规范化后不一致）
    [IO.File]::WriteAllText($xHostBackup, '{"asset_tag_string":"ASSET-OTHER","host":"https://10.0.0.99/"}', (New-Object System.Text.UTF8Encoding($true)))
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-JsonFile', $xHostBackup, '-Force', '-Yes', '-OutDir', $outDirXHost)
    Assert-Equal $r.ExitCode 1 -Msg "跨主机恢复应 exit 1（输出：$($r.Output)）"
    Assert-Equal ($r.Output -match '禁止跨主机恢复') $true -Msg "跨主机恢复输出应含'禁止跨主机恢复'（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDirXHost 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $false -Msg '跨主机恢复 result.success 应为 false'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirXHost -ErrorAction SilentlyContinue
    Remove-Item -Force -LiteralPath $xHostBackup -ErrorAction SilentlyContinue
}

# ==== 8. SN 不匹配恢复被拒绝（host 一致但 SN 不同，IP 复用场景） ====
Start-Mock -AuthMode Basic
$outDirSn = Join-Path $env:TEMP ('fru-sn-out-' + [guid]::NewGuid().ToString('N'))
$snBackup = Join-Path $env:TEMP ('fru-sn-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    [IO.File]::WriteAllText($snBackup, '{"sn":"SN-OTHER","asset_tag_string":"ASSET-X"}', (New-Object System.Text.UTF8Encoding($true)))
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-JsonFile', $snBackup, '-Force', '-Yes', '-OutDir', $outDirSn)
    Assert-Equal $r.ExitCode 1 -Msg "SN 不匹配恢复应 exit 1（输出：$($r.Output)）"
    Assert-Equal ($r.Output -match '产品序列号') $true -Msg "SN 不匹配恢复输出应含'产品序列号'（输出：$($r.Output)）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirSn -ErrorAction SilentlyContinue
    Remove-Item -Force -LiteralPath $snBackup -ErrorAction SilentlyContinue
}

# ==== 9. -JsonFile 携带其它设备的 identityId → 拒绝恢复，设备未被写入 ====
Write-Output '=== 9. 其它身份的 identityId → 拒绝恢复 ==='
Start-Mock -AuthMode Basic
$dirOther = Join-Path $env:TEMP ('fru-other-id-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dirOther -Force | Out-Null
$outDirOther = Join-Path $env:TEMP ('fru-other-id-out-' + [guid]::NewGuid().ToString('N'))
$outDirCheck = Join-Path $env:TEMP ('fru-other-id-check-' + [guid]::NewGuid().ToString('N'))
$otherJson = Join-Path $dirOther 'other-backup.json'
try {
    $otherId = '11111111-1111-1111-1111-111111111111'
    Write-TestIdentityRegistry -Dir $dirOther -IdentityId $otherId -Serial 'SN-OTHER-BOARD' -DeviceId 15 -DeviceName 'PSU1'
    $otherPayload = @{ identityId = $otherId; sn = 'MOCK-SN-0'; asset_tag_string = 'ASSET-FROM-OTHER' } | ConvertTo-Json -Compress
    [IO.File]::WriteAllText($otherJson, $otherPayload, (New-Object System.Text.UTF8Encoding($true)))
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-JsonFile', $otherJson, '-Force', '-Yes', '-OutDir', $outDirOther)
    Assert-Equal $r.ExitCode 1 -Msg ("其它身份恢复应 exit 1（输出：$($r.Output)）")
    Assert-Equal ($r.Output -match '备份属于其它设备') $true -Msg ("输出应含「备份属于其它设备」（输出：$($r.Output)）")
    $resultOther = Get-Content -LiteralPath (Join-Path $outDirOther 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $resultOther.success $false -Msg '其它身份恢复 result.success 应为 false'
    # 设备未被写：回读 asset_tag 仍为 mock 初值
    $rc = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                             '-Yes', '-OutDir', $outDirCheck)
    Assert-Equal $rc.ExitCode 0 -Msg ("拒绝后回读 Show 应成功（输出：$($rc.Output)）")
    $checkBody = Get-Content -LiteralPath (Join-Path $outDirCheck 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $assetNow = ''
    foreach ($f in @($checkBody.fields)) { if ([string]$f.key -eq 'asset_tag') { $assetNow = [string]$f.value } }
    Assert-Equal $assetNow 'MOCK-ASSET' -Msg ("拒绝恢复时设备 asset_tag 不应被写（实际：$assetNow）")
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $dirOther, $outDirOther, $outDirCheck -ErrorAction SilentlyContinue
}

# ==== 10. 身份按槽位+归一化主机命中当前设备、sn 为旧值 → 允许恢复（sn 降级为告警） ====
Write-Output '=== 10. 槽位身份命中 + sn 不一致 → 允许恢复 ==='
Start-Mock -AuthMode Basic
$dirCur = Join-Path $env:TEMP ('fru-cur-id-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dirCur -Force | Out-Null
$outDirCur = Join-Path $env:TEMP ('fru-cur-id-out-' + [guid]::NewGuid().ToString('N'))
$curJson = Join-Path $dirCur 'current-backup.json'
try {
    $curId = '22222222-2222-2222-2222-222222222222'
    # 注册表只记主机（无端口）且 SN 与当前设备不同：只能靠「设备号+设备名+归一化主机」槽位兜底命中，
    # 以此验证恢复侧传给身份库的主机已去端口（Ruling-36）
    Write-TestIdentityRegistry -Dir $dirCur -IdentityId $curId -Serial 'SN-NOT-CURRENT' -DeviceId 0 -DeviceName 'System Board' -HostName '127.0.0.1'
    $curPayload = @{ identityId = $curId; sn = 'SN-OLD-DIFF'; host = ([uri]$MockBase).Authority; asset_tag_string = 'ASSET-IDENTITY-OK' } | ConvertTo-Json -Compress
    [IO.File]::WriteAllText($curJson, $curPayload, (New-Object System.Text.UTF8Encoding($true)))
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-JsonFile', $curJson, '-Force', '-Yes', '-OutDir', $outDirCur)
    Assert-Equal $r.ExitCode 0 -Msg ("槽位身份命中时应允许恢复（输出：$($r.Output)）")
    Assert-Equal ($r.Output -match '序列号') $true -Msg ("sn 不一致应输出中文告警但不失败（输出：$($r.Output)）")
    $resultCur = Get-Content -LiteralPath (Join-Path $outDirCur 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $resultCur.success $true -Msg '身份一致恢复 result.success 应为 true'
    Assert-Equal $resultCur.action 'Restore' -Msg '身份一致恢复 result.action 应为 Restore'
    Assert-Equal $resultCur.verify 'passed' -Msg '身份一致恢复 result.verify 应为 passed'
    Assert-Equal $resultCur.written[0].new 'ASSET-IDENTITY-OK' -Msg '身份一致恢复应写回备份里的 asset_tag'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $dirCur, $outDirCur -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-fru-contract.ps1 全部通过'
