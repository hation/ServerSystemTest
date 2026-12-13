# H3C-FRU-Gui 七个使用问题修复 — 交付记录（v1.14.0）

- 分支：`feat/multi-brand-redfish`
- 设计：`docs/superpowers/specs/2026-12-12-fru-gui-fixes-design.md`
- 计划：`docs/superpowers/plans/2026-12-12-fru-gui-fixes.md`
- 版本：`gui/VERSION` = **1.14.0**
- 提交（9 个）：`cf2434e`、`790e30d`、`7b00514`、`019338d`、`24defac`、`51de9e1`、`5036fa8`、`a7a7be3`、`b03783d`

本次共 7 个用户反馈问题，修复 6 个（问题 1/2/3/4/5/7），问题 6 按用户决定暂不修（见 §2）。

## 1. 六项修复

### 问题 1：地址栏出现 `https://10.0.0.10` 时登录失败，填 `10.0.0.10` 能登录

- **现象**：用「扫描 BMC」选中候选后，地址栏被填入 `https://<ip>`；此后再连接即登录失败（脚本侧虽已对 scheme 健壮，旧部署包不健壮；且带 scheme 的值被存进记忆列表，下拉重选会再次回填）。
- **根因**：`ScanBmc_Click` 把 discovery 结果的 `base` 字段（`https://<ip>`）原样写入 `HostBox.Text` 与 `_hostsStore.Add`；`HostsStore.Add` 仅做大小写去重、不做归一化，历史 `hosts.json` 里的 scheme 条目加载后照样显示。
- **改动**（`cf2434e` + `790e30d`）：
  - 新增 `FruArgsBuilder.NormalizeHosts(IEnumerable<string>)`：逐项 `Trim` + `NormalizeHost`（去 `http(s)://`、去尾斜杠、小写），丢空串，忽略大小写去重并保持首次出现顺序；
  - 三处收口：`LoadHostsAndIpmi` 用 `NormalizeHosts(...)` 加载记忆列表、`RememberHost` 入口归一化后再落盘、`ScanBmc_Click` 用归一化值回填地址栏与凭据查询；
  - 记忆列表刷新（`RememberHost` 刷新下拉、`UpdateHostHint` 判空）也统一走归一化结果。
- **验证**：`FruArgsBuilderTests` 中 `NormalizeHosts` 4 个用例通过；GUI 冒烟把 `%AppData%\H3CFruGui\hosts.json` 写成 `["https://10.0.0.10/","HTTP://Server2/"]` 后重启，UIA 展开下拉框得到 `[10.0.0.10 | server2]`（截图 `20261212-T1-hosts.png`）。

### 问题 2：修改页看不到每个字段还能写几个字节

- **现象**：只有「值超过 32 字节」的全局汇总提示，不知道每行剩多少；且 32 字节上限对 IPMI 通道过严（脚本允许 63 字节 ASCII）。
- **根因**：`RefreshEditState` 只做全局 `OverlongHint` 汇总，`MaxFieldBytes` 恒为 32，未区分写入通道；各通道真实上限不一致——`Ipmi` 为「ASCII 可见字符 + UTF-8 ≤63 字节」，`RedfishBmc` 资产标签 ≤32 字节，`Legacy`（Web `/api/setfru`）32 字符。
- **改动**（`7b00514`，后续 `b03783d` 补空值拦截）：新增 `H3CFruGui.Core.FieldRow`（从 `MainWindow.xaml.cs` 下沉），按 `result.Mode` 计算 `ByteLimit`（`Ipmi`→63，其余→32）与 `AsciiOnly`，暴露 `RemainingBytes / HasNonAscii / IsBlank / IsValueInvalid / RemainingText / RemainingState`；`EditGrid` 在「新值」与「状态」之间新增「剩余字节」列（列头 ToolTip 说明「一个汉字按 3 字节计；IPMI 通道仅支持 ASCII、上限 63 字节」），文案四态：只读「—」/「还可写 N 字节」/「已超 N 字节」/「含非 ASCII 字符」，`b03783d` 追加「不能为空」；提交门禁与汇总提示改为逐行按各自上限判定；卡头文案改为「字段编辑（剩余容量逐行显示：普通通道每字段最多 32 字节；IPMI 通道最多 63 字节且仅支持 ASCII）」。
- **验证**：`FieldRowTests` 21 例（含 UTF-8 多字节边界、63/64、32/33、制表符非法、空值/纯空白、只读行、通知集合）；GUI 冒烟 UIA 确认表头顺序 `字段 / 当前值 / 新值 / 剩余字节 / 状态` 与卡头新文案（截图 `20261212-T2-grid.png`）。真实数值渲染需设备，见 §4。

