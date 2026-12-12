# tests/test-multibrand-fru.ps1
# Task 7 测试：多品牌 Redfish 标准/OEM FRU 映射与资产标签写入。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-fru.ps1
#
# 覆盖（每个品牌 HPE/Dell/Huawei/Lenovo/Inspur）：
#   1. Show：product_serial_number / asset_tag / product_name 映射正确，mode=RedfishStandard|RedfishOem，
#      writable=@('asset_tag')；
#   2. Set asset_tag 成功并回读；HPE/Dell（Mock 返回 ETag）带 If-Match，其余品牌不带；
#   3. Set product_serial_number 在标准模式被拒绝（exit 1），且 Mock 日志无该 PATCH；
#   4. 缺失字段显示 N/A 且不报错；
#   5. 6 个品牌映射文件逐个加载断言，并用临时映射副本证明 Get-StandardFru 真读文件。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$script:rootDir = Split-Path -Parent $script:testRoot
$script:fruScript = Join-Path $script:rootDir 'scripts\H3C-FRU.ps1'

# 以子进程运行入口脚本，返回 {ExitCode, Output}
function Invoke-FruScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:fruScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function Read-Result {
    param([string]$OutDir)
    $path = Join-Path $OutDir 'result.json'
    if (-not (Test-Path -LiteralPath $path)) { throw "缺少 result.json：$path" }
    return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-ResultFieldValue {
    param($Result, [string]$Key)
    $item = @($Result.fields | Where-Object { $_.key -eq $Key }) | Select-Object -First 1
    if ($null -eq $item) { return $null }
    return [string]$item.value
}

function Get-LogText {
    if ($script:MockLogFile -and (Test-Path -LiteralPath $script:MockLogFile)) {
        return ([IO.File]::ReadAllText($script:MockLogFile))
    }
    return ''
}

function Get-ResponseEtag {
    param([string]$Headers)
    if ([string]::IsNullOrWhiteSpace($Headers)) { return $null }
    foreach ($line in ($Headers -split "\r?\n")) {
        if ($line -match '(?i)^ETag:\s*(.+)$') { return $Matches[1].Trim() }
    }
    return $null
}

# 品牌 → Mock 期望值（与 Mock-Redfish-Server.ps1 的 Get-MockBrandConfig 保持一致）
$brands = @(
    @{ Name = 'HPE'; Serial = 'HPE-SYS-SN'; Model = 'ProLiant DL380 Gen10'; Manufacturer = 'HPE'; PartNumber = 'HPE-SYS-PN'; SKU = 'HPE-SKU-001'; ChassisSerial = 'HPE-CHASSIS-SN'; ChassisManufacturer = 'HPE'; ExpectEtag = $true },
    @{ Name = 'Dell'; Serial = 'DELL-SYS-SN'; Model = 'PowerEdge R750'; Manufacturer = 'Dell Inc.'; PartNumber = 'DELL-SYS-PN'; SKU = 'DELL-SKU-001'; ChassisSerial = 'DELL-CHASSIS-SN'; ChassisManufacturer = 'Dell Inc.'; ExpectEtag = $true },
    @{ Name = 'Huawei'; Serial = 'HUAWEI-SYS-SN'; Model = 'FusionServer 2288H V5'; Manufacturer = 'Huawei'; PartNumber = 'HUAWEI-SYS-PN'; SKU = 'HUAWEI-SKU-001'; ChassisSerial = 'HUAWEI-CHASSIS-SN'; ChassisManufacturer = 'Huawei'; ExpectEtag = $false },
    @{ Name = 'Lenovo'; Serial = 'LENOVO-SYS-SN'; Model = 'ThinkSystem SR650'; Manufacturer = 'Lenovo'; PartNumber = 'LENOVO-SYS-PN'; SKU = 'LENOVO-SKU-001'; ChassisSerial = 'LENOVO-CHASSIS-SN'; ChassisManufacturer = 'Lenovo'; ExpectEtag = $false },
    @{ Name = 'Inspur'; Serial = 'INSPUR-SYS-SN'; Model = 'NF5280M6'; Manufacturer = 'Inspur'; PartNumber = 'INSPUR-SYS-PN'; SKU = 'INSPUR-SKU-001'; ChassisSerial = 'INSPUR-CHASSIS-SN'; ChassisManufacturer = 'Inspur'; ExpectEtag = $false }
)

# ---- 映射文件加载断言：6 个品牌逐个证明 scripts/bios-profiles/*.fru.json 被真正加载 ----
$expectedReadKeys = @(
    'product_manufacturer', 'product_name', 'product_part_number', 'product_serial_number',
    'product_version', 'asset_tag', 'chassis_part_number', 'chassis_serial_number',
    'board_manufacturer', 'board_product_name', 'board_serial_number', 'board_part_number',
    'configuration_model'
)
$mapCases = @(
    @{ Brand = 'HPE'; ExpectedBrand = 'HPE' },
    @{ Brand = 'Dell'; ExpectedBrand = 'Dell' },
    @{ Brand = 'Huawei'; ExpectedBrand = 'Huawei' },
    @{ Brand = 'Lenovo'; ExpectedBrand = 'Lenovo' },
    @{ Brand = 'Inspur'; ExpectedBrand = 'Inspur' },
    @{ Brand = 'XorcoreBMC'; ExpectedBrand = 'XorcoreBMC' }
)
foreach ($mc in $mapCases) {
    $profile = Get-RfBrandProfile -Brand $mc.Brand
    $map = Get-FruMapDoc -Profile $profile
    Assert-Equal ($null -ne $map) $true -Msg "[$($mc.Brand)] fru 映射文件应可加载（Get-FruMapDoc 返回非空）"
    Assert-Equal ([string]$map.brand) $mc.ExpectedBrand -Msg "[$($mc.Brand)] 映射文件 brand 字段"
    Assert-Equal ([string]$map.mode) 'standard' -Msg "[$($mc.Brand)] 映射文件 mode 应为 standard"
    $readKeys = @($map.read.PSObject.Properties.Name)
    Assert-Equal ((@($readKeys | Sort-Object) -join ',')) ((@($expectedReadKeys | Sort-Object) -join ',')) -Msg "[$($mc.Brand)] read 映射应含全部 13 个友好键（实际：$($readKeys -join ',')）"
    Assert-Equal ([string]$map.write.asset_tag.path) '{system}' -Msg "[$($mc.Brand)] write.asset_tag.path"
    Assert-Equal ([string]$map.write.asset_tag.body.AssetTag) '{value}' -Msg "[$($mc.Brand)] write.asset_tag.body.AssetTag"
}

# ---- 证明 Get-StandardFru 消费文件映射而非内置默认值 ----
# 临时复制一份 bios-profiles，仅把 Dell 的 product_name 改为读 {system}.SKU：
# 若 Get-StandardFru 真读文件，product_name 应变为 Dell 的 SKU；恢复真实目录后应回到 Model。
Start-Mock -AuthMode Basic -Brand Dell
$tmpMapRoot = Join-Path $env:TEMP ('fru-map-probe-' + [guid]::NewGuid().ToString('N'))
$origBrandLibDir = $script:RfBrandLibDir
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $probeMode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $probeMode 'RedfishStandard' -Msg "映射消费验证：Dell 会话应为 RedfishStandard（实际：$probeMode）"
    $dellProfile = Get-RfBrandProfile -Brand 'Dell'

    $tmpProfiles = Join-Path $tmpMapRoot 'bios-profiles'
    New-Item -Force -ItemType Directory -Path $tmpProfiles | Out-Null
    Copy-Item -Path (Join-Path $script:rootDir 'scripts\bios-profiles\*.fru.json') -Destination $tmpProfiles -Force
    $dellMapPath = Join-Path $tmpProfiles 'dell.fru.json'
    $mapObj = Get-Content -LiteralPath $dellMapPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $mapObj.read.product_name = @('{system}.SKU')
    [IO.File]::WriteAllText($dellMapPath, ($mapObj | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))

    $mutatedFru = $null
    try {
        $script:RfBrandLibDir = $tmpMapRoot
        $mutatedFru = Get-StandardFru -Profile $dellProfile
    } finally {
        $script:RfBrandLibDir = $origBrandLibDir
    }
    Assert-Equal ([string]$mutatedFru['product']['product_name']) 'DELL-SKU-001' -Msg '临时映射中的 product_name 应读 {system}.SKU（证明 Get-StandardFru 读文件而非默认值）'
    $realFru = Get-StandardFru -Profile $dellProfile
    Assert-Equal ([string]$realFru['product']['product_name']) 'PowerEdge R750' -Msg '恢复真实映射后 product_name 应回到 {system}.Model'

    # Minor 2：Mock 有 ETag 时校验 If-Match；库发出的 If-Match 必须等于 GET 到的 ETag
    $sysPath = [string]$script:RfRes.System
    $getResp = Invoke-CurlRaw -Method 'GET' -Path $sysPath
    Assert-Equal $getResp.Status 200 -Msg 'ETag 验证：GET System 应 200'
    $currentEtag = Get-ResponseEtag -Headers $getResp.Headers
    Assert-Equal ([bool]([string]::IsNullOrWhiteSpace($currentEtag))) $false -Msg 'ETag 验证：Dell GET System 应返回 ETag'
    $stdFru = Get-FruInfo -DeviceId 0
    $null = Set-FruInfo -Fru $stdFru -Changes @{ asset_tag = 'ETAG-CHECK-001' }
    $state = Get-Content -LiteralPath $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([string]$state.last_if_match) $currentEtag -Msg "ETag 验证：PATCH 的 If-Match 应等于 GET 到的 ETag（实际：$($state.last_if_match)）"
    $badPatch = Invoke-CurlRaw -Method 'PATCH' -Path $sysPath -Json '{"AssetTag":"BAD"}' -Headers @('If-Match: W/"wrong"')
    Assert-Equal $badPatch.Status 412 -Msg 'ETag 验证：If-Match 不匹配时 Mock 应返回 412'
} finally {
    $script:RfBrandLibDir = $origBrandLibDir
    Stop-Mock
    Remove-Item -Recurse -Force $tmpMapRoot -ErrorAction SilentlyContinue
}

