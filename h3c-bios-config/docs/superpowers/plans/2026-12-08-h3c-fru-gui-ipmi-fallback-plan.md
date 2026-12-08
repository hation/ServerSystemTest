# IPMI 通道扩展为通用兜底 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 IPMI FRU 写入通道从「仅中科可控 Xorcore」扩展为「现有 FRU 修改通道不可用（RedfishBmc 或会话失败）时通用兜底」，纯 IPMI 可独立读 12 字段并写，H3C Legacy Web 路径不变。

**Architecture:** 脚本侧纯增量。主流程把 `Connect-FruSession` 包 try/catch 记录 `$sessionError`；IPMI 启用条件从 `BmcVendor -eq 'Xorcore'` 改为「非 `-NoIpmi` 且（`FruAuthMode -eq 'RedfishBmc'` 或会话失败）」；`Get-FruInfo` 增加纯 IPMI 分支复用 `Merge-IpmiFruValues -Fru $null`。GUI 零改动（可编辑字段集由 `result.writable` 驱动）。

**Tech Stack:** PowerShell 5.1（H3C-FRU.ps1 / H3C-Redfish-Lib.ps1 / H3C-IpmiFru.ps1）+ C# .NET 8 WPF（零改动）+ 自制 Assert 测试（test-fru-ipmi.ps1 等）。

**Spec:** `docs/superpowers/specs/2026-12-08-h3c-fru-gui-ipmi-fallback-design.md`

## Global Constraints

- 脚本业务逻辑核心不重写、纯增量；不带新参数行为不变（GUI 契约参数 `-Yes/-OutDir/-BackupFile/-NoIpmi` 除外）。
- IPMI 兜底范围仅限 `Connect-FruSession` 失败（设备可达但 FRU 通道不可用），**不**兜底 `Connect-HDM` 失败（凭据/网络问题，IPMI 同凭据同样失败）。
- H3C Legacy（Web/Redfish 模式，13 字段可写）**不**启用 IPMI，行为与 v1.1.2 完全一致。
- IPMI 模式下 configuration_model 仍只读（12 字段），不新增字段能力。
- `Get-FruInfo` 纯 IPMI 分支复用 `Merge-IpmiFruValues -Fru $null`，不新建函数。
- 版本 VERSION 1.1.2 → 1.2.0；重打双 zip；部署 `C:\h3c-fru-gui`。
- 提交纪律：只 add 本任务文件；工作区有并发会话未提交改动（tests/ 下多个 ps1、gui/ 部分文件），不卷入。

## Review Focus

- H3C Web/Redfish 机器（Legacy mock）不带 `-NoIpmi` → 不启用 IPMI，writable 仍 13 键，行为与 v1.1.2 一致。
- Xorcore（Bmc mock）行为不变：RedfishBmc → IPMI 12 键；`-NoIpmi` → 仅 asset_tag 可写。
- BmcMalformed（无可用会话）+ ipmitool → 兜底成功，Show 12 字段、Set 走 IPMI 写、mode 显示 Ipmi。
- BmcMalformed + 无 ipmitool（`-NoIpmi` 或 Resolve 失败）→ 抛回原 FRU 会话错误，exit 1。
- `Connect-FruSession` 失败 + IPMI 初始化失败 → 错误消息必须保留原会话错误（不吞错）。
- 纯 IPMI `Get-FruInfo -DeviceId 0` 返回单对象、`-DeviceId 1` throw；`@()` 收集为数组兼容调用方。
- `-RestoreImage` 在纯 IPMI 兜底成功后可执行（`FruWriteMode='Ipmi'`）；文案泛化。
- result.json 的 mode 在纯 IPMI 时显示 'Ipmi'；writable 12 键；fields 12 项。

---

### Task 1: 脚本侧——主流程兜底 + Get-FruInfo 纯 IPMI 分支 + 文案泛化

