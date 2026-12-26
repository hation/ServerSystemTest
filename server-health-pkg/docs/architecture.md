# server-health 巡检包架构说明

本文讲"为什么这样切"，不重复现场操作步骤（操作见 `docs/README.md`、`docs/cli-reference.md`、`docs/operation-manual.md`、`docs/win-usage.md`）。
读者对象：要改代码、加判定项、接手维护的人。文中每条契约都对齐仓库当前实现，不是计划稿。

## 一、一句话定位与设计约束

`server-health-pkg` 是一个**离线、只读**的服务器现场巡检包：在目标机上跑 `bash health.sh`，产出归一化事实（facts）、判定结论（findings）、一份自包含 HTML 报告和两档交付包；目标机起不来（WinPE）时改由 Windows 侧做带外 BMC 采集，再用 `Merge-Health.ps1` 合成对外报告。

约束是硬门槛，不是"尽量"：

| 约束 | 具体口径 |
| --- | --- |
| 离线 | 不联网、不装包、不调外网 API；依赖全部随包或系统自带 |
| 只读 | 不写目标系统盘、不改网络/驱动/BIOS/BMC/RAID、不 mount、不 remount、不 power 操作 |
| 零运行时依赖 | 纯 bash + GNU awk + coreutils/findutils/grep/sed；**不引 jq / python / yq**，JSON 与 HTML 全手写 |
| Linux 侧运行环境 | bash ≥ 4 + GNU awk；目标系统 Ubuntu 22.04 / 24.04、Kylin V10 |
| Windows 侧运行环境 | Windows PowerShell 5.1（Win10/11、Server 2016+、WinPE），只用 `ConvertFrom-Json` / `Compress-Archive` / `tar.exe` |
| 五态 | `PASS` / `WARN` / `FAIL` / `INFO` / `SKIP`；总判定取最差：有 FAIL→FAIL，否则有 WARN→WARN，否则 PASS |
| 退出码 | `0` 无 FAIL（可含 WARN）/ `1` 存在 FAIL / `2` 参数或运行错误 / `3` 保留（当前不返回） |

`set -uo pipefail` 但**不加 `-e`**：单个采集器失败不得中断整轮（`health.sh` 文件头第 29 行写明）。代价是"失败必须显式记账"，这就是后面第六节全部机制的由来。

## 二、分层架构

### 2.1 分层图

```
                     ┌──────────────────────────────────────────────┐
   入口编排层         │ health.sh                                    │
   （只管调度）       │  子命令分发 / 退出码归一 / run_round /        │
                     │  _entry_finish / write_next_steps / 菜单      │
                     └───────┬───────────────────────────┬──────────┘
                             │  调函数，不自己抓数据      │
                     ┌───────▼───────────┐       ┌───────▼──────────┐
   采集层             │ collect-platform  │       │ live.sh（旁挂）   │
   （只写 facts+raw） │ collect-ras/pcie  │       │ Live/WinPE 判定   │
                     │ collect-storage   │       │ 输出目录选择      │
                     │ collect-network   │       │ verify-pre 门禁   │
                     │ collect-software  │       │ raw 裁剪 / 脱敏   │
                     │ collect-bmc       │       └───────┬──────────┘
                     │ detect.sh（env）  │               │
                     └───────┬───────────┘               │
                             │ fact_add → facts/<域>.tsv │
                     ┌───────▼───────────┐               │
   事实层             │ facts/ env platform pci ras       │
   （唯一判定输入）   │        storage net nic sw bmc     │
                     └───────┬───────────┘               │
                             │ 只读 facts/*.tsv          │
                     ┌───────▼───────────┐               │
   判定层             │ rules.sh + rules/*.rules          │
                     │ 一个 awk 进程完成分组/实例展开/比较│
                     └───────┬───────────┘               │
                             │ findings.tsv（11 列）     │
                     ┌───────▼───────────────────────────▼──────────┐
   报告层             │ report.sh                                     │
   （只读，不改结论） │ summary.txt / health.json / report.html /      │
                     │ manifest.sha256 / 两档包（内部 tar.gz、对外 zip）│
                     └───────┬───────────────────────────────────────┘
                             │
                     ┌───────▼───────────┐      ┌──────────────────┐
   旁挂：基线层       │ baseline.sh        │      │ Windows 带外链路  │
                     │ dir/save/latest/   │      │ Collect-Bmc.ps1   │
                     │ diff（读 health.json）│    │ → phase-oob/      │
                     └───────────────────┘      │ Merge-Health.ps1  │
                                                │ → 合成对外报告     │
                                                └──────────────────┘
```

### 2.2 职责边界（"谁不许做什么"）

| 层 | 只做 | 明确不许 |
| --- | --- | --- |
| 入口编排 `health.sh` | 解析参数、调度、退出码归一、写 NEXT-STEPS、收尾顺序 | 不直接抓取系统事实：读 `/sys`、`/proc`、`/etc` 必须经 `read_sys`，带超时的采集命令必须经 `run_cmd`；自己只用 coreutils 做目录与计数这类编排动作 |
| 采集层 `collect-*.sh`、`detect.sh` | 只写 `facts/<域>.tsv` 与 `raw/` | **不做判定**，不写 PASS/FAIL；读不到就不写该 key（不写 unknown 顶位） |
| 事实层 `facts.sh` | 定义 5 列契约、写入校验、`fact_get` / `fact_count` | 不做业务解释；非法 key/空 evidence 直接拒写 |
| 判定层 `rules.sh` | 只读 `facts/`，产出 `findings.tsv` | 不读 `raw/`；不猜（缺 key 一律 SKIP） |
| 报告层 `report.sh` | 只读 `findings.tsv` + `facts/`，写四件产物与两档包 | 不改 status、不重算规则；判定缺失/0 行时不出包 |
| 基线层 `baseline.sh` | 存/取/比 `health.json` | 不参与当轮判定；不降级到 `/tmp` 存基线 |
| Windows 侧 `Merge-Health.ps1` | 拼接、重新计数、渲染、打包 | **不重判**：带外 findings 原样并入，不改上游 status；不做基线 diff |