### 问题 3：字段状态显示不正确（可改的字段显示为只读）

- **现象**：标准/OEM 品牌（联想、浪潮等第三方 BMC）连接后几乎所有字段显示只读，实际 ipmitool 可改 12 个字段；文案是「可编辑」，与用户预期「可改」不一致。
- **根因**：GUI 判定机制本身正确（由 `result.json.writable` → `IsEditable` 驱动），缺口在脚本侧——`$needIpmi` 原先只在 `RedfishBmc` 或 FRU 会话不可用时启用 IPMI，`RedfishStandard`/`RedfishOem` 不自动启用，`Get-FruWritableKeys` 对这两种模式只返回 `asset_tag`。
- **改动**（`019338d` + `24defac` + `b03783d`）：
  - 脚本 `scripts/H3C-FRU.ps1`：`$assetOnlyFru = $script:FruAuthMode -in @('RedfishBmc','RedfishStandard','RedfishOem')`，命中后自动启用 ipmitool 写入通道（12 字段，`configuration_model` 只读），并补 OEM/标准品牌专用回退提示；
  - `MainWindow.xaml` 状态列 DataTrigger 文案「可编辑」→「可改」；`RenderFields` 的「仅资产标签可改」提示改为与自动启用 IPMI 逻辑一致的措辞；
  - `tests/test-fru-ipmi.ps1` 新增「Ipmi 模式 writable 键集回归锁定（12 键，不含 configuration_model）」用例；`tests/test-multibrand-fru.ps1` 三个标准/OEM 用例显式加 `-NoIpmi`，锁定「多品牌仅资产标签」的原有语义不被改变。
- **验证**：`tests/test-fru-ipmi.ps1` exit 0（含 7g：RedfishStandard 不带 `-IpmiPreferred` → `mode=Ipmi`、`writable=12`，即本次改动的端到端红→绿证据）；`tests/test-multibrand-fru.ps1` exit 0；XAML 静态核对全文无残留 `Value="可编辑"`。状态列「可改」的像素级渲染需设备，见 §4。

### 问题 4：二次确认要求手输确认词，太复杂

