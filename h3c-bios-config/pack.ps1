<#
H3C UniServer R4930 G5 BIOS/BMC 配置工具 打包脚本（PowerShell 5.1）

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1 -Version 1.1.0   # 手动指定版本

行为：
  - 读取 VERSION 文件（语义化版本，如 1.0.0）；
  - 打包内容：scripts/（全部脚本+清单）+ 运维文档（使用手册×2、参数说明、参数对照表）+ VERSION；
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

# 5. 清理
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ("打包完成，版本 {0}" -f $Version)
Write-Host ("  使用版（日常复制用）：{0}" -f $useZip)
Write-Host ("  备份版（留档）：       {0}" -f $bakZip)