一条经验：判定口径只允许存在一处。例如带内 BMC 探测（`/dev/ipmi0` + `ipmitool mc info`）只在 `detect.sh` 实现，`collect-platform.sh` 直接复用 `env` 域的 `bmc.version`，避免两处解析漂移（`lib/collect-platform.sh` 文件头有这条说明）。

## 三、目录结构与模块职责

### 3.1 目录树

```
server-health-pkg/
├── health.sh            唯一入口：snapshot / full / menu / baseline / verify-pre / version / help
├── VERSION              包版本（sh_init 读成 SH_VERSION）
├── lib/                 全部实现（14 个 .sh）
├── rules/               5 份规则文件 / 50 个判定 id（52 行，PCI-002、NET-004 各两行 AND）
├── profiles/            6 份机型 Profile（generic-linux 为兜底）
├── share/report.tpl     HTML 模板（Linux 与 Windows 两端共用）
├── windows/             Collect-Bmc.ps1 / Merge-Health.ps1 / Invoke-WinPE.cmd
├── docs/                说明、手册、runbook/（每个判定 id 一篇）
├── tests/               不在发布包内（pack.ps1 显式排除）
└── pack.ps1             打 zip：显式清单 + 自检（含"每个判定 id 必须有 runbook"）
```

`pack.ps1` 用**显式清单**而非通配扫描（`$includeFiles` / `$includeDirs`），并在打包后自检：包内条目名不得出现 `tests/`、`dist/`、`server-health-out`、`*.json`、`*.log`、本机绝对路径；`rules\*.rules` 引用的每个 id 都要有 `docs\runbook\<id>.md`。

### 3.2 lib 模块职责表

| 文件 | 做什么 | 输入 | 输出 / 副作用 | 失败时 |
| --- | --- | --- | --- | --- |
| `common.sh` | `sh_init` 导出 `SH_ROOT`/`SH_PKG_DIR`/`SH_VERSION`/`SH_TMP`；`run_cmd`、`read_sys`、`json_escape`、`sanitize_pattern`/`sanitize_text`、`ts_now` | 环境变量 | `run_cmd` 把 stdout+stderr 落 `<out>`、退出码落 `<out>.rc`；`have` 探测命令 | `run_cmd` **恒返回 0**，成败只看 `.rc`（超时 124） |
| `facts.sh` | fact 5 列契约；`fact_add`/`fact_get`/`fact_count`；`with_fact_source` 作用域切换 source | `FACTS_DIR` | 追加写 `facts/<domain>.tsv` | 非法 domain/key/source、空 evidence → `log_err` + 返回 1，不写 |
| `detect.sh` | `detect_env` 写 `env` 域（OS/内核/机型/SN/UUID/BIOS/SecureBoot/taint/hostname/虚拟化/包管理器/`machine_id`+`id_quality`）；`machine_id_quality` 判占位身份 | `SH_ROOT`、命令、`RAW_DIR` | 重写 `env.tsv`；raw 证据落 `RAW_DIR` | raw 目录不可写 → `log_warn` + 返回 1（编排层据此中止，不产零事实报告） |
| `profile.sh` | `profile_load`/`profile_get`/`profile_expected_pci`/`profile_threshold`/`profile_ignored`/`profile_verified`/`profile_kernel_lock_mode` | `profiles/*.profile` | 导出 `PROFILE_NAME`/`PROFILE_FILE`；无写盘 | 找不到或缺 `[meta]` → 返回 1（编排层回退 `generic-linux` 并 WARN） |
| `collect-platform.sh` | `platform` 域：CPU 数/型号、DIMM 数与容量、BIOS 版本、`/proc/cmdline`、taint | `read_sys` + `dmidecode` | `facts/platform.tsv` + raw | 恒返回 0；单项缺失只跳过该 key |
| `collect-ras.sh` | `ras` 域（EDAC ce/ue、MCE/AER/dmesg 签名）+ `collect_pcie`（`pci` 域：数量/驱动/链路/槽位/空桥/BAR） | `read_sys`、`dmesg`、`lspci -vv`、`dmidecode` | `facts/ras.tsv`、`facts/pci.tsv` + raw | 恒返回 0；dmesg 不可得则整组不写（规则层 SKIP） |
| `collect-storage.sh` | `storage` 域：盘型号/序列/容量/rota、HBA 驱动与 vermagic、根盘与 `on_hba`、`df` 使用率/inode、SMART health、LVM/MD 计数 | `fast\|full` 参数 | `facts/storage.tsv` + raw；进入时清 `storage.tsv` | 恒返回 0；命令缺失/超时只跳过对应 key |
| `collect-network.sh` | `net` + `nic` 域：operstate/carrier/speed/bdf/role/L3 地址、驱动、netdev_count、默认路由、DNS、管理方式；full 追加 `ethtool -S/-m` | `fast\|full` 参数 | `facts/net.tsv`、`facts/nic.tsv` + raw；进入时清两文件 | 恒返回 0；netdev→BDF 映射不完整时**整体不写** `nic.*.netdev_count` |
| `collect-software.sh` | `sw` 域：failed units、journal 错误去重计数、包管理器、只读完整性校验、时间同步 | `systemctl`/`journalctl`/`dpkg`/`rpm`/`timedatectl` | `facts/sw.tsv` + raw；进入时清 `sw.tsv` | 恒返回 0；`rc≠0` 时不写（"缺工具"不等于"0 个失败"） |
| `collect-bmc.sh` | `bmc` 域：带内 IPMI 可用性、SEL critical 数、传感器状态、PSU 数与冗余 | `/dev/ipmi0` + `ipmitool`（≤40 请求） | `facts/bmc.tsv` + raw；输出过 `sanitize_text` | 恒返回 0；不可用时只写 `bmc.available=no`，**其余 key 一律不写** |
| `rules.sh` | `rules_run` 读 `facts/` + `rules/*.rules` + Profile，产出 `findings.tsv`；`rules_summary` 打五态计数 | `FACTS_DIR`、`WORK`、`PROFILE_FILE`、`SH_SKIP_KEY_GLOBS` | 写 `${WORK}/findings.tsv`；evidence 兜底时写 `raw/rules-<id>.txt` | 参数/目录错 → 返回 1/2（绝不静默全绿）；facts 目录缺失 → `log_warn` 后全部 SKIP |
| `report.sh` | `report_summary`/`report_json`/`report_html`/`report_manifest`/`report_pack` | `WORK/findings.tsv`、`WORK/collectors.tsv`、`FACTS_DIR`、`share/report.tpl` | 四件产物 + 两档包 + `pack/` 暂存目录 | 判定缺失/0 行 → summary 写"不可用"并返回 1，`report_pack` 不出包；打包工具缺失 → 降级并 `log_warn` |
| `baseline.sh` | `baseline_dir_resolve`/`baseline_save`/`baseline_latest`/`baseline_diff` | `health.json` | 写 `<基线目录>/<machine_id>/<ts>.json`；diff 打到 stdout | 无可写目录 → 返回 1（不降级 `/tmp`）；`findings` 无法配对 → 判不可解析并中止比较 |
| `live.sh` | `live_detect`/`live_is_live`/`live_winpe_*`/`live_resolve_out`/`live_media_writable`/`live_verify_pre`/`live_trim_raw`/`live_sanitize_dir` | 挂载表、`SH_ROOT`、`BASELINE_DIR` 之外的路径参数 | 创建输出/raw 目录；就地裁剪与脱敏文件；写 `raw/RAW-TRIM-NOTICE.txt` 与 `<phase>/summary-raw-trim.txt` | 输出目录不可写 → 返回 1/2 并给替代路径；脱敏写回失败 → 2（拒绝出包） |

