# 服务器健康巡检 · 命令行参考

逐参数速查。所有参数名、默认值、取值范围均按包内脚本核对（`health.sh`、`lib/*.sh`、`windows/*.ps1`、`windows/Invoke-WinPE.cmd`、`pack.ps1`）。

- 想按现场场景挑命令 → 看 `docs/usage-manual.md`
- 想按环境走完整流程（含排障）→ 看 `docs/operation-manual.md`
- 每个判定的处置手册 → `docs/runbook/<判定 id>.md`

---

## 一、总览

| 命令 | 用途 | 运行环境 | 退出码 |
| --- | --- | --- | --- |
| `health.sh` | 带内巡检入口：快检 / 全量取证 / 交互菜单 / 基线 / 采集前自检 / 快照完整性检查 | Linux：bash ≥ 4.0 + GNU awk + coreutils（Ubuntu 22.04/24.04、Kylin V10 SP3） | `0` 无 FAIL / `1` 存在 FAIL / `2` 参数或运行错误 / `3` 保留（当前版本不返回） |
| `health.sh baseline` | 基线管理：列出 / 定位目录 / 保存 / 对比 | 同上 | `0` 成功 / `2` 参数或运行错误 |
| `health.sh verify-pre` | 采集前自检（7 项门禁）；带 `--snapshot-dir` 时改做快照完整性检查 | 同上 | `0` 可继续（或完整）/ `1` 有 FAIL（或不完整）/ `2` 参数错误 |
| `windows\Collect-Bmc.ps1` | 带外（Redfish / IPMI）只读采集 + 带外判定 | Windows PowerShell 5.1（Win10/11、Server 2016+、WinPE 可选组件） | `0` 无 FAIL / `1` 存在 FAIL / `2` 参数或运行错误 |
| `windows\Merge-Health.ps1` | 合并带内 + 带外，渲染 summary/HTML，出两档交付包（不重新判定） | 同上（零外部依赖，打包用 `tar.exe` / `Compress-Archive`） | `0` 无 FAIL / `1` 存在 FAIL / `2` 参数或运行错误（含跨机身份不一致、判定为空） |
| `windows\Invoke-WinPE.cmd` | WinPE 引导：环境判定 + 三选一（转调 PowerShell / ipmitool 只读 / 手工清单） | cmd.exe（WinPE / FirPE / 普通 Windows 均可） | 分支① 透传 `0/1/2`；分支②③ 恒 `0`；缺 `Collect-Bmc.ps1` 为 `2` |
| `pack.ps1` | 打交付 zip（含打包后自检：无运行数据、无本机路径、判定手册齐全） | Windows PowerShell 5.1 | `0` 成功 / `1` 打包或自检失败 |

红线（全部命令一致）：**只读**。不改网络/驱动/BIOS/BMC/RAID、不写目标系统盘、不联网、不装包；口令不打印、不落盘。

---

## 二、`health.sh`

### 2.1 语法

```bash
bash health.sh [选项]                                  # 等价于 snapshot；无参数且 stdin 是终端时进交互菜单
bash health.sh snapshot [选项]                          # 一次巡检（默认快检）
bash health.sh full [选项]                              # 全量取证（逐盘 SMART / 全设备 lspci -vv）
bash health.sh menu [选项]                              # 交互菜单（stdin 非终端时退化为默认快检）
bash health.sh baseline <list|dir|save|compare> [选项]   # 基线管理（见第三节）
bash health.sh verify-pre [--snapshot-dir DIR]          # 采集前自检 / 快照完整性检查（见第四节）
bash health.sh version | --version | -V                 # 打印版本（形如 server-health 0.1.0）
bash health.sh help | --help | -h                       # 打印帮助
```

- 以 `-` 开头的首参数（如 `bash health.sh --fast --out X`）也按 `snapshot` 处理。
- 未知子命令 → 打印 help 到 stderr + 退出码 `2`。
- 包内 `health.sh` 解包后可能没有可执行位，统一用 `bash health.sh` 调用（或 `chmod +x health.sh`）。

### 2.2 选项（`snapshot` / `full` 通用）

| 选项 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `--out <目录>` | 否 | `./server-health-out` | 输出根目录，可指到 U 盘。也接受 `--out=<目录>`。**绝不默认写 `/tmp` 或 `/var/lib`**；不可写直接中止并给中文原因 |
| `--fast` | 否 | 生效 | 快检（T0，目标 ≤90 秒）。不跑全设备 `lspci -vv`、不跑 `ethtool -m` 光模块，相关判定记 SKIP 并在原因里写明「快检不含该项，请用 full 补齐」 |
| `--full` | 否 | — | 全量取证（T1，逐盘 SMART / 全设备 `lspci -vv` / 全部传感器）。`health.sh full` 等价于 `snapshot --full` |
| `--profile <名字>` | 否 | `generic-linux` | 机型期望值。包内 6 份：`generic-linux`、`generic-kylin-v10`、`h620-g50-ubuntu2404`、`r3215-barebone`、`r6240h0-ubuntu2404-gpu`、`r6240h0-whitelabel-barebone`。找不到 → 回退 `generic-linux` 并 WARN。也接受 `--profile=<名字>` |
| `--phase <pre\|post>` | 否 | `pre` | 阶段。`post` = 修复后验收，默认与上次基线对比。其它值 → 退出码 `2`。也接受 `--phase=post` |
| `--machine-id <ID>` | 否 | 探测值（DMI 产品序列号，缺失退 UUID/占位串） | 覆盖机器标识，`env.tsv` 里 `id_quality` 记为 `manual`；run 目录名用它。也接受 `--machine-id=<ID>` |
| `--baseline-dir <目录>` | 否 | 见 3.2 解析顺序 | 基线目录（等价于环境变量 `BASELINE_DIR`）。也接受 `--baseline-dir=<目录>` |
| `--baseline-save` | 否 | `pre` 阶段**默认开**，其它阶段默认关 | 强制把本次结果写入基线（`<基线目录>/<machine_id>/<时间戳>.json`） |
| `--baseline-compare` | 否 | `post` 阶段**默认开**，其它阶段默认关 | 与同机最新基线对比，产出 `<run>/diff.txt`（只看「退化」行） |
| `--no-color` | 否 | 自动 | 关闭终端加粗。默认只在终端加粗，管道下本就无色 |
| `--yes` / `-y` | 否 | 关 | 当前版本解析并接受该开关，但菜单流程本身没有二次确认提示，加与不加行为一致（见 9.3 核对说明） |
| `-h` / `--help` | 否 | — | 打印帮助后退出 `0` |
| 其它 | — | — | 未知参数 → 终端中文报错 + 退出码 `2` |

