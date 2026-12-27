# 批量 OS 部署操作手册

本手册按阶段说明操作步骤、预期输出、失败处置、回滚方式与真机验证清单。所有命令均在 `aoto-dev-ops` 目录下执行，使用管理员权限的 Windows PowerShell 5.1。

## 0. 总体流程

发现（discover）→ 准备（prepare）→ 预检 → RAID → 安装（install）→ 监控（status）→ 收尾（cleanup）→ BMC 账号（bmc-account）。

每个阶段只操作 `hosts.csv` 白名单内的主机；参数或前置条件不满足时直接以退出码 `2` 终止，不会“带病继续”。

GUI 客户端（见第 14 节）按同样的阶段组织页签，调用同一个 `Batch-OSDeploy.ps1`，白名单、计划与安全约束完全一致。

## 1. 发现 BMC（discover）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command discover -User admin [-Pass '<BMC口令>'] [-Subnets '10.20.30.0/24,192.168.1.2'] `
  [-Ports '443,80'] [-TimeoutSec 90] [-Brands h3c] [-Json]
```

预期输出：候选 IP、品牌与 Redfish Base URL 列表。

- 默认扫描本机物理网段（每块物理网卡按 `/24` 推断）；`-Subnets` 可手动输入 CIDR 或单个 IP，逗号分隔多段；留空等于本机网段。
- `-Ports` 默认 `443,80`，`-TimeoutSec` 默认 90 秒（显式给出 `-Subnets` 时）。
- 默认不做品牌过滤，识别出的品牌仅用于展示与勾选；`-Brands` 仅在显式传入时过滤（大小写不敏感）。
- 只输出候选，不生成计划，也不修改任何主机。
- 没有候选时退出码为 `1`。排查顺序：确认 `-Subnets` 与实际 BMC 管理网段一致（跨网段需路由可达）；确认 BMC/HDM 管理口已启用并配置了 IP；确认控制机到目标的 443/80 未被防火墙拦截；确认 `-User`/`-Pass`（或环境变量口令）有效，口令缺失时仅做端口探测，不会返回认证通过的候选。
- `-Json` 可用于自动化采集，stdout 只有 JSON（含 `candidates`、`scanned`、`summary`，0 候选时仍输出完整 JSON）。
- 扫描逻辑封装在通用发现组件 `components/HdmDiscovery/`；入口 `Invoke-HdmDiscovery.ps1` 与契约 `HdmDiscovery.contract.md` 由仓库根 `shared/` 经 `build/Sync-Shared.ps1` 物化，属**生成物**（请勿手工修改），说明见 `components/HdmDiscovery/README.md`；其他 HDM 工具可拷贝 `vendor/`（两个库 + `brands/`）与本组件目录后直接复用。

## 2. 准备计划（prepare）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command prepare -Os kylin -Iso D:\osdeploy\share\Kylin-Server.iso `
  -Hosts .\config\hosts.csv -Profile .\config\deploy.json `
  -CredentialsFile D:\secure\credentials.json -OutputDir .\outputs\run-001
```

预期输出：`plan-<planId>.json` 路径与主机数（allowed 计数）。

- 只做校验并生成计划，不生成应答盘、不创建 SMB 共享；这些动作在 `install` 阶段按台完成。
- 非 Mock 模式会校验 ISO、profile、凭据文件是否存在；缺失时退出码 `2`。
- ISO 必须位于 `share.path` 目录内并保持原文件名（部署时只按文件名拼 `cifs://` URI）；`share.path` 为空或 ISO 不在其中会直接报错。
- 中科可控（`XorcoreBMC`）装 Kylin 时，`-Iso` 必须指向**补丁 ISO 副本**（`...-ks.iso`，见 §15.5）；原 ISO 在真机上不会自动加载 `OEMDRV` 上的 `ks.cfg`。
- Windows 安装会在 `prepare` 阶段挂载 ISO 读取 `sources\install.wim` 索引，校验 `deploy.json` 的 `windows.imageName`（默认 `Windows Server 2022 SERVERSTANDARD`，可配 Standard/Datacenter/桌面体验全名，忽略大小写）；需管理员权限与可用的 `dism.exe`，读取完成后自动卸载 ISO。
- `hosts.csv` 中不确定的主机先设置 `allowReinstall=false`：未带 `-Yes` 时会以 `FAILED(NEEDS_CONFIRMATION)` 拒绝执行，带 `-Yes` 则执行。
- 计划文件只记录凭据文件路径，不包含明文口令。

### 2.1 安装模板（可选）

`prepare` 根据模板渲染各主机的应答文件（Kylin `ks.cfg` / Windows `autounattend.xml`）。模板文件统一放在 `templates/` 下，按 `<os>-<名称>.template` 命名（`<os>` 仅允许 `kylin` / `windows`，忽略大小写），自动发现并作为选项；模板 id = 文件名去掉 `.template` 后缀。

内置模板三套：