另有三块不在 `lib/`：`rules/*.rules`（声明式判定，见 4.3）、`profiles/*.profile`（机型期望值，见 8.3）、`share/report.tpl`（HTML 模板，占位符约定见 4.6）。

## 四、核心契约

### 4.1 fact TSV：5 列，列序是 key / value / **source** / **evidence** / excerpt

`lib/facts.sh` 是唯一权威。注意第 3 列是 `source`、第 4 列才是 `evidence`（读代码时最容易记反的一处）。

真实样例（`tests/fixtures/merge-run/facts/env.tsv`，制表符分隔）：

```
machine_id	H620G50SNABC123	in-band	raw/dmidecode-system.txt:1	
model	H620-G50	in-band	raw/dmidecode-system.txt:3	
```

- **key 字符集**：`[A-Za-z0-9._:-]`，点分层级；显式禁止 `*` 与 `?`（通配只属于 `fact_count` 的 pattern）。含其它字符直接拒写。
- **domain 字符集**：`[A-Za-z0-9_-]`（domain 会拼进文件名，必须掐死路径分隔符）。现有域：`env` `platform` `pci` `ras` `storage` `net` `nic` `sw` `bmc`。
- **source 白名单**：`in-band` / `oob-ipmi` / `redfish` / `os` / `vendor-cli` / `manual`。优先级：`fact_add` 第 6 参数 > `SH_FACT_SOURCE` > 默认 `in-band`；作用域切换用 `with_fact_source`（push/pop，不套子 shell，副作用照常生效）。
- **evidence 必填非空**：格式统一 `raw/<文件>:<行号>`，行号指向原始输出里真实命中的那一行；空 evidence 直接拒写（"无法回溯的事实"不许进库）。
- **同一 key 允许多行**（多盘/多网口/多传感器），写入前把 key/value/evidence/excerpt 里的制表符、换行、回车压成空格，保证列数恒为 5。
- **`fact_get` 空值语义**：key 不存在 → 返回 1 不输出；key 存在但值为空 → 返回 0 输出空串。
- **`RAW_DIR` 要求**：证据文件必须落 `RAW_DIR`；未设置时落 `$SH_TMP/raw` 并 `log_warn`（那样报告里的 `raw/...` 路径就没有对应文件）。目录不可写时采集器返回 1，宁可整轮失败也不产"零事实"的假绿。

### 4.2 findings TSV：11 列

```
id  status  severity  title  actual  expected  evidence  impact  hint  runbook  source
```

- **产生者**：`rules_run`（带内）；`windows/Collect-Bmc.ps1`（带外，同样 11 列）。
- **消费者**：`report.sh`（summary/json/html/包）、`health.sh` 的 `write_next_steps` 与终端块、`live_trim_raw`（按第 7 列保护关键证据）、`Merge-Health.ps1`（合并两侧）。**列序不得改**。
- `status` ∈ 五态；`severity` ∈ `P0|P1|P2|P3`；`runbook` 形如 `docs/runbook/<ID>.md`；`actual` ≤ 200 字节（截断点退到合法 UTF-8 边界，不留半个汉字）；`impact` 为空时按 severity 映射默认文案。
- `evidence` 是唯一允许多项的列（`raw/a.txt:12,raw/b.txt:3`），报告层按 `,;` 切开、逐项校验是否像路径。

真实样例（`tests/fixtures/merge-run/findings.tsv`，一行一条判定）：

