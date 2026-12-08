# H3C-FRU-Gui 设计文档（手动 IPMI 优先开关 + 当前修改工具展示）

> 日期：2026-12-08
> 主题：新增「优先使用 ipmitool」手动开关（关闭=当前兜底逻辑，开启=优先走 IPMI）；展示当前将使用的修改工具（ipmitool / redfish / 其他）
> 前置：v1.2.0 已交付（IPMI 通道通用兜底）
> 流程：tool-gui-builder + superpowers 工作流

---

## 1. 意图与背景（Why）

v1.2.0 已把 IPMI 通道扩展为通用兜底（RedfishBmc 或 FRU 会话失败时自动启用）。但兜底是「最后手段」——现场希望对部分机器**手动指定优先走 ipmitool**（即使 H3C Web/Redfish 可用也先用 IPMI），由使用者自行决定；同时希望界面上能看到**当前实际生效的修改工具**（ipmitool / redfish / 其他），避免误判写入通道。

## 2. 目标 / 非目标 / 反目标

**目标**
- GUI「IPMI 配置」卡新增勾选「优先使用 ipmitool」：关闭 → 现有兜底逻辑（默认）；开启 → 脚本 `-IpmiPreferred`，即使 Web/Redfish 可用也优先初始化 IPMI，成功则读写 12 字段。
- 脚本新增 `-IpmiPreferred` 参数：`$needIpmi` 条件加 `-or $IpmiPreferred`；IPMI 初始化失败且会话成功（Web/Redfish）→ 不 throw，回退原通道（`$sessionError=$null` 时既有守卫天然不触发）。
- result.json 的 `mode` 在 `FruWriteMode='Ipmi'` 时**优先**显示 `'Ipmi'`（现逻辑只在 `FruAuthMode` 为 null 时显示 Ipmi，Web+IpmiPreferred 场景会误显 Web）。
- 查看页 `MetaText` 与修改页 `EditMetaText` 追加「修改工具：<标签>」；标签映射：`Ipmi→ipmitool / Web→HDM Web 接口 / Redfish→Redfish / RedfishBmc→Redfish（仅资产标签）/ 其他或空→未知`。
- 开关持久化到 `ipmi.json`（`IpmiOptions.Preferred`，默认 false）；参数拼装 `IpmiArgs` 在 `Enabled=true` 且 `Preferred=true` 时追加单 token `-IpmiPreferred`。
- 文档同步（命令版 / 详细讲解版）；版本 1.2.0 → **1.3.0**（新增功能）；重打双 zip；部署 C:\h3c-fru-gui。

**非目标**
- 不改变 `-NoIpmi` 语义：`IpmiPreferred` 与 `-NoIpmi` 同时出现时 **NoIpmi 优先**（`(-not $NoIpmi)` 门控整个表达式，与现状一致）。
- 不新增字段能力（IPMI 下 configuration_model 仍只读、writable 12 键）。
- 不迁移/不重写兜底逻辑；fields 展示过滤保持 v1.2.0 现状（纯 IPMI `FruAuthMode=$null` 时隐藏 configuration_model；**IpmiPreferred+Web 场景 fields 与 writable 同为 12**，可编辑由 writable 驱动，无害）。

**反目标**
- 不把开关做成「强制 IPMI、失败即报错」——优先而非强制，失败自然回退。
- 不新增独立展示控件（复用现有 MetaText/EditMetaText，避免布局改动）。

## 3. 约束

- 脚本侧：`H3C-FRU.ps1` 3 处——param 块加 `[switch]$IpmiPreferred`（L50 后）；`$needIpmi` 加 `-or $IpmiPreferred`（L249）；`New-FruResultBody` 的 mode 计算改 FruWriteMode 优先（约 L148-153）。
- 不动 `Get-FruInfo` / `Set-FruInfo` / `Get-FruWritableKeys`（Ipmi 分支已天然命中）；不动 `H3C-IpmiFru.ps1`。
- GUI 侧：`IpmiOptions` 加 `bool Preferred = false`（FruArgsBuilder.cs L6）；`IpmiArgs` 追加 `-IpmiPreferred`（L130-140）；`IpmiOptionsStore` Load/Save 加 `Preferred`（默认 false）；`MainWindow.xaml` IPMI 卡加 `PreferredIpmiCheck`；`MainWindow.xaml.cs` 回填/组装/展示；Core 加映射方法（如 `FruResult.ModifyToolLabel(Mode)` 或独立静态类）。
- 版本：VERSION 1.2.0 → 1.3.0；双 zip；部署 C:\h3c-fru-gui。
- 提交纪律：只 add 本任务文件，不卷入并发会话改动。

## 4. 目录结构（增量，无新文件）

```
h3c-bios-config/
├── scripts/H3C-FRU.ps1              # -IpmiPreferred 参数 + $needIpmi + mode 优先级
├── gui/src/H3CFruGui.Core/FruArgsBuilder.cs   # IpmiOptions.Preferred + IpmiArgs
├── gui/src/H3CFruGui.Core/IpmiOptionsStore.cs # 持久化 Preferred
├── gui/src/H3CFruGui.Core/ResultParser.cs     # 或新增 FruResult.ModifyToolLabel（映射）
├── gui/src/H3CFruGui/MainWindow.xaml(.cs)     # PreferredIpmiCheck 勾选 + 展示「修改工具」
├── gui/tests/H3CFruGui.Tests/                 # FruArgsBuilderTests / IpmiOptionsStoreTests / 映射测试
├── gui/VERSION                                # 1.3.0
├── docs/使用手册-命令版.md / 详细讲解版.md      # -IpmiPreferred 说明
└── tests/test-fru-ipmi.ps1                    # 新增 7d（Legacy+IpmiPreferred→IPMI）/ 7e（+NoIpmi→Web）
```

