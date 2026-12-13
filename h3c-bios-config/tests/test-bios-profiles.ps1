# tests/test-bios-profiles.ps1
# Task 8 测试：语义需求清单（requirements.json）、品牌映射（*.map.json）与 Get-ActiveManifest 编译（纯逻辑，无 Mock/网络）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-bios-profiles.ps1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$productRoot = Split-Path -Parent $PSScriptRoot
$profilesDir = Join-Path $productRoot 'scripts\bios-profiles'
$manifestPath = Join-Path $productRoot 'scripts\bios-targets.json'
$requirementsPath = Join-Path $profilesDir 'requirements.json'

# 读 JSON（UTF-8）；解析失败返回 $null，由断言给出可读消息
function Read-JsonFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return ((Get-Content -LiteralPath $Path -Raw -Encoding UTF8) | ConvertFrom-Json) } catch { return $null }
}

function Get-ItemKeys {
    param($Collection)
    $out = @()
    foreach ($x in @($Collection)) {
        if ($null -eq $x) { continue }
        $k = $null
        if ($x -is [System.Collections.IDictionary]) { if ($x.Contains('key')) { $k = $x['key'] } }
        elseif ($null -ne $x.PSObject.Properties['key']) { $k = $x.key }
        if (-not [string]::IsNullOrWhiteSpace([string]$k)) { $out += [string]$k }
    }
    return $out
}

# ---- 1. requirements.json 可解析且覆盖约定语义键 ----
Assert-Equal (Test-Path -LiteralPath $requirementsPath -PathType Leaf) $true -Msg ('缺少 requirements.json：' + $requirementsPath)
$req = Read-JsonFile $requirementsPath
Assert-Equal ($null -ne $req) $true -Msg 'requirements.json 解析失败'
Assert-Equal ($req.version -eq 1 -or [int]$req.version -ge 1) $true -Msg 'requirements.json 应含 version>=1'
$reqKeys = @(Get-ItemKeys $req.items)
Assert-Equal ($reqKeys.Count -gt 0) $true -Msg 'requirements.json items 为空'
foreach ($k in @('aes', 'iommu', 'memory_interleaving', 'smt', 'usb3', 'sr_iov', 'c_state', 'rdrand', 'terminal_type', 'boot_order', 'bmc_ip_source')) {
    Assert-Equal (@($reqKeys | Where-Object { $_ -ieq $k }).Count) 1 -Msg ('requirements.json 缺少语义键：' + $k)
}

# ---- 2. H3C 清单一致性：bios-targets.json 的每个 key 都在 requirements 中 ----
$manifest = Read-JsonFile $manifestPath
Assert-Equal ($null -ne $manifest) $true -Msg 'bios-targets.json 解析失败'
$h3cRowCount = @($manifest.bios).Count
foreach ($row in @($manifest.bios)) {
    $key = [string]$row.key
    Assert-Equal (@($reqKeys | Where-Object { $_ -ieq $key }).Count -ge 1) $true -Msg ('requirements.json 未覆盖 H3C 清单键：' + $key)
}

# ---- 3. H3C：Legacy 路径原样返回清单 ----
$h3c = Get-ActiveManifest -Brand 'H3C' -ManifestPath $manifestPath
Assert-Equal $h3c.Mode 'Legacy' -Msg 'H3C 应走 Legacy'
Assert-Equal @($h3c.bios).Count $h3cRowCount -Msg 'H3C bios 行数应等于清单行数'
Assert-Equal @($h3c.unsupported).Count 0 -Msg 'H3C unsupported 应为空'
Assert-Equal @($h3c.accounts).Count @($manifest.accounts).Count -Msg 'H3C 账号应原样返回'
Assert-Equal $h3c.account_policy.password_complexity_check ([bool]$manifest.account_policy.password_complexity_check) -Msg 'H3C 密码策略应原样返回'
Assert-Equal @($h3c.bmc_network).Count @($manifest.bmc_network).Count -Msg 'H3C 管理口应原样返回'

# H3C 传 -MapPath：忽略且不抛
$h3cIgnore = Get-ActiveManifest -Brand 'H3C' -ManifestPath $manifestPath -MapPath 'Z:\nope-map.json'
Assert-Equal $h3cIgnore.Mode 'Legacy' -Msg 'H3C 传 -MapPath 应忽略并保持 Legacy'
Assert-Equal @($h3cIgnore.bios).Count $h3cRowCount -Msg 'H3C 传 -MapPath 不应改变行数'

