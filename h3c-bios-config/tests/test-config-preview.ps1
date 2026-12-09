# tests/test-config-preview.ps1
# H3C-Config.ps1 Preview（只读 catalog）端到端测试
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-config-preview.ps1（cwd=h3c-bios-config）
#
# 覆盖：
#   1. 无 -ConfigPath：stdout 仅一个 JSON（success=true/code=0），rows 含 BIOS/网络/协议行，账号行不出现；
#   2. 无 -ConfigPath 时每行 target 为空、verdict=不写入；
#   3. BIOS 行 current 来自 mock 当前值（IOMMU=Disabled）；
#   4. -OutDir 同时写 result.json（内容与 stdout 一致）；
#   5. 目标值等于当前值 → verdict=已满足；
#   6. 目标值不在允许值内 → verdict=跳过-不允许值；
#   7. Preview 全程只读：mock 日志无 PATCH/POST。
#
# 说明：被测脚本子进程调用（powershell -File）；Mock 使用 runner 分配的端口（直接单跑回退 19080）。

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')

$script:rootDir = Split-Path -Parent $PSScriptRoot
$script:configScript = Join-Path $script:rootDir 'scripts\H3C-Config.ps1'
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
function Invoke-ConfigScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:configScript) + $ArgList
    $out = (& powershell.exe @psArgs 2>&1 | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 取 stdout 的 JSON 对象（Preview -Json 必须只有这一个对象）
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

function New-ConfigFile {
    param([string]$Path, $Doc)
    [IO.File]::WriteAllText($Path, ($Doc | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
}

if (-not (Test-PortFree $script:MockPort)) {
    Write-Output ("FAIL: 端口 {0} 已被占用，无法启动 Mock" -f $script:MockPort)
    exit 1
}

$script:workDir = Join-Path $env:TEMP ('config-preview-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $script:workDir -Force | Out-Null
$script:outDir = Join-Path $script:workDir 'out'
$script:stdArgs = @('-Base', $script:MockBase, '-User', 'admin', '-Pass', 'admin', '-Json')

try {
    Start-Mock -Port $script:MockPort -AuthMode Basic

    # ==== 1. 无 -ConfigPath：全量 catalog，target 空、verdict=不写入 ====
    $r1 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-OutDir', $script:outDir))
    Assert-Equal $r1.ExitCode 0 ("Preview 应 exit 0（输出：{0}）" -f $r1.Output)
    $doc1 = ConvertFrom-JsonOutput $r1.Output
    Assert-True ($null -ne $doc1) 'stdout 应为单个可解析 JSON 对象'
    if ($null -eq $doc1) { throw 'Preview 未输出合法 JSON，后续断言无法执行' }
    Assert-Equal ([bool]$doc1.success) $true 'result.success 应为 true'
    Assert-Equal ([string]$doc1.action) 'Preview' 'result.action 应为 Preview'
    Assert-Equal ([int]$doc1.code) 0 'result.code 应为 0'
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$doc1.server.serialNumber)) 'server.serialNumber 不应为空'
    Assert-Equal ($doc1.error -eq $null) $true 'result.error 应为 null'

    $biosRows = @($doc1.rows | Where-Object { [string]$_.type -eq 'bios' })
    $netRows = @($doc1.rows | Where-Object { [string]$_.type -eq 'network' })
    $protoRows = @($doc1.rows | Where-Object { [string]$_.type -eq 'protocol' })
    $accRows = @($doc1.rows | Where-Object { [string]$_.type -eq 'account' })
    Assert-True ($biosRows.Count -gt 0) 'rows 应包含 BIOS 行'
    Assert-Equal $netRows.Count 1 'rows 应包含 1 个网络行'
    Assert-True ($protoRows.Count -ge 1) 'rows 应包含协议行'
    Assert-Equal $accRows.Count 0 'catalog 不含固定账号行'

    $iommu = Find-Row $doc1 'bios' 'IOMMU'
    Assert-True ($null -ne $iommu) '应存在 IOMMU 行'
    if ($null -ne $iommu) {
        Assert-Equal ([string]$iommu.field) 'IOMMU' 'IOMMU 行 field 应为 IOMMU'
        Assert-Equal ([string]$iommu.current) 'Disabled' 'IOMMU 行 current 应来自 mock（Disabled）'
        Assert-Equal ([string]$iommu.target) '' '无 -ConfigPath 时 target 应为空'
        Assert-Equal ([string]$iommu.verdict) '不写入' '无 -ConfigPath 时 verdict 应为 不写入'
        Assert-Equal ([bool]$iommu.apply) $false '无 -ConfigPath 时 apply 应为 false'
        Assert-True (@($iommu.values).Count -gt 0) 'BIOS 行应带允许值列表'
    }

    $boot = Find-Row $doc1 'bios' 'BootOrder'
    Assert-True ($null -ne $boot) '应存在只读 BootOrder 行'
    if ($null -ne $boot) {
        Assert-Equal ([bool]$boot.risky) $false 'BootOrder 行 risky 应为 false'
        Assert-Equal ([string]$boot.verdict) '不写入' 'BootOrder 行 verdict 应为 不写入'
        Assert-True ([string]$boot.note -match 'USB') 'BootOrder 行 note 应说明 USB 归 Hard Disk'
    }

    $net = @($doc1.rows | Where-Object { [string]$_.type -eq 'network' })[0]
    Assert-Equal ([string]$net.current) 'Static' '网络行 current 应来自 eth1（Static）'
    Assert-Equal ([bool]$net.risky) $true '网络行 risky 应为 true'
    Assert-Equal ([string]$net.target) '' '无 -ConfigPath 时网络行 target 应为空'
    Assert-Equal ([string]$net.verdict) '不写入' '无 -ConfigPath 时网络行 verdict 应为 不写入'

    $ipmi = Find-Row $doc1 'protocol' 'ipmi_lan_access'
    Assert-True ($null -ne $ipmi) '应存在 IPMI 协议行'
    if ($null -ne $ipmi) {
        Assert-Equal ([string]$ipmi.current) 'Enabled' 'IPMI 行 current 应显示 Enabled'
        Assert-Equal ([string]$ipmi.verdict) '不写入' '无 -ConfigPath 时协议行 verdict 应为 不写入'
    }

    # ==== 2. -OutDir 写 result.json 且内容与 stdout 一致 ====
    $resultPath = Join-Path $script:outDir 'result.json'
    Assert-True (Test-Path -LiteralPath $resultPath -PathType Leaf) '-OutDir 应写出 result.json'
    if (Test-Path -LiteralPath $resultPath) {
        $docFile = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json
        Assert-Equal ([bool]$docFile.success) $true 'result.json 的 success 应为 true'
        Assert-Equal (@($docFile.rows).Count) (@($doc1.rows).Count) 'result.json 行数应与 stdout 一致'
    }

    # ==== 3. 目标值等于当前值 → 已满足 ====
    $cfgSame = Join-Path $script:workDir 'config-same.json'
    New-ConfigFile $cfgSame ([ordered]@{
        version = 1; reboot = $false
        bios = @([ordered]@{ field = 'IOMMU'; target = 'Disabled'; apply = $true })
        network = @(); protocol = @(); accounts = @()
    })
    $r2 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-ConfigPath', $cfgSame))
    Assert-Equal $r2.ExitCode 0 ("带 -ConfigPath 的 Preview 应 exit 0（输出：{0}）" -f $r2.Output)
    $doc2 = ConvertFrom-JsonOutput $r2.Output
    $iommu2 = Find-Row $doc2 'bios' 'IOMMU'
    Assert-True ($null -ne $iommu2) '带 config 时应存在 IOMMU 行'
    if ($null -ne $iommu2) {
        Assert-Equal ([string]$iommu2.target) 'Disabled' 'IOMMU 行 target 应取 config 值'
        Assert-Equal ([string]$iommu2.verdict) '已满足' '目标值等于当前值时 verdict 应为 已满足'
    }

    # ==== 4. 非法允许值 → 跳过-不允许值 ====
    $cfgBad = Join-Path $script:workDir 'config-bad.json'
    New-ConfigFile $cfgBad ([ordered]@{
        version = 1; reboot = $false
        bios = @([ordered]@{ field = 'IOMMU'; target = 'Bogus'; apply = $true })
        network = @(); protocol = @(); accounts = @()
    })
    $r3 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-ConfigPath', $cfgBad))
    Assert-Equal $r3.ExitCode 0 ("非法允许值的 Preview 应 exit 0（输出：{0}）" -f $r3.Output)
    $doc3 = ConvertFrom-JsonOutput $r3.Output
    $iommu3 = Find-Row $doc3 'bios' 'IOMMU'
    Assert-True ($null -ne $iommu3) '非法值 config 时仍应存在 IOMMU 行'
    if ($null -ne $iommu3) {
        Assert-Equal ([string]$iommu3.verdict) '跳过-不允许值' '非法允许值时 verdict 应为 跳过-不允许值'
    }

    # ==== 5. Preview 全程只读：mock 日志无 PATCH/POST ====
    $logText = ''
    if (-not [string]::IsNullOrWhiteSpace($script:MockLogFile) -and (Test-Path -LiteralPath $script:MockLogFile)) {
        $logText = Get-Content -LiteralPath $script:MockLogFile -Raw -Encoding UTF8
    }
    Assert-True ($logText -notmatch '(?m)^\s*(PATCH|POST)\s') 'Preview 全程不得产生 PATCH/POST'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force -LiteralPath $script:workDir -ErrorAction SilentlyContinue
}

Write-Output ("通过 {0} / 失败 {1}" -f $script:passCount, $script:failCount)
if ($script:failCount -gt 0) { exit 1 }
exit 0
