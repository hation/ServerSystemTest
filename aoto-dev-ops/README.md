# aoto-dev-ops：H3C 服务器批量 OS 部署

基于 Redfish/HDM 的批量无人值守安装工具。单入口 `Batch-OSDeploy.ps1` 负责参数解析与子命令分发，业务逻辑位于 `scripts/`；`vendor/` 与 `components/HdmDiscovery/` 的库与发现组件均由仓库根 `shared/` 物化而来（生成物），本工具不直接修改。

## 目录结构

```
aoto-dev-ops/
  Batch-OSDeploy.ps1        # 单入口：参数解析与子命令分发
  VERSION                   # 版本号（1.5.0）
  pack.ps1                  # 打包 dist/*.zip
  README.md
  gui/                      # WPF 图形界面（解决方案、测试、打包脚本、品牌清单）
  scripts/                  # 编排、预检、RAID、介质、应答盘、监控、汇总、BMC 账号
  templates/                # 内置模板（自动发现）：kylin-v10sp3-desktop.template(默认) / kylin-v10sp3-minimal.template / windows-server2022.template；自定义按 <os>-<名称>.template 命名放入即被发现
  config/                   # deploy.sample.json / hosts.sample.csv
  vendor/                   # H3C-Redfish-Lib.ps1 + H3C-Brand-Lib.ps1（不修改）
  tests/                    # 离线测试
  docs/operation-manual.md  # 操作手册（含回滚与 P0 真机清单）
```

## 前置条件

- Windows PowerShell 5.1，使用管理员权限运行。
- 控制机可访问 H3C/中科可控 BMC 管理网；H3C 需要时开放 SMB/TCP 445；中科可控（`XorcoreBMC`）使用内置只读 NFSv3 服务端（复用 `Aoto-DevOps-Gui.exe --nfs-server`），需在控制机防火墙放行 **TCP/UDP 111、2049、20048**，无需安装 NFS 服务。
- HDM 固件不低于 `3.31`（HD 虚拟介质要求，可在 `deploy.json` 中通过 `firmware.minHdm` 调整）；中科可控（`XorcoreBMC`）自动识别后不套用该门槛，仅记录实际固件版本。
- 中科可控（`XorcoreBMC`）需先在 BIOS 预配 RAID（当前 RAID 阶段识别为 `UseExisting`，工具不远程建卷）；`share.unc` 主机段应填控制机 IP（导出名取末段，缺省 `OSDEPLOY`）；NFS 文件名/导出名仅允许 `[A-Za-z0-9._-]`，空格/中文会挂载失败。
- 准备 ISO、`hosts.csv` 白名单、可选 `deploy.json` 与 `credentials.json`。
- ISO 必须放在 `share.path` 目录内，并保持原文件名（H3C 部署时拼 `cifs://` URI，`XorcoreBMC` 拼 `nfs://` URI）；不在共享目录内会在 `prepare` 阶段直接报错。
- Windows 应答文件如需密码哈希，需在控制机准备 `mkpasswd`/ADK 等工具；口令只写入运行时内存与加密凭据，不进入计划、日志和汇总。
- Windows 安装的 `prepare` 会挂载 ISO 读取 `sources\install.wim` 索引，校验 `deploy.json` 的 `windows.imageName`（默认 `Windows Server 2022 SERVERSTANDARD`，可配 Standard/Datacenter/桌面体验全名）；该步骤需管理员权限与可用的 `dism.exe`。
- 凭据文件建议使用 DPAPI 加密；工具只读取文件路径，计划中不保存明文口令。
- 控制机若无法访问业务网，安装结果只能判定为 `DONE_UNVERIFIED`，需要到 DHCP 服务器或交换机查新系统 IP 并现场抽查。

## 快速开始

```powershell
# 1. 发现候选 BMC（只输出候选，不生成计划；默认扫描本机物理网段）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command discover -User admin -Pass '<BMC口令>' `
  [-Subnets '10.20.30.0/24,192.168.1.2'] [-Ports '443,80'] [-TimeoutSec 90]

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

## GUI 客户端

`gui/` 提供 WPF 图形界面（连接、发现、主机与计划、执行、账号、日志 6 个页签），最终仍调用同一个 `Batch-OSDeploy.ps1`；安装逻辑、白名单与安全约束全部保留在 CLI。

