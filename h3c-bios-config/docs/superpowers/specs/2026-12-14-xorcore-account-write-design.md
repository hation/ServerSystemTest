# 中科可控（XorcoreBMC）账号写能力开启 — 设计

日期：2026-12-14
状态：待评审
关联现状：`feat/multi-brand-redfish` 分支

## 1. 背景与意图（Why）

在中科可控（BMC 品牌识别为 `XorcoreBMC`）真机上，用户通过工具新增一个 BMC 账号时，
工具**整段跳过**账号写入并提示：

> 警告:账号写入已跳过:XorcoreBMC 品牌不支持通过 Redfish 管理账号，请在 BMC Web 手动维护

用户诉求原话：**"我只想新增一个账号，一直报错"**。即：希望工具能直接在这台机器上把账号建出来，
而不是被工具主动拒绝、必须去 BMC Web 手动维护。

根因（已定位）：

1. 品牌 profile 把中科可控的账号写能力写死为关闭：
   `h3c-bios-config/scripts/brands/xorcore.brand.json` →
   `"accountsWrite": false`、`"accountsCreate": "unsupported"`。
   `H3C-Config.ps1::Invoke-AccountWrites` 据此在入口整段跳过。
2. 复杂度关闭的**路由**把中科可控错误归入 H3C 老路径：
   `H3C-Redfish-Lib.ps1::Disable-PasswordComplexity` 的老路径判定里硬编码了
   `-or $brandName -eq 'XorcoreBMC'`，走 H3C HDM 的 `Oem.Public.PassWordRule` 等字段名；
   中科可控是 OpenBMC 风格，字段多半探测不到 → 复杂度关不掉 → 即使放开账号写，
   "简单密码"仍可能被设备 400 拒绝。
3. 配置读取路径写死接口名 `eth1`：`H3C-Config.ps1::Build-Catalog` 读当前网络值时用
   `Get-RfEthPath 'eth1'`；中科可控管理网口 Id 是 MAC 派生（如 `e8611ab00ee6`），
   → `GET .../EthernetInterfaces/eth1` 404，产生用户看到的 `读取 eth1 失败` 警告。
   （写网络时 `Invoke-NetworkWrite` 已按品牌 `managementInterface` 解析，仅读路径漏改。）

## 2. 目标（Goals）

- **G1** 中科可控账号创建/改密通过 Redfish **实际执行**，不再整段跳过。
- **G2** 账号通道走 **标准（OpenBMC 风格）** POST/PATCH 语义（create 用 POST 新账号）。
- **G3** 复杂度关闭对中科可控走**能命中 OpenBMC 的探测路径**，使"简单密码"也能建号；
  探测失败时输出人工步骤但**不阻断**建号。
- **G4** 消除读配置时写死 `eth1` 造成的 404/读取失败警告：`H3C-Config.ps1` 与
  `H3C-CheckAll.ps1` 的读路径均改按品牌 `managementInterface` 解析，为空时回退 `eth1`。

## 3. 非目标（Non-goals / Anti-goals）

- 不做真机只读探测（用户已明确"直接开启，不做探测"）。
- 不改其它品牌（H3C/Dell/HPE/Huawei/Lenovo/Inspur/Unknown）的能力与行为。
- **不引入 If-Match/ETag 通道改造**：那是另一计划
  `2026-12-12-config-gui-password-and-window.md` 的"子系统 B"，依赖 xorcore 会话的
  `-Headers`/`Get-RfEtag` 合并；本设计**不得依赖未合并代码**。
- 不改 GUI（C#）：GUI 通过调用脚本工作；脚本能力打开后 GUI 自然生效。
  （若 GUI 另有"隐藏账号组"的独立逻辑，另立任务，见开放项。）
- 不新增功能：仍沿用既有"创建 + 改密"两种账号写入动作，不做删除/角色变更。

## 4. 约束（Constraints）

- 中科可控为 OpenBMC 风格 HDM，仓库内**无官方账号 API 文档**
  （`docs/redfish-manual/vendors/xorcore/` 仅 BIOS 手册）。
- canonical 源在 `shared/`：`shared/powershell/brands/xorcore.brand.json` 与
  `shared/powershell/H3C-Redfish-Lib.ps1`；修改后必须在仓库根执行
  `build/Sync-Shared.ps1` 物化，并 `build/Test-SharedSync.ps1` 退出码为 0。
- 禁止删除任何用户文件。
- 分支并发：其它会话在 `feat/multi-brand-redfish` 上持续提交；本工作须在**隔离 git worktree**
  中完成，落地前 `git status` 确认目标文件无并发改动。

## 5. 设计决策（What）

### D1 品牌能力翻转 — `xorcore.brand.json`