### 2.3 子命令

| 子命令 | 行为 |
| --- | --- |
| （无） | stdin 是终端 → 交互菜单；stdin 非终端 → 退化为默认快检（`snapshot --fast`） |
| `snapshot` | 一次巡检；`--phase pre` 默认存基线，`--phase post` 默认先对比再存 |
| `full` | `snapshot --full`。会**复用**同一 `--out` 下"上一轮同阶段快检"的 run 目录，快检产物移入 `history/fast/` |
| `menu` | 交互菜单 0–9（1 一键巡检 / 2 快检 / 3 全量 / 4 修复后验收 / 5 查看上次结论 / 6 生成 Windows 侧 BMC 采集指令 / 7 按故障域深采（本版本只给提示）/ 8 查看基线 / 9 重新生成报告包 / 0 退出）。stdin 非终端 → 自动退化为快检 |
| `baseline` | 基线管理，见第三节 |
| `verify-pre` | 采集前自检 / 快照完整性检查，见第四节 |
| `version` | 打印 `server-health <VERSION>` |
| `help` | 打印帮助 |

编排顺序（写死，改需评审）：输出目录可写校验 → Live/WinPE 识别 → Profile 加载 → 采集前自检门禁 → 环境探测 → 各域采集 → 规则判定 → raw 裁剪 → 脱敏兜底 → 报告（summary/health.json/report.html）→ 基线 → NEXT-STEPS → 打包 → `manifest.sha256` → 终端醒目块。

### 2.4 退出码

| 码 | 含义 | 触发条件 |
| --- | --- | --- |
| `0` | 无 FAIL（可以含 WARN/INFO/SKIP） | `findings.tsv` 里 FAIL 计数为 0 |
| `1` | 存在 FAIL | 任一判定为 `FAIL` |
| `2` | 参数或运行错误 | 未知参数 / 输出目录被拒绝或不可写 / 采集前自检有 FAIL / 环境探测失败（零事实）/ 报告写失败 / 规则引擎失败 / 脱敏兜底失败 |
| `3` | 保留 | 当前版本不返回；脚本内非契约码（>3 等）统一归一化为 `2` |

判定口径：有 FAIL → 退出 `1`；否则 `0`（WARN 不影响退出码，但 summary 会给 WARN 段；全部判定被跳过时总判定写「不可用」并按无 FAIL 处理）。

### 2.5 输出产物

```
<out>/server-health-<机器标识>-<时间戳>/
├── .sh-run-meta                       本轮的 mode/phase/machine_id/version/started（full 复用时据此判断）
├── phase-pre/                         （--phase post 时为 phase-post/）
│   ├── summary.txt                    一页结论（三段）
│   ├── health.json                    机器可读结论
│   ├── report.html                    自包含报告（无外链、无外部字体）
│   ├── NEXT-STEPS.txt                 下一步清单
│   ├── findings.tsv                   判定明细（11 列）
│   ├── collectors.tsv                 每个采集器的状态（ok / partial / skip + 原因）
│   ├── summary-raw-trim.txt           仅有 raw 裁剪时出现
│   ├── facts/                         归一化事实（TSV，一条一行）
│   └── raw/                           原始命令输出
├── history/fast/                      full 复用 run 目录时的快检留档
├── baseline/<时间戳>.json             --baseline-save 时的副本
├── diff.txt                           --baseline-compare 时产出
├── manifest.sha256                    run 目录完整性清单
├── server-health-<id>-<ts>.tar.gz     内部全量包
└── server-health-summary-<id>-<ts>.zip  对外精简包（目标机无 zip 时退化为同名 .tar.gz）
```

### 2.6 示例

```bash
# 常见：U 盘上快检，先出结论
sudo bash health.sh snapshot --out "/media/user/USB/sh-out"

# 边界：路径含空格 + 指定机型 + 关彩色
sudo bash health.sh snapshot --full --profile h620-g50-ubuntu2404 --no-color --out "/media/user/My USB/sh-out"

# 错误用法：把输出指到系统目录（会被拒绝，退出码 2）
sudo bash health.sh snapshot --out /etc/server-health
# → [ERR] 拒绝把输出写到系统目录：/etc/server-health（…巡检严格只读，不往这里写）
```

---

## 三、`health.sh baseline`

### 3.1 语法与动作

```bash
bash health.sh baseline [list] [--baseline-dir D] [--out D]
bash health.sh baseline dir [--baseline-dir D] [--out D]        # dir 与 path 等价
bash health.sh baseline save --from <health.json> [--baseline-dir D] [--out D]
bash health.sh baseline compare --base <基线.json> --target <本次 health.json>
```

| 动作 | 必填参数 | 行为 | stdout | 退出码 |
| --- | --- | --- | --- | --- |
| `list`（默认动作） | — | 逐台机器列出基线份数与最新文件名 | 中文清单 | 恒 `0`（定位不到可写基线目录时只 WARN） |
| `dir` / `path` | — | 打印解析出的基线目录绝对路径 | 一行路径 | `0` 成功 / `2` 没有可写基线目录 |
| `save` | `--from <health.json>` | 复制到 `<基线目录>/<machine_id>/<时间戳>.json` | 保存后的文件路径 | `0` 成功 / `2` 缺 `--from`、目录不可写、复制失败 |
| `compare` | `--base` 与 `--target` | 打印中文差异（只关心「退化」行） | diff 文本（写 stdout，不落文件） | `0` 成功 / `2` 缺参或文件不可读 |

