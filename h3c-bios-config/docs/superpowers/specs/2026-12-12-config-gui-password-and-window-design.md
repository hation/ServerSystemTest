# 2026-12-12 配置 GUI：简单密码创建账号失败 + 配置页窗口溢出 修复设计

## 1. 背景与证据

### 问题 1：admin/Admin123 创建账号失败

现场结果（`%TEMP%\H3CConfigGui\config-apply20261212_142917_863\result.json`）：

- 账号行失败，BMC 返回 `HTTP 400`：
  `Base.1.4.0.PropertyValueError`，
  `Resolution: the value of password should not contain username`。
- 同一批次警告：`密码复杂度校验未关闭：密码复杂度校验无法通过 API 关闭，请通过 BMC Web 界面手动关闭（账号/安全 → 密码策略 → 复杂度校验）；账号创建仍会继续`。
- 同批次快照（`C:\h3c-config-gui\backups\bios-snapshot-CL5492035261900004-20261212-142908-608.json`）记录 `brand = Huawei`；设备型号 `RH5260V6`。

根因链（已按代码逐段核对）：

1. 设备被识别为 Huawei，`Disable-PasswordComplexity` 走 `Invoke-RfStandardPasswordComplexityDisable`（标准品牌路径）。
2. Huawei 手册 3.6.2 明确 `PATCH /redfish/v1/AccountService` 必须携带 `If-Match`（ETag）。
   当前 [Patch-Rf](file:///C:/Users/ganxin01/Documents/trae-work/ServerSystemTest/h3c-bios-config/scripts/H3C-Redfish-Lib.ps1#L1437-L1443) 不支持 `If-Match`，PATCH 被设备拒绝。
3. 标准路径末尾无条件写入 `$script:LastComplexityManualSteps`，而 [H3C-Config.ps1](file:///C:/Users/ganxin01/Documents/trae-work/ServerSystemTest/h3c-bios-config/scripts/H3C-Config.ps1#L753-L761) 优先展示手动步骤 → 真实 HTTP 错误被掩盖，现场只看到“无法通过 API 关闭”。
4. 复杂度校验实际仍开启 → `Admin123` 含用户名 `admin`，被 BMC 按复杂度策略拒绝。

### 问题 2：配置页标题栏溢出屏幕

[ConfigWindow.xaml](file:///C:/Users/ganxin01/Documents/trae-work/ServerSystemTest/h3c-bios-config/gui/src/H3CConfigGui/ConfigWindow.xaml#L1-L10) 固定 `Width=1100 Height=920`，且 `WindowStartupLocation=CenterScreen`。
1080p 屏幕在 125% 缩放下工作区高度约 864 DIP，920 > 864，窗口按中心对齐后顶部为负值，标题栏被顶出屏幕，无法拖动。

## 2. 目标

- 在设备允许关闭密码复杂度时，一键设置先关闭复杂度、再创建/重置账号，使 `admin/Admin123` 这类简单密码可用。
- 关闭失败时，界面/结果中必须给出真实 API 失败原因 + 可执行的人工步骤，而不是笼统提示。
- 配置页在任何常见分辨率/缩放下都完整落在工作区内并居中展开，标题栏可见、可拖动。

## 3. 非目标

- 不修改 BMC 自身的密码规则，不绕过设备策略。
- 不改登录页、FRU 页的窗口行为。
- 不改账号数据模型、Excel 模板/导入导出格式、结果 JSON 结构。
- 不改变 H3C/XorcoreBMC 既有候选顺序与既有成功路径的消息。

## 4. 方案

### 4.1 密码复杂度关闭（脚本层）

1. `Patch-Rf` 增加可选 `-IfMatch` 参数，透传到 `Invoke-CurlRaw -Headers`（该层已支持自定义头与临时头文件）。
2. 新增辅助函数：
   - `Get-RfETag -Path`：对同路径发 GET，从响应头解析 `ETag`；缺失返回空串。
   - `Patch-RfIfMatch -Path -Json`：先取 ETag；有值则带 `If-Match` PATCH；无值则按原方式 PATCH。若返回 412/428 且本次带了 If-Match，则重新取 ETag 再试一次；仍失败则抛出最后一次原始错误。
3. `Disable-PasswordComplexity` 中所有“关闭复杂度”的 PATCH（legacy 候选 0 / 1a / 1c / 1d / 2，standard 的 PasswordPolicy 端点、内嵌 PasswordPolicy、Oem 字段）统一改用 `Patch-RfIfMatch`。
4. 标准品牌路径追加两个兜底候选（仅追加，不调整现有顺序）：
   - AccountService 顶层布尔复杂度字段，使用**安全子集**：
     `PasswordComplexityCheck` / `RequireComplexity` / `ComplexityEnabled` /
     `EnableComplexity` / `PasswordComplexityEnabled` / `PasswordStrengthCheck` /
     `PasswordComplexityCheckEnabled`；
     **不含** `Enabled` / `PasswordPolicyEnabled`（避免误关整个密码策略，保持现有守护测试语义）；
   - `Oem.<任意节点>.PassWordRule.<字段>` 嵌套结构（兼容类 H3C 形态的设备）。
   - 若所有候选都未命中、从未发出 PATCH，`LastComplexityError` 写入诊断：
     `未发现可写复杂度字段（已探测：AccountService 顶层 / Oem / PasswordPolicy）`。
5. 错误呈现：
   - `Invoke-AccountWrites` 在 `complexityOk = false` 时，警告中同时包含 `LastComplexityError`（真实 API 错误）与 `LastComplexityManualSteps`（人工步骤）；两者都有时不再互相覆盖。
6. 账号写入失败友好化：
   - `Ensure-Account` 的 POST/PATCH 收到 400 且 `Resolution/Message` 含 `should not contain username` 时，将原因翻译为：
     `密码包含用户名（BMC 复杂度策略禁止）；请先关闭密码复杂度，或改用不含用户名的密码`。
   - 保留原始错误文本在日志中，便于现场定位。

### 4.2 配置页窗口（GUI 层）

- 在 `H3CConfigGui.Core` 新增纯函数 `WindowSizing.Fit`：
  输入首选宽高、工作区宽高、边距、最小宽高；宽、高**各自独立**收敛到
  `[MinWidth, 工作区宽-2×边距]` / `[MinHeight, 工作区高-2×边距]`（不保持宽高比）。
  工作区取 `SystemParameters.WorkArea`（主屏）。
- `ConfigWindow` 构造完成后调用该函数设置 `Width/Height`；保留 `WindowStartupLocation=CenterScreen`（WPF 在 Show 时按最终尺寸居中）。
- XAML 增加 `MinWidth=900`、`MinHeight=600`，避免小屏被裁到不可用。

## 5. 测试

### 脚本（PS）

- Mock 增加“AccountService 必须 If-Match”的模式（可复用现有 ETag 校验逻辑）：
  - `Disable-PasswordComplexity` 返回 true；
  - 请求带 `If-Match` 且与 GET 返回的 ETag 一致；
  - 读回 `PasswordComplexityCheckEnabled=false`。
- 回归：响应无 ETag 的设备维持原行为（不带 If-Match 也能关闭复杂度）。
- 标准路径失败时，warnings 同时包含真实 HTTP 错误与人工步骤。
- `should not contain username` 错误被翻译成可读提示。

### GUI（C#）

- `WindowSizing.Fit` 单测：
  - 1536x824 工作区（1080p@125%）→ 高度 ≤ 824-2×边距；
  - 大屏不缩小；
  - 极小工作区不低于最小宽高。

### 现场验收

- 在 `10.0.0.10`（RH5260V6）重跑一键设置 `admin/Admin123`，确认账号创建/重置成功。
- 用 125% 缩放打开配置页，确认窗口居中、标题栏可见、可拖动。

## 6. 约束

- 必须保持脚本对外接口不变（参数名/顺序/默认值），GUI 调参不受影响。
- 脚本改动需按函数所在 lib 同步文档中的行号引用。
- 打包前先跑定向测试；发布时递增 `gui/VERSION` 补丁号并产出两个 zip（使用版 + 带版本留档版）。

## 7. 已定调用（实现者按此执行）

- If-Match 只用于复杂度相关 PATCH，不改变 `Patch-Rf` 对其他写入（BIOS/网络/协议）的默认行为。
- 不自动改写用户密码（如自动追加字符），避免“界面密码”与“设备密码”不一致。
- 仅收敛 `ConfigWindow` 尺寸，登录页不动。
- 若设备既不返回 ETag 又拒绝关闭复杂度，则保留“人工关闭”路径，但必须展示真实错误。

## 8. 构建者复查结论（需在实现时遵守）

1. **根因证据强度**：现网结果只证明“复杂度未关闭”，未直接证明失败状态码。实现一次性落地
   “If-Match 支持 + 候选补齐 + 真实错误透出”；修复后现场重跑时，日志会直接给出真实原因。
   若仍失败，按透出的错误做最小追加，不推翻本设计主体。
2. **“密码不能包含用户名”与复杂度的关系**：按“同属复杂度策略”实现（关闭复杂度后该限制应失效）；
   若设备独立执行该规则，则通过 §4.1.6 的明确提示交付，不承诺绕过设备策略。
3. **标准路径顶层候选**：使用安全子集（排除 `Enabled` / `PasswordPolicyEnabled`），
   保持 `test-multibrand-accounts.ps1` 的守护断言不变；H3C/XorcoreBMC legacy 路径行为不变。
4. **零字段场景**：必须写入诊断文案（见 §4.1.4），不能只留下笼统的“无法通过 API 关闭”。
5. **窗口收敛**：宽高独立裁剪、取主屏 `SystemParameters.WorkArea`，不做等比缩放。
6. **共享层纪律**：`scripts/H3C-Redfish-Lib.ps1` 是 `shared/powershell/H3C-Redfish-Lib.ps1` 的物化副本，
   改动必须落在 `shared/powershell/` canonical，再执行 `build/Sync-Shared.ps1` 并跑 `build/Test-SharedSync.ps1`；
   `scripts/H3C-Config.ps1` 不在映射表内，可直接修改。
7. **版本**：打包读取 `gui/VERSION`（当前 1.13.4），本次为修复，递增为 `1.13.5`；
   产出 `dist/h3c-config-gui.zip` 与 `dist/h3c-config-gui-v1.13.5.zip` 两个内容一致的包。
