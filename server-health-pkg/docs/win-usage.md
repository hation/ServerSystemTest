# Windows 侧速查（带外采集 + 合并）

一页纸：参数表、三条典型命令、产物清单。细节与排障见 `docs/operation-manual.md` 路径 ②。

环境要求：Windows PowerShell 5.1（Win10/11、Server 2016+、WinPE）。零外部依赖：Redfish 请求走 `Invoke-WebRequest -Method Get`（只发 GET），打包用 `tar.exe`（缺失时退 `Compress-Archive`）；`ipmitool.exe` 只是可选的回退通道。

---

## 一、三条典型命令

```powershell
# 1) 只采带外（最常用）：采完得到 <Out>\phase-oob\
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 `
    -Address 192.168.1.20 -Out .\oob -SkipCertCheck

# 2) 带内 + 带外合并成正式报告（Linux 侧 run 目录拷过来）
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 `
    -RunDir 'D:\sh-out\server-health-<机器>-<时间>' -OobDir .\oob -Out .\report

# 3) WinPE 里不确定环境（自动判定走哪个分支，见下方「三个分支」表）
set SH_BMC_ADDR=192.168.1.20
set SH_BMC_USER=svc-oob
set SH_WINPE_OUT=D:\oob
windows\Invoke-WinPE.cmd
```

### `windows\Invoke-WinPE.cmd` 三个分支

先判定 WinPE（系统盘 `X:` / `System32\winpe.jpg` / `winpe.ini`），再三选一。分支编号与 `.cmd` 注释、测试文案一致：

| 分支 | 命中条件 | 动作 | 退出码 |
| --- | --- | --- | --- |
| 分支①（PowerShell 转调） | 有 `powershell.exe`（且未设 `SH_WINPE_NO_PS=1`） | 转调 `windows\Collect-Bmc.ps1`，只做带外采集；`-Address` / `-Out` / `-MockFixture` 等参数原样透传 | `0` 无 FAIL / `1` 存在 FAIL / `2` 参数或运行错误 |
| 分支②（ipmitool 只读） | 无 PowerShell，但有 `ipmitool.exe`（`SH_WINPE_IPMITOOL` → `<包目录>\tools\ipmitool.exe` → PATH） | 只跑 `mc info` / `fru print` / `sel elist` / `sensor list` / `sdr type "Power Supply"`，结果落 `<SH_WINPE_OUT>\raw\` | 恒 `0` |
| 分支③（手工清单） | 两者都没有，或没有 `SH_BMC_ADDR` | 打印中文只读命令清单 + 记录表（抄进工单） | 恒 `0` |

分支②/③ 恒退 `0` 是有意设计：环境不全不许中断重装/清盘现场流程。

输入只走环境变量（`.cmd` 自己**不解析** `-Address` / `-Out`）：`SH_BMC_ADDR`、`SH_BMC_USER`、`SH_BMC_PASS`（分支② 用）、`SH_WINPE_OUT`（分支② 输出目录，默认 `<包目录>\server-health-winpe-out`）。

**分支② 的产物不能直接合并**：它只产原始证据（`raw\ipmi-*.txt`），**没有 `findings.tsv`**，直接拿该目录去 `Merge-Health.ps1 -OobDir` 会以「带外目录里找不到 findings.tsv」退出 `2`。该目录的 raw 只作人工查阅或附在报告后；要进正式报告，回 Windows 用 `Collect-Bmc.ps1 -Protocol Ipmi -Out D:\oob` 重新采一次（才有 `phase-oob\findings.tsv`），再 `Merge-Health.ps1 -RunDir <带内 run 目录> -OobDir D:\oob -Out <输出目录>`。

口令入口（二选一，都不落盘、不打印）：

```powershell
$env:SH_BMC_USER = 'svc-oob'    # 只读账号
$env:SH_BMC_PASS = '******'     # 口令
# 不设则交互输入（不回显）；stdin 被重定向且未设 SH_BMC_PASS 时只告警、不阻塞
```

---

## 二、`Collect-Bmc.ps1` 参数表

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-Address` | 必填 | BMC 地址：IP / 主机名 / 带 scheme 的基地址。别名 `-Host`、`-BmcHost`、`-BmcUrl` |
| `-Protocol` | `Redfish` | `Redfish` \| `Ipmi`；Redfish 失败自动回退 ipmitool |
| `-Out` | `<当前目录>\server-health-out` | 产物在 `<Out>\phase-oob\` |
| `-User` | 空（退 `SH_BMC_USER`） | 只读账号 |
| `-Password` | 空（退 `SH_BMC_PASS`） | `SecureString`；IPMI 通道只用 `-E` + `IPMI_PASSWORD` 传给子进程 |
| `-MaxRequests` | `40` | 请求硬上限（超过自动钳到 40；小于 1 直接退出 `2`）；每资源只取一次，失败重试 1 次后停止 |
| `-TimeoutSec` | `5` | 单请求超时秒数（小于 1 直接退出 `2`） |
| `-SkipCertCheck` | 关 | 放行 BMC 自签证书 |
| `-MockFixture` | 空 | 测试专用（本地响应，不联网） |
| `-IpmiToolPath` | 空 | 测试专用（显式指定 ipmitool.exe） |

退出码：`0` 无 FAIL / `1` 存在 FAIL / `2` 参数或运行错误。

判定范围（只带外）：`BMC-002` 传感器非 ok、`BMC-003` PSU 冗余降级、`BMC-004` SEL Critical、`BMC-005` 采集降级（只属带外）、`BMC-006` 资产缺失/占位。`BMC-001` 只由 Linux 侧产出。

## 三、`Merge-Health.ps1` 参数表

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-RunDir` | 空 | Linux 侧运行目录（读 `phase-post\findings.tsv` > `phase-pre\findings.tsv` > `findings.tsv`） |
| `-OobDir` | 空 | 带外目录（`<dir>\phase-oob` 或 `<dir>` 本身，须含 `findings.tsv`） |
| `-Out` | 沿用 `-RunDir` | 产物目录；只给 `-OobDir` 时默认取 `phase-oob` 的上一级 |
| `-Mode` | `both` | `both` / `internal`（只内部 tar.gz）/ `external`（只对外 zip） |
| `-AllowMachineMismatch` | 关 | 放行"两端机器身份不一致"（默认拒绝并退出 2） |

