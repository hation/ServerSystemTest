# 手动 IPMI 优先开关 + 修改工具展示 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增「优先使用 ipmitool」手动开关（关闭=当前兜底逻辑，开启=优先走 IPMI），并在查看页/修改页展示当前将使用的修改工具（ipmitool / redfish / 其他）。

**Architecture:** 脚本侧 3 处小改（param `-IpmiPreferred`、`$needIpmi` 加 `-or`、mode 计算 FruWriteMode 优先），回退 Web 天然成立。GUI 侧 `IpmiOptions` 加 `Preferred` 字段并持久化，IPMI 配置卡加勾选，MetaText/EditMetaText 追加「修改工具」标签（Core 静态映射）。展示以 result.mode 为准（脚本实际生效通道）。

**Tech Stack:** PowerShell 5.1（H3C-FRU.ps1）+ C# .NET 8 WPF（FruArgsBuilder / IpmiOptionsStore / ResultParser / MainWindow）+ xUnit 单测 + 自制 Assert 测试（test-fru-ipmi.ps1）。

**Spec:** `docs/superpowers/specs/2026-12-08-h3c-fru-gui-ipmi-preferred-design.md`

## Global Constraints

- 脚本业务逻辑核心不重写、纯增量；不带新参数行为不变。
- `-IpmiPreferred` 与 `-NoIpmi` 同时出现 → NoIpmi 优先（`(-not $NoIpmi)` 门控整个表达式）。
- 优先而非强制：IPMI 初始化失败且会话成功（Web/Redfish）→ 回退原通道，不 throw。
- IPMI 下 configuration_model 仍只读（writable 12 键）；不新增字段能力。
- fields 展示过滤保持 v1.2.0 现状（纯 IPMI `FruAuthMode=$null` 隐藏 configuration_model）。
- 版本 VERSION 1.2.0 → 1.3.0；重打双 zip；部署 `C:\h3c-fru-gui`。
- 提交纪律：只 add 本任务文件；工作区有并发会话未提交改动（tests/ 下多个 ps1、docs/ 两手册、gui/ 部分文件），不卷入。

## Review Focus

- 开关关闭（默认）→ 行为与 v1.2.0 完全一致（Legacy Web 13 键、兜底照旧）。
- 开关开启 + Legacy（Web 可用）+ IPMI 成功 → mode='Ipmi'、writable/fields 12、Set 走 IPMI。
- 开关开启 + IPMI 初始化失败（会话成功）→ 回退 Web/Redfish，mode 显示 'Web'/'Redfish'，不 throw。
- 开关开启 + `-NoIpmi` → NoIpmi 优先，mode='Web'、writable 13。
- GUI 展示映射：Ipmi→ipmitool / Web→HDM Web 接口 / Redfish→Redfish / RedfishBmc→Redfish（仅资产标签）/ 空→未知。
- `IpmiOptions.Preferred` 持久化 round-trip；默认 false。
- `IpmiArgs`：Enabled=false（-NoIpmi）时不追加 `-IpmiPreferred`；Enabled=true 且 Preferred 时追加。
- 查看页与修改页两处展示一致。

---

### Task 1: 脚本侧——`-IpmiPreferred` 参数 + mode 优先级

**Files:**
- Modify: `scripts/H3C-FRU.ps1`（param 块 L31-53；`$needIpmi` L249；`New-FruResultBody` mode 约 L148-158）
- Modify: `tests/test-fru-ipmi.ps1`（新增 7d/7e）

**Interfaces:**
- Consumes: 既有 `$needIpmi` / `$sessionError` / `Initialize-IpmiFruSession`（v1.2.0 已具备）。
- Produces: 参数 `-IpmiPreferred`（switch）；mode 在 `FruWriteMode='Ipmi'` 时优先显示 'Ipmi'。

- [ ] **Step 1: 更新 test-fru-ipmi.ps1 新增用例（先红）**

在 7c 之后、文件末尾 `Write-Output 'ALL TESTS PASSED...'` 之前追加：