| 模板 id | 系统 | 说明 |
| --- | --- | --- |
| `kylin-v10sp3-desktop` | kylin | **Kylin 默认**。UKUI 图形版（`%packages` 含 `@^kylin-desktop-environment` + `openssh-server`，`%post` 设置 `graphical.target`） |
| `kylin-v10sp3-minimal` | kylin | 无图形版（`%packages` 为 `@^minimal-environment` + `openssh-server`，无 `%post` 段），可选 |
| `windows-server2022` | windows | **Windows 默认**，原 `windows-autounattend.template` 内容 |

历史文件名 `kylin-ks.template`、`windows-autounattend.template` **不在自动发现列表**（避免升级部署后运行目录残留的旧文件被当作可选模板）；旧文件本身仍可通过 `-Template` 显式路径传入。

选择方式（四处，全部可选）：

1. **CLI**：`prepare` 加 `[-Template <模板ID|模板文件路径>]`，例如
    
    ```powershell
    powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
      -Command prepare -Os kylin -Iso D:\osdeploy\share\Kylin-Server.iso `
      -Hosts .\config\hosts.csv -Profile .\config\deploy.json `
      -CredentialsFile D:\secure\credentials.json -OutputDir .\outputs\run-001 `
      -Template kylin-v10sp3-minimal
    ```
    
2. **`deploy.json` 的 `templates` 对象**：保存各 OS 上次选择的模板 id，字段缺失/为空时回退该 OS 默认模板：
    
    ```json
    {
      "templates": {
        "kylin": "kylin-v10sp3-desktop",
        "windows": "windows-server2022"
      }
    }
    ```
    
3. **`hosts.csv` 可选 `template` 列**（列顺序 `ip,brand,hostname,diskIndex,allowReinstall,note,template`，`template` 在最后）：只对填了该列的主机生效，留空跟随计划级：
    
    ```csv
    ip,brand,hostname,diskIndex,allowReinstall,note,template
    192.168.1.12,H3C,node-012,0,true,机房A-01,kylin-v10sp3-minimal
    192.168.1.13,H3C,node-013,0,true,机房A-02,
    ```
    
4. **GUI**：计划页「系统模板」下拉，见 `gui-manual.md` §3.3。

优先级：

- 计划级模板：`-Template` > `deploy.json` 的 `templates.<os>` > OS 默认模板（kylin=`kylin-v10sp3-desktop`、windows=`windows-server2022`）。
- 单台主机生效模板：`hosts.csv` 该行 `template`（非空）> 计划级模板。

自定义模板：

- 放进 `templates/` 并按命名约定命名即自动发现（部署为 robocopy `/E` 覆盖、不删除多余文件，自定义文件跨升级保留；与内置模板同名会被新包覆盖）；
- 或 `-Template` 传外部绝对路径；显式路径同样要求文件名符合 `<os>-<名称>.template` 且前缀 OS 与 `-Os` 一致。

`prepare` 阶段对模板做严格校验，以下情况直接报错并以退出码 `2` 终止（不生成计划文件）：模板未找到（`未找到模板：<id>（操作系统 <os>；可用模板：<可用 id>）`）、文件名不符合命名规则、显式路径文件不存在、模板 OS 与 `-Os` 不匹配（`模板与操作系统不匹配：…`）、模板缺少必需占位符（Kylin 必需 `@@HOSTNAME@@`/`@@DISK@@`/`@@ROOT_PASSWORD_HASH@@`/`@@SYS_USER@@`/`@@SYS_PASSWORD_HASH@@`/`@@SSHKEY_OPTION@@`，Windows 必需 `@@HOSTNAME@@`/`@@DISK_INDEX@@`/`@@IMAGE_NAME@@`/`@@SYS_USER@@`/`@@SYS_PASSWORD@@`）、模板包含未知 `@@...@@` 占位符。`hosts.csv` 某行模板非法时错误信息带行号与 IP（`hosts.csv 第 N 行（<ip>）模板无效：<原因>`）。

## 3. 预检（install 内部阶段）

预检在每台主机安装前自动执行，主要检查：

- BMC 连通性与账号可登录。
- 品牌自动识别：按 BMC 返回的品牌（如 `H3C`、`XorcoreBMC`）决定介质后端与槽位匹配方式；无需手工切换。
- HDM 固件版本不低于 `firmware.minHdm`（默认 `3.31`）；低于门槛时按 `onUnsupported` 策略拦截（`gate`）或告警继续。**中科可控（`XorcoreBMC`）自动识别后不套用 H3C 固件门槛**，仅记录实际固件版本。
- 虚拟介质槽位：H3C 按 `Id` 匹配固定 `CD`/`HD`；`XorcoreBMC` 按 `MediaTypes` 动态匹配（含 `CD` → CD 角色，含 `USBStick` → HD 角色，真机命中 `CD1`/`HD1`），动作路径取槽位资源内的 `InsertMedia`/`EjectMedia` target。
- RAID 配置与磁盘槽位、应答介质路径与共享可达性。`XorcoreBMC` 当前需先在 BIOS 预配 RAID；已有可用卷时 RAID 阶段返回 `UseExisting`，不远程建卷。
- Windows 镜像 `install.wim` 索引名与 `deploy.json` 的 `windows.imageName` 匹配（在 `prepare` 阶段挂载 ISO 校验）。

失败会以 `FAILED(...)` 写入计划与 `journal.jsonl`，不会误判为安装完成。

## 4. RAID

`deploy.json` 的 `raid` 段控制建卷行为：`mode`（auto/manual）、`level`（如 RAID1）、`createIfAbsent`。

- 建卷前确认磁盘已备份；RAID 重建会清空磁盘。
- 建卷字段随 HDM 固件版本变化，失败时记录 `FAILED(RAID_*)` 与 BMC 原始返回摘要。
- 建卷失败默认不阻断其他主机，需要失败即停时加 `-StopOnError`。

## 5. 安装（install）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command install -Plan .\outputs\run-001\plan-<planId>.json `
  [-Concurrency 8] [-InstallTimeoutSec 3600] [-Yes] [-OnlyFailed] [-StopOnError] [-Json]
