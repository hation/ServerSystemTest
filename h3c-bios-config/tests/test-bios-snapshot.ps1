# tests/test-bios-snapshot.ps1
# BIOS 配置快照与恢复端到端测试：H3C-Bios-Snapshot.ps1（Snapshot / Verify / Restore）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-snapshot.ps1（cwd=h3c-bios-config）
#
# 覆盖设计文档第 10 节 9 个用例：
#   1. Snapshot 生成合法 JSON（version=2、含 bios/settings attributes、账号无 Password 字段）
#   2. 未改动时 Verify exit 0
#   3. 篡改快照 bios.attributes.IOMMU 后 Verify exit 2 且输出含 IOMMU
#   4. PATCH Settings 模拟测试改动后 Restore 回写，Settings 恢复快照值，日志无 ResetBios/ChangePassword
#   5. 再次 Restore 无差异、输出"无需恢复"、不产生第二次 Settings PATCH
#   6. 快照 SN 不一致 → Verify exit 3
#   7. -IncludeNetwork 未配 -AllowIrreversible → Restore exit 3 且无 Settings PATCH
#   8. 快照含当前不存在的字段 → Restore exit 0 且输出/skipped 含该字段
#   9. -Reboot 产生 POST ComputerSystem.Reset 且 exit 0
#
# 说明：
#   - 被测脚本一律子进程调用（powershell -File），以 $LASTEXITCODE 断言退出码；
#   - Mock 默认使用独立端口 19096（Basic），避免与其他测试的 19080 冲突；由 runner 启动时跟随
#     环境变量 H3C_TEST_PORT（并行分配给本测试的 191xx），直接单跑时回退 19096；结束必定 Stop-Mock；
#   - 每个用例各用一份临时快照副本，互不污染；临时目录测试结束清理。

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')

$script:rootDir = Split-Path -Parent $PSScriptRoot
$script:snapshotScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
$script:MockPort = 19096
if (-not [string]::IsNullOrWhiteSpace($env:H3C_TEST_PORT)) { $script:MockPort = [int]$env:H3C_TEST_PORT }
$script:MockBase = "http://127.0.0.1:$($script:MockPort)"

$script:passCount = 0
$script:failCount = 0

# 断言：成功仅计数，失败打印并累计（不立即退出，便于一次看全）
function Assert-True {
    param($Condition, [string]$Msg = '')
    if ($Condition) {
        $script:passCount++
    } else {
        $script:failCount++
        Write-Output ("FAIL: {0}" -f $Msg)
    }
}

function Assert-Equal {
    param($Actual, $Expected, [string]$Msg = '')
    $ok = $false
    if ($null -eq $Actual -and $null -eq $Expected) {
        $ok = $true
    } elseif ($null -eq $Actual -or $null -eq $Expected) {
        $ok = $false
    } else {
        $ok = ([string]$Actual -eq [string]$Expected)
    }
    if ($ok) {
        $script:passCount++
    } else {
        $script:failCount++
        Write-Output ("FAIL: {0}（实际：{1}；期望：{2}）" -f $Msg, $Actual, $Expected)
    }
}

# 端口可用性：能建立 TCP 连接说明已被占用
function Test-PortFree {
    param([int]$Port)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $client.Connect('127.0.0.1', $Port)
        return $false
    } catch {
        return $true
    } finally {
        $client.Close()
    }
}

# 子进程调用被测脚本，合并 stdout+stderr
function Invoke-SnapshotScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:snapshotScript) + $ArgList
    $out = (& powershell.exe @psArgs 2>&1 | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 直接用 curl 读 Redfish 资源（测试进程内）
function Invoke-RfGet {
    param([string]$Path)
    $text = (& curl.exe -sk --http1.1 --noproxy '*' --connect-timeout 5 --max-time 15 "$($script:MockBase)$Path" 2>$null | Out-String)
    return ($text | ConvertFrom-Json)
}

# 直接用 curl PATCH；body 写临时文件避免 PowerShell 5.1 参数引号丢失，返回 HTTP 状态码
function Invoke-RfPatch {
    param([string]$Path, [string]$Json)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp, $Json, (New-Object System.Text.UTF8Encoding($false)))
        $code = (& curl.exe -sk --http1.1 --noproxy '*' -X PATCH -H 'Content-Type: application/json' `
                --data-binary "@$tmp" -o NUL -w '%{http_code}' --connect-timeout 5 --max-time 15 `
                "$($script:MockBase)$Path" 2>$null | Out-String)
        return $code.Trim()
    } finally {
        Remove-Item -Force -LiteralPath $tmp -ErrorAction SilentlyContinue
    }
}