**Files:**
- Modify: `scripts/H3C-FRU.ps1`（主流程 L209-249 区域；RestoreImage 文案 L255；只读限制提示约 L381-390；New-FruResultBody 的 mode 显示约 L150）
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`Get-FruInfo` 开头加纯 IPMI 分支，约 L2370-2394）
- Modify: `tests/test-fru-ipmi.ps1`（新增 2 用例 + 回归）

**Interfaces:**
- Consumes: `Initialize-IpmiFruSession`（成功置 `$script:FruWriteMode='Ipmi'`）、`Merge-IpmiFruValues -Fru $null`、`Get-FruWritableKeys`（Ipmi→12 键）、`$script:FruAuthMode`。
- Produces: 主流程新增局部 `$sessionError`（Connect-FruSession 失败消息）；纯 IPMI 数据源可经 `Get-FruInfo` 读 12 字段。

- [ ] **Step 1: 更新 test-fru-ipmi.ps1 新增用例（先红）**

`tests/test-fru-ipmi.ps1` 在第 7 节（入口脚本子进程）附近新增两段：

```powershell
# ==== 7b. 无可用 FRU 会话（BmcMalformed）+ IPMI 兜底 ====
$tempDir7b = New-TempDir
$backupDir7b = Join-Path $tempDir7b 'backups'
$statePath7b = Join-Path $tempDir7b 'ipmi-state.json'
Start-Mock -FruGen BmcMalformed
$env:MOCK_IPMI_STATE = $statePath7b
$outDir7b = Join-Path $env:TEMP ('fru-ipmi-fb-show-' + [guid]::NewGuid().ToString('N'))
$outDir7bSet = Join-Path $env:TEMP ('fru-ipmi-fb-set-' + [guid]::NewGuid().ToString('N'))
try {
    # Show：兜底成功 → 12 字段、writable 12 键、mode=Ipmi
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7b)
    Assert-Equal $r.ExitCode 0 -Msg "BmcMalformed Show 应兜底成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7b 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true -Msg '兜底 Show result.success'
    Assert-Equal (@($result.writable).Count) 12 -Msg "兜底 Show writable 应为 12 键（实际：$( @($result.writable).Count )）"
    Assert-Equal (@($result.fields).Count) 12 -Msg "兜底 Show fields 应为 12 项（实际：$( @($result.fields).Count )）"
    # Set：兜底成功 → IPMI 写
    $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                             '-Set', 'product_name=IPMI-ONLY', '-Force', '-Yes', '-OutDir', $outDir7bSet,
                             '-IpmiTool', $script:mockCmd)
    Assert-Equal $r2.ExitCode 0 -Msg "BmcMalformed Set 应兜底写成功（输出：$($r2.Output)）"
    $state7b = Read-MockIpmiState -Path $statePath7b
    Assert-Equal $state7b.fields.product_name 'IPMI-ONLY' -Msg '兜底 Set 后 mock 状态 product_name 应已变化'
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7b, $outDir7bSet -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7b -ErrorAction SilentlyContinue
}

# ==== 7c. 无可用 FRU 会话 + 无 IPMI（-NoIpmi）→ 保持原报错 exit 1 ====
$tempDir7c = New-TempDir
$outDir7c = Join-Path $env:TEMP ('fru-ipmi-fb-nono-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen BmcMalformed
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-NoIpmi', '-Yes', '-OutDir', $outDir7c)
    Assert-Equal $r.ExitCode 1 -Msg "BmcMalformed + -NoIpmi 应保持报错 exit 1（输出：$($r.Output)）"
    Assert-Equal ($r.Output -match '网页登录失败|FRU') $true -Msg "BmcMalformed + -NoIpmi 输出应含原 FRU 会话错误（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7c 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $false -Msg '-NoIpmi 兜底失败 result.success 应为 false'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7c -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7c -ErrorAction SilentlyContinue
}
```

