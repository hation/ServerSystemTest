<#
H3C UniServer R4930 G5 BIOS/BMC 配置工具 打包脚本（PowerShell 5.1）

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1 -Version 1.1.0   # 手动指定版本

行为：
  - 读取 VERSION 文件（语义化版本，如 1.0.0）；
  - 打包内容：scripts/（全部脚本+清单）+ 运维文档（使用手册×2、参数说明、参数对照表）
#    + Redfish 知识库（docs/redfish-manual/）+ 工具集（tools/，含 mock，不含 tools/vendor-docs）+ VERSION；
  - 产出两个 zip（内容一致）：dist/h3c-bios-config.zip（使用版，无版本号，日常复制用）
                                     dist/h3c-bios-config-v<版本>.zip（备份版，带版本号，留档）
  - 版本递增规则（改代码后手动更新 VERSION）：修复/小改动补丁号+1、新增功能次版本号+1、破坏性变更主版本号+1。
#>
param([string]$Version = '')

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

# 1. 版本
if (-not $Version) { $Version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim() }
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "VERSION 格式非法：$Version（应为 x.y.z）" }

# ---- 共享层前置：先物化 shared/ 到各工具本地路径，再校验无漂移（失败即中止打包）----
$gitRoot = Split-Path -Parent $root
$syncScript = Join-Path $gitRoot 'build\Sync-Shared.ps1'
$syncTest   = Join-Path $gitRoot 'build\Test-SharedSync.ps1'
foreach ($s in @($syncScript, $syncTest)) {
    if (-not (Test-Path -LiteralPath $s -PathType Leaf)) { throw "缺少共享层脚本：$s" }
}
Write-Host '==> Sync-Shared（物化 shared/ 到各工具本地路径）...'
& powershell -NoProfile -ExecutionPolicy Bypass -File $syncScript
if ($LASTEXITCODE -ne 0) { throw ("Sync-Shared 失败，退出码 {0}" -f $LASTEXITCODE) }
Write-Host '==> Test-SharedSync（漂移校验）...'
& powershell -NoProfile -ExecutionPolicy Bypass -File $syncTest
if ($LASTEXITCODE -ne 0) { throw ("Test-SharedSync 检测到 shared 漂移，退出码 {0}" -f $LASTEXITCODE) }

# 2. 暂存目录
$stage = Join-Path $env:TEMP ('h3c-pkg-' + [guid]::NewGuid().ToString('N'))
$inner = Join-Path $stage 'h3c-bios-config'
New-Item -ItemType Directory -Force -Path $inner | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $inner 'docs') | Out-Null
# scripts 目录用"目标不存在"方式复制，避免嵌套成 scripts\scripts\
Copy-Item -Path (Join-Path $root 'scripts') -Destination (Join-Path $inner 'scripts') -Recurse
foreach ($doc in @('使用手册-命令版.md', '使用手册-详细讲解版.md', 'BIOS-BMC-参数说明.md', 'BIOS-BMC-参数对照表.xlsx')) {
    Copy-Item (Join-Path $root ("docs\" + $doc)) -Destination (Join-Path $inner 'docs') -Force
}
# Redfish 知识库文档（docs/redfish-manual/ 全部，含文字版手册/对照表/API 文档/能力核实）
if (Test-Path (Join-Path $root 'docs\redfish-manual')) {
    Copy-Item -Path (Join-Path $root 'docs\redfish-manual') -Destination (Join-Path $inner 'docs\redfish-manual') -Recurse -Force
}
# 工具集（tools/：mock 平台 + PDF 提取脚本）
if (Test-Path (Join-Path $root 'tools')) {
    Copy-Item -Path (Join-Path $root 'tools') -Destination (Join-Path $inner 'tools') -Recurse -Force
}
# 联网补抓的源文件（tools/vendor-docs）体积大且非交付物，从 staging 中删除
$stagedVendorDocs = Join-Path $inner 'tools\vendor-docs'
if (Test-Path $stagedVendorDocs) {
    Remove-Item $stagedVendorDocs -Recurse -Force
}
# cmd.txt 位于工具根目录，打包到 zip 根目录（与源目录一致）
if (Test-Path (Join-Path $root 'cmd.txt')) {
    Copy-Item (Join-Path $root 'cmd.txt') -Destination (Join-Path $inner 'cmd.txt') -Force
}
# 备份脚本也随 zip 打包（根目录，与 backup.ps1 源位置一致）
if (Test-Path (Join-Path $root 'backup.ps1')) {
    Copy-Item (Join-Path $root 'backup.ps1') -Destination (Join-Path $inner 'backup.ps1') -Force
}
# 本地密码文件 passwords.json 也打包到 zip 根目录（用户可直接在 zip/解压目录里改密码值）
if (Test-Path (Join-Path $root 'passwords.json')) {
    Copy-Item (Join-Path $root 'passwords.json') -Destination (Join-Path $inner 'passwords.json') -Force
}
Copy-Item (Join-Path $root 'VERSION') -Destination (Join-Path $inner 'VERSION')

# 4. 两个 zip
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$useZip = Join-Path $dist 'h3c-bios-config.zip'
$bakZip = Join-Path $dist ("h3c-bios-config-v" + $Version + ".zip")
Compress-Archive -Path $inner -DestinationPath $useZip -Force
Compress-Archive -Path $inner -DestinationPath $bakZip -Force

# 4.1 断言：两个 zip 内均不含 tools/vendor-docs（联网源文件打包前已排除）
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($zipPath in @($useZip, $bakZip)) {
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $hits = @($archive.Entries | Where-Object { $_.FullName -match 'tools[\\/]vendor-docs' })
        if ($hits.Count -gt 0) {
            throw ("打包结果仍包含 tools/vendor-docs: {0}（{1} 项）" -f $zipPath, $hits.Count)
        }
    }
    finally {
        $archive.Dispose()
    }
}
Write-Host '  校验：zip 内不含 tools/vendor-docs ✓'

# 5. 清理
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ("打包完成，版本 {0}" -f $Version)
Write-Host ("  使用版（日常复制用）：{0}" -f $useZip)
Write-Host ("  备份版（留档）：       {0}" -f $bakZip)
