# FRU GUI 三处体验优化（v1.15.0）交付说明

- 日期：2026-12-13
- 分支：`feat/multi-brand-redfish`
- 设计 / 计划：`h3c-bios-config/docs/superpowers/specs/2026-12-13-fru-gui-optimizations-design.md`、`h3c-bios-config/docs/superpowers/plans/2026-12-13-fru-gui-optimizations.md`
- 基线：1.14.0（部署在 `C:\h3c-fru-gui`）

## 1. 背景

用户反馈三处体验问题：提交后要手动刷新、修改页「状态」列全显示只读、「设置本机IP」列出无线/虚拟网卡。

为避免「猜着改」，先用「已部署 1.14.0 + 桩脚本（替代真实 HDM）+ UI Automation」做受控复现：
把 `C:\h3c-fru-gui` 拷到 `_nm_test\fru-repro`，用桩 `scripts\H3C-FRU.ps1` 按 `-Action Show/Set`
写 `result.json`（Set 回写后 `verify=passed`），UIA 驱动真实 exe 走
「查看页连接 → 修改页重新加载 → 改一字段 → 提交 → 确认」，再读回两页表格单元格文本。

修复前基线 3/5：

| 断言 | 期望 | 实测 | 结论 |
| --- | --- | --- | --- |
| 查看页连接后 产品名 | 52DC16 | 52DC16 | 通过 |
| 修改页可改字段「状态」列 | 可改 | 只读 | **缺陷** |
| 提交结果徽章 | 校验通过 | 校验通过 | 通过 |
| 提交成功后修改页当前值（不点重新加载） | 52DC16X | 52DC16X | 通过 |
| 提交成功后查看页值 | 52DC16X | 52DC16 | **缺陷** |

## 2. 根因

1. **提交成功后查看页不更新**：`MainWindow.ParseSetResult` 的 `passed` 分支只调 `UpdateViewSnapshot`
   （内存快照）与 `RenderFields`（修改页），从未重绘查看页 `FieldGrid`，其 `ItemsSource` 仍指向提交前
   那次 Show 的 `FruResult.Fields`。修改页本身提交后会自动重建行，用户感到的「要重新加载」实际来自查看页陈旧。
2. **修改页「状态」列全是「只读」**：XAML 中 `TextBlock` 上写了本地值 `Text="只读"`，而
   `DataTrigger IsEditable=True` 的 `Setter Property="Text"` 在样式里——WPF 属性优先级本地值高于样式触发器，
   触发器永不生效（同屏「可编辑字段：12 项」与之自相矛盾）。同仓 `备份/恢复` 页「类型」列有同样写法，一并修正。
3. **「设置本机IP」未过滤网卡**：共享弹窗早已支持 `ethernetOnly`，`aoto-dev-ops` 已传 `true`，而
   `H3CFruGui.LocalIp_Click`、`H3CConfigGui.LoginWindow.LocalIp_Click` 仍用默认 `false`，故列出全部网卡
   （含无线/虚拟/VPN）。另需把工作树里未提交的 `ethernetOnly` / `LocalIpDialogResult` 能力先落库，否则干净 HEAD 无法构建。

## 3. 改动提交

| 提交 | 说明 |
| --- | --- |
| `4b5134b` | feat(shared-gui): 设置本机IP 仅展示以太网卡并回填新地址（FRU/Config 多端一致） |
| `5a92502` | fix(shared-gui): 设置本机IP 以太网判定补全虚拟网卡标记并加单测 |
| `31fe76d` | fix(shared-gui): 补全 VPN/虚拟网卡标记并修正空列表提示被覆盖 |
| `3c6d942` | fix(fru-gui): 修改页状态列按可写能力显示可改/只读 |
| `6fe7781` | fix(fru-gui): 提交成功后同步刷新查看页，并在回读缺字段时保留编辑行 |
| `5a45cbb` | fix(fru-gui): 回读缺字段时不清空查看页 |
| `970e8c3` | fix(fru-gui): 回读缺字段时保持快照与界面一致 |

改动面：`shared/gui/ServerTools.Gui.Core/LocalIpConfig.cs`（`IsEthernetAdapter` + 虚拟网卡标记 + 单测）、
`shared/gui/ServerTools.Gui.Wpf/LocalIpDialog.xaml.cs`（`ethernetOnly`、`LocalIpDialogResult`）、
`h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml(.cs)`、`h3c-bios-config/gui/src/H3CConfigGui/LoginWindow.xaml.cs`。
脚本 CLI 契约（`scripts\H3C-FRU.ps1` 参数与 `result.json` 字段）**未变**。

## 4. UIA 取证与验收（13/13 PASS）

