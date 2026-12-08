# 2026-12-08 H3C FRU GUI — 手动 IPMI 优先开关与修改工具展示（v1.3.0）交付记录

交付一句话：GUI 新增「优先使用 ipmitool」手动开关（优先、非强制），并在查看页/修改页展示当前实际生效的修改工具。

## 版本与提交

- 版本：**v1.3.0**（`gui/VERSION` 1.2.0 → 1.3.0，新增功能，次版本号 +1）
- `f95f2ab`：脚本侧——`scripts/H3C-FRU.ps1` 新增 `-IpmiPreferred`；`$needIpmi` 加 `-or $IpmiPreferred`；result.json 的 `mode` 改为 FruWriteMode 优先（Web+IpmiPreferred 场景显示 `Ipmi`）；IPMI 模式 fields/writable 均为 12 字段。
- `38575c6`：GUI 侧——`IpmiOptions.Preferred`、`IpmiArgs` 拼 `-IpmiPreferred`、`IpmiOptionsStore` 持久化、`FruResult.ToolLabel`、`PreferredIpmiCheck` 勾选、查看页/修改页「修改工具：」展示。
- `2e91d96`：v1.3.0 版本号、两本手册同步、设计/计划文档矛盾修正、`SaveIpmiToolToStore()` 漏传 `Preferred` 补漏（该提交由并发会话整体 `git add -A` 一并入库，含其它并行任务改动）。
- 本交付记录所在提交：仅新增本文件。

## 开关语义（优先，非强制）

- **默认不勾**：关闭开关时的写入通道与可写字段数量与 v1.2.0 一致（注：RedfishBmc 机器在 IPMI 兜底成功时，`mode` 字段显示 `Ipmi`，反映实际写入通道）——IPMI 仅在兜底场景（RedfishBmc 或 FRU 会话不可用）启用。
- **勾选**：GUI 子进程追加 `-IpmiPreferred`；即使 Web/Redfish 可用也先初始化 IPMI 写入通道，成功则读写 12 字段（`configuration_model` 只读）。限制：`-IpmiPreferred` 下 FRU 按 IPMI EEPROM 单设备处理，仅支持设备 0；多 FRU 设备请用 `-DeviceId 0`，或关闭开关走 Web 通道分设备查看/修改。
- **初始化失败自动回退**：回退 Web/Redfish 原路径，不报错、不中断。
- **`-NoIpmi` 优先于 `-IpmiPreferred`**：两者同时出现时走 Web（mode='Web'、writable 13 键）。
- 勾选状态持久化到 `%AppData%\H3CFruGui\`（`IpmiOptions.Preferred`，密码不入盘）；浏览/清除 ipmitool 路径也会带上该偏好，不会丢失。勾选状态在点击『连接并查看』或『浏览…/清除』ipmitool 路径时写入磁盘配置文件。

## 「修改工具」展示映射

| result.json `mode` | 界面显示 |
| --- | --- |
| `Ipmi` | ipmitool |
| `Web` | HDM Web 接口 |
| `Redfish` | Redfish |
| `RedfishBmc` | Redfish（仅资产标签） |
| 其它 / 空 | 未知 |

查看页（`MetaText`）与修改页（`EditMetaText`）各自追加「修改工具：<标签>」。

## 验证结果（本次实测）

| 验证项 | 真实结果 |
| --- | --- |
| `dotnet build`（cwd `h3c-bios-config/gui`） | 已成功生成，**0 警告 0 错误** |
| `dotnet test` | **通过 126 / 失败 0 / 跳过 0**（126 passed） |
| `tests/test-fru-ipmi.ps1` | `ALL TESTS PASSED`（含 7d IpmiPreferred→mode=Ipmi/writable 12/fields 12、7e +NoIpmi→mode=Web/writable 13；端口用 `H3C_TEST_PORT=19194`） |
| `tests/test-fru-contract.ps1` | `PASS: test-fru-contract.ps1 全部通过` |
| `tests/test-session-cache-script.ps1` | `PASS: test-session-cache-script.ps1 全部通过` |
| `gui/pack-gui.ps1` | 版本：1.3.0；双 zip 文件列表一致校验通过；必备文件齐全；exe 时间戳 2026-12-08 15:58:22 |
| 部署 `C:\h3c-fru-gui` | 成功；旧目录备份 `C:\h3c-fru-gui.bak-20261208-155937`；exe SHA256 与本次 publish 产物一致；`scripts\` 5 个 ps1 就位；部署的 `H3C-FRU.ps1` 含 4 处 `IpmiPreferred`；构建产物 `H3C-FRU-Gui.dll` 含 UTF-8 串「优先使用 ipmitool」 |

## 打包产物

- `h3c-bios-config/dist/h3c-fru-gui.zip`（使用版）
- `h3c-bios-config/dist/h3c-fru-gui-v1.3.0.zip`（留档版）
- 部署位置：`C:\h3c-fru-gui`（未启动 GUI）

## 待实机验证

- H3C Web 可用的机器勾选「优先使用 ipmitool」→ 修改页「修改工具：ipmitool」、writable 12，实际写入走 ipmitool。
- 取消勾选 → 恢复 v1.2.0 兜底行为（Web 13 字段路径）。
- 同时传 `-NoIpmi` → IPMI 全禁用，仍走 Web。
- 勾选后 IPMI 初始化失败（如 ipmitool 缺失/端口不通）→ 自动回退、不报错。
