<#
Server Restore GUI 发布打包脚本（PowerShell 5.1）

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File server-restore\gui\pack-gui.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File server-restore\gui\pack-gui.ps1 -Version 0.1.0   # 手动指定版本

行为：
  - 读取 server-restore/VERSION（语义化版本，如 0.1.0）；
  - dotnet publish 两个自包含单文件 exe（win-x64，离线零依赖）：
      GUI：Server-Restore.exe（进程名/运行目录约定：C:\server-restore）
      CLI：ServerRestore.Cli.exe（与 GUI 同目录——两者都按 AppContext.BaseDirectory 找 brands\ 与 rules\，
           同目录才能共用同一份数据，避免包里出现两套品牌/规则而互相漂移）；
  - 组包 server-restore-gui/：两个 exe + VERSION + brands\（≥7 个 *.brand.json）
    + rules\default.rules.json + README.md + docs\使用手册-命令版.md；
  - 产出 dist/server-restore-gui.zip（先删旧包再生成）；
  - 打包纪律：exe 被占用时中止并提示关闭；组包后断言 + 生成 zip 后复查条目，缺一项即失败；
    staging 目录无论成败都在 finally 里清理（失败不留 ~110MB 残骸）。

不跑 build\Sync-Shared.ps1：本工具的 brand json 由 Core.csproj 直接从 shared\powershell\brands\
链接复制，不存在「本地物化副本漂移」的问题。
#>
param(
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$guiRoot = $PSScriptRoot                       # server-restore/gui/
$toolRoot = Split-Path -Parent $guiRoot        # server-restore/
$repoRoot = Split-Path -Parent $toolRoot       # 仓库根

# 1. 版本（开发期不递增，只在发布前改 VERSION）
if (-not $Version) { $Version = (Get-Content (Join-Path $toolRoot 'VERSION') -Raw).Trim() }
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "VERSION 格式非法：$Version（应为 x.y.z）" }
Write-Host ("==> 版本：{0}" -f $Version)

# 2. exe 占用检查（被占用时 Copy/Compress 会失败，先提示用户关闭，不静默跳过）
$proc = Get-Process -Name 'Server-Restore' -ErrorAction SilentlyContinue
if ($proc) {
    Write-Host ("检测到 Server-Restore 正在运行（PID: {0}），请先关闭该窗口再打包。" -f ($proc.Id -join ', ')) -ForegroundColor Yellow
    throw 'exe 被占用，中止打包。'
}

# 3. staging：publish 各自独立目录，避免两个工程的 deps/配置文件互相覆盖
$stage = Join-Path $env:TEMP ('server-restore-pkg-' + [guid]::NewGuid().ToString('N'))
$guiPublish = Join-Path $stage 'publish-gui'
$cliPublish = Join-Path $stage 'publish-cli'
$inner = Join-Path $stage 'server-restore-gui'