```

- 默认并发 8；`-InstallTimeoutSec` 默认 3600 秒（Windows 可配 5400 秒）。
- 需要重装已标记 `DONE_UNVERIFIED` 的主机时必须显式 `-Yes`；`allowReinstall=false` 的主机未带 `-Yes` 时以 `FAILED(NEEDS_CONFIRMATION)` 拒绝执行，带 `-Yes` 则执行。
- 单台失败默认不阻断整批；需要失败即停时用 `-StopOnError`。
- 每台结果写入计划状态与 `journal.jsonl`；完成后生成 `summary.csv` 与 `summary.md`。
- 介质后端按品牌自动选择：H3C 走 SMB/`cifs://`（控制机 445）；`XorcoreBMC` 走内置只读 NFSv3 服务端（复用 `Aoto-DevOps-Gui.exe --nfs-server` 子进程，控制机需放行 **TCP/UDP 111、2049、20048**），`share.unc` 仍用于确定控制机 IP（主机段应填控制机 IP），导出名取 `share.unc` 末段（缺省 `OSDEPLOY`）。
- `XorcoreBMC` 挂载成功判据：`Connected=true`，或 `Inserted=true` 且槽位 `Image` 为空/与请求 URI 匹配（真机 `Connected` 可能持续为 `false`），命中时日志记 INFO 说明判据。
- 多台 `XorcoreBMC` 并发安装时因 NFS 固定端口通过命名互斥串行执行：后一台会等待前一台完成后才启动 NFS 宿主。
- 等待超时：保留虚拟介质槽位与引导设置便于排查，但 NFS 宿主进程会在 `finally` 中停止；重试挂载会无条件先 Eject 复位，`cleanup` 按槽位状态（Connected 或 Inserted）决定是否 Eject。
- 安装期 HTTP 稳健性：共享层 `Invoke-Rf` 仅对 GET 且连接失败/超时（`Status=-1`）重试，共 3 次尝试（间隔 500ms）；最坏时延约 3 次请求超时 + 1s 间隔（按 30s 超时约 91s）。

## 6. 监控（status）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command status -Plan .\outputs\run-001\plan-<planId>.json [-Json]
```

预期输出：total/done/failed/skipped、journal 行数与逐台状态。

- 只读取计划与 `journal.jsonl`，不连 BMC。
- 统计只计算 `allowed=true` 的主机。
- 退出码 `1` 表示仍有失败主机。

### DONE_UNVERIFIED 处置

`DONE_UNVERIFIED` 表示：介质引导已发生、BootSourceOverride 已回落、电源稳定且 BMC 侧完成证据成立，但控制机无法访问业务网，不能确认系统可登录。完成证据：H3C 等返回 `BootProgress` 的品牌为 `BootProgress` 进入 OS 阶段（`OSRunning`/`OSBootComplete`）；`XorcoreBMC`（`Systems/1` 不返回 `BootProgress`）为 AuditLog 新增 2 条 `BIOS POST complete` 且 `PowerState=On`、`BootSourceOverrideEnabled=Disabled`（字段缺失/为空视为满足；该判据为 BMC 侧启发式证据，已知限制见 §15.4，`DONE_UNVERIFIED` 仍需人工核对）。

1. 到 DHCP 服务器或交换机查询新系统 IP，不要沿用 BMC 地址。
2. 登录系统核对版本、主机名、磁盘布局与预期一致；Kylin 现场抽查应看到 UKUI 图形登录界面（需要文本控制台时按 `Ctrl+Alt+F2` 切换）。
3. 检查网卡、驱动、RAID/存储与业务配置。
4. 抽查通过后在台账人工标注；需要重装时加 `-Yes` 重新执行。

## 7. 收尾（cleanup）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command cleanup -Plan .\outputs\run-001\plan-<planId>.json [-Yes] [-Json]
```

