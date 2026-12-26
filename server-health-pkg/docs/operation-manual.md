# 服务器健康巡检 · 现场操作手册

本手册给现场工程师用，按"你手上是什么环境"分两条路径：

- **路径 ①**：目标机（或救援 U 盘的 Linux Live）能进 shell → 跑**带内全量**；
- **路径 ②**：只能进 WinPE / FirPE（没有 bash、lspci、dmidecode）→ 只跑**带外**（BMC）。

两条路径的产物可以在 Windows 侧合并成一份完整报告。全程只读：不改配置、不写目标系统盘、不联网、不装包。

命令里的 `<包目录>` 指解包后的 `server-health-pkg`；U 盘挂载点示例用 `/media/user/USB`，实际以 `lsblk -f` / `mount` 为准。

---

## 路径 ①：U 盘 Linux Live 跑带内

### 1.1 进系统、找包、选输出目录

```bash
lsblk -f                       # 确认 U 盘设备与文件系统（vfat/exfat 常见）
mount | grep -i media          # 确认 U 盘挂载点（示例：/media/user/USB）
cd "/media/user/USB/server-health-pkg"
```

三条硬规则：

1. **输出目录必须在可写介质上**，且建议就放在同一张 U 盘（`--out /media/user/USB/sh-out`）。只写显式指定或默认的 `./server-health-out`，**不会**自动退到 `/tmp`、`/var/lib`（重启或清理就丢证据）。
2. **以 root 跑**。普通账号会让 `dmidecode` / `smartctl` / `dmesg` / `/dev/ipmi0` 相关判定全部退成 `SKIP`。
3. **路径含空格必须加引号**：`--out "/media/user/My USB/sh-out"`。

Live 环境下 `health.sh` 会自动识别运行环境（`mode=live`，并记录根文件系统是 squashfs/iso9660 还是已安装系统），不需要手工开关。

### 1.2 采集前自检（verify-pre）

```bash
sudo bash health.sh verify-pre --out /media/user/USB/sh-out
```

逐项打印 PASS / WARN / FAIL 与中文原因，末尾给出 `自检汇总：PASS x / WARN y / FAIL z`。检查内容：bash ≥ 4.0、GNU awk、必需基础命令、输出目录可写（探针实测）、剩余空间（默认要求 ≥ 200MB）、Profile 可加载、原始证据目录可写（默认 `<out>/raw`，可用 `--raw` 改）。

- 退出码 `0` = 可继续；`1` = 有 FAIL，**必须先修**（缺 gawk、目录不可写、空间不足、Profile 目录缺失等）；`2` = 参数错。
- 注意：`verify-pre` 的 `1` 是"自检未通过"，与判定层的"存在 FAIL 判定"是两回事。
- 想放宽空间门槛：`--min-free-mb 100`；想换 Profile：`--profile h620-g50-ubuntu2404`。

### 1.3 快检 → 全量（同一 run 目录，先出结论再补证据）

```bash
sudo bash health.sh snapshot --out /media/user/USB/sh-out          # T0 快检：目标 ≤90 秒
sudo bash health.sh full     --out /media/user/USB/sh-out          # T1 全量：逐盘 SMART / 全设备 lspci -vv
```

- 可选参数：`--profile <名字>`、`--phase pre|post`、`--machine-id <ID>`、`--baseline-dir <目录>`、`--baseline-save`、`--baseline-compare`、`--no-color`、`--yes`。
- `full` 会复用**上一轮同阶段快检**的 run 目录，把快检产物留档到 `history/fast/`，不会出现两套互相矛盾的结论。
- 退出码以最后一次运行为准：`0` 无 FAIL（可含 WARN）/ `1` 有 FAIL / `2` 参数或运行错误。
- 一次不放心可以重复跑：同一 `--out` 下每次新建 `server-health-<机器标识>-<时间>/`，旧结论不覆盖。

