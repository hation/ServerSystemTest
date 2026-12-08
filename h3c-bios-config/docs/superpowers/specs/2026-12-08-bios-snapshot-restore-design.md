# BIOS 配置快照与恢复 设计文档

- 日期：2026-12-08
- 状态：待评审
- 影响版本：1.6.0（新功能，次版本号 +1）

## 1. 目标

逐项实测 Redfish 接口（PATCH Bios/Settings、账号、BMC 网络等）前，先对整机 BIOS 配置拍快照；测试结束后按快照**差异回写**待生效设置并重启，使 BIOS 配置回到测试前状态，且全过程可复核。

新增独立脚本 `scripts/H3C-Bios-Snapshot.ps1`，三个动作：

| Action | 作用 | 是否写设备 |
|---|---|---|
| `Snapshot` | 读取当前 BIOS/设置/网络/账号/密码策略，落盘 JSON 基线 | 否（只读） |
| `Restore` | 按快照差异回写 `Bios/Settings`，可选重启并复核 | 是（PATCH + 可选 Reset） |
| `Verify` | 对比当前 `Bios.Attributes` 与快照基线，判定是否已恢复 | 否（只读） |

## 2. 非目标

- 不使用 `Bios.ResetBios`（该动作恢复出厂默认，不能还原自定义配置）。
- 不使用 `Bios.ChangePassword`（不可逆；账号密码 Redfish 读不回来，本工具不恢复账号与密码）。
- 不恢复账号增删/密码/密码策略（只记录、不写回，报告中列为 `skipped`）。
- 不恢复 BMC 静态地址明细（eth0/eth1 的地址字段）；网络仅支持在显式开关下恢复 eth1 的 `AddressOrigin`。
- 不做增量/差分备份格式；快照是完整 JSON 文档。

## 3. 反目标（即使能跑也算失败）

- 恢复时把「测试用临时值」误写进配置，或把快照里不存在的字段写进 Settings。
- 恢复过程触发 `ResetBios` / `ChangePassword`。
- 在序列号不一致的机器上执行 Restore（拿 A 机快照恢复 B 机）而无任何拦截。
- 写入未经注册表允许值校验的字段，导致批量 400。
- `-Reboot` 后不等待生效就报成功。
- 快照文件包含账号密码或 Token。

## 4. 前提与可复用能力

- Windows PowerShell 5.1 + `curl.exe`；HTTP 全走 `H3C-Redfish-Lib.ps1`（`Connect-HDM` / `Get-Rf` / `Patch-Rf` / `Post-Rf` / `Get-BiosRegistry` / `Get-AllowedValues` / `Test-ValueAllowed` / `Get-LocalPassword`）。
- 事实：
  - `GET /redfish/v1/Systems/1/Bios` 的 `Attributes` = 当前生效值；
  - `GET/PATCH /redfish/v1/Systems/1/Bios/Settings` = 待生效值，重启后生效；
  - **H3C 真机在无待生效变更时，`Bios/Settings` 可能不返回 `Attributes` 字段**（mock 用 `-NoSettingsAttributes` 模拟）；因此恢复差异必须以 `Settings.Attributes` 优先、`Bios.Attributes` 兜底计算基线。
  - eth1 切换 `AddressOrigin` 的 PATCH 只能带 `AddressOrigin`，带地址字段会被 400 `IPMI.1.0.DHCPEnabled` 拒绝。
- 测试用 `tests/Mock-Redfish-Server.ps1`（已覆盖 Bios / Settings / eth0 / eth1 / Accounts / PasswordPolicy，PATCH 落 StateFile）。

## 5. 命令接口

```powershell
H3C-Bios-Snapshot.ps1 -Action Snapshot [-Base <url>] -User admin [-Pass <pwd>] [-PasswordFile <json>]
                      [-SnapshotPath <json>] [-OutDir <dir>] [-Json]

H3C-Bios-Snapshot.ps1 -Action Restore -SnapshotPath <json> [-Base <url>] -User admin [-Pass <pwd>]
                      [-Reboot] [-RebootTimeoutSec 900] [-IncludeNetwork] [-AllowIrreversible]
                      [-Force] [-Yes] [-OutDir <dir>] [-Json]

H3C-Bios-Snapshot.ps1 -Action Verify -SnapshotPath <json> [-Base <url>] -User admin [-Pass <pwd>]
                      [-Force] [-OutDir <dir>] [-Json]
```

