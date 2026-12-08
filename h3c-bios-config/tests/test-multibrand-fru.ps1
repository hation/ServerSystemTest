# tests/test-multibrand-fru.ps1
# Task 7 测试：多品牌 Redfish 标准/OEM FRU 映射与资产标签写入。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-multibrand-fru.ps1
#
# 覆盖（每个品牌 HPE/Dell/Huawei/Lenovo/Inspur）：
#   1. Show：product_serial_number / asset_tag / product_name 映射正确，mode=RedfishStandard|RedfishOem，
#      writable=@('asset_tag')；
#   2. Set asset_tag 成功并回读；HPE/Dell（Mock 返回 ETag）带 If-Match，其余品牌不带；
#   3. Set product_serial_number 在标准模式被拒绝（exit 1），且 Mock 日志无该 PATCH；
#   4. 缺失字段显示 N/A 且不报错。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')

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

# 品牌 → Mock 期望值（与 Mock-Redfish-Server.ps1 的 Get-MockBrandConfig 保持一致）
$brands = @(
    @{ Name = 'HPE'; Serial = 'HPE-SYS-SN'; Model = 'ProLiant DL380 Gen10'; Manufacturer = 'HPE'; PartNumber = 'HPE-SYS-PN'; SKU = 'HPE-SKU-001'; ChassisSerial = 'HPE-CHASSIS-SN'; ChassisManufacturer = 'HPE'; ExpectEtag = $true },
    @{ Name = 'Dell'; Serial = 'DELL-SYS-SN'; Model = 'PowerEdge R750'; Manufacturer = 'Dell Inc.'; PartNumber = 'DELL-SYS-PN'; SKU = 'DELL-SKU-001'; ChassisSerial = 'DELL-CHASSIS-SN'; ChassisManufacturer = 'Dell Inc.'; ExpectEtag = $true },
    @{ Name = 'Huawei'; Serial = 'HUAWEI-SYS-SN'; Model = 'FusionServer 2288H V5'; Manufacturer = 'Huawei'; PartNumber = 'HUAWEI-SYS-PN'; SKU = 'HUAWEI-SKU-001'; ChassisSerial = 'HUAWEI-CHASSIS-SN'; ChassisManufacturer = 'Huawei'; ExpectEtag = $false },
    @{ Name = 'Lenovo'; Serial = 'LENOVO-SYS-SN'; Model = 'ThinkSystem SR650'; Manufacturer = 'Lenovo'; PartNumber = 'LENOVO-SYS-PN'; SKU = 'LENOVO-SKU-001'; ChassisSerial = 'LENOVO-CHASSIS-SN'; ChassisManufacturer = 'Lenovo'; ExpectEtag = $false },
    @{ Name = 'Inspur'; Serial = 'INSPUR-SYS-SN'; Model = 'NF5280M6'; Manufacturer = 'Inspur'; PartNumber = 'INSPUR-SYS-PN'; SKU = 'INSPUR-SKU-001'; ChassisSerial = 'INSPUR-CHASSIS-SN'; ChassisManufacturer = 'Inspur'; ExpectEtag = $false }
)

foreach ($b in $brands) {
    $brand = $b.Name
    Start-Mock -AuthMode Basic -Brand $brand
    $outShow = Join-Path $env:TEMP ('fru-mb-show-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    $outSet = Join-Path $env:TEMP ('fru-mb-set-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    $outShow2 = Join-Path $env:TEMP ('fru-mb-show2-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    $outReject = Join-Path $env:TEMP ('fru-mb-rej-' + $brand + '-' + [guid]::NewGuid().ToString('N'))
    try {
        # 1. Show：标准字段映射 + mode/writable
        $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-OutDir', $outShow)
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
                                '-Set', ('asset_tag=' + $newTag), '-Force', '-Yes', '-OutDir', $outSet)
        Assert-Equal $rs.ExitCode 0 -Msg "[$brand] Set asset_tag 子进程退出码（输出：$($rs.Output)）"
        $setResult = Read-Result -OutDir $outSet
        Assert-Equal $setResult.success $true -Msg "[$brand] Set result.success"
        Assert-Equal $setResult.verify 'passed' -Msg "[$brand] Set result.verify"
        Assert-Equal (@($setResult.written)[0].key) 'asset_tag' -Msg "[$brand] Set written[0].key"
        Assert-Equal ([string](@($setResult.written)[0].new)) $newTag -Msg "[$brand] Set written[0].new"

        $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-OutDir', $outShow2)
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
                                 '-Set', 'product_serial_number=HACK-SN', '-Force', '-Yes', '-OutDir', $outReject)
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