# ---- 4. HPE：Semantic 编译 ----
$hpe = Get-ActiveManifest -Brand 'HPE'
Assert-Equal $hpe.Mode 'Semantic' -Msg 'HPE 应走 Semantic'
$hpeRows = @($hpe.bios)
Assert-Equal ($hpeRows.Count -gt 0) $true -Msg 'HPE 编译结果不应为空'
foreach ($row in $hpeRows) {
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$row.field)) $false -Msg 'HPE 行 field 不应为空'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$row.target)) $false -Msg ('HPE 行 target 不应为空：' + $row.key)
    $m = [string]$row.mode
    Assert-Equal ($m -eq 'change' -or $m -eq 'confirm') $true -Msg ('HPE 行 mode 非法：' + $m)
}

# needs-confirm 的项若编译成行，必须 mode=confirm 且带“品牌映射待确认”
$ncRows = @($hpeRows | Where-Object { [string]$_.note -like '*品牌映射待确认*' })
Assert-Equal ($ncRows.Count -gt 0) $true -Msg 'HPE 应至少有一个 needs-confirm 行'
foreach ($row in $ncRows) {
    Assert-Equal ([string]$row.mode) 'confirm' -Msg ('needs-confirm 行必须 mode=confirm：' + $row.key)
    Assert-Equal ([string]$row.status) 'needs-confirm' -Msg ('needs-confirm 行必须带 status 标记：' + $row.key)
}
# mapped + make-sure 项（如 HPE aes）编译为 change，保证“确保目标值”而非只核对
$hpeAes = @($hpeRows | Where-Object { [string]$_.key -eq 'aes' })
Assert-Equal $hpeAes.Count 1 -Msg 'HPE 应有 aes 行'
Assert-Equal ([string]$hpeAes[0].mode) 'change' -Msg 'HPE aes（mapped/make-sure）应编译为 change'

# unsupported / not-applicable 不进入 bios
$hpeUnsupported = @($hpe.unsupported)
Assert-Equal ($hpeUnsupported.Count -gt 0) $true -Msg 'HPE 应有 unsupported 项'
$hpeBiosKeys = @(Get-ItemKeys $hpeRows)
foreach ($u in $hpeUnsupported) {
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$u.key)) $false -Msg 'unsupported 项 key 不应为空'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$u.status)) $false -Msg 'unsupported 项 status 不应为空'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$u.reason)) $false -Msg 'unsupported 项 reason 不应为空'
    Assert-Equal (@($hpeBiosKeys | Where-Object { $_ -ieq [string]$u.key }).Count) 0 -Msg ('unsupported 项不应出现在 bios：' + $u.key)
}
Assert-Equal (@($hpeUnsupported | Where-Object { [string]$_.key -ieq 'raid_mode' }).Count) 1 -Msg 'HPE 应将 raid_mode 归入 unsupported'
Assert-Equal (@($hpeUnsupported | Where-Object { [string]$_.key -ieq 'memory_interleaving_die' }).Count) 1 -Msg 'HPE 应将 H3C 专用项 memory_interleaving_die 归入 unsupported'
Assert-Equal (@($hpeUnsupported | Where-Object { [string]$_.key -ieq 'rdrand' -and [string]$_.status -ieq 'needs-confirm' }).Count) 1 -Msg '无候选属性的 needs-confirm 项应记入 unsupported（status=needs-confirm）'

# 账号 / 密码策略 / 管理口来自 requirements + profile
$hpeAccounts = @($hpe.accounts)
Assert-Equal $hpeAccounts.Count 2 -Msg 'HPE 默认账号数应为 2'
Assert-Equal ([string]$hpeAccounts[0].username) 'admin'
Assert-Equal ([string]$hpeAccounts[0].mode) 'reset-if-exists'
Assert-Equal ([string]$hpeAccounts[1].username) 'taobao'
Assert-Equal ([string]$hpeAccounts[1].mode) 'create-or-reset'
Assert-Equal $hpe.account_policy.password_complexity_check $false -Msg '非 H3C 密码复杂度默认 false'
$hpeNet = @($hpe.bmc_network)
Assert-Equal $hpeNet.Count 1 -Msg '非 H3C bmc_network 应为 1 项'
Assert-Equal ([string]$hpeNet[0].key) 'bmc_ip_source'
Assert-Equal ([string]$hpeNet[0].addressOrigin) 'DHCP'
Assert-Equal ([string]::IsNullOrWhiteSpace([string]$hpeNet[0].interface)) $false -Msg '非 H3C 管理口 interface 不应为空'

