# tests/test-xorcore-config.ps1
# H3C-Config.ps1 目录模式（中科可控 / XorcoreBMC）测试
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-xorcore-config.ps1（cwd=h3c-bios-config）
#
# 覆盖：
#   1. -ListCatalog：离线输出品牌属性目录（不连接设备、不需要 -User），exit 0 且含 IOMMU/MemoryInterleaving；
#   2. Preview -TargetPath 默认目标表：bios 行取品牌目录全量（143 行），每行带 state；
#   3. 目标表与当前值有差异的行 state=change；
#   4. 排序：精选项（curated）在最前、只读项（readonly）在最后；
#   5. 目录行带分组（group 非空）与 groups 清单；
#   6. -Items 二次筛选只保留指定字段的 BIOS 行；
#   7. -Groups 只保留指定分组、-RiskMax 过滤高风险；
#   8. 目标表拼错字段 → state=unsupported 行 + 未知字段 warning；
#   9. -CatalogPath 显式目录生效（删 1 项 → 142 行，具判别力），且未配置项排在同段末尾（排序键 Unset 在 Priority 之前）。
#  10. Apply：If-Match 条件写、Integer/枚举类型下发（Mock 类型校验双向拦截）、accountsWrite=true 真实建号/改密；
#  11. 首次 BIOS PATCH 412 时客户端重读 ETag 重试，写入不丢行（-FailFirstBiosPatch412）。
#  12. 复杂度关闭路由：XorcoreBMC 走标准探测（PasswordPolicy → Oem.PassWordRule 候选），不再走 H3C 老路径；
#      候选全不命中时只给人工步骤、不阻断建号。
#
# 说明：被测脚本子进程调用（powershell -File）；Mock 使用 runner 分配的端口（直接单跑回退 19080）。

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')

$script:rootDir = Split-Path -Parent $PSScriptRoot
$script:configScript = Join-Path $script:rootDir 'scripts\H3C-Config.ps1'
$script:targetPath = Join-Path $script:rootDir 'scripts\bios-profiles\xorcore.targets.default.json'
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

# 取 stdout 的 JSON 对象（-Json 必须只有这一个对象）
function ConvertFrom-JsonOutput {
    param([string]$Text)
    $trimmed = ([string]$Text).Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) { return $null }
    try { return ($trimmed | ConvertFrom-Json) } catch { return $null }
}

# ==== 1. -ListCatalog：离线输出目录，不连接设备 ====
$r0 = Invoke-ConfigScript @('-Action', 'Preview', '-ListCatalog', '-Json')
Assert-Equal $r0.ExitCode 0 ("-ListCatalog 应离线 exit 0（输出：{0}）" -f $r0.Output)
$doc0 = ConvertFrom-JsonOutput $r0.Output
Assert-True ($null -ne $doc0) '-ListCatalog 应输出单个可解析 JSON 对象'
if ($null -ne $doc0) {
    Assert-Equal ([bool]$doc0.success) $true '-ListCatalog 的 success 应为 true'
    Assert-True ([int]$doc0.count -ge 143) '-ListCatalog 应输出目录全量条目'
    Assert-True (@($doc0.groups).Count -ge 1) '-ListCatalog 应带分组清单'
    $f0 = @($doc0.rows | Where-Object { [string]$_.field -eq 'IOMMU' })
    Assert-Equal $f0.Count 1 '-ListCatalog 应含 IOMMU'
}
Assert-True ($r0.Output -match 'IOMMU') 'stdout 应含 IOMMU'
Assert-True ($r0.Output -match 'MemoryInterleaving') 'stdout 应含 MemoryInterleaving'

# 文本模式：分组标题取目录分组的 label（目录分组只有 key/label，无 name）
$r0t = Invoke-ConfigScript @('-Action', 'Preview', '-ListCatalog')
Assert-Equal $r0t.ExitCode 0 ("-ListCatalog 文本模式应离线 exit 0（输出：{0}）" -f $r0t.Output)
Assert-True ($r0t.Output -match '\[perf\] 性能与电源') '文本模式分组标题应含 [perf] 性能与电源（取分组 label）'

if (-not (Test-PortFree $script:MockPort)) {
    Write-Output ("FAIL: 端口 {0} 已被占用，无法启动 Mock" -f $script:MockPort)
    exit 1
}

$script:stdArgs = @('-Base', $script:MockBase, '-User', 'admin', '-Pass', 'admin', '-Json')
$script:allowedStates = @('unset', 'ok', 'change', 'pending', 'readonly', 'unavailable', 'unsupported', 'invalid')