- 获取：解压 `dist/aoto-dev-ops-gui-v<version>.zip`，以管理员身份运行 `Aoto-DevOps-Gui.exe`。exe 与 `Batch-OSDeploy.ps1` 同目录，品牌清单位于 `gui/brands/`。
- 精简模式：「主机与计划」页默认只显示必填项：主机名、操作系统、ISO、主机 BMC 账号/口令、系统口令（新系统用户名默认 `kylin`，可改）；共享目录/共享地址/输出目录/共享账号由工具自动推导或自动准备；展开「高级设置」即回到手工优先的高级模式。
- 发现页：H3C 与中科可控（XorcoreBMC）候选默认勾选，其他品牌需手动勾选；安装链路支持 H3C 与中科可控（XorcoreBMC，自动走 NFS 介质后端、动态槽位 CD1/HD1、不套用 H3C 固件门槛），其他品牌仅能发现。
- 首次启动：自动向上探测 `Batch-OSDeploy.ps1` 与品牌目录；失败时在“连接”页手动选择脚本与 `powershell.exe`。
- 环境检查：“连接”页的“环境检查”校验 PowerShell、CLI 脚本、输出目录写权限与 Windows/DPAPI 环境，未通过项以红色列出。
- 配置：默认读取 CLI 根目录 `config/hosts.csv`、`deploy.json`、`credentials.json`；界面设置保存在 `%AppData%\AotoDevOpsGui\settings.json`，日志在 `%AppData%\AotoDevOpsGui\app.log`。
- 凭据：`dpapi:` 口令与当前 Windows 用户和机器绑定，不能跨账号、跨机器复制；换机或换账号后需重新录入口令。
- 打包：`powershell -NoProfile -ExecutionPolicy Bypass -File .\gui\pack-gui.ps1`，输出 `dist/aoto-dev-ops-gui.zip` 与 `dist/aoto-dev-ops-gui-v<version>.zip`。

构建、测试、打包与发布包布局见 [gui/README.md](gui/README.md)；界面每个字段的含义、最小配置清单与常见报错见 [docs/gui-manual.md](docs/gui-manual.md)；界面操作流程与收尾语义见 [docs/operation-manual.md](docs/operation-manual.md)。

## 子命令与主要参数

| 子命令 | 主要参数 | 说明 |
| --- | --- | --- |
| `help` | 无 | 显示帮助，退出码恒为 0 |
| `discover` | `-User` `-Pass` `-Subnets` `-Ports` `-TimeoutSec` `-Brands` `-Json` | 复用共享发现组件（由 `shared/` 物化到 `components/HdmDiscovery/`）扫描本机网段或指定 CIDR/IP；默认不按品牌过滤，候选带品牌字段（如 H3C、中科可控 `XorcoreBMC`），勾选规则在 GUI 侧 |
| `prepare` | `-Os` `-Iso` `-Hosts` `-OutputDir` `-Profile` `-CredentialsFile` `-Template` `-Json` | 只校验并生成计划；ISO 须在 `share.path` 内，Windows 会挂载 ISO 校验 `install.wim` 索引；`-Template` 可选，传模板 id 或模板文件路径（默认 kylin=`kylin-v10sp3-desktop`、windows=`windows-server2022`）；不生成应答盘、不创建共享 |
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

中科可控（`XorcoreBMC`）补充：虚拟介质挂载成功判据为 `Connected=true` 或 `Inserted=true` 且 `Image` 匹配（真机 `Connected` 可能持续为 `false`）；NFS 宿主固定端口通过命名互斥串行化，多台并发安装时后一台等待前一台完成；`cleanup` 支持逐槽 Eject（允许部分槽位缺失）；共享层 GET 在连接失败/超时时最多 3 次尝试（间隔 500ms，最坏时延约 91s）。

常见 FATAL 码与处置：