- `accountsWrite`: `false` → `true`
- `accountsCreate`: `"unsupported"` → `"post"`
- `passwordPolicyWrite`: `"unsupported"` → `"standard"`
- 若存在 `accountsWriteReason`（中科可控当前无此字段），一并去除。

> 说明：`passwordPolicyWrite` 当前在代码中**未被消费**（仅 profile/文档存在），
> 本设计**不**把它改成路由开关（避免影响 Inspur 等既有品牌），路由改动见 D2。

### D2 复杂度路由 — `H3C-Redfish-Lib.ps1::Disable-PasswordComplexity`

- 把中科可控从"H3C 老路径"分组移出，使其走标准探测
  `Invoke-RfStandardPasswordComplexityDisable`。
- 具体做法（**最小改动**）：老路径判定条件里移除 `-or $brandName -eq 'XorcoreBMC'`；
  其余分支不动（保住 H3C/未知走老路径、其它标准品牌走标准路径的现状）。
- **命中率增强（本设计内的必要补充，非子系统 B）**：中科可控是未知字段结构的 OpenBMC，
  标准路径现有候选只覆盖 PasswordPolicy 标准字段与内嵌 PasswordPolicy，可能漏掉 OEM 结构。
  为在"不探测"前提下尽量命中，给中科可控的标准探测**追加**两类候选（均遵循
  "字段存在于响应才 PATCH，写后读回校验"的既有安全语义）：
  1. AccountService 顶层的复杂度布尔字段安全子集（不含 `Enabled`/`PasswordPolicyEnabled`）；
  2. `Oem.<节点>.PassWordRule.<字段>` 与 AccountService 顶层 `Oem.Public.PassWordRule.<字段>`
     （沿用老路径已识别的字段名，但**只作为标准路径的补充候选**）。
  - **不得** PATCH 会关闭整个账号策略的 `Enabled`/`PasswordPolicyEnabled`（安全边界）。
- 若所有候选均未命中、从未发出 PATCH：沿用既有行为——输出人工步骤
  （`LastComplexityManualSteps`），**继续建号**，不阻断。

> 与"子系统 B"的协调：本设计只在**中科可控**路径上补充候选；子系统 B（Task B2）是为
> "所有标准品牌"补兜底候选。二者若都落地，需去重合并；本设计实现时须在代码注释标注来源，
> 便于后续合并。

### D3 读路径接口名解析 — `H3C-Config.ps1` + `H3C-CheckAll.ps1`

- 读当前网络值时，接口名优先取统一资源解析结果 `$script:RfRes.ManagementInterface`
  （品牌 profile `resources.managementInterface` = `first-enabled`）；为空才回退 `'eth1'`。
- 复用既有 `Get-RfEthPath`（已对 `RfRes.EthernetInterfaces` 做大小写不敏感匹配，
  找不到再按 ManagerId 构造）。目标是中科可控不再触发 `eth1` 404 警告，
  且 H3C 等既有品牌行为不变。
- **覆盖两个入口**（用户确认）：`H3C-Config.ps1::Build-Catalog` 读当前值处，与
  `H3C-CheckAll.ps1:332`（bmc_ip_source / bmc_mgmt_port）处，均做同一处解析。
- **范围边界**：只改"读当前值"用的**资源路径**；**不改**网络行的 `interface` 标识来源
  （仍来自 manifest/config），避免打破 Apply 的 config 匹配与既有断言。

### D4 账号门控

- `accountsWrite=true` 后，`Invoke-AccountWrites` 门控对中科可控不再触发；其它品牌仍按能力门控。
- 不改现有"跳过"文案逻辑（保留给真正不支持的品牌，如 `accountsWrite=false` 的 Inspur/Unknown）。

## 6. 影响面（待改文件）

| 文件 | 改动 |
|------|------|
| `shared/powershell/brands/xorcore.brand.json`（canonical） | D1 能力翻转 |
| `shared/powershell/H3C-Redfish-Lib.ps1`（canonical） | D2 路由 + 中科可控候选补充 |
| `h3c-bios-config/scripts/H3C-Config.ps1` | D3 读路径接口名解析 |
| `h3c-bios-config/scripts/H3C-CheckAll.ps1` | D3 读路径接口名解析（CheckAll 入口） |
| `h3c-bios-config/scripts/brands/xorcore.brand.json`、`h3c-bios-config/scripts/H3C-Redfish-Lib.ps1` | 由 `Sync-Shared.ps1` 物化（不手改） |
| `h3c-bios-config/tests/test-xorcore-config.ps1` | 原断言含 `accountsWrite=false 零账号读取` → 改为 `accountsWrite=true` 实际建号 + 复杂度行为 |
| `h3c-bios-config/tests/test-multibrand-accounts.ps1`（如含中科可控断言） | 同步能力期望 |
| `h3c-bios-config/tests/Mock-Redfish-Server.ps1` | 见 D3a/D2a：为 `-Brand Xorcore` 提供可证伪的接口/复杂度样本 |
| `h3c-bios-config/docs/使用手册-命令版.md` / 品牌能力表（如有） | 中科可控账号能力由"不支持"改为"支持" |
| 物化外溢：`aoto-dev-ops/vendor/*`（由 `Sync-Shared` 生成） | 同源共享库一并变化，属预期（见 §10 Q2） |

