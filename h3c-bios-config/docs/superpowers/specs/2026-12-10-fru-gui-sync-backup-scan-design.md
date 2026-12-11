# FRU GUI：查看→修改同步 / 备份去重 / 扫描对齐 设计

- 日期：2026-12-10
- 范围：`h3c-bios-config/gui/src/H3CFruGui`（WPF，net8.0-windows）与 `H3CFruGui.Core`
- 目标产物：可打包运行的 H3C-FRU-Gui.exe（`gui/pack-gui.ps1`），脚本侧不改参数契约

## 1. 背景与问题

1. **查看页与修改页各跑一次 Show**：查看按钮（`Connect_Click` → `ParseShowResult`）已拿到完整 FRU 字段、`writable`、品牌、模式、SN；切到修改页后仍要点“加载当前值”再跑一次 `H3C-FRU.ps1 -Action Show`，多一次连接与认证等待。
2. **备份触发语义不清晰**：当前只有提交修改时脚本写一份备份（`-BackupFile`），登录/查看不备份；用户希望“首次登录备份一份，后续按内容去重”。
3. **扫描落后于配置 GUI**：FRU 的 `ScanBmc_Click` 只传 `-User -Json -OutDir`（固定 15s、无扫描范围、不展示 `scanned` 明细）；配置 GUI 已有 `ScanRangeDialog`（范围 + 密码）、`ScanRangeParser`、`DiscoverScannedItem`、`-ScanRanges/-TimeoutSec`。脚本侧（`H3C-Redfish-Lib.ps1`、`H3C-Discover.ps1`）已是新版，含品牌默认 IP 与 `scanned` 明细，FRU GUI 部署副本与仓库一致。

## 2. 目标 / 非目标

### 目标

1. 查看成功后，切到修改页**自动同步**字段，无需再次连接；同时保留“重新加载”按钮强制刷新。
2. 备份策略：**首次登录（该设备尚无备份）自动生成一份快照**；之后登录/提交**内容相同不重复备份**，有变化才新增。
3. 把配置 GUI 的新版扫描完整移植到 FRU GUI：扫描范围、可选密码、超时、候选与 `scanned` 明细、选中回填。

### 非目标

- 不修改 `scripts/*.ps1` 的对外参数（六个入口脚本 param 名称/类型/顺序/默认值不变）；本设计只使用脚本**已有**参数（`-User/-Pass/-TimeoutSec/-ScanRanges/-Json/-OutDir/-BackupFile`）。
- 不改配置 GUI（`H3CConfigGui`）与 BIOS 配置 GUI 的任何行为。
- 不做全量回归；每个任务只跑定向单测与对应单点手测（用户要求）。
- 不做备份自动清理/保留 N 份（本次不选该策略）。

## 3. 需求 A：查看 → 修改 字段同步

### 行为

- 查看成功（`Show` result `success=true`）后保存快照上下文：规范化主机、账号、设备号、IPMI 非敏感配置、`FruResult`、时间。SN 取 `result.Fields` 中 `Key == "product_serial_number"` 的值（与现有 `_loadedSn` 规则一致），空/`N/A` 视为未知。
- 从任意页切到“修改”页（`TabMain.SelectedIndex == 1`）时，若同时满足：
  1. 修改页当前无编辑数据（`_editRows.Count == 0`）；
  2. 当前连接输入（`TryCollectConnection` 的 host 规范化后、user、deviceId、IPMI enabled/tool/port/address/user）与快照上下文一致；
  
  则直接 `RenderFields(快照.FruResult)`，并设置 `_loadedHost/_loadedSn/_loadedDeviceId`，在修改页提示“已从查看页同步 HH:mm:ss”。不发新进程。
- 不满足时保持现状：修改页为空，提示点击“重新加载”。
- “加载当前值”按钮改名为“重新加载”，行为不变（总是跑一次 `Show` 并刷新）；同步后仍可点它强制获取设备最新值。
- 提交成功（`Set`）后用 `Set` 返回的 fields 更新快照，避免回切时看到旧值；`Show` 失败/超时不更新快照。
- 从备份恢复成功后同样用返回字段更新快照；若恢复结果拿不到字段，清空快照（宁可要求手动重新加载，也不让恢复前的旧值被自动同步回来）。
- host 使用 `FruArgsBuilder.NormalizeHost` 比较；user 区分大小写；密码不参与一致性判定（改了密码不影响已读到的字段值）。