| 码 | 含义 | 处置 |
| --- | --- | --- |
| `CREDENTIAL_MISSING` | 凭据文件缺失、条目缺失或解密失败 | 检查 `credentials.json` 的引用名与 DPAPI 用户 |
| `NEEDS_CONFIRMATION` | 重装已完成的机器但未带 `-Yes` | 确认后加 `-Yes` 重跑 |
| `FIRMWARE_TOO_OLD` | HDM 固件低于门槛 | 升级 HDM/BMC 固件或调整 `firmware.minHdm` |
| `RAID_*` | 建卷参数、槽位或 RAID 卡异常 | 检查磁盘槽位、RAID 卡与建卷字段 |
| `MEDIA_MOUNT_FAILED` | 虚拟介质挂载失败 | H3C：检查 SMB 共享、445 端口、账号口令与 `cifs://` 转义；XorcoreBMC：检查控制机防火墙 TCP/UDP 111/2049/20048、导出名（`share.unc` 末段，缺省 `OSDEPLOY`）、绑定 IP、`share.unc` 是否为控制机 IP、文件名是否仅含 `[A-Za-z0-9._-]` |
| `NFS_HOST_MISSING` | 未找到 NFS 宿主程序 | 传 `-NfsHostExe` 指向 `Aoto-DevOps-Gui.exe`，或确保其与 `Batch-OSDeploy.ps1` 同目录 |
| `NFS_HOST_START_FAILED` | NFS 宿主启动失败 | 检查 TCP/UDP 111/2049/20048 占用/防火墙，查看计划目录 `nfs-<ip>.log` 与 `nfs-ready-<ip>.json` |
| `TIMEOUT` | 等待安装完成超时 | 检查电源、BootProgress、引导项与现场 ISO/PXE；介质默认保留（XorcoreBMC 的 NFS 宿主已停止；重试挂载会无条件先 Eject 复位，cleanup 按槽位状态 Connected 或 Inserted 决定是否 Eject） |

## 离线测试与打包

```powershell
# 端到端 Mock（不触达 BMC）
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\test-e2e-mock.ps1

# 全量测试
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run-tests.ps1

# 打包（重复执行会覆盖）
powershell -NoProfile -ExecutionPolicy Bypass -File .\pack.ps1

# GUI 打包（发布 win-x64 单文件并附带 CLI 运行时文件）
powershell -NoProfile -ExecutionPolicy Bypass -File .\gui\pack-gui.ps1
```

打包产物：

- `dist/h3c-batch-osdeploy.zip`
- `dist/h3c-batch-osdeploy-v<version>.zip`
- `dist/aoto-dev-ops-gui.zip`
- `dist/aoto-dev-ops-gui-v<version>.zip`

zip 根目录为 `Batch-OSDeploy.ps1`，包含 `scripts/`、`templates/`、`config/*.sample.*`、`vendor/`（含 `brands/` 品牌 profile）、`components/HdmDiscovery/`、`docs/operation-manual.md`、`README.md`、`VERSION`；不包含 `tests/`、`docs/superpowers/`、`.superpowers/`、`dist/`、`outputs/` 与任何真实凭据。GUI 包在此基础上增加 `Aoto-DevOps-Gui.exe` 与 `gui/brands/`（`h3c.brand.json`、`xorcore.brand.json` 两份 GUI 品牌清单）。

- `vendor/`、`components/HdmDiscovery/` 下的共享件均由 `build/Sync-Shared.ps1` 从仓库根 `shared/` 物化而来，是**生成物**，请勿手工修改；如需改动请修改 `shared/` 后重新运行 `build/Sync-Shared.ps1` 物化。仓库内共享物化合计 78 项（h3c 与 aoto 两侧全部目标）：10 个单文件 canonical × 2 个目标（20 项）+ `brands/` 12 个文件 × 2 个目标（24 项）+ `bios-profiles/` 17 个文件 × 2 个目标（34 项），本工具只占其中一部分。
- `gui/brands/*.brand.json`（`h3c.brand.json`、`xorcore.brand.json`）是 **GUI 层自有清单**（GUI 清单格式 `id/displayName/aliases/...`，与 `shared/powershell/brands/` 的 vendor profile 格式不同），由 GUI 侧手工维护，不由 `Sync-Shared` 物化。

## 安全说明

- `hosts.csv` 是唯一操作白名单，白名单外的主机在任何阶段都不会被触碰。
- 计划文件只保存凭据文件路径，不保存明文口令；日志和汇总做了兜底脱敏。
- `allowReinstall=false` 的主机在未带 `-Yes` 时以 `FAILED(NEEDS_CONFIRMATION)` 拒绝执行，带 `-Yes` 则执行；对已完成机器重装仍需显式 `-Yes`。
- `DONE_UNVERIFIED` 必须现场抽查，不能仅凭 BMC 证据视为业务可用。
- 生产环境禁止使用 `-Mock` / `-MockRuntime`，它们只用于自动化测试。

真机 P0 验证清单、回滚步骤与 `DONE_UNVERIFIED` 处置见 [docs/operation-manual.md](docs/operation-manual.md)。
