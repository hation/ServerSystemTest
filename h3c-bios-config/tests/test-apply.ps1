# tests/test-apply.ps1
# Task 4 测试：一键脚本 H3C-Apply-All.ps1（全流程 + 失败分支），走 Mock
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-apply.ps1
#
# 注意：脚本以子进程方式运行（powershell -File），避免 param 块与测试脚本冲突；
#       -Base/-User/-Pass/-AdminPassword/-TaobaoPassword 一律显式传参，避免交互挂起。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:applyScript = Join-Path $script:rootDir 'scripts\H3C-Apply-All.ps1'
$script:manifestPath = Join-Path $script:rootDir 'scripts\bios-targets.json'
$MockBase = 'http://127.0.0.1:19080'

# 以子进程运行一键脚本，返回 {ExitCode, Output}
# 注意：不用 2>&1（子进程 stderr 直通控制台，避免 EAP=Stop 时错误记录中断测试）；
#       断言全部基于 Mock LogFile / CSV / StateFile，不依赖子进程输出文本。
function Invoke-ApplyAll {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:applyScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

$script:stdArgs = @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                    '-AdminPassword', 'p1', '-TaobaoPassword', 'p2',
                    '-ManifestPath', $script:manifestPath)

# ==== 1. 全流程：7 必改项 + RDSEED 条件项 PATCH → 复杂度先于账号 → taobao POST → admin PATCH → Reset → CSV ====
Start-Mock -AuthMode Basic
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-full-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '全流程应正常退出(0)'

    $log = Get-Content $script:MockLogFile -Encoding UTF8
    # 8 次 BIOS PATCH 200：7 项必改（IOMMU/Memoryinterleaving/TerminalType/DeterminismSlider/XHCI×3）
    # + RDSEED 条件项（mock 注册表允许 Enabled → 写入）
    $patchOk = @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' })
    Assert-Equal $patchOk.Count 8 -Msg 'LogFile 应含 8 次 BIOS PATCH 200（7 必改 + RDSEED，mock 允许 Enabled）'

    # 复杂度 PATCH 行号先于账号 PATCH；taobao 走 POST；Reset POST
    $ppIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/PasswordPolicy 200')
    $accIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/Accounts/1 200')
    Assert-Equal ($ppIdx -ge 0) $true -Msg 'LogFile 应含复杂度 PATCH'
    Assert-Equal ($accIdx -ge 0) $true -Msg 'LogFile 应含 admin 账号 PATCH'
    Assert-Equal ($ppIdx -lt $accIdx) $true -Msg '复杂度 PATCH 应先于账号 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') $true -Msg 'LogFile 应含 taobao 创建 POST'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg 'LogFile 应含 Reset POST'

    # CSV：存在、含成功行、7 个必改字段逐行成功
    Assert-Equal (Test-Path -LiteralPath $tmpCsv) $true -Msg 'CSV 应生成'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal (@($csv | Where-Object { $_.结果 -eq '成功' }).Count -ge 8) $true -Msg 'CSV 应含成功行'
    foreach ($f in @('IOMMU', 'Memoryinterleaving', 'TerminalType', 'DeterminismSlider',
                     'XHCIController1enable(Die1)', 'XHCI2enable(MCM1/Die0)', 'XHCI3enable(MCM1/Die1)')) {
        Assert-Equal @($csv | Where-Object { $_.字段 -eq $f -and $_.结果 -eq '成功' }).Count 1 -Msg "CSV 应含 $f 成功行"
    }

    # 账号落地：taobao 创建（RoleId=Administrator + 密码 p2）、admin 密码重置为 p1
    $db = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $taobao = @($db.accounts | Where-Object { $_.UserName -eq 'taobao' })
    Assert-Equal $taobao.Count 1 -Msg 'taobao 应被创建'
    Assert-Equal $taobao[0].RoleId 'Administrator' -Msg 'taobao 应带 RoleId=Administrator'
    Assert-Equal $taobao[0].Password 'p2' -Msg 'taobao 密码应为 p2'
    $admin = @($db.accounts | Where-Object { $_.UserName -eq 'admin' })
    Assert-Equal $admin[0].Password 'p1' -Msg 'admin 密码应重置为 p1'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 2. 单项 PATCH 400 → 记录失败继续其余项 ====
