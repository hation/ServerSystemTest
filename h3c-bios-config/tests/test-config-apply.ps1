# tests/test-config-apply.ps1
# H3C-Config.ps1 Apply（写入）端到端测试
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-config-apply.ps1（cwd=h3c-bios-config）
#
# 覆盖：
#   1. -BackupPath 不存在 → exit 1，且不向设备发出任何写请求；
#   2. 正常 Apply：BIOS 只写 apply=true 行（逐字段 PATCH）、apply=false 行不写；
#      网络只写 AddressOrigin、协议写入、账号 created、短密码记录失败但继续；
#      结果含 backupPath/patched/accounts/reboot/dhcpSwitch，密码不回显；
#   3. 协议目标值严格解析：非 true/false/Enabled/Disabled → verdict=错误，不写入。
#
# 说明：被测脚本子进程调用（powershell -File）；Mock 使用 runner 分配的端口（直接单跑回退 19080）。

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')

$script:rootDir = Split-Path -Parent $PSScriptRoot
$script:configScript = Join-Path $script:rootDir 'scripts\H3C-Config.ps1'
$script:snapshotScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
$script:MockPort = 19080
if (-not [string]::IsNullOrWhiteSpace($env:H3C_TEST_PORT)) { $script:MockPort = [int]$env:H3C_TEST_PORT }
$script:MockBase = "http://127.0.0.1:$($script:MockPort)"

$script:passCount = 0
$script:failCount = 0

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
    if ($null -eq $Actual -and $null -eq $Expected) { $ok = $true }
    elseif ($null -eq $Actual -or $null -eq $Expected) { $ok = $false }
    else { $ok = ([string]$Actual -eq [string]$Expected) }
    if ($ok) {
        $script:passCount++
    } else {
        $script:failCount++
        Write-Output ("FAIL: {0}（实际：{1}；期望：{2}）" -f $Msg, $Actual, $Expected)
    }
}

# 端口预检：被占用直接失败，避免误连到其他服务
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

