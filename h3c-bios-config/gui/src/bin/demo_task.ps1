# demo_task.ps1 — 模板演示任务：展示 GUI <-> ps1 契约约定
# 约定（新项目脚本必须遵守，GUI 依赖这些）：
#   1) 所有交互提示必须受 -Yes 门控（GUI 恒传 -Yes，否则 GUI 调脚本会卡死在 Read-Host）
#   2) [Console]::OutputEncoding = UTF8（否则 GUI 日志中文乱码）
#   3) 进度可观测：在 out\<Batch>\ 写 stepN.done 标记文件（GUI 扫标记算进度，不解析 stdout）
#   4) 退出码：0 = 正常走完（≠ 全部通过，结论以结果文件为准）；非 0 = 异常/中止
param(
    [string]$Param = "demo",
    [string]$Batch = ("D" + (Get-Date -Format "yyyyMMdd_HHmmss")),
    [switch]$Yes,
    [switch]$DryRun,
    [string]$OutDir = ""   # GUI 传入绝对输出目录；缺省 = 脚本目录 out\<Batch>
)
[Console]::OutputEncoding = [Text.Encoding]::UTF8

if ($DryRun) {
    Write-Host "[DryRun] 参数=$Param 批次=$Batch"
    Write-Host "[DryRun] 将执行 3 步（本模式只预览，不落盘）"
    exit 0
}

# 交互提示必须受 -Yes 门控：GUI 场景恒传 -Yes，不会走到这里
if (-not $Yes) {
    $ans = Read-Host "确认执行吗？(y/n)"
    if ($ans -ne "y") { Write-Host "已取消"; exit 1 }
}

if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot "out\$Batch" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Write-Host "批次: $Batch  参数: $Param"
for ($i = 1; $i -le 3; $i++) {
    Start-Sleep -Milliseconds 800
    Write-Host "步骤 $i/3 完成"
    Set-Content -Path (Join-Path $OutDir "step$i.done") -Value (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
}
Write-Host "全部完成 → $OutDir"
