# tests/test-multibrand-bios.ps1
# Task 9 测试：Apply / Check / Step 多品牌接入（Mock 各品牌 BIOS/Settings/Pending/Job）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-bios.ps1
#
# 覆盖：
#   1. CheckAll 在 HPE/Dell/Lenovo 上运行，输出五类判定 + 末尾“未支持/待确认”分节；
#   2. Apply -Confirm -NoReboot 只写 Action=change 的变更行，needs-confirm 不写；
#   3. Lenovo 写入落 Bios/Pending；
#   4. Dell PATCH 返回 202 + Job 时轮询到完成；Job 失败仅该行失败、其余继续；
#   5. H3C 输出与既有 test-apply/test-check/test-step/test-plan/test-verdict 断言一致（子进程回归）。

$ErrorActionPreference = 'Stop'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:applyScript = Join-Path $script:rootDir 'scripts\H3C-Apply-All.ps1'
$script:checkScript = Join-Path $script:rootDir 'scripts\H3C-CheckAll.ps1'
$MockBase = Get-TestMockBase

function Invoke-ApplyAll {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:applyScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Invoke-CheckAll {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:checkScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 生成独立 StateFile，并按需把品牌属性写入 bios / settings（模拟真机属性集合）
function New-BrandState {
    param(
        [string]$Path,
        [hashtable]$Current = @{},
        [hashtable]$Pending = @{}
    )
    Set-MockDb -Path $Path
    $db = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($k in $Current.Keys) {
        if ($db.bios.Attributes.PSObject.Properties.Name -contains $k) { $db.bios.Attributes.$k = $Current[$k] }
        else { $db.bios.Attributes | Add-Member -NotePropertyName $k -NotePropertyValue $Current[$k] -Force }
    }
    foreach ($k in $Pending.Keys) {
        if ($db.settings.Attributes.PSObject.Properties.Name -contains $k) { $db.settings.Attributes.$k = $Pending[$k] }
        else { $db.settings.Attributes | Add-Member -NotePropertyName $k -NotePropertyValue $Pending[$k] -Force }
    }
    $db | ConvertTo-Json -Depth 20 | Set-Content -Path $Path -Encoding UTF8
}

function Get-LogLines {
    if ($script:MockLogFile -and (Test-Path -LiteralPath $script:MockLogFile)) {
        return @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    }
    return @()
}

function Assert-Contains {
    param([string]$Text, [string]$Needle, [string]$Msg)
    if ($Text -notmatch [regex]::Escape($Needle)) {
        Write-Output ("Assert-Contains 失败：{0}`n  未找到: {1}`n  实际输出: {2}" -f $Msg, $Needle, $Text)
        exit 1
    }
}

# ==== 1. HPE Check：覆盖 通过/已提交待重启/不符合/查询失败/需确认 + 未支持分节 ====
$state = Join-Path $env:TEMP ('mb-hpe-check-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state -Current @{
    'ProcAes' = 'Enabled'; 'IntelProcVtd' = 'Disabled'; 'ProcHyperthreading' = 'Disabled'
    'UsbControl' = 'UsbEnabled'; 'Sriov' = 'Enabled'; 'MinProcIdlePower' = 'NoCStates'
    'SerialConsoleEmulation' = 'Ansi'; 'SerialConsoleBaudRate' = 'BaudRate115200'
    'SerialConsolePort' = 'Auto'; 'PowerRegulator' = 'StaticHighPerf'
} -Pending @{
    'IntelProcVtd' = 'Enabled'
}
$hpeCsv = Join-Path $env:TEMP ('mb-hpe-check-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Brand', 'HPE', '-OutCsv', $hpeCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('HPE CheckAll 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -notmatch '^GET ' }).Count 0 -Msg 'CheckAll 应只读（全 GET）'
    Assert-Equal (Test-Path -LiteralPath $hpeCsv) $true -Msg 'HPE Check 应生成 CSV'
    $csv = Import-Csv -LiteralPath $hpeCsv
    Assert-Equal (@($csv | Where-Object { $_.Item -eq 'aes' -and $_.Verdict -eq '通过' }).Count) 1 -Msg 'HPE aes 应为通过'
    Assert-Equal (@($csv | Where-Object { $_.Item -eq 'iommu' -and $_.Verdict -eq '已提交待重启' }).Count) 1 -Msg 'HPE iommu 待生效=目标应已提交待重启'
    Assert-Equal (@($csv | Where-Object { $_.Item -eq 'smt' -and $_.Verdict -eq '不符合' }).Count) 1 -Msg 'HPE smt 应为不符合'
    Assert-Equal (@($csv | Where-Object { $_.Item -eq 'core_performance_boost' -and $_.Verdict -eq '查询失败' }).Count) 1 -Msg 'HPE 缺失属性应查询失败'
    Assert-Equal (@($csv | Where-Object { $_.Verdict -eq '需确认' }).Count -gt 0) $true -Msg 'HPE 应有需确认（needs-confirm 分节）'
    Assert-Equal (@($csv | Where-Object { $_.Verdict -eq '未支持' }).Count -gt 0) $true -Msg 'HPE 应有未支持分节'
    Assert-Contains $r.Output '待确认（品牌映射缺失）' 'CheckAll 屏幕输出应含待确认分节标题'
    Assert-Contains $r.Output '未支持' 'CheckAll 屏幕输出应含未支持分节'
    # H3C 专属检查（NetworkProtocol / Storages / 账号）不应在非 H3C 执行
    Assert-Equal ($log -contains 'GET /redfish/v1/Managers/1/NetworkProtocol 200') $false -Msg '非 H3C 不应读取 H3C NetworkProtocol'
    Assert-Equal (@($log | Where-Object { $_ -match 'Storages' }).Count) 0 -Msg '非 H3C 不应读取 H3C Storages'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $hpeCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 2. Lenovo / Dell Check：可运行、只读、带未支持分节 ====
foreach ($brand in @('Lenovo', 'Dell')) {
    $state = Join-Path $env:TEMP ('mb-' + $brand + '-check-' + [guid]::NewGuid().ToString('N') + '.json')
    New-BrandState -Path $state
    $csvPath = Join-Path $env:TEMP ('mb-' + $brand + '-check-' + [guid]::NewGuid().ToString('N') + '.csv')
    Start-Mock -AuthMode Basic -Brand $brand -StateFile $state
    try {
        $r = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Brand', $brand, '-OutCsv', $csvPath)
        Assert-Equal $r.ExitCode 0 -Msg ("$brand CheckAll 应正常退出(0)（输出：" + $r.Output + '）')
        $log = Get-LogLines
        Assert-Equal @($log | Where-Object { $_ -notmatch '^GET ' }).Count 0 -Msg "$brand CheckAll 应只读"
        $csv = Import-Csv -LiteralPath $csvPath
        Assert-Equal (@($csv | Where-Object { $_.Verdict -eq '需确认' }).Count -gt 0) $true -Msg "$brand 应有需确认项"
        Assert-Equal (@($csv | Where-Object { $_.Verdict -eq '未支持' }).Count -gt 0) $true -Msg "$brand 应有未支持项"
    } finally {
        Stop-Mock
        Remove-Item -LiteralPath $csvPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    }
}

# ==== 3. HPE Apply：只写 Action=change 行，needs-confirm 不写，不执行 H3C 专属 PATCH ====
$state = Join-Path $env:TEMP ('mb-hpe-apply-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state -Current @{
    'ProcAes' = 'Disabled'; 'IntelProcVtd' = 'Disabled'; 'ProcHyperthreading' = 'Enabled'
    'UsbControl' = 'UsbEnabled'; 'Sriov' = 'Enabled'; 'MinProcIdlePower' = 'NoCStates'
    'SerialConsoleEmulation' = 'Ansi'; 'SerialConsoleBaudRate' = 'BaudRate115200'
    'ProcTurbo' = 'Disabled'; 'SerialConsolePort' = 'Auto'; 'PowerRegulator' = 'StaticHighPerf'
}
$applyCsv = Join-Path $env:TEMP ('mb-hpe-apply-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-Brand', 'HPE', '-Confirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('HPE Apply 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    # make-sure 语义纠正后，mapped 的 make-sure 项（aes）也会在需要时写入；共 4 个 change 行
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 4 -Msg 'HPE 应写 4 个 change 行（aes/iommu/terminal_type/core_performance_boost）'
    Assert-Equal @($log | Where-Object { $_ -match '^PATCH /redfish/v1/Managers/1/NetworkProtocol' }).Count 0 -Msg '非 H3C 不应 PATCH NetworkProtocol'
    Assert-Equal @($log | Where-Object { $_ -match '^POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset' }).Count 0 -Msg '-NoReboot 不应重启'
    $db = Get-Content -LiteralPath $state -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db.settings.Attributes.IntelProcVtd 'Enabled' -Msg 'HPE iommu 应写入待生效值'
    Assert-Equal $db.settings.Attributes.SerialConsoleEmulation 'Vt100' -Msg 'HPE 串口终端应写入 Vt100'
    Assert-Equal $db.settings.Attributes.ProcTurbo 'Enabled' -Msg 'HPE core_performance_boost 应写入'
    Assert-Equal $db.settings.Attributes.ProcAes 'Enabled' -Msg 'HPE make-sure 项（aes）应写入（语义：确保目标值）'
    $csv = Import-Csv -LiteralPath $applyCsv
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'ProcAes' -and $_.结果 -eq '成功' }).Count) 1 -Msg 'HPE make-sure 行（ProcAes）应成功'
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'IntelProcVtd' -and $_.结果 -eq '成功' }).Count) 1 -Msg 'HPE iommu 应成功'
    # 能力门控：HPE 在 Task 10 已声明 accountsWrite=true → 账号写入应实际发生，不再出现跳过提示
    Assert-Equal (@($log | Where-Object { $_ -match '^(PATCH|POST) /redfish/v1/AccountService/Accounts' }).Count -ge 2) $true -Msg 'HPE Apply 应写入账号集合'
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/Accounts/1 200') $true -Msg 'HPE 应重置 admin 密码'
    Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') $true -Msg 'HPE 应创建 taobao'
    Assert-Equal ($r.Output -match '已跳过账号') $false -Msg 'HPE 不应出现账号跳过提示'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 3b. needs-confirm 行即使 -IncludeConfirm 也不写；CheckAll 显示需确认 ====
