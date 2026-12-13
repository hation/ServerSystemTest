# tests/test-check.ps1
# Task 6 测试：只读核对脚本 H3C-CheckAll.ps1（全流程 + 判定分支），走 Mock
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-check.ps1
#
# 注意：脚本以子进程方式运行（powershell -File），避免 param 块与测试脚本冲突；
#       -Base/-User/-Pass 一律显式传参；断言基于 Mock LogFile / CSV / 子进程输出。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:checkScript = Join-Path $script:rootDir 'scripts\H3C-CheckAll.ps1'
$script:manifestPath = Join-Path $script:rootDir 'scripts\bios-targets.json'
$script:targetPath = Join-Path $script:rootDir 'scripts\bios-profiles\xorcore.targets.default.json'
$MockBase = Get-TestMockBase

# 以子进程运行核对脚本，返回 {ExitCode, Output}
function Invoke-CheckAll {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:checkScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

$script:stdArgs = @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                    '-MemoryInterleave', 'Socket',
                    '-ManifestPath', $script:manifestPath)

# 校验 LogFile 全为 GET（本脚本只读，无任何 PATCH/POST）
function Assert-AllGet {
    param($LogLines, [string]$Msg)
    $nonGet = @($LogLines | Where-Object { $_ -notmatch '^GET ' })
    Assert-Equal $nonGet.Count 0 -Msg "LogFile 应全为 GET，无 PATCH/POST（$Msg）"
    Assert-Equal ($LogLines.Count -gt 0) $true -Msg "LogFile 应有请求记录（$Msg）"
}