脚本：`_nm_test\fru-repro-new\drive-new.ps1`（UTF-8 带 BOM，Phase A-E）；日志：`.superpowers/sdd/2026-12-13-fru-gui-optimizations/uia/acceptance.log`。

| # | 断言 | 期望 | 实测 | 结果 |
| --- | --- | --- | --- | --- |
| 1 | 查看页连接后 产品名 | 52DC16 | 52DC16 | PASS |
| 2 | 修改页可改字段「状态」列 | 可改 | 可改 | PASS |
| 3 | 提交结果徽章 | 校验通过 | 校验通过 | PASS |
| 4 | 提交成功后修改页当前值（不点重新加载） | 52DC16X | 52DC16X | PASS |
| 5 | 提交成功后查看页值 | 52DC16X | 52DC16X | PASS |
| 6 | 「设置本机IP」弹窗已弹出 | 设置本机IP | 设置本机IP | PASS |
| 7 | 下拉项数量 | 1 | 1 | PASS |
| 8 | 下拉项含「以太网」 | True | True | PASS |
| 9 | 下拉项含「I219」 | True | True | PASS |
| 10 | 下拉项不含 WLAN/Wi-Fi/vEthernet/蓝牙/Bluetooth | True | True | PASS |
| 11 | 设置本机IP 以太网过滤（Phase D 汇总） | True | True | PASS |
| 12 | 「设置本机IP」弹窗已关闭 | True | True | PASS |
| 13 | 关闭弹窗后主窗口仍在 | True | True | PASS |

第 7-11 项即「仅显示 I219-V」证据：本机网卡列表里只出现 `以太网 — Intel(R) Ethernet Connection (24) I219-V` 一项，
无无线/虚拟/VPN 项。截图：`uia/shot-localip-dialog.png`、`uia/shot-main-after-localip.png`、`uia/shot-view-after-submit.png`。

发布前另对**打包产物**（`dist\h3c-fru-gui\`，桩脚本覆盖）复跑同一套 13 条断言，日志见
`.superpowers/sdd/2026-12-13-fru-gui-optimizations/uia/release-acceptance.log`（同为 13/13 PASS）。

## 5. 发布说明

- 版本 1.15.0（`h3c-bios-config/gui/VERSION`），两套包共用该版本号：
  `dist\h3c-fru-gui.zip` / `dist\h3c-fru-gui-v1.15.0.zip`、`dist\h3c-config-gui.zip` / `dist\h3c-config-gui-v1.15.0.zip`。
- **必须从干净 HEAD 打包**：两个打包脚本都会调 `build/Sync-Shared.ps1` 把 `shared/` 物化进来，在工作树直接打包会把
  并行计划的未提交改动混入发布包。做法：`git worktree add .worktrees\rel-1.15.0 HEAD`，在 worktree 内运行
  `gui\pack-gui.ps1` 与 `gui\pack-config-gui.ps1`，产物回拷 `h3c-bios-config\dist\`。
- 部署：覆盖 `C:\h3c-fru-gui`（exe / `VERSION` / `scripts\` / `tools\`）与 `C:\h3c-config-gui`（exe / `VERSION` / `scripts\`），
  **保留** `backups\`、`out\` 等用户数据，不删除包外文件。

## 6. 遗留建议

1. **UIA 验收脚本未入库**：`drive-new.ps1` / `drive-release.ps1` 与桩 `H3C-FRU.ps1` 属一次性验收工具，按计划留在
   工作区（`_nm_test\`、`.superpowers\`）不入库；下次改动 GUI 时需重建，若此类验收变成常态，建议把桩 + UIA 驱动
   固化为 `gui\tests\` 下的可复用脚本。
2. **marker 表双份维护**：以太网/虚拟网卡标记表在 `LocalIpConfig`（`IsEthernetName`/`VirtualMarkers`）与
   `LocalSubnetProvider`（`VirtualAdapterMarkers`/`IsVirtualAdapter`）各有一份，判定口径不同（前者看网卡类型+名称+描述），
   新增虚拟网卡厂商时容易漏改一处。建议后续抽到同一处共享常量（属并行计划范围，本次未动 `LocalSubnetProvider.cs`）。
3. **回读缺字段的分支只有桩覆盖**：`Set` 结果不带 `fields` 时保留编辑行 / 快照与界面一致（`5a45cbb`、`970e8c3`）
   靠桩脚本构造验证，真机 H3C/中科可控若出现该情况需再取一次 `result.json` 复核。
4. **「设置本机IP」提权路径未在 UIA 覆盖**：UIA 只验到弹窗与网卡列表，实际应用（UAC 提权 + netsh + 回读校验）
   仍需真机手工确认一次。