### 关键点

- 快照必须在发起 `Show` 时记录“当时”的连接上下文（而不是解析回调时再读控件），避免用户中途改地址导致错配。
- 同步只填充，不触发任何写操作；跨主机恢复校验仍使用 `_loadedHost/_loadedSn`。
- 若用户在修改页已编辑后切走再切回，不得覆盖已编辑数据（`_editRows.Count > 0` 即不同步）。

## 4. 需求 B：备份策略（首次登录快照 + 内容去重）

### 规则

- 设备标识 `ident`：优先产品 SN；SN 为空时用规范化 host（与 `BackupManager` 现有命名规则一致）。
- 每次成功 `Show`（无论从查看页还是修改页“重新加载”）后：
  1. 查该 `ident` 的最近一份字段备份；
  2. 不存在 → 写一份登录快照 `<ident>-<yyyyMMddHHmmss>-backup.json`；
  3. 存在且字段内容相同 → **不写**；
  4. 存在但字段内容不同（设备被外部改过）→ 写新快照。
- 提交修改：仍由脚本用 `-BackupFile` 写备份。GUI 先比较“本次备份内容（编辑行的 OldValue + sn + host）”与最近备份：
  - 相同 → 不传 `-BackupFile`，复用最近那份备份路径（可能是登录快照）作为 `_lastBackupFile`，恢复入口仍可用；
  - 不同 → 传新的时间戳路径。
  - IPMI 模式脚本仍会通过 `-BackupDir` 产整块镜像，镜像不算“字段备份”，不受去重影响；`result.backupFile` 为空时回退到字段备份路径。
- 备份文件格式必须与脚本一致，保证“从备份恢复”可用：
  - 单行 JSON、UTF-8 BOM；
  - `{ "<apiKey>": "<value>", ..., "sn": "<sn>", "host": "<normalized-host>" }`；
  - 键为 API 键（与脚本 `$script:FruFields[*].Api` 一致）；
  - 只写 `result.Writable` 中的键（脚本只备份/恢复可写键）；值为空或 `N/A` 的键跳过，避免把展示占位值写回设备。
- 备份列表文案由“修改 FRU 自动生成”改为“登录快照 / 修改自动生成”；`BackupEntry` 类型不变。

### 实现位置

- `H3CFruGui.Core` 扩展 `BackupManager`（复用其命名/列表能力）：
  - `EnsureSnapshot(string host, string sn, FruResult result)` → `(string? path, bool created)`；
  - `TryReadFieldValues(string path)` / `AreSameFields(string path, IEnumerable<FruResultField> fields)`；
  - `Latest(string ident)` 返回最近字段备份。
- `FruResult.Field` 类型是 `FruResultField(Key, Label, Value)`（非设计初稿中的 `FieldItem`）。
- 去重比较只比字段键值（忽略 `sn`、`host` 与文件名）；区分大小写，与设备返回值一致。
- 写入目录不存在时创建；写失败只提示，不影响查看。

## 5. 需求 C：扫描同步配置 GUI 的新版逻辑

### 交互

- `ScanBmc_Click` 改为打开 `ScanRangeDialog`（新窗口，HandyControl 主题与现有页面一致），包含：
  - 扫描范围输入（逗号分隔 IP / CIDR），默认带入上次使用值；空则交给脚本默认（品牌默认 IP、缓存、常用网段、本机网段）；
  - 可选密码（默认带入当前密码框/已保存凭据），用于鉴权候选读取品牌/序列号；
  - 超时选择（默认 15 秒，可选 30/60 秒）；
  - 结果表格列：IP、端口、来源、品牌、型号、序列号、状态（已发现 / 需登录 / 未响应）；
  - 双击行或“使用该地址”回填；扫描中禁用输入并显示状态；可取消/关闭。