$tmpHpeNcMap = Join-Path $env:TEMP ('mb-hpe-nc-map-' + [guid]::NewGuid().ToString('N') + '.json')
$hpeNcMap = @{
    brand = 'HPE'
    items = @{
        iommu = @{ status = 'needs-confirm'; attributes = @(@{ name = 'IntelProcVtd'; target = 'Enabled' }); reason = '属性名待真机确认' }
    }
}
[IO.File]::WriteAllText($tmpHpeNcMap, ($hpeNcMap | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
$state = Join-Path $env:TEMP ('mb-hpe-nc-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state -Current @{ 'IntelProcVtd' = 'Disabled' }
$applyCsv = Join-Path $env:TEMP ('mb-hpe-nc-' + [guid]::NewGuid().ToString('N') + '.csv')
$checkCsv = Join-Path $env:TEMP ('mb-hpe-nc-check-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'HPE' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-Brand', 'HPE', '-MapPath', $tmpHpeNcMap, '-IncludeConfirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('HPE needs-confirm Apply 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 0 -Msg 'needs-confirm 行即使 -IncludeConfirm 也不得 PATCH'
    $db = Get-Content -LiteralPath $state -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal (([string]$db.settings.Attributes.IntelProcVtd) -ne 'Enabled') $true -Msg 'needs-confirm 行不得写入待生效值'
    $csv = Import-Csv -LiteralPath $applyCsv
    $ncRow = @($csv | Where-Object { $_.字段 -eq 'IntelProcVtd' })
    Assert-Equal $ncRow.Count 1
    Assert-Equal ([string]$ncRow[0].结果) '跳过' -Msg 'needs-confirm 行应跳过'
    Assert-Equal ([string]$ncRow[0].说明 -match 'needs-confirm') $true -Msg '跳过说明应指明 needs-confirm'

    # CheckAll：同一映射下应判 需确认，并在“待确认”分节列出
    $rc = Invoke-CheckAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Brand', 'HPE', '-MapPath', $tmpHpeNcMap, '-OutCsv', $checkCsv)
    Assert-Equal $rc.ExitCode 0 -Msg ('HPE needs-confirm CheckAll 应正常退出(0)（输出：' + $rc.Output + '）')
    $ccsv = Import-Csv -LiteralPath $checkCsv
    $checkRow = @($ccsv | Where-Object { $_.Item -eq 'iommu' })
    Assert-Equal $checkRow.Count 1
    Assert-Equal ([string]$checkRow[0].Verdict) '需确认' -Msg 'needs-confirm 行 CheckAll 应判需确认'
    Assert-Equal ([string]$checkRow[0].Category) '待确认' -Msg 'needs-confirm 行 CheckAll 应归入待确认'
    Assert-Contains $rc.Output '待确认（品牌映射）' 'CheckAll 屏幕输出应在待确认分节列出 needs-confirm 行'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $checkCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmpHpeNcMap -Force -ErrorAction SilentlyContinue
}

# ==== 4. Lenovo Apply：写入落 Bios/Pending；needs-confirm 不写 ====
$tmpLenovoMap = Join-Path $env:TEMP ('mb-lenovo-map-' + [guid]::NewGuid().ToString('N') + '.json')
$lenovoMap = @{
    brand = 'Lenovo'
    items = @{
        iommu     = @{ status = 'mapped'; attributes = @(@{ name = 'Processors_CStates'; target = 'Disable' }) }
        boot_mode = @{ status = 'needs-confirm'; attributes = @(@{ name = 'BootModes_SystemBootMode'; target = 'UEFI' }); reason = '取值待确认' }
    }
}
[IO.File]::WriteAllText($tmpLenovoMap, ($lenovoMap | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
$state = Join-Path $env:TEMP ('mb-lenovo-apply-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state -Current @{
    'Processors_CStates' = 'Enable'; 'BootModes_SystemBootMode' = 'Legacy'
}
$applyCsv = Join-Path $env:TEMP ('mb-lenovo-apply-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'Lenovo' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-Brand', 'Lenovo', '-MapPath', $tmpLenovoMap, '-Confirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('Lenovo Apply 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Pending 200' }).Count 1 -Msg 'Lenovo 写入应落 Bios/Pending（1 次）'
    Assert-Equal @($log | Where-Object { $_ -match '^PATCH /redfish/v1/Systems/1/Bios/Settings' }).Count 0 -Msg 'Lenovo 不应写 Bios/Settings'
    $db = Get-Content -LiteralPath $state -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db.settings.Attributes.Processors_CStates 'Disable' -Msg 'Lenovo mapped change 应写入 Pending'
    Assert-Equal (([string]$db.settings.Attributes.BootModes_SystemBootMode) -ne 'UEFI') $true -Msg 'Lenovo needs-confirm 不应写入'
    $csv = Import-Csv -LiteralPath $applyCsv
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'Processors_CStates' -and $_.结果 -eq '成功' }).Count) 1 -Msg 'Lenovo change 行应成功'
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'BootModes_SystemBootMode' -and $_.结果 -eq '跳过' }).Count) 1 -Msg 'Lenovo needs-confirm 行应跳过'
    # Task 10：Lenovo accountsWrite=true / accountsCreate=manual → admin 可改密，taobao 跳过并给手动步骤，
    # 且账号跳过不阻断前面的 BIOS 写入
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/Accounts/1 200') $true -Msg 'Lenovo 应重置 admin 密码'
    Assert-Equal (@($log | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts' }).Count) 0 -Msg 'Lenovo 不应 POST 创建账号'
    Assert-Equal (@($csv | Where-Object { $_.类型 -eq '账号' -and $_.字段 -eq 'admin' -and $_.结果 -eq '成功' }).Count) 1 -Msg 'Lenovo admin 改密应成功'
    Assert-Equal (@($csv | Where-Object { $_.类型 -eq '账号' -and $_.字段 -eq 'taobao' -and $_.结果 -eq '跳过' -and $_.说明 -match '手动' }).Count) 1 -Msg 'Lenovo taobao 应跳过并给手动步骤'
    Assert-Contains $r.Output '手动' 'Lenovo Apply 屏幕输出应含手动建号步骤'
    Assert-Equal (@($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Pending 200' }).Count) 1 -Msg 'Lenovo 账号跳过不应影响 BIOS 写入'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmpLenovoMap -Force -ErrorAction SilentlyContinue
}

# ==== 5. Dell Apply：PATCH 202 + Job 轮询到完成 ====
$tmpDellMap = Join-Path $env:TEMP ('mb-dell-map-' + [guid]::NewGuid().ToString('N') + '.json')
$dellMap = @{
    brand = 'Dell'
    items = @{
        iommu = @{ status = 'mapped'; attributes = @(@{ name = 'ProcVirtualization'; target = 'Enabled' }) }
        usb3  = @{ status = 'mapped'; attributes = @(@{ name = 'UsbPort'; target = 'Enabled' }) }
    }
}
[IO.File]::WriteAllText($tmpDellMap, ($dellMap | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
$state = Join-Path $env:TEMP ('mb-dell-apply-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state -Current @{ 'ProcVirtualization' = 'Disabled'; 'UsbPort' = 'Disabled' }
$applyCsv = Join-Path $env:TEMP ('mb-dell-apply-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'Dell' -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-Brand', 'Dell', '-MapPath', $tmpDellMap, '-Confirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('Dell Apply 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/System.Embedded.1/Bios/Settings 202' }).Count 2 -Msg 'Dell 应 2 次 202（Job 异步）'
    Assert-Equal (@($log | Where-Object { $_ -match '^GET /redfish/v1/Managers/iDRAC\.Embedded\.1/Jobs/' }).Count -ge 4) $true -Msg 'Dell 应对每个 Job 轮询到完成'
    $db = Get-Content -LiteralPath $state -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db.settings.Attributes.ProcVirtualization 'Enabled' -Msg 'Dell Job 完成后应从待生效值读回 Enabled'
    Assert-Equal $db.settings.Attributes.UsbPort 'Enabled' -Msg 'Dell 第二行 Job 应同样完成'
    $csv = Import-Csv -LiteralPath $applyCsv
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'ProcVirtualization' -and $_.结果 -eq '成功' }).Count) 1 -Msg 'Dell 第一行应成功'
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'UsbPort' -and $_.结果 -eq '成功' }).Count) 1 -Msg 'Dell 第二行应成功'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 6. Dell Job 失败：仅该行失败，其余继续 ====
$state = Join-Path $env:TEMP ('mb-dell-fail-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state -Current @{ 'ProcVirtualization' = 'Disabled'; 'UsbPort' = 'Disabled' }
$applyCsv = Join-Path $env:TEMP ('mb-dell-fail-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -Brand 'Dell' -StateFile $state -FailDellJobFor 'ProcVirtualization'
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-Brand', 'Dell', '-MapPath', $tmpDellMap, '-Confirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('Dell Job 失败场景应正常退出(0)（输出：' + $r.Output + '）')
    $csv = Import-Csv -LiteralPath $applyCsv
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'ProcVirtualization' -and $_.结果 -eq '失败' }).Count) 1 -Msg 'Dell 失败 Job 对应行应标记失败'
    Assert-Equal (@($csv | Where-Object { $_.字段 -eq 'UsbPort' -and $_.结果 -eq '成功' }).Count) 1 -Msg 'Dell 后续行应继续并成功'
    $db = Get-Content -LiteralPath $state -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db.settings.Attributes.UsbPort 'Enabled' -Msg 'Dell 后续行 Job 仍应完成'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmpDellMap -Force -ErrorAction SilentlyContinue
}

