<#
H3C 配置 GUI 发布打包脚本（PowerShell 5.1）

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File pack-config-gui.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File pack-config-gui.ps1 -Version 1.8.0   # 手动指定版本

行为：
  - 读取 gui/VERSION（语义化版本，如 1.8.0）；
  - dotnet publish 自包含单文件 exe（win-x64，离线零依赖）；
  - 组包 h3c-config-gui/：H3C-Config-Gui.exe + VERSION
    + scripts/（H3C-Config.ps1、H3C-Redfish-Lib.ps1、H3C-Bios-Snapshot.ps1、H3C-Discover.ps1、
      H3C-SessionCache.ps1、H3C-Brand-Lib.ps1；其中 H3C-Redfish-Lib.ps1 / H3C-Brand-Lib.ps1 等被
      dot-source，缺一不可）
    + scripts\brands\（品牌 profile 与钩子，H3C-Brand-Lib.ps1 按相对路径加载）
    + scripts\bios-profiles\（requirements / 品牌 BIOS 映射 / FRU 映射）
    + scripts\discovery\（共享发现入口 Invoke-HdmDiscovery.ps1，H3C-Discover.ps1 薄包装运行时依赖）
    + scripts\bios-targets.json（H3C-Config.ps1 无条件读取的清单，缺失则 Preview/Apply 直接报错）；
  - 产出两个 zip（内容一致）：dist/h3c-config-gui.zip（使用版，无版本号，日常复制用）
                                dist/h3c-config-gui-v<版本>.zip（备份版，带版本号，留档）
  - 打包纪律：先删旧 zip 再生成；exe 被占用时中止并提示关闭；
  - 版本递增规则：修复/小改动补丁号+1、新增功能次版本号+1、破坏性变更主版本号+1。
#>
param(
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = $PSScriptRoot                      # h3c-bios-config/gui/
$repoRoot = Split-Path -Parent $root       # h3c-bios-config/

# 1. 版本
if (-not $Version) { $Version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim() }
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "VERSION 格式非法：$Version（应为 x.y.z）" }
Write-Host ("==> 版本：{0}" -f $Version)

# ---- 共享层前置：先物化 shared/ 到各工具本地路径，再校验无漂移（失败即中止打包）----
$gitRoot = Split-Path -Parent $repoRoot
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

# 2. exe 占用检查（被占用时 Copy/Compress 会失败，先提示用户关闭，不静默跳过）
$proc = Get-Process -Name 'H3C-Config-Gui' -ErrorAction SilentlyContinue
if ($proc) {
    Write-Host ("检测到 H3C-Config-Gui 正在运行（PID: {0}），请先关闭该窗口再打包。" -f ($proc.Id -join ', ')) -ForegroundColor Yellow
    throw 'exe 被占用，中止打包。'
}

# 3. dotnet publish（自包含单文件，win-x64）
$publishDir = Join-Path $root 'src\H3CConfigGui\bin\Release\net8.0-windows\win-x64\publish'
Write-Host '==> dotnet publish ...'
Push-Location $root
try {
    & dotnet publish 'src\H3CConfigGui\H3CConfigGui.csproj' -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish 失败，退出码 $LASTEXITCODE" }
}
finally { Pop-Location }

$exe = Join-Path $publishDir 'H3C-Config-Gui.exe'
if (-not (Test-Path $exe)) { throw "publish 输出缺少 exe：$exe" }
Write-Host ("==> publish 完成：{0}" -f $exe)