`baseline` 接受的通用选项：`--baseline-dir <D>`（也接受 `--baseline-dir=D`）、`--out <D>`（仅用于推导默认基线目录）、`-h` / `--help`。`--machine-id <ID>` 会被解析，但 `list`/`dir`/`save`/`compare` 都不使用它（机器身份一律从 health.json 读取）。

### 3.2 基线目录解析顺序

1. `--baseline-dir` / 环境变量 `BASELINE_DIR`
2. `<out>/_baseline`
3. `<包目录>/../server-health-baseline`
4. `./server-health-baseline`

逐个用探针文件实测可写性，取第一个可写的。**全部不可写就报错并列出尝试过的目录，不会降级到 `/tmp`**（重启/清理即丢）。重装/清盘场景必须用 `--baseline-dir` 指到 U 盘。

### 3.3 目录结构与命名

```
<基线目录>/<machine_id>/<YYYYMMDDTHHMMSS>.json        # 同秒重名追加 -1、-2
```

### 3.4 示例

```bash
# 常见：查看 U 盘上的基线
sudo bash health.sh baseline list --baseline-dir /media/user/USB/sh-baseline

# 边界：手工把某次结果存成基线（不重跑采集）
sudo bash health.sh baseline save --from ./sh-out/server-health-abc-20260101-101010/phase-pre/health.json \
     --baseline-dir /media/user/USB/sh-baseline

# 错误用法：save 不给 --from（退出码 2）
sudo bash health.sh baseline save --baseline-dir /media/user/USB/sh-baseline
# → [ERR] baseline save 需要 --from <health.json>
```

---

## 四、`health.sh verify-pre`

### 4.1 语法

```bash
bash health.sh verify-pre [--profile X] [--out D] [--raw D] [--min-free-mb N]   # 采集前自检
bash health.sh verify-pre --snapshot-dir <run 目录>                              # 快照完整性检查
```

| 选项 | 默认值 | 说明 |
| --- | --- | --- |
| `--profile <名字>` | `generic-linux`（独立运行时可用环境变量 `SH_PROFILE` 改；`health.sh snapshot` 编排里由编排层显式传入，不读 `SH_PROFILE`） | 校验 Profile 可加载 |
| `--out <目录>` | `./server-health-out` | 校验输出目录可写（同样走拒绝名单与探针实测） |
| `--raw <目录>` | `<out>/raw` | 校验原始证据目录可写 |
| `--min-free-mb <N>` | `200` | 剩余空间门槛（MB）。非数字回退 200，`0` 合法 |
| `--snapshot-dir <目录>` | 空 | 切换到快照完整性检查模式，不做上面 7 项 |
| `-h` / `--help` | — | 打印用法 |

副作用：自检会创建输出目录与 raw 目录（后续采集本来也要建），不写任何证据。

### 4.2 七项检查清单

| # | 检查项 | PASS 条件 | FAIL 条件 | 可 WARN 的情况 |
| --- | --- | --- | --- | --- |
| 1 | bash 版本 | `bash >= 4.0` | 版本过低 | — |
| 2 | awk | 存在且为 GNU awk | 完全没有 `awk` | 有 awk 但不是 GNU awk（gawk 语义，建议装 gawk） |
| 3 | 必需基础命令 | `cat date mkdir rm mv cp find du wc tr sort head tail grep sed od mktemp dirname basename df` 齐全 | 缺任意一项 | — |
| 4 | 输出目录可写 | 探针文件实测可写 | 被拒绝（`/`、`/proc`、`/sys`、`/dev`、`/etc`、`/boot`、`/usr`、`/bin`、`/sbin`、`/lib`、`/lib64`、`/var/lib`）或不可写（只读挂载 / 磁盘满 / 权限不足 / 写保护） | 输出在 `/tmp` 之下（重启或清理即丢；`/var/lib` 属拒绝名单，会直接 FAIL） |
| 5 | 剩余空间 | `df` 读到剩余 ≥ `--min-free-mb` | 低于门槛 | 读不到剩余空间（`df` 不可用或目录不可访问） |
| 6 | Profile 可加载 | `profiles/<名字>.profile` 存在且可解析 | 找不到或缺 `[meta]` 段 | 未指定 Profile |
| 7 | 原始证据目录可写 | 探针文件实测可写 | 不可写（原因同第 4 项） | — |

末尾打印 `-- 自检汇总：PASS x / WARN y / FAIL z --`。

### 4.3 FAIL 意味着什么

- 有任一 FAIL → 自检结论「需中止」，`health.sh snapshot` 会**在采集前中止并返回 `2`**，不产出任何报告（避免"零事实的报告"被当成通过）。
- `verify-pre` 的 `1` 是「自检未通过」，与判定层的「存在 FAIL 判定」是两套语义，不要混用。
- WARN 不阻塞采集，但会在报告里注明（例如"输出在 /tmp，重启会丢"）。
- 采集前自检若需要放宽空间门槛：`--min-free-mb 100`。

### 4.4 `--snapshot-dir` 模式

检查项（全部要求存在且非空）：

| 路径 | 说明 |
| --- | --- |
| `<phase>/summary.txt` | 一页结论 |
| `<phase>/health.json` | 机器可读结论 |
| `<phase>/report.html` | 报告 |
| `<phase>/NEXT-STEPS.txt` | 下一步清单 |
| `<phase>/findings.tsv` | 判定明细 |
| `<phase>/facts/` | 目录非空 |
| `<phase>/raw/` | 目录非空 |
| `<run>/manifest.sha256` | 完整性清单 |

`<phase>` 取 `phase-post` 优先、其次 `phase-pre`；目录本身既不是 run 目录也不是 phase 目录时，把入参当 phase 目录、其父目录当 run 目录。

退出码：`0` 完整（可以进重装/清盘）/ `1` 不完整（逐项列出缺什么）/ `2` 参数错误。

### 4.5 示例

```bash
# 常见：采集前自检，输出到 U 盘
sudo bash health.sh verify-pre --out "/media/user/USB/sh-out"

# 边界：放宽空间门槛并换 Profile
sudo bash health.sh verify-pre --out /mnt/USB/sh-out --raw /mnt/USB/sh-out/raw --profile r6240h0-ubuntu2404-gpu --min-free-mb 100

# 错误用法：重装前检查一个还不存在的 run 目录（退出码 1）
sudo bash health.sh verify-pre --snapshot-dir /media/user/USB/sh-out/server-health-abc
# → [ERR] 目录不存在：/media/user/USB/sh-out/server-health-abc
```