- 卸载虚拟介质、恢复引导项，并删除本次生成的应答镜像。
- `XorcoreBMC` 的清理支持逐槽 Eject（`CD1`/`HD1`，允许部分槽位缺失）：单槽失败不阻断其他槽位与引导回落，全部尝试后汇总失败。
- 失败主机的介质默认保留，便于现场排查；确认不再需要后再执行收尾。
- `-Mock` 只删除本地 `answer-<planId>-<ip>.img`，不连接 BMC。

## 8. BMC 账号批量管理（bmc-account）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command bmc-account -Plan .\outputs\run-001\plan-<planId>.json `
  -Action EnsureOps -User opsadmin -NewPass '<新口令>' -Role Administrator -Yes
```

- `EnsureOps` 幂等：账号存在则更新口令/权限，不存在则创建。
- 默认不删除、不禁用原有管理员账号，避免把自己锁在门外。
- `-NewPass` 只在运行时使用，不会出现在输出、计划、日志或汇总中。
- 失败逐台记录，默认不中断其他主机；需要失败即停时用 `-StopOnError`。
- `-Mock` 不连接 BMC，按 allowed 主机返回模拟成功。

## 9. 回滚

1. 立即停止后续批次，不要继续执行 `install` 或 `retry`。
2. 对失败主机执行 `cleanup`，卸载虚拟介质并恢复 `BootSourceOverrideEnabled=Disabled`；需要保留现场时先不清理。
3. 恢复 BMC 原有引导顺序与电源策略，确认 BMC 网络与账号未被锁定。
4. 需要恢复旧系统时，使用原有备份/镜像重新安装；RAID 重建会清空磁盘，操作前确认数据已备份。
5. 重新执行前先修正 `hosts.csv`、`credentials.json`、`deploy.json` 与 ISO，再重新 `prepare` 生成新计划，避免复用被污染的计划。
6. BMC 账号操作不回滚已创建的 `opsadmin`；如需调整口令，重新执行 `EnsureOps` 即可。

## 10. 失败排查

- 先看 `summary.md` 的失败清单与建议动作，再看 `journal.jsonl` 的时间线。
- 常见状态：

| 状态 | 排查方向 |
| --- | --- |
| `FAILED(CREDENTIAL_MISSING)` | 凭据文件条目、引用名与 DPAPI 解密 |
| `FAILED(NEEDS_CONFIRMATION)` | 重装已完成主机需显式 `-Yes` |
| `FAILED(FIRMWARE_TOO_OLD)` | 升级 HDM/BMC 固件或调整 `firmware.minHdm` |
| `FAILED(MEDIA_MOUNT_FAILED)` | H3C：SMB 共享、445 端口、账号口令与 `cifs://` 转义；XorcoreBMC：控制机防火墙 TCP/UDP 111/2049/20048、导出名（取 `share.unc` 末段，缺省 `OSDEPLOY`）、绑定 IP 是否与 BMC 同网段、`share.unc` 是否填控制机 IP、文件名是否仅含 `[A-Za-z0-9._-]`（空格/中文会失败） |
| `FAILED(NFS_HOST_MISSING)` | 未找到 NFS 宿主程序：传 `-NfsHostExe` 指向 `Aoto-DevOps-Gui.exe`，或确保其与 `Batch-OSDeploy.ps1` 同目录 |
| `FAILED(NFS_HOST_START_FAILED)` | NFS 宿主启动失败：检查 TCP/UDP 111/2049/20048 是否被占用或被防火墙拦截，查看计划目录 `nfs-<ip>.log` 与 `nfs-ready-<ip>.json`，确认 `share.path` 与导出名合法 |
| `FAILED(TIMEOUT)` | 电源、BootProgress（XorcoreBMC 为 AuditLog `BIOS POST complete` 新增次数与最新 `EventTimestamp`）、引导项与现场 ISO/PXE；介质会保留（NFS 宿主进程已停止；重试挂载会无条件先 Eject 复位，cleanup 按槽位状态 Connected 或 Inserted 决定是否 Eject） |
| `FAILED(RAID_*)` | 磁盘槽位、RAID 卡与建卷参数 |

- 任意“无法自动完成”的场景，都应保留主机 IP、阶段、BMC 原始返回摘要和建议的人工命令。
- Kylin 安装完成后控制台输入正确口令仍登录失败：确认工具版本已包含 crypt 哈希回车符修复（`Get-BatCryptHash` 以精确字节经 stdin 传入，不再经 PowerShell 管道附加 `\r`），必要时重新生成应答盘/重装。

## 11. P0 真机验证清单

上线前必须逐项在真机验证并记录结果。