## 5. 脚本侧改动（H3C-FRU.ps1，3 处）

### 5.1 param 块（L50 后）
```powershell
[switch]$IpmiPreferred,
```

### 5.2 $needIpmi（L249）
```powershell
$needIpmi = (-not $NoIpmi) -and ($IpmiPreferred -or $script:FruAuthMode -eq 'RedfishBmc' -or $null -ne $sessionError)
```
回退天然成立：会话成功→`$sessionError=$null`→L256/L265/L272 守卫全不触发→按 Web/Redfish 继续；会话失败+IPMI 失败→仍 throw 原错误。

### 5.3 New-FruResultBody 的 mode（约 L148-153）
```powershell
    if ($script:FruWriteMode -eq 'Ipmi') { $mode = 'Ipmi' }
    elseif ($null -ne $script:FruAuthMode) { $mode = [string]$script:FruAuthMode }
```
（原逻辑是 `if ($null -ne $script:FruAuthMode) { $mode = ... }` 再单独 `if ($null -eq $script:FruAuthMode -and FruWriteMode -eq 'Ipmi') { $mode='Ipmi' }`；改为 FruWriteMode 优先，覆盖 Web+IpmiPreferred 场景。）

## 6. GUI 侧改动

- `FruArgsBuilder.cs`：`IpmiOptions` 加 `bool Preferred = false`（位置参数放最后，与现有模式一致）；`IpmiArgs`：`Enabled=true` 且 `Preferred` 时 `a.Add("-IpmiPreferred")`（仿 `-NoIpmi` 单 token 风格）。
- `IpmiOptionsStore.cs`：Load 构造处 `Preferred: GetBool("Preferred") ?? false`；Save 写 `Preferred`；默认值断言保持 false。
- `ResultParser.cs` 或独立静态类：`FruResult.ModifyToolLabel`（或 `ToolLabel(Mode)` 静态方法）：
  `'Ipmi'→"ipmitool"`、`'Web'→"HDM Web 接口"`、`'Redfish'→"Redfish"`、`'RedfishBmc'→"Redfish（仅资产标签）"`、其他/空→`"未知"`。
- `MainWindow.xaml`：IPMI 配置卡 `EnableIpmiCheck` 旁加 `PreferredIpmiCheck`（Text="优先使用 ipmitool"）。
- `MainWindow.xaml.cs`：
  - `LoadHostsAndIpmi`：回填 `PreferredIpmiCheck.IsChecked = ipmi.Preferred`
  - `TryCollectConnection`：组装 `new IpmiOptions(Tool, null, null, Port, Enabled, Preferred: PreferredIpmiCheck.IsChecked == true)`
  - 查看页 `ParseShowResult` 成功分支 `MetaText` 追加 `修改工具：{FruResult.ToolLabel(result.Mode)}`
  - 修改页 `RenderFields` 的 `EditMetaText` 同样追加

## 7. 测试

**自动化**：
- `dotnet build` 0 错误；`dotnet test` 全绿（新增 FruArgsBuilder Preferred 用例 / IpmiOptionsStore round-trip / ToolLabel 映射用例）。
- `tests/test-fru-ipmi.ps1` 新增：
  - **7d**：`Start-Mock -AuthMode Basic`（Legacy/Web）+ `-IpmiPreferred -IpmiTool mock -Yes -OutDir` → mode='Ipmi'、writable 12、fields 12（纯 IPMI FruAuthMode=$null 过滤生效）、`-Action Set -Set product_name=...` 后 mock 状态变化。
  - **7e**：Legacy + `-IpmiPreferred -NoIpmi` → NoIpmi 优先 → mode='Web'、writable 13。
- `tests/test-fru-contract.ps1` 回归（第 5 段 mode=Web 不受影响）。
- pack-gui.ps1 重打：双 zip 一致、VERSION 1.3.0。

**实机（如实标注）**：H3C Web 可用机器开「优先使用 ipmitool」后实际走 IPMI（修改页显示 ipmitool、writable 12）；关闭开关回到兜底逻辑；NoIpmi 禁用场景不变。

## 8. 依赖与参考

- `scripts/H3C-FRU.ps1`（param L31-53；$needIpmi L249；New-FruResultBody L148-158）
- `gui/src/H3CFruGui.Core/FruArgsBuilder.cs`（IpmiOptions L6；IpmiArgs L130-140）
- `gui/src/H3CFruGui.Core/IpmiOptionsStore.cs`（Load L19-36；Save L39-45）
- `gui/src/H3CFruGui.Core/ResultParser.cs`（FruResult L12-25 含 Mode/Vendor）
- `gui/src/H3CFruGui/MainWindow.xaml`（IPMI 卡 L78-95；MetaText L128；EditMetaText L190）
- `gui/src/H3CFruGui/MainWindow.xaml.cs`（LoadHostsAndIpmi L112-122；TryCollectConnection L280-318；ParseShowResult L343-364；RenderFields L744-757）
- `tests/test-fru-ipmi.ps1`（第 7 节 L236-261；7b L263-291；7c L293-308）