# ---- 5. 非 H3C 不读取/不校验不存在的 -ManifestPath ----
$hpeNoManifest = Get-ActiveManifest -Brand 'HPE' -ManifestPath 'Z:\nope.json'
Assert-Equal $hpeNoManifest.Mode 'Semantic' -Msg '非 H3C 传不存在的 -ManifestPath 不应抛错'

# ---- 6. -MapPath 覆盖：临时映射文件生效、多属性项拆行 ----
$tmpMapPath = Join-Path $env:TEMP ('bios-map-' + [guid]::NewGuid().ToString('N') + '.json')
$tmpMap = @{
    brand = 'HPE'
    items = @{
        aes    = @{ attributes = @(@{ name = 'TempAes'; target = 'Enabled' }); status = 'mapped' }
        iommu  = @{ attributes = @(@{ name = 'TempIommu'; target = 'Enabled' }); status = 'mapped' }
        usb3   = @{ attributes = @(@{ name = 'TempUsbA'; target = 'Enabled' }, @{ name = 'TempUsbB'; target = 'Enabled' }); status = 'mapped' }
        rdrand = @{ attributes = @(); status = 'needs-confirm'; reason = '临时映射：无候选属性' }
    }
}
try {
    [IO.File]::WriteAllText($tmpMapPath, ($tmpMap | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    $custom = Get-ActiveManifest -Brand 'HPE' -MapPath $tmpMapPath
    Assert-Equal $custom.Mode 'Semantic' -Msg '-MapPath 覆盖后仍为 Semantic'
    $customRows = @($custom.bios)
    $aesRow = @($customRows | Where-Object { [string]$_.field -eq 'TempAes' })
    Assert-Equal $aesRow.Count 1 -Msg '-MapPath 覆盖应生效（TempAes 行）'
    Assert-Equal ([string]$aesRow[0].key) 'aes'
    Assert-Equal ([string]$aesRow[0].mode) 'change' -Msg 'make-sure 需求应编译为 change（确保目标值，已满足时计划自动跳过）'
    $iommuRow = @($customRows | Where-Object { [string]$_.field -eq 'TempIommu' })
    Assert-Equal $iommuRow.Count 1 -Msg '-MapPath 覆盖应生效（TempIommu 行）'
    Assert-Equal ([string]$iommuRow[0].mode) 'change' -Msg 'change 需求应编译为 change'
    $usbRows = @($customRows | Where-Object { [string]$_.key -like 'usb3#*' })
    Assert-Equal $usbRows.Count 2 -Msg '多属性项应拆成 2 行'
    $usbKeys = @(Get-ItemKeys $usbRows)
    Assert-Equal (@($usbKeys | Where-Object { $_ -eq 'usb3#1' }).Count) 1 -Msg '多属性行 key 应为 usb3#1'
    Assert-Equal (@($usbKeys | Where-Object { $_ -eq 'usb3#2' }).Count) 1 -Msg '多属性行 key 应为 usb3#2'
    Assert-Equal (@($usbRows | Where-Object { [string]$_.field -eq 'TempUsbA' }).Count) 1 -Msg '多属性行应保留字段 TempUsbA'
    Assert-Equal (@($usbRows | Where-Object { [string]$_.field -eq 'TempUsbB' }).Count) 1 -Msg '多属性行应保留字段 TempUsbB'
    # 映射未声明的语义项 → unsupported（不静默丢项）
    Assert-Equal (@($custom.unsupported | Where-Object { [string]$_.key -ieq 'sr_iov' }).Count) 1 -Msg '映射未声明的项应进入 unsupported'
} finally {
    Remove-Item -LiteralPath $tmpMapPath -Force -ErrorAction SilentlyContinue
}

# ---- 7. 各品牌 map 文件存在、可解析、覆盖 requirements 全键 ----
$expectedMaps = @('h3c', 'dell', 'hpe', 'huawei', 'lenovo', 'inspur', 'xorcore')
foreach ($name in $expectedMaps) {
    $p = Join-Path $profilesDir ($name + '.map.json')
    Assert-Equal (Test-Path -LiteralPath $p -PathType Leaf) $true -Msg ('缺少品牌映射：' + $p)
    $map = Read-JsonFile $p
    Assert-Equal ($null -ne $map) $true -Msg ('品牌映射解析失败：' + $p)
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$map.brand)) $false -Msg ('品牌映射缺少 brand：' + $p)
    Assert-Equal ($null -ne $map.items) $true -Msg ('品牌映射缺少 items：' + $p)
    $mapKeys = @()
    foreach ($prop in $map.items.PSObject.Properties) { $mapKeys += $prop.Name }
    foreach ($k in $reqKeys) {
        Assert-Equal (@($mapKeys | Where-Object { $_ -ieq $k }).Count) 1 -Msg ('品牌映射 ' + $name + '.map.json 未覆盖语义键：' + $k)
    }
}