# ==== 7. H3C Apply：能力门控不误伤，账号写入仍发生 ====
$state = Join-Path $env:TEMP ('mb-h3c-apply-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $state
$applyCsv = Join-Path $env:TEMP ('mb-h3c-apply-' + [guid]::NewGuid().ToString('N') + '.csv')
Start-Mock -AuthMode Basic -StateFile $state
try {
    $env:H3C_AUTO_YES = 'Y'
    $r = Invoke-ApplyAll @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
                           '-AdminPassword', 'admin123456', '-TaobaoPassword', 'Taobao1234',
                           '-MemoryInterleave', 'Socket',
                           '-ManifestPath', (Join-Path $script:rootDir 'scripts\bios-targets.json'),
                           '-Confirm', '-NoReboot', '-OutCsv', $applyCsv)
    Assert-Equal $r.ExitCode 0 -Msg ('H3C Apply 应正常退出(0)（输出：' + $r.Output + '）')
    $log = Get-LogLines
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/PasswordPolicy 200') $true -Msg 'H3C 仍应关闭密码复杂度（能力门控未误伤）'
    Assert-Equal ($log -contains 'PATCH /redfish/v1/AccountService/Accounts/1 200') $true -Msg 'H3C 仍应重置 admin 密码'
    Assert-Equal ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') $true -Msg 'H3C 仍应创建 taobao'
    Assert-Equal ($r.Output -match '已跳过账号') $false -Msg 'H3C 不应出现账号跳过提示'
} finally {
    Stop-Mock
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $applyCsv -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 8. H3C 回归：既有测试断言必须保持一致（子进程运行既有测试） ====
foreach ($t in @('test-plan.ps1', 'test-verdict.ps1', 'test-apply.ps1', 'test-check.ps1', 'test-step.ps1')) {
    $p = Join-Path $script:testRoot $t
    $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p | Out-String)
    Assert-Equal $LASTEXITCODE 0 -Msg ("H3C 回归 $t 应通过（输出：" + $out + '）')
}