# ==== 1. 全流程（默认 sample）：通过行 / 不符合行 / HBA 不适用 / C-State 回归 / 账号 admin / 只读 ====
Start-Mock -AuthMode Basic
try {
    $tmpCsv = Join-Path $env:TEMP ('check-full-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-CheckAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '全流程应正常退出(0)'

    # 只读：LogFile 全为 GET
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log '全流程'

    # CSV：存在 + 9 列齐全（含服务器SN）
    Assert-Equal (Test-Path -LiteralPath $tmpCsv) $true -Msg 'CSV 应生成'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $hdr = @($csv[0].PSObject.Properties.Name)
    foreach ($col in @('Category', 'Item', 'Field', 'Expected', 'Actual', 'Pending', 'Verdict', 'Note', '服务器SN')) {
        Assert-Equal ($hdr -contains $col) $true -Msg "CSV 应含列 $col"
    }
    Assert-Equal @($csv | Where-Object { $_.服务器SN -eq '210235A566526BN0006V' }).Count $csv.Count -Msg 'CSV 每行应含服务器SN=210235A566526BN0006V'

    # 当前已满足 → 通过行（AESMode 确认项）
    Assert-Equal @($csv | Where-Object { $_.Item -eq 'aes' -and $_.Verdict -eq '通过' }).Count 1 -Msg 'AESMode 当前=目标应通过'

    # 未修改项（IOMMU 当前≠目标且待生效≠目标）→ 不符合
    $row = $csv | Where-Object { $_.Item -eq 'iommu' }
    Assert-Equal @($row).Count 1 -Msg 'IOMMU 应恰有 1 行'
    Assert-Equal $row.Verdict '不符合' -Msg 'IOMMU 当前/待生效均≠目标应不符合'
    Assert-Equal $row.Actual 'Disabled' -Msg 'IOMMU 当前值应为 Disabled'
    Assert-Equal $row.Pending 'Disabled' -Msg 'IOMMU 待生效值应为 Disabled'

    # 旧 bug 回归：GlobalC-stateControl（真实属性名，非 Global-c-stateControl）→ 通过
    $row = $csv | Where-Object { $_.Field -eq 'GlobalC-stateControl' }
    Assert-Equal @($row).Count 1 -Msg 'GlobalC-stateControl 应恰有 1 行'
    Assert-Equal $row.Verdict '通过' -Msg 'GlobalC-stateControl 当前 Disabled=目标 Disabled 应通过（旧 bug 回归）'
    Assert-Equal $row.Actual 'Disabled' -Msg 'GlobalC-stateControl 应读到真实字段值 Disabled'

    # 语义等价：CorePerformanceBoost=Auto（目标 Auto）→ 通过且 Note 含等价说明
    $row = $csv | Where-Object { $_.Field -eq 'CorePerformanceBoost' }
    Assert-Equal @($row).Count 1 -Msg 'CorePerformanceBoost 应恰有 1 行'
    Assert-Equal $row.Verdict '通过' -Msg 'CorePerformanceBoost Auto=目标 Auto 应通过'
    Assert-Equal ($row.Note -match 'Auto≡Enabled') $true -Msg 'CorePerformanceBoost Note 应说明 Auto≡Enabled'

    # BootOrder 整体判定 → 通过且 Note 含 USB 归 Hard Disk
    $row = $csv | Where-Object { $_.Item -eq 'boot_order' }
    Assert-Equal $row.Verdict '通过' -Msg 'BootOrder 前两类满足应通过'
    Assert-Equal ($row.Note -match 'USB 归 Hard Disk') $true -Msg 'BootOrder Note 应说明 USB 归 Hard Disk 类'

    # 存储 HBA → 6 项 I/O policy 全部不适用（auto_rebuild/read/write/disk_cache/boot_drive/raid_level，设计文档明列）
    Assert-Equal @($csv | Where-Object { $_.Category -eq '存储' -and $_.Verdict -eq '不适用' }).Count 6 -Msg 'HBA 下应有 6 项不适用（含 raid_level）'
    $row = $csv | Where-Object { $_.Item -eq 'raid_level' }
    Assert-Equal $row.Verdict '不适用' -Msg 'raid_level 在 HBA 下应不适用'
    Assert-Equal ($row.Actual -match 'HBA') $true -Msg 'raid_level 实际应显示 HBA 控制器'
    Assert-Equal ($row.Note -match '不支持 RAID 级别') $true -Msg 'raid_level Note 应说明 HBA 直通不支持 RAID 级别'

    # 账号：admin 在 CSV 中（需确认），输出文本含 admin，且确实读取了 AccountService
    Assert-Equal @($csv | Where-Object { $_.Item -eq 'admin' -and $_.Verdict -eq '需确认' }).Count 1 -Msg 'admin 账号行应需确认（密码需人工确认）'
    Assert-Equal ($r.Output -match 'admin') $true -Msg '屏幕输出应含 admin 账号信息'
    Assert-Equal ($log -contains 'GET /redfish/v1/AccountService/Accounts 200') $true -Msg 'LogFile 应含 AccountService 账号列表读取'

    # BMC：bmc_ip_source（eth1 Static≠DHCP）→ 不符合；bmc_mgmt_port → 通过
    $row = $csv | Where-Object { $_.Item -eq 'bmc_ip_source' }
    Assert-Equal $row.Verdict '不符合' -Msg '活动地址来源 Static≠DHCP 应不符合'
    Assert-Equal $row.Actual 'Static' -Msg 'bmc_ip_source 实际应为 Static'
    $row = $csv | Where-Object { $_.Item -eq 'bmc_mgmt_port' }
    Assert-Equal $row.Verdict '通过' -Msg 'eth1 管理口类型 Dedicated 应通过'

    # ikvm / ipmi_lan_access / factory_default_configuration_accounts：默认 mock 下应为 通过
    # （ikvm=KVMIP 已启用；ipmi=IPMI 已启用；factory_default=账号启用+IPMI LAN 开+SOL 开 组合满足）
    foreach ($item in @('ikvm', 'ipmi_lan_access', 'factory_default_configuration_accounts')) {
        Assert-Equal @($csv | Where-Object { $_.Item -eq $item -and $_.Verdict -eq '通过' }).Count 1 -Msg "$item 默认应通过"
    }
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 2. 已提交待重启：Settings 中 IOMMU=Enabled（当前 Disabled）→ 该行"已提交待重启" ====
$statePath = Join-Path $env:TEMP ('check-pending-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$db.settings.Attributes.IOMMU = 'Enabled'
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('check-pending-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-CheckAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '已提交待重启场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log '已提交待重启场景'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $row = $csv | Where-Object { $_.Item -eq 'iommu' }
    Assert-Equal $row.Verdict '已提交待重启' -Msg '当前≠目标但待生效=目标应已提交待重启'
    Assert-Equal $row.Actual 'Disabled' -Msg 'IOMMU 当前值应为 Disabled'
    Assert-Equal $row.Pending 'Enabled' -Msg 'IOMMU 待生效值应为 Enabled'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 3. rdrand 特殊判定：注册表允许值仅 Auto（不含 Enabled）且当前 Auto → 需确认 ====
$statePath = Join-Path $env:TEMP ('check-rdrand-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$rd = @($db.registry.RegistryEntries.Attributes | Where-Object { $_.AttributeName -eq 'RDSEEDandRDRANDControl' })[0]
$rd.Value = @(@{ ValueName = 'Auto' })
$db.allowed.'RDSEEDandRDRANDControl' = @('Auto')
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('check-rdrand-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-CheckAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg 'rdrand 特殊判定场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log 'rdrand 特殊判定场景'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $row = $csv | Where-Object { $_.Item -eq 'rdrand' }
    Assert-Equal $row.Verdict '需确认' -Msg '当前 Auto 且注册表允许值不含 Enabled 应需确认'
    Assert-Equal ($row.Note -match 'Auto 即默认启用') $true -Msg 'rdrand Note 应说明 Auto 即默认启用'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 4. 查询失败容错：当前 Attributes 缺 FlowControl → 该行查询失败，其余行正常 ====
$statePath = Join-Path $env:TEMP ('check-missing-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$db.bios.Attributes.PSObject.Properties.Remove('FlowControl')
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('check-missing-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-CheckAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '字段缺失场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log '字段缺失场景'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $row = $csv | Where-Object { $_.Field -eq 'FlowControl' }
    Assert-Equal $row.Verdict '查询失败' -Msg '字段不存在于当前 Attributes 应查询失败'
    Assert-Equal @($csv | Where-Object { $_.Item -eq 'aes' -and $_.Verdict -eq '通过' }).Count 1 -Msg '字段缺失不影响其余行判定'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 4b. CorePerformanceBoost 等价语义进入判定：清单目标=Enabled、当前=Auto → 通过（非"不符合"）====
$tempManifest = Join-Path $env:TEMP ('manifest-equiv-' + [guid]::NewGuid().ToString('N') + '.json')
$m = Get-Content $script:manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($b in @($m.bios)) { if ($b.field -eq 'CorePerformanceBoost') { $b.target = 'Enabled' } }
$m | ConvertTo-Json -Depth 10 | Set-Content -Path $tempManifest -Encoding UTF8
Start-Mock -AuthMode Basic
try {
    $tmpCsv = Join-Path $env:TEMP ('check-equiv-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-MemoryInterleave', 'Socket',
                           '-ManifestPath', $tempManifest, '-OutCsv', $tmpCsv)
    Assert-Equal $r.ExitCode 0 -Msg '等价语义场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log '等价语义场景'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $row = $csv | Where-Object { $_.Field -eq 'CorePerformanceBoost' }
    Assert-Equal $row.Verdict '通过' -Msg '当前 Auto、目标 Enabled → 等价视为 通过'
    Assert-Equal ($row.Note -match 'Auto≡Enabled') $true -Msg '等价判定 Note 应注明 Auto≡Enabled'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $tempManifest -Force -ErrorAction SilentlyContinue
}

# ==== 4c. bmc_ip_source 按清单 interface 过滤：eth0 活动 Static + eth1 活动 DHCP，interface=eth1 → 通过 ====
$statePath = Join-Path $env:TEMP ('check-iface-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$db.eth0.IPv4Addresses[0].Address = '10.0.0.5'
$db.eth0.IPv4Addresses[0].AddressOrigin = 'Static'
$db.eth1.IPv4Addresses[0].AddressOrigin = 'DHCP'
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('check-iface-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-CheckAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg 'interface 过滤场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log 'interface 过滤场景'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $row = $csv | Where-Object { $_.Item -eq 'bmc_ip_source' }
    Assert-Equal $row.Verdict '通过' -Msg '按清单 interface=eth1 判定（eth1=DHCP 目标）应通过'
    Assert-Equal $row.Actual 'DHCP' -Msg 'bmc_ip_source 实际应为 eth1 的 DHCP'
    Assert-Equal ($row.Note -match 'eth1') $true -Msg 'Note 应注明活动接口为 eth1（未误取 eth0）'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 5. 不指定 -OutCsv → 默认 outputs/H3C-check-<时间戳>.csv ====
$outputsDir = Join-Path $script:rootDir 'outputs'
if (-not (Test-Path -LiteralPath $outputsDir)) { New-Item -ItemType Directory -Path $outputsDir | Out-Null }
$beforeFiles = @(Get-ChildItem -LiteralPath $outputsDir -Filter 'H3C-check-*.csv' -File | ForEach-Object { $_.FullName })
$newFiles = @()
Start-Mock -AuthMode Basic
try {
    $r = Invoke-CheckAll $script:stdArgs
    Assert-Equal $r.ExitCode 0 -Msg '默认 CSV 应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log '默认 CSV 场景'
    $after = @(Get-ChildItem -LiteralPath $outputsDir -Filter 'H3C-check-*.csv' -File)
    $newFiles = @($after | Where-Object { $beforeFiles -notcontains $_.FullName })
    Assert-Equal $newFiles.Count 1 -Msg '默认路径应新增 1 个 H3C-check-<时间戳>.csv'
    Assert-Equal ($newFiles[0].Name -match '^H3C-check-\d{8}-\d{6}\.csv$') $true -Msg '默认文件名应为 H3C-check-YYYYMMDD-HHmmss.csv'
    $lastCsv = Import-Csv -LiteralPath $newFiles[0].FullName
    Assert-Equal (@($lastCsv | Where-Object { $_.Verdict -eq '通过' }).Count -ge 1) $true -Msg '默认 CSV 应含通过行'
} finally {
    Stop-Mock
    foreach ($f in $newFiles) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
}

# ==== 6. 品牌目录（Xorcore，只读）：只验证品牌路径 —— 默认目标表下核对项为 21 项 ====
# 注：本用例传的 -TargetPath 就是目录默认目标表，与不传等价，因此只证明“品牌路径可用”，
#     不构成 -TargetPath 透传证据；透传由 6b（自定义目标表 → 核对行收缩到 1 项）证明。
# 注：CheckAll 无“将修改”分组（那是 H3C-Config.ps1 Preview 的状态语义），
#     待修改项在本脚本中体现为“不符合/需确认”行，故此处按判定行数与判定分布断言。
$tmpCsv = Join-Path $env:TEMP ('check-xorcore-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand Xorcore
try {
    $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-Brand', 'XorcoreBMC', '-TargetPath', $script:targetPath, '-OutCsv', $tmpCsv)
    Assert-Equal $r.ExitCode 0 -Msg 'Xorcore + -TargetPath 应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-AllGet $log 'Xorcore 目录核对'
    Assert-Equal (Test-Path -LiteralPath $tmpCsv) $true -Msg 'Xorcore CSV 应生成'
    $csv = Import-Csv -LiteralPath $tmpCsv
    # 默认目标表点名 21 项 → BIOS 核对行 21 条（不再固定 26 项清单）
    Assert-Equal @($csv | Where-Object { $_.Category -eq 'BIOS' }).Count 21 -Msg 'BIOS 核对行应取目标表点名的 21 项'
    # 待修改行：目标表默认值与 Mock 当前值不同的 5 项（不符合/需确认）
    $toChange = @($csv | Where-Object { $_.Verdict -in @('不符合', '需确认') })
    Assert-Equal ($toChange.Count -ge 5) $true -Msg "应出现待修改行（不符合/需确认 ≥5，实际 $($toChange.Count)）"
    # 屏幕输出不校验中文分组标题（子进程控制台编码随系统变化）；改为校验判定行文本与字段名
    Assert-Equal ($r.Output -match 'IOMMU') $true -Msg '屏幕输出应含目标表字段 IOMMU'
    Assert-Equal (@($csv | Where-Object { $_.Verdict -eq '不符合' }).Count -ge 1) $true -Msg 'CSV 应含不符合行（待修改）'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
}

# ==== 6b. -TargetPath 自定义目标表（仅点名 IOMMU）→ 核对行随之收缩 ====
$tempTarget = Join-Path $env:TEMP ('targets-' + [guid]::NewGuid().ToString('N') + '.json')
'{ "brand": "XorcoreBMC", "version": 1, "items": [ { "field": "IOMMU", "target": "Enabled", "apply": true } ] }' |
    Set-Content -LiteralPath $tempTarget -Encoding UTF8
try {
    Start-Mock -AuthMode Basic -Brand Xorcore
    try {
        $tmpCsv = Join-Path $env:TEMP ('check-xorcore-min-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                               '-Brand', 'XorcoreBMC', '-TargetPath', $tempTarget, '-OutCsv', $tmpCsv)
        Assert-Equal $r.ExitCode 0 -Msg '自定义目标表应正常退出(0)'
        $csv = Import-Csv -LiteralPath $tmpCsv
        Assert-Equal @($csv | Where-Object { $_.Category -eq 'BIOS' }).Count 1 -Msg '仅点名 IOMMU 时 BIOS 核对行应只有 1 条'
        Assert-Equal (@($csv | Where-Object { $_.Field -eq 'IOMMU' -and $_.Verdict -eq '通过' }).Count) 1 -Msg 'IOMMU 当前值=目标值应通过'
    } finally {
        Stop-Mock
        if ($tmpCsv) { Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue }
    }
} finally {
    Remove-Item -LiteralPath $tempTarget -Force -ErrorAction SilentlyContinue
}

# ==== 6c. -AllowNeedsConfirm：只读核对不改变结果，仅打印一行提示 ====
$tmpCsv = Join-Path $env:TEMP ('check-allow-nc-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic
try {
    $r = Invoke-CheckAll @($script:stdArgs + @('-AllowNeedsConfirm', '-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg 'CheckAll -AllowNeedsConfirm 应正常退出(0)'
    Assert-Equal ($r.Output -match '只读核对') $true -Msg ('屏幕输出应打印“只读核对”提示（输出：' + $r.Output + '）')
    Assert-Equal (Test-Path -LiteralPath $tmpCsv) $true -Msg 'CSV 应照常生成（该开关不改变核对结果）'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-check.ps1 全部通过'