## 7. 风险（Risks）

- **R1** 真机 `AccountService/Accounts` 可能不接受 POST（未探测）→ 工具会尝试并显示设备的真实 4xx
  错误（不再静默跳过）；不破坏设备数据。
- **R2** 标准/OEM 候选在中科可控字段名仍不匹配 → 复杂度关不掉，"简单密码"可能仍被拒；
  此时给出手动步骤，账号写入本身不阻断。
- **R3** 并发：其它会话同改共享文件 → 用隔离 worktree 规避。

## 8. 开放项 / 待确认（Open items）

- O1：GUI 侧是否有独立的"账号组隐藏"逻辑需要同步？（本设计不改 GUI；若需要，另立任务。）
- O2：复杂度关闭失败时是否要阻断建号？（本设计：**不阻断**，仅提示。）

## 9. 验收（Acceptance）

- A1：`git grep` 确认中科可控不再出现在老复杂度路径；profile 三项能力已翻转。
- A2：`build/Sync-Shared.ps1` + `build/Test-SharedSync.ps1` 退出码 0。
- A3：Mock 驱动的 `test-xorcore-config.ps1`、`test-multibrand-accounts.ps1`、`test-http-layer.ps1`、
  `test-accounts.ps1` 全绿。
- A4：Mock（`-Brand Xorcore`）配置流程中，新增账号被实际 POST、复杂度关闭被实际 PATCH（或给出人工步骤），
  且不再出现"账号写入已跳过"与 `eth1` 404 警告。
- A5：真机（用户）新增一个账号成功；如需复杂度，脚本给出可读的手动步骤。

## 10. Builder-check 决议（2026-12-14）

经独立 builder 复查，确认文档对代码描述属实（门控 1187、legacy 判定 2005、`Build-Catalog` 硬编码 `eth1` 681、
`passwordPolicyWrite` 确未被消费、`test-multibrand-accounts.ps1` 无中科可控账号断言）。
以下为决议：

- **Q1（eth1 如何证伪）→ 我的裁定**：现有 Mock 对任意 `EthernetInterfaces/<id>` 都返回 200，
  故 `-Brand Xorcore` 下读 `eth1` 不会被判失败、无法复现警告。**新增 D3a**：让 `-Brand Xorcore` 的 Mock
  只暴露真实 MAC 派生接口 id（如 `1`），对 `eth1` 返回 404；使"警告复现 → 修复后消失"可在测试中断言。
- **Q2（外溢 aoto-dev-ops）→ 用户裁定**：**接受外溢**。`shared/` 为单一事实源，`Sync-Shared`
  一并物化给 `aoto-dev-ops/vendor/*`；不在 aoto-dev-ops 侧单独验证。
- **Q3（D2 候选无法验证）→ 我的裁定**：现有 Mock 不暴露任何复杂度字段。**新增 D2a**：为 `-Brand Xorcore`
  的 Mock 增加一条可命中的标准/OEM 复杂度字段（如 PasswordPolicy / `Oem.<节点>.PassWordRule.<字段>`），
  使标准探测可被验证；另加一条"全部候选不命中 → 输出人工步骤且不阻断"的负向用例。
- **Q4（接口名语义）→ 我的裁定**：**D3 只改"读当前值"用的资源路径**（`ManagementInterface` 优先，回退 `eth1`），
  **不改**网络行的 `interface` 标识来源（仍来自 manifest/config），避免打破 Apply 的 config 匹配与既有断言。
- **Q5（CheckAll 也硬编码 eth1）→ 用户裁定**：**纳入 G4 范围**，`H3C-CheckAll.ps1` 的 eth1
  硬编码一并修（见 D3）。

### 新增子决策

- **D2a（Mock 复杂度样本）**：`-Brand Xorcore` 的 Mock 增加可命中的复杂度字段，供标准探测验证；
  不改默认（非 Xorcore）Mock 行为。
- **D3a（Mock 接口样本）**：`-Brand Xorcore` 的 Mock 只暴露真实接口 id，`eth1` → 404；
  不改默认 Mock 行为。
