# tests/test-verdict.ps1
# Task 6 测试：Get-Verdict 纯函数（只读判定，不依赖 HTTP）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-verdict.ps1
#
# 判定语义（设计 4.8）：
#   通过            = 当前值 = 目标值（大小写不敏感）
#   已提交待重启    = 当前值≠目标值，但待生效值（Pending）= 目标值
#   不符合          = 当前值与待生效值均≠目标值
#   查询失败        = 当前值为 $null（字段不存在 / 资源不可读）
# 需确认 / 不适用 由业务脚本按上下文判定，不放入 Get-Verdict。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

if (-not (Get-Command Get-Verdict -ErrorAction SilentlyContinue)) {
    Write-Output 'RED: Get-Verdict 未定义（lib 尚未实现）——预期失败'
    exit 1
}

# ==== 1. 通过：当前值 = 目标值 ====
Assert-Equal (Get-Verdict -Current 'Enabled' -Pending 'Enabled' -Target 'Enabled') '通过' -Msg '当前=目标 → 通过'

# ==== 2. 已提交待重启：当前≠目标，待生效=目标 ====
Assert-Equal (Get-Verdict -Current 'Disabled' -Pending 'Enabled' -Target 'Enabled') '已提交待重启' -Msg '当前≠目标且待生效=目标 → 已提交待重启'

# ==== 3. 不符合：当前与待生效均≠目标 ====
Assert-Equal (Get-Verdict -Current 'Disabled' -Pending 'Disabled' -Target 'Enabled') '不符合' -Msg '当前与待生效均≠目标 → 不符合'
Assert-Equal (Get-Verdict -Current 'Auto' -Pending $null -Target 'Enabled') '不符合' -Msg '无待生效值且当前≠目标 → 不符合'

# ==== 4. 查询失败：当前值为 $null（字段缺失 / 资源不可读）===
Assert-Equal (Get-Verdict -Current $null -Pending 'Enabled' -Target 'Enabled') '查询失败' -Msg '当前值 $null → 查询失败'
Assert-Equal (Get-Verdict -Current $null -Pending $null -Target 'Enabled') '查询失败' -Msg '当前值与待生效值均 $null → 查询失败'

# ==== 5. 大小写不敏感 ====
Assert-Equal (Get-Verdict -Current 'enabled' -Pending 'ENABLED' -Target 'Enabled') '通过' -Msg '大小写不敏感（current=target 不同大小写）'
Assert-Equal (Get-Verdict -Current 'disabled' -Pending 'Enabled' -Target 'ENABLED') '已提交待重启' -Msg '大小写不敏感（pending=target 不同大小写）'
Assert-Equal (Get-Verdict -Current 'DISABLED' -Pending 'disabled' -Target 'Enabled') '不符合' -Msg '大小写不敏感（均≠目标）'

Write-Output 'PASS: test-verdict.ps1 全部通过'