try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -RequireIfMatch

    # ==== 2. Preview -TargetPath：目录全量行 + state 字段 ====
    $r1 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-TargetPath', $script:targetPath))
    Assert-Equal $r1.ExitCode 0 ("目录模式 Preview 应 exit 0（输出：{0}）" -f $r1.Output)
    $doc1 = ConvertFrom-JsonOutput $r1.Output
    Assert-True ($null -ne $doc1) 'stdout 应为单个可解析 JSON 对象'
    if ($null -eq $doc1) { throw 'Preview 未输出合法 JSON，后续断言无法执行' }
    Assert-Equal ([bool]$doc1.success) $true 'result.success 应为 true'
    Assert-Equal ([int]$doc1.code) 0 'result.code 应为 0'

    $rows = @($doc1.rows | Where-Object { [string]$_.type -eq 'bios' })
    Assert-Equal $rows.Count 143 'bios 行应取品牌属性目录全量（143 项）'
    Assert-True (@($rows | Where-Object { -not ($_.PSObject.Properties.Name -contains 'state') }).Count -eq 0) '每行应带 state 字段'

    $badState = @($rows | Where-Object { $script:allowedStates -notcontains [string]$_.state })
    Assert-Equal $badState.Count 0 ('state 取值应在约定集合内（异常：{0}）' -f (($badState | ForEach-Object { [string]$_.field + '=' + [string]$_.state }) -join ', '))

    # 目标表与 mock 当前值的差异项 → state=change（mock 的 21 项里有 5 项与默认目标表不同）
    $changeRows = @($rows | Where-Object { [string]$_.state -eq 'change' })
    Assert-True ($changeRows.Count -ge 5) ("应有 state=change 的行（实际 {0}）" -f $changeRows.Count)
    Assert-True (@($changeRows | Where-Object { [string]$_.field -eq 'MemoryInterleaving' }).Count -eq 1) 'MemoryInterleaving 应判为 change'
    Assert-True (@($changeRows | Where-Object { [string]$_.field -eq 'IOMMU' }).Count -eq 0) 'IOMMU 目标值等于当前值，不应判为 change'

    # 排序：精选项 > 可写项 > 只读项
    Assert-Equal ([bool]$rows[0].curated) $true '排序：精选项应在最前'
    Assert-Equal ([bool]$rows[-1].readonly) $true '排序：只读项应在最后'

    # 分组：目录行带 group，且输出 groups 清单
    $badGroup = @($rows | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.group) })
    Assert-Equal $badGroup.Count 0 '目录行 group 不应为空'
    Assert-Equal (@($doc1.groups).Count) 8 'result.groups 应输出 8 个分组'

    # 管理口按“启用的那个”选取（first-enabled）：Mock 品牌模式集合只有 id=1（InterfaceEnabled=true），
    # 解析阶段应命中 /Managers/1/EthernetInterfaces/1，且网络行仍只有 1 条（接口名来自配置，不变）
    $log2 = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal (@($log2 | Where-Object { $_ -match '^GET /redfish/v1/Managers/1/EthernetInterfaces/1 200$' }).Count -ge 1) $true '管理口应按启用接口（/EthernetInterfaces/1）解析'
    $netRows1 = @($doc1.rows | Where-Object { [string]$_.type -eq 'network' })
    Assert-Equal $netRows1.Count 1 '网络行应仍只有 1 条（bmc_network[0]）'

    # D3a：Xorcore 只有 /EthernetInterfaces/1，读 eth1 必 404；读当前值应走 ManagementInterface
    Assert-True ((@($doc1.warnings) -join '|') -notmatch 'eth1') '不应出现读取 eth1 失败的警告'
    Assert-Equal (@(Get-Content $script:MockLogFile -Encoding UTF8 | Where-Object { $_ -match '^GET /redfish/v1/Managers/1/EthernetInterfaces/eth1 404$' }).Count) 0 'Preview 不应请求不存在的 EthernetInterfaces/eth1'

    # 未点名项：mock 未提供的字段 → unavailable；目录只读项 → readonly
    $quiet = @($rows | Where-Object { [string]$_.field -eq 'QuietBoot' })
    Assert-Equal $quiet.Count 1 '应存在 QuietBoot 目录行'
    if ($quiet.Count -eq 1) {
        Assert-Equal ([bool]$quiet[0].configured) $false '未点名项 configured 应为 false'
        Assert-Equal ([string]$quiet[0].state) 'unavailable' 'mock 缺该字段时 state 应为 unavailable'
    }
    $dbg = @($rows | Where-Object { [string]$_.field -eq 'DEBUGMODE' })
    Assert-Equal $dbg.Count 1 '应存在 DEBUGMODE 目录行'
    if ($dbg.Count -eq 1) { Assert-Equal ([string]$dbg[0].state) 'readonly' '目录只读项 state 应为 readonly' }

    # ==== 3. -Items：只保留指定字段的 BIOS 行 ====
    $r2 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-TargetPath', $script:targetPath, '-Items', 'IOMMU'))
    Assert-Equal $r2.ExitCode 0 ("带 -Items 的 Preview 应 exit 0（输出：{0}）" -f $r2.Output)
    $doc2 = ConvertFrom-JsonOutput $r2.Output
    $rows2 = @($doc2.rows | Where-Object { [string]$_.type -eq 'bios' })
    Assert-Equal $rows2.Count 1 '-Items IOMMU 应只保留 1 个 BIOS 行'
    if ($rows2.Count -eq 1) { Assert-Equal ([string]$rows2[0].field) 'IOMMU' '-Items 筛选后的行应为 IOMMU' }

    # ==== 4. -Groups：只保留指定分组的目录行 ====
    $catalogDoc = Get-Content -LiteralPath (Join-Path $script:rootDir 'scripts\bios-profiles\xorcore.catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $perfExpected = @($catalogDoc.items | Where-Object { [string]$_.group -eq 'perf' }).Count
    $r3 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-TargetPath', $script:targetPath, '-Groups', 'perf'))
    Assert-Equal $r3.ExitCode 0 ("带 -Groups 的 Preview 应 exit 0（输出：{0}）" -f $r3.Output)
    $doc3 = ConvertFrom-JsonOutput $r3.Output
    $rows3 = @($doc3.rows | Where-Object { [string]$_.type -eq 'bios' })
    Assert-Equal $rows3.Count $perfExpected '-Groups perf 行数应等于目录中 perf 组项数'
    Assert-Equal (@($rows3 | Where-Object { [string]$_.group -ne 'perf' }).Count) 0 '-Groups perf 应只保留 group=perf 的行'

    # ==== 5. -RiskMax：过滤中/高风险行 ====
    $r4 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-TargetPath', $script:targetPath, '-RiskMax', 'low'))
    Assert-Equal $r4.ExitCode 0 ("带 -RiskMax 的 Preview 应 exit 0（输出：{0}）" -f $r4.Output)
    $doc4 = ConvertFrom-JsonOutput $r4.Output
    $rows4 = @($doc4.rows | Where-Object { [string]$_.type -eq 'bios' })
    Assert-True ($rows4.Count -gt 0) '-RiskMax low 应仍有低风险行'
    Assert-Equal (@($rows4 | Where-Object { [string]$_.risk -eq 'high' }).Count) 0 '-RiskMax low 不应含 risk=high 的行'
    Assert-Equal (@($rows4 | Where-Object { [string]$_.risk -eq 'medium' }).Count) 0 '-RiskMax low 不应含 risk=medium 的行'

    # ==== 6. 目标表拼错字段：unsupported 行 + 未知字段 warning（不得静默丢弃） ====
    $typoTarget = Join-Path $env:TEMP ('xorcore-typo-targets-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $tgtDoc = Get-Content -LiteralPath $script:targetPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $typoItems = @($tgtDoc.items)
        $typoItems += [pscustomobject]@{ field = 'IOMMU_TYPO'; target = 'Enabled'; apply = $true; group = 'pcie'; note = '故意拼错字段' }
        $typoDoc = [ordered]@{ brand = [string]$tgtDoc.brand; version = 1; items = @($typoItems) }
        [IO.File]::WriteAllText($typoTarget, ($typoDoc | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))

        $r5 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-TargetPath', $typoTarget))
        Assert-Equal $r5.ExitCode 0 ("拼错字段的目标表 Preview 应 exit 0（输出：{0}）" -f $r5.Output)
        $doc5 = ConvertFrom-JsonOutput $r5.Output
        $unsup = @($doc5.rows | Where-Object { [string]$_.state -eq 'unsupported' })
        Assert-True ($unsup.Count -ge 1) '拼错字段应产出 state=unsupported 的行'
        $typoRows = @($unsup | Where-Object { [string]$_.field -eq 'IOMMU_TYPO' })
        Assert-Equal $typoRows.Count 1 '拼错字段 IOMMU_TYPO 应有且仅有 1 行 unsupported'
        if ($typoRows.Count -eq 1) {
            Assert-Equal ([string]$typoRows[0].target) 'Enabled' 'unsupported 行的 target 应取目标表给定值'
            Assert-Equal ([string]$typoRows[0].verdict) '跳过-不支持' 'unsupported 行的 verdict 应为 跳过-不支持'
        }
        $warnText = (@($doc5.warnings) -join '|')
        Assert-True ($warnText -match '未知字段') '应输出 未知字段 warning'
        Assert-True ($warnText -match 'IOMMU_TYPO') '未知字段 warning 应点名该字段'
    } finally {
        if (Test-Path -LiteralPath $typoTarget -PathType Leaf) { Remove-Item -LiteralPath $typoTarget -Force }
    }

    # ==== 7. -CatalogPath 显式目录：绝对路径生效，且未配置项排同段末尾 ====
    # 断言具判别力：临时目录删掉 1 项 → 应只有 142 行（默认目录为 143 行，见第 2 组断言）
    $absCatalog = Join-Path $script:rootDir 'scripts\bios-profiles\xorcore.catalog.json'
    $trimCatalog = Join-Path $env:TEMP ('xorcore-catalog-trim-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $trimDoc = Get-Content -LiteralPath $absCatalog -Raw -Encoding UTF8 | ConvertFrom-Json
        $trimItems = @($trimDoc.items | Where-Object { [string]$_.field -ne 'DEBUGMODE' })
        $trimDoc.items = @($trimItems)
        [IO.File]::WriteAllText($trimCatalog, ($trimDoc | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))

        $r6 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-TargetPath', $script:targetPath, '-CatalogPath', $trimCatalog))
        Assert-Equal $r6.ExitCode 0 ("带 -CatalogPath 的 Preview 应 exit 0（输出：{0}）" -f $r6.Output)
        $doc6 = ConvertFrom-JsonOutput $r6.Output
        $rows6 = @($doc6.rows | Where-Object { [string]$_.type -eq 'bios' })
        Assert-Equal $rows6.Count 142 '-CatalogPath 显式目录生效：删 1 项后应只有 142 行'
        Assert-Equal (@($rows6 | Where-Object { [string]$_.field -eq 'DEBUGMODE' }).Count) 0 '被显式目录删除的 DEBUGMODE 不应出现（证明用的是显式目录）'
    } finally {
        if (Test-Path -LiteralPath $trimCatalog -PathType Leaf) { Remove-Item -LiteralPath $trimCatalog -Force }
    }

    # 非目录 JSON（目标表）误当 -CatalogPath → 明确报错，不得静默产出空行
    $r8 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-CatalogPath', $script:targetPath))
    $doc8 = ConvertFrom-JsonOutput $r8.Output
    Assert-True ($null -ne $doc8 -and -not [bool]$doc8.success) '目标表当 -CatalogPath 时 success 应为 false'
    if ($null -ne $doc8) { Assert-True (([string]$doc8.error) -match '不是品牌属性目录') '错误信息应提示 不是品牌属性目录' }

    # 排序：把未配置项 TDPBoost 的 priority 调到最前，若 Unset 不在 Priority 之前，它会排到已配置的 SMTControl 前面
    $tempCatalog = Join-Path $env:TEMP ('xorcore-catalog-sort-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $sortDoc = Get-Content -LiteralPath $absCatalog -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($it in @($sortDoc.items)) { if ([string]$it.field -eq 'TDPBoost') { $it.priority = 1 } }
        [IO.File]::WriteAllText($tempCatalog, ($sortDoc | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))

        $r7 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-TargetPath', $script:targetPath, '-CatalogPath', $tempCatalog))
        Assert-Equal $r7.ExitCode 0 ("带临时目录的 Preview 应 exit 0（输出：{0}）" -f $r7.Output)
        $doc7 = ConvertFrom-JsonOutput $r7.Output
        $rows7 = @($doc7.rows | Where-Object { [string]$_.type -eq 'bios' })
        Assert-Equal $rows7.Count 143 '-CatalogPath 显式目录应生效（143 行）'
        $idxSmt = -1
        $idxTdp = -1
        for ($i = 0; $i -lt $rows7.Count; $i++) {
            if ([string]$rows7[$i].field -eq 'SMTControl') { $idxSmt = $i }
            if ([string]$rows7[$i].field -eq 'TDPBoost') { $idxTdp = $i }
        }
        Assert-True ($idxSmt -ge 0 -and $idxTdp -ge 0) '排序断言需要 SMTControl 与 TDPBoost 两行'
        if ($idxSmt -ge 0 -and $idxTdp -ge 0) {
            Assert-True ($idxSmt -lt $idxTdp) '未配置项应排在同段末尾（已配置的 SMTControl 应在未配置的 TDPBoost 之前）'
        }
    } finally {
        if (Test-Path -LiteralPath $tempCatalog -PathType Leaf) { Remove-Item -LiteralPath $tempCatalog -Force }
    }
    # ==== 8. Apply：可省略 -ConfigPath（按目标表 apply=true 行），带 If-Match 写入，账号能力门控 ====
    $snapPath = Join-Path $env:TEMP ('xorcore-snap-' + [Guid]::NewGuid().ToString('N') + '.json')
    $accCfgPath = Join-Path $env:TEMP ('xorcore-acc-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        # 备份文件用快照脚本生成（Apply 强制要求 -BackupPath 存在）
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $snapOut = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapPath 2>&1 | Out-String)
        Assert-Equal $LASTEXITCODE 0 ("Apply 前置快照应成功（输出：{0}）" -f $snapOut)

        # 8.1 不带 -ConfigPath，只给 -TargetPath：清单应来自目标表（5 项 state=change）
        $logBefore = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $r9 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-BackupPath', $snapPath, '-Yes'))
        Assert-Equal $r9.ExitCode 0 ("无 -ConfigPath 的目录模式 Apply 应 exit 0（输出：{0}）" -f $r9.Output)
        Assert-True ($r9.Output -notmatch 'HTTP 412') 'If-Match 条件写不应出现 412'
        $doc9 = ConvertFrom-JsonOutput $r9.Output
        Assert-True ($null -ne $doc9) 'Apply 应输出单个可解析 JSON 对象'
        if ($null -ne $doc9) {
            Assert-Equal ([bool]$doc9.success) $true 'Apply result.success 应为 true'
            $written = @($doc9.rows | Where-Object { [string]$_.type -eq 'bios' -and [string]$_.verdict -eq '已写入' })
            Assert-True ($written.Count -ge 5) ("应写入目标表命中的 BIOS 行（实际 {0}）" -f $written.Count)
            Assert-Equal (@($written | Where-Object { [string]$_.field -eq 'MemoryInterleaving' }).Count) 1 'MemoryInterleaving 应写入'
            # 缺项/只读/未点名项不得写入
            Assert-Equal (@($doc9.rows | Where-Object { [string]$_.verdict -eq '已写入' -and [string]$_.state -in @('unavailable', 'readonly', 'unset', 'unsupported') }).Count) 0 '不可用/只读/未配置项不应写入'
        }
        $log9 = @(Get-Content $script:MockLogFile -Encoding UTF8)
        $biosPatches = @($log9 | Select-Object -Skip $logBefore | Where-Object { $_ -match '^PATCH /redfish/v1/Systems/1/Bios/Settings 200$' })
        Assert-True ($biosPatches.Count -ge 5) ("Bios/Settings 应发生 ≥5 次成功 PATCH（实际 {0}）" -f $biosPatches.Count)
        Assert-Equal (@($log9 | Where-Object { $_ -match '^(PATCH|POST) /redfish/v1/AccountService' }).Count) 0 '无账号配置时不应发账号写请求'
        # accountsWrite=true：目录构建会读账号集合与成员（账号行 current 才有值）
        $log9Apply = @($log9 | Select-Object -Skip $logBefore)
        Assert-True (@($log9Apply | Where-Object { $_ -match '^GET /redfish/v1/AccountService/Accounts 200$' }).Count -ge 1) 'accountsWrite=true 时应读取账号集合'
        Assert-True (@($log9Apply | Where-Object { $_ -match '^GET /redfish/v1/AccountService/Accounts/[^/]+ 200$' }).Count -ge 1) 'accountsWrite=true 时应读取账号成员'
        Assert-Equal (@($log9Apply | Where-Object { $_ -match '^GET /redfish/v1/AccountService/PasswordPolicy' }).Count) 0 '目录构建不应读取密码策略（策略只在账号写入前读取）'

        # 8.2 带 -ConfigPath（仅账号）：accountsWrite=true 的品牌必须真实 POST 建号
        $accCfg = [ordered]@{
            bios     = @()
            accounts = @([ordered]@{ username = 'accgate'; password = 'Acc@123456'; roleId = 'Administrator'; apply = $true })
        }
        [IO.File]::WriteAllText($accCfgPath, ($accCfg | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
        $logBefore2 = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $r10 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-ConfigPath', $accCfgPath, '-BackupPath', $snapPath, '-Yes'))
        Assert-Equal $r10.ExitCode 0 ("带账号配置的 Apply 应 exit 0（输出：{0}）" -f $r10.Output)
        $doc10 = ConvertFrom-JsonOutput $r10.Output
        Assert-True ($null -ne $doc10) '带账号配置的 Apply 应输出单个可解析 JSON 对象'
        if ($null -ne $doc10) {
            $accRows = @($doc10.rows | Where-Object { [string]$_.type -eq 'account' })
            Assert-Equal $accRows.Count 1 '应输出 1 个账号行'
            if ($accRows.Count -eq 1) { Assert-Equal ([string]$accRows[0].verdict) '已写入' 'accountsWrite=true 时账号行 verdict 应为 已写入' }
            Assert-True ((@($doc10.warnings) -join '|') -notmatch '账号写入已跳过') '不应再输出账号写入已跳过的 warning'
        }
        $log10 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logBefore2)
        Assert-Equal (@($log10 | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts 201$' }).Count) 1 '应真实 POST 创建 1 个账号'
        Assert-Equal (@($log10 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/PasswordPolicy 200$' }).Count) 1 '建号前应成功关闭密码复杂度'

        # 8.2b 已存在账号（沿用 8.2 刚建的 accgate）：走 PATCH 改密且必须带 RoleId，不得重复 POST
        $existCfg = [ordered]@{
            bios     = @()
            accounts = @([ordered]@{ username = 'accgate'; password = 'NewAcc@123'; roleId = 'Administrator'; apply = $true })
        }
        [IO.File]::WriteAllText($accCfgPath, ($existCfg | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
        $logBefore2b = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $r10b = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-ConfigPath', $accCfgPath, '-BackupPath', $snapPath, '-Yes'))
        Assert-Equal $r10b.ExitCode 0 ("已存在账号改密的 Apply 应 exit 0（输出：{0}）" -f $r10b.Output)
        $doc10b = ConvertFrom-JsonOutput $r10b.Output
        Assert-True ($null -ne $doc10b) '改密 Apply 应输出单个可解析 JSON 对象'
        if ($null -ne $doc10b) {
            $accRowsB = @($doc10b.rows | Where-Object { [string]$_.type -eq 'account' })
            Assert-Equal $accRowsB.Count 1 '应输出 1 个账号行'
            if ($accRowsB.Count -eq 1) { Assert-Equal ([string]$accRowsB[0].verdict) '已写入' '已存在账号改密成功后 verdict 应为 已写入' }
        }
        $log10b = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logBefore2b)
        Assert-Equal (@($log10b | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/Accounts/[^/]+ 200$' }).Count) 1 '已存在账号应 PATCH 改密成功（缺 RoleId 时 Mock 返回 400）'
        Assert-Equal (@($log10b | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts' }).Count) 0 '已存在账号不应再 POST 创建'

        # 8.3 类型下发：Integer 项（PXEBootWaitTime=3600）按数值写、枚举项（Bitspersecond=9600）仍按字符串写
        #     Mock 对 Xorcore 做类型校验：Integer 收字符串 → 400，枚举收数字 → 400，故“已写入”即证明类型正确
        #     目录里的 PXEBootWaitTime 上界是 5，为写 3600 用临时目录把上界放宽（不改仓库内 catalog）
        $typeTarget = Join-Path $env:TEMP ('xorcore-type-targets-' + [Guid]::NewGuid().ToString('N') + '.json')
        $typeCatalog = Join-Path $env:TEMP ('xorcore-type-catalog-' + [Guid]::NewGuid().ToString('N') + '.json')
        try {
            $baseDoc = Get-Content -LiteralPath $script:targetPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $typeItems = @($baseDoc.items | ForEach-Object {
                if ([string]$_.field -eq 'Bitspersecond') {
                    [pscustomobject]@{ field = 'Bitspersecond'; target = '9600'; apply = $true; group = 'io'; note = '枚举取值必须按字符串下发' }
                } else { $_ }
            })
            $typeItems += [pscustomobject]@{ field = 'PXEBootWaitTime'; target = '3600'; apply = $true; group = 'boot'; note = 'Integer 必须按数值下发' }
            $typeDoc = [ordered]@{ brand = [string]$baseDoc.brand; version = 1; items = @($typeItems) }
            [IO.File]::WriteAllText($typeTarget, ($typeDoc | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))

            $catDoc = Get-Content -LiteralPath (Join-Path $script:rootDir 'scripts\bios-profiles\xorcore.catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($ci in @($catDoc.items)) { if ([string]$ci.field -eq 'PXEBootWaitTime') { $ci.upperBound = 65535 } }
            [IO.File]::WriteAllText($typeCatalog, ($catDoc | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))

            $logBefore3 = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
            $rType = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $typeTarget, '-CatalogPath', $typeCatalog, '-BackupPath', $snapPath, '-Yes'))
            Assert-Equal $rType.ExitCode 0 ("Integer/枚举目标表 Apply 应 exit 0（输出：{0}）" -f $rType.Output)
            $docType = ConvertFrom-JsonOutput $rType.Output
            Assert-True ($null -ne $docType) 'Integer/枚举目标表 Apply 应输出单个可解析 JSON 对象'
            if ($null -ne $docType) {
                $intRows = @($docType.rows | Where-Object { [string]$_.type -eq 'bios' -and [string]$_.field -eq 'PXEBootWaitTime' })
                Assert-Equal $intRows.Count 1 '应输出 1 个 PXEBootWaitTime 行'
                if ($intRows.Count -eq 1) {
                    Assert-Equal ([string]$intRows[0].dataType) 'Integer' 'PXEBootWaitTime 目录类型应为 Integer'
                    Assert-Equal ([string]$intRows[0].state) 'change' 'PXEBootWaitTime 目标 3600 与当前 0 不同，state 应为 change'
                    Assert-Equal ([string]$intRows[0].verdict) '已写入' 'Integer 行应按数值下发并写入成功'
                }
                $bpsRows = @($docType.rows | Where-Object { [string]$_.type -eq 'bios' -and [string]$_.field -eq 'Bitspersecond' })
                Assert-Equal $bpsRows.Count 1 '应输出 1 个 Bitspersecond 行'
                if ($bpsRows.Count -eq 1) {
                    Assert-Equal ([string]$bpsRows[0].dataType) 'Enumeration' 'Bitspersecond 目录类型应为 Enumeration'
                    Assert-Equal ([string]$bpsRows[0].verdict) '已写入' '枚举行应按字符串下发（若被转成数字 Mock 会返回 400）'
                }
            }
            $logType = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logBefore3)
            Assert-Equal (@($logType | Where-Object { $_ -match '^PATCH /redfish/v1/Systems/1/Bios/Settings 400$' }).Count) 0 'Integer/枚举下发不应触发类型 400'
            Assert-True (@($logType | Where-Object { $_ -match '^PATCH /redfish/v1/Systems/1/Bios/Settings 200$' }).Count -ge 2) 'Bios/Settings 应至少 2 次成功 PATCH'
        } finally {
            if (Test-Path -LiteralPath $typeTarget -PathType Leaf) { Remove-Item -LiteralPath $typeTarget -Force }
            if (Test-Path -LiteralPath $typeCatalog -PathType Leaf) { Remove-Item -LiteralPath $typeCatalog -Force }
        }
    } finally {
        if (Test-Path -LiteralPath $snapPath -PathType Leaf) { Remove-Item -LiteralPath $snapPath -Force }
        if (Test-Path -LiteralPath $accCfgPath -PathType Leaf) { Remove-Item -LiteralPath $accCfgPath -Force }
    }
} finally {
    Stop-Mock
}

# ==== 9. 首次 BIOS Settings PATCH 返回 412（-FailFirstBiosPatch412）：客户端应重读 ETag 重试，不丢行 ====
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -RequireIfMatch -FailFirstBiosPatch412
    $snapPath2 = Join-Path $env:TEMP ('xorcore-snap412-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $snapOut = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapPath2 2>&1 | Out-String)
        Assert-Equal $LASTEXITCODE 0 ("412 用例前置快照应成功（输出：{0}）" -f $snapOut)
        $logBefore412 = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $r412 = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-BackupPath', $snapPath2, '-Yes'))
        Assert-Equal $r412.ExitCode 0 ("首次 412 的 Apply 应 exit 0（输出：{0}）" -f $r412.Output)
        $doc412 = ConvertFrom-JsonOutput $r412.Output
        Assert-True ($null -ne $doc412) '首次 412 的 Apply 应输出单个可解析 JSON 对象'
        if ($null -ne $doc412) {
            $written412 = @($doc412.rows | Where-Object { [string]$_.type -eq 'bios' -and [string]$_.verdict -eq '已写入' })
            Assert-True ($written412.Count -ge 5) ("首次 412 后仍应写入目标表全部行（实际 {0}）" -f $written412.Count)
            Assert-Equal (@($written412 | Where-Object { [string]$_.field -eq 'MemoryInterleaving' }).Count) 1 '首次 412 后 MemoryInterleaving 仍应写入'
        }
        $log412 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logBefore412)
        Assert-Equal (@($log412 | Where-Object { $_ -match '^PATCH /redfish/v1/Systems/1/Bios/Settings 412$' }).Count) 1 '应发生且仅发生 1 次 412'
        Assert-True (@($log412 | Where-Object { $_ -match '^PATCH /redfish/v1/Systems/1/Bios/Settings 200$' }).Count -ge 5) '412 后重试应全部成功（≥5 次 200）'
    } finally {
        if (Test-Path -LiteralPath $snapPath2 -PathType Leaf) { Remove-Item -LiteralPath $snapPath2 -Force }
    }
} finally {
    Stop-Mock
}

# ==== 10. 无目录品牌（HPE）回归：语义缺口项不得误报为 unsupported / 未知字段 ====
#     背景：目标表拼错字段的告警语义只应出现在目录模式的目标表校验中；HPE 无目录、无目标表时
#     不应把语义缺口项（status=unsupported 的映射项）误报成 bios 行或“未知字段”。
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand HPE
    $rHpe = Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Preview', '-Brand', 'HPE'))
    Assert-Equal $rHpe.ExitCode 0 ("HPE Preview 应 exit 0（输出：{0}）" -f $rHpe.Output)
    $docHpe = ConvertFrom-JsonOutput $rHpe.Output
    Assert-True ($null -ne $docHpe) 'HPE Preview 应输出单个可解析 JSON 对象'
    if ($null -ne $docHpe) {
        $hpeBios = @($docHpe.rows | Where-Object { [string]$_.type -eq 'bios' })
        Assert-True ($hpeBios.Count -gt 0) 'HPE Preview 应有 BIOS 语义行'
        Assert-Equal (@($hpeBios | Where-Object { [string]$_.state -eq 'unsupported' }).Count) 0 'HPE 无目录时不应出现 state=unsupported 的 bios 行'
        Assert-True ((@($docHpe.warnings) -join '|') -notmatch '未知字段') 'HPE 无目标表时 warnings 不应含 未知字段'
    }
} finally {
    Stop-Mock
}

# ==== 12. 复杂度关闭路由（-Brand Xorcore）：应走标准路径，不再走 H3C 老路径 ====
function Invoke-AccountOnlyApply {
    param([string]$AccCfgPath, [string]$SnapPath)
    return Invoke-ConfigScript ($script:stdArgs + @('-Action', 'Apply', '-TargetPath', $script:targetPath, '-ConfigPath', $AccCfgPath, '-BackupPath', $SnapPath, '-Yes'))
}

function New-AccountConfig {
    param([string]$Path, [string]$User, [string]$Pwd)
    $cfg = [ordered]@{ bios = @(); accounts = @([ordered]@{ username = $User; password = $Pwd; roleId = 'Administrator'; apply = $true }) }
    [IO.File]::WriteAllText($Path, ($cfg | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
}

# 12.1 路由判别：Mock 同时暴露 PasswordPolicy 与 Oem.Public.PassWordRule。
#      老路径会 PATCH /redfish/v1/AccountService；标准路径先命中 PasswordPolicy 即返回。
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -OemPasswordRule
    $accP = Join-Path $env:TEMP ('xorcore-acc12-' + [Guid]::NewGuid().ToString('N') + '.json')
    $snapP = Join-Path $env:TEMP ('xorcore-snap12-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $null = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapP 2>&1 | Out-String)
        New-AccountConfig -Path $accP -User 'accroute' -Pwd 'Acc@123456'
        $logA = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $rA = Invoke-AccountOnlyApply -AccCfgPath $accP -SnapPath $snapP
        Assert-Equal $rA.ExitCode 0 ("12.1 Apply 应 exit 0（输出：{0}）" -f $rA.Output)
        $logA2 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logA)
        Assert-Equal (@($logA2 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService/PasswordPolicy 200$' }).Count) 1 '标准路径应先成功关闭 PasswordPolicy 复杂度'
        Assert-Equal (@($logA2 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService 200$' }).Count) 0 '中科可控不应再走 H3C 老路径（不 PATCH AccountService 根）'
        $docA = ConvertFrom-JsonOutput $rA.Output
        if ($null -ne $docA) { Assert-True ((@($docA.warnings) -join '|') -notmatch '密码复杂度校验未关闭') '复杂度关闭成功时不应输出未关闭警告' }
    } finally {
        if (Test-Path -LiteralPath $accP) { Remove-Item -LiteralPath $accP -Force }
        if (Test-Path -LiteralPath $snapP) { Remove-Item -LiteralPath $snapP -Force }
    }
} finally { Stop-Mock }

# 12.2 候选补强：PasswordPolicy 不可用（-NoComplexity→404），仅 Oem.Public.PassWordRule 可命中
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -OemPasswordRule -NoComplexity
    $accP2 = Join-Path $env:TEMP ('xorcore-acc12b-' + [Guid]::NewGuid().ToString('N') + '.json')
    $snapP2 = Join-Path $env:TEMP ('xorcore-snap12b-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $null = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapP2 2>&1 | Out-String)
        New-AccountConfig -Path $accP2 -User 'accoem' -Pwd 'Acc@123456'
        $logB = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $rB = Invoke-AccountOnlyApply -AccCfgPath $accP2 -SnapPath $snapP2
        Assert-Equal $rB.ExitCode 0 ("12.2 Apply 应 exit 0（输出：{0}）" -f $rB.Output)
        $logB2 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logB)
        Assert-True (@($logB2 | Where-Object { $_ -match '^PATCH /redfish/v1/AccountService 200$' }).Count -ge 1) '应通过 Oem.Public.PassWordRule 候选关闭复杂度'
        Assert-Equal (@($logB2 | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts 201$' }).Count) 1 '复杂度关闭后仍应建号成功'
        $docB = ConvertFrom-JsonOutput $rB.Output
        if ($null -ne $docB) { Assert-True ((@($docB.warnings) -join '|') -notmatch '密码复杂度校验未关闭') 'OEM 候选命中时不应输出未关闭警告' }
    } finally {
        if (Test-Path -LiteralPath $accP2) { Remove-Item -LiteralPath $accP2 -Force }
        if (Test-Path -LiteralPath $snapP2) { Remove-Item -LiteralPath $snapP2 -Force }
    }
} finally { Stop-Mock }

# 12.3 负向：所有候选都不存在（无 PasswordPolicy、无 Oem）→ 只给人工步骤，不阻断建号
try {
    Start-Mock -Port $script:MockPort -AuthMode Basic -Brand Xorcore -NoComplexity
    $accP3 = Join-Path $env:TEMP ('xorcore-acc12c-' + [Guid]::NewGuid().ToString('N') + '.json')
    $snapP3 = Join-Path $env:TEMP ('xorcore-snap12c-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $snapScript = Join-Path $script:rootDir 'scripts\H3C-Bios-Snapshot.ps1'
        $null = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $snapScript -Base $script:MockBase -User admin -Pass admin -SnapshotPath $snapP3 2>&1 | Out-String)
        New-AccountConfig -Path $accP3 -User 'accneg' -Pwd 'Acc@123456'
        $logC = @(Get-Content $script:MockLogFile -Encoding UTF8).Count
        $rC = Invoke-AccountOnlyApply -AccCfgPath $accP3 -SnapPath $snapP3
        Assert-Equal $rC.ExitCode 0 ("12.3 Apply 应 exit 0（输出：{0}）" -f $rC.Output)
        $docC = ConvertFrom-JsonOutput $rC.Output
        Assert-True ($null -ne $docC) '12.3 应输出单个可解析 JSON 对象'
        if ($null -ne $docC) {
            Assert-True ((@($docC.warnings) -join '|') -match '密码复杂度校验未关闭') '候选全不命中时应输出未关闭警告'
            $accRowsC = @($docC.rows | Where-Object { [string]$_.type -eq 'account' })
            Assert-Equal $accRowsC.Count 1 '12.3 应输出 1 个账号行'
            if ($accRowsC.Count -eq 1) { Assert-Equal ([string]$accRowsC[0].verdict) '已写入' '复杂度失败不得阻断建号，账号行应为 已写入' }
        }
        $logC2 = @(Get-Content $script:MockLogFile -Encoding UTF8 | Select-Object -Skip $logC)
        Assert-Equal (@($logC2 | Where-Object { $_ -match '^POST /redfish/v1/AccountService/Accounts 201$' }).Count) 1 '12.3 仍应 POST 建号成功'
    } finally {
        if (Test-Path -LiteralPath $accP3) { Remove-Item -LiteralPath $accP3 -Force }
        if (Test-Path -LiteralPath $snapP3) { Remove-Item -LiteralPath $snapP3 -Force }
    }
} finally { Stop-Mock }

Write-Output ("通过 {0} / 失败 {1}" -f $script:passCount, $script:failCount)
if ($script:failCount -gt 0) { exit 1 }
exit 0