# 子进程调用被测脚本，返回退出码与合并输出
function Invoke-PsScript {
    param([string]$ScriptPath, [string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath) + $ArgList
    $out = (& powershell.exe @psArgs 2>&1 | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 取 stdout 的 JSON 对象（-Json 必须只有这一个对象）
function ConvertFrom-JsonOutput {
    param([string]$Text)
    $trimmed = ([string]$Text).Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) { return $null }
    try { return ($trimmed | ConvertFrom-Json) } catch { return $null }
}

# 按类型 + key/field 找行
function Find-Row {
    param($Doc, [string]$Type, [string]$Name)
    foreach ($r in @($Doc.rows)) {
        if ([string]$r.type -ne $Type) { continue }
        if ([string]$r.key -eq $Name -or [string]$r.field -eq $Name) { return $r }
    }
    return $null
}

function Find-AccountEntry {
    param($Doc, [string]$UserName)
    foreach ($a in @($Doc.accounts)) {
        if ([string]$a.username -eq $UserName) { return $a }
    }
    return $null
}

function New-ConfigFile {
    param([string]$Path, $Doc)
    [IO.File]::WriteAllText($Path, ($Doc | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
}

function Get-LogLines {
    if (-not [string]::IsNullOrWhiteSpace($script:MockLogFile) -and (Test-Path -LiteralPath $script:MockLogFile)) {
        return @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    }
    return @()
}

if (-not (Test-PortFree $script:MockPort)) {
    Write-Output ("FAIL: 端口 {0} 已被占用，无法启动 Mock" -f $script:MockPort)
    exit 1
}

$script:workDir = Join-Path $env:TEMP ('config-apply-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $script:workDir -Force | Out-Null
$script:outDir = Join-Path $script:workDir 'out'
$script:stdArgs = @('-Base', $script:MockBase, '-User', 'admin', '-Pass', 'admin', '-Json')
$script:cfg = Join-Path $script:workDir 'config.json'
$script:snapshotPath = Join-Path $script:workDir 'snapshot.json'

try {
    Start-Mock -Port $script:MockPort -AuthMode Basic

    New-ConfigFile $script:cfg ([ordered]@{
        version = 1; reboot = $false
        bios = @(
            [ordered]@{ field = 'IOMMU'; target = 'Enabled'; apply = $true },
            [ordered]@{ field = 'TerminalType'; target = 'VT100'; apply = $false }
        )
        network = @([ordered]@{ interface = 'eth1'; addressOrigin = 'DHCP'; apply = $true })
        protocol = @([ordered]@{ protocol = 'KVMIP'; target = 'Disabled'; apply = $true })
        accounts = @(
            [ordered]@{ username = 'taobao'; password = 'Taobao@12345'; roleId = 'Administrator'; apply = $true },
            [ordered]@{ username = 'shortpw'; password = 'short'; apply = $true }
        )
    })

    # ==== 1. -BackupPath 不存在 → exit 1，且不产生任何请求 ====
    $logBefore = (Get-LogLines).Count
    $r0 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $script:cfg,
        '-BackupPath', (Join-Path $script:workDir 'no-such-snapshot.json'), '-Yes'))
    Assert-Equal $r0.ExitCode 1 ("-BackupPath 不存在应 exit 1（输出：{0}）" -f $r0.Output)
    $doc0 = ConvertFrom-JsonOutput $r0.Output
    Assert-True ($null -ne $doc0) '-BackupPath 不存在时仍应输出 JSON'
    if ($null -ne $doc0) {
        Assert-Equal ([bool]$doc0.success) $false '失败结果 success 应为 false'
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$doc0.error)) '错误信息不应为空'
        Assert-True ([string]$doc0.error -match '备份|Backup') '错误信息应说明备份文件问题'
    }
    $logAfter = (Get-LogLines).Count
    Assert-Equal $logAfter $logBefore '-BackupPath 不存在时不得向设备发起任何请求'

    # ==== 2. 先生成快照（GUI 契约：Apply 前先 Snapshot） ====
    $rSnap = Invoke-PsScript $script:snapshotScript ($script:stdArgs + @(
        '-Action', 'Snapshot', '-SnapshotPath', $script:snapshotPath))
    Assert-Equal $rSnap.ExitCode 0 ("Snapshot 应 exit 0（输出：{0}）" -f $rSnap.Output)
    Assert-True (Test-Path -LiteralPath $script:snapshotPath -PathType Leaf) 'Snapshot 应生成备份文件'

    # ==== 3. 正常 Apply ====
    $r1 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $script:cfg, '-BackupPath', $script:snapshotPath,
        '-Yes', '-OutDir', $script:outDir))
    Assert-Equal $r1.ExitCode 0 ("Apply 应 exit 0（输出：{0}）" -f $r1.Output)
    $doc1 = ConvertFrom-JsonOutput $r1.Output
    Assert-True ($null -ne $doc1) 'Apply stdout 应为单个可解析 JSON 对象'
    if ($null -eq $doc1) { throw 'Apply 未输出合法 JSON，后续断言无法执行' }
    Assert-Equal ([bool]$doc1.success) $true 'result.success 应为 true'
    Assert-Equal ([string]$doc1.action) 'Apply' 'result.action 应为 Apply'
    Assert-Equal ([int]$doc1.code) 0 'result.code 应为 0'
    Assert-Equal ([string]$doc1.backupPath) ([IO.Path]::GetFullPath($script:snapshotPath)) 'result.backupPath 应为快照全路径'
    Assert-Equal ([bool]$doc1.reboot) $false '未传 -Reboot 时 reboot 应为 false'
    Assert-Equal ($doc1.error -eq $null) $true 'result.error 应为 null'

    $patched = @($doc1.patched)
    Assert-True ($patched -contains 'IOMMU') 'patched 应包含 IOMMU'
    Assert-True ($patched -contains 'eth1.IPv4Addresses[0].AddressOrigin') 'patched 应包含网络 AddressOrigin'
    Assert-True ($patched -contains 'KVMIP.ProtocolEnabled') 'patched 应包含 KVMIP 协议'
    Assert-True ($patched -contains 'accounts/taobao') 'patched 应包含 accounts/taobao'
    Assert-True (-not ($patched -contains 'TerminalType')) 'apply=false 行不得写入'

    $iommuRow = Find-Row $doc1 'bios' 'IOMMU'
    Assert-True ($null -ne $iommuRow) '应存在 IOMMU 行'
    if ($null -ne $iommuRow) { Assert-Equal ([string]$iommuRow.verdict) '已写入' 'IOMMU 行 verdict 应为 已写入' }
    $termRow = Find-Row $doc1 'bios' 'TerminalType'
    Assert-True ($null -ne $termRow) '应存在 TerminalType 行'
    if ($null -ne $termRow) {
        Assert-Equal ([bool]$termRow.apply) $false 'TerminalType 行 apply 应为 false'
        Assert-Equal ([string]$termRow.verdict) '不写入' 'apply=false 行 verdict 应为 不写入'
    }

    $taobaoEntry = Find-AccountEntry $doc1 'taobao'
    Assert-True ($null -ne $taobaoEntry) '结果 accounts 应包含 taobao'
    if ($null -ne $taobaoEntry) { Assert-Equal ([string]$taobaoEntry.action) 'created' 'taobao 账号 action 应为 created' }
    $shortEntry = Find-AccountEntry $doc1 'shortpw'
    Assert-True ($null -ne $shortEntry) '结果 accounts 应包含 shortpw'
    if ($null -ne $shortEntry) { Assert-Equal ([string]$shortEntry.action) 'failed' '短密码账号 action 应为 failed' }

    Assert-True ($null -ne $doc1.dhcpSwitch) '切换 DHCP 时结果应包含 dhcpSwitch'
    if ($null -ne $doc1.dhcpSwitch) {
        Assert-Equal ([string]$doc1.dhcpSwitch.interface) 'eth1' 'dhcpSwitch.interface 应为 eth1'
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$doc1.dhcpSwitch.mac)) 'dhcpSwitch.mac 不应为空'
        Assert-Equal ([string]$doc1.dhcpSwitch.serialNumber) ([string]$doc1.server.serialNumber) 'dhcpSwitch.serialNumber 应等于服务器 SN'
    }

    # 密码不得出现在结果（stdout 与 result.json）
    Assert-True ($r1.Output -notmatch [regex]::Escape('Taobao@12345')) 'stdout 不得回显账号密码'
    $resultPath = Join-Path $script:outDir 'result.json'
    Assert-True (Test-Path -LiteralPath $resultPath -PathType Leaf) '-OutDir 应写出 result.json'
    if (Test-Path -LiteralPath $resultPath) {
        $resultRaw = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8
        Assert-True ($resultRaw -notmatch [regex]::Escape('Taobao@12345')) 'result.json 不得写入账号密码'
    }

    # 设备状态（Mock StateFile 持久化）
    $state = Get-Content -LiteralPath $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([string]$state.settings.Attributes.IOMMU) 'Enabled' 'BIOS IOMMU 应已写入 Settings'
    Assert-Equal ([string]$state.settings.Attributes.TerminalType) 'AUTO' 'apply=false 的 TerminalType 不得写入'
    Assert-Equal ([string]$state.eth1.IPv4Addresses[0].AddressOrigin) 'DHCP' '网络 AddressOrigin 应已写入 DHCP'
    Assert-Equal ([bool]$state.networkprotocol.KVMIP.ProtocolEnabled) $false '协议 KVMIP 应已关闭'
    $taobaoAcc = @($state.accounts | Where-Object { [string]$_.UserName -eq 'taobao' })[0]
    Assert-True ($null -ne $taobaoAcc) '设备上应已创建 taobao 账号'
    if ($null -ne $taobaoAcc) { Assert-Equal ([string]$taobaoAcc.RoleId) 'Administrator' 'taobao 角色应为 Administrator' }
    Assert-Equal @($state.accounts | Where-Object { [string]$_.UserName -eq 'shortpw' }).Count 0 '短密码账号不得创建'

    # 请求序列：BIOS 只写 1 次（IOMMU）、网络/协议各 1 次、账号 POST 1 次
    $log = Get-LogLines
    $biosPatches = @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' })
    Assert-Equal $biosPatches.Count 1 'BIOS 应只写入 1 个字段（逐字段 PATCH）'
    Assert-True ($log -contains 'PATCH /redfish/v1/Managers/1/EthernetInterfaces/eth1 200') '应 PATCH eth1 AddressOrigin'
    Assert-True ($log -contains 'PATCH /redfish/v1/Managers/1/NetworkProtocol 200') '应 PATCH NetworkProtocol'
    Assert-True ($log -contains 'POST /redfish/v1/AccountService/Accounts 201') '应 POST 创建 taobao 账号'
    $ppIdx = [Array]::IndexOf($log, 'PATCH /redfish/v1/AccountService/PasswordPolicy 200')
    $postIdx = [Array]::IndexOf($log, 'POST /redfish/v1/AccountService/Accounts 201')
    Assert-True ($ppIdx -ge 0) '账号写入前应先关闭密码复杂度'
    Assert-True ($postIdx -gt $ppIdx) '密码复杂度关闭应先于账号创建'

    # ==== 4. -Reboot：BIOS 写入成功后发 ForceRestart ====
    $cfgReboot = Join-Path $script:workDir 'config-reboot.json'
    New-ConfigFile $cfgReboot ([ordered]@{
        version = 1; reboot = $true
        bios = @([ordered]@{ field = 'TerminalType'; target = 'VT100'; apply = $true })
        network = @(); protocol = @(); accounts = @()
    })
    $r3 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgReboot, '-BackupPath', $script:snapshotPath, '-Yes', '-Reboot'))
    Assert-Equal $r3.ExitCode 0 ("带 -Reboot 的 Apply 应 exit 0（输出：{0}）" -f $r3.Output)
    $doc3 = ConvertFrom-JsonOutput $r3.Output
    Assert-True ($null -ne $doc3) '带 -Reboot 时应输出合法 JSON'
    if ($null -ne $doc3) {
        Assert-Equal ([bool]$doc3.reboot) $true '-Reboot 且 BIOS 变更时应发出重启'
        Assert-True (@($doc3.patched) -contains 'TerminalType') 'Reboot 场景应写入 TerminalType'
    }
    Assert-True (@(Get-LogLines) -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') '应 POST ForceRestart'

    # ==== 5. config.reboot=true 且不传 -Reboot：无 BIOS 变更也应重启 ====
    $resetLine = 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204'
    $cfgCfgReboot = Join-Path $script:workDir 'config-cfg-reboot.json'
    New-ConfigFile $cfgCfgReboot ([ordered]@{
        version = 1; reboot = $true
        bios = @(); network = @(); protocol = @(); accounts = @()
    })
    $resetBefore = @((Get-LogLines) | Where-Object { $_ -eq $resetLine }).Count
    $r4 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgCfgReboot, '-BackupPath', $script:snapshotPath, '-Yes'))
    Assert-Equal $r4.ExitCode 0 ("config.reboot=true 的 Apply 应 exit 0（输出：{0}）" -f $r4.Output)
    $doc4 = ConvertFrom-JsonOutput $r4.Output
    Assert-True ($null -ne $doc4) 'config.reboot=true 时应输出合法 JSON'
    if ($null -ne $doc4) {
        Assert-Equal ([bool]$doc4.reboot) $true 'config.reboot=true 且不传 -Reboot 应重启'
        Assert-Equal @($doc4.patched).Count 0 '空计划不应写入任何字段'
    }
    $resetAfter = @((Get-LogLines) | Where-Object { $_ -eq $resetLine }).Count
    Assert-Equal $resetAfter ($resetBefore + 1) 'config.reboot=true 应发出一次 ForceRestart（不再以 BIOS 变更为前提）'

    # ==== 6. config.reboot=false + BootOrder apply=true：不重启，BootOrder 永不写入 ====
    $cfgNoReboot = Join-Path $script:workDir 'config-no-reboot.json'
    New-ConfigFile $cfgNoReboot ([ordered]@{
        version = 1; reboot = $false
        bios = @([ordered]@{ field = 'BootOrder'; target = 'CD/DVD>Network'; apply = $true })
        network = @(); protocol = @(); accounts = @()
    })
    $biosPatchBefore = @((Get-LogLines) | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count
    $resetBefore = @((Get-LogLines) | Where-Object { $_ -eq $resetLine }).Count
    $r5 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgNoReboot, '-BackupPath', $script:snapshotPath, '-Yes'))
    Assert-Equal $r5.ExitCode 0 ("config.reboot=false 的 Apply 应 exit 0（输出：{0}）" -f $r5.Output)
    $doc5 = ConvertFrom-JsonOutput $r5.Output
    Assert-True ($null -ne $doc5) 'config.reboot=false 时应输出合法 JSON'
    if ($null -ne $doc5) {
        Assert-Equal ([bool]$doc5.reboot) $false 'config.reboot=false 且不传 -Reboot 不应重启'
        Assert-Equal @($doc5.patched).Count 0 'BootOrder 为只读行，不得写入'
        $bootRow = Find-Row $doc5 'bios' 'BootOrder'
        Assert-True ($null -ne $bootRow) '应存在 BootOrder 行'
        if ($null -ne $bootRow) { Assert-Equal ([string]$bootRow.verdict) '不写入' 'BootOrder 行 verdict 应为 不写入' }
    }
    $biosPatchAfter = @((Get-LogLines) | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count
    Assert-Equal $biosPatchAfter $biosPatchBefore 'BootOrder 不得产生 BIOS PATCH'
    $resetAfter = @((Get-LogLines) | Where-Object { $_ -eq $resetLine }).Count
    Assert-Equal $resetAfter $resetBefore 'config.reboot=false 不得重启'

    # ==== 7. -Reboot 且只有网络变更（无 BIOS）：也应重启 ====
    $cfgNetReboot = Join-Path $script:workDir 'config-net-reboot.json'
    New-ConfigFile $cfgNetReboot ([ordered]@{
        version = 1; reboot = $false
        bios = @(); protocol = @(); accounts = @()
        network = @([ordered]@{ interface = 'eth1'; addressOrigin = 'Static'; apply = $true })
    })
    $resetBefore = @((Get-LogLines) | Where-Object { $_ -eq $resetLine }).Count
    $r6 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgNetReboot, '-BackupPath', $script:snapshotPath, '-Yes', '-Reboot'))
    Assert-Equal $r6.ExitCode 0 ("仅网络变更 + -Reboot 的 Apply 应 exit 0（输出：{0}）" -f $r6.Output)
    $doc6 = ConvertFrom-JsonOutput $r6.Output
    Assert-True ($null -ne $doc6) '仅网络变更 + -Reboot 时应输出合法 JSON'
    if ($null -ne $doc6) {
        Assert-Equal ([bool]$doc6.reboot) $true '-Reboot 即使只有网络变更也应重启'
        Assert-True (@($doc6.patched) -contains 'eth1.IPv4Addresses[0].AddressOrigin') '应写入网络 AddressOrigin'
    }
    $resetAfter = @((Get-LogLines) | Where-Object { $_ -eq $resetLine }).Count
    Assert-Equal $resetAfter ($resetBefore + 1) '-Reboot 且只有网络变更时应发出一次 ForceRestart'

    # ==== 8. 协议目标值严格解析：'yes' 不得被 [bool] 误判为 true ====
    $cfgBadProto = Join-Path $script:workDir 'config-bad-proto.json'
    New-ConfigFile $cfgBadProto ([ordered]@{
        version = 1; reboot = $false
        bios = @(); network = @(); accounts = @()
        protocol = @([ordered]@{ protocol = 'IPMI'; target = 'yes'; apply = $true })
    })
    $protoPatchBefore = @((Get-LogLines) | Where-Object { $_ -eq 'PATCH /redfish/v1/Managers/1/NetworkProtocol 200' }).Count
    $r2 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgBadProto, '-BackupPath', $script:snapshotPath, '-Yes'))
    Assert-Equal $r2.ExitCode 0 ("非法协议目标的 Apply 应 exit 0（输出：{0}）" -f $r2.Output)
    $doc2 = ConvertFrom-JsonOutput $r2.Output
    Assert-True ($null -ne $doc2) '非法协议目标时仍应输出 JSON'
    if ($null -ne $doc2) {
        $ipmiRow = Find-Row $doc2 'protocol' 'ipmi_lan_access'
        Assert-True ($null -ne $ipmiRow) '应存在 IPMI 协议行'
        if ($null -ne $ipmiRow) { Assert-Equal ([string]$ipmiRow.verdict) '错误' "非法目标值 verdict 应为 错误（实际：$($ipmiRow.verdict)）" }
        Assert-Equal @($doc2.patched).Count 0 '非法协议目标不得写入任何字段'
    }
    $protoPatchAfter = @((Get-LogLines) | Where-Object { $_ -eq 'PATCH /redfish/v1/Managers/1/NetworkProtocol 200' }).Count
    Assert-Equal $protoPatchAfter $protoPatchBefore '非法协议目标不得产生 NetworkProtocol PATCH'
    $state2 = Get-Content -LiteralPath $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([bool]$state2.networkprotocol.IPMI.ProtocolEnabled) $true '非法目标值不得关闭 IPMI'

    # ==== 9. 协议 target 字符串 "false"：只能写 false，绝不能被 [bool] 误判为 true ====
    $cfgProtoStrFalse = Join-Path $script:workDir 'config-proto-str-false.json'
    New-ConfigFile $cfgProtoStrFalse ([ordered]@{
        version = 1; reboot = $false
        bios = @(); network = @(); accounts = @()
        protocol = @([ordered]@{ protocol = 'IPMI'; target = 'false'; apply = $true })
    })
    $r7 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgProtoStrFalse, '-BackupPath', $script:snapshotPath, '-Yes'))
    Assert-Equal $r7.ExitCode 0 ("协议 target='false' 的 Apply 应 exit 0（输出：{0}）" -f $r7.Output)
    $doc7 = ConvertFrom-JsonOutput $r7.Output
    Assert-True ($null -ne $doc7) '协议 target="false" 时应输出合法 JSON'
    if ($null -ne $doc7) {
        $ipmiRow = Find-Row $doc7 'protocol' 'ipmi_lan_access'
        if ($null -ne $ipmiRow) { Assert-Equal ([string]$ipmiRow.verdict) '已写入' '字符串 "false" 应解析为 false 并写入' }
        Assert-True (@($doc7.patched) -contains 'IPMI.ProtocolEnabled') '字符串 "false" 应写入 IPMI 协议'
    }
    $state3 = Get-Content -LiteralPath $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([bool]$state3.networkprotocol.IPMI.ProtocolEnabled) $false '字符串 "false" 必须写 false，不得写入 true'

    # ==== 10. 协议 target JSON boolean false：同样只写 false ====
    $cfgKvmOn = Join-Path $script:workDir 'config-kvm-on.json'
    New-ConfigFile $cfgKvmOn ([ordered]@{
        version = 1; reboot = $false
        bios = @(); network = @(); accounts = @()
        protocol = @([ordered]@{ protocol = 'KVMIP'; target = 'Enabled'; apply = $true })
    })
    $r8 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgKvmOn, '-BackupPath', $script:snapshotPath, '-Yes'))
    Assert-Equal $r8.ExitCode 0 ("协议 target=Enabled 的 Apply 应 exit 0（输出：{0}）" -f $r8.Output)
    $state4 = Get-Content -LiteralPath $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([bool]$state4.networkprotocol.KVMIP.ProtocolEnabled) $true '前置：KVMIP 应已启用'

    $cfgKvmOff = Join-Path $script:workDir 'config-kvm-off.json'
    New-ConfigFile $cfgKvmOff ([ordered]@{
        version = 1; reboot = $false
        bios = @(); network = @(); accounts = @()
        protocol = @([ordered]@{ protocol = 'KVMIP'; target = $false; apply = $true })
    })
    $r9 = Invoke-PsScript $script:configScript ($script:stdArgs + @(
        '-Action', 'Apply', '-ConfigPath', $cfgKvmOff, '-BackupPath', $script:snapshotPath, '-Yes'))
    Assert-Equal $r9.ExitCode 0 ("协议 target=false(布尔) 的 Apply 应 exit 0（输出：{0}）" -f $r9.Output)
    $doc9 = ConvertFrom-JsonOutput $r9.Output
    Assert-True ($null -ne $doc9) '协议 target=false(布尔) 时应输出合法 JSON'
    if ($null -ne $doc9) {
        Assert-True (@($doc9.patched) -contains 'KVMIP.ProtocolEnabled') '布尔 false 应写入 KVMIP 协议'
    }
    $state5 = Get-Content -LiteralPath $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([bool]$state5.networkprotocol.KVMIP.ProtocolEnabled) $false '布尔 false 必须写 false，不得写入 true'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force -LiteralPath $script:workDir -ErrorAction SilentlyContinue
}

Write-Output ("通过 {0} / 失败 {1}" -f $script:passCount, $script:failCount)
if ($script:failCount -gt 0) { exit 1 }
exit 0