---

## 五、`windows\Collect-Bmc.ps1`

### 5.1 语法

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 `
    -Address <BMC 地址> [-Protocol Redfish|Ipmi] [-Out <目录>] [-User <账号>] `
    [-MaxRequests <N>] [-TimeoutSec <秒>] [-SkipCertCheck]
```

口令只从三处进：`-Password`（`SecureString`）、环境变量 `SH_BMC_PASS`、或（仅当终端可交互且未设 `SH_BMC_NO_PROMPT=1` 时）交互输入不回显。**绝不打印、绝不落盘**。

### 5.2 参数

| 参数 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `-Address` | 是 | 空 | BMC 地址：IP / 主机名 / 带 scheme 的基地址（如 `http://10.0.0.5:8000`）。别名：`-Host`、`-BmcHost`、`-BmcUrl`。为空 → 退出码 `2` |
| `-Protocol` | 否 | `Redfish` | `Redfish` 或 `Ipmi`（大小写不敏感）；其它值 → 退出码 `2`。Redfish 不可用时自动回退 ipmitool |
| `-Out` | 否 | `<当前目录>\server-health-out` | 产物落到 `<Out>\phase-oob\`。含空格的路径必须加引号 |
| `-User` | 否 | 空 → 退 `SH_BMC_USER` | 只读账号 |
| `-Password` | 否 | 空 → 退 `SH_BMC_PASS` | `SecureString`。IPMI 通道只用 `-E` + `IPMI_PASSWORD` 传给子进程，不上命令行 |
| `-MaxRequests` | 否 | `40` | 请求硬上限。`< 1` → 退出码 `2`；`> 40` → 钳到 `40` 并打印告警（不报错）。每资源只取一次，失败重试 1 次后停止 |
| `-TimeoutSec` | 否 | `5` | 单请求超时（秒）。`< 1` → 退出码 `2`。BMC 慢时加大到 15 或 20 |
| `-SkipCertCheck` | 否 | 关 | 放行 BMC 自签证书（PS 5.1 用 `ServerCertificateValidationCallback`） |
| `-MockFixture` | 否 | 空 | **测试专用**：从本地目录读响应，不发任何网络请求。目录不存在 → 退出码 `2`。现场不要用 |
| `-IpmiToolPath` | 否 | 空 | **测试专用**：显式指定 `ipmitool.exe`；给不存在的路径等价于"未安装"（正常 SKIP） |

无 `-BmcUrl` 之外的短参数；`SH_BMC_ADDR` 只被 `Invoke-WinPE.cmd` 读取，本脚本不读。

### 5.3 退出码

| 码 | 含义 |
| --- | --- |
| `0` | 无 FAIL（可以含 WARN/SKIP；BMC 不可达也走这条——判定全 SKIP，不假绿） |
| `1` | 存在 FAIL（带外判定，如 `BMC-004` SEL Critical） |
| `2` | 参数或运行错误（缺 `-Address`、非法 `-Protocol`、`-MaxRequests < 1`、`-TimeoutSec < 1`、输出目录不可写、`-MockFixture` 不存在、未预期异常） |

### 5.4 输出产物（`<Out>\phase-oob\`）

| 路径 | 内容 |
| --- | --- |
| `findings.tsv` | 带外判定，11 列（与 Linux 侧同格式） |
| `facts\bmc.tsv` | BMC 事实，5 列 |
| `env.tsv` | `model / serial / uuid / bmc.version / machine_id / id_quality` |
| `raw\<resource>.json` | Redfish 原始响应（逐行脱敏） |
| `raw\oob-requests.log` | 请求流水：序号 / 协议 / 资源 / 结果 |
| `raw\oob-*.txt`、`raw\redfish-*.txt` | 不可达 / 缺工具 / 上限截断（`oob-capped.txt`）/ SEL 分页 / 单 PSU 的中文原因 |

判定范围（只带外）：`BMC-002` 传感器非 ok、`BMC-003` PSU 冗余降级、`BMC-004` SEL Critical、`BMC-005` 采集降级（只属带外）、`BMC-006` 资产缺失/占位。`BMC-001`（带内 IPMI 不可用）只由 Linux 侧产出。

### 5.5 示例

```powershell
# 常见：自签证书 + 默认 40 个请求上限
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 -Address 192.168.1.20 -Out .\oob -SkipCertCheck

# 边界：BMC 老固件关掉了 Redfish、机器较慢，走 IPMI 并把超时放大
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 -Host 192.168.1.20 -Protocol Ipmi -TimeoutSec 20 -Out "C:\My Out Dir"

# 错误用法：不给地址（退出码 2）
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 -Out .\oob
# → [错误] 缺少 BMC 地址：请用 -Host/-Address 指定 BMC 的 IP 或主机名
```

---

## 六、`windows\Merge-Health.ps1`

### 6.1 语法

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 `
    [-RunDir <Linux 侧 run 目录>] [-OobDir <带外目录>] [-Out <目录>] `
    [-Mode both|internal|external] [-AllowMachineMismatch]
```

`-RunDir` 与 `-OobDir` 至少给一个。

### 6.2 参数

| 参数 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `-RunDir` | 二选一 | 空 | Linux 侧 run 目录。判定唯一来源：`<run>\phase-post\findings.tsv` > `<run>\phase-pre\findings.tsv` > `<run>\findings.tsv`；元信息取 `facts\env.tsv` 与 `health.json` |
| `-OobDir` | 二选一 | 空 | 带外目录：`<dir>\phase-oob` 或 `<dir>` 本身，**必须含 `findings.tsv`** |
| `-Out` | 否 | 沿用 `-RunDir`；只给 `-OobDir` 时取其 `phase-oob` 的上一级 | 产物目录；不存在会创建；不可写 → 退出码 `2` |
| `-Mode` | 否 | `both` | `both` 两档都出 / `internal` 只出内部全量 `tar.gz` / `external` 只出对外精简 `zip`（其它值被 PowerShell 参数校验拒绝） |
| `-AllowMachineMismatch` | 否 | 关 | 显式放行"两端机器身份不一致"。默认拒绝并退出 `2`；放行后 summary 顶部会标注"已忽略身份不一致" |

