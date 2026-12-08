# tests/test-multibrand-snapshot.ps1
# Task 12 测试：BIOS 快照 v2（品牌/resources）、跨品牌恢复护栏、v1 兼容、Lenovo Pending。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-snapshot.ps1
#
# 覆盖：
#   1. H3C Snapshot 生成 version=2，brand=H3C，resources 五项路径正确，旧字段保留；
#   2. HPE/Dell/Huawei/Lenovo/Inspur Snapshot 均为 v2 且 brand/resources 正确；
#      Lenovo 的 settings 来自 Bios/Pending（resources.biosSettings 记录该路径且 settings 有值）；
#   3. 跨品牌 Restore → exit 3（品牌护栏）；-Force 可跳过并 exit 0；
#   4. v1 快照（无 brand/resources）在 H3C 上仍可 Restore（exit 0）。

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:snapshotScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
$MockBase = Get-TestMockBase

$script:workDir = Join-Path $env:TEMP ('mb-snapshot-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $script:workDir -Force | Out-Null

function Invoke-SnapshotScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:snapshotScript) + $ArgList
    $out = (& powershell.exe @psArgs 2>&1 | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Read-SnapshotJson {
    param([string]$Path)
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Save-SnapshotJson {
    param($Doc, [string]$Path)
    [IO.File]::WriteAllText($Path, ($Doc | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))
}

function Assert-Contains {
    param([string]$Text, [string]$Needle, [string]$Msg)
    if ($Text -notmatch [regex]::Escape($Needle)) {
        Write-Output ("Assert-Contains 失败：{0}`n  未找到: {1}`n  实际输出: {2}" -f $Msg, $Needle, $Text)
        exit 1
    }
}

function Assert-Resources {
    param($Snap, [string]$System, [string]$BiosSettings, [string]$Msg)
    Assert-Equal ([string]$Snap.resources.system) $System ("$Msg：resources.system")
    Assert-Equal ([string]$Snap.resources.bios) ($System.TrimEnd('/') + '/Bios') ("$Msg：resources.bios")
    Assert-Equal ([string]$Snap.resources.biosSettings) $BiosSettings ("$Msg：resources.biosSettings")
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$Snap.resources.accountService)) ("$Msg：resources.accountService 不应为空")
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$Snap.resources.managementInterface)) ("$Msg：resources.managementInterface 不应为空")
}

function Assert-True {
    param($Condition, [string]$Msg = '')
    if (-not $Condition) {
        Write-Output ("FAIL: {0}" -f $Msg)
        exit 1
    }
}

$script:stdArgs = @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin')
$script:h3cSnapshot = Join-Path $script:workDir 'snapshot-h3c.json'
$script:lenovoSnapshot = Join-Path $script:workDir 'snapshot-lenovo.json'