function Get-MockLog {
    if ([string]::IsNullOrWhiteSpace($script:MockLogFile)) { return @() }
    if (-not (Test-Path -LiteralPath $script:MockLogFile)) { return @() }
    return @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
}

function Get-SettingsPatchCount {
    return @((Get-MockLog) | Where-Object { $_ -like 'PATCH /redfish/v1/Systems/1/Bios/Settings *' }).Count
}

function Read-SnapshotJson {
    param([string]$Path)
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Save-SnapshotJson {
    param($Doc, [string]$Path)
    [IO.File]::WriteAllText($Path, ($Doc | ConvertTo-Json -Depth 12), (New-Object System.Text.UTF8Encoding($false)))
}

# 端口预检：被占用直接失败，避免误连到其他服务
if (-not (Test-PortFree $script:MockPort)) {
    Write-Output ("FAIL: 端口 {0} 已被占用，无法启动 Mock" -f $script:MockPort)
    Write-Output ("通过 {0} / 失败 {1}" -f $script:passCount, ($script:failCount + 1))
    exit 1
}

$script:workDir = Join-Path $env:TEMP ('bios-snapshot-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $script:workDir -Force | Out-Null
$script:snapshotPath = Join-Path $script:workDir 'snapshot.json'
$script:stdArgs = @('-Base', $script:MockBase, '-User', 'admin', '-Pass', 'admin')

try {
    Start-Mock -Port $script:MockPort -AuthMode Basic

    # ==== 1. Snapshot：exit 0；文件存在；version=1；bios.attributes.IOMMU 存在；accounts 无 Password ====
    $r1 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Snapshot', '-SnapshotPath', $script:snapshotPath))
    Assert-Equal $r1.ExitCode 0 ("Snapshot 应 exit 0（输出：{0}）" -f $r1.Output)
    Assert-True (Test-Path -LiteralPath $script:snapshotPath -PathType Leaf) 'Snapshot 应生成快照文件'
    $snap = Read-SnapshotJson $script:snapshotPath
    Assert-Equal ([int]$snap.version) 2 '快照 version 应为 2（Task 12 起）'
    Assert-True ($null -ne $snap.bios -and $null -ne $snap.bios.attributes) '快照应含 bios.attributes'
    Assert-True ($null -ne $snap.bios.attributes.PSObject.Properties['IOMMU']) '快照应含 bios.attributes.IOMMU'
    Assert-True ($null -ne $snap.settings -and $null -ne $snap.settings.attributes) '快照应含 settings.attributes'
    $accounts = @($snap.accounts)
    Assert-True ($accounts.Count -ge 1) '账户快照应至少包含 1 个账号'
    foreach ($acc in $accounts) {
        Assert-True (@($acc.PSObject.Properties.Name) -notcontains 'Password') ("账号 {0} 不应包含 Password 字段" -f $acc.userName)
    }

    # ==== 2. 未改动 Verify：exit 0 ====
    $r2 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Verify', '-SnapshotPath', $script:snapshotPath))
    Assert-Equal $r2.ExitCode 0 ("未改动时 Verify 应 exit 0（输出：{0}）" -f $r2.Output)
    Assert-True ($r2.Output -match '配置与快照一致') '未改动时 Verify 应提示配置与快照一致'

    # ==== 3. 快照副本 bios.attributes.IOMMU='Enabled' → Verify exit 2 且输出含 IOMMU ====
    $snap3 = Join-Path $script:workDir 'snapshot-verify-modified.json'
    Copy-Item -LiteralPath $script:snapshotPath -Destination $snap3 -Force
    $doc3 = Read-SnapshotJson $snap3
    $doc3.bios.attributes.IOMMU = 'Enabled'
    Save-SnapshotJson $doc3 $snap3
    $r3 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Verify', '-SnapshotPath', $snap3))
    Assert-Equal $r3.ExitCode 2 ("篡改快照后 Verify 应 exit 2（输出：{0}）" -f $r3.Output)
    Assert-True ($r3.Output -match 'IOMMU') 'Verify 差异输出应含 IOMMU'

    # ==== 4. curl PATCH Settings IOMMU=Enabled → Restore 原始快照 exit 0 → GET Settings 回读 Disabled ====
    $settings0 = Invoke-RfGet '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal ([string]$settings0.Attributes.IOMMU) 'Disabled' '用例前置：样本 Settings 的 IOMMU 应为 Disabled'
    $patchCode = Invoke-RfPatch '/redfish/v1/Systems/1/Bios/Settings' '{"Attributes":{"IOMMU":"Enabled"}}'
    Assert-Equal $patchCode '200' '模拟测试改动：PATCH Settings IOMMU=Enabled 应返回 200'
    $settingsChanged = Invoke-RfGet '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal ([string]$settingsChanged.Attributes.IOMMU) 'Enabled' 'PATCH 后 Settings 的 IOMMU 应为 Enabled'
    $r4 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $script:snapshotPath))
    Assert-Equal $r4.ExitCode 0 ("Restore 应 exit 0（输出：{0}）" -f $r4.Output)
    $settingsRestored = Invoke-RfGet '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal ([string]$settingsRestored.Attributes.IOMMU) 'Disabled' 'Restore 后 Settings 的 IOMMU 应回读为 Disabled'
    $log4 = (Get-MockLog) -join "`n"
    Assert-True ($log4 -notmatch 'ResetBios') 'Restore 全过程日志不得出现 ResetBios'
    Assert-True ($log4 -notmatch 'ChangePassword') 'Restore 全过程日志不得出现 ChangePassword'

    # ==== 5. 再次 Restore：exit 0、输出"无需恢复"、Settings PATCH 次数不增加 ====
    $patchBefore5 = Get-SettingsPatchCount
    $r5 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $script:snapshotPath))
    Assert-Equal $r5.ExitCode 0 ("再次 Restore 应 exit 0（输出：{0}）" -f $r5.Output)
    Assert-True ($r5.Output -match '无需恢复') '再次 Restore 应输出"无需恢复"'
    $patchAfter5 = Get-SettingsPatchCount
    Assert-Equal $patchAfter5 $patchBefore5 '再次 Restore 不应新增 Settings PATCH'

    # ==== 6. 快照副本 server.serialNumber='MISMATCH' → Verify exit 3 ====
    $snap6 = Join-Path $script:workDir 'snapshot-sn-mismatch.json'
    Copy-Item -LiteralPath $script:snapshotPath -Destination $snap6 -Force
    $doc6 = Read-SnapshotJson $snap6
    $doc6.server.serialNumber = 'MISMATCH'
    Save-SnapshotJson $doc6 $snap6
    $r6 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Verify', '-SnapshotPath', $snap6))
    Assert-Equal $r6.ExitCode 3 ("SN 不一致时 Verify 应 exit 3（输出：{0}）" -f $r6.Output)

    # ==== 7. Restore -IncludeNetwork（无 -AllowIrreversible）→ exit 3，且无 Settings PATCH ====
    $patchBefore7 = Get-SettingsPatchCount
    $r7 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $script:snapshotPath, '-IncludeNetwork'))
    Assert-Equal $r7.ExitCode 3 ("-IncludeNetwork 未配 -AllowIrreversible 应 exit 3（输出：{0}）" -f $r7.Output)
    Assert-True ($r7.Output -match 'AllowIrreversible') '拦截输出应说明需要 -AllowIrreversible'
    $patchAfter7 = Get-SettingsPatchCount
    Assert-Equal $patchAfter7 $patchBefore7 '被护栏拦截时不应产生 Settings PATCH'

    # ==== 8. 快照副本 settings.attributes 加 NoSuchField='X' → Restore exit 0，输出/skipped 含 NoSuchField ====
    $snap8 = Join-Path $script:workDir 'snapshot-unknown-field.json'
    Copy-Item -LiteralPath $script:snapshotPath -Destination $snap8 -Force
    $doc8 = Read-SnapshotJson $snap8
    $doc8.settings.attributes | Add-Member -NotePropertyName 'NoSuchField' -NotePropertyValue 'X' -Force
    Save-SnapshotJson $doc8 $snap8
    $r8 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $snap8))
    Assert-Equal $r8.ExitCode 0 ("未知字段应被跳过、Restore 仍 exit 0（输出：{0}）" -f $r8.Output)
    Assert-True ($r8.Output -match 'NoSuchField') 'Restore 输出/skipped 应含 NoSuchField'
    Assert-True ($r8.Output -match '跳过') 'Restore 应打印跳过分组'

    # ==== 9. PATCH Settings 改 IOMMU 后 Restore -Reboot：exit 0，日志含 ComputerSystem.Reset POST ====
    $patchCode9 = Invoke-RfPatch '/redfish/v1/Systems/1/Bios/Settings' '{"Attributes":{"IOMMU":"Enabled"}}'
    Assert-Equal $patchCode9 '200' '用例 9 前置：PATCH Settings IOMMU=Enabled 应返回 200'
    $r9 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $script:snapshotPath, '-Reboot', '-RebootTimeoutSec', '60'))
    Assert-Equal $r9.ExitCode 0 ("Restore -Reboot 应 exit 0（输出：{0}）" -f $r9.Output)
    $log9 = (Get-MockLog) -join "`n"
    Assert-True ($log9 -match 'POST /redfish/v1/Systems/1/Actions/ComputerSystem\.Reset') 'Restore -Reboot 应产生 ComputerSystem.Reset POST'
    $settingsFinal = Invoke-RfGet '/redfish/v1/Systems/1/Bios/Settings'
    Assert-Equal ([string]$settingsFinal.Attributes.IOMMU) 'Disabled' 'Restore -Reboot 后 Settings 的 IOMMU 应为 Disabled'

    # ==== 10. Restore -IncludeAccounts（无 -AllowIrreversible）→ exit 3，且无账号 PATCH ====
    $accPatchBefore10 = @((Get-MockLog) | Where-Object { $_ -like 'PATCH /redfish/v1/AccountService/Accounts/*' }).Count
    $r10 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $script:snapshotPath, '-IncludeAccounts'))
    Assert-Equal $r10.ExitCode 3 ("-IncludeAccounts 未配 -AllowIrreversible 应 exit 3（输出：{0}）" -f $r10.Output)
    Assert-True ($r10.Output -match 'AllowIrreversible') '账号恢复拦截输出应说明需要 -AllowIrreversible'
    $accPatchAfter10 = @((Get-MockLog) | Where-Object { $_ -like 'PATCH /redfish/v1/AccountService/Accounts/*' }).Count
    Assert-Equal $accPatchAfter10 $accPatchBefore10 '被护栏拦截时不应产生账号 PATCH'

    # ==== 11. Restore -IncludeAccounts -AllowIrreversible：还原 RoleId/Enabled；缺失账号 skipped；不写密码 ====
    $accCode = Invoke-RfPatch '/redfish/v1/AccountService/Accounts/1' '{"RoleId":"Operator","Enabled":false}'
    Assert-Equal $accCode '200' '用例 11 前置：改 admin 角色/启停应返回 200'
    $accChanged = Invoke-RfGet '/redfish/v1/AccountService/Accounts/1'
    Assert-Equal ([string]$accChanged.RoleId) 'Operator' '前置：admin RoleId 应为 Operator'
    Assert-Equal ([string]$accChanged.Enabled) 'False' '前置：admin Enabled 应为 False'
    $snap11 = Join-Path $script:workDir 'snapshot-accounts.json'
    Copy-Item -LiteralPath $script:snapshotPath -Destination $snap11 -Force
    $doc11 = Read-SnapshotJson $snap11
    $doc11.accounts = @(@($doc11.accounts)) + @([pscustomobject]@{ id = '99'; userName = 'ghost'; roleId = 'Administrator'; enabled = $true; locked = $false })
    Save-SnapshotJson $doc11 $snap11
    $accPatchBefore11 = @((Get-MockLog) | Where-Object { $_ -like 'PATCH /redfish/v1/AccountService/Accounts/*' }).Count
    $r11 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $snap11, '-IncludeAccounts', '-AllowIrreversible'))
    Assert-Equal $r11.ExitCode 0 ("Restore -IncludeAccounts 应 exit 0（输出：{0}）" -f $r11.Output)
    $accRestored = Invoke-RfGet '/redfish/v1/AccountService/Accounts/1'
    Assert-Equal ([string]$accRestored.RoleId) 'Administrator' '账号还原后 RoleId 应与快照一致'
    Assert-Equal ([string]$accRestored.Enabled) 'True' '账号还原后 Enabled 应与快照一致'
    Assert-True ($r11.Output -match '需手动重建') '当前不存在的账号应记为需手动重建'
    Assert-True ($r11.Output -match 'ghost') 'skipped 输出应含缺失账号名 ghost'
    $newAccLines = @((Get-MockLog) | Select-Object -Skip $accPatchBefore11 | Where-Object { $_ -like 'PATCH /redfish/v1/AccountService/Accounts/*' })
    Assert-True ($newAccLines.Count -ge 1) '账号还原应产生账号 PATCH'
    Assert-True ((($newAccLines -join "`n") -match 'Password') -eq $false) '账号还原日志不应含 Password'
    $state11 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $admin11 = @($state11.accounts) | Where-Object { $_.UserName -eq 'admin' } | Select-Object -First 1
    Assert-True ($admin11.PSObject.Properties.Name -notcontains 'Password') '账号还原不应写入 Password 字段'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force -LiteralPath $script:workDir -ErrorAction SilentlyContinue
}

Write-Output ("通过 {0} / 失败 {1}" -f $script:passCount, $script:failCount)
if ($script:failCount -gt 0) {
    exit 1
}
exit 0