### 6.3 退出码

| 码 | 含义 |
| --- | --- |
| `0` | 合并完成，无 FAIL |
| `1` | 合并完成，存在 FAIL |
| `2` | 参数或运行错误：`-RunDir`/`-OobDir` 都没给、目录不存在、任一侧缺 `findings.tsv`、输出目录不可写、跨机身份不一致（未加 `-AllowMachineMismatch`）、判定结果为空（0 行有效判定，此时**不产交付包**）、HTML 模板不可读、未预期异常 |

### 6.4 输出产物（`-Out`）

| 路径 | 内容 |
| --- | --- |
| `summary.txt` | 合并后的一页结论（含「合并冲突」与「身份不一致」标注） |
| `health.json` | 合并后的机器可读结论（与 Linux 侧同 schema） |
| `report.html` | 正式报告（自包含） |
| `manifest.sha256` | 全部产物的完整性清单（最后生成） |
| `server-health-<id>-<ts>.tar.gz` | 内部全量包（带内 raw/facts + 带外 phase-oob 全量） |
| `server-health-summary-<id>-<ts>.zip` | 对外精简包（summary/health.json/report.html/NEXT-STEPS + `evidence\`） |
| `diff.txt` | **仅当**输入目录里已有 Linux 侧生成的 `diff.txt` 时原样复制（本脚本不做基线对比） |

合并规则要点：只拼接、五态重新计数、渲染、打包；**不重新判定**；同一来源内同 id 不合并（按行计数）；跨来源同 id 严重者胜（`FAIL > WARN > PASS > INFO > SKIP`）；只有带外时 `run.mode=bmc-only`，summary 明确写"未做带内采集"。

### 6.5 示例

```powershell
# 常见：带内 + 带外合并成一份正式报告
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -RunDir 'D:\sh-out\server-health-abc-20260101-101010' -OobDir .\oob -Out .\report

# 边界：WinPE 场景只有带外，且只要对外精简包
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -OobDir .\oob -Out .\report -Mode external

# 错误用法：把 Invoke-WinPE.cmd 分支② 的 raw 目录当带外目录（退出码 2）
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -OobDir .\server-health-winpe-out
# → [错误] 带外目录里找不到 findings.tsv：…（期望 <out>/phase-oob/findings.tsv，由 windows/Collect-Bmc.ps1 产出）
```

---

## 七、`windows\Invoke-WinPE.cmd`

### 7.1 语法

```bat
set SH_BMC_ADDR=<BMC 管理口地址>
set SH_BMC_USER=<只读账号>
set SH_BMC_PASS=******
set SH_WINPE_OUT=<分支② 输出目录>
windows\Invoke-WinPE.cmd [会原样透传给 Collect-Bmc.ps1 的参数]
```

脚本本身**不解析** `-Address` / `-Out`：输入全部走环境变量。唯一的例外是分支① 会把 `%*` 原样透传给 `Collect-Bmc.ps1`（所以 `Invoke-WinPE.cmd -Address 10.0.0.5 -Out D:\oob` 在有 PowerShell 时也能跑）。

环境变量：

| 变量 | 用于 | 说明 |
| --- | --- | --- |
| `SH_BMC_ADDR` | 分支② | BMC 管理口地址；没设时分支② 退到分支③ 手工清单 |
| `SH_BMC_USER` | 分支② | 只读账号 |
| `SH_BMC_PASS` | 分支② | 口令；脚本内部转成 `IPMI_PASSWORD` 配合 `-E` 传给 ipmitool，用完即清 |
| `SH_WINPE_OUT` | 分支② | 输出目录，默认 `<包目录>\server-health-winpe-out` |
| `SH_WINPE_FORCE` | 测试 | 强制按 WinPE 处理 |
| `SH_WINPE_NO_PS` | 测试 | 视为没有 PowerShell（强制走分支②/③） |
| `SH_WINPE_IPMITOOL` | 测试 | 指定 `ipmitool.exe` 路径（优先于 `<包目录>\tools\ipmitool.exe` 与 PATH） |

### 7.2 三个分支

环境判定：系统盘为 `X:`、或存在 `%SystemRoot%\System32\winpe.jpg` / `winpe.ini`。判定结果只用于打印说明，不改变分支选择逻辑。

| 分支 | 命中条件 | 动作 | 产物 | 退出码 |
| --- | --- | --- | --- | --- |
| ①（PowerShell 转调） | 有 `powershell.exe` 且未设 `SH_WINPE_NO_PS` | 转调 `windows\Collect-Bmc.ps1`（只带外、只读），参数原样透传 | `<Out>\phase-oob\`（同第五节） | 透传 `0` / `1` / `2`；缺 `Collect-Bmc.ps1` → `2` |
| ②（ipmitool 只读） | 无 PowerShell，但有 `ipmitool.exe`，且设了 `SH_BMC_ADDR` | 只跑 `mc info` / `fru print` / `sel elist` / `sensor list` / `sdr type "Power Supply"` | `%SH_WINPE_OUT%\raw\ipmi-*.txt` | 恒 `0` |
| ③（手工清单） | 两者都没有，或没设 `SH_BMC_ADDR`，或输出目录建不出来 | 打印中文只读命令清单 + 工单记录表 | 无文件（抄进工单） | 恒 `0` |

分支②③ 恒退 `0` 是有意设计：环境不全不许中断重装/清盘现场流程。

**分支② 的产物不能直接合并**：只有 `raw\ipmi-*.txt`，**没有 `findings.tsv`**，交给 `Merge-Health.ps1 -OobDir` 会以「带外目录里找不到 findings.tsv」退出 `2`。要进正式报告，回正常 Windows 用 `Collect-Bmc.ps1 -Protocol Ipmi -Out D:\oob` 重新采一次。

### 7.3 示例

```bat
:: 常见：WinPE 里直接跑，有 PowerShell 时自动转调带外采集
set SH_BMC_ADDR=192.168.1.20
set SH_BMC_USER=svc-oob
windows\Invoke-WinPE.cmd -Protocol Ipmi -Out D:\oob

