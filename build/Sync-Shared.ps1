<#
.SYNOPSIS
    把 shared/ 下的 PowerShell canonical（库/品牌/发现入口）物化到各工具的本地路径。

.DESCRIPTION
    shared/powershell/** 是单一事实来源；本脚本将其覆盖式（Copy-Item -Force）
    拷贝到 h3c-bios-config 与 aoto-dev-ops 期望的本地路径。目标目录不存在则创建。
    幂等：重复运行结果一致。

    物化映射：
      shared/powershell/H3C-Redfish-Lib.ps1          -> h3c-bios-config/scripts/H3C-Redfish-Lib.ps1
                                                       aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1
      shared/powershell/H3C-Brand-Lib.ps1            -> h3c-bios-config/scripts/H3C-Brand-Lib.ps1
                                                       aoto-dev-ops/vendor/H3C-Brand-Lib.ps1
      shared/powershell/brands/*                     -> h3c-bios-config/scripts/brands/
                                                       aoto-dev-ops/vendor/brands/
                                                       aoto-dev-ops/gui/brands/h3c.brand.json（仅该文件）
      shared/powershell/discovery/Invoke-HdmDiscovery.ps1
                                                     -> h3c-bios-config/scripts/discovery/Invoke-HdmDiscovery.ps1
                                                        aoto-dev-ops/components/HdmDiscovery/Invoke-HdmDiscovery.ps1
      shared/powershell/discovery/HdmDiscovery.contract.md
                                                     -> h3c-bios-config/scripts/discovery/HdmDiscovery.contract.md
                                                        aoto-dev-ops/components/HdmDiscovery/HdmDiscovery.contract.md
      shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1
                                                     -> h3c-bios-config/scripts/discovery/Invoke-HdmDhcpDiscovery.ps1
                                                        aoto-dev-ops/components/HdmDiscovery/Invoke-HdmDhcpDiscovery.ps1
      shared/powershell/H3C-Config.ps1               -> h3c-bios-config/scripts/H3C-Config.ps1
                                                        aoto-dev-ops/vendor/H3C-Config.ps1
      shared/powershell/H3C-FRU.ps1                  -> h3c-bios-config/scripts/H3C-FRU.ps1
                                                        aoto-dev-ops/vendor/H3C-FRU.ps1
      shared/powershell/H3C-Bios-Snapshot.ps1        -> h3c-bios-config/scripts/H3C-Bios-Snapshot.ps1
                                                        aoto-dev-ops/vendor/H3C-Bios-Snapshot.ps1
      shared/powershell/bios-targets.json            -> h3c-bios-config/scripts/bios-targets.json
                                                        aoto-dev-ops/vendor/bios-targets.json
      shared/powershell/bios-profiles/*              -> h3c-bios-config/scripts/bios-profiles/
                                                        aoto-dev-ops/vendor/bios-profiles/
      shared/powershell/batch/Invoke-HdmBatchApply.ps1
                                                     -> h3c-bios-config/scripts/batch/Invoke-HdmBatchApply.ps1
                                                        aoto-dev-ops/components/HdmBatch/Invoke-HdmBatchApply.ps1

.PARAMETER WhatIf
    预览将要执行的拷贝，不实际修改磁盘。

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File build/Sync-Shared.ps1
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File build/Sync-Shared.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param()

$ErrorActionPreference = 'Stop'

# 仓库根 = 本脚本 build/ 的上一级
$repoRoot = Split-Path -Parent $PSScriptRoot

# 映射唯一事实来源（纯数据，无副作用）：供本脚本与 Test-SharedSync.ps1 共用
. (Join-Path $PSScriptRoot 'SharedSync.Map.ps1')

$shared           = Join-Path $repoRoot $SharedSync_SharedRel
$singleFileMap    = $SharedSync_SingleFileMap
$brandTargetDirs  = $SharedSync_BrandTargetDirs
$brandSingleTarget = $SharedSync_BrandSingleTarget

function New-Op {
    param([string]$Label, [string]$Source, [string]$TargetRel)
    [pscustomobject]@{
        Label  = $Label
        Source = $Source
        Target = (Join-Path $repoRoot $TargetRel)
    }
}

# ---- 构建操作清单（并在构建时校验 canonical 源存在） ----
$operations = New-Object System.Collections.ArrayList

# 1) 单文件
foreach ($m in $singleFileMap) {
    $src = Join-Path $shared $m.Name
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        Write-Error "canonical 源文件缺失: $src"
        exit 1
    }
    [void]$operations.Add((New-Op -Label $m.Label -Source $src -TargetRel $m.TargetRel))
}

# 2) 品牌目录
$brandsSrcDir = Join-Path $shared 'brands'
if (-not (Test-Path -LiteralPath $brandsSrcDir -PathType Container)) {
    Write-Error "canonical 品牌目录缺失: $brandsSrcDir"
    exit 1
}
$brandFiles = Get-ChildItem -LiteralPath $brandsSrcDir -File | Sort-Object Name
if ($brandFiles.Count -eq 0) {
    Write-Error "canonical 品牌目录为空: $brandsSrcDir"
    exit 1
}
foreach ($bf in $brandFiles) {
    foreach ($t in $brandTargetDirs) {
        [void]$operations.Add((New-Op -Label $t.Label -Source $bf.FullName -TargetRel (Join-Path $t.Rel $bf.Name)))
    }
    if ($bf.Name -eq $brandSingleTarget.Only) {
        [void]$operations.Add((New-Op -Label $brandSingleTarget.Label -Source $bf.FullName -TargetRel $brandSingleTarget.Rel))
    }
}

# 3) 其它目录映射
foreach ($dm in $SharedSync_DirMap) {
    $srcDir = Join-Path $shared $dm.DirRel
    if (-not (Test-Path -LiteralPath $srcDir -PathType Container)) {
        Write-Error "canonical 目录缺失: $srcDir"; exit 1
    }
    $files = Get-ChildItem -LiteralPath $srcDir -File | Sort-Object Name
    if ($files.Count -eq 0) {
        Write-Error "canonical 目录为空: $srcDir"; exit 1
    }
    foreach ($f in $files) {
        foreach ($t in $dm.Targets) {
            [void]$operations.Add((New-Op -Label $t.Label -Source $f.FullName -TargetRel (Join-Path $t.Rel $f.Name)))
        }
    }
}

# ---- 执行拷贝 ----
$copiedByLabel  = @{}
$plannedByLabel = @{}
$didCopy = 0

foreach ($op in $operations) {
    $plannedByLabel[$op.Label] = 1 + [int]$plannedByLabel[$op.Label]

    $destDir = Split-Path -Parent $op.Target
    if ($PSCmdlet.ShouldProcess($op.Target, "复制 $($op.Source)")) {
        try {
            if (-not (Test-Path -LiteralPath $destDir -PathType Container)) {
                New-Item -ItemType Directory -Path $destDir -Force | Out-Null
            }
            Copy-Item -LiteralPath $op.Source -Destination $op.Target -Force
        }
        catch {
            Write-Error "复制失败: $($op.Source) -> $($op.Target)：$($_.Exception.Message)"
            exit 1
        }
        $copiedByLabel[$op.Label] = 1 + [int]$copiedByLabel[$op.Label]
        $didCopy++
    }
}

# ---- 统计 ----
Write-Host ''
if ($WhatIfPreference) {
    Write-Host 'Sync-Shared（-WhatIf 预览，未写入磁盘）：'
    Write-Host ("{0,-40} {1,6}" -f '目标', '文件数')
    foreach ($label in ($plannedByLabel.Keys | Sort-Object)) {
        Write-Host ("{0,-40} {1,6}" -f $label, $plannedByLabel[$label])
    }
    Write-Host ("{0,-40} {1,6}" -f '合计', $operations.Count)
}
else {
    Write-Host 'Sync-Shared 完成，各目标物化文件数：'
    Write-Host ("{0,-40} {1,6}" -f '目标', '文件数')
    foreach ($label in ($plannedByLabel.Keys | Sort-Object)) {
        Write-Host ("{0,-40} {1,6}" -f $label, $plannedByLabel[$label])
    }
    Write-Host ("{0,-40} {1,6}" -f '合计', $didCopy)
}

exit 0
