# H3C BIOS 配置工具 - PDF 手册提取为 Markdown 文字版
# 用法:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools/extract-pdfs.ps1
# 依赖: Python 3 + pdfplumber（pip install pdfplumber）
# 说明: 无参运行；固定提取两份 PDF（6W104/6W116）到 docs/redfish-manual/；
#       检查 python 退出码与产物存在性，失败返回非 0 退出码。

$ErrorActionPreference = "Stop"

$cwd = Split-Path -Parent $PSScriptRoot   # h3c-bios-config
Push-Location $cwd
try {
    python tools/extract_pdfs.py
    if ($LASTEXITCODE -ne 0) {
        Write-Error "PDF 提取失败（python 退出码 $LASTEXITCODE）"
        exit $LASTEXITCODE
    }

    $targets = @(
        "docs\redfish-manual\6W104-Redfish参考手册-文字版.md",
        "docs\redfish-manual\6W116-BIOS用户指南-文字版.md"
    )
    foreach ($t in $targets) {
        if (-not (Test-Path $t)) {
            Write-Error "产物缺失: $t"
            exit 1
        }
        if ((Get-Item $t).Length -eq 0) {
            Write-Error "产物为空: $t"
            exit 1
        }
    }

    Write-Host "OK: 两份 Markdown 文字版已生成（docs\redfish-manual\）"
    Pop-Location
    exit 0
}
catch {
    Pop-Location
    Write-Error $_
    exit 1
}
