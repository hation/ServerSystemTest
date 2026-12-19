# FRU GUI 三处体验优化 设计（v1.15.0）

- 日期：2026-12-13
- 状态：待实施
- 适用工程：`h3c-bios-config`（H3C-FRU-Gui）、`shared/gui`（公共 WPF 组件）、`h3c-bios-config`（H3C-Config-Gui）
- 基线版本：1.14.0（部署在 `C:\h3c-fru-gui`）

## 1. 背景与实测证据

用户提出三项体验问题。为避免“猜着改”，已用「已部署 1.14.0 + 桩脚本（替代真实 HDM）+ UI Automation」做受控复现，结论如下。

复现方式（只读 scratch，不入库）：把 `C:\h3c-fru-gui` 复制到 `_nm_test\fru-repro`，用桩 `scripts\H3C-FRU.ps1`
按 `-Action Show/Set` 写 `result.json`（Set 回写后 `verify=passed`），再由 UIA 驱动真实 exe 走
「查看页连接 → 修改页重新加载 → 改一个字段 → 提交 → 确认」流程，读回两页表格单元格文本。

修复前基线（1.14.0，5 项断言 3 通过）：

| 断言 | 期望 | 实测 | 结论 |
| --- | --- | --- | --- |
| 查看页连接后 产品名 | 52DC16 | 52DC16 | 通过 |
| 修改页可改字段「状态」列 | 可改 | 只读 | **缺陷** |
| 提交结果徽章 | 校验通过 | 校验通过 | 通过 |
| 提交成功后修改页当前值（不点重新加载） | 52DC16X | 52DC16X | 通过（已可用） |
| 提交成功后查看页值 | 52DC16X | 52DC16 | **缺陷** |

另据用户实机 `C:\h3c-fru-gui\out\E20261213_1925*\result.json`：Set 结果自带写入后的完整 `fields`
与 `writable`（12 项），`verify=passed`；GUI 日志显示提交 68 秒后用户手动执行了一次 Show（即点「重新加载」）。

## 2. 三个问题的定性与根因

### 2.1 提交成功后查看页不更新（真实缺陷）

`ParseSetResult` 成功分支只做了 `UpdateViewSnapshot(result)`（更新内存快照）与 `RenderFields(result)`
（刷新修改页），从未重绘查看页的 `FieldGrid`。查看页 `FieldGrid.ItemsSource` 仍指向提交前那次 Show 的
`FruResult.Fields`，因此一直显示旧值。

修改页本身在提交成功时会 `RenderFields(result)` 重建行，实测**已能自动填入最新值**，无需点「重新加载」。
用户感受到的“要重新加载”，实际来自查看页陈旧 + 随后手动刷新。

### 2.2 修改页「状态」列全显示“只读”（真实缺陷）

`MainWindow.xaml` 状态列写作：

```xml
<TextBlock Text="只读" ...>
  <TextBlock.Style>
    <Style TargetType="TextBlock">
      <Setter Property="Foreground" Value="{DynamicResource ThirdlyTextBrush}"/>
      <Style.Triggers>
        <DataTrigger Binding="{Binding IsEditable}" Value="True">
          <Setter Property="Text" Value="可改"/>
        </DataTrigger>
      </Style.Triggers>
    </Style>
  </TextBlock.Style>
</TextBlock>
```

WPF 属性优先级中**本地值高于样式触发器**：`Text="只读"` 是本地值，触发器里的 `Setter Property="Text"`
永远不生效，所以 12 个可写字段也全显示“只读”（同屏 `可编辑字段：12 项` 与之自相矛盾）。

### 2.3 「设置本机IP」网卡列表未按以太网过滤（真实缺陷）

公共弹窗 `shared/gui/.../LocalIpDialog` 已支持 `ethernetOnly`（仅显示有线以太网卡），`aoto-dev-ops`
的「填入本机网段」已用 `ethernetOnly: true`；而 `H3CFruGui.LocalIp_Click` 与
`H3CConfigGui.LoginWindow.LocalIp_Click` 仍按默认 `false` 调用，展示全部网卡（含无线/虚拟）。

注意：`ethernetOnly` 与 `LocalIpDialogResult` 属于**工作树未提交**的并行改动（`shared/gui/**`），
HEAD 尚无；本次必须先把该能力落库，否则干净 HEAD 构建无法使用。

## 3. 需求

### R1 提交成功后两页同步最新值

1. 提交成功（`verify=passed` 且 `success`）后，**查看页**字段表、品牌/认证模式说明、状态徽章立即显示写入后的最新值，无需用户切页或点任何刷新。
2. **修改页**保持现有自动刷新为写入后最新值（不回归）。
3. 若 Set 结果没有携带 `fields`（回读缺失），不得把修改页清空：保留当前行并给出说明，仍可点「重新加载」。
4. 非成功路径（`verify=failed` / 提交失败）**不**改查看页，保持与修改页一致的可重试语义。

