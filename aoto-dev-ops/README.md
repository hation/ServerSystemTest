# aoto-dev-ops：H3C 服务器批量 OS 部署

基于 Redfish/HDM 的批量无人值守安装工具。单入口 `Batch-OSDeploy.ps1` 负责参数解析与子命令分发，业务逻辑位于 `scripts/`；`vendor/H3C-Redfish-Lib.ps1` 来自 `h3c-bios-config`，本工具不修改它。

## 目录结构

```
aoto-dev-ops/
  Batch-OSDeploy.ps1        # 单入口：参数解析与子命令分发
  VERSION                   # 版本号（1.1.0）
  pack.ps1                  # 打包 dist/*.zip
  README.md
  scripts/                  # 编排、预检、RAID、介质、应答盘、监控、汇总、BMC 账号
  templates/                # kylin-ks.template / windows-autounattend.template
  config/                   # deploy.sample.json / hosts.sample.csv
  vendor/                   # H3C-Redfish-Lib.ps1 + H3C-Brand-Lib.ps1（不修改）
  tests/                    # 离线测试
  docs/operation-manual.md  # 操作手册（含回滚与 P0 真机清单）
```

## 前置条件

- Windows PowerShell 5.1，使用管理员权限运行。
- 控制机可访问 H3C HDM/BMC 管理网；需要时开放 SMB/TCP 445。
- HDM 固件不低于 `3.31`（HD 虚拟介质要求，可在 `deploy.json` 中通过 `firmware.minHdm` 调整）。
- 准备 ISO、`hosts.csv` 白名单、可选 `deploy.json` 与 `credentials.json`。
- ISO 必须放在 `share.path` 目录内，并保持原文件名（部署时只按文件名拼 `cifs://` URI）；不在共享目录内会在 `prepare` 阶段直接报错。
- Windows 应答文件如需密码哈希，需在控制机准备 `mkpasswd`/ADK 等工具；口令只写入运行时内存与加密凭据，不进入计划、日志和汇总。
- Windows 安装的 `prepare` 会挂载 ISO 读取 `sources\install.wim` 索引，校验 `deploy.json` 的 `windows.imageName`（默认 `Windows Server 2022 SERVERSTANDARD`，可配 Standard/Datacenter/桌面体验全名）；该步骤需管理员权限与可用的 `dism.exe`。
- 凭据文件建议使用 DPAPI 加密；工具只读取文件路径，计划中不保存明文口令。
- 控制机若无法访问业务网，安装结果只能判定为 `DONE_UNVERIFIED`，需要到 DHCP 服务器或交换机查新系统 IP 并现场抽查。

## 快速开始

```powershell
# 1. 发现候选 BMC（只输出候选，不生成计划）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command discover -User admin -Pass '<BMC口令>'

# 2. 校验输入并生成安装计划（不生成应答盘、不创建共享）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command prepare -Os kylin -Iso D:\osdeploy\share\Kylin-Server.iso `
  -Hosts .\config\hosts.csv -Profile .\config\deploy.json `
  -CredentialsFile D:\secure\credentials.json -OutputDir .\outputs\run-001

# 3. 执行安装（默认并发 8）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command install -Plan .\outputs\run-001\plan-<planId>.json

# 4. 查看状态（读取计划与 journal.jsonl）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command status -Plan .\outputs\run-001\plan-<planId>.json

# 5. 只重试失败主机
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command retry -Plan .\outputs\run-001\plan-<planId>.json -Yes

# 6. 收尾：卸载虚拟介质并删除临时应答盘
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command cleanup -Plan .\outputs\run-001\plan-<planId>.json

# 7. BMC 账号批量管理（当前仅 EnsureOps）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command bmc-account -Plan .\outputs\run-001\plan-<planId>.json `
  -Action EnsureOps -User opsadmin -NewPass '<新口令>' -Yes