```
NET-008	FAIL	P0	Mellanox 报告高温或固件致命错误	dmesg 命中 'High temperature (synd 0x10)' 与 'Fatal error'	期望：无 High temperature / Fatal error	raw/dmesg-mlx5.txt:12-35	固件进入 fatal，网口可能消失	检查 ASIC 温度/风扇/风道；换槽交叉验证	docs/runbook/NET-008.md	in-band
```

### 4.3 规则行：10 列 `|` 分隔

```
id|status|severity|key|op|value|title|hint|runbook|impact
```

- 字段里不允许再出现 `|` 与制表符；`#` 注释、空行忽略；列数不是 10 → 该行丢弃并在 stderr 告警。
- 一个 `id` = 一条结论（一行 finding）；**同 id 多行 = AND**。`status` 是"命中判定条件"时的状态，未命中 → `PASS`。
- `key` 支持 `{inst}`（同 id 多行按实例绑定）与 `*`（单行通配聚合），两者不可混用。

真实样例（`rules/40-storage.rules`）：

```
STO-003|FAIL|P0|storage.smart.{inst}.health|in|FAILED,BAD,NOT OK,WARN|磁盘 SMART 自评失败|立即备份该盘数据并更换；不要在同一背板槽位继续插新盘做验证|docs/runbook/STO-003.md|盘已自评失效，随时可能掉盘，数据有丢失风险
```

**`{inst}` 展开语义**：同 id 组内所有含 `{inst}` 的行用**同一实例**展开；实例集合取组内各行 key 展开的并集。只有某实例在该组**所有行上都命中**才算命中实例——否则"四口坏一口"会误报全部端口。

**缺 key → SKIP**（不是 FAIL、也不是 PASS）：`actual` 写清缺哪个 key。唯一例外是 `op=missing`（显式声明"这个 key 不存在本身就是问题"）。

**实例缺 key 的处置**（曾经假绿过）：某实例在组内任一 `{inst}` 行上不可判定时进 **skip 集**；若"命中实例数 == 0 且 skip > 0" → 整条 **SKIP**，原因里列出被跳过的实例与缺的 key。只有"所有实例都完整判定过且未命中"才允许 PASS。

**`anchor:` 锚点**：`op=missing` 的 `value` 有两种合法形态——`-`（实例集合由该行 key 展开）或 `anchor:<含 * 的 key 模式>`（实例集合改由锚点展开，如 `anchor:net.*.operstate`）。后者专治"拿不到 bdf 的网口根本不会出现在 key 集合里"这类死规则；锚点只影响实例集合，缺 key 退 SKIP 的语义不变。

**算子清单**（`pred()` 与 Profile 类分支的并集）：

| op | 语义 |
| --- | --- |
| `eq` / `ne` | 相等/不等；两侧都是数字时按数值比 |
| `lt` / `gt` | 数值比较；遇非数值该行不可判定，整组退 SKIP（不猜） |
| `contains` | 子串包含 |
| `regex` | ERE 匹配 |
| `in` | 值属于逗号集合（用 `,` 而非 `|`，因为 `|` 是列分隔符） |
| `missing` | 该 key 不存在即命中；`value` 为 `-` 或 `anchor:<pattern>` |
| `count_lt` / `count_gt` | 数**匹配到的 fact 行数**；0 行 → SKIP |
| `delta_gt` | 需要前后基线，规则层直接返回 SKIP（对比在 `baseline.sh`） |
| `gt_profile` | `value` 形如 `<阈值key>:<默认值>`，阈值取 Profile `[thresholds]`，缺失回退默认值 |
| `profile_eq` | `value` ∈ `model/os/kernel/bios`，读 Profile `[target]`；kernel 走 `kernel_lock`（off→SKIP、base→补丁号差异 WARN、exact→严格） |
| `profile_pci` | `value` 是 role 过滤（`*`/`net`/`hba`/`gpu`/子串），逐项比对数量与驱动 |
| `profile_absent` | 读 `[expected_absent]`，组件存在即命中（裸机场景记 INFO，绝不 FAIL）；一条事实都没有 → 不可判定 |
| `vermagic_match` | 外部模块 vermagic 与**运行内核**比对；基础版本一致仅补丁号不同 → WARN |

**期望比对分级**：`profile_verified=no` 的机型，"期望不符"最高只能 WARN（未在真机核对过的估算值不许造成假 FAIL）。

**`SH_SKIP_KEY_GLOBS`**：编排层按档位设置"本轮压根没采的域"。快检时是 `pci.* net.*.module.*`，相关 id 退 SKIP 时原因**前置**「快检不含该项，请用 full 补齐」——"没查"与"本机没有"必须能区分，且这句放在最前面，避免被 200 字节截断吃掉。

### 4.4 health.json

顶层键固定 8 个：`schema_version`、`tool`、`run`、`env`、`summary`、`findings`、`assets`、`metrics`。

真实片段（`tests/fixtures/baseline/pre.json`，同样是 `report.sh` 的输出形状）：

```json
{
  "schema_version": "1.0",
  "tool": {"name": "server-health", "version": "0.1.0"},
  "run": {
    "machine_id": "H620G50SNABC123",
```

- `run`：`machine_id` / `id_quality` / `hostname` / `phase` / `mode` / `started_at` / `duration_s` / `collectors[]`（每项 `{name,status,reason}`，来自 `collectors.tsv`）。
- `env`：`model` / `serial` / `bios` / `bmc` / `os` / `kernel` / `arch` / `secure_boot` / `tainted`（数组；空或 `0` 时为 `[]`）。
- `summary`：五态计数对象。
- `findings[]`：每项 8 个字段 `{id,status,severity,title,actual,expected,evidence,source}`；`evidence` 是数组 `[{"file": "...", "lines": "..."}]`，占位符（空 / `—` / `-` / `无` / `n/a`）输出 `[]`，绝不编造路径。
- `assets`：`pci` / `netdev` / `disks` / `cpus` / `dimms`（字符串数组，从 facts 派生）。
- `metrics`：`temps` / `fans` / `counters` / `smart` / `dmesg`（对象，`{"key": 数值}`，同 key 只留首次出现）。