1. H3C HD 槽接入 FAT 原始镜像可被识别（Windows Setup 能识别为可移动盘）。
2. Kylin Anaconda 能自动加载 `OEMDRV` 卷上的 `ks.cfg`（不同固件版本分别验证）。`XorcoreBMC` 3.30 真机已确认**未**自动加载（停在语言选择页），需使用补丁 ISO 注入 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`，见 §15.5。
3. `cifs://` URI 对中文/特殊字符口令做 URL 编码，且只读共享可正常挂载。
4. HDM 建卷 API 字段与固件版本差异验证通过。
5. 中科可控等非 H3C 品牌的 VirtualMedia / BootOverride / Storage 能力探测正确。
6. CD/HD 双虚拟介质可同时挂载并被安装程序识别（应答盘可见）。
7. Windows `install.wim` 索引名与 `deploy.json` 映射匹配。
8. HDM 固件 ≥ `3.31`；低版本能按 `onUnsupported` 正确拦截并给出升级清单。
9. Kylin UEFI 模式 ESP 分区创建与引导注册正常。
10. `Systems/1` 不暴露 `BootProgress` 的固件（真机 `XorcoreBMC` 3.30 已确认）：自动回退到 AuditLog 判据（新增 2 条 `BIOS POST complete` + `PowerState=On` + `BootSourceOverrideEnabled=Disabled`），不再只能等超时；证据与日志见 §15.4。
11. HDM ≥ `1.30.12` 不支持 `Disabled` 回落时，引导复位回退路径可用。
12. Kylin 安装 `%pre` 动态选盘：应答盘（`OEMDRV`，真机占 `/dev/sda`）被排除，目标盘落到数据/RAID 逻辑盘（真机 `/dev/sdb`）；多盘时 `diskIndex` 对应的盘优先（仅映射 `sd*`；显式指定非 `sda` 盘不可用时会报错中止，不会改选其他盘）。

## 12. 安全注意事项

- 禁止在命令行、脚本、计划或日志中写入明文口令；凭据文件建议 DPAPI 加密。
- 白名单外主机不得操作；`allowReinstall=false` 是第二道保护（未带 `-Yes` 时拒绝执行）。
- 对已完成主机重装必须显式 `-Yes`；先确认数据已备份。
- 生产环境禁止使用 `-Mock` / `-MockRuntime`。

## 13. 测试开关（仅自动化测试）

- `prepare -Mock` 跳过 ISO、SMB、凭据真实校验。
- `install/retry -MockRuntime` 注入模拟完成结果（`DONE_UNVERIFIED`），不触达 BMC。
- `discover -Mock` 输出固定候选。
- `cleanup -Mock` 只删除本地应答镜像。
- `bmc-account -Mock` 不连接 BMC。

## 14. GUI 客户端全流程

发布包解压后以管理员身份运行 `Aoto-DevOps-Gui.exe`，窗口标题显示 `v<version>`。6 个页签（连接、发现、主机与计划、执行、账号、日志）只是 CLI 的图形外壳，所有操作最终都调用 `Batch-OSDeploy.ps1`，白名单、计划、退出码与失败语义与命令行一致。

### 14.1 连接

1. 确认“CLI 路径”指向解压目录下的 `Batch-OSDeploy.ps1`；不确定时点“自动探测”（从 exe 所在目录向上查找）。
2. 确认真实 PowerShell 路径、输出目录、BMC 用户名与口令、凭据文件路径，并选择品牌。
3. 点击“环境检查”：绿色为通过，红色为未通过；全部通过后再点击“保存设置”。
4. BMC 口令只保存在内存，环境检查与后续命令都不会把它写入设置、计划或日志。

### 14.2 发现

1. 在“发现”页填写扫描范围（默认已回填本机物理网段，可改为 CIDR 或单个 IP、逗号分隔多段；留空=本机网段）、端口（默认 `443,80`）与超时（默认 90 秒）后点击“扫描”。
2. 结果表只展示嗅探成功的 BMC 候选（按 `IP:端口` 展示）；关闭/未响应/端口开放但非 BMC 的设备不显示，看状态栏汇总（目标/开放/候选）判断扫描情况。H3C 与中科可控（`XorcoreBMC`）候选默认勾选，其他品牌需手动勾选。安装链路支持 H3C 与中科可控（`XorcoreBMC`，NFS 介质后端，见第 15 节），其他品牌仅能发现。
3. 勾选候选主机后点击“加入 hosts.csv”纳入白名单。
4. 没有候选时查看状态栏的 `scanned`/`summary`（探测目标数、开放端口数、耗时），并按第 1 节的排查建议检查网段、BMC 管理口、防火墙 443/80 与凭据。

### 14.3 主机与计划

本页默认精简视图（「高级设置」收起）：只显示必填项（主机名、操作系统、ISO、主机 BMC 账号/口令、系统口令；新系统用户名默认 `kylin`），生成计划时自动推导共享目录/共享地址/输出目录，并自动准备共享账号与凭据；展开「高级设置」即高级模式，手工填写优先，不触发自动共享准备，也不自动新建输出目录。Kylin 的 `system.sysUser` 不能为 `root`（root 口令由 `rootPassword` 单独设置，填 `root` 时应答生成会报错），请填普通用户（默认 `kylin`）。

