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
$MockBase = Get-TestMockBase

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
                    '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                    '-MemoryInterleave', 'Socket',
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
    Assert-Equal $taobao[0].Password 'Taobao1234' -Msg 'taobao 密码应为 Taobao1234'
    $admin = @($db.accounts | Where-Object { $_.UserName -eq 'admin' })
    Assert-Equal $admin[0].Password 'admin123456' -Msg 'admin 密码应重置为 admin123456'

    # 密码落盘：CSV 账号行目标值应为明文密码（便于核对），并含安全提醒行
    $taobaoRow = @($csv | Where-Object { $_.字段 -eq 'taobao' })
    Assert-Equal $taobaoRow.Count 1 -Msg 'CSV 应含 taobao 账号行'
    Assert-Equal $taobaoRow[0].目标值 'Taobao1234' -Msg 'CSV taobao 行目标值应为明文密码 Taobao1234（落盘核对）'
    $adminRow = @($csv | Where-Object { $_.字段 -eq 'admin' })
    Assert-Equal $adminRow[0].目标值 'admin123456' -Msg 'CSV admin 行目标值应为明文密码 admin123456（落盘核对）'
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '安全提醒' }).Count 1 -Msg 'CSV 应含密码明文安全提醒行'

    # 服务器SN 列：每行应标注所属服务器（来自 Mock Systems/1.SerialNumber）
    Assert-Equal @($csv | Where-Object { $_.服务器SN -eq '210235A566526BN0006V' }).Count $csv.Count -Msg 'CSV 每行应含服务器SN=210235A566526BN0006V'
    # 协议开关（ikvm/ipmi_lan_access）：默认 mock 已 Enabled → CSV 应含 已满足 行
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '协议' -and $_.字段 -eq 'IPMI' -and $_.结果 -eq '已满足' }).Count 1 -Msg 'CSV 应含 IPMI 已满足行'
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '协议' -and $_.字段 -eq 'KVMIP' -and $_.结果 -eq '已满足' }).Count 1 -Msg 'CSV 应含 KVMIP 已满足行'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 1b. 注册表对 rdrand 仅允许 [Auto,Disabled] → 注册表优先（不做并集）→ fallback=Auto 提交，无盲 400 ====
$statePath = Join-Path $env:TEMP ('mock-rdrand-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
# 注册表与 Mock 校验表同步剔除 rdrand 的 Enabled（若脚本仍做并集，参考表会注入 Enabled → 直接 PATCH → Mock 400）
$rd = @($db.registry.RegistryEntries.Attributes | Where-Object { $_.AttributeName -eq 'RDSEEDandRDRANDControl' })[0]
$rd.Value = @(@{ ValueName = 'Auto' }, @{ ValueName = 'Disabled' })
$db.allowed.RDSEEDandRDRANDControl = @('Auto', 'Disabled')
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-rdrand-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg 'rdrand fallback 场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg 'LogFile 不应含任何 400（无盲 400）'
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 7 -Msg '应 7 次 PATCH 200（7 必改；rdrand fallback=Auto 等于当前值 → 不重复提交）'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db2.settings.Attributes.RDSEEDandRDRANDControl 'Auto' -Msg 'rdrand 待生效值保持 Auto（未提交 Enabled）'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $rd = @($csv | Where-Object { $_.字段 -eq 'RDSEEDandRDRANDControl' })
    Assert-Equal $rd.Count 1 -Msg 'CSV 应含 rdrand 行'
    Assert-Equal $rd[0].结果 '已满足' -Msg 'rdrand 行应标记已满足（fallback=Auto=当前值，无需提交）'
    Assert-Equal $rd[0].目标值 'Auto' -Msg 'rdrand 行目标应为 Auto（fallback）'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 1c. 注册表缺失（-NoRegistry）→ 参考表兜底：rdrand 目标 Enabled 在参考表内 → 照常 PATCH ====
Start-Mock -AuthMode Basic -NoRegistry
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-noreg-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '注册表缺失（参考表兜底）应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg '注册表缺失走参考表仍应 8 次 PATCH 200'
    Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg '注册表缺失场景不应有 400'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db2.settings.Attributes.RDSEEDandRDRANDControl 'Enabled' -Msg '参考表含 Enabled → rdrand 按目标 Enabled 提交'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 1d. Die 模式（MongoDB）：三字段配合（Memoryinterleaving=Die + Channelinterleavinghash=Disabled + Memoryinterleavingsize=2 KB 带空格），不提交 Socket ====
Start-Mock -AuthMode Basic
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-die-' + [guid]::NewGuid().ToString('N') + '.csv')
    $dieArgs = $script:stdArgs -replace 'Socket', 'Die'   # 把 -MemoryInterleave Socket 换成 Die
    $r = Invoke-ApplyAll @($dieArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg 'Die 模式应正常退出(0)'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db2.settings.Attributes.Memoryinterleaving 'Die' -Msg 'Die 模式应提交 Memoryinterleaving=Die'
    Assert-Equal $db2.settings.Attributes.Channelinterleavinghash 'Disabled' -Msg 'Die 模式应提交 Channelinterleavinghash=Disabled'
    Assert-Equal $db2.settings.Attributes.Memoryinterleavingsize '2 KB' -Msg 'Die 模式应提交 Memoryinterleavingsize=2 KB（带空格）'
    Assert-Equal $db2.settings.Attributes.Memoryinterleaving 'Die' -Msg '不应提交 Socket（待生效值应为 Die 而非 Socket）'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg 'Die 模式不应有 400'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal @($csv | Where-Object { $_.字段 -eq 'Memoryinterleaving' -and $_.目标值 -eq 'Die' -and $_.结果 -eq '成功' }).Count 1 -Msg 'CSV 应含 Die 行成功'
    Assert-Equal @($csv | Where-Object { $_.字段 -eq 'Channelinterleavinghash' -and $_.结果 -eq '成功' }).Count 1 -Msg 'CSV 应含信道交错哈希行成功'
    Assert-Equal @($csv | Where-Object { $_.字段 -eq 'Memoryinterleavingsize' -and $_.结果 -eq '成功' }).Count 1 -Msg 'CSV 应含交错大小行成功'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 1e. 协议被关闭时（IPMI/KVMIP=false）→ 一键会 PATCH NetworkProtocol 改回 Enabled ====
$statePath = Join-Path $env:TEMP ('mock-np-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$db.networkprotocol.IPMI.ProtocolEnabled = $false
$db.networkprotocol.KVMIP.ProtocolEnabled = $false
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-np-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '协议关闭场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Managers/1/NetworkProtocol 200' }).Count 2 -Msg '应 2 次 NetworkProtocol PATCH（IPMI+KVMIP）'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '协议' -and $_.结果 -eq '成功' }).Count 2 -Msg 'CSV 应含 2 个协议成功行'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 1f. 真机场景回归：/Bios/Settings 无待生效变更时返回文档缺 Attributes（-NoSettingsAttributes）====
#     一键脚本初始读待生效值容错为 $null，不得崩溃（历史 bug：New-BiosPlan -Settings $null 绑定失败）
Start-Mock -AuthMode Basic -NoSettingsAttributes
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-nosa-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '无 Attributes 场景一键应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg '无 Attributes 场景仍应 8 次 BIOS PATCH 200'
    Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg '无 Attributes 场景不应有 400'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg '无 Attributes 场景仍应 Reset'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db2.settings.Attributes.IOMMU 'Enabled' -Msg '无 Attributes 场景 IOMMU 应写入待生效值'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 1g. 账号策略加固回归：密码过短（<8 位）→ 账号行失败但不中断（CSV 照写、重启照发、不崩 401）====