```powershell
# ==== 7d. Legacy（Web 可用）+ -IpmiPreferred → 优先走 IPMI ====
$tempDir7d = New-TempDir
$statePath7d = Join-Path $tempDir7d 'ipmi-state.json'
$outDir7d = Join-Path $env:TEMP ('fru-ipmi-pref-show-' + [guid]::NewGuid().ToString('N'))
$outDir7dSet = Join-Path $env:TEMP ('fru-ipmi-pref-set-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic   # Legacy /api/fru，Web 可用
$env:MOCK_IPMI_STATE = $statePath7d
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiPreferred', '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7d)
    Assert-Equal $r.ExitCode 0 -Msg "IpmiPreferred Show 应成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7d 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'Ipmi' -Msg "IpmiPreferred Show result.mode 应为 Ipmi（实际：$($result.mode)）"
    Assert-Equal (@($result.writable).Count) 12 -Msg "IpmiPreferred Show writable 应为 12 键（实际：$( @($result.writable).Count )）"
    Assert-Equal (@($result.fields).Count) 12 -Msg "IpmiPreferred Show fields 应为 12 项（实际：$( @($result.fields).Count )）"
    $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                             '-Set', 'product_name=PREF-IPMI', '-Force', '-Yes', '-OutDir', $outDir7dSet,
                             '-IpmiPreferred', '-IpmiTool', $script:mockCmd)
    Assert-Equal $r2.ExitCode 0 -Msg "IpmiPreferred Set 应成功（输出：$($r2.Output)）"
    $state7d = Read-MockIpmiState -Path $statePath7d
    Assert-Equal $state7d.fields.product_name 'PREF-IPMI' -Msg 'IpmiPreferred Set 后 mock 状态 product_name 应已变化'
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7d, $outDir7dSet -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7d -ErrorAction SilentlyContinue
}

# ==== 7e. Legacy + -IpmiPreferred -NoIpmi → NoIpmi 优先，走 Web ====
$tempDir7e = New-TempDir
$outDir7e = Join-Path $env:TEMP ('fru-ipmi-pref-nono-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiPreferred', '-NoIpmi', '-Yes', '-OutDir', $outDir7e)
    Assert-Equal $r.ExitCode 0 -Msg "IpmiPreferred + -NoIpmi Show 应成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7e 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'Web' -Msg "IpmiPreferred + -NoIpmi result.mode 应为 Web（实际：$($result.mode)）"
    Assert-Equal (@($result.writable).Count) 13 -Msg "IpmiPreferred + -NoIpmi writable 应为 13 键（实际：$( @($result.writable).Count )）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7e -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7e -ErrorAction SilentlyContinue
}
```

注意：`Start-Mock -AuthMode Basic` 是 Legacy mock（同 contract 第 5 段）；`$script:mockCmd` 为该文件既有变量；`Read-MockIpmiState` 既有。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1`
Expected: FAIL（7d 因 `-IpmiPreferred` 未定义被拒绝或 mode 非 Ipmi；7e 同理）。

- [ ] **Step 3: 实现脚本改动**

`scripts/H3C-FRU.ps1`：
1. param 块（L50 `[switch]$NoIpmi` 之后）加 `[switch]$IpmiPreferred,`。
2. `$needIpmi`（L249）改为：
```powershell
$needIpmi = (-not $NoIpmi) -and ($IpmiPreferred -or $script:FruAuthMode -eq 'RedfishBmc' -or $null -ne $sessionError)
```
3. `New-FruResultBody` 的 mode 计算（约 L148-153）改为 FruWriteMode 优先：
```powershell
    $mode = $null
    if ($script:FruWriteMode -eq 'Ipmi') { $mode = 'Ipmi' }
    elseif ($null -ne $script:FruAuthMode) { $mode = [string]$script:FruAuthMode }
    $vendor = $null
    if ($null -ne $script:BmcVendor) { $vendor = [string]$script:BmcVendor }