# ---- 8. 其他非 H3C 品牌（Lenovo）也可编译（确保非 H3C 通用路径可用） ----
$lenovo = Get-ActiveManifest -Brand 'Lenovo'
Assert-Equal $lenovo.Mode 'Semantic' -Msg 'Lenovo 应走 Semantic'
$lenovoNet = @($lenovo.bmc_network)
Assert-Equal ([string]$lenovoNet[0].key) 'bmc_ip_source'
Assert-Equal (@($lenovo.bios).Count -gt 0) $true -Msg 'Lenovo 至少有一个已确认映射（Processors_CStates）'

# ---- 9. 中科可控属性目录（Task 3）：143 项全量、字段唯一、分组与只读标记 ----
$catPath = Join-Path $profilesDir 'xorcore.catalog.json'
Assert-Equal (Test-Path -LiteralPath $catPath -PathType Leaf) $true -Msg ('缺少属性目录：' + $catPath)
$cat = Read-JsonFile $catPath
Assert-Equal ($null -ne $cat) $true -Msg '属性目录解析失败'
Assert-Equal (@($cat.items | Where-Object { [string]$_.field -eq 'IOMMU' }).Count) 1 -Msg '目录中 IOMMU 应唯一（重名属性按 field 去重）'
$catGroups = @($cat.groups | ForEach-Object { [string]$_.key })
Assert-Equal ($catGroups -contains 'perf') $true -Msg '目录缺少 perf 分组'
$catFields = @($cat.items | ForEach-Object { [string]$_.field } | Sort-Object -Unique)
Assert-Equal $catFields.Count 143 -Msg '目录应覆盖 143 个唯一属性'
Assert-Equal (@($cat.items | Where-Object { $_.readonly -eq $true }).Count -gt 0) $true -Msg '目录应标出只读项'

# ---- 10. 属性目录路径解析（Task 4）：按品牌名大小写不敏感定位，无目录返回 $null ----
$catPathResolved = Get-BiosCatalogPath -Brand 'XorcoreBMC'
Assert-Equal ($null -ne $catPathResolved) $true -Msg 'XorcoreBMC 应解析到属性目录'
Assert-Equal ([string]$catPathResolved) ([string]$catPath) -Msg '属性目录路径应指向 xorcore.catalog.json'
Assert-Equal ([string](Get-BiosCatalogPath -Brand 'xorcore')) ([string]$catPath) -Msg '属性目录解析应大小写不敏感'
Assert-Equal ($null -eq (Get-BiosCatalogPath -Brand 'HPE')) $true -Msg '无属性目录的品牌应返回 $null'

# ---- 11. Read-BiosTargetTable（JSON）：默认目标表 21 行 / 全部 apply=true / 字段与目录一致 ----
$defaultTargetsPath = Join-Path $profilesDir 'xorcore.targets.default.json'
Assert-Equal (Test-Path -LiteralPath $defaultTargetsPath -PathType Leaf) $true -Msg ('缺少默认目标表：' + $defaultTargetsPath)
$tDefault = Read-BiosTargetTable -Path $defaultTargetsPath
$tDefaultItems = @($tDefault.items)
Assert-Equal $tDefaultItems.Count 21 -Msg '默认目标表应为 21 行'
Assert-Equal (@($tDefaultItems | Where-Object { $_.apply -ne $true }).Count) 0 -Msg '默认目标表应全部 apply=true'
$catFieldSet = @{}
foreach ($ci in @($cat.items)) { $catFieldSet[([string]$ci.field).ToLowerInvariant()] = $true }
Assert-Equal (@($tDefaultItems | Where-Object { -not $catFieldSet.ContainsKey(([string]$_.field).ToLowerInvariant()) }).Count) 0 -Msg '默认目标表字段必须都在目录内'
Assert-Equal ([string]$tDefaultItems[0].field) 'BootType' -Msg '目标表应保持文件中的顺序'

