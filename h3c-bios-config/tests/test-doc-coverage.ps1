# tests/test-doc-coverage.ps1
# 文档覆盖检查：vendors/README.md 索引完整、多品牌能力矩阵结构完整且有出处。
# 只读检查 Markdown，不依赖 Mock/网络；失败以非零退出码结束。

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')

$productRoot = Split-Path -Parent $PSScriptRoot
$vendorsDir = Join-Path $productRoot 'docs\redfish-manual\vendors'
$readmePath = Join-Path $vendorsDir 'README.md'
$matrixPath = Join-Path $vendorsDir '多品牌能力矩阵.md'

# 索引必须包含的文字版相对路径（仓库根相对，正斜杠）
$expectedDocs = @(
    'docs/redfish-manual/6W104-Redfish参考手册-文字版.md',
    'docs/redfish-manual/vendors/huawei/华为iRM-Redfish接口说明02-文字版.md',
    'docs/redfish-manual/vendors/lenovo/Lenovo-SR650-XCC-REST-API-Guide-7th-文字版.md',
    'docs/redfish-manual/vendors/lenovo/Lenovo-XCC-REST-API-Guide-5th-留档.md',
    'docs/redfish-manual/vendors/inspur/浪潮-BMC规格书2017-文字版.md',
    'docs/redfish-manual/vendors/inspur/浪潮-Redfish接口-补充-文字版.md',
    'docs/redfish-manual/vendors/dell/Dell-Redfish-白皮书-2018-文字版.md',
    'docs/redfish-manual/vendors/dell/Dell-iDRAC9-Redfish-API-Guide-文字版.md',
    'docs/redfish-manual/vendors/hpe/iLO5-REST-API-文字版.md'
)

$expectedColumns = @(
    '品牌', '认证', '资源发现', 'BIOS读', '待生效资源', 'BIOS写', '注册表', 'Job',
    '账号', '密码策略', '管理口/DHCP', '重启', 'FRU读', 'AssetTag写', 'IPMI全字段', '已知限制'
)

$expectedBrands = @('H3C', 'XorcoreBMC', 'Dell', 'HPE', 'Huawei', 'Lenovo', 'Inspur', 'Unknown')

# ---- 1. README 存在且列出全部文字版 ----
Assert-Equal (Test-Path -LiteralPath $readmePath -PathType Leaf) $true "README.md 不存在：$readmePath"
$readme = (Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8) -replace '\\', '/'
foreach ($doc in $expectedDocs) {
    Assert-Equal ($readme.Contains($doc)) $true "README.md 未列出文字版路径：$doc"
}

# ---- 2. 矩阵存在、表头 16 列且顺序一致 ----
Assert-Equal (Test-Path -LiteralPath $matrixPath -PathType Leaf) $true "能力矩阵不存在：$matrixPath"
$matrixText = Get-Content -LiteralPath $matrixPath -Raw -Encoding UTF8
$tableLines = @(Get-Content -LiteralPath $matrixPath -Encoding UTF8 | Where-Object { $_ -match '^\s*\|' })
Assert-Equal ($tableLines.Count -ge ($expectedBrands.Count + 2)) $true '能力矩阵表格行数不足（至少表头 + 分隔行 + 8 个品牌行）'

$headerCells = @(($tableLines[0].Trim().Trim('|') -split '\|') | ForEach-Object { $_.Trim() })
Assert-Equal ($headerCells -join '|') ($expectedColumns -join '|') '能力矩阵表头列与约定不一致'

# ---- 3. 8 个品牌行、每行 16 列、支持/部分必须带出处 ----
foreach ($brand in $expectedBrands) {
    $row = $tableLines | Where-Object {
        $first = @(($_.Trim().Trim('|') -split '\|'))[0]
        $null -ne $first -and $first.Trim() -eq $brand
    } | Select-Object -First 1
    Assert-Equal ($null -ne $row) $true "能力矩阵缺少品牌行：$brand"

    $cells = @(($row.Trim().Trim('|') -split '\|') | ForEach-Object { $_.Trim() })
    Assert-Equal $cells.Count $expectedColumns.Count "品牌 $brand 的列数不是 $($expectedColumns.Count)"
    foreach ($cell in $cells) {
        Assert-Equal ($cell.Length -gt 0) $true "品牌 $brand 存在空单元格"
    }
    Assert-Equal ($row -match '支持|部分|不支持|文档不足|待真机') $true "品牌 $brand 行缺少能力取值"
    if ($row -match '支持|部分') {
        Assert-Equal ($row -match 'p\.\d+|§|示例') $true "品牌 $brand 的“支持/部分”缺少同页出处（p./§/示例）"
    }
}

# ---- 4. 证据缺口标注 ----
Assert-Equal ($matrixText -match '文档不足') $true '能力矩阵未标注“文档不足”'
Assert-Equal ($matrixText -match '待真机') $true '能力矩阵未标注“待真机”'

Write-Output '文档覆盖检查通过'