$statePath = Join-Path $env:TEMP ('mock-reject-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
# 允许值表剔除 XHCI2enable(MCM1/Die0) 的 Enabled → Mock PATCH 校验 400（注册表仍含 Enabled，脚本仍计划写入）
$db.allowed.'XHCI2enable(MCM1/Die0)' = @('Auto', 'Disabled')
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-reject-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '单项 400 应继续执行并正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 400' }).Count 1 -Msg '被拒字段应恰有 1 次 400'
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 7 -Msg '其余 7 项仍 PATCH 成功'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal @($csv | Where-Object { $_.字段 -eq 'XHCI2enable(MCM1/Die0)' -and $_.结果 -eq '失败' }).Count 1 -Msg 'CSV 应标记该字段失败'
    Assert-Equal @($csv | Where-Object { $_.字段 -eq 'IOMMU' -and $_.结果 -eq '成功' }).Count 1 -Msg '其余项在 CSV 中仍成功'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 3. -NoReboot → 无 Reset POST ====
Start-Mock -AuthMode Basic
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-noreboot-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-NoReboot', '-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $false -Msg '-NoReboot 不应有 Reset POST'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '重启' -and $_.结果 -eq '跳过' }).Count 1 -Msg 'CSV 应含重启跳过行'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 3b. 步骤 8"待生效值汇总"读取失败（Settings GET 500）→ 仍重启 + 仍写 CSV，不半应用 ====
Start-Mock -AuthMode Basic -FailSettingsOnSecondRead
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-settings-fail-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '待生效值读取失败应继续执行并正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'GET /redfish/v1/Systems/1/Bios/Settings 500' }).Count 1 -Msg 'LogFile 应含 1 次 Settings GET 500（步骤 8 读取失败）'
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg 'BIOS 改动不受读取失败影响（8 次 PATCH 200）'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg '读取失败后仍应发 Reset POST'
    Assert-Equal (Test-Path -LiteralPath $tmpCsv) $true -Msg '读取失败后仍应写 CSV'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal (@($csv | Where-Object { $_.结果 -eq '成功' }).Count -ge 8) $true -Msg 'CSV 仍含全部成功行'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 4. -Confirm：H3C_AUTO_YES=Y → 照常执行；=N → 零 PATCH、无 CSV ====