**三方一致性**是硬要求：`report.sh` 写、`baseline.sh` 读、`Merge-Health.ps1` 读后重写，三者必须同构（多/少一个字段都会让 `baseline.sh` 手写 awk 的 `id`+`status` 配对错位，或让 Windows 侧重算的计数对不上）。`baseline.sh` 用"整份文件压平后按顺序配对 `"id"` 与 `"status"`"的土办法解析，并靠 `U` 行检测配对错位——一旦不成对，整份判不可解析，宁可不出 diff。

### 4.5 输出目录布局

```
<out>/server-health-<machine_id>-<yyyyMMdd-HHMMSS>/
├── .sh-run-meta               mode= / phase= / machine_id= / version= / started=（`_entry_run_meta_write`）
├── phase-pre/                 或 phase-post/（同一次 post 运行优先）
│   ├── summary.txt            一页结论（三段）
│   ├── health.json            机器可读结论
│   ├── report.html            自包含报告（无外链）
│   ├── NEXT-STEPS.txt         证据在哪 / FAIL 条目 / 怎么发出去 / 前后对比 / U 盘与 WinPE
│   ├── findings.tsv           判定明细（11 列）
│   ├── collectors.tsv         采集器执行情况（3 列：name / status / reason）
│   ├── summary-raw-trim.txt   仅当 raw 超限裁剪时出现，report_summary 整段拼进 summary
│   ├── facts/<域>.tsv         归一化事实
│   └── raw/                   原始证据（含 RAW-TRIM-NOTICE.txt）
├── history/fast/              full 复用快检 run 目录时，上一轮快检产物移到这儿
├── baseline/                  本次保存的基线副本（`_entry_baseline_save`）
├── diff.txt                   仅 --phase post --baseline-compare 时生成
├── pack/{internal,external}   打包降级时的目录形态（无 tar / 无 zip）
├── manifest.sha256            run 目录完整性清单（sha256 优先，退 shasum/md5sum，再退"仅文件清单"）
├── server-health-<id>-<ts>.tar.gz          内部全量包
└── server-health-summary-<id>-<ts>.zip     对外精简包（无 zip 时同名 .tar.gz）
```

- **两档包的差别**：内部包带 `raw/` 全量原文；对外包只带 FAIL/WARN 引用的证据（按相对路径保留子目录），复制前逐行过 `sanitize_text` 二次脱敏，且 `NEXT-STEPS.txt` 里的本机绝对路径替换成 `<运行目录>` / `<输出目录>`。
- **`collectors.tsv` 的 `status`**：`ok` / `partial`（采集器返回非零，缺失项会在报告里记 SKIP）/ `skip`（该档位不跑），例如快检固定写：

```
pcie	skip	快检不含全设备 lspci -vv（用 full 做全量取证时补齐）
```

- **`.sh-run-meta`** 是 full 的复用判据：只有"上一轮同阶段、同 machine_id、`mode=fast`"的那一个 run 目录会被复用，快检结果先移入 `history/fast/`。

### 4.6 HTML 模板占位符

`share/report.tpl` 里的 `{{TITLE}}`、`{{META}}`、`{{KPI}}`、`{{FINDINGS}}`、`{{FOOTER}}` **必须各自独占一行**（模板里就是这样写的）：

```html
<section class="kpi-row">
{{KPI}}
</section>
```

原因写在 `report.sh` 文件头：报告正文可能含 `&`，用 `${var//pat/repl}` 会被 bash 5.2 的 `patsub_replacement` 吃掉，所以 `report_html` 按行整体替换、正文原样 `printf` 输出；占位符若与标签同行，整行（含 `<title>`/`<h1>`）都会被替换掉。

## 五、关键流程时序

### 5.1 Linux 快检 → 全量

1. `main()` 按 `cmd_${cmd//-/_}` 分发到 `cmd_snapshot`，解析 `--out/--fast/--full/--profile/--phase/...`；未知参数直接返回 2。
2. `live_resolve_out` 定输出目录：拒绝 `/`、`/proc`、`/sys`、`/dev` 与 `/etc /boot /usr /bin /sbin /lib /lib64 /var/lib`；`/opt /root /var/log /tmp` 允许但 WARN；写入能力用**探针文件实测**（root 下 `[ -w ]` 恒真）。不可写即中止，**绝不改写到 `/tmp`**。
3. `live_detect` 判 Live / 已安装系统（强标记 → 根文件系统类型 → 弱标记）；`live_winpe_oob_only` 命中则走 `_entry_winpe_only`（只写 NEXT-STEPS 包，退出码 0）。
4. `profile_load` 加载机型期望值；失败回退 `generic-linux` 并 WARN，再失败则继续采集（Profile 类判定会 SKIP）。
5. 在输出目录下建临时 `stage`，先 `live_verify_pre` 门禁（bash 版本 / GNU awk / 必需命令 / 输出目录可写 / 剩余空间 / Profile 可加载 / `RAW_DIR` 可写），有 FAIL 就中止并返回 2。
6. `detect_env` 先拿机器身份（run 目录名要用 `machine_id`），`_entry_override_machine_id` 可覆盖；随后把 `stage` 内容搬进 `phase-pre/{facts,raw}`。
7. `run_round fast`：按序跑 `collect_platform` → `collect_ras` →（快检不跑 `collect_pcie`，在 `collectors.tsv` 记 skip）→ `collect_storage fast` → `collect_network fast` → `collect_software` → `collect_bmc`；每个采集器在子 shell 里跑，非零只记 `partial` 不中断。
8. `rules_run "$SH_PKG_DIR/rules"` 产出 `findings.tsv`；失败返回 2（"没有可信结论"不等于"一切正常"）。
9. `live_trim_raw` 裁剪（关键证据不裁）→ `live_sanitize_dir` 全目录脱敏；脱敏失败**拒绝出包**并返回 2。
10. `_entry_finish` 依次：`report_summary` → `report_json` → `report_html`（任一失败返回 2，交付不完整）→ 基线对比/保存 → `write_next_steps` → `report_pack` → `report_manifest` → 终端醒目块。
11. 退出码：有 FAIL → 1，否则 0。`_entry_normalize_rc` 把非 `0/1/2/3` 的返回值统一折成 2。