- **现象**：提交修改、恢复、清除登录状态三处都要手输「确认修改 / 确认恢复 / 确认清除」才能继续。
- **根因**：`ConfirmDialog` 内建输入框 + 确认词校验（`InputBox`/`RequiredText`/`_required`）。
- **改动**（`51de9e1`）：删除输入框与确认词校验，改为「取消 / 确认」两键；保留 `Show(prompt, confirmText)` 签名，`confirmText` 改作确认按钮文本（调用处仍传「确认修改 / 确认恢复 / 确认清除」），返回值 `Confirmed` 语义不变，三个调用点代码零改动；窗口标题「危险操作确认」→「操作确认」；跨主机恢复的 `MessageBox` 硬拦截保留（安全护栏，不是二次确认）。
- **验证**：Release 构建 0 警告 0 错误；UIA 冒烟点「清除登录状态」→ 对话框内 `editCount=0`、按钮为「取消 / 确认清除」，点「取消」后对话框关闭、阶段仍「待命」、`cmdlog.txt` 无新增 `H3C-SessionCache.ps1` 行、`out\` 无新批次（截图 `20261212-T4-confirm.png`）。

### 问题 5：「从备份恢复」要求用户自己去找「恢复」按钮

- **现象**：修改页点「从备份恢复」只切页并 Growl 提示「确认无误后点「恢复」」，而「恢复」按钮在页面下方，用户看不到。
- **根因**：恢复执行与确认全在 `RestoreExec_Click` 内，修改页入口只做跳转。
- **改动**（`5036fa8`）：把 `RestoreExec_Click` 主体抽成 `ExecuteRestore(BackupEntry entry)`（连接 → 跨主机硬拦截 → 镜像需 IPMI 校验 → `ConfirmDialog.Show("确认恢复")` → 组参 → `RunTask`，顺序与逻辑逐字保留）；`RestoreExec_Click` 仅保留「未选中提示」+ 调用；`RestoreEntry_Click` 改为切到备份/恢复页 → 按 `_lastBackupFile` 定位条目 → 选中 + `ScrollIntoView` → 直接 `ExecuteRestore(entry)`；删除旧 Growl 提示。
- **验证**：静态 grep 确认 `ExecuteRestore` 定义 1 处、调用 2 处、恢复路径唯一确认 1 处、旧提示已无匹配；Release 构建 0 警告 0 错误。真实点击流程需有备份数据，见 §4。

### 问题 7：窗口启动在左上角 (0,0)

- **现象**：主窗口启动时位于屏幕左上角（实测 `rect=(0,0) 1280x752`），不在屏幕中央。
- **根因**：根 `hc:Window` 未设 `WindowStartupLocation`；`FitToScreen` 在 `GetDpiForWindow` 返回 0 时直接 return，且把已是布局 DIP 的 `SystemParameters.WorkArea` 又除一次 DPI scale，导致窗口被压到工作区大小、居中算式落到 `Left=0/Top=0`。
- **改动**（`cf2434e`）：根 `hc:Window` 增加 `WindowStartupLocation="CenterScreen"`；`FitToScreen` 直接以 `WorkArea`（布局 DIP）为界收窄并计入 `wa.Left/wa.Top` 偏移，删除随之无用的 `GetDpiForWindow` P/Invoke 与相关 using（收窄语义「屏幕装不下才缩」保留）。
- **验证**：UIA 冒烟（`SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)`）实测 `WINDOW_RECT=(75,0)-(1845,1128)`、`MONITOR_WORK=(0,0)-(1920,1128)`、`CENTER_OFFSET=dx 0.0px dy 0.0px`（截图 `20261212-T1-center.png`）；修复前同脚本为 `(0,0) 1280x752`、偏移 `-320/-188px`。

## 2. 问题 6：备份 tab 切换后消失 —— 本次未修

- **现象**：用户反馈切换页签后「备份/恢复」页消失。
- **未修原因**：本机无法复现——默认 1280x752 与 800~1100 四种缩放下、以及「备份/恢复→修改→备份/恢复」「最大化后切修改」「快速反复切换」等序列均未复现；代码侧 `TabMain_SelectionChanged` 只做数据同步/刷新，没有动态增删 `TabItem` 的路径。用户确认「无法复现就暂时不修复」。
- **后续**：需要用户提供复现环境（分辨率 / DPI / 主题 / 是否最大化 / 具体步骤）后另立任务处理。

## 3. 验证结果

| 项目 | 命令 | 结果 |
|---|---|---|
| GUI 单元测试（全量） | `dotnet test gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj` | 通过 **135** / 失败 0 / 跳过 0 |
| `FieldRowTests` | 同命令 `--filter "FullyQualifiedName~FieldRowTests"` | 通过 **21** / 失败 0（18 + 3 空值用例） |
| Release 构建 | `dotnet build gui\src\H3CFruGui\H3CFruGui.csproj -c Release` | **0 警告 0 错误** |
| HEAD 干净 worktree 构建 | `git worktree add %TEMP%\fru-head-check HEAD` 后同上构建 + 单测 | 0 警告 0 错误，单测 135 通过（证明 HEAD 自洽，不依赖工作树未提交改动） |
| 脚本用例 1 | `powershell -File tests\test-fru-ipmi.ps1` | `ALL TESTS PASSED: test-fru-ipmi.ps1`，**exit 0** |
| 脚本用例 2 | `powershell -File tests\test-multibrand-fru.ps1` | `PASS: test-multibrand-fru.ps1 全部通过`，**exit 0** |

说明：HEAD 干净构建只在本机可行，是因为另有一个并行计划把 `shared/gui` 的 `LocalIpDialog.Show` 改为返回结果、并改了 `MainWindow.xaml.cs` 的 `LocalIp_Click` 调用形态；该并行改动未随本版发布。为让 HEAD 可编译，`a7a7be3` 把 `LocalIp_Click` 回退为 void 调用形态（提交），工作树仍保留新 API 形态（未提交，属并行计划）。

## 4. GUI 冒烟

已覆盖（UIA 自动化 + 截图，Release 单文件 exe，本机真实桌面）。截图为一次性冒烟证据，已按用户确认于 2026-12-13 从 `gui\.trae\tmp-uia\` 清理，下表「证据」列仅保留当时的文件名以便追溯：

| 项目 | 证据（已清理） |
|---|---|
| 窗口居中：`Left=75`、与工作区中心偏差 0px（本机 150% 缩放下高度按工作区收窄，`Top` 合法为 0） | `gui\.trae\tmp-uia\20261212-T1-center.png` |
| `hosts.json` 归一化：`["https://10.0.0.10/","HTTP://Server2/"]` → 下拉 `10.0.0.10 \| server2` | `20261212-T1-hosts.png` |
| 修改页表头 / 卡头：`字段 / 当前值 / 新值 / 剩余字节 / 状态`，卡头为新文案 | `20261212-T2-grid.png`（+ `20261212-T2-uia.txt` 元素转储） |
| 修改页布局与列头（叠加状态列文案后的实际界面） | `20261212-T3-status.png` |
| 「清除登录状态」两键确认：无输入框、按钮「取消 / 确认清除」，点取消后无任务启动 | `20261212-T4-confirm.png` |

**待现场确认**（本机无 BMC / 无备份数据 / 无法构造混合 DPI，未实测）：

1. 扫描对话框 → 地址栏回填的真实链路（需可达网段；归一化逻辑由单测 + 记忆列表 UIA 覆盖）；
2. 混合 DPI 多显示器下的居中（`FitToScreen` 现以主屏 `WorkArea` 为界，单屏 150% 已实测）；
3. 修改页「从备份恢复」的点击流程（切页 + 选中 + 直接弹恢复确认；需先有备份）；
4. 「确认修改」「确认恢复」两处弹窗（按钮文本是否正确；与「确认清除」共用同一组件）；
5. 状态列「可改」的运行时渲染（需 `writable` 非空的字段行）；
6. DataGrid「剩余字节」列三种文案（还可写 / 已超 / 含非 ASCII）在实机数据下的配色与截断表现。

## 5. 已知遗留（控制器裁定不修，逐条记录）

1. **未改动行按旧值可能恒显红字**：`RemainingText` 对未改动行也按旧值算剩余字节，旧值本身超限时会长期显示错误色，未区分「未改动」。
2. **「仅资产标签可改」提示未区分用户手动取消 IPMI 勾选**：脚本自动启用 IPMI 后该提示语仍把原因归到「请确认已开启 IPMI over LAN / 指定 ipmitool」，用户主动关掉 IPMI 时措辞不贴合。
3. **`_overlong` 汇总横幅对「空值」归因措辞不准**：横幅仍写「超出写入通道限制（IPMI 仅 ASCII 且 ≤63 字节，其余 ≤32 字节）」，而空值行的行内文案「不能为空」是对的；行为正确（都拒绝提交）。
4. **`MainWindow.xaml` 剩余字节列在窄窗口可能截断**：列宽 `1*`，长文案（如「含非 ASCII 字符」）未做宽度调优。
5. **`_overlong` 命名不准**：字段现在装的是 `FieldRow`（含空值/非 ASCII/超限三类），名字仍叫 `_overlong`。
6. **`ConfirmDialog` 无 `IsDefault` / `IsCancel`**：回车/Esc 不触发确认/取消键，只能点击。
7. **`RedfishOem` 自动启用 IPMI 无端到端用例**：目前只有 `Get-FruWritableKeys` 的键集回归锁定 + `RedfishStandard` 的 7g 端到端。
8. **HEAD 中 `LocalIp_Click` 为 void 形态**：设置本机 IP 后回填地址栏依赖新 API，属并行计划、未随本版发布（故 1.14.0 包内不含该回填行为）。

## 6. 版本与发布包

- `gui/VERSION` = **1.14.0**（无行尾换行）。
- 产物：`dist\h3c-fru-gui.zip`（使用版）、`dist\h3c-fru-gui-v1.14.0.zip`（留档版），两者内容一致。
- **声明：包从 HEAD 的临时 worktree（`%TEMP%\fru-pack-1.14.0`，`git worktree add ... HEAD`）构建**，不取当前工作树。原因：工作树含并行计划未提交的 `shared/gui/**` LocalIp 改动与 `MainWindow.xaml.cs` 的对应调用形态，直接在工作树打包会把未评审代码带进 1.14.0。从 HEAD 构建保证包内容 = 本计划已评审提交。
- 构建完成后临时 worktree 已 `git worktree remove --force` 移除，仓库不留 worktree。

## 7. 临时产物清单（已按用户确认清理）

`h3c-bios-config\gui\.trae\tmp-uia\` 下本计划新增的 7 个文件已于 2026-12-13 按用户确认删除（移入回收站），下表保留清单以便追溯：

| 文件 | 大小 | 产生任务 |
|---|---|---|
| `20261212-T1-center.png` | 71420 B | Task 1 窗口居中 |
| `20261212-T1-hosts.png` | 231616 B | Task 1 记忆列表归一化 |
| `20261212-T2-full.png` | 228843 B | Task 2 冒烟调试（首次定位窗口失败的全屏图） |
| `20261212-T2-grid.png` | 90531 B | Task 2 修改页表头/卡头 |
| `20261212-T2-uia.txt` | 4305 B | Task 2 UIA 元素转储 |
| `20261212-T3-status.png` | 90548 B | Task 3 修改页布局 |
| `20261212-T4-confirm.png` | 8435 B | Task 4 两键确认对话框 |

- Task 5 未产出截图（本机无备份数据，`20261212-T5-restore.png` 不存在，`Test-Path` = False）。
- `gui\.trae\tmp-uia\01-initial.png`、`02-after-modify.png` 为用户既有文件，未被改动，**不清理**。
- `%TEMP%` 临时目录：`fru-gui-1.14.0-verify`（本轮校验用，校验后已删）、`fru-head-check`（整支复查用，已删）、`fru-pack-1.14.0`（本轮打包用，用毕 `git worktree remove --force` 移除）。截至交付记录成稿时三者 `Test-Path` 均为 False。

## 8. 窗口居中的二次修正（2026-12-13）

- **现象**：用户实际运行的是旧部署 `C:\h3c-fru-gui\H3C-FRU-Gui.exe`（VERSION 1.13.4，exe 时间 2026/12/12 10:58:40），实测窗口 `(0,0) 853x501`，仍在左上角。§1 问题 7 的修复只做到「装不下才缩、缩后按工作区居中」：本机工作区 1280x752 DIP、设计尺寸 1180x800，高度被钳到 752 后 `Top=0`，表现为**水平居中但垂直贴顶**（实测 `(50,0) 1180x752`）——用户判定仍不算居中。
- **改动**（`9ef6daf`，唯一代码改动，`FitToScreen`）：新增 `private const double EdgeMargin = 24;`（DIP），可用上限改为 `Math.Max(MinWidth, wa.Width - 2 * EdgeMargin)` / `Math.Max(MinHeight, wa.Height - 2 * EdgeMargin)`，窗口尺寸取「设计尺寸」与「上限」的较小值；居中算式保持 `Left = wa.Left + (wa.Width - Width) / 2; Top = wa.Top + (wa.Height - Height) / 2;`。未改 XAML、未改 `WindowStartupLocation`、未引新依赖。
- **实测**（`GetWindowRect` + `Screen.PrimaryScreen.WorkingArea`，本机 150% 缩放，工作区 1280x752 DIP）：

  | 产物 | Left | Top | 宽 | 高 | 中心偏差 | 四周留白 |
  |---|---|---|---|---|---|---|
  | 仓库 bin（Release） | 50 | 24 | 1180 | 704 | dx 0 / dy 0 | 左 50 / 右 50 / 上 24 / 下 24 |
  | `C:\h3c-fru-gui\H3C-FRU-Gui.exe` | 50 | 24 | 1180 | 704 | dx 0 / dy 0 | 左 50 / 右 50 / 上 24 / 下 24 |

  高度 704 = 752 − 2×24，`Top=24`，四周均有留白，视觉居中。
- **产物刷新**：版本号不变（仍 1.14.0），覆盖未交付的旧包——`dist\h3c-fru-gui.zip` 与 `dist\h3c-fru-gui-v1.14.0.zip` 均从 HEAD（`9ef6daf`）的临时 worktree（`%TEMP%\fru-pack-1.14.0b`）重新打包（两个 zip 大小 70,148,935 B、SHA256 一致），仓库 `gui\src\H3CFruGui\bin\Release\net8.0-windows\win-x64\publish\` 与 `dist\h3c-fru-gui\` 同步刷新（exe 与包内一致，VERSION=1.14.0，`scripts\H3C-FRU.ps1` 含 `$assetOnlyFru`）。
- **部署**：用户实际运行目录 `C:\h3c-fru-gui\` 已就地覆盖 exe + `VERSION` + `scripts\` + `tools\`（VERSION 1.13.4 → 1.14.0，exe 时间 2026/12/13 17:49:06），`backups\`（2 个文件）与 `out\`（11 个文件）原样保留，未清空整个目录。
