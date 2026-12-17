<#
.SYNOPSIS
    校验 shared/ canonical 与其各工具物化目标是否一致（漂移检测）。

.DESCRIPTION
    复用 build/SharedSync.Map.ps1 的单一映射表：对每个物化目标重算 SHA256 与 canonical 比对。
    缺失或不一致即逐条列出并以 exit 1 结束；全部一致则 exit 0。
    本脚本只读，不修改磁盘；若发现漂移，请运行 build/Sync-Shared.ps1 重新物化。

    退出码：0 = 无漂移；1 = 存在漂移或 canonical 源缺失。

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File build/Test-SharedSync.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# 仓库根 = 本脚本 build/ 的上一级
$repoRoot = Split-Path -Parent $PSScriptRoot

# 映射唯一事实来源（纯数据，无副作用）
. (Join-Path $PSScriptRoot 'SharedSync.Map.ps1')

$shared = Join-Path $repoRoot $SharedSync_SharedRel

# 相对仓库根的显示路径（便于阅读与比对）
function Get-RepoDisplayPath {
    param([string]$Path)
    if ($Path.StartsWith($repoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $Path.Substring($repoRoot.Length).TrimStart('\', '/')
    }
    return $Path
}

# ---- 构建与 Sync-Shared.ps1 完全一致的物化操作清单 ----
$operations = New-Object System.Collections.ArrayList

# 1) 单文件
foreach ($m in $SharedSync_SingleFileMap) {
    $src = Join-Path $shared $m.Name
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        Write-Output "ERR: canonical 源文件缺失: $src"
        exit 1
    }
    [void]$operations.Add([pscustomobject]@{
        Source = $src
        Target = (Join-Path $repoRoot $m.TargetRel)
    })
}

# 2) 品牌目录
$brandsSrcDir = Join-Path $shared $SharedSync_BrandDirRel
if (-not (Test-Path -LiteralPath $brandsSrcDir -PathType Container)) {
    Write-Output "ERR: canonical 品牌目录缺失: $brandsSrcDir"
    exit 1
}
$brandFiles = Get-ChildItem -LiteralPath $brandsSrcDir -File | Sort-Object Name
if ($brandFiles.Count -eq 0) {
    Write-Output "ERR: canonical 品牌目录为空: $brandsSrcDir"
    exit 1
}
foreach ($bf in $brandFiles) {
    foreach ($t in $SharedSync_BrandTargetDirs) {
        [void]$operations.Add([pscustomobject]@{
            Source = $bf.FullName
            Target = (Join-Path $repoRoot (Join-Path $t.Rel $bf.Name))
        })
    }
    if ($bf.Name -eq $SharedSync_BrandSingleTarget.Only) {
        [void]$operations.Add([pscustomobject]@{
            Source = $bf.FullName
            Target = (Join-Path $repoRoot $SharedSync_BrandSingleTarget.Rel)
        })
    }
}

# 3) 其它目录映射
foreach ($dm in $SharedSync_DirMap) {
    $srcDir = Join-Path $shared $dm.DirRel
    if (-not (Test-Path -LiteralPath $srcDir -PathType Container)) {
        Write-Output "ERR: canonical 目录缺失: $srcDir"
        exit 1
    }
    $files = Get-ChildItem -LiteralPath $srcDir -File | Sort-Object Name
    if ($files.Count -eq 0) {
        Write-Output "ERR: canonical 目录为空: $srcDir"
        exit 1
    }
    foreach ($f in $files) {
        foreach ($t in $dm.Targets) {
            [void]$operations.Add([pscustomobject]@{
                Source = $f.FullName
                Target = (Join-Path $repoRoot (Join-Path $t.Rel $f.Name))
            })
        }
    }
}

# ---- 逐项重算哈希比对 ----
$drifts = New-Object System.Collections.ArrayList
$checked = 0

foreach ($op in $operations) {
    $checked++
    $display = Get-RepoDisplayPath -Path $op.Target
    if (-not (Test-Path -LiteralPath $op.Target -PathType Leaf)) {
        [void]$drifts.Add(("缺失: {0}（应从 {1} 物化）" -f $display, (Get-RepoDisplayPath -Path $op.Source)))
        continue
    }
    try {
        $srcHash = (Get-FileHash -LiteralPath $op.Source -Algorithm SHA256).Hash
        $dstHash = (Get-FileHash -LiteralPath $op.Target -Algorithm SHA256).Hash
    } catch {
        [void]$drifts.Add(("读取失败: {0}：{1}" -f $display, $_.Exception.Message))
        continue
    }
    if ($srcHash -ne $dstHash) {
        [void]$drifts.Add(("不一致: {0}（canonical={1}）" -f $display, (Get-RepoDisplayPath -Path $op.Source)))
    }
}

# ---- 汇总 ----
if ($drifts.Count -gt 0) {
    Write-Output ("shared 漂移检测：发现 {0} 处不一致（共校验 {1} 项）" -f $drifts.Count, $checked)
    foreach ($d in $drifts) { Write-Output ("  - {0}" -f $d) }
    Write-Output '请运行 build/Sync-Shared.ps1 重新物化。'
    exit 1
}

Write-Output ("shared 漂移检测：{0} 项全部与 canonical 一致" -f $checked)
exit 0
