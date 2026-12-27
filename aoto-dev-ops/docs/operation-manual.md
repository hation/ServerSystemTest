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
- Windows 安装会在 `prepare` 阶段挂载 ISO 读取 `sources\install.wim` 索引，校验 `deploy.json` 的 `windows.imageName`（默认 `Windows Server 2022 SERVERSTANDARD`，可配 Standard/Datacenter/桌面体验全名，忽略大小写）；需管理员权限与可用的 `dism.exe`，读取完成后自动卸载 ISO。
- `hosts.csv` 中不确定的主机先设置 `allowReinstall=false`：未带 `-Yes` 时会以 `FAILED(NEEDS_CONFIRMATION)` 拒绝执行，带 `-Yes` 则执行。
- 计划文件只记录凭据文件路径，不包含明文口令。

## 3. 预检（install 内部阶段）

预检在每台主机安装前自动执行，主要检查：

- BMC 连通性与账号可登录。
- HDM 固件版本不低于 `firmware.minHdm`（默认 `3.31`）；低于门槛时按 `onUnsupported` 策略拦截（`gate`）或告警继续。
- RAID 配置与磁盘槽位、应答介质路径与共享可达性。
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

`DONE_UNVERIFIED` 表示：介质引导已发生、BootSourceOverride 已回落、电源稳定且 BootProgress 进入 OS 阶段，但控制机无法访问业务网，不能确认系统可登录。

1. 到 DHCP 服务器或交换机查询新系统 IP，不要沿用 BMC 地址。
2. 登录系统核对版本、主机名、磁盘布局与预期一致。
3. 检查网卡、驱动、RAID/存储与业务配置。
4. 抽查通过后在台账人工标注；需要重装时加 `-Yes` 重新执行。

## 7. 收尾（cleanup）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command cleanup -Plan .\outputs\run-001\plan-<planId>.json [-Yes] [-Json]
```

- 卸载虚拟介质、恢复引导项，并删除本次生成的应答镜像。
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
| `FAILED(MEDIA_MOUNT_FAILED)` | SMB 共享、445 端口、账号口令与 `cifs://` 转义 |
| `FAILED(TIMEOUT)` | 电源、BootProgress、引导项与现场 ISO/PXE；介质会保留 |
| `FAILED(RAID_*)` | 磁盘槽位、RAID 卡与建卷参数 |

- 任意“无法自动完成”的场景，都应保留主机 IP、阶段、BMC 原始返回摘要和建议的人工命令。

## 11. P0 真机验证清单

上线前必须逐项在真机验证并记录结果。

1. H3C HD 槽接入 FAT 原始镜像可被识别（Windows Setup 能识别为可移动盘）。
2. Kylin Anaconda 能自动加载 `OEMDRV` 卷上的 `ks.cfg`（不同固件版本分别验证）。
3. `cifs://` URI 对中文/特殊字符口令做 URL 编码，且只读共享可正常挂载。
4. HDM 建卷 API 字段与固件版本差异验证通过。
5. 中科可控等非 H3C 品牌的 VirtualMedia / BootOverride / Storage 能力探测正确。
6. CD/HD 双虚拟介质可同时挂载并被安装程序识别（应答盘可见）。
7. Windows `install.wim` 索引名与 `deploy.json` 映射匹配。
8. HDM 固件 ≥ `3.31`；低版本能按 `onUnsupported` 正确拦截并给出升级清单。
9. Kylin UEFI 模式 ESP 分区创建与引导注册正常。
10. 【风险/待验证】6W104 `Systems/1` 若不暴露 `BootProgress`，当前实现不会降级判定（Spec 5.8 三条件为权威），只能等待超时并结合现场证据人工判定；需真机确认，必要时再补充降级策略。
11. HDM ≥ `1.30.12` 不支持 `Disabled` 回落时，引导复位回退路径可用。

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
2. 结果表只展示嗅探成功的 BMC 候选（按 `IP:端口` 展示）；关闭/未响应/端口开放但非 BMC 的设备不显示，看状态栏汇总（目标/开放/候选）判断扫描情况。H3C 与中科可控（`XorcoreBMC`）候选默认勾选，其他品牌需手动勾选。安装链路当前支持 H3C 与中科可控（`XorcoreBMC`，待真机安装验证），其他品牌仅能发现。
3. 勾选候选主机后点击“加入 hosts.csv”纳入白名单。
4. 没有候选时查看状态栏的 `scanned`/`summary`（探测目标数、开放端口数、耗时），并按第 1 节的排查建议检查网段、BMC 管理口、防火墙 443/80 与凭据。

### 14.3 主机与计划

本页默认精简视图（「高级设置」收起）：只显示必填项（主机名、操作系统、ISO、主机 BMC 账号/口令、系统口令；新系统用户名默认 `kylin`），生成计划时自动推导共享目录/共享地址/输出目录，并自动准备共享账号与凭据；展开「高级设置」即高级模式，手工填写优先，不触发自动共享准备，也不自动新建输出目录。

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