Start-Mock -AuthMode Basic -EnforceAccountPolicy
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-accpol-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'abc', '-TaobaoPassword', 'def',
                           '-MemoryInterleave', 'Socket',
                           '-ManifestPath', $script:manifestPath, '-OutCsv', $tmpCsv)
    Assert-Equal $r.ExitCode 0 -Msg '账号策略场景应正常退出(0)（不因账号失败崩溃）'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg '账号失败仍应重启'
    Assert-Equal @($log | Where-Object { $_ -match ' 401$' }).Count 0 -Msg '账号失败不重连，不应出现 401'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '账号' -and $_.结果 -eq '失败' -and $_.说明 -match '密码长度不足' }).Count 2 -Msg 'admin/taobao 各 1 行密码过短失败'
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '重启' -and $_.结果 -eq '成功' }).Count 1 -Msg 'CSV 重启行应成功'
    Assert-Equal ($r.Output -match '认证失败') $false -Msg '不应出现认证失败崩溃'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 1h. 免输密码：-PasswordFile 提供 admin/taobao 密码 → 自动连接+改密，无需传 -Pass/-AdminPassword/-TaobaoPassword ====
$pwFile = Join-Path $env:TEMP ('apply-pwfile-' + [guid]::NewGuid().ToString('N') + '.json')
Set-Content -Path $pwFile -Value '{"admin":"admin123456","taobao":"Taobao1234"}' -Encoding UTF8
Start-Mock -AuthMode Basic
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-pwfile-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin',
                           '-PasswordFile', $pwFile,
                           '-MemoryInterleave', 'Socket',
                           '-ManifestPath', $script:manifestPath, '-OutCsv', $tmpCsv)
    Assert-Equal $r.ExitCode 0 -Msg '密码文件场景应正常退出(0)'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal (@($db2.accounts | Where-Object { $_.UserName -eq 'admin' })[0].Password) 'admin123456' -Msg 'admin 密码应来自文件'
    Assert-Equal (@($db2.accounts | Where-Object { $_.UserName -eq 'taobao' })[0].Password) 'Taobao1234' -Msg 'taobao 密码应来自文件'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
    Remove-Item $pwFile -Force -ErrorAction SilentlyContinue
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

