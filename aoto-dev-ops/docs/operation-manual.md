# 批量 OS 部署操作手册

本手册按阶段说明操作步骤、预期输出、失败处置、回滚方式与真机验证清单。所有命令均在 `aoto-dev-ops` 目录下执行，使用管理员权限的 Windows PowerShell 5.1。

## 0. 总体流程

发现（discover）→ 准备（prepare）→ 预检 → RAID → 安装（install）→ 监控（status）→ 收尾（cleanup）→ BMC 账号（bmc-account）。

每个阶段只操作 `hosts.csv` 白名单内的主机；参数或前置条件不满足时直接以退出码 `2` 终止，不会“带病继续”。

## 1. 发现 BMC（discover）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command discover -User admin -Pass '<BMC口令>' [-Brands h3c,sugon] [-Json]
```

预期输出：候选 IP、品牌与 Redfish Base URL 列表。

- 只输出候选，不生成计划，也不修改任何主机。
- 没有候选时退出码为 `1`，先检查管理网路由、扫描范围、BMC 账号或防火墙。
- `-Json` 可用于自动化采集，stdout 只有 JSON。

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