没有任何参数、且 stdin 是终端时会进交互菜单（1 一键巡检 / 2 快检 / 3 全量 / 4 修复后验收 / 5 查看上次结论 / 6 生成 Windows 侧 BMC 采集指令 / 8 查看基线 / 9 重新生成报告包）。自动化场景（stdin 非终端）菜单自动退化为默认快检，不会卡住。

### 1.4 结果怎么发出去

一次运行结束，`<out>/server-health-<id>-<ts>/` 下有三档可发的东西：

| 发什么 | 文件 | 用在哪 |
| --- | --- | --- |
| 只贴文字 | `phase-pre/summary.txt` | 贴进工单/IM；一页结论，中文三段 |
| 对外精简包 | `server-health-summary-<id>-<ts>.zip` | **优先发这个**：summary + health.json + report.html + NEXT-STEPS + `evidence/`（只含 FAIL/WARN 引用的证据，已逐行脱敏） |
| 内部全量包 | `server-health-<id>-<ts>.tar.gz` | 对方要完整现场证据时发：summary + health.json + report.html + `facts/` + `raw/` 全量 |
| 完整性校验 | `manifest.sha256` | 一并附上，对方可核对文件未被改动 |

- 目标机没有 `zip` 命令时，对外包自动退化为同名 `.tar.gz`（内容相同，实际格式写在 summary 与打包日志里），不算失败。
- 给人看的正式报告是 `phase-pre/report.html`：自包含（内联样式）、无外链、无外部字体，双击浏览器打开即可，不需要联网。
- 命令里直接看结论：`cat phase-pre/summary.txt`；`findings.tsv` 每行最后的路径就是对应 runbook。
- 证据过大（raw 超 200MB）时，非关键文件保留头尾各 200 行，裁剪清单写在 summary；关键证据不裁。

### 1.5 基线：修前存、修后比

基线的用途是"改完之后证明真的变好了"，而不是凭感觉。

```bash
# 修复前：pre 阶段默认就保存基线（等价于加了 --baseline-save）
sudo bash health.sh snapshot --out /media/user/USB/sh-out \
     --baseline-dir /media/user/USB/sh-baseline

# 修复后验收：post 阶段默认先对比再保存（等价于 --baseline-compare）
sudo bash health.sh snapshot --phase post --out /media/user/USB/sh-out \
     --baseline-dir /media/user/USB/sh-baseline
cat /media/user/USB/sh-out/server-health-*/diff.txt      # 只看「退化」行
```

- 基线目录优先级：`--baseline-dir`（或 `BASELINE_DIR`）> `<out>/_baseline` > `<包目录>/../server-health-baseline` > `./server-health-baseline`；都不写 → 本次跳过保存并告警（不影响结论）。
- **重装/清盘场景基线必须外置**（放 U 盘或工作目录）：系统盘上的 `_baseline` 会随重装消失。
- 查看/定位基线目录：

```bash
sudo bash health.sh baseline list --baseline-dir /media/user/USB/sh-baseline
sudo bash health.sh baseline dir  --baseline-dir /media/user/USB/sh-baseline
```

- 基线目录结构是 `<基线目录>/<machine_id>/<时间戳>.json`，一台机器一个子目录；`machine_id` 取 DMI 产品序列号（缺失时才退 UUID / 占位串）。
- diff 只在 Linux 侧计算（`Merge-Health.ps1` 不参与 diff）：findings 的 id/status、固件/内核/驱动版本、PCI、netdev、存储清单、温度/风扇/错误计数/SMART 增量。`SKIP` 也算一种状态——判定项"从 PASS 退成 SKIP"同样标为退化（失去了判定能力）。

### 1.6 重装/清盘前的完整性门禁

```bash
sudo bash health.sh verify-pre --snapshot-dir /media/user/USB/sh-out/server-health-<id>-<ts>
```