# ==== 2b. Basic 认证下重置 admin 密码后：旧凭据 401 → 脚本用新密码重连 → 步骤 8/9 成功 ====
Start-Mock -AuthMode Basic -BasicOldPw401AfterAdminReset
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-basic-reauth-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg 'Basic 重连场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    # 重连证据：admin 账号 PATCH（重置密码）之后应有一次新的 Basic 探测 GET /redfish/v1/ 200
    # （日志还含测试脚手架 readiness 探测 1 次 + 初始连接 1 次，故用行号顺序而非计数断言）
    $accIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/Accounts/1 200')
    $lastProbeIdx = [Array]::LastIndexOf($log, 'GET /redfish/v1/ 200')
    Assert-Equal ($accIdx -ge 0) $true -Msg 'LogFile 应含 admin 账号 PATCH'
    Assert-Equal ($lastProbeIdx -gt $accIdx) $true -Msg 'admin 密码重置后应有重连探测（GET /redfish/v1/ 位于账号 PATCH 之后）'
    # 步骤 8 读 Settings 成功（步骤 2 初始 + 步骤 8 汇总共 2 次 200，非 401）
    Assert-Equal @($log | Where-Object { $_ -eq 'GET /redfish/v1/Systems/1/Bios/Settings 200' }).Count 2 -Msg '步骤 8 待生效值读取应为 200'
    Assert-Equal ($log -contains 'GET /redfish/v1/Systems/1/Bios/Settings 401') $false -Msg 'Settings 读取不应 401'
    # 步骤 9 重启成功
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg '步骤 9 重启应为 204'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 401') $false -Msg '重启不应 401'
    # 重连提前：admin 改密成功后立即用新密码重连（循环内），taobao 用新会话 → 全程无 401
    # （旧实现重连在循环后，taobao 用旧凭据会 401；新实现修复）
    Assert-Equal @($log | Where-Object { $_ -match ' 401$' }).Count 0 -Msg '重连提前后应无任何 401（taobao 用新会话）'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal @($csv | Where-Object { $_.类型 -eq '重启' -and $_.结果 -eq '成功' }).Count 1 -Msg 'CSV 重启行应成功'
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