1. 维护 `hosts.csv`：新增/删除行、从 CSV 导入、导出 CSV、保存主机；“导出模板…”生成空白清单。
2. 选择 Kylin/Windows、ISO 路径；其余安装配置（RAID、`windows.imageName` 等）在展开后的「高级设置」里，需要时“保存安装配置”写回 `deploy.json`。
3. 展开「高级设置」后可点“编辑凭据…”维护 `credentials.json`：新输入的口令保存时自动加密为 `dpapi:`；已有明文可点“加密明文口令”；留空表示不修改已存口令。精简模式不需要手工编辑凭据，生成计划时会合并保存。
4. 点击“生成计划”调用 `prepare`（精简模式会先自动保存 `hosts.csv`、`deploy.json` 与 `credentials.json`）。生成后计划路径显示在“执行”页；此后若修改主机或安装配置，执行页会出现“计划可能已过期”横幅，必须重新生成计划再执行。

### 14.4 执行

1. 设置并发数（默认 4）、安装超时（默认 3600 秒）与“遇错停止（StopOnError）”。
2. “开始安装”调用 `install`，“重试失败”调用 `retry`；运行中每 0.5 秒读取 `journal.jsonl` 刷新列表与实时输出。
3. 失败行标红，`DONE_UNVERIFIED` 标橙；“刷新状态”只读取计划与 journal，不连接 BMC。
4. 计划未生成时点击“开始安装”会提示先生成计划；计划过期时页面顶部显示黄色横幅，此时按钮仍可用，但应先重新生成计划。

### 14.5 停止与清理语义

- “停止”会取消当前任务并终止 CLI 进程树，但**不会**自动执行 `cleanup`；已开始安装的主机保持现场状态，需要时重新 `install`/`retry`。
- 关闭窗口时若有任务在运行，会提示确认；确认后同样取消任务并终止进程树。
- “清理收尾”调用 `cleanup`：卸载虚拟介质、恢复引导项并删除本次应答镜像。
- 失败主机默认保留介质，便于现场排查；确认不再需要后再点击“清理收尾”。清理不会回滚已写入磁盘的系统。

### 14.6 DONE_UNVERIFIED 抽查

界面中的橙色 `DONE_UNVERIFIED` 与命令行含义相同：BMC 侧证据显示安装已完成，但控制机无法访问业务网。必须按第 6 节“DONE_UNVERIFIED 处置”的步骤到 DHCP 服务器或交换机查询新系统 IP，并现场登录核对版本、主机名、磁盘布局与驱动，不能仅凭界面状态视为业务可用。

### 14.7 BMC 账号

1. 在“账号”页选择动作 `EnsureOps`、用户名、角色与新口令，点击“执行 EnsureOps”并在确认框确认。
2. 新口令只在内存中传递，执行后立即清除，不写入设置、日志或界面文本。
3. 结果表逐台显示成功/失败与原因；失败默认不中断其他主机。

### 14.8 凭据维护与 DPAPI 限制

- `credentials.json` 中 `dpapi:` 密文绑定**当前 Windows 用户 + 当前机器**；跨账号、跨机器复制后无法解密，通常会表现为 `CREDENTIAL_MISSING`。
- 换人、换机或重装系统后必须重新录入口令；不要手工拼接或拷贝 `dpapi:` 字符串。
- 新增/修改口令请在“编辑凭据…”对话框完成，保存前会回读校验；读取失败时保存按钮会被禁用，避免覆盖原文件。
- 设置保存在 `%AppData%\AotoDevOpsGui\settings.json`，日志在 `%AppData%\AotoDevOpsGui\app.log`；两者都不包含明文口令。

## 15. 中科可控（XorcoreBMC）安装说明

中科可控 BMC（真机 `10.0.0.10`，GreatWall RH5260 V61，BMC Firmware 3.30）与 H3C HDM 的差异由工具自动适配，无需手工改计划字段。

### 15.1 品牌自动识别与能力