全量（`full`）与快检共用同一条路径，差别只有三处：`--full` 参数、`run_round full`（多跑 `collect_pcie`、`collect_storage full`/`collect_network full`、`SH_SKIP_KEY_GLOBS` 置空）、以及 `_entry_reuse_run` 命中时复用上一轮快检 run 目录并把旧产物移入 `history/fast/`。

### 5.2 基线 pre/post 对比

1. 默认策略：`--phase pre` 自动保存基线，`--phase post` 自动先对比再保存（`--baseline-save` / `--baseline-compare` 可显式覆盖）。
2. `baseline_dir_resolve` 按优先级选第一个**实测可写**的目录：`BASELINE_DIR`（`--baseline-dir` 同名）> `<out>/_baseline` > `<pkg>/../server-health-baseline` > `./server-health-baseline`；全不可写则返回 1 并列出尝试过的路径，**不降级到 `/tmp`**（重装会清掉）。
3. `baseline_save` 复制到 `<基线目录>/<machine_id>/<ts>.json`（`machine_id` 取 `run.machine_id`，按 `[A-Za-z0-9._-]` 归一化；同秒重名追加 `-1`）。
4. `baseline_latest` 取该机最新一份；`baseline_diff` 只比三项：`findings` 的 id→status（FAIL(4)>WARN(3)>PASS(2)>INFO(1)>SKIP(0)，更差记"退化"）、`metrics` 数值变化、`env` 版本字段。
5. diff 写到 `<run>/diff.txt`；结论行只统计会拉低现场判定的事项（判定退化 + 新增 FAIL/WARN + 温度上升），风扇转速上升、计数下降只记录不算退化。

### 5.3 Windows 带外采集 → 合并 → 出对外报告

1. `windows\Invoke-WinPE.cmd` 先判 WinPE（系统盘 `X:` / `System32\winpe.jpg` / `winpe.ini`），再分三支：有 PowerShell → 转调 `Collect-Bmc.ps1`；没有但有 `ipmitool.exe` → 只跑只读 IPMI 命令落盘；都没有 → 打印中文手工清单。后两支恒退出 0，不因环境不全中断重装现场。
2. `Collect-Bmc.ps1` 只发 Redfish GET 或只读 IPMI（`mc info`/`fru print`/`sel elist`/`sensor list`/`sdr type`），单次运行最多 40 个请求、每资源只取一次、失败重试 1 次后停止；产物在 `<Out>/phase-oob/`：`raw/`（已脱敏）、`facts/bmc.tsv`、`env.tsv`、`findings.tsv`（11 列）。口令只从 `SecureString` 或 `$env:SH_BMC_PASS` 进，不打印不落盘。
3. `Merge-Health.ps1 -RunDir <Linux run 目录> -OobDir <带外目录> -Out <输出>`：读两侧 `findings.tsv`，**不重判**；跨来源同 id 按"更严重者胜"保留一条（severity 取更严重者，evidence 合并、actual 拼接并标注来源，title 标注两端），同来源内同 id 不合并（按行计数）。
4. 计数与判定口径与 `report.sh` 对齐：全部 SKIP → 总判定「不可用」；`total=0` → 同档并**不产两档包**、退出码 2；只有带外时 `run.mode=bmc-only`，明确写"未做带内采集"，不假装带内 PASS。
5. 跨机身份拦截：两侧 `machine_id`/`serial` 都有真实值且完全不重叠 → 中文报错 + 退出码 2；`id_quality=placeholder` 的一侧不计入比对集合（只写 `[注意]`）。确认同一台时可 `-AllowMachineMismatch` 显式放行并在 summary 顶部标注。
6. 输出 `summary.txt` / `health.json` / `report.html` / `manifest.sha256` + 两档包；`diff.txt` 只在输入目录已有时原样复制（本工具不做基线对比）。

## 六、防假绿机制

这一节是本项目的核心品质点。规则很简单：**不确定就不许说话，没数据就不许说"没问题"**。