foreach ($b in $brands) {
    $brand = $b.Name
    Start-Mock -AuthMode Basic -Brand $brand
    $outShow = Join-Path $env:TEMP ('fru-mb-show-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    $outSet = Join-Path $env:TEMP ('fru-mb-set-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    $outShow2 = Join-Path $env:TEMP ('fru-mb-show2-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    $outReject = Join-Path $env:TEMP ('fru-mb-rej-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    try {
        # 1. Show：标准字段映射 + mode/writable
        $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-NoIpmi', '-OutDir', $outShow)
        Assert-Equal $r.ExitCode 0 -Msg "[$brand] Show 子进程退出码（输出：$($r.Output)）"
        $result = Read-Result -OutDir $outShow
        Assert-Equal $result.success $true -Msg "[$brand] Show result.success"
        Assert-Equal ($result.mode -eq 'RedfishStandard' -or $result.mode -eq 'RedfishOem') $true -Msg "[$brand] Show result.mode 应为 RedfishStandard/RedfishOem（实际：$($result.mode)）"
        Assert-Equal $result.vendor $brand -Msg "[$brand] Show result.vendor"
        Assert-Equal (@($result.writable) -join ',') 'asset_tag' -Msg "[$brand] Show result.writable 应仅 asset_tag"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'product_serial_number') $b.Serial -Msg "[$brand] product_serial_number 映射"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'asset_tag') 'MOCK-ASSET-INIT' -Msg "[$brand] asset_tag 映射"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'product_name') $b.Model -Msg "[$brand] product_name 映射"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'product_manufacturer') $b.Manufacturer -Msg "[$brand] product_manufacturer 映射"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'product_part_number') $b.PartNumber -Msg "[$brand] product_part_number 映射"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'configuration_model') $b.SKU -Msg "[$brand] configuration_model 映射"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'chassis_serial_number') $b.ChassisSerial -Msg "[$brand] chassis_serial_number 映射"
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'board_manufacturer') $b.ChassisManufacturer -Msg "[$brand] board_manufacturer 映射"
        # 缺失字段（System 无 BiosVersion）显示 N/A，不报错
        Assert-Equal (Get-ResultFieldValue -Result $result -Key 'product_version') 'N/A' -Msg "[$brand] 缺失字段 product_version 应显示 N/A"

        # 2. Set asset_tag 成功并回读
        $newTag = 'ASSET-' + $brand + '-001'
        $rs = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                                '-Set', ('asset_tag=' + $newTag), '-Force', '-NoIpmi', '-Yes', '-OutDir', $outSet)
        Assert-Equal $rs.ExitCode 0 -Msg "[$brand] Set asset_tag 子进程退出码（输出：$($rs.Output)）"
        $setResult = Read-Result -OutDir $outSet
        Assert-Equal $setResult.success $true -Msg "[$brand] Set result.success"
        Assert-Equal $setResult.verify 'passed' -Msg "[$brand] Set result.verify"
        Assert-Equal (@($setResult.written)[0].key) 'asset_tag' -Msg "[$brand] Set written[0].key"
        Assert-Equal ([string](@($setResult.written)[0].new)) $newTag -Msg "[$brand] Set written[0].new"

        $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-NoIpmi', '-OutDir', $outShow2)
        Assert-Equal $r2.ExitCode 0 -Msg "[$brand] 回读 Show 子进程退出码（输出：$($r2.Output)）"
        $result2 = Read-Result -OutDir $outShow2
        Assert-Equal (Get-ResultFieldValue -Result $result2 -Key 'asset_tag') $newTag -Msg "[$brand] Set 后回读 asset_tag"

        # ETag 行为：Mock 返回 ETag 的品牌必须带 If-Match，未返回的必须不带
        $state = Get-Content -LiteralPath $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $ifMatch = ''
        if ($state.PSObject.Properties.Name -contains 'last_if_match' -and $null -ne $state.last_if_match) { $ifMatch = [string]$state.last_if_match }
        if ($b.ExpectEtag) {
            Assert-Equal ($ifMatch -match '^W/') $true -Msg "[$brand] 有 ETag 时应带 If-Match（实际：'$ifMatch'）"
        } else {
            Assert-Equal $ifMatch '' -Msg "[$brand] 无 ETag 时不应带 If-Match（实际：'$ifMatch'）"
        }

        # 3. Set product_serial_number 在标准模式被拒绝，且 Mock 日志无该 PATCH
        $logBefore = @((Get-LogText) -split "\r?\n").Count
        $rr = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                                 '-Set', 'product_serial_number=HACK-SN', '-Force', '-NoIpmi', '-Yes', '-OutDir', $outReject)
        Assert-Equal $rr.ExitCode 1 -Msg "[$brand] Set product_serial_number 应 exit 1（输出：$($rr.Output)）"
        Assert-Equal ($rr.Output -match '仅资产标签可写') $true -Msg "[$brand] 拒绝消息应含'仅资产标签可写'（输出：$($rr.Output)）"
        Assert-Equal ($rr.Output -match 'IPMI') $true -Msg "[$brand] 拒绝消息应提示启用 IPMI（输出：$($rr.Output)）"
        $rejectResult = Read-Result -OutDir $outReject
        Assert-Equal $rejectResult.success $false -Msg "[$brand] 拒绝时 result.success 应为 false"

        $logAfter = Get-LogText
        $newLines = @($logAfter -split "\r?\n" | Select-Object -Skip $logBefore)
        $patchLines = @($newLines | Where-Object { $_ -match '^PATCH /redfish/v1/Systems' })
        Assert-Equal $patchLines.Count 0 -Msg "[$brand] 标准模式拒绝后不得发出 System PATCH（实际：$($patchLines -join '; ')）"
    } finally {
        Stop-Mock
        Remove-Item -Recurse -Force $outShow, $outSet, $outShow2, $outReject -ErrorAction SilentlyContinue
    }
}

Write-Output 'PASS: test-multibrand-fru.ps1 全部通过'