try {
    # ==== 1. H3C Snapshot → v2 / brand=H3C / 资源路径 / 旧字段保留 ====
    Start-Mock -AuthMode Basic
    $rH3c = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Snapshot', '-SnapshotPath', $script:h3cSnapshot))
    Assert-Equal $rH3c.ExitCode 0 ("H3C Snapshot 应 exit 0（输出：{0}）" -f $rH3c.Output)
    $snapH3c = Read-SnapshotJson $script:h3cSnapshot
    Assert-Equal ([int]$snapH3c.version) 2 '快照 version 应为 2'
    Assert-Equal ([string]$snapH3c.brand) 'H3C' 'H3C 快照 brand 应为 H3C'
    Assert-Resources $snapH3c '/redfish/v1/Systems/1' '/redfish/v1/Systems/1/Bios/Settings' 'H3C'
    Assert-Equal ([string]$snapH3c.resources.managementInterface) '/redfish/v1/Managers/1/EthernetInterfaces/eth1' 'H3C 管理口应为 eth1'
    Assert-True ($null -ne $snapH3c.bios -and $null -ne $snapH3c.bios.attributes) '快照应保留 bios.attributes'
    Assert-True ($null -ne $snapH3c.settings -and $null -ne $snapH3c.settings.attributes) '快照应保留 settings.attributes'
    Assert-True ($null -ne $snapH3c.network) '快照应保留 network'
    Assert-True ($null -ne $snapH3c.accounts) '快照应保留 accounts'
    Assert-True ($null -ne $snapH3c.PSObject.Properties['passwordPolicy']) '快照应保留 passwordPolicy 字段'
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$snapH3c.createdAt)) '快照应保留 createdAt'
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$snapH3c.base)) '快照应保留 base'

    # ==== 2. 各品牌 Snapshot → v2 / brand / resources（Lenovo 记录 Pending） ====
    $cases = @(
        @{ Brand = 'HPE';     System = '/redfish/v1/Systems/1';                 Settings = '/redfish/v1/Systems/1/Bios/Settings';                 File = (Join-Path $script:workDir 'snapshot-hpe.json') },
        @{ Brand = 'Dell';    System = '/redfish/v1/Systems/System.Embedded.1'; Settings = '/redfish/v1/Systems/System.Embedded.1/Bios/Settings'; File = (Join-Path $script:workDir 'snapshot-dell.json') },
        @{ Brand = 'Huawei';  System = '/redfish/v1/Systems/1';                 Settings = '/redfish/v1/Systems/1/Bios/Settings';                 File = (Join-Path $script:workDir 'snapshot-huawei.json') },
        @{ Brand = 'Lenovo';  System = '/redfish/v1/Systems/1';                 Settings = '/redfish/v1/Systems/1/Bios/Pending';                  File = $script:lenovoSnapshot },
        @{ Brand = 'Inspur';  System = '/redfish/v1/Systems/System1';           Settings = '/redfish/v1/Systems/System1/Bios/Settings';           File = (Join-Path $script:workDir 'snapshot-inspur.json') }
    )
    foreach ($c in $cases) {
        Stop-Mock
        Start-Mock -AuthMode Basic -Brand $c.Brand
        $r = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Snapshot', '-SnapshotPath', $c.File))
        Assert-Equal $r.ExitCode 0 ("{0} Snapshot 应 exit 0（输出：{1}）" -f $c.Brand, $r.Output)
        $snap = Read-SnapshotJson $c.File
        Assert-Equal ([int]$snap.version) 2 ("{0} 快照 version 应为 2" -f $c.Brand)
        Assert-Equal ([string]$snap.brand) $c.Brand ("{0} 快照 brand 应为 {0}" -f $c.Brand)
        Assert-Resources $snap $c.System $c.Settings $c.Brand
        Assert-True ($null -ne $snap.bios -and $null -ne $snap.bios.attributes) ("{0} 快照应含 bios.attributes" -f $c.Brand)
        Assert-True ($null -ne $snap.settings) ("{0} 快照应含 settings" -f $c.Brand)
        if ($c.Brand -eq 'Lenovo') {
            Assert-Equal ([string]$snap.resources.biosSettings) '/redfish/v1/Systems/1/Bios/Pending' 'Lenovo settings 路径应为 Bios/Pending'
            Assert-True ($null -ne $snap.settings.attributes) 'Lenovo 快照 settings.attributes 应非空（来自 Bios/Pending）'
        }
    }
    Stop-Mock

    # ==== 3. 跨品牌 Restore：Lenovo 快照 → H3C → exit 3；-Force 跳过 → exit 0 ====
    $cross = Join-Path $script:workDir 'snapshot-lenovo-cross.json'
    Copy-Item -LiteralPath $script:lenovoSnapshot -Destination $cross -Force
    $crossDoc = Read-SnapshotJson $cross
    # 只保留品牌差异（SN 改成 H3C Mock 的 SN），确保 exit 3 由品牌护栏触发而非 SN 护栏
    $crossDoc.server.serialNumber = '210235A566526BN0006V'
    Save-SnapshotJson $crossDoc $cross

    Start-Mock -AuthMode Basic
    $rCross = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $cross))
    Assert-Equal $rCross.ExitCode 3 ("跨品牌 Restore 应 exit 3（输出：{0}）" -f $rCross.Output)
    Assert-Contains $rCross.Output '品牌' '跨品牌 Restore 输出应说明品牌不一致'
    Assert-Contains $rCross.Output 'Lenovo' '跨品牌 Restore 输出应包含快照品牌 Lenovo'

    $rForce = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $cross, '-Force'))
    Assert-Equal $rForce.ExitCode 0 ("-Force 应跳过品牌护栏并 exit 0（输出：{0}）" -f $rForce.Output)
    $rForceSettings = & curl.exe -sk --http1.1 --noproxy '*' --connect-timeout 5 --max-time 15 "$($MockBase)/redfish/v1/Systems/1/Bios/Settings" 2>$null | Out-String
    $rForceSettingsDoc = $rForceSettings | ConvertFrom-Json
    Assert-Equal ([string]$rForceSettingsDoc.Attributes.IOMMU) 'Disabled' '-Force 后 H3C Settings 应保持样本值（未被跨品牌快照改坏）'
    Stop-Mock

    # ==== 4. v1 快照（无 brand/resources）在 H3C 上仍可 Restore ====
    $v1 = Join-Path $script:workDir 'snapshot-h3c-v1.json'
    $v1Doc = Read-SnapshotJson $script:h3cSnapshot
    $v1Doc.version = 1
    $v1Doc.PSObject.Properties.Remove('brand')
    $v1Doc.PSObject.Properties.Remove('resources')
    Save-SnapshotJson $v1Doc $v1

    Start-Mock -AuthMode Basic
    $rV1 = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Restore', '-SnapshotPath', $v1))
    Assert-Equal $rV1.ExitCode 0 ("v1 快照在 H3C 上 Restore 应 exit 0（输出：{0}）" -f $rV1.Output)
    $rV1Verify = Invoke-SnapshotScript ($script:stdArgs + @('-Action', 'Verify', '-SnapshotPath', $v1))
    Assert-Equal $rV1Verify.ExitCode 0 ("v1 快照在 H3C 上 Verify 应 exit 0（输出：{0}）" -f $rV1Verify.Output)
    Stop-Mock
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force -LiteralPath $script:workDir -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-multibrand-snapshot.ps1 全部通过'
exit 0