1. **缺数据源 = SKIP 且必须写原因**。采集器读不到就不写 key（不写 unknown 顶位、不写假 0）；判定层缺 key 一律 SKIP，`actual` 写清缺哪个 key（实例作用域下还要列出被跳过的实例）。
2. **`SKIP>0` 禁用"无异常"**。`_report_skip_note` 只在 `SKIP=0` 时才允许出现"无异常"；否则 summary 写成「无 FAIL / WARN；其中 N 项因缺数据源未判定，结论仅覆盖已判定项」。
3. **全部 SKIP → 总判定"不可用"**。`_report_verdict_note` 在 `PASS=WARN=FAIL=0 且 SKIP>0` 时给"本档全部判定项被跳过，结论不可用，请以 root 重跑"。
4. **判定缺失或 0 行 → 不出包**。`_report_findings_usable` 要求"文件可读**且**归一化后至少 1 条"；否则 `report_summary` 返回 1 并写"不可用"正文，`report_pack` 直接拒绝出包（`log_err "不出包：..."`）。WinPE 的 `: > findings.tsv`、复制不完整的 run 目录、判定层中途崩溃都归这一档。
5. **非法行丢弃 + 告警**。`_report_findings_norm`：列数 `<11` 或 `status` 不属于五态 → 丢弃该行并在 stderr 说明；**超列（>11）以第 2 列（状态）为锚点重排**，多余列优先并入 `evidence`（唯一允许多项的列），若并入后不像路径则回退并入 `actual`——绝不带着错位继续统计。Windows 侧 `Merge-Health.ps1` 同口径。
6. **evidence 不可为空**。`rules.sh` 的 `emit` 对 FAIL/WARN 做护卫：为空先退到该域主证据文件（`pci` → `raw/collect-pcie-dnnk.txt:1`，`net`/`nic` → `raw/net-bdf-map.txt:1`），仍拿不到就由引擎写 `raw/rules-<id>.txt`（判定说明）并引用它、同时 `log_warn`。"卡没被枚举"这类结论最需要证据，所以不许空着。
7. **跨机身份拦截**。`Merge-Health.ps1` 发现两端真实身份完全不重叠就拒绝合并（退出码 2），禁用"静默合并两台机器的数据"。
8. **BMC 分页与单 PSU 退 SKIP**。带外 SEL 响应带 `Members@odata.nextLink`（分页）时**不写** `bmc.sel.critical.count`（只取了一页就不是全量）；带内只有 1 个 PSU 时**不写** `bmc.psu.redundancy`（没有"冗余"可比，判 ok 等于说"冗余正常"），让 BMC-003 缺 key 退 SKIP。
9. **采集器恒返回 0，成败只看 `.rc`**。`run_cmd` 把 stdout+stderr 落文件、退出码落 `<out>.rc`、超时写 124，函数本身恒返回 0；调用方一律读 `.rc` 判成败。这样"命令失败"不会被闭包吞掉，也不会因 `set -e` 缺位而误判成功。
10. **可写性靠探针实测**。`live_media_writable` / `_baseline_dir_writable` 都是 mkdir + 建临时文件再删，不用 `[ -w ]`（root 下恒真，会把只读挂载点误判成可写）。
11. **脱敏失败即拒绝交付**。`live_sanitize_dir` 写回后要校验（文件还在、行数没变多），任一失败返回 2；`cmd_snapshot` 据此拒绝出包并提示"证据仍留在本机目录（未打包）"。
12. **规则引擎的参数错误不当"跑全部"**。`rules_run --only` 空前缀返回 2（否则调用方写错变量会静默跑全部规则），规则目录/文件不存在返回 1。
13. **测试框架自身也不许假绿**。`tests/run-tests.sh` 按 `testcase_` 函数计数；子 shell 异常退出（拿不到完整标记）或"标记失败但没有失败用例"时补记一条 FAIL。

## 七、可测试性设计

- **`SH_ROOT` + 假 `PATH` → 零硬件复现**。`read_sys` 自动拼 `$SH_ROOT`，所以整棵 `/sys`、`/proc`、`/etc` 都能换成夹具；外部命令靠把 `tests/fixtures/<场景>/bin` 放到 `PATH` 最前面来伪造（`lspci`、`ethtool`、`ip`、`smartctl`、`ipmitool`、`dpkg`、`rpm`…都是 bash 脚本）。
- **用例隔离**：`tests/run-tests.sh` 给每个用例文件设 `CASE_DIR`（夹具目录）、`FACTS_DIR`（临时 facts），用例在子 shell 里跑，互不共享 `SH_TMP` 状态；`_scn_iso` 还会把宿主机的真实命令藏起来，保证同一份用例换台机器结论一致。
- **计数口径**：一个 `testcase_` 函数 = 一个用例；末行固定 `PASS n / FAIL m`，`FAIL` 大于 0 时退出非 0。当前 17 个用例文件、226 个用例。
- **15 组场景端到端**（`tests/cases/test_scenarios.sh`）：`scn01` 旧内核缺 15b3 … `scn15` 两档打包，每个场景都端到端跑 `health.sh`（子命令 + 假根 + 假命令），断言四件套存在、`findings.tsv` 11 列、**关键 finding 的具体 id 与 status**、以及退出码；期望写在与场景同名的 `tests/expectations/<场景>.expected`。
- **契约守卫**（第 16 个用例 `testcase_contract_rule_keys_covered_by_facts`）：把健康机快检 + 全量的 facts key 与 `rules/*.rules` 里所有 key 对账，某个 rule key 在健康机上一条事实都匹配不到就报红；带内刻意产不出的 key 必须登记在 `tests/expectations/contract-allowlist.txt`（含约定产出方 + 必须仍能 grep 到的字面串 + 原因），任一侧改名即报红。
- **分层可单测**：`FACTS_DIR`、`WORK`、`RAW_DIR`、`PROFILE_FILE` 全是环境变量级契约，采集器、规则引擎、报告层、基线层都能脱离入口单独跑（`tests/cases/test_rules.sh`、`test_report.sh` 就是这么做的）。

## 八、扩展指南

### 8.1 新增一条判定

1. 在对应 `rules/*.rules` 追加一行 10 列（id 前缀按域：`SYS/APP` 平台、`RAS/PCI` RAS+PCIe、`STO` 存储、`NET` 网络、`SW/BMC` 软件与带外）。动 `rules/10-platform.rules` 时先读它的文件头（格式与语义的权威说明在那里）。
2. 新增 `docs/runbook/<ID>.md`——`pack.ps1` 打包时逐 id 校验，缺一篇就打包失败；`findings.tsv` 第 9 列就是这条路径。
3. 确认 key 有采集方：跑一遍测试，契约守卫会告诉你哪个 key 没有任何事实匹配；确实只在故障机出现（或只由带外产出）的，登记到 `contract-allowlist.txt` 并写明产出方与字面串。
4. 需要新阈值就加到 Profile `[thresholds]`，规则里用 `gt_profile <阈值key>:<默认值>`（Profile 未声明时回退默认值，不会因缺配置变 SKIP）。
5. 不需要改 `health.sh`：判定条数与 id 都是数据驱动的，报告层按 11 列消费。