:: 边界：确认没有 PowerShell，走 ipmitool 只读分支
set SH_WINPE_NO_PS=1
set SH_WINPE_OUT=D:\oob
windows\Invoke-WinPE.cmd

:: 错误用法：什么都不设（退分支③ 手工清单，退出码仍是 0，但没有任何文件产物）
windows\Invoke-WinPE.cmd
```

---

## 八、`pack.ps1`

### 8.1 语法

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1 [-Version <x.y.z>] [-OutDir <目录>]
```

| 参数 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `-Version` | 否 | 读包内 `VERSION`（当前 `0.1.0`） | 覆盖版本号，必须匹配 `^\d+\.\d+\.\d+$`。包内 `VERSION` 与 zip 名同时跟随 |
| `-OutDir` | 否 | `<包目录>\dist` | 产物目录，不存在会创建 |

打包范围是**显式清单**（不是通配大扫）：`health.sh`、`VERSION`、`pack.ps1` + `lib/`、`profiles/`、`rules/`、`share/`、`windows/`、`docs/`。排除 `tests/`、`dist/`、`server-health-out/`、`*.json`、`*.log`、`*.zip`、`*.tar.gz`。

### 8.2 产物

| 路径 | 说明 |
| --- | --- |
| `dist\server-health-pkg.zip` | 使用版（日常拷 U 盘用，不带版本号） |
| `dist\server-health-pkg-v<版本>.zip` | 留档版（带版本号） |

两个 zip **内容完全一致**；条目分隔符统一规范化为 `/`（PS 5.1 的 `Compress-Archive` 默认写反斜杠，Linux 侧解包会异常）。

### 8.3 自检与退出码

打包后对包内条目做自检，任一不通过 → 中文原因 + 退出码 `1`（不产出半成品）：