```
（原逻辑保留 vendor 部分不变；仅 mode 分支重排。）

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1`
Expected: PASS（7d/7e + 既有用例）。再回归 `tests/test-fru-contract.ps1`（第 5 段 Legacy Show mode=Web 不受影响）应 PASS。

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/scripts/H3C-FRU.ps1 h3c-bios-config/tests/test-fru-ipmi.ps1
git commit -m "feat(fru): 新增 -IpmiPreferred 优先走 IPMI，mode 按 FruWriteMode 优先显示"
```

---

### Task 2: GUI 侧——开关 + 持久化 + 修改工具展示

**Files:**
- Modify: `gui/src/H3CFruGui.Core/FruArgsBuilder.cs`（IpmiOptions L6；IpmiArgs L130-140）
- Modify: `gui/src/H3CFruGui.Core/IpmiOptionsStore.cs`（Load L19-36；Save L39-45）
- Modify: `gui/src/H3CFruGui.Core/ResultParser.cs`（FruResult 加 `ToolLabel` 静态方法，或独立静态类 `FruToolLabel`）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml`（IPMI 卡 L78-95 加 `PreferredIpmiCheck`）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs`（LoadHostsAndIpmi L112-122；TryCollectConnection L280-318；ParseShowResult L343-364；RenderFields L744-757）
- Modify: `gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs`、`IpmiOptionsStoreTests.cs`（新增用例）

**Interfaces:**
- Consumes: `FruResult.Mode`（ResultParser 已解析）；`IpmiOptions`（Task 1 无关，独立）。
- Produces: `IpmiOptions.Preferred`；`IpmiArgs` 在 Enabled+Preferred 时追加 `-IpmiPreferred`；`FruResult.ToolLabel(string mode)` → 友好标签。

- [ ] **Step 1: 更新单元测试（先红）**

`gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs`：
- `IpmiArgs_PreferredAppendsFlagWhenEnabled`：`IpmiArgs(new IpmiOptions("t", null, null, 623, Enabled: true, Preferred: true))` 含 `-IpmiPreferred`；`Preferred: false`（默认）不含。
- `IpmiArgs_PreferredIgnoredWhenDisabled`：`new IpmiOptions("t", null, null, 623, Enabled: false, Preferred: true)` → 仅 `-NoIpmi`，无 `-IpmiPreferred`。
- `Show_WithPreferredIpmi`：`Show(..., ipmi: new IpmiOptions("t", null, null, 623, Enabled: true, Preferred: true))` 含 `-IpmiPreferred`。

`gui/tests/H3CFruGui.Tests/IpmiOptionsStoreTests.cs`：
- RoundTrip 补 `Preferred` 字段；`Load_MissingDefaults` 补 `Assert.False(loaded.Preferred)`。

新增映射测试（`FruResultTests.cs` 或并入现有）：`FruResult.ToolLabel` 五个分支断言（Ipmi→"ipmitool"、Web→"HDM Web 接口"、Redfish→"Redfish"、RedfishBmc→"Redfish（仅资产标签）"、空→"未知"）。

- [ ] **Step 2: 运行确认失败**

Run: `dotnet test`（cwd `h3c-bios-config/gui`）
Expected: FAIL（`Preferred` 不存在 → 编译错误或断言失败）。

- [ ] **Step 3: 实现改动**

1. `FruArgsBuilder.cs`：
   - `public record IpmiOptions(string? Tool, string? User, string? Pass, int Port = 623, bool Enabled = true, bool Preferred = false)`
   - `IpmiArgs`：`if (ipmi.Enabled) { …既有…; if (ipmi.Preferred) { a.Add("-IpmiPreferred"); } }`（放在 `-IpmiPort` 之后）。
2. `IpmiOptionsStore.cs`：Load 构造处 `Preferred: GetBool("Preferred") ?? false`；Save `$body["Preferred"] = $ipmi.Preferred;`。
3. `ResultParser.cs`（或 `FruResult` 内）：
```csharp
public static string ToolLabel(string? mode) => mode switch
{
    "Ipmi" => "ipmitool",
    "Web" => "HDM Web 接口",
    "Redfish" => "Redfish",
    "RedfishBmc" => "Redfish（仅资产标签）",
    _ => "未知",
};
```
4. `MainWindow.xaml`：IPMI 配置卡 `EnableIpmiCheck` 之后加：
```xml
<hc:CheckBox x:Name="PreferredIpmiCheck" Content="优先使用 ipmitool" Margin="{StaticResource Spacing.XS}" VerticalContentAlignment="Center"/>
```
（布局随卡内横向排列，具体 xaml 结构以现有控件链为准，保持同类 Margin/对齐。）
5. `MainWindow.xaml.cs`：
   - `LoadHostsAndIpmi`：`PreferredIpmiCheck.IsChecked = ipmi.Preferred;`
   - `TryCollectConnection`：`new IpmiOptions(Tool, null, null, Port, Enabled: EnableIpmiCheck.IsChecked == true, Preferred: PreferredIpmiCheck.IsChecked == true)`
   - `ParseShowResult` 成功分支 `MetaText`：`$"{...} 修改工具：{FruResult.ToolLabel(result.Mode)}"`
   - `RenderFields` 的 `EditMetaText`：同追加。

- [ ] **Step 4: 运行确认通过**

Run: `dotnet build`（0 错误）→ `dotnet test`（全绿）——cwd `h3c-bios-config/gui`

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/gui/src/H3CFruGui.Core/FruArgsBuilder.cs h3c-bios-config/gui/src/H3CFruGui.Core/IpmiOptionsStore.cs h3c-bios-config/gui/src/H3CFruGui.Core/ResultParser.cs h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/IpmiOptionsStoreTests.cs
git commit -m "feat(fru-gui): 手动 IPMI 优先开关 + 当前修改工具展示"
```
（若 `MainWindow.xaml(.cs)` 有并发会话未提交 hunk，用 `git diff --output` + `git apply --cached` 只暂存本次 hunk，不整文件 add；`FruResultTests.cs` 若新建则加入 add 列表。）