- `-Base` 为空时沿用 `Connect-HDM` 的自动发现（与现有脚本一致）。
- `Snapshot` 未传 `-SnapshotPath` 时默认写 `outputs\bios-snapshot-<SN|unknown>-<yyyyMMdd-HHmmss>.json`，并打印完整路径。
- `Restore` / `Verify` **必须**显式传 `-SnapshotPath`（禁止自动挑最新文件，避免恢错机器）。
- `-Yes`：保留与项目其他脚本一致的非交互开关（Restore 默认不做额外交互确认；`-Yes` 仅用于统一调用风格与未来扩展）。
- `-Json`：stdout 输出单个 JSON 对象；`-OutDir`：同时写 `<OutDir>\result.json`（UTF-8 BOM），与现有 GUI 约定一致。

### 退出码

| 码 | 含义 |
|---|---|
| 0 | Snapshot/Restore 成功；Verify 一致 |
| 1 | 参数/连接/读写错误 |
| 2 | Verify 发现差异（仅 Verify） |
| 3 | 被安全护栏拦截（序列号不一致、`-IncludeNetwork` 未配 `-AllowIrreversible`） |

## 6. 快照文件格式

```json
{
  "version": 1,
  "createdAt": "2026-12-08T10:00:00+08:00",
  "base": "http://10.0.0.10",
  "server": { "serialNumber": "9800200308400719", "model": "H3C UniServer R4930 G5", "biosVersion": "5.51" },
  "bios": { "etag": "W/\"...\"", "attributes": { "IOMMU": "Disabled", "...": "..." } },
  "settings": { "etag": "W/\"...\"", "attributes": { "IOMMU": "Disabled", "...": "..." } },
  "network": {
    "eth0": { "macAddress": "...", "interfaceEnabled": true, "ipv4Addresses": [ { "address": "...", "addressOrigin": "Static", "subnetMask": "...", "gateway": "..." } ] },
    "eth1": { "...": "同 eth0 结构" }
  },
  "accounts": [ { "id": "1", "userName": "admin", "roleId": "Administrator", "enabled": true, "locked": false } ],
  "passwordPolicy": { "minLength": 8, "enabled": true }
}
```

- `version` 固定 1；Restore/Verify 读到其他版本直接报错（exit 1）。
- `etag` 通过响应头记录，仅作排查信息，**不用于** `If-Match`，避免真机 ETag 抖动导致恢复失败。
- `network` 只保留展示与网络恢复所需字段（`MACAddress`、`InterfaceEnabled`、`IPv4Addresses`），避免整份文档过大。
- `accounts` **绝不包含密码**；`passwordPolicy` 原样保存（含 Oem）。
- 单项资源读取失败：字段置 `null` 并在控制台提示，不中止 Snapshot（BIOS 两项读取失败除外，必须成功）。

## 7. Restore 设计

### 7.1 安全护栏（任一命中 → exit 3，不写设备）

1. 快照 `server.serialNumber` 与当前 `Systems/1.SerialNumber` 均非空且不一致；仅 `-Force` 可跳过。
2. 同时传 `-IncludeNetwork` 但未传 `-AllowIrreversible`。

### 7.2 差异计算（只写差异）

对快照 `settings.attributes` 的每个字段：

```
target = 快照 settings.attributes[field]
base   = 当前 Settings.Attributes[field]（若存在）
         否则 当前 Bios.Attributes[field]（Settings 无待生效字段时兜底）
若 [string]base -eq [string]target → 跳过（无差异）
否则进入候选 patch
```

候选字段再经两道校验，任一失败 → 记入 `skipped`（附原因），不写入：

1. `Test-ValueAllowed -Name <field> -Value <target>` 为真（注册表优先 + 内置参考表兜底）；
2. 当前 `Settings.Attributes` 或 `Bios.Attributes` 中存在该字段（防止向不支持的字段发 PATCH）。

差异集合为空 → 输出「当前配置与快照一致，无需恢复」，exit 0。

### 7.3 回写与复核

1. 一次 `PATCH /redfish/v1/Systems/1/Bios/Settings`，body 仅含 `{ "Attributes": <差异子集> }`。
2. 回读 `Bios/Settings`，逐字段核对是否等于 target；不一致字段计入 `warnings`。
3. `-Reboot` 时：`POST /Systems/1/Actions/ComputerSystem.Reset`，body `{ "ResetType": "ForceRestart" }`；随后每 10 秒轮询 `GET /Systems/1/Bios`，直到本次回写字段全部等于 target 或超过 `-RebootTimeoutSec`；超时 exit 1 并打印仍不一致字段。
4. 未传 `-Reboot` 时明确提示：设置已提交，**需重启后生效**；并给出复核命令（`-Action Verify`，重启后执行）。