- 预检通过 vendor 库 `Get-RfCurrentBrandName` 自动识别品牌：`XorcoreBMC` → 介质后端 `nfs`、槽位匹配 `mediaTypes`、**不套用 H3C 固件门槛**（跳过 `firmware.minHdm` 比较，仅记 INFO 记录实际固件版本）；其他品牌保持 `smb` / `id` / `3.31`。
- 虚拟介质槽位按 `MediaTypes` 动态匹配：含 `CD` 的槽位作为 CD 角色（真机 `CD1`），含 `USBStick` 的槽位作为 HD 角色（真机 `HD1`）；Insert/Eject 动作路径取自槽位资源的 `Actions`，不再写死 `CD`/`HD`。
- RAID 需先在 BIOS 预配：真机存储资源不暴露远程建卷入口，当前工具不远程建 RAID；已有可用卷时 RAID 阶段返回 `UseExisting`。未预配卷时会按原逻辑以 `FAILED(RAID_*)` 明确失败，不会静默跳过。
- Kylin 目标盘动态选择（含 H3C 与 `XorcoreBMC`）：应答盘（卷标 `OEMDRV` 的虚拟 USB，真机在安装器中占 `/dev/sda`）不再被 ks 写死为目标盘；ks 的 `%pre`（bash，`--erroronfail`）在解析主 ks 前排除应答盘、可移动盘、光驱、只读设备（`RO=1`）、`iso9660` 设备与小于 1GiB 的设备（`OEMDRV` 卷标匹配大小写不敏感），把分区命令写入 `/tmp/bat-disk.ks` 后由 `%include` 引入。`diskIndex` 是**优先盘**提示（`0`→`sda`、`1`→`sdb`…，只映射 `sd*`）：默认/`0` 时若 `sda` 不可用（例如就是 OEMDRV 应答盘）自动选最大候选盘（如真机 `/dev/sdb` 1.1T RAID 逻辑盘）；显式指定非 `sda` 的盘（`diskIndex>0`）不可用时会输出中文错误并中止安装，**不会改选其他盘**；NVMe 等非 `sd*` 盘无法用 `diskIndex` 指定；默认优先 `sda`，仅当 `sda` 不在候选盘时才由回退逻辑选最大候选盘。多盘环境请先核对盘符/容量再执行（安装会清盘，属破坏性操作）。找不到目标盘时输出中文错误并中止安装（检测日志 `/tmp/bat-disk-detect.log`）。
- Kylin 安装环境（图形界面）：应答模板 `%packages` 安装 `kylin-desktop-environment`（Server with UKUI GUI，含 UKUI 桌面与 X11）并保留 `openssh-server`；`%post` 执行 `systemctl set-default graphical.target`（日志 `/root/ks-post.log`），安装后默认进入 UKUI 图形登录界面，需要文本控制台时按 `Ctrl+Alt+F2` 切换。

### 15.2 内置只读 NFSv3 服务端

