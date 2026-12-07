# backup.ps1
# H3C BIOS 配置工具本地备份脚本（防电脑损坏导致资料全丢）
#
# 用途：
#   把"运行产生的关键产物"与"部署目录"备份到外部存储（U 盘 / 移动硬盘 / NAS / 另一台电脑共享目录），
#   与 GitHub 远程（代码）互为双保险。
#
# 备份内容（目标目录下新建 h3c-backup-<时间戳> 子目录）：
#   - outputs\*         一键/核对/还原脚本产生的 CSV 结果（含明文密码，务必备份）
#   - dist\*            打包产物（使用版/备份版 zip）
#   - passwords.json    本地密码文件（明文，git 不入库，必须靠本脚本备份）
#   - cmd.txt           快速命令说明
#   - VERSION           版本号
#   - C:\h3c-bios-config 部署目录（-DeployDir 可改；置空则跳过）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File backup.ps1 -Target D:\h3c-backup [-DeployDir C:\h3c-bios-config] [-KeepN 10]
#   （不传 -Target 则交互输入备份目标目录）
#
# 行为：
#   - 只复制、不删除源文件；目标目录不存在自动创建；
#   - -KeepN：目标下最多保留最近 N 份备份（默认 10），旧的自动删除；
#   - 每份备份末尾打印清单与"3-2-1"提醒。

[CmdletBinding()]
param(
    [string]$Target,
    [string]$DeployDir = 'C:\h3c-bios-config',
    [int]$KeepN = 10
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = $PSScriptRoot

# ---- 1. 备份目标目录 ----
if (-not $Target) { $Target = Read-Host -Prompt '备份目标目录（如 D:\h3c-backup）' }
if (-not (Test-Path -LiteralPath $Target)) { New-Item -ItemType Directory -Path $Target | Out-Null }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$dest = Join-Path $Target ("h3c-backup-" + $stamp)
New-Item -ItemType Directory -Path $dest | Out-Null

# ---- 2. 复制关键产物 ----
$copied = @()
$items = @(
    @{ Rel = 'outputs';      Required = $false },
    @{ Rel = 'dist';         Required = $false },
    @{ Rel = 'passwords.json'; Required = $true },
    @{ Rel = 'cmd.txt';      Required = $false },
    @{ Rel = 'VERSION';      Required = $false }
)
foreach ($it in $items) {
    $src = Join-Path $root $it.Rel
    if (Test-Path -LiteralPath $src) {
        if ((Get-Item -LiteralPath $src).PSIsContainer) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $dest $it.Rel) -Recurse -Force
        } else {
            Copy-Item -LiteralPath $src -Destination (Join-Path $dest $it.Rel) -Force
        }
        $copied += $it.Rel
    } elseif ($it.Required) {
        Write-Host ('警告：缺少关键文件 {0}（未备份）' -f $it.Rel)
    }
}

# ---- 3. 部署目录（C:\h3c-bios-config，真机测试用的那套）----
if ($DeployDir -and (Test-Path -LiteralPath $DeployDir)) {
    Copy-Item -LiteralPath $DeployDir -Destination (Join-Path $dest (Split-Path -Leaf $DeployDir)) -Recurse -Force
    $copied += $DeployDir
} elseif ($DeployDir) {
    Write-Host ("警告：部署目录不存在，跳过：{0}" -f $DeployDir)
}

# ---- 4. 保留最近 N 份，删除更旧的 ----
$old = @(Get-ChildItem -LiteralPath $Target -Directory -Filter 'h3c-backup-*' | Sort-Object Name -Descending)
if ($old.Count -gt $KeepN) {
    foreach ($o in @($old | Select-Object -Skip $KeepN)) {
        Remove-Item -LiteralPath $o.FullName -Recurse -Force
        Write-Host ('已删除过期备份：{0}' -f $o.Name)
    }
}

# ---- 5. 汇总 ----
Write-Host ''
Write-Host ('备份完成 → {0}' -f $dest)
Write-Host ('包含：{0}' -f ($copied -join '、'))
Write-Host '3-2-1 提醒：GitHub 远程=1 份异地；本备份=第 2 份；建议再拷 1 份到另一处（如第二台电脑/U盘/NAS），共 3 份。'