---

### Task 3: 版本 / 文档 / 打包 / 部署 / 整体验证

**Files:**
- Modify: `gui/VERSION`（1.2.0 → 1.3.0）
- Modify: `docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md`（-IpmiPreferred 说明）
- 产物：双 zip；部署 `C:\h3c-fru-gui`

**Interfaces:**
- Consumes: Task 1-2 全部改动；`gui/pack-gui.ps1`。

- [ ] **Step 1: 版本与文档**

`gui/VERSION` → `1.3.0`。两本手册：
- 命令版：FRU 节⑧参数表（约 L177）、契约参数表（约 L309）加 `-IpmiPreferred` 行：`优先尝试初始化 IPMI 写入通道（即使 Web/Redfish 可用也先试）；初始化失败自动回退 Web/Redfish；与 -NoIpmi 同时出现时 -NoIpmi 优先`。GUI 章节 IPMI 配置卡描述加「优先使用 ipmitool」勾选与「修改工具」展示说明。
- 详细版：4.8 节参数表与示例同步；v1.3.0 变更说明。
- 注意两手册含并发会话「十、测试运行」章节，只改自己段落，不整文件重写。

- [ ] **Step 2: 全量自动化验证（记录真实输出）**

Run（cwd `h3c-bios-config`）：
- `dotnet build`（gui/）→ 0 错误
- `dotnet test`（gui/）→ 全绿
- `tests/test-fru-ipmi.ps1` → PASS（含 7d/7e）
- `tests/test-fru-contract.ps1` → PASS
- `tests/test-session-cache-script.ps1` → PASS（端口空闲则全绿）
Expected: 全部通过。端口冲突用 `$env:H3C_TEST_PORT` 换端口并写明。

- [ ] **Step 3: 打包**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File gui/pack-gui.ps1`
Expected: 双 zip 内容一致、必备文件齐全、`==> 版本：1.3.0`。

- [ ] **Step 4: 部署到 C:\h3c-fru-gui**

旧目录备份 `C:\h3c-fru-gui.bak-<ts>`；解压覆盖；验证 exe LastWriteTime、5 个 ps1 就位、`H3C-FRU.ps1` 含 `IpmiPreferred`、exe 内含新开关（启动验证或文件校验）。不启动 GUI。

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/gui/VERSION h3c-bios-config/docs/使用手册-命令版.md h3c-bios-config/docs/使用手册-详细讲解版.md
git commit -m "chore: v1.3.0 手动 IPMI 优先开关与修改工具展示，文档同步"
```

- [ ] **Step 6: 整体复查 + 交付记录**

整支复查（新 reviewer）：脚本/GUI 改动与设计一致、Review Focus 七条有测试、无回归。交付记录 `docs/superpowers/notes/2026-12-08-h3c-fru-gui-ipmi-preferred.md`（含：开关语义——优先非强制、NoIpmi 优先、失败回退；展示映射；实机验证项待办：Web 可用机器开开关走 IPMI、关闭回兜底、NoIpmi 禁用不变）。