- `XorcoreBMC` 的虚拟介质只接受 `nfs://`，控制机无需安装 NFS 服务：安装时由脚本拉起 `Aoto-DevOps-Gui.exe --nfs-server` 子进程，只读导出 `share.path`。
- 端口：**TCP/UDP 111、2049、20048**，需在控制机防火墙放行；端口被占用或绑定失败时返回 `FAILED(NFS_HOST_START_FAILED)`，日志在计划目录 `nfs-<ip>.log` 与 `nfs-ready-<ip>.json`。
- `share.unc` 仍用于确定控制机地址（主机段应为**控制机 IP**，如 `\\10.0.0.110\OSDEPLOY`）；导出名取 `share.unc` 末段，缺省为 `OSDEPLOY`；导出根为 `share.path`。
- 文件名与导出名仅允许 `[A-Za-z0-9._-]`，不能为 `.`、以点开头或包含 `..`；空格/中文会导致 URI 构造失败并返回 `FAILED(MEDIA_MOUNT_FAILED)`。
- 找不到宿主程序时返回 `FAILED(NFS_HOST_MISSING)`：通过 `-NfsHostExe` 传入 `Aoto-DevOps-Gui.exe` 绝对路径（GUI 会自动传自身 exe），或确保其与 `Batch-OSDeploy.ps1` 同目录。
- 多台 `XorcoreBMC` 并发安装时，因固定端口通过命名互斥体（`Global\AotoDevOpsNfsHost`，无权限回退 `Local\`）串行执行：后一台会等待前一台完成并释放宿主后再启动。

### 15.3 挂载判据与超时/收尾语义

- 挂载成功判据：`Connected=true`，或 `Inserted=true` 且槽位 `Image` 为空/与请求 URI 匹配；真机 `Connected` 可能持续为 `false`，命中时日志记 INFO 说明判据。
- NFS 挂载前会先对目标槽位 Eject 复位（忽略已断开/400/404），消除残留状态。
- 等待超时保留槽位与引导设置便于排查，但 NFS 宿主进程会在 `finally` 中停止；重试挂载会无条件先 Eject 复位，`cleanup` 按槽位状态（Connected 或 Inserted）决定是否 Eject。
- `cleanup` 支持逐槽卸载：按 `MediaTypes` 枚举实际存在的 CD/HD 槽位（允许缺一个），单槽失败不阻断其他槽位与引导回落，全部尝试后汇总失败。
- 安装期共享层 `Invoke-Rf` 对 GET 且 `Status=-1` 重试，共 3 次尝试（间隔 500ms）；最坏时延约 3 次请求超时 + 1s 间隔（按 30s 超时约 91s）。

### 15.4 完成判定（无 BootProgress 回退）

`XorcoreBMC` 3.30 的 `/redfish/v1/Systems/1` 不返回 `BootProgress` 字段（`PowerState=On`；一次性引导被消费后 `Boot.BootSourceOverrideEnabled=Disabled`），等待安装完成时自动启用回退判据：

- **判定优先级**：`Systems/1` 返回非空 `BootProgress` 的品牌（H3C 等）保持原判据不变（曾观察到 `PowerState=Off` → 当前 `On`、`BootSourceOverrideEnabled=Disabled`、`BootProgressLastState` 为 `OSRunning`/`OSBootComplete`）；`BootProgress` 属性不存在/为 `null`/空时启用 AuditLog 回退判据。
- **回退判据**（完整无人值守安装有 2 次启动：CD 引导 + 硬盘 OS，每次启动产生 1 条 `BIOS POST complete`）：
  1. 建立基线：`XorcoreBMC` 在 `Start-BatInstall` 启动主机**之前**预读 `/redfish/v1/Managers/1/LogServices/AuditLog/Entries` 最新 20 条（`Invoke-BatHostPipeline` 采集并通过 `-AuditBaseline` 传入等待函数），其它品牌在首次发现 `BootProgress` 缺失时建立基线；记录基线 `EventTimestamp` 集合与最大 `EventTimestamp`（集合 `Members` 只有 `@odata.id`，需逐条 GET）。
  2. 每轮轮询读取最新 20 条，筛选 `Message` Trim 后精确等于 `'BIOS POST complete'` 且 `EventTimestamp` 不在基线集合/晚于基线最大时间的新事件，按 `EventTimestamp` 去重累计（`'BIOS POST begin'` 等不计数）。
  3. 新增 `BIOS POST complete` 去重计数 >= 2，且 `PowerState=On`，且 `BootSourceOverrideEnabled=Disabled`（字段缺失/为空视为满足）→ 判定完成成功；证据与日志说明“XorcoreBMC 无 BootProgress，按 AuditLog BIOS POST complete 新增 2 次判定”。
- **时间戳**：只使用 `EventTimestamp`（稳定，ISO8601 带时区/微秒）；**严禁使用 `Created`**（每次读取都会变，等于读取时刻）。BMC 时钟与本地时钟有偏差（约 +28s），不拿本地时间与 `EventTimestamp` 直接比较，只做基线比较。
- **容错**：AuditLog 集合/条目 GET 失败或条目 404 跳过并继续轮询（集合首次读取失败时下一轮重试建立基线），不会抛未捕获异常。**已知风险（降级路径）**：启动前基线预读失败时仅记 WARN，并在等待阶段重试建立基线；若第 1 次启动的 BIOS POST complete 在此期间产生，可能被并入基线导致漏计而超时。SEL 读取较慢且有 PSU 幻影事件，不作为主判据。
- **已知限制**：依赖 AuditLog `Members` 最新在前且只读前 20 条（20 条窗口需覆盖单次轮询间隔内新增事件）；若 BMC 时钟回拨导致新事件 `EventTimestamp` 不晚于基线最大值，可能漏计；该判据是 BMC 侧启发式证据，`DONE_UNVERIFIED` 仍需人工核对。
- **超时证据**：`FAILED(TIMEOUT)` 的日志与证据包含 `PowerState`、`BootOverrideEnabled`、`BootProgressLastState`（空）、新增 `BIOS POST complete` 次数、最新 `EventTimestamp`、`BootProgress` 字段是否返回，便于现场判断卡在 CD 引导、安装器还是硬盘启动阶段。

### 15.5 Kylin 补丁 ISO（OEMDRV 自动检测未触发）

- **为什么需要**：`XorcoreBMC` 3.30 真机安装 Kylin V10 SP3 时，安装器**未**自动加载 HD1（卷标 `OEMDRV`）上的 `ks.cfg`。应答镜像内容正确（WSL `blkid` 验证 `LABEL=OEMDRV`、根目录有 `ks.cfg`），真机 `lsblk` 也能看到 64MB 的 `OEMDRV` 设备，但安装器中 `/run/install/ks.cfg` 不存在（initrd 的 OEMDRV 自动检测规则未触发），安装停在语言选择页。
- **补丁内容与不变性**：生成**补丁 ISO 副本**，原 ISO 不改。等长覆写 ISO 内 3 处引导配置：`/EFI/BOOT/grub.cfg`（ISO 中 2 处：根目录与 `/images/efiboot.img` 内副本）与 `/isolinux/isolinux.cfg`（1 处）；在 3 个安装引导项（默认安装、`Test this media & install`、`basic graphics mode`）的 `linuxefi`/`linux` 行追加 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`（`Rescue` 项不注入）。文件字节数不变（`4,685,445,120`）；原 ISO SHA256 `576A6C64A288840B0794E861518D79433E2D8B4B5D426BDF05D553BB27BCCBBE` 不变，补丁 ISO SHA256 `C111445AAAA94CF3A60494251CC074179E9DF4D97B987B43E548D9B9AB1CB481`。
- **当前环境补丁副本**：`C:\ProgramData\AotoDevOps\share\Kylin-Server-V10-SP3-2403-Release-20240426-x86_64-LD-3260-ks.iso`（同目录原 ISO 文件名无 `-ks`）。
- **如何使用**：`prepare -Iso`（以及 GUI「主机与计划」页的 ISO 路径）指向该 `-ks.iso` 副本，其余流程不变。
- **如何验证**：补丁 ISO 启动后不再停在语言选择页，直接进入“安装信息摘要”；也可在安装器中确认 `/run/install/ks.cfg` 存在。配合 §15.1 的 `%pre` 动态选盘可继续无人值守安装。
- **待办**：补丁 ISO 生成目前为一次性操作，尚未产品化为仓库脚本（不要假设仓库里已有生成脚本或命令）。