- 选中候选后回填：`HostBox` 用 `candidate.Base`（含 scheme/端口，脚本会归一）；`UserBox` 用本次扫描输入的账号；密码优先用扫描对话框里输入的密码，否则沿用当前密码框/已保存凭据。若只有 `scanned` 命中（`authRequired=true`）没有候选，也允许“使用该地址”。
- 扫描由对话框自己持有进程（不占用主窗口运行任务），扫描中禁用“使用该地址”；关闭窗口时若仍在扫描，提示并终止进程树，不做后台续跑。
- 上次扫描范围持久化到 `%AppData%\H3CFruGui\scan-ranges.json`（仅存范围文本，不存密码）。
- 注意：配置 GUI 的 `ScanRangeDialog` 实际没有密码输入框和超时控件（密码由构造函数传入、不过 `-TimeoutSec`），FRU 版本需要新增这两项 UI，而不是照搬。

### Core

- 从配置 GUI 移植（命名空间改为 `H3CFruGui.Core`，保持行为一致）：
  - `ScanRangeParser`（`Parse` / `SplitRaw`，非法项忽略或报错规则与配置 GUI 一致）；
  - `DiscoverScannedItem` 与 `scanned` 解析（配置 GUI 中 `DiscoverParser` 已含 `Scanned`）。
- 扩展 FRU `DiscoverParser`：`DiscoverResult` 增加 `Scanned`；`DiscoverCandidate` 字段对齐配置 GUI 的 10 字段（base/ip/port/scheme/user/vendor/product/serial/authRequired/source）。
- `FruArgsBuilder.Discover` 扩展为 `Discover(user, pass, scanRanges, timeoutSec, outDir)`：
  - `-User <u>`（空省略，脚本默认 admin）；
  - `-Pass <p>`（空省略；cmdlog 继续由 `Redact` 打码）；
  - `-TimeoutSec <n>`；
  - `-ScanRanges <r1,r2,...>`（空省略）；
  - 末尾 `-Json -OutDir <dir>`。
- 扫描输出目录沿用 `out\D<yyyyMMdd_HHmmss>`；结果为空/失败时按现有 Growl 文案提示，并附 `error`。

### 脚本侧

- 不修改脚本；只需保证打包时 `scripts/` 为仓库最新（`pack-gui.ps1` 已拷贝 `H3C-Discover.ps1`/`H3C-Redfish-Lib.ps1`）。

## 6. 约束与兼容

- 六个入口脚本 param 冻结不变；本设计不新增脚本参数。
- 现有 GUI 功能不得回退：候选回填、凭据保存/删除、IPMI 通道、恢复流程、进度条。
- 备份文件必须仍能被脚本 `Set -JsonFile` 恢复（格式见 4）。
- 单点测试策略：
  - Core/解析/备份：xunit 定向用例（`dotnet test --filter`）；
  - UI 流程：启动 GUI 手动单点（查看→切页、首次登录备份、扫描对话框），不做全量回归。

## 7. 验收标准

1. 查看成功 → 切修改页：字段立即可编辑；`cmdlog.txt` 只出现一次 `Show`；改地址/账号/设备号后切页不自动填充。
2. 首次登录某设备生成 1 份 `<ident>-<ts>-backup.json`；再次登录内容不变不再生成；设备字段被外部修改后登录新增 1 份；提交修改只在有变化时新增。
3. 扫描对话框：可填范围/密码/超时；结果展示 `scanned` 明细；选中候选回填地址；空结果友好提示；cmdlog 中密码显示 `***`。
4. 打包产物可启动，现有查看/修改/恢复/登录状态功能正常。

## 8. 我的默认决定（可在评审时修改）

- 备份“首次”按 `ident` 判定：该设备没有任何字段备份时生成第一份。
- 去重比较仅可比写字段键值（忽略 `sn/host`），区分大小写；登录快照跳过 `N/A`/空值键。
- 登录快照用 GUI 侧写文件（不新增脚本参数），格式对齐脚本；提交备份沿用脚本 `-BackupFile`。
- 修改页“加载当前值”按钮改名为“重新加载”，保留强制刷新能力。
- 扫描默认超时 15 秒，选项 15/30/60；范围持久化到 `AppData\H3CFruGui\scan-ranges.json`。
- 扫描取消 = 关闭对话框时终止扫描进程树，不支持后台继续。
- 恢复成功后若拿不到返回字段，则清空“查看快照”，修改页要求重新加载。