try {
    New-Item -ItemType Directory -Force -Path $guiPublish, $cliPublish, $inner | Out-Null

    Push-Location $guiRoot
    try {
        # 发布属性只在这里传，不写进 csproj：日常 dotnet build 不需要 RID/自包含，打包才需要
        $publishCommon = @('-c', 'Release', '-r', 'win-x64', '--self-contained', 'true',
            '-p:PublishSingleFile=true', '-p:IncludeNativeLibrariesForSelfExtract=true',
            '-p:EnableCompressionInSingleFile=true', '-p:DebugType=none')

        Write-Host '==> dotnet publish GUI ...'
        & dotnet publish 'src\ServerRestoreGui\ServerRestoreGui.csproj' @publishCommon -o $guiPublish
        if ($LASTEXITCODE -ne 0) { throw "GUI dotnet publish 失败，退出码 $LASTEXITCODE" }

        Write-Host '==> dotnet publish CLI ...'
        & dotnet publish 'src\ServerRestore.Cli\ServerRestore.Cli.csproj' @publishCommon -o $cliPublish
        if ($LASTEXITCODE -ne 0) { throw "CLI dotnet publish 失败，退出码 $LASTEXITCODE" }
    }
    finally { Pop-Location }

    $guiExe = Join-Path $guiPublish 'Server-Restore.exe'
    if (-not (Test-Path -LiteralPath $guiExe)) { throw "GUI publish 输出缺少 exe：$guiExe" }
    $cliExe = Join-Path $cliPublish 'ServerRestore.Cli.exe'
    if (-not (Test-Path -LiteralPath $cliExe)) { throw "CLI publish 输出缺少 exe：$cliExe" }
    Write-Host ("==> publish 完成：{0} / {1}" -f $guiExe, $cliExe)

    # 4. 组包：两个 exe + brands/ + rules/ 直接取 publish 输出（那是运行期 AppContext.BaseDirectory 真正解析到的数据）
    Copy-Item -LiteralPath $guiExe -Destination (Join-Path $inner 'Server-Restore.exe') -Force
    Copy-Item -LiteralPath $cliExe -Destination (Join-Path $inner 'ServerRestore.Cli.exe') -Force
    Set-Content -LiteralPath (Join-Path $inner 'VERSION') -Value $Version -NoNewline -Encoding ASCII

    foreach ($dirName in @('brands', 'rules')) {
        $src = Join-Path $guiPublish $dirName
        if (-not (Test-Path -LiteralPath $src -PathType Container)) { throw "publish 输出缺少目录：$src" }
        Copy-Item -LiteralPath $src -Destination (Join-Path $inner $dirName) -Recurse -Force
    }

    foreach ($rel in @('README.md', 'docs\使用手册-命令版.md')) {
        $src = Join-Path $toolRoot $rel
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { throw "缺少文档：$src" }
        $dest = Join-Path $inner $rel
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
        Copy-Item -LiteralPath $src -Destination $dest -Force
    }
    Write-Host '==> 组包完成（两个 exe + VERSION + brands/ + rules/ + README.md + docs/使用手册-命令版.md）'

    # 4.1 组包后断言：必需数据文件必须在 staging 内就位（防止发布属性变更后静默丢文件）
    $brandsStaged = Join-Path $inner 'brands'
    $brandJsonCount = @(Get-ChildItem -LiteralPath $brandsStaged -Filter '*.brand.json' -File -ErrorAction SilentlyContinue).Count
    if ($brandJsonCount -lt 7) { throw ("组包结果 brands\ 下 *.brand.json 不足 7 个（实际 {0}）：{1}" -f $brandJsonCount, $brandsStaged) }
    $rulesStaged = Join-Path $inner 'rules\default.rules.json'
    if (-not (Test-Path -LiteralPath $rulesStaged -PathType Leaf)) { throw "组包结果缺少规则文件：$rulesStaged" }
    $stagedVersion = (Get-Content (Join-Path $inner 'VERSION') -Raw).Trim()
    if ($stagedVersion -ne $Version) { throw ("组包结果 VERSION 不一致：包内 {0}，期望 {1}" -f $stagedVersion, $Version) }
    Write-Host ("==> 断言通过：brands\（{0} 个 brand.json）、rules\default.rules.json 已就位，VERSION={1}" -f $brandJsonCount, $stagedVersion)

    # 5. zip：先删旧包再建
    $dist = Join-Path $toolRoot 'dist'
    New-Item -ItemType Directory -Force -Path $dist | Out-Null
    $zip = Join-Path $dist 'server-restore-gui.zip'
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force; Write-Host ("==> 删除旧包：{0}" -f $zip) }
    Compress-Archive -Path $inner -DestinationPath $zip -CompressionLevel Optimal
    Write-Host ("==> 生成：{0}" -f $zip)

    # 6. 校验 zip 条目：必备文件齐全 + brands 数量 + 包内 VERSION
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $entries = @($archive.Entries | ForEach-Object { $_.FullName } | Sort-Object)
        $required = @(
            'server-restore-gui\Server-Restore.exe',
            'server-restore-gui\ServerRestore.Cli.exe',
            'server-restore-gui\VERSION',
            'server-restore-gui\rules\default.rules.json',
            'server-restore-gui\README.md',
            'server-restore-gui\docs\使用手册-命令版.md'
        )
        foreach ($r in $required) {
            if ($entries -notcontains $r) { throw "zip 内缺少必备文件：$r" }
        }
        $zipBrandCount = @($entries | Where-Object { $_ -match '^server-restore-gui\\brands\\[^\\]+\.brand\.json$' }).Count
        if ($zipBrandCount -lt 7) { throw ("zip 内 brands\*.brand.json 不足 7 个（实际 {0}）" -f $zipBrandCount) }

        $entry = $archive.Entries | Where-Object { $_.FullName -eq 'server-restore-gui\VERSION' } | Select-Object -First 1
        $reader = New-Object System.IO.StreamReader($entry.Open())
        try { $zipVersion = $reader.ReadToEnd().Trim() } finally { $reader.Dispose() }
    }
    finally { $archive.Dispose() }
    if ($zipVersion -ne $Version) { throw ("zip 内 VERSION 不一致：包内 {0}，期望 {1}" -f $zipVersion, $Version) }
    Write-Host ("==> 校验通过：exe×2、VERSION={0}、brands\（{1} 个）、rules\default.rules.json、文档齐全" -f $zipVersion, $zipBrandCount)
}
finally {
    # 7. 清理 staging：publish/断言/压缩任一步失败也不留 ~110MB 残骸
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host '打包完成。'
Write-Host ("  产物：{0}" -f (Join-Path $toolRoot 'dist\server-restore-gui.zip'))