# 4. 组包：h3c-config-gui/{ H3C-Config-Gui.exe, VERSION, scripts/ }（backups/、out/ 由运行时创建，空目录不入 zip）
$stage = Join-Path $env:TEMP ('h3c-config-gui-pkg-' + [guid]::NewGuid().ToString('N'))
$inner = Join-Path $stage 'h3c-config-gui'
$scriptsSrc = Join-Path $repoRoot 'scripts'
New-Item -ItemType Directory -Force -Path (Join-Path $inner 'scripts') | Out-Null
Copy-Item $exe -Destination (Join-Path $inner 'H3C-Config-Gui.exe') -Force
# 包内 VERSION 写本次实际版本（$Version），而不是原样复制 gui/VERSION：
# 这样 -Version <x.y.z> 手动覆盖时包内版本与 zip 名一致，下方相等断言不会被误触发。
Set-Content -LiteralPath (Join-Path $inner 'VERSION') -Value $Version -NoNewline -Encoding ASCII
# Session-Host.ps1 会按动词族 dot-source 入口脚本（fru.* / bios.* / snapshot.*），所以包内必须带齐
# 四个入口脚本与其依赖：缺一个不会让打包失败，只会让解压后的宿主在跑到那个族时回 EBADREQ（GUI 退化）。
$scriptFiles = @('H3C-Config.ps1', 'H3C-Redfish-Lib.ps1', 'H3C-Bios-Snapshot.ps1', 'H3C-Discover.ps1', 'H3C-SessionCache.ps1', 'H3C-Brand-Lib.ps1', 'H3C-FRU.ps1', 'H3C-IpmiFru.ps1', 'H3C-Fru-Identity.ps1', 'Session-Host.ps1')
foreach ($name in $scriptFiles) {
    $src = Join-Path $scriptsSrc $name
    if (-not (Test-Path $src)) { throw "缺少脚本：$src" }
    Copy-Item $src -Destination (Join-Path $inner ("scripts\" + $name)) -Force
}
# brands/ 与 bios-profiles/：品牌适配层的数据文件，H3C-Brand-Lib.ps1 以 scripts 目录为基准按相对路径加载；
# 缺失会导致多品牌识别/映射不可用，故整目录复制并在下方断言非空。
# scripts\discovery\：共享发现入口，H3C-Discover.ps1 薄包装运行时依赖；缺失会导致解压后「发现」不可用，故一并整目录复制。
foreach ($dirName in @('brands', 'bios-profiles', 'discovery')) {
    $dirSrc = Join-Path $scriptsSrc $dirName
    if (-not (Test-Path $dirSrc)) { throw "缺少目录：$dirSrc" }
    Copy-Item $dirSrc -Destination (Join-Path $inner ("scripts\" + $dirName)) -Recurse -Force
}
# bios-targets.json：H3C-Config.ps1 无条件读取（scripts 相对路径），缺失会导致 Preview/Apply 直接失败
$manifestName = 'bios-targets.json'
$manifestSrc = Join-Path $scriptsSrc $manifestName
if (-not (Test-Path $manifestSrc)) { throw "缺少脚本清单：$manifestSrc" }
Copy-Item $manifestSrc -Destination (Join-Path $inner ("scripts\" + $manifestName)) -Force
Write-Host ("==> 组包完成（exe + VERSION + scripts/ {0} 个 ps1 + brands/ + bios-profiles/ + discovery/ + bios-targets.json）" -f $scriptFiles.Count)

# 4.1 组包后断言：必需文件必须在 staging 内就位（防止清单漏拷）
$brandsStaged = Join-Path $inner 'scripts\brands'
$profilesStaged = Join-Path $inner 'scripts\bios-profiles'
foreach ($d in @($brandsStaged, $profilesStaged)) {
    if (-not (Test-Path $d)) { throw "组包结果缺少目录：$d" }
}
$manifestStaged = Join-Path $inner 'scripts\bios-targets.json'
if (-not (Test-Path $manifestStaged)) { throw "组包结果缺少脚本清单：$manifestStaged" }
$brandJsonCount = @(Get-ChildItem $brandsStaged -Filter '*.brand.json' -File -ErrorAction SilentlyContinue).Count
if ($brandJsonCount -lt 1) { throw "组包结果 brands\ 下没有 *.brand.json：$brandsStaged" }
$profileJsonCount = @(Get-ChildItem $profilesStaged -Filter '*.json' -File -ErrorAction SilentlyContinue).Count
if ($profileJsonCount -lt 1) { throw "组包结果 bios-profiles\ 下没有 *.json：$profilesStaged" }
$stagedVersion = (Get-Content (Join-Path $inner 'VERSION') -Raw).Trim()
if ($stagedVersion -ne $Version) { throw ("组包结果 VERSION 不一致：包内 {0}，期望 {1}" -f $stagedVersion, $Version) }
Write-Host ("==> 断言通过：scripts\brands\（{0} 个 brand.json）与 scripts\bios-profiles\（{1} 个 json）已就位，VERSION={2}" -f $brandJsonCount, $profileJsonCount, $stagedVersion)

# 4.2 脚本依赖闭包断言：Session-Host.ps1 按动词族 dot-source 入口脚本，少一个文件不会让打包失败，
# 只会让解压后的宿主在跑到那个动词族时回 EBADREQ。所以这里把 dot-source 关系走一遍（含 Join-Path
# 形式的可选依赖），仓库里缺文件、或文件没进 $scriptFiles，都在打包阶段直接中止。
# 历史上 $scriptFiles 就漏过 H3C-FRU.ps1 / H3C-IpmiFru.ps1 / H3C-Fru-Identity.ps1，而旧断言只看 exe/VERSION/子目录。
function Get-DotSourceTargets([string]$Path) {
    $text = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $names = New-Object System.Collections.ArrayList
    foreach ($m in [regex]::Matches($text, '\$PSScriptRoot[\\/]([A-Za-z0-9_.\-]+\.ps1)')) { [void]$names.Add($m.Groups[1].Value) }
    foreach ($m in [regex]::Matches($text, 'Join-Path\s+\$PSScriptRoot\s+[''"]([A-Za-z0-9_.\-]+\.ps1)[''"]')) { [void]$names.Add($m.Groups[1].Value) }
    return @($names | Sort-Object -Unique)
}
$closureSeen = @{}
$closureQueue = New-Object System.Collections.ArrayList
foreach ($rootName in (@('Session-Host.ps1') + @($scriptFiles))) { [void]$closureQueue.Add([string]$rootName) }
while ($closureQueue.Count -gt 0) {
    $depName = [string]$closureQueue[0]
    $closureQueue.RemoveAt(0)
    if ($closureSeen.ContainsKey($depName)) { continue }
    $closureSeen[$depName] = $true
    $depPath = Join-Path $scriptsSrc $depName
    if (-not (Test-Path $depPath)) { throw "脚本依赖闭包不完整：缺少 $depPath" }
    if ($scriptFiles -notcontains $depName) { throw "脚本依赖闭包不完整：$depName 被 dot-source 但不在 `$scriptFiles 清单里" }
    foreach ($dep in @(Get-DotSourceTargets $depPath)) {
        if (-not (Test-Path (Join-Path $scriptsSrc $dep))) { throw "脚本依赖闭包不完整：$depName dot-source 的 $dep 在仓库里不存在" }
        [void]$closureQueue.Add($dep)
    }
}
Write-Host ("==> 断言通过：脚本依赖闭包完整（{0}）" -f (($closureSeen.Keys | Sort-Object) -join ', '))

# 5. 两个 zip：先删旧再建，内容一致
$dist = Join-Path $repoRoot 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$useZip = Join-Path $dist 'h3c-config-gui.zip'
$bakZip = Join-Path $dist ("h3c-config-gui-v" + $Version + ".zip")
foreach ($zip in @($useZip, $bakZip)) {
    if (Test-Path $zip) { Remove-Item $zip -Force; Write-Host ("==> 删除旧包：{0}" -f $zip) }
}
Compress-Archive -Path $inner -DestinationPath $useZip -CompressionLevel Optimal
Compress-Archive -Path $inner -DestinationPath $bakZip -CompressionLevel Optimal
Write-Host ("==> 生成使用版：{0}" -f $useZip)
Write-Host ("==> 生成留档版：{0}" -f $bakZip)

# 6. 校验：包内文件列表一致 + 必备文件齐全 + 包内 VERSION
function Get-ZipEntries([string]$ZipPath) {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try { return @($zip.Entries | ForEach-Object { $_.FullName } | Sort-Object) }
    finally { $zip.Dispose() }
}

$useEntries = Get-ZipEntries $useZip
$bakEntries = Get-ZipEntries $bakZip
$diff = Compare-Object $useEntries $bakEntries
if ($diff) { throw ("两个 zip 内容不一致：`n" + ($diff | Out-String)) }
Write-Host '==> 校验通过：两个 zip 包内文件列表一致（Compare-Object 无差异）'

$required = @(
    'h3c-config-gui\H3C-Config-Gui.exe',
    'h3c-config-gui\VERSION',
    'h3c-config-gui\scripts\bios-targets.json',
    'h3c-config-gui\scripts\discovery\Invoke-HdmDiscovery.ps1'
)
# scripts/ 的必备清单直接由 $scriptFiles 派生，避免「清单加了、必备清单忘了加」的漂移
foreach ($name in $scriptFiles) { $required += ('h3c-config-gui\scripts\' + $name) }
foreach ($r in $required) {
    if ($useEntries -notcontains $r) { throw "zip 内缺少必备文件：$r" }
}
if (-not @($useEntries | Where-Object { $_ -match '^h3c-config-gui\\scripts\\brands\\.*\.brand\.json$' })) {
    throw 'zip 内缺少 brands\*.brand.json'
}
if (-not @($useEntries | Where-Object { $_ -match '^h3c-config-gui\\scripts\\bios-profiles\\.*\.json$' })) {
    throw 'zip 内缺少 bios-profiles\*.json'
}
Write-Host ("==> 校验通过：exe、VERSION、scripts/ {0} 个 ps1、brands/、bios-profiles/、discovery/ 齐全" -f $scriptFiles.Count)

# 6.1 包内 VERSION 与本次版本一致（解压后便于核对）
$zip = [System.IO.Compression.ZipFile]::OpenRead($useZip)
try {
    $entry = $zip.Entries | Where-Object { $_.FullName -eq 'h3c-config-gui\VERSION' } | Select-Object -First 1
    if (-not $entry) { throw 'zip 内缺少 VERSION' }
    $reader = New-Object System.IO.StreamReader($entry.Open())
    try { $zipVersion = $reader.ReadToEnd().Trim() } finally { $reader.Dispose() }
}
finally { $zip.Dispose() }
if ($zipVersion -ne $Version) { throw ("zip 内 VERSION 不一致：包内 {0}，期望 {1}" -f $zipVersion, $Version) }
Write-Host ("==> 校验通过：包内 VERSION={0} 与参数一致" -f $zipVersion)

# 7. 清理
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue

Write-Host '打包完成。'
Write-Host ("  使用版（日常复制用）：{0}" -f $useZip)
Write-Host ("  留档版（带版本号）：   {0}" -f $bakZip)
