# tests/test-plan.ps1
# Task 3 测试：Get-Manifest + New-BiosPlan（纯函数，不依赖 HTTP）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-plan.ps1

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:sampleDir = Join-Path $script:testRoot 'sample-data'

# ---- 装载 sample 数据（Current / Settings / Allowed）----
$current = (Get-Content -Path (Join-Path $script:sampleDir 'sample-bios.json') -Raw -Encoding UTF8 | ConvertFrom-Json).Attributes
$settings = (Get-Content -Path (Join-Path $script:sampleDir 'sample-settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json).Attributes
$registry = Get-Content -Path (Join-Path $script:sampleDir 'sample-registry.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$allowed = @{}
foreach ($p in $registry.RegistryEntries.Attributes.PSObject.Properties) {
    $allowed[$p.Name] = @($p.Value | ForEach-Object { $_.ValueName })
}

$manifestPath = Join-Path $script:rootDir 'scripts\bios-targets.json'

# ---- Get-Manifest：解析 + 各段齐全 + 失败分支 ----
$manifest = Get-Manifest -Path $manifestPath
# 与脚本一致：Socket 模式过滤（排除 dieMode=true 的 Die 配套行），清单其余断言基于过滤后集合
$manifest.bios = @($manifest.bios | Where-Object {
    (-not $_.PSObject.Properties.Name.Contains('dieMode')) -or ($_.dieMode -eq $false)
})
Assert-Equal @($manifest.bios).Count 11 -Msg '清单 bios 段应 11 项（Socket 模式过滤后）'
Assert-Equal @($manifest.accounts).Count 2 -Msg '清单 accounts 段应有 2 项'
Assert-Equal @($manifest.bmc_network).Count 1 -Msg '清单 bmc_network 段应有 1 项'
Assert-Equal $manifest.account_policy.password_complexity_check $false -Msg 'account_policy.password_complexity_check 应为 false'

# 文件不存在 → throw 且消息清晰
$threw = $false
try { Get-Manifest -Path (Join-Path $env:TEMP 'no-such-manifest.json') } catch { $threw = $true; Assert-Equal ($_.Exception.Message -match '清单文件不存在') $true }
Assert-Equal $threw $true -Msg '清单文件不存在应 throw'

# JSON 非法 → throw 且消息含解析失败
$badPath = Join-Path $env:TEMP ('bad-manifest-' + [guid]::NewGuid().ToString('N') + '.json')
Set-Content -Path $badPath -Value '{ "bios": [ ' -Encoding UTF8
$threw = $false
try { Get-Manifest -Path $badPath } catch { $threw = $true; Assert-Equal ($_.Exception.Message -match 'JSON 解析失败') $true }
Assert-Equal $threw $true -Msg '非法 JSON 应 throw 解析失败'
Remove-Item -Force $badPath

# 缺必需字段（无 accounts）→ throw
$badPath2 = Join-Path $env:TEMP ('bad-manifest-' + [guid]::NewGuid().ToString('N') + '.json')
Set-Content -Path $badPath2 -Value '{"bios":[]}' -Encoding UTF8
$threw = $false
try { Get-Manifest -Path $badPath2 } catch { $threw = $true; Assert-Equal ($_.Exception.Message -match 'accounts') $true }
Assert-Equal $threw $true -Msg '缺必需字段应 throw'
Remove-Item -Force $badPath2

# ---- New-BiosPlan：真实清单 + sample-bios 当前值 ----
$plan = New-BiosPlan -Manifest $manifest -Current $current -Settings $settings -Allowed $allowed

Assert-Equal @($plan).Count 11 -Msg '计划行数应为 11（含 BootOrder 不可判定）'

$row = $plan | Where-Object { $_.Field -eq 'IOMMU' }
Assert-Equal $row.Action 'change' -Msg 'IOMMU Disabled→Enabled 应为 change'
Assert-Equal $row.Target 'Enabled'
Assert-Equal $row.Mode 'change'

$row = $plan | Where-Object { $_.Field -eq 'AESMode' }
Assert-Equal $row.Action 'skip-satisfied' -Msg 'AESMode 当前已满足应为 skip-satisfied'

$row = $plan | Where-Object { $_.Field -eq 'CorePerformanceBoost' }
Assert-Equal $row.Action 'skip-satisfied' -Msg 'CorePerformanceBoost 当前 Auto=目标 Auto 应为 skip-satisfied'
Assert-Equal $row.Mode 'change' -Msg 'CorePerformanceBoost 已改为 change 项（Disabled 机器会被改回 Auto）'

# 3 个 XHCI 字段（含括号特殊字符）→ change，且 Current 取值正确
foreach ($f in @('XHCIController1enable(Die1)', 'XHCI2enable(MCM1/Die0)', 'XHCI3enable(MCM1/Die1)')) {
    $row = $plan | Where-Object { $_.Field -eq $f }
    Assert-Equal @($row).Count 1 -Msg "字段 $f 应恰有 1 行"
    Assert-Equal $row.Action 'change' -Msg "字段 $f 应为 change"
    Assert-Equal $row.Current 'Auto' -Msg "字段 $f 当前值应读取为 Auto（特殊字符字段名）"
}

# RDSEEDandRDRANDControl：允许值含 Enabled → change
$row = $plan | Where-Object { $_.Field -eq 'RDSEEDandRDRANDControl' }
Assert-Equal $row.Action 'change' -Msg 'RDSEED（允许值含 Enabled）应为 change'
Assert-Equal $row.Target 'Enabled'

# DeterminismControl 不存在 → DeterminismSlider 无前置项，仍 change
Assert-Equal @($plan | Where-Object { $_.Key -like 'prereq*' }).Count 0 -Msg 'DeterminismControl 不存在时不应有前置行'
$row = $plan | Where-Object { $_.Field -eq 'DeterminismSlider' }
Assert-Equal $row.Action 'change' -Msg 'DeterminismSlider 应为 change'
Assert-Equal $row.Target 'Performance'

# BootOrder 字段（不在 Current 中）→ skip-unsupported
$row = $plan | Where-Object { $_.Field -eq 'BootOrder' }
Assert-Equal $row.Action 'skip-unsupported' -Msg 'BootOrder 字段不存在应 skip-unsupported'
Assert-Equal ($row.Note -match '不存在') $true

# ---- 特殊字符字段名（追加进测试清单，验证字符串成员访问）----
$testManifest = [pscustomobject]@{ bios = @(
    @($manifest.bios) + @(
        [pscustomobject]@{ key = 'c_state'; field = 'GlobalC-stateControl'; target = 'Disabled'; mode = 'confirm' },
        [pscustomobject]@{ key = 'pxe'; field = 'OCP3.0Pxe'; target = 'Enabled'; mode = 'confirm' },
        [pscustomobject]@{ key = 'iommu_confirm'; field = 'IOMMU'; target = 'Enabled'; mode = 'confirm' }
    )
) }
$plan2 = New-BiosPlan -Manifest $testManifest -Current $current -Settings $settings -Allowed $allowed

$row = $plan2 | Where-Object { $_.Field -eq 'GlobalC-stateControl' }
Assert-Equal $row.Current 'Disabled' -Msg 'GlobalC-stateControl 当前值应读取为 Disabled'
Assert-Equal $row.Action 'skip-satisfied' -Msg 'GlobalC-stateControl 已满足应为 skip-satisfied'

$row = $plan2 | Where-Object { $_.Field -eq 'OCP3.0Pxe' }
Assert-Equal $row.Current 'Enabled' -Msg 'OCP3.0Pxe 当前值应读取为 Enabled'
Assert-Equal $row.Action 'skip-satisfied' -Msg 'OCP3.0Pxe 已满足应为 skip-satisfied'

# confirm 且当前≠目标：Action=change、Mode=confirm、Note 标注 mode=confirm
$row = $plan2 | Where-Object { $_.Key -eq 'iommu_confirm' }
Assert-Equal $row.Action 'change' -Msg 'confirm 项当前≠目标且值合法应为 change'
Assert-Equal $row.Mode 'confirm'
Assert-Equal ($row.Note -match 'mode=confirm') $true -Msg 'confirm 的 change 行应标注 mode=confirm'

# ---- 注入：allowed 无 Enabled（仅 Auto）→ rdrand 走 fallback=Auto ----
$allowedR = @{} + $allowed
$allowedR['RDSEEDandRDRANDControl'] = @('Auto')
$planR = New-BiosPlan -Manifest $manifest -Current $current -Settings $settings -Allowed $allowedR
$row = $planR | Where-Object { $_.Field -eq 'RDSEEDandRDRANDControl' }
Assert-Equal $row.Action 'change' -Msg '目标不合法且有 fallback 应为 change'
Assert-Equal $row.Target 'Auto' -Msg 'fallback 应把目标替换为 Auto'
Assert-Equal ($row.Note -match 'fallback') $true -Msg 'Note 应注明已用 fallback'
Assert-Equal ($row.Note -match 'Auto 即默认启用') $true -Msg 'Note 应含 fallbackNote'

# ---- 注入：allowed 无 Enabled 且去掉 fallback → skip-invalid ----
$manifestNF = [pscustomobject]@{ bios = @(
    @($manifest.bios | ForEach-Object {
        $copy = $_.PSObject.Copy()
        if ($copy.key -eq 'rdrand') { [void]$copy.PSObject.Properties.Remove('fallback'); [void]$copy.PSObject.Properties.Remove('fallbackNote') }
        $copy
    })
) }
$planNF = New-BiosPlan -Manifest $manifestNF -Current $current -Settings $settings -Allowed $allowedR
$row = $planNF | Where-Object { $_.Field -eq 'RDSEEDandRDRANDControl' }
Assert-Equal $row.Action 'skip-invalid' -Msg '目标不合法且无 fallback 应为 skip-invalid'
Assert-Equal ($row.Note -match '不合法') $true -Msg 'skip-invalid 应附不合法提示'

# ---- prereq 正向：DeterminismControl 存在（Current=Auto）且允许值含 Manual → 前置行插入 ----
$currentP = [pscustomobject]@{}
$current.PSObject.Properties | ForEach-Object { $currentP | Add-Member -NotePropertyName $_.Name -NotePropertyValue $_.Value }
$currentP | Add-Member -NotePropertyName 'DeterminismControl' -NotePropertyValue 'Auto'
$allowedP = @{} + $allowed
$allowedP['DeterminismControl'] = @('Auto', 'Manual')
$planP = New-BiosPlan -Manifest $manifest -Current $currentP -Settings $settings -Allowed $allowedP
$pre = $planP | Where-Object { $_.Key -eq 'prereq-DeterminismControl' }
Assert-Equal @($pre).Count 1 -Msg '前置字段存在且允许值含目标值时应插入前置行'
Assert-Equal $pre.Action 'change'
Assert-Equal $pre.Target 'Manual'
$idxPre = [Array]::IndexOf([object[]]$planP, $pre)
$idxSlider = -1
for ($i = 0; $i -lt @($planP).Count; $i++) { if (@($planP)[$i].Field -eq 'DeterminismSlider') { $idxSlider = $i; break } }
Assert-Equal ($idxPre -ge 0 -and $idxPre -lt $idxSlider) $true -Msg '前置行应排在 DeterminismSlider 行之前'

# ---- prereq 目标值不在允许值内 → 前置行不插入 ----
$allowedP2 = @{} + $allowed
$allowedP2['DeterminismControl'] = @('Auto')
$planP2 = New-BiosPlan -Manifest $manifest -Current $currentP -Settings $settings -Allowed $allowedP2
Assert-Equal @($planP2 | Where-Object { $_.Key -eq 'prereq-DeterminismControl' }).Count 0 -Msg '允许值不含前置目标值时不插入前置行'

# ---- Settings 待生效值已为目标值 → 不重复提交 ----
$settingsS = [pscustomobject]@{}
$settings.PSObject.Properties | ForEach-Object { $settingsS | Add-Member -NotePropertyName $_.Name -NotePropertyValue $_.Value }
$settingsS.IOMMU = 'Enabled'
$planS = New-BiosPlan -Manifest $manifest -Current $current -Settings $settingsS -Allowed $allowed
$row = $planS | Where-Object { $_.Field -eq 'IOMMU' }
Assert-Equal $row.Action 'skip-satisfied' -Msg '待生效值已为目标值时应 skip-satisfied（不重复提交）'
Assert-Equal ($row.Note -match '待生效') $true

# ---- 回归：Settings=$null（真机 /Bios/Settings 无待生效变更、文档缺 Attributes）→ 不崩溃、按无待生效值判定 ----
$planNull = New-BiosPlan -Manifest $manifest -Current $current -Settings $null -Allowed $allowed
Assert-Equal @($planNull).Count 11 -Msg 'Settings=$null 时计划行数仍应为 11'
$row = $planNull | Where-Object { $_.Field -eq 'IOMMU' }
Assert-Equal $row.Action 'change' -Msg 'Settings=$null 时 IOMMU 仍应为 change（按当前值 Disabled→Enabled）'

# ---- 回归：Current=$null（/Bios 文档缺 Attributes 的兜底）→ 不崩溃、字段缺失逐项按 Settings/unsupported 判定 ----
$planCurNull = New-BiosPlan -Manifest $manifest -Current $null -Settings $settings -Allowed $allowed
Assert-Equal @($planCurNull).Count 11 -Msg 'Current=$null 时计划行数仍应为 11'
# 9 项字段不在 Current 且 Settings 未满足目标 → skip-unsupported；
# AESMode / CorePerformanceBoost 两项 Settings 已满足目标 → skip-satisfied（不重复提交）
Assert-Equal @($planCurNull | Where-Object { $_.Action -eq 'skip-unsupported' }).Count 9 -Msg 'Current=$null 时应 9 行 skip-unsupported'
Assert-Equal @($planCurNull | Where-Object { $_.Action -eq 'skip-satisfied' }).Count 2 -Msg 'Current=$null 时应 2 行 skip-satisfied（AESMode/CorePerformanceBoost）'

Write-Output 'PASS: test-plan.ps1 全部通过'