# JSON 缺省 apply → true
$tmpJson = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    [IO.File]::WriteAllText($tmpJson, (@{ items = @(@{ field = 'SMTControl'; target = 'Disabled' }) } | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $tNoApply = Read-BiosTargetTable -Path $tmpJson
    Assert-Equal (@($tNoApply.items)[0].apply) $true -Msg 'JSON 缺省 apply 应视为 true'
    Assert-Equal ([string](@($tNoApply.items)[0].group)) '' -Msg 'JSON 缺省 group 应为空串'
} finally {
    Remove-Item -LiteralPath $tmpJson -Force -ErrorAction SilentlyContinue
}

# ---- 12. Read-BiosTargetTable（CSV）：BOM/中文/引号内逗号/空行/apply 兼容/字段名大小写 ----
$tmpCsv = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.csv')
try {
    $csvText = "field,target,apply,group,note`r`nIOMMU,Enabled,True,pcie,`"虚拟化,直通前提`"`r`n`r`nMemoryInterleaving,Die,1,mem,`r`n"
    [IO.File]::WriteAllText($tmpCsv, $csvText, (New-Object System.Text.UTF8Encoding($true)))
    $tCsv = Read-BiosTargetTable -Path $tmpCsv
    Assert-Equal @($tCsv.items).Count 2 -Msg 'CSV 空行不应产生行'
    Assert-Equal ([string]$tCsv.items[0].field) 'IOMMU'
    Assert-Equal $tCsv.items[0].apply $true -Msg 'CSV apply=True 应兼容'
    Assert-Equal ([string]$tCsv.items[0].note) '虚拟化,直通前提' -Msg 'CSV 应处理 BOM/中文/引号内逗号'
    Assert-Equal ([string]$tCsv.items[1].note) '' -Msg 'CSV 空 note 应为空串'
    Assert-Equal $tCsv.items[1].apply $true -Msg 'CSV apply=1 应兼容'
    # 小写字段名（iommu）应大小写不敏感命中目录字段 IOMMU
    $tmpCsvLower = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.csv')
    try {
        [IO.File]::WriteAllText($tmpCsvLower, "field,target,apply`r`niommu,Enabled,true`r`n", (New-Object System.Text.UTF8Encoding($true)))
        $mCsv = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpCsvLower
        $iommuCsv = @($mCsv.bios | Where-Object { [string]$_.field -eq 'IOMMU' })
        Assert-Equal $iommuCsv.Count 1 -Msg '小写字段名不应产生额外行'
        Assert-Equal ([string]$iommuCsv[0].target) 'Enabled' -Msg '目标表字段应按大小写不敏感匹配目录'
        Assert-Equal $iommuCsv[0].configured $true
    } finally {
        Remove-Item -LiteralPath $tmpCsvLower -Force -ErrorAction SilentlyContinue
    }
} finally {
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
}

# ---- 13. Get-ActiveManifest -Brand XorcoreBMC -TargetPath：目录 + 目标表 → 143 行 ----
$mX = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $defaultTargetsPath
Assert-Equal $mX.Mode 'Semantic' -Msg 'Xorcore 应走 Semantic'
$mXRows = @($mX.bios)
Assert-Equal $mXRows.Count 143 -Msg '目录 143 项应全量编译成行'
Assert-Equal @($mX.unsupported).Count 0 -Msg '默认目标表不应产生 unsupported'
Assert-Equal @($mX.groups).Count 8 -Msg '目录 groups 应挂到 manifest'
foreach ($p in @('key', 'label', 'field', 'target', 'mode', 'status', 'group', 'risk', 'type', 'values', 'bounds', 'readonly', 'curated', 'priority', 'configured', 'note')) {
    Assert-Equal ($null -ne $mXRows[0].PSObject.Properties[$p]) $true -Msg ('合并行应含字段：' + $p)
}
$iommuRow = @($mXRows | Where-Object { [string]$_.field -eq 'IOMMU' })
Assert-Equal $iommuRow.Count 1 -Msg '合并行 field 应唯一'
Assert-Equal ([string]$iommuRow[0].key) 'iommu' -Msg '目录行应保留字段派生 key（R1）'
Assert-Equal ([string]$iommuRow[0].status) 'mapped' -Msg '目录行默认 status=mapped（R2）'
Assert-Equal ([string]$iommuRow[0].mode) 'change' -Msg 'apply=true 的点名行应为 mode=change'
Assert-Equal ([string]$iommuRow[0].target) 'Enabled'
Assert-Equal $iommuRow[0].configured $true
Assert-Equal (@($mXRows | Where-Object { $_.configured -eq $true }).Count) 21 -Msg '默认目标表应点名 21 项'
$unconfiguredRows = @($mXRows | Where-Object { $_.configured -ne $true })
Assert-Equal $unconfiguredRows.Count 122 -Msg '未点名项应保留为 122 行'
foreach ($r in $unconfiguredRows) {
    Assert-Equal ([string]$r.mode) 'confirm' -Msg ('未点名行应为 mode=confirm：' + $r.key)
    Assert-Equal ([string]$r.target) '' -Msg ('未点名行 target 应为空：' + $r.key)
}
$ctdpRow = @($mXRows | Where-Object { [string]$_.field -eq 'cTDP' })[0]
Assert-Equal $ctdpRow.readonly $true -Msg 'cTDP 应标记 readonly'
Assert-Equal ([string]$ctdpRow.bounds.lowerBound) '0' -Msg 'bounds 应带 lowerBound'
Assert-Equal ([string]$ctdpRow.bounds.upperBound) '4294967295' -Msg 'bounds 应带 upperBound'
# 缺省 -TargetPath → 自动使用 <brand>.targets.default.json
$mXDefault = Get-ActiveManifest -Brand 'XorcoreBMC'
Assert-Equal @($mXDefault.bios).Count 143 -Msg '缺省目标表应自动加载 xorcore.targets.default.json'
Assert-Equal (@($mXDefault.bios | Where-Object { $_.configured -eq $true }).Count) 21

# ---- 14. 未知字段进 unsupported（status=unknown-field），不产生 bios 行 ----
$tmpUnknown = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $unknownDoc = @{ items = @(@{ field = 'IOMMU'; target = 'Enabled'; apply = $true }, @{ field = 'NotARealAttr'; target = '1'; apply = $true }) }
    [IO.File]::WriteAllText($tmpUnknown, ($unknownDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $mU = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpUnknown
    Assert-Equal @($mU.bios).Count 143 -Msg '未知字段不应影响目录行数'
    $unknownRows = @($mU.unsupported | Where-Object { [string]$_.status -eq 'unknown-field' })
    Assert-Equal $unknownRows.Count 1 -Msg '未知字段应进入 unsupported（status=unknown-field）'
    Assert-Equal ([string]$unknownRows[0].key) 'NotARealAttr'
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$unknownRows[0].reason)) $false -Msg 'unknown-field 项应有 reason'
    Assert-Equal (@($mU.bios | Where-Object { [string]$_.field -ieq 'NotARealAttr' }).Count) 0 -Msg '未知字段不应产生 bios 行'
} finally {
    Remove-Item -LiteralPath $tmpUnknown -Force -ErrorAction SilentlyContinue
}

# ---- 15. 同字段冲突（整批拒绝）/ 只写一行不报错 / 同目标合并 / 档位覆盖冲突 ----
$tmpOne = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    [IO.File]::WriteAllText($tmpOne, '{ "items": [ { "field": "MemoryInterleaving", "target": "Die", "apply": true } ] }', (New-Object System.Text.UTF8Encoding($false)))
    $mOne = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpOne
    Assert-Equal @($mOne.bios).Count 143 -Msg '目标表只写一行时不应报错'
    $miRow = @($mOne.bios | Where-Object { [string]$_.field -eq 'MemoryInterleaving' })[0]
    Assert-Equal ([string]$miRow.target) 'Die'
    Assert-Equal (@($mOne.bios | Where-Object { $_.configured -eq $true }).Count) 1 -Msg '只点名一行时应只配置 1 行'
} finally {
    Remove-Item -LiteralPath $tmpOne -Force -ErrorAction SilentlyContinue
}

$tmpDup = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $dupDoc = @{ items = @(@{ field = 'MemoryInterleaving'; target = 'Socket'; apply = $true }, @{ field = 'MemoryInterleaving'; target = 'Die'; apply = $true }) }
    [IO.File]::WriteAllText($tmpDup, ($dupDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $dupThrew = $false
    $dupMsg = ''
    try { Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpDup | Out-Null } catch { $dupThrew = $true; $dupMsg = $_.Exception.Message }
    Assert-Equal $dupThrew $true -Msg '同字段不同目标应整批拒绝'
    Assert-Equal ($dupMsg -like '*MemoryInterleaving*') $true -Msg '冲突错误信息应含字段名'
} finally {
    Remove-Item -LiteralPath $tmpDup -Force -ErrorAction SilentlyContinue
}

$tmpSame = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $sameDoc = @{ items = @(@{ field = 'MemoryInterleaving'; target = 'Socket'; apply = $true }, @{ field = 'memoryinterleaving'; target = 'Socket'; apply = $true }) }
    [IO.File]::WriteAllText($tmpSame, ($sameDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $mSame = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpSame
    Assert-Equal @($mSame.bios).Count 143 -Msg '同字段同目标应合并为一行'
    Assert-Equal (@($mSame.bios | Where-Object { $_.configured -eq $true }).Count) 1 -Msg '同字段同目标合并后只配置 1 行'
} finally {
    Remove-Item -LiteralPath $tmpSame -Force -ErrorAction SilentlyContinue
}

# 档位覆盖冲突：ApplicationProfileConfiguration 非 Manual Mode 时不得同批点名 perf 且 curated 的单项
$tmpProfile = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $profileDoc = @{ items = @(@{ field = 'ApplicationProfileConfiguration'; target = 'High Performance Mode'; apply = $true }, @{ field = 'SMTControl'; target = 'Enabled'; apply = $true }) }
    [IO.File]::WriteAllText($tmpProfile, ($profileDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $profileThrew = $false
    $profileMsg = ''
    try { Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpProfile | Out-Null } catch { $profileThrew = $true; $profileMsg = $_.Exception.Message }
    Assert-Equal $profileThrew $true -Msg '档位与 perf 单项同批写入应整批拒绝'
    Assert-Equal ($profileMsg -like '*ApplicationProfileConfiguration*') $true -Msg '档位冲突错误信息应含 ApplicationProfileConfiguration'

    # Manual Mode 不构成档位覆盖 → 允许同批
    $manualDoc = @{ items = @(@{ field = 'ApplicationProfileConfiguration'; target = 'Manual Mode'; apply = $true }, @{ field = 'SMTControl'; target = 'Enabled'; apply = $true }) }
    [IO.File]::WriteAllText($tmpProfile, ($manualDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $mManual = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpProfile
    Assert-Equal (@($mManual.bios | Where-Object { $_.configured -eq $true }).Count) 2 -Msg 'Manual Mode 与 perf 单项可同批写入'
} finally {
    Remove-Item -LiteralPath $tmpProfile -Force -ErrorAction SilentlyContinue
}

# ---- 16. H3C 零差异（R4）：不挂 groups、行内容原样、传 -TargetPath 也忽略 ----
Assert-Equal ($null -ne $h3c.PSObject.Properties['groups']) $false -Msg 'H3C 不应挂 catalog groups'
Assert-Equal ($h3c.bios | ConvertTo-Json -Depth 6 -Compress) ($manifest.bios | ConvertTo-Json -Depth 6 -Compress) -Msg 'H3C bios 行应与清单逐字段一致'
$h3cIgnoredTarget = Get-ActiveManifest -Brand 'H3C' -ManifestPath $manifestPath -TargetPath 'Z:\nope-targets.json'
Assert-Equal $h3cIgnoredTarget.Mode 'Legacy' -Msg 'H3C 传 -TargetPath 应忽略并保持 Legacy'
Assert-Equal @($h3cIgnoredTarget.bios).Count $h3cRowCount -Msg 'H3C 传 -TargetPath 不应改变行数'
Assert-Equal ($null -ne $h3cIgnoredTarget.PSObject.Properties['groups']) $false -Msg 'H3C 传 -TargetPath 不应挂 groups'

# ---- 17. 修复轮 1：apply=false/0 的点名行不得 mode=change ----
$tmpOff = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    foreach ($applyRaw in @('false', 'False', '0')) {
        $offDoc = @{ items = @(@{ field = 'IOMMU'; target = 'Enabled'; apply = $applyRaw }) }
        [IO.File]::WriteAllText($tmpOff, ($offDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
        $mOff = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpOff
        $offRow = @($mOff.bios | Where-Object { [string]$_.field -eq 'IOMMU' })
        Assert-Equal $offRow.Count 1 -Msg ('apply=' + $applyRaw + ' 不应改变目录行数')
        Assert-Equal ([string]$offRow[0].mode) 'confirm' -Msg ('apply=' + $applyRaw + ' 的点名行不得 mode=change')
        Assert-Equal $offRow[0].configured $true -Msg ('apply=' + $applyRaw + ' 仍应记为已点名')
    }
} finally {
    Remove-Item -LiteralPath $tmpOff -Force -ErrorAction SilentlyContinue
}

# ---- 18. 修复轮 1：点名但没给 target 的行不得 mode=change ----
$tmpNoTarget = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $noTargetDoc = @{ items = @(@{ field = 'IOMMU'; apply = $true }) }
    [IO.File]::WriteAllText($tmpNoTarget, ($noTargetDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $mNoTarget = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpNoTarget
    $noTargetRow = @($mNoTarget.bios | Where-Object { [string]$_.field -eq 'IOMMU' })
    Assert-Equal $noTargetRow.Count 1 -Msg '空 target 不应改变目录行数'
    Assert-Equal ([string]$noTargetRow[0].target) '' -Msg '未给 target 的行 target 应为空'
    Assert-Equal ([string]$noTargetRow[0].mode) 'confirm' -Msg '未给 target 的点名行不得 mode=change'
} finally {
    Remove-Item -LiteralPath $tmpNoTarget -Force -ErrorAction SilentlyContinue
}

# ---- 19. 修复轮 1：相似字段名不误配（IOMMUenable ≠ IOMMU）----
$tmpSimilar = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $similarDoc = @{ items = @(@{ field = 'IOMMUenable'; target = 'Enabled'; apply = $true }) }
    [IO.File]::WriteAllText($tmpSimilar, ($similarDoc | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $mSimilar = Get-ActiveManifest -Brand 'XorcoreBMC' -TargetPath $tmpSimilar
    $simUnknown = @($mSimilar.unsupported | Where-Object { [string]$_.status -eq 'unknown-field' })
    Assert-Equal $simUnknown.Count 1 -Msg '相似字段名应作为未知字段（一种）'
    Assert-Equal ([string]$simUnknown[0].key) 'IOMMUenable' -Msg '未知字段应为 IOMMUenable'
    $simIommu = @($mSimilar.bios | Where-Object { [string]$_.field -eq 'IOMMU' })[0]
    Assert-Equal $simIommu.configured $false -Msg '相似字段名不应把目录 IOMMU 标为已配置'
    Assert-Equal ([string]$simIommu.mode) 'confirm' -Msg '相似字段名不应把目录 IOMMU 置为 mode=change'
} finally {
    Remove-Item -LiteralPath $tmpSimilar -Force -ErrorAction SilentlyContinue
}

# ---- 20. 修复轮 1：默认目标表导成 CSV（BOM + 大小写混合 + 空行）后仍 21 行全 apply=true/mode=change ----
$tmpCsvDefault = Join-Path $env:TEMP ('bios-targets-' + [guid]::NewGuid().ToString('N') + '.csv')
try {
    $csvLines = @('field,target,apply')
    $i = 0
    foreach ($ti in $tDefaultItems) {
        $i++
        $applyText = if ($i % 3 -eq 1) { 'TRUE' } elseif ($i % 3 -eq 2) { 'True' } else { 'true' }
        $csvLines += ('{0},{1},{2}' -f [string]$ti.field, [string]$ti.target, $applyText)
    }
    $csvDefaultText = ($csvLines -join "`r`n") + "`r`n`r`n"
    [IO.File]::WriteAllText($tmpCsvDefault, $csvDefaultText, (New-Object System.Text.UTF8Encoding($true)))
    $tCsvDefault = Read-BiosTargetTable -Path $tmpCsvDefault
    $tCsvDefaultItems = @($tCsvDefault.items)
    Assert-Equal $tCsvDefaultItems.Count 21 -Msg '快照 CSV 应解析出 21 行（空行被忽略）'
    Assert-Equal (@($tCsvDefaultItems | Where-Object { $_.apply -ne $true }).Count) 0 -Msg '快照 CSV 的 apply 应全为真（大小写兼容）'
    $mCsvDefault = Merge-BiosCatalogWithTargets -Catalog $cat -Targets $tCsvDefault
    $mCsvDefaultRows = @($mCsvDefault)
    Assert-Equal $mCsvDefaultRows.Count 143 -Msg '快照 CSV 合并后应仍是 143 行'
    Assert-Equal (@($mCsvDefaultRows | Where-Object { [string]$_.mode -eq 'change' }).Count) 21 -Msg '快照 CSV 合并后应有 21 行 mode=change'
} finally {
    Remove-Item -LiteralPath $tmpCsvDefault -Force -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-bios-profiles.ps1 全部通过'
