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

Write-Output 'PASS: test-bios-profiles.ps1 全部通过'