检查 `summary.txt` / `health.json` / `report.html` / `NEXT-STEPS.txt` / `findings.tsv` / `facts/` / `raw/` / `manifest.sha256` 是否齐全：

- 退出码 `0` = 完整，可以进重装/清盘；
- `1` = 不完整（逐项列出缺什么），先重跑一次快检补齐。

重装前请把整个 run 目录**和**外置基线目录一起留在 U 盘上。

---

## 路径 ②：WinPE 只跑带外

### 2.1 为什么 WinPE 只跑带外

WinPE / FirPE 里没有 `bash`、`lspci`、`dmidecode`，带内采集拿不到真数据（硬凑只会是假数据）。所以在 WinPE 里只做一件事：**通过 BMC 采集带外数据**（SEL / 传感器 / PSU / 固件 / 资产），回到正常 Windows 后再合并。

WinPE 的 PowerShell 常常只是可选组件，所以入口先用 `Invoke-WinPE.cmd` 做环境判定。

### 2.2 `windows\Invoke-WinPE.cmd` 三个分支

前置（口令不进命令行、不落盘）：

```bat
set SH_BMC_ADDR=192.168.1.20        :: BMC 管理口地址
set SH_BMC_USER=svc-oob             :: 只读账号
set SH_BMC_PASS=******              :: 口令（分支② 用）
set SH_WINPE_OUT=D:\oob             :: 分支② 的输出目录，默认 <包目录>\server-health-winpe-out
```

环境判定：系统盘是 `X:`、或存在 `%SystemRoot%\System32\winpe.jpg` / `winpe.ini` → 判为 WinPE（也会打印判定依据）。然后走三个分支之一（编号与 `.cmd` 注释、`docs\win-usage.md` 表格一致）：

| 分支 | 命中条件 | 动作 | 退出码 |
| --- | --- | --- | --- |
| 分支①（PowerShell 转调） | 有 `powershell.exe`（且未设 `SH_WINPE_NO_PS=1`） | 转调 `windows\Collect-Bmc.ps1`（只带外、只读），参数原样透传 | 透传 Collect-Bmc 的 `0` / `1` / `2` |
| 分支②（ipmitool 只读） | 无 PowerShell，但有 `ipmitool.exe`（`SH_WINPE_IPMITOOL` → `<包目录>\tools\ipmitool.exe` → PATH） | 只用只读命令 `mc info` / `fru print` / `sel elist` / `sensor list` / `sdr type "Power Supply"`，输出落到 `%SH_WINPE_OUT%\raw\` | 恒 `0` |
| 分支③（手工清单） | 两者都没有，或没设 `SH_BMC_ADDR` | 打印中文手工记录清单（可抄的只读 IPMI 命令 + BMC Web 导出项 + 工单记录表） | 恒 `0` |

分支②③ 恒退 `0` 是**有意设计**：现场环境不全（WinPE 缺 PowerShell、没有 ipmitool）不许中断重装/清盘流程，采集不到也要把现场流程走完、把手工记录带回去。分支① 的 `1` 表示存在 FAIL、`2` 表示参数或运行错误，需要看输出。

分支②只产 `raw\` 原始证据（`ipmi-*.txt`），**不产 findings.tsv**：这些 txt 只能人工查阅或直接附在报告后，**不能**把该目录当 `-OobDir` 交给 `Merge-Health.ps1`（会以"带外目录里找不到 findings.tsv"退出 2）。要并进正式报告，回到正常 Windows / Linux 后用 `Collect-Bmc.ps1 -Protocol Ipmi` 重新采一次带外（会产 `phase-oob\findings.tsv`），再合并。

分支③ 的手工记录表（抄进工单）包含：机器型号、序列号、BMC 地址、BMC 固件、采集时间、采集人、SEL 关键事件条数、异常传感器、PSU 数量、是否单电源运行。

### 2.3 `windows\Collect-Bmc.ps1` 参数

```powershell
# 口令从环境变量进（推荐跑批）；不设则交互输入（不回显）
$env:SH_BMC_USER = 'svc-oob'
$env:SH_BMC_PASS = '******'