### 7.4 网络恢复（可选，默认关闭）

仅在 `-IncludeNetwork -AllowIrreversible` 时执行：

- 读取当前 eth0/eth1；若快照 `eth1.IPv4Addresses[0].AddressOrigin` 与当前不同 → `PATCH eth1 { IPv4Addresses:[{ AddressOrigin: <快照值> }] }`（只带来源，避免 400）。
- eth0 与地址/掩码/网关字段不恢复，记入 `skipped`（原因：真机只读或存在断连风险）。
- 网络恢复会中断当前连接风险，控制台打印醒目提示。

### 7.5 永不执行的写操作

`Bios.ResetBios`、`Bios.ChangePassword`、账号 PATCH/POST/DELETE、`PasswordPolicy` PATCH。实现中不得出现这些端点字符串（测试用静态校验）。

## 8. Verify 设计

1. 护栏同 7.1 第 1 条（序列号不一致 → exit 3，`-Force` 可跳过）。
2. `GET Bios`，对快照 `bios.attributes` 每个字段比较当前值；收集 `differences: [{ field, expected, actual }]`。
3. 差异为 0 → 「配置与快照一致」，exit 0；否则打印差异表，exit 2。
4. 附加信息（不影响退出码）：当前 `Bios/Settings` 与快照 `settings.attributes` 的待生效差异，提示是否还有未重启生效项。

## 9. 输出与日志

- 控制台：动作标题、连接地址、服务器 SN/型号、快照路径、差异/回写/跳过/警告分组、后续操作提示。
- `-Json` stdout 契约：

```json
{
  "success": true,
  "action": "Restore",
  "code": 0,
  "snapshotPath": "outputs\\bios-snapshot-9800-20261208-100000.json",
  "server": { "serialNumber": "9800", "model": "R4930 G5", "biosVersion": "5.51" },
  "changes": [ { "field": "IOMMU", "expected": "Disabled", "actual": "Enabled" } ],
  "patched": [ "IOMMU" ],
  "skipped": [ { "field": "admin", "reason": "账号/密码不可经 Redfish 还原" } ],
  "warnings": [],
  "error": null
}
```

- `success = (code -eq 0)`；`-OutDir` 时同一对象写入 `result.json`（UTF-8 BOM）。
- 日志与输出中不得出现密码、Token。

## 10. 可测试性

新增 `tests/test-bios-snapshot.ps1`，用 `tests/Mock-Redfish-Server.ps1` 的 `Start-Mock`（Basic，127.0.0.1:19080），以子进程方式调用脚本验证：

1. Snapshot 生成合法 JSON（version=1、含 bios/settings attributes、账号无 Password 字段）；
2. 未改动时 Verify exit 0；
3. 篡改快照期望值（`bios.attributes`）后 Verify exit 2 且差异含该字段；
4. PATCH Settings 模拟"测试改动"后 Restore 回写，Settings 恢复为快照值，且 mock 日志无 ResetBios/ChangePassword；
5. 再次 Restore → 无差异、不产生第二次 PATCH；
6. 快照 SN 不一致 → Verify exit 3；
7. `-IncludeNetwork` 未配 `-AllowIrreversible` → exit 3；
8. 快照含当前不存在的字段 → Restore 跳过、exit 0、`skipped` 含该字段；
9. `-Reboot` 时产生 `POST .../ComputerSystem.Reset` 且 exit 0。

测试登记到 `tests/run-all.ps1` 固定数组末尾。

## 11. 文档与交付

- `docs/使用手册-命令版.md`、`docs/使用手册-详细讲解版.md` 增加「BIOS 快照与恢复」章节：命令示例、快照文件位置、Restore 差异回写原理、`-Reboot`、网络开关、退出码、故障排查。
- `cmd.txt`、`docs/cmd.txt` 增加三条命令示例（Snapshot / Restore+Reboot / Verify）。
- `VERSION` 1.5.0 → 1.6.0；`pack.ps1` 打包验证（scripts 自动纳入，无需改 pack）。

## 12. 留给实现者的决定

- 控制台表格的具体列宽与措辞。
- 回写后回读的等待策略（是否 2 次重试）。
- 网络恢复提示文案。
- `-Yes` 的具体占位语义（当前不做额外交互确认）。