# ==== 3c. 全部 BIOS 项已满足（重复执行/只改账号）→ 零 BIOS 变更 → 跳过重启（无 Reset POST）====
$statePath = Join-Path $env:TEMP ('mock-satisfied-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
# 把清单全部 mode=change 目标值写入 Current（bios）与 Settings → 计划全 skip-satisfied → writeRows=0
$targetMap = @{
    'IOMMU' = 'Enabled'; 'Memoryinterleaving' = 'Socket'; 'TerminalType' = 'VT100'
    'DeterminismSlider' = 'Performance'; 'RDSEEDandRDRANDControl' = 'Enabled'
    'XHCIController1enable(Die1)' = 'Enabled'; 'XHCI2enable(MCM1/Die0)' = 'Enabled'; 'XHCI3enable(MCM1/Die1)' = 'Enabled'
}
foreach ($f in $targetMap.Keys) {
    $db.bios.Attributes.$f = $targetMap[$f]
    $db.settings.Attributes.$f = $targetMap[$f]
}
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('apply-satisfied-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @($script:stdArgs + @('-OutCsv', $tmpCsv))
    Assert-Equal $r.ExitCode 0 -Msg '全部已满足场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $false -Msg '零 BIOS 变更不应有 Reset POST'
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH /redfish/v1/Systems/1/Bios/Settings*' }).Count 0 -Msg '零 BIOS 变更不应有 BIOS PATCH'
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/Accounts/1 200') $true -Msg '账号（admin 重置）仍应执行'
    $csv = Import-Csv -LiteralPath $tmpCsv
    $rebootRow = @($csv | Where-Object { $_.类型 -eq '重启' })
    Assert-Equal $rebootRow.Count 1 -Msg 'CSV 应含重启行'
    Assert-Equal $rebootRow[0].结果 '跳过' -Msg '重启行应为跳过'
    Assert-Equal ($rebootRow[0].说明 -match '无 BIOS 变更') $true -Msg '跳过说明应注明无 BIOS 变更'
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
                               '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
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
                               '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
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

# ==== 5c. -AllowNeedsConfirm：status=needs-confirm 且 mode=confirm（IOMMU，真实目录编译形状）====
# 语义（定案）：needs-confirm 行以 -AllowNeedsConfirm 为唯一门槛——传了就写，不再要求 -IncludeConfirm；
#              未传时即便 -IncludeConfirm 也不写（needs-confirm 保护优先）。
$tempManifest = Join-Path $env:TEMP ('manifest-needs-confirm-' + [guid]::NewGuid().ToString('N') + '.json')
$m = Get-Content $script:manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($b in @($m.bios)) {
    if ($b.field -eq 'IOMMU') {
        $b | Add-Member -MemberType NoteProperty -Name 'status' -Value 'needs-confirm' -Force
        $b | Add-Member -MemberType NoteProperty -Name 'mode' -Value 'confirm' -Force
    }
}
$m | ConvertTo-Json -Depth 10 | Set-Content -Path $tempManifest -Encoding UTF8
$ncArgs = @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
            '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
            '-ManifestPath', $tempManifest)
try {
    # 5c-1. 两个开关都不传 → needs-confirm 行不写入（7 次 PATCH），CSV 标记跳过
    Start-Mock -AuthMode Basic
    try {
        $tmpCsv = Join-Path $env:TEMP ('apply-nc-a-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @($ncArgs + @('-OutCsv', $tmpCsv))
        Assert-Equal $r.ExitCode 0 -Msg 'needs-confirm 默认场景应正常退出(0)'
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 7 -Msg '未传 -AllowNeedsConfirm 时 needs-confirm 行不应写入（7 次 PATCH）'
        $csv = Import-Csv -LiteralPath $tmpCsv
        $ncRow = @($csv | Where-Object { $_.字段 -eq 'IOMMU' })
        Assert-Equal $ncRow.Count 1 -Msg 'CSV 应含 IOMMU 行'
        Assert-Equal $ncRow[0].结果 '跳过' -Msg 'needs-confirm 行应标记跳过'
        Assert-Equal ($ncRow[0].说明 -match 'needs-confirm') $true -Msg 'needs-confirm 跳过说明应含 needs-confirm'
    } finally {
        Stop-Mock
        if ($tmpCsv) { Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue }
    }
    # 5c-2. 仅 -AllowNeedsConfirm → 放行该行（8 次 PATCH，CSV 成功；不要求 -IncludeConfirm）
    Start-Mock -AuthMode Basic
    try {
        $tmpCsv = Join-Path $env:TEMP ('apply-nc-b-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @($ncArgs + @('-AllowNeedsConfirm', '-OutCsv', $tmpCsv))
        Assert-Equal $r.ExitCode 0 -Msg '-AllowNeedsConfirm 应被接受且正常退出(0)'
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg '仅 -AllowNeedsConfirm（mode=confirm 行）也应写入（8 次 PATCH）'
        Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg '-AllowNeedsConfirm 场景不应出现 400'
        $csv = Import-Csv -LiteralPath $tmpCsv
        Assert-Equal @($csv | Where-Object { $_.字段 -eq 'IOMMU' -and $_.结果 -eq '成功' }).Count 1 -Msg '-AllowNeedsConfirm 后 IOMMU 应成功写入'
        Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg '-AllowNeedsConfirm 不应影响重启流程'
        # 放行后文案不得自相矛盾：写入成功行的"说明"不能再说"不写入"
        $iommuRow = @($csv | Where-Object { $_.字段 -eq 'IOMMU' })[0]
        Assert-Equal ($iommuRow.说明 -notmatch '不写入') $true -Msg ('放行写入的 CSV 说明不应含“不写入”（实际：' + $iommuRow.说明 + '）')
        Assert-Equal ($iommuRow.说明 -match 'AllowNeedsConfirm') $true -Msg ('放行写入的 CSV 说明应注明 -AllowNeedsConfirm 放行（实际：' + $iommuRow.说明 + '）')
    } finally {
        Stop-Mock
        if ($tmpCsv) { Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue }
    }
    # 5c-3. 仅 -IncludeConfirm → 该行仍跳过（7 次 PATCH；mode=confirm 不能替代 needs-confirm 开关）
    Start-Mock -AuthMode Basic
    try {
        $tmpCsv = Join-Path $env:TEMP ('apply-nc-c-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @($ncArgs + @('-IncludeConfirm', '-OutCsv', $tmpCsv))
        Assert-Equal $r.ExitCode 0 -Msg '仅 -IncludeConfirm 应正常退出(0)'
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 7 -Msg '仅 -IncludeConfirm 时 needs-confirm 行仍不应写入（7 次 PATCH）'
        $csv = Import-Csv -LiteralPath $tmpCsv
        $ncRow = @($csv | Where-Object { $_.字段 -eq 'IOMMU' })
        Assert-Equal $ncRow[0].结果 '跳过' -Msg '仅 -IncludeConfirm 时 needs-confirm 行应仍标记跳过'
        Assert-Equal ($ncRow[0].说明 -match 'needs-confirm') $true -Msg '跳过说明应指明 needs-confirm 保护'
    } finally {
        Stop-Mock
        if ($tmpCsv) { Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue }
    }
    # 5c-4. 两开关同传 → 写入（8 次 PATCH）
    Start-Mock -AuthMode Basic
    try {
        $tmpCsv = Join-Path $env:TEMP ('apply-nc-d-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @($ncArgs + @('-AllowNeedsConfirm', '-IncludeConfirm', '-OutCsv', $tmpCsv))
        Assert-Equal $r.ExitCode 0 -Msg '-AllowNeedsConfirm + -IncludeConfirm 应正常退出(0)'
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg '两开关同传应写入 needs-confirm 行（8 次 PATCH）'
        $csv = Import-Csv -LiteralPath $tmpCsv
        Assert-Equal @($csv | Where-Object { $_.字段 -eq 'IOMMU' -and $_.结果 -eq '成功' }).Count 1 -Msg '两开关同传后 IOMMU 应成功写入'
    } finally {
        Stop-Mock
        if ($tmpCsv) { Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue }
    }
    # 5c-5. -Confirm -AllowNeedsConfirm → 该行进入“变更清单（共 8 项）”，且不打印“另有…待确认”
    # 注意：H3C_AUTO_YES 先存后改，finally 恢复调用者预设值（不吞外部变量）
    $prevAutoYes = $env:H3C_AUTO_YES
    Start-Mock -AuthMode Basic
    try {
        $env:H3C_AUTO_YES = 'Y'
        $tmpCsv = Join-Path $env:TEMP ('apply-nc-e-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @($ncArgs + @('-Confirm', '-AllowNeedsConfirm', '-OutCsv', $tmpCsv))
        Assert-Equal $r.ExitCode 0 -Msg '-Confirm -AllowNeedsConfirm 应正常退出(0)'
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 8 -Msg '-Confirm -AllowNeedsConfirm 应照常写入 8 项'
        Assert-Equal ($r.Output -match '变更清单（共 8 项）') $true -Msg '变更清单应含该 needs-confirm 行（共 8 项；输出：' + $r.Output + '）'
        Assert-Equal ($r.Output -match 'IOMMU：Disabled → Enabled') $true -Msg '变更清单应列出 IOMMU：Disabled → Enabled（输出：' + $r.Output + '）'
        Assert-Equal ($r.Output -match '另有 1 项品牌映射待确认') $false -Msg '已放行时不应再提示“另有 1 项品牌映射待确认”'
        # 放行后清单行文案不得自相矛盾：不得再显示“品牌映射待确认，不写入”
        Assert-Equal ($r.Output -match '品牌映射待确认，不写入') $false -Msg '已放行时变更清单不应显示“品牌映射待确认，不写入”'
        Assert-Equal ($r.Output -match 'AllowNeedsConfirm 已放行') $true -Msg '已放行时变更清单应注明“-AllowNeedsConfirm 已放行”'
    } finally {
        Stop-Mock
        if ($null -eq $prevAutoYes) { Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue }
        else { $env:H3C_AUTO_YES = $prevAutoYes }
        if ($tmpCsv) { Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue }
    }
    # 5c-6. -Confirm -IncludeConfirm（不传 -AllowNeedsConfirm）→ 清单 7 项 + “另有 1 项品牌映射待确认”
    $prevAutoYes = $env:H3C_AUTO_YES
    Start-Mock -AuthMode Basic
    try {
        $env:H3C_AUTO_YES = 'Y'
        $tmpCsv = Join-Path $env:TEMP ('apply-nc-f-' + [guid]::NewGuid().ToString('N') + '.csv')
        $r = Invoke-ApplyAll @($ncArgs + @('-Confirm', '-IncludeConfirm', '-OutCsv', $tmpCsv))
        Assert-Equal $r.ExitCode 0 -Msg '-Confirm -IncludeConfirm 应正常退出(0)'
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 7 -Msg '-Confirm -IncludeConfirm 不应写入 needs-confirm 行（7 次 PATCH）'
        Assert-Equal ($r.Output -match '变更清单（共 7 项）') $true -Msg '变更清单应为 7 项（输出：' + $r.Output + '）'
        Assert-Equal ($r.Output -match '另有 1 项品牌映射待确认') $true -Msg '被拦下的 needs-confirm 行应出现在“另有 1 项品牌映射待确认”提示中'
    } finally {
        Stop-Mock
        if ($null -eq $prevAutoYes) { Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue }
        else { $env:H3C_AUTO_YES = $prevAutoYes }
        if ($tmpCsv) { Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue }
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
try {
    Start-Mock -AuthMode Basic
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

# ==== 7. Xorcore 写入：If-Match + Integer 类型（Mock 强校验）====
# 判别力：缺 If-Match → 412；Integer 按字符串下发 → 400（Mock 两类均实测拦截）
$xorTarget = Join-Path $env:TEMP ('apply-xor-target-' + [guid]::NewGuid().ToString('N') + '.json')
'{ "brand": "XorcoreBMC", "version": 1, "items": [ { "field": "MemoryInterleaving", "target": "Socket", "apply": true }, { "field": "PXEBootWaitTime", "target": "3", "apply": true } ] }' |
    Set-Content -LiteralPath $xorTarget -Encoding UTF8
$xorCsv = ''
try {
    Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch
    $xorCsv = Join-Path $env:TEMP ('apply-xor-' + [guid]::NewGuid().ToString('N') + '.csv')
    # accountsWrite=true（8f2e43f 后）会使本节点也走账号段：显式传 Admin/Taobao 密码，避免依赖环境 passwords.json / 交互输入
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Brand', 'XorcoreBMC',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-TargetPath', $xorTarget, '-NoReboot', '-OutCsv', $xorCsv)
    Assert-Equal $r.ExitCode 0 -Msg 'Xorcore 写入应正常退出(0)'
    Assert-Equal ($r.Output -match 'HTTP 412') $false -Msg ('Xorcore 写入不应出现 If-Match 412（输出：' + $r.Output + '）')

    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 2 -Msg '两行 BIOS 均应以 200 写入（MemoryInterleaving + PXEBootWaitTime）'
    Assert-Equal @($log | Where-Object { $_ -match ' 412$' }).Count 0 -Msg '不应出现 412'
    Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg 'Integer 字段不应因字符串下发被 400（Mock 报 must be of type Integer）'
    # 依据提交 8f2e43f（2026-12-x）：中科可控（XorcoreBMC）开启账号写能力
    #   （accountsWrite=true / passwordPolicyWrite=standard），故此节点用默认清单的账号段会真实写入账号/密码策略；
    #   旧断言「未声明账号写能力 → 不应 PATCH 账号/密码策略（0）」已相对新品牌语义过期。
    #   覆盖去向：无账号写能力品牌的「0 账号请求」由 test-multibrand-accounts.ps1（Unknown Apply 跳过）与
    #   test-xorcore-config.ps1（无账号配置时不应发账号写请求）承担。
    Assert-Equal @($log | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/PasswordPolicy 200$' }).Count 1 -Msg 'accountsWrite=true 时应关闭密码复杂度（PasswordPolicy PATCH 200）'
    Assert-Equal @($log | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/Accounts/1 200$' }).Count 1 -Msg 'accountsWrite=true 时应重置 admin 账号（Accounts/1 PATCH 200）'
    Assert-Equal @($log | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts 201$' }).Count 1 -Msg 'accountsWrite=true 时应创建 taobao 账号（POST 201）'

    # Integer 需按数值下发：Mock 落库到 settings.Attributes（字符串会被 400 挡下，故落库值即下发类型证明）
    $db = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $wait = $db.settings.Attributes.PXEBootWaitTime
    Assert-Equal ($wait -eq 3) $true -Msg ("PXEBootWaitTime 应落库为 3（实际：{0}）" -f $wait)
    Assert-Equal (($wait -is [int]) -or ($wait -is [long])) $true -Msg ("PXEBootWaitTime 应为数值类型（实际：{0}）" -f $(if ($null -eq $wait) { 'null' } else { $wait.GetType().Name }))

    $xorRows = Import-Csv -LiteralPath $xorCsv
    foreach ($f in @('MemoryInterleaving', 'PXEBootWaitTime')) {
        $fr = @($xorRows | Where-Object { $_.字段 -eq $f })
        Assert-Equal $fr.Count 1 -Msg "CSV 应含 $f 行"
        Assert-Equal $fr[0].结果 '成功' -Msg ("CSV 中 {0} 应为成功（说明：{1}）" -f $f, $fr[0].说明)
    }
} finally {
    Stop-Mock
    if ($xorCsv) { Remove-Item -LiteralPath $xorCsv -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $xorTarget -Force -ErrorAction SilentlyContinue
}

# ==== 8. 412 重试：首次 BIOS PATCH 故意 412 → 重读 ETag 后重试一次成功 ====
# 判别力：去掉重试逻辑时该行必然落「失败」（412 直接返回，不再重试），本节点即失败
$retryTarget = Join-Path $env:TEMP ('apply-xor-retry-' + [guid]::NewGuid().ToString('N') + '.json')
'{ "brand": "XorcoreBMC", "version": 1, "items": [ { "field": "MemoryInterleaving", "target": "Socket", "apply": true } ] }' |
    Set-Content -LiteralPath $retryTarget -Encoding UTF8
$retryCsv = ''
try {
    Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch -FailFirstBiosPatch412
    $retryCsv = Join-Path $env:TEMP ('apply-xor-retry-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Brand', 'XorcoreBMC',
                           '-TargetPath', $retryTarget, '-NoReboot', '-OutCsv', $retryCsv)
    Assert-Equal $r.ExitCode 0 -Msg '412 重试后应正常退出(0)'
    Assert-Equal ($r.Output -notmatch 'HTTP 412') $true -Msg ('412 重试后不应留失败文本（输出：' + $r.Output + '）')

    $log = @(Get-Content $script:MockLogFile -Encoding UTF8)
    $biosPatch = @($log | Where-Object { $_ -match '^PATCH /redfish/v1/Systems/1/Bios/Settings ' })
    Assert-Equal $biosPatch.Count 2 -Msg ('应恰好 2 次 BIOS PATCH（首次 412 + 重试 200，实际：' + ($biosPatch -join ' | ') + '）')
    Assert-Equal ($biosPatch[0] -match ' 412$') $true -Msg ('第一次尝试应为 412（实际：' + $biosPatch[0] + '）')
    Assert-Equal ($biosPatch[1] -match ' 200$') $true -Msg ('第二次尝试（重试）应为 200（实际：' + $biosPatch[1] + '）')
    Assert-Equal @($log | Where-Object { $_ -match ' 400$' }).Count 0 -Msg '412 重试不应引入 400'

    # 判别力：Mock 强制 412 不改 ETag，故「沿用旧头重试」也能 200 —— 用请求顺序区分：
    # 两次 BIOS PATCH 之间必须夹一次 GET <BiosSettings>（即重取 ETag 后再写）。
    $biosGet  = 'GET /redfish/v1/Systems/1/Bios/Settings 200'
    $first412 = [array]::IndexOf($log, 'PATCH /redfish/v1/Systems/1/Bios/Settings 412')
    $first200 = [array]::IndexOf($log, 'PATCH /redfish/v1/Systems/1/Bios/Settings 200')
    Assert-Equal ($first412 -ge 0) $true -Msg '应记录到首次 412 的 BIOS PATCH'
    Assert-Equal (($first412 -ge 0) -and ($first200 -gt $first412)) $true -Msg ('重试 200 应出现在首次 412 之后（412@{0} / 200@{1}）' -f $first412, $first200)
    $between = @()
    if ($first412 -ge 0 -and $first200 -gt ($first412 + 1)) { $between = @($log[($first412 + 1)..($first200 - 1)]) }
    Assert-Equal @($between | Where-Object { $_ -eq $biosGet }).Count 1 -Msg ('两次 PATCH 之间应恰好 1 次 {0}（证明重取 ETag 而非沿用旧头；实际：{1}）' -f $biosGet, ($between -join ' | '))

    $retryRow = @(Import-Csv -LiteralPath $retryCsv | Where-Object { $_.字段 -eq 'MemoryInterleaving' })
    Assert-Equal $retryRow.Count 1 -Msg 'CSV 应含 MemoryInterleaving 行'
    Assert-Equal $retryRow[0].结果 '成功' -Msg ('412 后重试应成功（说明：' + $retryRow[0].说明 + '）')
} finally {
    Stop-Mock
    if ($retryCsv) { Remove-Item -LiteralPath $retryCsv -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $retryTarget -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-apply.ps1 全部通过'