### 8.2 新增一个采集器

1. 写 `lib/collect-xxx.sh`，函数名 `collect_xxx`；**只写 facts + raw，不做判定，恒返回 0**。
2. 系统文件走 `read_sys`、外部命令走 `run_cmd`（超时秒数用 `SH_PLATFORM_TIMEOUT` 这类按域命名的环境变量，默认值写在文件里），成功与否只看 `<out>.rc`。
3. 每个 key 都要有真实行号的 evidence（`raw/<文件>:<行号>`）；读不到就不写该 key，绝不写 unknown 或假 0。
4. 在 `health.sh` 的 `run_round` 里用 `_entry_collect <名字> collect_xxx` 挂进轮次（快检不含的项要在 `SH_SKIP_KEY_GLOBS` 里登记，并让 `collectors.tsv` 记 `skip` 原因）。
5. 补 `tests/cases/test_collect_xxx.sh` + `tests/fixtures/<夹具>/bin`，覆盖"命令缺失 / 返回非零 / 超时"三种退化。

### 8.3 新增一个机型 Profile

1. 复制 `profiles/generic-linux.profile` 起手，段固定为 `[meta]`（必须有，否则 `profile_load` 拒绝）、`[target]`、`[expected_pci]`、`[expected_absent]`、`[modules]`、`[thresholds]`、`[ignore]`。
2. `[expected_pci]` 每行 `id | count | driver | role`，空字段保留占位（`profile_expected_pci` 按 `|` 切成 4 段，省略分隔符会错位）。真实样例（`profiles/h620-g50-ubuntu2404.profile`）：

```
[expected_pci]
#  id | count | driver | role
pci.1 = 15b3:101d | 2 | mlx5_core | 25g-data
```

3. **`[meta] verified` 的意义**：`verified = yes` 表示期望值已在真机核对；`no`（默认）时"期望不符"最高只判 WARN（`profile_verified` → 规则层降级）。新机型没核过就别写 yes，否则估算值会变成假 FAIL。
4. `[target] kernel_lock` 决定内核比对精度：`base`（默认，只比 X.Y.Z，补丁号差异 WARN）/ `exact`（逐字比，不一致可 FAIL）/ `off`（不校验，SYS-003 与 vermagic 类判定退 SKIP）。
5. 只用 `#` 注释、`key = value`、列表用 `|` 分隔——**不引 YAML 解析器**（零依赖约束）。

### 8.4 改共享契约要注意什么

- **fact 5 列 / findings 11 列 / 规则 10 列** 是跨层契约，改列序或列义要同步：`facts.sh`、全部 `collect-*.sh`、`rules.sh`、`report.sh`、`baseline.sh`、`windows/Collect-Bmc.ps1`、`windows/Merge-Health.ps1`、所有测试夹具。
- **health.json 字段**改动要三方同步（`report.sh` 写、`baseline.sh` 读、`Merge-Health.ps1` 读后重写），并同步 `tests/fixtures/baseline/pre.json`。
- **敏感词表**唯一来源是 `common.sh` 的 `SH_SANITIZE_PATTERN`；`live.sh`、`report.sh` 都是"取用"而不是"复制一份"。两处词表漂移 = 某个写入点漏脱敏。
- **退出码语义**不可扩张：`3` 是保留位，新增返回值前先确认 `_entry_normalize_rc` 会把它折成 2（调用方看到的只有 0/1/2/3）。

## 九、已知边界与不在范围内

- **不做修复动作**：不重启服务、不改配置、不清 SEL、不重建阵列。工具只出结论与处置建议（每条 FAIL 都有 runbook）。
- **不采集项**：硬件保修/资产台账、业务应用日志内容、性能压测、内核崩溃转储（kdump）内容、GPU 计算负载、交换机侧信息。
- **快检之快**是有代价的。快检与全量的实际差异只有四处，且只有前两处会整域缺事实（其余两处是"同一域里少几个 key"）：`collect_pcie` 不跑（全设备 `lspci -vv`、空桥、链路、BAR → `pci.*` 整域）、`ethtool -m` 不跑（光模块告警与温度 → `net.*.module.*`）、`ethtool -S` 不跑（`crc_err`/`symbol_err`/`link_down_events`/`tx_discard`）、`smartctl` 只跑 `-H` 不跑 `-a`（无 `reallocated` 重映射扇区）。前两处靠 `SH_SKIP_KEY_GLOBS` 在 SKIP 原因里写明"请用 full 补齐"，后两处表现为缺 key 的常规 SKIP。
- **Windows 侧不做基线 diff**：`Merge-Health.ps1` 只在输入目录已有 `diff.txt` 时原样复制（基线对比归 `baseline.sh`）。
- **带外只能补 BMC 侧**：SEL / 传感器 / PSU / 资产是带外强项；磁盘 SMART、内核 taint、PCI 链路这些只有带内能拿。
- **`3` 退出码保留**：当前任何路径都不返回它；现场看到 3 说明有未实现的扩展点被人接上了。
- **Live 环境下的已知局限**：Live 里很多硬件信息依赖 `SH_ROOT` 之外的运行时状态（如 `dmesg` 只剩当前内核环形缓冲），报告会照实记 SKIP 或写实际值，不做补偿推断。