- 两个 zip 条目数 / 清单必须一致；
- 不得出现 `tests/`、`dist/`、`server-health-out`、`server-health-baseline`、`*.json`、`*.log`、`C:\`、`C:/`、`/Users/`、`/mnt/c/`、反斜杠分隔符；
- 必修成员齐全：`health.sh`、`VERSION`、`pack.ps1`、`lib/`、`profiles/`、`rules/`、`share/`、`windows/`、`docs/`、`docs/README.md`；
- `rules/*.rules` 引用的每个判定 id 都必须有 `docs/runbook/<id>.md`（缺哪篇列哪篇）；
- 包内 `VERSION` 与本次版本一致。

退出码：`0` 成功 / `1` 打包或自检失败。

### 8.4 示例

```powershell
# 常见：按 VERSION 打包
powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1

# 边界：试打包到另一个目录并覆盖版本号（不改包内 VERSION 源文件）
powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1 -Version 0.1.1 -OutDir D:\tmp\dist

# 错误用法：版本号格式不对（退出码 1）
powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1 -Version 0.2
# → [ERR] VERSION 格式非法：0.2（应为 x.y.z，例如 0.1.0）
```

---

## 九、环境变量

### 9.1 Linux 侧（`health.sh` / `lib/*.sh` 真实读取）

| 变量 | 默认值 | 作用 | 现场注意 |
| --- | --- | --- | --- |
| `BASELINE_DIR` | 空 | 基线目录，等价于 `--baseline-dir`（优先级最高） | 重装/清盘场景必须指到 U 盘 |
| `SH_RAW_LIMIT_MB` | `200` | raw 目录总量上限（MB）；超限时裁剪非关键文件 | 非数字回退 200，`0` 合法（强制触发裁剪） |
| `SH_TRIM_HEAD_LINES` / `SH_TRIM_TAIL_LINES` | `200` / `200` | 裁剪时保留的头/尾行数 | 与 `live_trim_raw --keep-lines` 同义（后者是库内函数参数，`health.sh` 未暴露成命令行开关） |
| `SH_PRE_MIN_FREE_MB` | `200` | 采集前自检的空间门槛（MB），等价于 `verify-pre --min-free-mb` | — |
| `SH_PROFILE` | `generic-linux` | **仅**独立调用 `verify-pre` 时的默认 Profile；`snapshot`/`full` 不读它（用 `--profile`） | 想让 `snapshot` 换 Profile 必须用 `--profile` |
| `SH_OUT` | 空 | 默认输出目录请求值（菜单抬头、`baseline` 推导默认基线目录时使用）；仍受可写性校验 | 与 `--out` 同时给时 `--out` 优先 |
| `RAW_DIR` / `OUT_DIR` / `FACTS_DIR` / `WORK` | 编排层内部赋值 | 采集器与报告层的工作目录（`health.sh` 每轮 export，指向本轮 phase 目录） | **不要手工设置**，否则报告层可能读错目录 |
| `SH_RULES_MAX_ACTUAL` | `200` | 判定 `actual` 字段最多保留的条目数 | 默认够用 |
| `SH_REPORT_TPL` | `<包目录>/share/report.tpl` | HTML 模板路径 | 只有换模板时才设 |
| `SH_SANITIZE_PATTERN` / `SH_SANITIZE_MARK` | 词表见 `lib/common.sh`（`password|passwd|token|secret|authorization|private[ _-]?key|psk`）/ `（已脱敏）` | 脱敏词表与替换标记 | 不建议改；改了等于放宽红线 |
| `SH_DETECT_TIMEOUT` / `SH_PLATFORM_TIMEOUT` / `SH_RAS_TIMEOUT` / `SH_PCIE_TIMEOUT` / `SH_STO_TIMEOUT` / `SH_STO_SMART_TIMEOUT` / `SH_STO_LVM_TIMEOUT` / `SH_NET_TIMEOUT` / `SH_NET_FULL_TIMEOUT` / `SH_SW_TIMEOUT` / `SH_BMC_TIMEOUT` | `10` / `20` / `20` / `30` / `20` / `30` / 同 `SH_STO_TIMEOUT` / `10` / `20` / `20` / `20`（秒） | 单个外部命令的超时；超时只让该项降级，不中断整轮 | 慢盘/慢 BMC 现场可调大 |
| `SH_ROOT` | 空 | **测试注入用**：系统文件读取的前缀假根（`read_sys` 走 `$SH_ROOT/sys`）。生产**不要设**，否则读不到真实 DMI/sysfs，判定会大面积 SKIP | 生产禁用 |
| `SH_MOUNTS_FILE` | 空 | **测试注入用**：显式指定挂载表（默认 `$SH_ROOT/proc/mounts` 或 `/proc/self/mounts`） | 生产禁用 |
| `SH_WINPE_HINT` | 空 | 设为 `1`/`yes`/`true` 时强制判定为 WinPE（只跑带外） | 只在 Linux 侧误判时需要 |
| `SH_TMP` | 空（`sh_init` 用 `mktemp -d` 自建） | 中间文件目录（**不是**产物目录） | 不需要设 |

内部状态变量（`SH_MODE`、`SH_PHASE`、`SH_VERSION`、`SH_PKG_DIR`、`SH_WINPE*`、`SH_STARTED_AT`、`SH_DURATION_S`、`SH_SKIP_KEY_GLOBS` 等）由脚本自己赋值并导出，不要手工设置。

### 9.2 Windows 侧

| 变量 | 脚本 | 作用 |
| --- | --- | --- |
| `SH_BMC_USER` | `Collect-Bmc.ps1`、`Invoke-WinPE.cmd` | 只读账号（`-User` 为空时回退） |
| `SH_BMC_PASS` | `Collect-Bmc.ps1`、`Invoke-WinPE.cmd` | BMC 口令；不落盘、不打印。`Invoke-WinPE.cmd` 分支② 内部转成 `IPMI_PASSWORD` 配合 `-E` |
| `SH_BMC_NO_PROMPT` | `Collect-Bmc.ps1` | 设为 `1` 时即使终端可交互也不读口令（自动化跑批防挂死）；未设且 stdin 被重定向时同样不读，只告警 |
| `SH_BMC_ADDR` | `Invoke-WinPE.cmd` | BMC 管理口地址（**只有** `.cmd` 读，`Collect-Bmc.ps1` 不读） |
| `SH_WINPE_OUT` | `Invoke-WinPE.cmd` | 分支② 输出目录，默认 `<包目录>\server-health-winpe-out` |
| `SH_WINPE_FORCE` / `SH_WINPE_NO_PS` / `SH_WINPE_IPMITOOL` | `Invoke-WinPE.cmd` | 仅测试用：强制按 WinPE 处理 / 视为没有 PowerShell / 指定 ipmitool.exe |
| `IPMI_PASSWORD` | 由 `.cmd` 内部设置后清除 | 只读 IPMI 的 `-E` 通道用；不要手工常驻设置 |

---

## 十、退出码与常见错误对照

| 错误现象 | 原因 | 处理 |
| --- | --- | --- |
| `$'\r': command not found` / 语法错 | `.sh` 被 Windows 编辑器改成 CRLF | 转回 LF（`dos2unix` 或编辑器切 LF）后重跑 |
| 终端中文原因「输出目录不可用」+ 退出 `2` | 目录只读 / U 盘写保护 / 磁盘满 / 权限不足 / 指到了拒绝名单 | 按提示修条件；U 盘放开写保护；`--out` 指到可写目录（如 `/mnt/USB/sh-out`）。工具**不会**自动改写到 `/tmp` |
| 「采集前自检未通过」+ 退出 `2` | 7 项检查里有 FAIL（缺 gawk / 缺基础命令 / 空间不足 / Profile 缺失 / raw 不可写） | 按 FAIL 行逐个补齐后重跑；`.sh` 缺工具时先离线装 gawk |
| 报告里 SKIP 很多 | 非 root，`dmidecode`/`smartctl`/`dmesg`/`/dev/ipmi0` 全部降级 | `sudo bash health.sh ...` 重跑；报告里的 SKIP 不能当通过 |
| `SYS-001` FAIL | `--profile` 与实机机型不符 | 换正确 Profile（白牌机用 `generic-linux` 或新建 Profile） |
| `APP-003` WARN | SN/UUID 是占位串（`To be filled by O.E.M.` / `Default string` / 全 0 / 空） | BIOS 补录 Product Serial；临时可用 `--machine-id` |
| `diff.txt` 没生成 | 基线目录里还没有本机历史基线（首次跑或换了 `machine_id`） | 先跑一次 `snapshot`（`pre` 阶段默认存基线），再做 `--phase post` |
| 「脱敏兜底失败…拒绝出包」+ 退出 `2` | 有文件写回失败（只读、磁盘满） | 修好写权限/空间后，用菜单 9「重新生成报告包」重试，不必重新采集 |
| `Collect-Bmc.ps1` 退出 `2`「缺少 BMC 地址」 | 没给 `-Address`/`-Host`（`.ps1` 不读 `SH_BMC_ADDR`） | 补 `-Address`，或改用 `Invoke-WinPE.cmd`（它读 `SH_BMC_ADDR`） |
| 带外判定全 SKIP、`bmc.available=no` | BMC 不可达 / 未开 Redfish / 不允许 IPMI over LAN / 口令错 | 看 `raw\oob-unreachable.txt`；老固件改 `-Protocol Ipmi`；自签证书加 `-SkipCertCheck`；慢则 `-TimeoutSec 20` |
| `BMC-004` SKIP「分页未全量」 | Redfish SEL 响应带 `Members@odata.nextLink`，只取到首页 | 改 `-Protocol Ipmi` 一次取全，或在 BMC Web 导出完整 SEL 人工确认 |
| `BMC-003` SKIP「单 PSU」 | 只识别到 1 个 PSU，冗余无从判定 | 确认机型是否本就单电；设计是双电时查掉电/拔线/PDU |
| `Merge-Health.ps1` 退出 `2`「带外目录里找不到 findings.tsv」 | 把 `Invoke-WinPE.cmd` 分支② 的 `raw` 目录当成了 `-OobDir` | 用 `Collect-Bmc.ps1 -Protocol Ipmi -Out D:\oob` 重新采一次（才有 `phase-oob\findings.tsv`） |
| `Merge-Health.ps1` 退出 `2`「机器身份不一致」 | 两端 `machine_id`/`serial` 都有值且完全不重叠 | 先确认是不是同一台；是（重装/换板/口径变了）才加 `-AllowMachineMismatch` |
| `Merge-Health.ps1` 退出 `2`「判定结果为空…已跳过两档交付包」 | findings.tsv 存在但没有一行有效判定 | 回上游重跑采集与规则；不要拿这份报告交差 |
| `pack.ps1` 退出 `1` | 自检失败（运行数据进包 / 缺 runbook / 版本格式非法 / 缺必修成员） | 按 `[自检失败]` 行修；`docs/runbook/<id>.md` 缺哪篇补哪篇 |

---

## 十一、目录与文件清单

一次 Linux 侧全量运行的完整文件树：

```
server-health-pkg/                                     包根（U 盘可直接解包运行）
├── health.sh                                          唯一入口
├── VERSION                                            包版本（当前 0.1.0）
├── pack.ps1                                           打包脚本
├── lib/                                               采集器 / 规则 / 报告 / 基线 / Live 处理
├── profiles/                                          6 份机型期望值
├── rules/                                             5 份声明式规则（50 个判定 id）
├── share/report.tpl                                   HTML 模板（两端共用）
├── windows/                                           Collect-Bmc.ps1 / Merge-Health.ps1 / Invoke-WinPE.cmd
├── docs/                                              README / usage-manual / cli-reference / operation-manual / win-usage / runbook(51 篇)
└── server-health-out/                                 ← 默认输出目录（--out）
    └── server-health-<机器标识>-<时间戳>/
        ├── .sh-run-meta                               本轮 mode/phase/machine_id/version/started
        ├── phase-pre/                                 （--phase post 时为 phase-post/）
        │   ├── summary.txt                            一页结论：一、总判定；二、关键 FAIL/WARN；三、统计与资产
        │   ├── health.json                            机器可读结论（基线对比、二次开发输入）
        │   ├── report.html                            自包含报告（双击即开）
        │   ├── NEXT-STEPS.txt                         下一步：证据在哪 / 必看 FAIL / 怎么发 / 前后对比 / U 盘与 WinPE
        │   ├── findings.tsv                           判定明细 11 列：id status severity title actual expected evidence impact hint runbook source
        │   ├── collectors.tsv                         采集器状态 3 列：name status reason
        │   ├── summary-raw-trim.txt                   仅当 raw 超限裁剪时出现（裁剪说明）
        │   ├── facts/                                 归一化事实 TSV（5 列：key value source evidence excerpt）
        │   └── raw/                                   原始命令输出（超 200MB 时非关键文件保留头尾各 200 行）
        │       └── RAW-TRIM-NOTICE.txt                裁剪说明（随包走）
        ├── history/fast/                              full 复用 run 目录时的快检留档
        ├── baseline/<时间戳>.json                     --baseline-save 的 run 内副本
        ├── diff.txt                                   --baseline-compare 产出的前后差异
        ├── manifest.sha256                            run 目录完整性清单
        ├── server-health-<id>-<ts>.tar.gz             内部全量包
        └── server-health-summary-<id>-<ts>.zip        对外精简包（含 evidence/）
```

Windows 侧带外 + 合并的文件树：

```
<Out OOB>\phase-oob\                                    Collect-Bmc.ps1
├── findings.tsv                                        带外判定（11 列）
├── env.tsv                                             model/serial/uuid/bmc.version/machine_id/id_quality
├── facts\bmc.tsv                                       BMC 事实（5 列）
└── raw\
    ├── <resource>.json                                  Redfish 原始响应（已脱敏）
    ├── oob-requests.log                                 请求流水
    └── oob-*.txt / redfish-*.txt                        各类中文原因（不可达 / 上限 / 分页 / 单 PSU …）

<Out 合并>\                                             Merge-Health.ps1
├── summary.txt / health.json / report.html
├── manifest.sha256
├── server-health-<id>-<ts>.tar.gz
├── server-health-summary-<id>-<ts>.zip
└── diff.txt                                            仅当输入目录已有时原样复制
```

---

## 十二、核对说明（文档与实现的差异）

以下几处是核对脚本时确认的口径，写文档时按代码为准：

1. `--yes` / `-y`：`health.sh` 会解析并置位，但当前版本没有任何地方使用该标志，菜单流程也没有二次确认提示——加与不加行为一致（帮助文本里的"跳过菜单里的确认提示"属预留语义）。
2. `--limit-mb` / `--keep-lines` / `--findings`：属于库内函数 `live_trim_raw` 的参数，`health.sh` **没有**把它们暴露成命令行开关；编排层固定传 `--findings <phase>/findings.tsv`，上限与保留行数走环境变量 `SH_RAW_LIMIT_MB` / `SH_TRIM_HEAD_LINES` / `SH_TRIM_TAIL_LINES`。
3. `SH_PROFILE`：只影响独立运行 `verify-pre` 的默认 Profile；`snapshot` / `full` 一律用 `--profile`（缺省 `generic-linux`）。
4. `SH_BMC_ADDR`：只有 `Invoke-WinPE.cmd` 读；`Collect-Bmc.ps1` 只认 `-Address`/`-Host` 等参数，不要以为设了环境变量就能省掉地址。
5. `BMC-005`（带外采集降级）有 runbook（`docs/runbook/BMC-005.md`），但 `rules/*.rules` 里没有对应的规则行——它只由 `Collect-Bmc.ps1` 产出，所以 runbook 共 51 篇、规则判定 id 共 50 个。
6. `baseline` 子命令能解析 `--machine-id`，但 `list`/`dir`/`save`/`compare` 都不使用它（仅出现在"未知动作"的报错文本里）。

**必须真机验证的部分**：真实 BMC 的 Redfish/IPMI 行为（`-SkipCertCheck`、`-Protocol Ipmi`、SEL 分页）、真实 U 盘的写保护与只读挂载判定、真实 WinPE 里 PowerShell 是否为可选组件（决定走分支①/②/③）。这三类无法用夹具覆盖，交付前需现场跑一遍。