# 4a. Y
Start-Mock -AuthMode Basic
try {
    $env:H3C_AUTO_YES = 'Y'
    $tmpCsv = Join-Path $env:TEMP ('apply-confirm-y-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-Confirm', '-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '-Confirm + Y 应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg '-Confirm + Y 应照常执行 8 次 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
}
# 4b. N → 零 PATCH
Start-Mock -AuthMode Basic
try {
    $env:H3C_AUTO_YES = 'N'
    $tmpCsv = Join-Path $env:TEMP ('apply-confirm-n-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-Confirm', '-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '-Confirm + N 应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' }).Count 0 -Msg '-Confirm + N 应零 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $false -Msg '-Confirm + N 不应有 Reset'
    Assert-Equal (Test-Path -LiteralPath $tmpCsv) $false -Msg '取消时不应生成 CSV'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
}

# ==== 5. -IncludeConfirm：测试清单含 confirm 且当前≠目标的项（IOMMU）→ 默认跳过、-IncludeConfirm 写入 ====
$tempManifest = Join-Path $env:TEMP ('manifest-confirm-' + [guid]::NewGuid().ToString('N') + '.json')
$m = Get-Content $script:manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($b in @($m.bios)) { if ($b.field -eq 'IOMMU') { $b.mode = 'confirm' } }
$m | ConvertTo-Json -Depth 10 | Set-Content -Path $tempManifest -Encoding UTF8
try {
    # 5a. 不带 -IncludeConfirm → IOMMU(confirm) 不写入（共 7 次 PATCH）
    Start-Mock -AuthMode Basic
    try {
        $tmpCsv = Join-Path $env:TEMP ('apply-inc-a-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                               '-AdminPassword', 'p1', '-TaobaoPassword', 'p2',
                               '-ManifestPath', $tempManifest, '-OutCsv', $tmpCsv)
        Assert-Equal $r.ExitCode 0
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 7 -Msg 'confirm 项未启用 -IncludeConfirm 不应写入（7 次 PATCH）'
        $csv = Import-Csv -LiteralPath $tmpCsv
        Assert-Equal @($csv | Where-Object { $_.字段 -eq 'IOMMU' -and $_.结果 -eq '跳过' }).Count 1 -Msg 'confirm 项应在 CSV 标记跳过'
        Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
    } finally {
        Stop-Mock
    }
    # 5b. 带 -IncludeConfirm → IOMMU 写入（共 8 次 PATCH）
    Start-Mock -AuthMode Basic
    try {
        $tmpCsv = Join-Path $env:TEMP ('apply-inc-b-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                               '-AdminPassword', 'p1', '-TaobaoPassword', 'p2',
                               '-ManifestPath', $tempManifest, '-IncludeConfirm', '-OutCsv', $tmpCsv)
        Assert-Equal $r.ExitCode 0
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg '-IncludeConfirm 应写入 confirm 项（8 次 PATCH）'
        $csv = Import-Csv -LiteralPath $tmpCsv
        Assert-Equal @($csv | Where-Object { $_.字段 -eq 'IOMMU' -and $_.结果 -eq '成功' }).Count 1 -Msg '-IncludeConfirm 后 IOMMU 应成功写入'
        Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
    } finally {
        Stop-Mock
    }
} finally {
    Remove-Item -LiteralPath $tempManifest -Force -ErrorAction SilentlyContinue
}

# ==== 6. 不指定 -OutCsv → 默认 outputs/H3C-apply-<时间戳>.csv，连续两次不覆盖 ====
# 注意：只清理本次测试新增的 CSV，不动 outputs/ 中既有的历史文件
$outputsDir = Join-Path $script:rootDir 'outputs'
if (-not (Test-Path -LiteralPath $outputsDir)) { New-Item -ItemType Directory -Path $outputsDir | Out-Null }
$beforeFiles = @(Get-ChildItem -LiteralPath $outputsDir -Filter 'H3C-apply-*.csv' -File | ForEach-Object { $_.FullName })
$newFiles = @()
Start-Mock -AuthMode Basic
try {
    $r1 = Invoke-ApplyAll $script:stdArgs
    Assert-Equal $r1.ExitCode 0 -Msg '默认 CSV 第一次运行应正常退出(0)'
    $r2 = Invoke-ApplyAll $script:stdArgs
    Assert-Equal $r2.ExitCode 0 -Msg '默认 CSV 第二次运行应正常退出(0)'
    $after = @(Get-ChildItem -LiteralPath $outputsDir -Filter 'H3C-apply-*.csv' -File)
    $newFiles = @($after | Where-Object { $beforeFiles -notcontains $_.FullName })
    Assert-Equal $newFiles.Count 2 -Msg '默认路径应新增 2 个时间戳 CSV（不覆盖）'
    Assert-Equal ($newFiles[0].FullName -ne $newFiles[1].FullName) $true -Msg '两次生成的 CSV 文件名应不同'
    $lastCsv = Import-Csv -LiteralPath $newFiles[1].FullName
    Assert-Equal (@($lastCsv | Where-Object { $_.结果 -eq '成功' }).Count -ge 1) $true -Msg '默认 CSV 应含成功行'
} finally {
    Stop-Mock
    # 清理本次测试新增的 CSV（outputs/ 亦由 h3c-bios-config/.gitignore 排除，双保险）
    foreach ($f in $newFiles) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
}

Write-Output 'PASS: test-apply.ps1 全部通过'