```

## 子命令与主要参数

| 子命令 | 主要参数 | 说明 |
| --- | --- | --- |
| `help` | 无 | 显示帮助，退出码恒为 0 |
| `discover` | `-User` `-Pass` `-Brands` `-Json` | 复用 vendor 发现函数，只输出候选，不写计划 |
| `prepare` | `-Os` `-Iso` `-Hosts` `-OutputDir` `-Profile` `-CredentialsFile` `-Json` | 只校验并生成计划；ISO 须在 `share.path` 内，Windows 会挂载 ISO 校验 `install.wim` 索引；不生成应答盘、不创建共享 |
| `install` | `-Plan` `-Concurrency` `-InstallTimeoutSec` `-Yes` `-OnlyFailed` `-StopOnError` `-Json` | 按计划安装；每台结果写入计划与 journal |
| `status` | `-Plan` `-Json` | 读取计划与 `journal.jsonl` 汇总状态，不连 BMC |
| `retry` | `-Plan` `-Concurrency` `-Yes` `-StopOnError` `-Json` | 等价 `install -OnlyFailed`，只跑 `FAILED*` 主机 |
| `cleanup` | `-Plan` `-Yes` `-Json` | 卸载介质并删除本次应答镜像 |
| `bmc-account` | `-Plan` `-Action EnsureOps` `-User` `-NewPass` `-Role` `-Concurrency` `-StopOnError` `-Yes` `-Json` | 批量创建/更新运维账号，失败逐台记录 |

参数名大小写不敏感。未知参数、缺值、非法数值或缺少必填参数均返回退出码 `2`。`-Plan` 未给时 `install/status/retry/cleanup/bmc-account` 一律拒绝执行。

## 计划、白名单与凭据

- `hosts.csv` 是唯一操作白名单，必须含 `ip` 列；`allowReinstall=false` 的主机在未带 `-Yes` 时会以 `FAILED(NEEDS_CONFIRMATION)` 拒绝执行，带 `-Yes` 则执行。
- `prepare` 只做校验并生成 `plan-<planId>.json`，其中记录 ISO 路径、共享配置、主机与状态，不保存明文口令。
- `credentials.json` 建议 DPAPI 加密（`dpapi:` 前缀）；计划与日志只保留文件路径和引用名。

## 退出码

- `0`：命令成功，且没有失败主机。
- `1`：命令完成但存在失败主机（`FAILED*`），或发现阶段没有候选。
- `2`：用法、参数、前置条件或未预期错误。

`-Json` 模式下 stdout 只输出单个可解析 JSON，日志统一写入 stderr；任何模式都不打印或落盘明文口令。

## 结果判定与失败排查

`DONE_UNVERIFIED` 表示“BMC 侧证据显示安装已完成”，控制机无法访问业务网，必须现场抽查（登录系统、检查驱动与业务配置）。新系统 IP 请到 DHCP 服务器或交换机查询，不要沿用 BMC 地址。

常见 FATAL 码与处置：

| 码 | 含义 | 处置 |
| --- | --- | --- |
| `CREDENTIAL_MISSING` | 凭据文件缺失、条目缺失或解密失败 | 检查 `credentials.json` 的引用名与 DPAPI 用户 |
| `NEEDS_CONFIRMATION` | 重装已完成的机器但未带 `-Yes` | 确认后加 `-Yes` 重跑 |
| `FIRMWARE_TOO_OLD` | HDM 固件低于门槛 | 升级 HDM/BMC 固件或调整 `firmware.minHdm` |
| `RAID_*` | 建卷参数、槽位或 RAID 卡异常 | 检查磁盘槽位、RAID 卡与建卷字段 |
| `MEDIA_MOUNT_FAILED` | 虚拟介质挂载失败 | 检查 SMB 共享、445 端口、账号口令与 `cifs://` 转义 |
| `TIMEOUT` | 等待安装完成超时 | 检查电源、BootProgress、引导项与现场 ISO/PXE；介质默认保留 |

## 离线测试与打包

```powershell
# 端到端 Mock（不触达 BMC）
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\test-e2e-mock.ps1

# 全量测试
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run-tests.ps1

# 打包（重复执行会覆盖）
powershell -NoProfile -ExecutionPolicy Bypass -File .\pack.ps1
```

打包产物：

- `dist/h3c-batch-osdeploy.zip`
- `dist/h3c-batch-osdeploy-v<version>.zip`

zip 根目录为 `Batch-OSDeploy.ps1`，包含 `scripts/`、`templates/`、`config/*.sample.*`、`vendor/`、`docs/operation-manual.md`、`README.md`、`VERSION`；不包含 `tests/`、`docs/superpowers/`、`.superpowers/`、`dist/`、`outputs/` 与任何真实凭据。

## 安全说明

- `hosts.csv` 是唯一操作白名单，白名单外的主机在任何阶段都不会被触碰。
- 计划文件只保存凭据文件路径，不保存明文口令；日志和汇总做了兜底脱敏。
- `allowReinstall=false` 的主机在未带 `-Yes` 时以 `FAILED(NEEDS_CONFIRMATION)` 拒绝执行，带 `-Yes` 则执行；对已完成机器重装仍需显式 `-Yes`。
- `DONE_UNVERIFIED` 必须现场抽查，不能仅凭 BMC 证据视为业务可用。
- 生产环境禁止使用 `-Mock` / `-MockRuntime`，它们只用于自动化测试。

真机 P0 验证清单、回滚步骤与 `DONE_UNVERIFIED` 处置见 [docs/operation-manual.md](docs/operation-manual.md)。