### R2 「状态」列显示正确的只读/可改

可写字段显示“可改”（语义成功色），只读字段显示“只读”（次要文本色），与 `可编辑字段：N 项` 一致。

### R3 「设置本机IP」只展示以太网卡，多端一致

`H3C-FRU-Gui`、`H3C-Config-Gui` 的「设置本机IP」均与 `aoto-dev-ops` 的「填入本机网段」一致：
只展示以太网（有线物理）网卡，无线/回环/隧道/虚拟网卡不出现。

## 4. 设计

### 4.1 R1：抽出查看页渲染，提交成功后复用

`MainWindow.xaml.cs`：

- 新增 `private void RenderViewPage(FruResult result)`：设置 `FieldGrid.ItemsSource = result.Fields`、
  `EmptyFieldHint` 可见性、`MetaText`（品牌/认证模式/修改工具/设备号）、`Status = "Success"`、
  `StatusBadge.Text = "已连接"`。
- `ParseShowResult` 成功分支改为：`RenderViewPage(result)` + `Growl.Success` + `StoreViewSnapshot(result)`（行为不变，去重）。
- `ParseSetResult` 的 `passed` 分支：
  - `RenderFields(result)` 前加保护：仅当 `result.Fields.Count > 0` 时重建（否则保留现有行，`EditResultMeta` 追加“回读未返回字段，可点重新加载刷新”）。
  - `UpdateViewSnapshot(result)` 之后调用 `RenderViewPage(result)`。
  - 追加一行运行日志：`修改页与查看页已同步为写入后的最新值。`（可观测，便于现场判断）。
- `failed` / `noop` 分支不动查看页。

### 4.2 R2：状态列改为纯样式驱动

`MainWindow.xaml` 状态列：删除 `TextBlock` 上的本地 `Text="只读"`，改由 `Style` 的 `Setter Text="只读"`
提供默认值，`DataTrigger IsEditable=True` 覆盖为“可改”+ 成功色。全仓同类写法一并排查（只改确有本地值覆盖触发器的）。

### 4.3 R3：共享能力落库 + 两个壳传参

1. 先把工作树中的 `shared/gui/ServerTools.Gui.Core/LocalIpConfig.cs`（`NetworkAdapterInfo.IsEthernet` +
   `IsEthernetAdapter`）与 `shared/gui/ServerTools.Gui.Wpf/LocalIpDialog.xaml.cs`
   （`LocalIpDialogResult`、`ethernetOnly`、应用后自动关闭、DHCP 等待）**原样提交**，作为本计划的前置提交；
   不动 `LocalSubnetProvider.cs` 与 `aoto-dev-ops/**`（属并行计划）。
2. `H3CFruGui.MainWindow.LocalIp_Click`：`LocalIpDialog.Show(..., ethernetOnly: true)`（保留结果回填 IP）。
3. `H3CConfigGui.LoginWindow.LocalIp_Click`：同样 `ethernetOnly: true`。

## 5. 验收

- `dotnet build` / `dotnet test`：`H3CFruGui`、`H3CConfigGui`、`H3CFruGui.Tests`、共享组件全绿。
- UIA 受控验收（桩脚本 + 真实 exe，流程同 §1）5 项断言全通过：
  修改页状态列=可改；提交后修改页当前值=新值；提交后查看页值=新值；徽章=校验通过；连接基线不变。
- 「设置本机IP」UIA 冒烟：下拉项名称不含“Wi-Fi/WLAN/vEthernet/Hyper-V”等非以太网项（本机有无线网卡时）。
- 版本 1.15.0，产出 `dist/h3c-fru-gui-v1.15.0.zip`，部署覆盖 `C:\h3c-fru-gui`（保留 `backups\`、`out\`）。

## 6. 风险与取舍

- **共享项目并入提交**：`shared/gui/**` 同时被并行计划（aoto-dev-ops）修改。本计划只提交以太网过滤与结果返回这两块，
  其余（`LocalSubnetProvider`、`aoto-dev-ops/**`）保持原状；因 API 向后兼容，HEAD 单独可编译。
- **查看页在未连接过的情况下被填充**：提交必然发生在「修改页加载」之后，快照一定存在；此时用写入后回读值填充查看页
  是准确信息，不视为误导。
- **不改脚本 CLI 契约**：本次只动 GUI 与共享弹窗，`H3C-FRU.ps1` 的参数/结果文件字段不变。
