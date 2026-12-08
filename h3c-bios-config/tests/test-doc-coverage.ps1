# tests/test-doc-coverage.ps1
# 文档覆盖检查：vendors/README.md 索引完整、多品牌能力矩阵结构完整且逐单元格有出处。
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
    'docs/redfish-manual/6W116-BIOS用户指南-文字版.md',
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

# 将 Markdown 表格行拆为去空白单元格
function Split-TableCells {
    param([string]$Line)
    return @(($Line.Trim().Trim('|') -split '\|') | ForEach-Object { $_.Trim() })
}

# ---- 1. README 存在、列出全部文字版，且文字版文件真实存在 ----
Assert-Equal (Test-Path -LiteralPath $readmePath -PathType Leaf) $true "README.md 不存在：$readmePath"
$readme = (Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8) -replace '\\', '/'
foreach ($doc in $expectedDocs) {
    $abs = Join-Path $productRoot ($doc -replace '/', '\')
    Assert-Equal (Test-Path -LiteralPath $abs -PathType Leaf) $true "文字版文件缺失：$doc"
    Assert-Equal ($readme.Contains($doc)) $true "README.md 未列出文字版路径：$doc"
}

# ---- 2. 按表头名定位矩阵表格：16 列且顺序一致 ----
Assert-Equal (Test-Path -LiteralPath $matrixPath -PathType Leaf) $true "能力矩阵不存在：$matrixPath"
$matrixText = Get-Content -LiteralPath $matrixPath -Raw -Encoding UTF8
$matrixLines = @(Get-Content -LiteralPath $matrixPath -Encoding UTF8)

$headerIndex = -1
for ($i = 0; $i -lt $matrixLines.Count; $i++) {
    if ($matrixLines[$i] -notmatch '^\s*\|') { continue }
    $cells = Split-TableCells -Line $matrixLines[$i]
    if (($cells -join '|') -eq ($expectedColumns -join '|')) { $headerIndex = $i; break }
}
Assert-Equal ($headerIndex -ge 0) $true '能力矩阵未找到约定的 16 列表头'

$tableLines = @($matrixLines[$headerIndex..($matrixLines.Count - 1)] | Where-Object { $_ -match '^\s*\|' })
Assert-Equal ($tableLines.Count -ge ($expectedBrands.Count + 2)) $true '能力矩阵表格行数不足（至少表头 + 分隔行 + 8 个品牌行）'

# ---- 3. 8 个品牌行；逐单元格校验取值与出处 ----
foreach ($brand in $expectedBrands) {
    $row = $tableLines | Where-Object {
        $first = @(Split-TableCells -Line $_)[0]
        $null -ne $first -and $first -eq $brand
    } | Select-Object -First 1
    Assert-Equal ($null -ne $row) $true "能力矩阵缺少品牌行：$brand"

    $cells = Split-TableCells -Line $row
    Assert-Equal $cells.Count $expectedColumns.Count "品牌 $brand 的列数不是 $($expectedColumns.Count)"

    for ($c = 0; $c -lt $cells.Count; $c++) {
        $cell = $cells[$c]
        Assert-Equal ($cell.Length -gt 0) $true "品牌 $brand 的列 '$($expectedColumns[$c])' 为空"

        # 跳过品牌列与“已知限制”列（后者是自由文本，不是能力取值）
        if ($c -eq 0 -or $expectedColumns[$c] -eq '已知限制') { continue }

        Assert-Equal ($cell -match '^(支持|部分|不支持|文档不足|待真机)') $true `
            "品牌 $brand 的列 '$($expectedColumns[$c])' 取值不合法：$cell"

        # 逐单元格要求出处；^(支持|部分) 不会匹配“不支持”
        if ($cell -match '^(支持|部分)') {
            Assert-Equal ($cell -match 'p\.\d+|§|示例') $true `
                "品牌 $brand 的列 '$($expectedColumns[$c])' 的“支持/部分”缺少同格出处（p./§/示例）：$cell"
        }
    }
}

# ---- 4. 证据缺口标注 ----
Assert-Equal ($matrixText -match '文档不足') $true '能力矩阵未标注“文档不足”'
Assert-Equal ($matrixText -match '待真机') $true '能力矩阵未标注“待真机”'

Write-Output '文档覆盖检查通过'