# 典型的带外采集
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 `
    -Address 192.168.1.20 -Out .\oob -SkipCertCheck
```

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-Address` | 空（必填） | BMC 地址：IP / 主机名 / 带 scheme 的基地址（`http://10.0.0.5:8000`）。别名：`-Host`、`-BmcHost`、`-BmcUrl` |
| `-Protocol` | `Redfish` | `Redfish` 或 `Ipmi`；Redfish 不可用时自动回退 ipmitool |
| `-Out` | `<当前目录>\server-health-out` | 产物落到 `<Out>\phase-oob\` |
| `-User` | 空（退 `SH_BMC_USER`） | 只读账号 |
| `-Password` | 空（退 `SH_BMC_PASS`） | `SecureString`；不打印、不落盘，IPMI 通道只用 `-E` + `IPMI_PASSWORD` 环境变量传给子进程 |
| `-MaxRequests` | `40` | 单次运行请求硬上限（超过自动钳到 40）；每资源只取一次，失败重试 1 次后停止 |
| `-TimeoutSec` | `5` | 单请求超时；BMC 慢时加大 |
| `-SkipCertCheck` | 关 | 放行 BMC 自签证书（PS 5.1 用 `ServerCertificateValidationCallback`） |
| `-MockFixture` | 空 | **测试专用**：从本地目录读响应，不发任何网络请求（现场不要用） |
| `-IpmiToolPath` | 空 | **测试专用**：显式指定 `ipmitool.exe` 路径；给不存在的路径等价于"未安装" |

产物（`<Out>\phase-oob\`）：

- `facts\bmc.tsv`、`env.tsv`、`findings.tsv`（与 Linux 侧同格式、同列数）；
- `raw\<resource>.json`（原始响应，已脱敏）、`raw\oob-requests.log`（请求流水）；
- `raw\oob-*.txt` 与 `raw\redfish-*.txt`：不可达 / 缺工具 / 上限截断 / Redfish 失败 / SEL 分页 / 单 PSU 的中文原因。

只判带外这几条：`BMC-002` 传感器非 ok、`BMC-003` PSU 冗余降级、`BMC-004` SEL Critical、`BMC-005` 采集降级（只属带外）、`BMC-006` 资产缺失/占位。`BMC-001` 是"带内 IPMI 不可用"，**只由 Linux 侧产出**，Windows 侧不会用这个 id。

### 2.4 `windows\Merge-Health.ps1` 合并出正式报告

```powershell
# 带内 + 带外（推荐：把所有证据合成一份）
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 `
    -RunDir 'D:\sh-out\server-health-<机器>-<时间>' -OobDir .\oob -Out .\report

# 只有带外（WinPE 场景，没有 Linux 侧数据）
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -OobDir .\oob -Out .\report

# 只合并带内（BMC 采集失败，先出 OS 侧结论）
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -RunDir 'D:\sh-out\server-health-xxx'
```

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-RunDir` | 空 | Linux 侧运行目录；判定唯一来源是其中 `phase-post\findings.tsv` > `phase-pre\findings.tsv` > `findings.tsv` |
| `-OobDir` | 空 | 带外目录：`<dir>\phase-oob` 或 `<dir>` 本身，须含 `findings.tsv` |
| `-Out` | 沿用 `-RunDir`（只给 `-OobDir` 时取其上一级） | 产物目录 |
| `-Mode` | `both` | `both` 两档都出 / `internal` 只出内部全量 tar.gz / `external` 只出对外精简 zip |
| `-AllowMachineMismatch` | 关 | 显式放行"两端机器身份不一致" |

合并规则（不重新判定任何结论）：

- 带外 findings 原样并入，`source` 保持 `redfish` / `oob-ipmi`；**同一来源内同 id 不合并**（按行计数）。
- 跨来源同 id：严重者胜（`FAIL > WARN > PASS > INFO > SKIP`），证据合并、`actual` 拼接并标注来源，summary 的「合并冲突」段显式列出。
- 只有带外时 `run.mode=bmc-only`，summary/HTML 明确写"未做带内采集"，绝不假装带内 PASS。
- 全部判定项都 SKIP → 总判定「不可用」+ 提示以 root 重跑。
- **两端机器身份（`machine_id` / `serial`）都有值且完全不同 → 中文报错 + 退出码 2，拒绝合并**。这是红线：绝不静默把两台机器的数据拼成一份。
- 产物：`summary.txt` / `health.json` / `report.html` / `manifest.sha256` / 两档交付包（命名与 Linux 侧一致）。已有 `diff.txt` 时原样复制，本脚本不做基线对比。

`-AllowMachineMismatch` 的使用场景（确认是同一台机器、但标识口径变了）：

- 带内报告是在**重装前**采的（当时 SN 是占位串/空），重装后补录了 SN，带外这次读到的是真 SN；
- 带内用 `--machine-id` 手工指定过标识（`id_quality=manual`），带外读的是 DMI/Redfish 的原始值；
- 换了 BMC 主板/整机返修后 BMC 侧 FRU 与主机 DMI 记录不一致，但确定是同一台机上同一个故障。

用了之后 summary 顶部会显式标注"已忽略身份不一致"，报告不会假装两端身份是一致的。**不确定是不是同一台，就不要加这个开关**——先按下面的排障第 5 条核对。

---

## 排障

### 1. BMC 不可达

现象：`Collect-Bmc.ps1` 退出码 1，`phase-oob\findings.tsv` 里 `BMC-005` 为 SKIP（"带外采集未完成"），`bmc.available=no`，报告里带外部分全是 SKIP。

核实：

```powershell
Get-Content .\oob\phase-oob\raw\oob-unreachable.txt      # 中文原因（不可达/不可用）
Get-Content .\oob\phase-oob\raw\oob-redfish-error.txt    # Redfish 服务根返回码（若走 Redfish）
Get-Content .\oob\phase-oob\raw\oob-ipmi-unreachable.txt # IPMI 探活失败原因（若走 IPMI）
```

处置顺序：

1. 管理口是否同网段：`ping <BMC-IP>`；直连/交换机 VLAN 是否通；
2. BMC 是否开启 Redfish（部分老固件默认关闭）→ 改用 `-Protocol Ipmi`；
3. IPMI over LAN 是否允许（BMC Web 里"IPMI over LAN"开关）；
4. 账号是否只读但仍有 SEL/传感器读权限；
5. 自签证书导致 TLS 失败 → 加 `-SkipCertCheck`；BMC 慢 → `-TimeoutSec 15`；
6. 全都不通：按 `Invoke-WinPE.cmd` 分支③ 的手工清单在 BMC Web 导出 SEL / 截图，并把 readme 里记录的字段抄进工单。

**此时不要**把"带外全 SKIP"当成"BMC 正常"。

### 2. SEL 分页（只取到首页）

现象：带外 `BMC-004` 为 SKIP，标题形如"BMC SEL Critical 事件未判定（分页未全量）"，`raw\redfish-sel-paged.txt` 里写明条目总数与首页条数。

原因：Redfish 的 SEL（LogServices 条目）响应带 `Members@odata.nextLink`，本次只取了首页。**首页没有 Critical 不等于整段 SEL 没有 Critical**，所以工具故意不写计数（写 0 就是假绿 P0）。

处置：

1. 改用 IPMI 通道一次取全：`-Protocol Ipmi`（`ipmitool sel elist` 是单次全量输出）；
2. 或在 BMC Web 里导出完整 SEL（CSV/TXT），按时间线人工确认有无 Critical；
3. 不要把 `BMC-004` 的 SKIP 结论当作"无事件"写进验收报告。

### 3. 单 PSU

现象：带外 `BMC-003` 为 SKIP（"PSU 冗余未判定（单 PSU）"），带内同理（`BMC-003` SKIP）；原因文件分别是 `raw\oob-psu-single.txt` 与 `raw\bmc-psu-single.txt`。`bmc.psu.count` 会是 1，但 `bmc.psu.redundancy` **不写**。

原因：只有 1 个 PSU 时不存在"冗余"这回事，判 `ok` 就是"冗余正常"的假绿，所以一律退 SKIP。

处置：

1. 先确认机型是否本来就单电源（1U 低配 / 单电配置）——是则属正常，SKIP 可接受，报告里注明即可；
2. 设计是双电源的机型却只识别到 1 路：查是否掉了一路市电、某个 PSU 是否被拔/坏、PDU 是否单路供电；
3. 部分 BMC 不暴露 `Power Supply` 传感器类型 → `sdr type "Power Supply"` 无可用行，此时是"没数据源"而非"单电源"，看 `raw\bmc-psu-skip.txt` 的原因；
4. 两个 PSU 都有但状态非 ok → 这才是 `BMC-003` WARN（P1，失去冗余），按 `docs/runbook/BMC-003.md` 处置。

### 4. 占位序列号（机器身份不可信）

现象：`APP-003` WARN（"机器身份不可信（SN/UUID 为占位串）"），`env.tsv` 里 `id_quality=placeholder`，run 目录名里的机器标识是 `hostname+时间` 形态。

判定口径：`To be filled by O.E.M.`、`Default string`、`Not Specified`、全 0、空 → 一律视为占位。

处置：

1. 进 BIOS 补录产品序列号（Product Serial）；白牌机至少配唯一 UUID（BMC FRU 也可作为来源）；
2. 现场临时需要固定标识（比如马上要做前后对比）：`--machine-id <自定义ID>`（写进 `id_quality=manual`）；
3. 占位身份下**基线对比不可信**：不同机器可能落到同一个 `machine_id` 目录，前后对比结论作废，报告里也要注明；
4. 重装/清盘前先把 SN 补上再采集，否则重装后仍无法配对历史基线。

### 5. 机器身份不一致（合并被拒）

现象：`Merge-Health.ps1` 退出码 `2`，中文报错指出两端 `machine_id` / `serial` 不重叠，没有产出报告。

核实：

```powershell
Get-Content 'D:\sh-out\server-health-xxx\phase-pre\facts\env.tsv'   # 带内 machine_id / serial
Get-Content .\oob\phase-oob\env.tsv                                # 带外 machine_id / serial
```

处置：

1. 先确认这两份数据**是不是同一台机器**的。不是 → 分开合并（各自单独跑一次 `Merge-Health.ps1`），不要硬拼；
2. 是同一台、只是标识口径变了（重装前是占位 SN、或带内用过 `--machine-id`、或 BMC FRU 与 DMI 记录不一致）→ 加 `-AllowMachineMismatch` 显式放行；summary 顶部会标注"已忽略身份不一致"；
3. 想彻底避免：采集前统一身份（BIOS 补录 SN 后再用带内 `--machine-id` 显式指定同一串）。

---

## 判读与升级

- 判定状态语义与退出码见 `docs/README.md` 第五、六节。
- 每条判定都有对应处理手册：`docs/runbook/<判定 id>.md`；`findings.tsv` 第 9 列就是该路径，`summary.txt` 每条 FAIL/WARN 也带「手册」一行。
- 处理优先级按 severity：`P0`（业务已受影响/随时会掉）→ `P1`（失去冗余或关键能力）→ `P2`（劣化趋势）→ `P3`（说明性）。
- 需要升级到厂商/研发时，把这三样一起给：`summary.txt`、`report.html`、`manifest.sha256`（要完整现场时再加内部全量包）。