退出码：`0` 无 FAIL / `1` 存在 FAIL / `2` 参数或运行错误（含跨机身份不一致）。
只做拼接、五态计数、渲染、打包；**不重新判定、不做基线 diff**（diff 只在 Linux 侧）。

## 四、产物清单

`Collect-Bmc.ps1 -Out .\oob`：

| 路径 | 内容 |
| --- | --- |
| `oob\phase-oob\findings.tsv` | 带外判定（11 列，与 Linux 侧同格式） |
| `oob\phase-oob\facts\bmc.tsv` | BMC 事实（传感器/PSU/SEL/资产/请求数…） |
| `oob\phase-oob\env.tsv` | 机型/序列号/UUID/BMC 固件/`machine_id`/`id_quality` |
| `oob\phase-oob\raw\*.json` | Redfish 原始响应（已脱敏） |
| `oob\phase-oob\raw\oob-requests.log` | 请求流水（序号 / 协议 / 资源 / 结果） |
| `oob\phase-oob\raw\oob-*.txt`、`redfish-*.txt` | 不可达 / 缺工具 / 上限截断 / SEL 分页 / 单 PSU 的中文原因 |

`Merge-Health.ps1 -Out .\report`：

| 路径 | 内容 |
| --- | --- |
| `report\summary.txt` | 一页结论（总判定 → 关键 FAIL/WARN → 统计与资产；含「合并冲突」与「身份不一致」标注） |
| `report\health.json` | 合并后的机器可读结论（与 Linux 侧同 schema） |
| `report\report.html` | 正式报告（自包含、无外链、无外部字体） |
| `report\manifest.sha256` | 产物完整性校验 |
| `report\server-health-<id>-<ts>.tar.gz` | 内部全量包（带内 raw/facts + 带外 phase-oob 全量） |
| `report\server-health-summary-<id>-<ts>.zip` | 对外精简包（summary / health.json / report.html / NEXT-STEPS + `evidence\` 只含 FAIL/WARN 引用文件，逐行脱敏） |
| `report\diff.txt` | 仅当输入目录里已有 Linux 侧 `diff.txt` 时原样复制 |

发人优先顺序：`summary.txt` 贴工单 → 对外精简 zip → 对方要完整现场时发内部全量包；`manifest.sha256` 一并附上。
