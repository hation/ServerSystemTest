# H3C-FRU-Gui v1.1.2 — 备份命名改产品 SN — 交付记录

日期：2026-12-08
状态：SDD 全流程交付（计划任务全部落地 + 整支复查 + 复查修复波）；自动化验证通过，**实机验证待办**（见下）

## 交付内容（一句话）

v1.1.2：FRU 备份（字段备份 JSON 与 IPMI EEPROM 镜像）命名由 IP/主机名改为**产品 SN**，恢复时的跨主机校验同步改为比对 SN，并向后兼容旧 IP 命名的备份。

## SN 命名规则

| 项 | 规则 |
|---|---|
| 字段备份文件名 | `<SN>-<时间戳>-backup.json`（如 `SN12345-20261208120000-backup.json`） |
| IPMI 镜像文件名 | `FRU-<SN>-<时间戳>.bin`（如 `FRU-SN12345-20261208120000.bin`） |
| 字符清洗 | 非法字符 `[^A-Za-z0-9._-]` 一律替换为 `-`；**保留大小写**（SN 大小写敏感，比对用 `-cne`/`Ordinal`） |
| SN 取不到 | 脚本侧（`H3C-IpmiFru.ps1` 的 `Get-IpmiSnPart`）SN 空/全空白 → 回退主机部分（`Get-IpmiHostPart`，小写） |
| SN 全空白（GUI） | `BackupManager.SnPart` 全空白 → `unknown`（清洗前判定，避免清洗后变成 `-`） |
| 字段备份内 SN | JSON 顶层新增 `sn` 键（当前设备产品 SN），恢复时用于归属校验；读取时 `.Trim()`（对齐脚本侧 `Trim()`） |

## 兼容性

- **旧命名备份不迁移**：既有 `<IP/主机名>-<ts>-backup.json`、`FRU-<IP>-<ts>.bin`、旧 `<...>-backup.bin` 仍能被 GUI 列表识别（`BackupManager` 双命名解析），照常可恢复。
- **校验回退**：备份文件无 `sn` 键，或当前 SN 未知（未加载/回读缺 SN）→ 回退按 HDM 地址（host）校验。
- **旧脚本不兼容新备份**：v1.1.1 及以前的 `H3C-FRU.ps1` 会把新备份的顶层 `sn` 当未知 FRU 字段而报「不是有效的 FRU 字段」；脚本与 GUI 需成套升级。

## 行为边界（已知且为设计意图）

- 修改 `product_serial_number` 之后再回滚到**修改前**的备份会被 SN 校验拒绝（备份 SN ≠ 当前 SN），这是"防止把 A 机身份写入 B 机"的设计意图。绕行方式：
  - **字段备份**：先把 `product_serial_number` 改回原值，再恢复该备份；
  - **EEPROM 镜像**：改 SN 那次自动产生的镜像以**改前** SN 命名，GUI 会按 SN 判为跨机而拒绝 → 用命令行 `-RestoreImage` 恢复（脚本侧该操作不做归属校验），或用命令行把 SN 改回后再用 GUI。
- GUI 侧 `_loadedSn` 生命周期：加载失败/回读缺 SN 时置空（回退 host 校验，不沿用上一次 SN）；提交 `passed` 与 `failed`（部分写入可能已改 SN）均按回读 `result.Fields` 刷新。

## 验证结果（自动化，实际输出）

| 项 | 命令 | 结果 |
|---|---|---|
| Build | `dotnet build`（cwd `gui`） | 通过：0 警告 / 0 错误（Core / Tests / H3CFruGui 三工程） |
| Unit Test | `dotnet test`（cwd `gui`） | 通过：113 通过 / 0 失败 / 0 跳过 |
| 契约测试 | `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-contract.ps1`（cwd `h3c-bios-config`） | `PASS: test-fru-contract.ps1 全部通过`（默认端口 19080，未被占用） |
| IPMI 测试 | `tests/test-fru-ipmi.ps1` | `ALL TESTS PASSED` |
| 会话缓存测试 | `tests/test-session-cache-script.ps1` | `PASS` |
| 打包一致性 | `dist/h3c-fru-gui.zip` vs `dist/h3c-fru-gui-v1.1.2.zip` | 条目一致（各 11 项），均 70023021 字节（收尾重打包，含最新 GUI 修复） |
| 部署 | `C:\h3c-fru-gui`（v1.1.2） | 收尾重打包后已重新部署（robocopy 覆盖，保留 `backups\`、`out\` 运行数据）；旧目录备份为 `C:\h3c-fru-gui.bak-20261208130502`；部署后 `H3C-FRU-Gui.exe` LastWriteTime = `2026-12-08 13:04:28`（= 本次打包时间，非旧包）；`scripts\` 5 个 ps1 齐全 |

## 待实机验证（不得视为已通过）

| 项 | 说明 |
|---|---|
| 字段备份命名 | 真机修改 FRU 后确认生成 `<SN>-<ts>-backup.json`，且 JSON 顶层含 `sn` = 设备当前产品 SN |
| 恢复页列表 | 列出新（SN 命名）与旧（IP 命名）备份且均可选中；「归属（SN/主机）」列显示正确 |
| 跨主机恢复拒绝 | 用 A 机备份在 B 机上恢复 → GUI 提示跨机被拒；命令行同样 exit 1（含「产品序列号」文案） |
| IPMI 镜像命名 | 真机 IPMI 写入前后确认镜像名 `FRU-<SN>-<ts>.bin`；SN 取不到时回退主机名 |

## 已知未闭环项

- `tests/mock-ipmitool.cmd`、`tests/mock-ipmitool.ps1` 与 `tests/test-helpers.ps1` 中的 `Get-TestMockBase` **仍未入库**（属并发会话正在修改的文件）。因此在干净 clone 上：
  - `tests/test-fru-ipmi.ps1` 无法独立运行（缺 mock-ipmitool）；
  - `tests/run-all.ps1` 中该项可能 FAIL（端口 conf/helper 未落地）。
  - 处理方式：待并发会话落地后补一次提交，不需要修改业务逻辑。