注意：`BmcMalformed` mock 下 `Connect-HDM` 应成功（Systems/1 存在、凭据 OK），`Connect-FruSession` 的 Legacy 分支网页登录失败 → `/api/fru` 404 → FruInfo 探测 200 但结构不可用 → throw——正是兜底触发点。`Invoke-FruScript` 为该测试文件既有辅助函数；`Read-MockIpmiState` 既有。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1`
Expected: FAIL（7b Show 无法兜底 → exit 1 或 writable 非 12；7c 行为可能已近似但需确认）。

- [ ] **Step 3: 实现脚本改动**

`scripts/H3C-FRU.ps1`：

1. 主流程（L209-249 区域）：
   - `Connect-FruSession` 调用包 try/catch，失败记 `$sessionError = $_.Exception.Message`，不立即抛。
   - 品牌/登录提示后，IPMI 启用改为：
   ```powershell
   # 3.5 IPMI FRU 写入通道（通用兜底）：RedfishBmc（仅资产标签可写）或 FRU 会话失败时启用；
   # H3C Legacy（Web/Redfish，13 字段可写）不启用；找不到 ipmitool 或初始化失败时，
   # 会话失败场景抛回原错误，RedfishBmc 场景保持只读降级展示。
   $needIpmi = (-not $NoIpmi) -and ($script:FruAuthMode -eq 'RedfishBmc' -or $null -ne $sessionError)
   if ($needIpmi) {
       $ipmiAddress = Get-IpmiAddressFromBase -Base $Base
       $ipmiUser = if ($optIpmiUser) { $optIpmiUser } else { $User }
       $ipmiPass = if ($optIpmiPass) { $optIpmiPass } else { $Pass }
       $ipmiToolPath = Resolve-IpmiToolPath -Explicit $optIpmiTool
       if (-not $ipmiToolPath) {
           if ($null -ne $sessionError) { throw $sessionError }
           if (-not $Json) {
               Write-Host '未找到 ipmitool：FRU 字段将以只读方式展示；如需修改非资产标签字段，请用 -IpmiTool 指定 ipmitool.exe 或设置环境变量 H3C_IPMITOOL' -ForegroundColor Yellow
           }
       } else {
           try {
               Initialize-IpmiFruSession -Tool $ipmiToolPath -Address $ipmiAddress -Port $optIpmiPort -User $ipmiUser -Pass $ipmiPass -BackupDir $BackupDir
               if (-not $Json) { Write-Host '已启用 IPMI FRU 写入通道（ipmitool）' }
           } catch {
               if ($null -ne $sessionError) { throw $sessionError }
               if (-not $Json) {
                   Write-Host ("IPMI FRU 通道初始化失败：{0}；将以只读方式展示" -f $_.Exception.Message) -ForegroundColor Yellow
               }
           }
       }
   }
   if ($null -ne $sessionError -and $script:FruWriteMode -ne 'Ipmi') {
       throw $sessionError   # 会话失败且 IPMI 兜底未成功 → 还原原错误
   }
   ```
   关键：初始化成功（`FruWriteMode='Ipmi'`）后 `$sessionError` 被忽略（继续流程）；失败时抛回原错误。
2. `-RestoreImage` 文案（L255）泛化（见 Spec §5.1）。
3. 只读限制提示（约 L381-390）泛化 Xorcore 文案。
4. `New-FruResultBody`（约 L148-158）：`$mode` 计算处加：
   ```powershell
   if ($null -eq $script:FruAuthMode -and $script:FruWriteMode -eq 'Ipmi') { $mode = 'Ipmi' }
   ```

`scripts/H3C-Redfish-Lib.ps1` `Get-FruInfo`（L2370-2394）开头：
```powershell
function Get-FruInfo {
    param([int]$DeviceId = -1)
    # 纯 IPMI 会话（FRU 会话失败后的 IPMI 兜底）：无 Redfish 数据源，从 EEPROM 读 12 字段
    if ($script:FruWriteMode -eq 'Ipmi' -and $script:FruAuthMode -ne 'RedfishBmc') {
        $one = Merge-IpmiFruValues -Fru $null
        if ($DeviceId -ge 0 -and $DeviceId -ne 0) { throw "未找到设备 ID 为 $DeviceId 的 FRU" }
        return $one
    }
    if ($script:FruAuthMode -eq 'RedfishBmc') { …原逻辑不变… }
    …
}
```

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1`
Expected: PASS（7b/7c + 既有用例全绿）。再回归 `tests/test-fru-contract.ps1`（Legacy 13 键、Web 模式不变）应 PASS。

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/scripts/H3C-FRU.ps1 h3c-bios-config/scripts/H3C-Redfish-Lib.ps1 h3c-bios-config/tests/test-fru-ipmi.ps1
git commit -m "feat(fru): IPMI 写入通道扩展为通用兜底（RedfishBmc/会话失败启用）"
```

---

### Task 2: GUI 零改动验证 + 文档 + 版本 + 打包部署 + 整体验证

**Files:**
- Modify: `gui/VERSION`（1.1.2 → 1.2.0）
- Modify: `docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md`（「仅中科可控」表述泛化）
- 产物：`dist/h3c-fru-gui.zip`、`dist/h3c-fru-gui-v1.2.0.zip`；部署 `C:\h3c-fru-gui`

**Interfaces:**
- Consumes: Task 1 全部改动；`gui/pack-gui.ps1`（读 VERSION）。

- [ ] **Step 1: 版本与文档**

`gui/VERSION` → `1.2.0`。两本手册中：
- 「仅中科可控设备且找到 ipmitool 时可用」→ 「设备支持 IPMI（几乎所有服务器 BMC 都支持）且找到 ipmitool 时可用；当 HDM 网页/Redfish 无法修改 FRU 时自动兜底走 IPMI」
- 命令版 GUI 章节 IPMI 配置、详细讲解版 FRU 节 IPMI 通道说明同步；增补「兜底场景」一句话（H3C 旧固件网页登录失败 / 未知品牌设备，有 ipmitool 即可读写 12 字段）。

- [ ] **Step 2: 全量自动化验证（记录真实输出）**

Run（cwd `h3c-bios-config`）：
- `dotnet build`（gui/）→ 0 错误（GUI 零改动，应无差异）
- `dotnet test`（gui/）→ 全绿（回归）
- `tests/test-fru-ipmi.ps1` → PASS（含新用例）
- `tests/test-fru-contract.ps1` → PASS
- `tests/test-session-cache-script.ps1` → PASS（端口空闲则全绿）
Expected: 全部通过。端口冲突用 `$env:H3C_TEST_PORT` 换端口并写明。

- [ ] **Step 3: 打包**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File gui/pack-gui.ps1`
Expected: 双 zip 内容一致、必备文件齐全、`==> 版本：1.2.0`。

- [ ] **Step 4: 部署到 C:\h3c-fru-gui**

旧目录备份 `C:\h3c-fru-gui.bak-<ts>`；解压覆盖；验证 exe LastWriteTime、5 个 ps1 就位、`H3C-FRU.ps1` 含「通用兜底」相关字样、`H3C-Redfish-Lib.ps1` 含纯 IPMI 分支。不启动 GUI。

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/gui/VERSION h3c-bios-config/docs/使用手册-命令版.md h3c-bios-config/docs/使用手册-详细讲解版.md
git commit -m "chore: v1.2.0 IPMI 通道通用兜底，文档同步"
```

- [ ] **Step 6: 整体复查 + 交付记录**

整支复查（新 reviewer）：脚本改动与设计一致、Review Focus 六条有测试、无回归。交付记录 `docs/superpowers/notes/2026-12-08-h3c-fru-gui-ipmi-fallback.md`（含：兜底范围界定——仅 FRU 会话失败、不兜底凭据/网络；H3C Web 不受影响；实机验证项待办：H3C 旧固件/未知品牌 IPMI 兜底读写、Xorcore 不变、Legacy 不变）。