# ==== 9. Xorcore：BIOS 可读、注册表壳可跟随、PATCH 需要 If-Match ====
$state = Join-Path $env:TEMP ('mb-xorcore-bios-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state
Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch -StateFile $state
try {
    $hdr = @{ Authorization = ('Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('admin:admin'))) }
    $bios = Invoke-RestMethod -Uri "$MockBase/redfish/v1/Systems/1/Bios" -Headers $hdr
    Assert-Equal ([string]$bios.Attributes.IOMMU) 'Enabled' 'Xorcore BIOS 样本'
    Assert-Equal ([string]$bios.AttributeRegistry) 'BiosAttributeRegistrySLH2041028' 'Xorcore AttributeRegistry'
    $reg = Invoke-RestMethod -Uri "$MockBase/redfish/v1/Registries/BiosAttributeRegistrySLH2041028" -Headers $hdr
    Assert-Equal (@($reg.Location).Count) 1 '注册表壳应带 Location'
    $regCol = Invoke-RestMethod -Uri "$MockBase/redfish/v1/Registries" -Headers $hdr
    $regIds = @($regCol.Members | ForEach-Object { [string]$_.'@odata.id' })
    Assert-Equal ($regIds -contains '/redfish/v1/Registries/BiosAttributeRegistrySLH2041028') $true '/Registries 应列出该注册表 id'

    # 注册表本体（RegistryStore）应带 @odata.id，供 Complete-RfRegistryResolution 写入 BiosRegistry
    $storeDoc = Invoke-RestMethod -Uri "$MockBase/redfish/v1/RegistryStore/AttributeRegistries/en/BiosAttributeRegistrySLH2041028.json" -Headers $hdr
    Assert-Equal ([string]$storeDoc.'@odata.id') '/redfish/v1/RegistryStore/AttributeRegistries/en/BiosAttributeRegistrySLH2041028.json' 'RegistryStore 本体应带 @odata.id'

    # 连接后走真实解析链，确认 Resolve-RegistryDoc 跟随 Location
    Connect-HDM -Base $MockBase -User 'admin' -Pass 'admin'
    $regDoc = Get-BiosRegistry
    Assert-Equal (@($regDoc.RegistryEntries[0].Attributes).Count -ge 21) $true '注册表本体应被解析到'

    # -RequireIfMatch：缺 If-Match → 412；携带当前 ETag → 200 且 ETag 递增
    $patchBody = '{"Attributes":{"IOMMU":"Disabled"}}'
    $code = 0
    try {
        $null = Invoke-RestMethod -Method Patch -Uri "$MockBase/redfish/v1/Systems/1/Bios/Settings" -Headers $hdr -ContentType 'application/json' -Body $patchBody
        $code = 200
    } catch {
        $code = [int]$_.Exception.Response.StatusCode
    }
    Assert-Equal $code 412 '缺 If-Match 的 PATCH 应返回 412'
    $hdrEtag = @{ Authorization = $hdr.Authorization; 'If-Match' = 'W/"1"' }
    $resp = Invoke-WebRequest -Method Patch -UseBasicParsing -Uri "$MockBase/redfish/v1/Systems/1/Bios/Settings" -Headers $hdrEtag -ContentType 'application/json' -Body $patchBody
    Assert-Equal ([int]$resp.StatusCode) 200 '携带当前 ETag 的 PATCH 应返回 200'
    Assert-Equal ([string]$resp.Headers['ETag']) 'W/"2"' 'PATCH 成功后 ETag 应递增'

    # 过期 ETag（W/"1" 已失效）再写 → 412
    $code = 0
    try {
        $null = Invoke-RestMethod -Method Patch -Uri "$MockBase/redfish/v1/Systems/1/Bios/Settings" -Headers $hdrEtag -ContentType 'application/json' -Body $patchBody
        $code = 200
    } catch {
        $code = [int]$_.Exception.Response.StatusCode
    }
    Assert-Equal $code 412 'If-Match 与当前 ETag 不一致的 PATCH 应返回 412'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
}

# ==== 10. 非品牌 Mock 的 -RequireIfMatch：成功写后 ETag 递增，旧 ETag 再写 412 ====
$state2 = Join-Path $env:TEMP ('mb-plain-bios-' + [guid]::NewGuid().ToString('N') + '.json')
New-BrandState -Path $state2
Start-Mock -AuthMode Basic -RequireIfMatch -StateFile $state2
try {
    $hdr2 = @{ Authorization = ('Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('admin:admin'))) }
    $patchBody2 = '{"Attributes":{"BootMode":"Legacy"}}'
    $hdrOld = @{ Authorization = $hdr2.Authorization; 'If-Match' = 'W/"1"' }
    $resp1 = Invoke-WebRequest -Method Patch -UseBasicParsing -Uri "$MockBase/redfish/v1/Systems/1/Bios/Settings" -Headers $hdrOld -ContentType 'application/json' -Body $patchBody2
    Assert-Equal ([int]$resp1.StatusCode) 200 '非品牌：首次携带 ETag 的 PATCH 应返回 200'
    Assert-Equal ([string]$resp1.Headers['ETag']) 'W/"2"' '非品牌：PATCH 成功后 ETag 应递增'

    # 旧 ETag（W/"1"）已失效 → 412
    $code2 = 0
    try {
        $null = Invoke-RestMethod -Method Patch -Uri "$MockBase/redfish/v1/Systems/1/Bios/Settings" -Headers $hdrOld -ContentType 'application/json' -Body $patchBody2
        $code2 = 200
    } catch {
        $code2 = [int]$_.Exception.Response.StatusCode
    }
    Assert-Equal $code2 412 '非品牌：旧 ETag 再写应返回 412'

    # 新 ETag（W/"2"）→ 200
    $hdrNew = @{ Authorization = $hdr2.Authorization; 'If-Match' = 'W/"2"' }
    $resp2 = Invoke-WebRequest -Method Patch -UseBasicParsing -Uri "$MockBase/redfish/v1/Systems/1/Bios/Settings" -Headers $hdrNew -ContentType 'application/json' -Body $patchBody2
    Assert-Equal ([int]$resp2.StatusCode) 200 '非品牌：新 ETag 的 PATCH 应返回 200'
} finally {
    Stop-Mock
    Remove-Item -LiteralPath $state2 -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-multibrand-bios.ps1 全部通过'
