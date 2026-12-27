# 服务器健康巡检包（server-health）系统架构

> 本文档只描述当前版本（VERSION 0.1.0，见 `VERSION:1`）代码里的真实行为；所有参数、行号、数量均以包内代码为准。规则行数与判定 id 数以本版本实测为准，规则文件可能演进，涉及数量处一律注明「当前版本」。
>
> 相关文档：`README.md`（总览与两平台流程）、`usage-manual.md`（操作手册）、`cli-reference.md`（命令参考）、`win-usage.md`（Windows 侧用法）、`operation-manual.md`（批量装机协作用的命令版手册）、`runbook/`（判定处置手册）。

---

## 一、一句话定位与设计约束

**一句话定位**：一个离线只读的服务器健康巡检包——Linux 带内（bash 只读取数）+ Windows 带外（BMC 取数）两条采集轨，把"本该由人看的原始命令输出"收敛成"事实表 → 规则判定 → 五态结论"的健康报告（文本 / JSON / HTML 三份），并支持基线前后对比（`lib/baseline.sh`）。

> 值得多说一句：它不收集"健康维度"之外的任何东西，也不做修复动作——判定为 FAIL 后由人按 `docs/runbook/` 处置。

### 1.1 硬性设计约束（逐条有出处）

| 约束 | 出处 |
| --- | --- |
| 离线只读：不写目标系统盘、不改网络/驱动/BIOS/BMC/RAID、不联网、不装包 | `health.sh:26` |
| 零运行时依赖：纯 bash 4 + GNU awk + coreutils，不引 jq/python/yq | `health.sh:25`；`lib/live.sh` verify-pre |
| 严格只读：`set -uo pipefail`（刻意**不加 -e**，单条命令失败不得中断整轮） | `health.sh:29-30` |
| 退出码 4 档：0 无 FAIL（含 WARN）/ 1 存在 FAIL / 2 参数或运行错误 / 3 保留 | `health.sh:22,105,114-122` |
| 状态五态：PASS / WARN / FAIL / INFO / SKIP | `lib/rules.sh:7`、`lib/report.sh` 五态计数 |
| 命令超时默认 20s，逐盘 SMART 默认 30s，全量 lspci 默认 30s（详见第十章） | 各 `lib/collect-*.sh` 默认值 |
| raw 证据总量上限 200MB，超限按头尾各 200 行裁剪 | `lib/live.sh:58,60-61` |
| BMC 带内请求单次最多 40 个，失败重试 1 次即停 | `lib/collect-bmc.sh:101,123-135` |
| 中文产物（终端块、summary.txt、HTML、runbook 均中文） | 全包 |
| 凭据红线：敏感词默认 `password\|passwd\|token\|secret\|authorization\|private[ _-]?key\|psk`，raw 落盘前逐行过滤，报告字段级脱敏，绝不进包 | `lib/common.sh:154`、`lib/live.sh:46-47`、`lib/report.sh:244-251`（详见第十一章） |
| 普通 U 盘可随带（包体经 `pack.ps1` 裁剪、`tests/` 不进包，体积远小于常见 U 盘容量） | `pack.ps1:84-96` |
| 编码规则：脚本一律 UTF-8、LF 行尾、无 CRLF（有专门测试守护） | `tests/cases/test_encoding.sh` |
| 提交格式：`feat:` / `fix:` / `refactor:` / `docs:` / `test:` + 中文描述 | 仓库约定 |
| 全部工作限 `server-health-pkg/` 内（诊断、修复、测试均不得越界） | 任务约定 |

### 1.2 退出码分层（`health.sh:22` 文件头口径）

```
0 ── 无 FAIL（允许 WARN/INFO/SKIP，结论不阻塞验收）
1 ── 至少一个 FAIL（报告给"存在需处理项"）
2 ── 参数错误 / 运行错误（含：输出目录不可写、脱敏失败、基线身份冲突、非契约退出码归一化）
3 ── 保留，当前不使用
```

非契约退出码会被 `_entry_normalize_rc` 折成 2（`health.sh:114-122`）。菜单、快检、全量、基线、verify-pre 全部走同一个归一化出口。

---

## 二、分层架构

### 2.1 分层图（自下而上投递接口，代码路径即依赖方向）

```
┌───────────────────────────────────────────────────────────────────┐
│ 入口编排 health.sh（子命令分发 / 菜单 / 快检↔全量 / 基线接线 / 打包）  │  ← health.sh:476-573,1180-1294
├───────────────────────────────────────────────────────────────────┤
│ 门禁与产物层 lib/live.sh + lib/baseline.sh + pack.ps1              │
│   活体判定 / 输出目录裁决 / verify-pre / raw 裁剪 / 脱敏 / 打包 / 基线 │  ← live.sh 函数群
├───────────────────────────────────────────────────────────────────┤
│ 报告层 lib/report.sh + share/report.tpl                            │
│   findings 归一化 → summary.txt / health.json / report.html / 两档包 │  ← report.sh 函数群
├───────────────────────────────────────────────────────────────────┤
│ 判定层 lib/rules.sh + rules/*.rules                                │
│   facts TSV → findings TSV（16 个算子、{inst} 实例作用域、anchor）    │  ← rules.sh:487-770
├───────────────────────────────────────────────────────────────────┤
│ 事实层 lib/facts.sh                                                │
│   fact_add / fact_get / fact_count（5 列不变量、key/source 白名单）   │  ← facts.sh:34-168
├───────────────────────────────────────────────────────────────────┤
│ 采集层 lib/detect.sh + lib/collect-*.sh（6 个采集器）               │
│   env / platform / ras+pcie / storage / network / software / bmc   │  ← health.sh:234-244 调度
├───────────────────────────────────────────────────────────────────┤
│ 基座 lib/common.sh                                                 │
│   run_cmd 超时执行 / read_sys / sanitize_text / json_escape          │  ← common.sh:33-149
└───────────────────────────────────────────────────────────────────┘
    Windows 侧平行轨：Collect-Bmc.ps1（带外 BMC）→ Merge-Health.ps1（合并+对外报告）
    WinPE：Invoke-WinPE.cmd（只跑带外）
```

### 2.2 分层边界（每层"只做 · 不许做"）

| 层 | 只做 | 不许做 |
| --- | --- | --- |
| `lib/common.sh` | 提供 `run_cmd`（超时+`.rc` 落盘）、`read_sys`、`sanitize_text`、`json_escape` 等基元 | 不许直接产出 facts/findings；不许定义采集逻辑 |
| 采集层 | 只写 `raw/<file>` 原始输出 + 经 `facts.sh` 写事实；`collect_*` 恒返回 0，失败内化为事实/空事实 | 不许直接写 `findings.tsv`；不许判定（判定是规则层的事）；不许写 raw/ 以外的"结论文件"（`health.sh:187-203`） |
| 事实层 | 只维护 facts TSV 的 5 列不变量与 key/source 白名单 | 不许读系统、不许落 raw；不许解释事实含义 |
| 判定层 | 只读 facts/ 与 Profile，产出 findings.tsv，负责五态与证据列 | 不许读 raw 原文（判据只来自 facts 5 列）；不许重新采集 |
| 报告层 | 只做归一化 / 计数 / 渲染 / 打包，证据引用 raw 已有文件 | 不许重新判定任何规则结论；不许把"原始输出"当结论输出 |
| 门禁层 | verify-pre、输出目录裁决、raw 裁剪、脱敏、打包、基线读写 | 不许改 facts/findings 语义（仅裁剪/脱敏/校验）；不许降级写 /tmp |
| 入口编排 | 只接线：子命令 → 各层函数 → 退出码归一化 → 终端醒目块 | 不许直接抓取系统数据（`health.sh:28`：本文件只做编排，不直接抓取） |
| Windows 带外轨 | Collect-Bmc.ps1 只读 BMC 并产出 phase-oob；Merge-Health.ps1 只拼接/计数/渲染/打包（`windows\Merge-Health.ps1:1`） | 合并侧绝不重新判定任何规则结论（`windows\Merge-Health.ps1:16`） |

---

## 三、目录结构与模块职责

### 3.1 包结构（当前版本）

```
server-health-pkg/
├─ health.sh                  入口编排（1300 行；子命令 + 菜单 + 快检/全量 + 基线 + 打包）
├─ VERSION                    版本号（当前 0.1.0）
├─ pack.ps1                   打包脚本（双 zip + runbook 覆盖自检）
├─ lib/                       共享层：14 个 bash 模块（见 3.2 表）
├─ rules/                     规则文件 5 份（52 行，50 个唯一 id，见第十二章）
├─ profiles/                  Profile 6 份（generic 2 + 机型 4，见 3.3）
├─ share/report.tpl           HTML 模板（5 个占位符，见 4.5）
├─ windows/
│   ├─ Collect-Bmc.ps1        带外 BMC 采集（Redfish/IPMI、40 请求上限、重试 1 次）
│   ├─ Merge-Health.ps1       带内+带外合并与对外报告（8/11 列校验、身份校验）
│   └─ Invoke-WinPE.cmd       WinPE 引导（只跑带外，卸载 X: 后收集产物）
├─ docs/
│   ├─ README.md / usage-manual.md / cli-reference.md / win-usage.md
│   ├─ operation-manual.md / architecture.md（本文）
│   └─ runbook/               处置手册 51 篇（每 id 一篇；BMC-005 仅手册无规则行）
└─ tests/
    ├─ run-tests.sh           bash 侧测试入口（按 testcase_ 函数计数）
    ├─ run-win-tests.ps1      Windows 侧测试入口
    ├─ lib/assert.sh          断言基元（fails / assert_eq / assert_contains / assert_file_eq 等）
    ├─ cases/                 17 个用例文件、226 个 testcase（见第七章）
    ├─ fixtures/              夹具目录（10 个 scenario-*：barebone / h620 / hba-vermagic /
    │                         kylin-rpm / mlx5-fatal / net-four-down / oldkernel-no-15b3 /
    │                         secureboot-on / sfp-rx-low / whitelabel-sn；另有 oob-ipmi-h620 /
    │                         oob-redfish-h620 / oob-redfish-unauth / oob-unreachable、bmc-present、
    │                         pci-empty-bridge、storage-hba、sw-apt-failed、sw-rpm-clean、
    │                         detect-h620、detect-placeholder、net-four-down、baseline、
    │                         dmesg-fatal、merge-run、test_common 等非场景夹具）
    ├─ expectations/          15 份 .expected + contract-allowlist.txt（契约守卫放行表）
    └─ windows/               4 个 PowerShell 测试（test_collect_bmc / test_merge_health /
                             test_pack / test_winpe_bootstrap）
```

### 3.2 `lib/` 14 个模块职责表（输入 · 输出 · 副作用 · 失败行为）

| 模块 | 职责 | 输入 | 输出 | 副作用 | 失败行为 |
| --- | --- | --- | --- | --- | --- |
| `common.sh` | 基座基元 | 环境 | — | `SH_TMP` 临时目录（退出清理） | `run_cmd` 超时写 `.rc=124`，恒返回 0（`common.sh:46-109`） |
| `facts.sh` | 事实表 | fact 参数 | `facts.tsv`（5 列） | 无 | key/source 非法拒绝写入（`facts.sh:48-74`） |
| `detect.sh` | 机器身份 | 系统文件 | `env.tsv` | 无 | 单键失败不中断，`unknown` 兜底（`detect.sh:185-193`） |
| `profile.sh` | Profile 加载 | `profiles/*.profile` | Profile 键 | 无 | 缺 `[meta]` 段返回 1（`profile.sh:88-92`）；找不到回退 generic-linux 并 WARN（`health.sh:603-613`） |
| `collect-platform.sh` | CPU/内存/BIOS/内核 | 系统接口 | `raw/` + `platform.*` 事实 | 无 | 默认超时 20s（`collect-platform.sh:28`） |
| `collect-ras.sh` | 可靠性/PCIe | EDAC/MCE/dmesg/lspci | `raw/` + `ras.*`、`pci.*` 事实 | 无 | EDAC 默认超时 20s、PCIe 30s（`collect-ras.sh:54-55`） |
| `collect-storage.sh` | 磁盘/RAID/LVM/SMART | lsblk/df/mdadm/smartctl | `raw/` + `storage.*` 事实 | 无 | SMART 逐盘默认 30s（`collect-storage.sh:76`） |
| `collect-network.sh` | 网口/网卡/路由/DNS | ip/ethtool/dmidecode | `raw/` + `net.*`、`nic.*` 事实 | 无 | 默认 10s、全量 20s（`collect-network.sh:59-60`） |
| `collect-software.sh` | 系统服务/日志/包管理 | systemctl/journalctl/包查询 | `raw/` + `sw.*` 事实 | 无 | 默认 20s（`collect-software.sh:38`） |
| `collect-bmc.sh` | 带内 BMC（IPMI） | ipmitool | `raw/` + `bmc.*` 事实 | 无 | 40 请求上限、失败重试 1 次即停（`collect-bmc.sh:101,123-135`） |
| `rules.sh` | 规则引擎 | facts/ + rules/*.rules | `findings.tsv`（11 列） | 无 | 规则行列数错 → 跳过并告警（`rules.sh:831`）；参数错 → 返回 1/2 |
| `report.sh` | 报告/打包 | findings + raw | summary.txt / health.json / report.html / 两档包 | 无 | findings 不可用 → 拒出包（`report.sh:1457-1461`） |
| `live.sh` | 门禁/裁剪/脱敏 | 目标环境 | 裁决 + 裁剪 + 脱敏后 raw | 在输出目录建/改文件 | 不可写 → 拒绝执行退 2（`live.sh:436-490`）；脱敏失败 → 退 2 |
| `baseline.sh` | 基线 | 基线 JSON | 对比结论 text | 写基线 JSON | 身份非法/目录不可写 → 返回 1（`baseline.sh:25-48`） |

> 调用依赖：`common` ← `facts` ← `detect/profile` ← 各 `collect-*` ← `rules` ← `report` ← `live/baseline`（`health.sh:36-62` 依次 source）。

### 3.3 `profiles/`（6 份）

- 通用模板：`generic-linux.profile`、`generic-kylin-v10.profile`（默认回退是 generic-linux）
- 机型实例：`h620-g50-ubuntu2404.profile`、`r3215-barebone.profile`、`r6240h0-ubuntu2404-gpu.profile`、`r6240h0-whitelabel-barebone.profile`

Profile 三段结构（详见 `lib/profile.sh` 与第八章）：`[meta]`（name/schema/verified）、`[target]`（model/vendor/os/…/kernel_lock=base|exact|off）、`[expected_pci]`（pci.N = id\|count\|driver\|role）、`[expected_absent]`、`[modules]`（ps3stor.vermagic 等）、`[thresholds]`（温度/磁盘水位）、`[ignore]`。解析规则：`#` 注释、`[section]`、`key = value`、`|` 分隔列表（`profile.sh:22`）。

### 3.4 打包与自检（`pack.ps1`）

- 产出 `dist/server-health-pkg.zip`（使用版）与 `dist/server-health-pkg-v<版本>.zip`（留档版），内容一致（`pack.ps1:11-13`）。
- 显式清单：`health.sh`、`VERSION`、`pack.ps1` + `lib/ profiles/ rules/ share/ windows/ docs/`（`pack.ps1:84-85`）；排除 `tests/ dist/ server-health-out/ server-health-baseline/ pack/ .git *.json *.log *.tmp *.zip *.tar.gz`（`pack.ps1:88-96`）。
- 自检：runs 规则引用的每个判定 id 必须存在 `docs/runbook/<id>.md`（`pack.ps1:236-258`）；条目分隔符 `\`→`/` 规范化（`pack.ps1:158-175`）。

---

## 四、核心契约（跨脚本不变式）

> 三份 TSV（facts / findings / 规则行）与 health.json 的列序是**跨任务契约**：任何一侧改动都必须同步本文件与测试期望（见第十二章 12.4"改共享契约的注意"）。

### 4.1 facts.tsv —— 5 列（`lib/facts.sh`）

| 列 | 含义 | 说明 |
| --- | --- | --- |
| 1 | key | 形如 `domain.item`；**只允许 `[A-Za-z0-9._:-]`**（含大写与冒号，`facts.sh:48`） |
| 2 | value | 值；制表符/换行/回车被压成空格（`facts.sh:62-69`） |
| 3 | source | 采集来源；**白名单 `in-band\|oob-ipmi\|redfish\|os\|vendor-cli\|manual`**（`facts.sh:34`） |
| 4 | evidence | 形如 `raw/<file>:<行号>`（区间用 `行号起-行号止`），**不许为空**（`facts.sh:150-153`） |
| 5 | excerpt | 摘要文本（截断化展示用） |

- key 不合法 → 拒绝写入（`facts.sh:48-52`）；source 不在白名单 → 拒绝写入（`facts.sh:34` 附近）。
- source 优先级：`fact_add` 显式第 6 参 > `SH_FACT_SOURCE` > 默认 `in-band`（`facts.sh:135,17`）。
- **域（key 第 1 段）没有显式列表白名单**，只有字符集校验 `[A-Za-z0-9_-]`（`facts.sh:53-60`）——产出什么域由采集器决定；"域白名单 9 个"是旧文档的过时表述。

### 4.2 findings.tsv —— 11 列（`lib/rules.sh:7`）

```
id | status | severity | title | actual | expected | evidence | impact | hint | runbook | source
1    2         3         4        5        6          7          8        9       10         11
```

- evidence（第 7 列）：FAIL/WARN 不许为空（`rules.sh:575-576`）；形状 `raw/<file>:<行>`（`rules.sh:450-477` 证据兜底）。
- runbook（第 10 列）：规则行第 9 列原样透传，规则文件里没写就为空（`rules.sh:835`，输出在 `report.sh:1217`；没有"按 runbook 目录补全"逻辑）。
- 排序：FAIL→WARN→PASS→INFO→SKIP，P0..P3，id（`report.sh:303-337`）。
- 归一化：列数不足/状态非法 → 丢弃行并在 stderr 说明（`report.sh:259-267`）——两边平台同口径（`Merge-Health.ps1` 同样丢弃）。

### 4.3 规则行 —— 10 列 `|` 分隔（`lib/rules.sh:15`）

```
id|status|severity|key|op|value|title|hint|runbook|impact
```

- 规则文件加载顺序：`rules/*.rules` 按文件名排序（`rules.sh:161`，10- 前缀 → 60- 前缀）。
- 每行读入后追加第 11 列「文件:行号」用于定位（`rules.sh:189-211`）；列数不是 10 → 整行跳过并告警（`rules.sh:831`）。
- **16 个算子**（`rules.sh` 判定分发与 pred 实现）：
  - 通用 7 个：`eq` `ne` `lt` `gt` `contains` `regex` `in`（`rules.sh:377-378` 等）
  - 特殊 9 个：`missing`（规则声明的 key 不存在 → 命中，`rules.sh:734-739`）、`count_lt`/`count_gt`（数**匹配 fact 行数**，0 行 → SKIP，`rules.sh:741-749`）、`gt_profile`（阈值取 Profile，`rules.sh:753`）、`profile_eq`（机型/内核等单值期望，`rules.sh:728,628-660`）、`profile_pci`（`[expected_pci]` 逐项比对数量+驱动，`rules.sh:726,584-625`）、`profile_absent`（`[expected_absent]` 命中记 INFO 绝不 FAIL，`rules.sh:727,688-717`）、`vermagic_match`（驱动 vermagic 与运行内核一致，`rules.sh:729`）、`delta_gt`（**返回 2，规则层不判定**，基线对比在 `lib/baseline.sh`，`rules.sh:730`）。
- **`{inst}` 实例作用域**：同一 id 的多个规则行构成一组，组内带 `{inst}` 的行用同一实例集合展开（`rules.sh:22-24,869-974`）；实例数不足 → 该组 SKIP 而非 FAIL（`rules.sh:959-966`）。
- **`anchor:`**：仅用于 `op=missing`，value 为 `-` 或 `anchor:<模式>`，前者整组一个实例、后者按点名实例展开（`rules.sh:29-33,342-348,879-883`）。
- **`*` 通配**：key/value 中的 `*` 经 glob 编译为正则匹配（`rules.sh:294-308`）。
- actual 最长 200 字节，按字节截断并回退 UTF-8 边界（`rules.sh:56,397-415`）。

### 4.4 health.json —— 顶层 8 键（`lib/report.sh:685-785`）

```
schema_version  （当前 "1.0"，report.sh:686）
tool            {name, version}（report.sh:687；version 与 VERSION 文件同源）
run             machine_id / id_quality / hostname / phase / mode / started_at / duration_s /
                collectors[]（name/status/reason，report.sh:689-717）
env             model/serial/bios/bmc/os/kernel/arch/secure_boot/tainted[]（report.sh:719-734）
summary         五态计数 PASS/WARN/FAIL/INFO/SKIP（report.sh:736-738；无 total 键）
findings[]      8 字段：id/status/severity/title/actual/expected/evidence/source
                （report.sh:753-762；不含 impact/hint/runbook —— 这三列本就是文本渲染侧用）
assets          pci/netdev/disks/cpus/dimms（report.sh:770-776）
metrics         temps/fans/counters/smart/dmesg（report.sh:778-784）
```

- **evidence 在 JSON 里是对象数组 `{file, lines}`**（不只是字符串；`report.sh:634-662` 把 `raw/a.txt:3-5` 拆成 file+lines）。
- `metrics` 数值型字段不是数字时序列化为字符串（`report.sh`，有对应测试 testcase_json_metric_non_numeric_becomes_string）。

### 4.5 输出目录布局（`health.sh:106-107` usage 原文）

```
<out>/                                  # 默认 ./server-health-out（health.sh:70），绝不默认 /tmp
└─ server-health-<机器>-<时间>/
   ├─ phase-pre/   （或 phase-post，phase 视运行顺序，post 优先 health.sh:151-160）
   │   ├─ summary.txt       固定"一、总判定 / 二、必看 / 三、跳过与数据质量"三段（report.sh:927-1059）
   │   ├─ health.json       顶层 8 键（见 4.4）
   │   ├─ report.html       内联式单文件（标题/元信息/五态 KPI/判定表/页脚，share/report.tpl）
   │   ├─ NEXT-STEPS.txt    下一步行动提示（health.sh:253-333 write_next_steps）
   │   ├─ facts/            <域>.tsv（env/platform/ras/storage/net/sw/bmc/pci/nic…）
   │   ├─ findings.tsv      11 列（4.2）
   │   └─ raw/              原始取证（裁剪+脱敏后）
   ├─ diff.txt              仅当带 --baseline-compare 时产出（health.sh:101,396-400）
   ├─ manifest.sha256       清单（sha256sum/shasum/md5sum 降级，report.sh:1304-1313）
   ├─ server-health-<机器>-<时间>.tar.gz          内部全量包
   └─ server-health-summary-<机器>-<时间>.zip     对外精简包（summary+health.json+report.html+NEXT-STEPS+evidence/）
```

同一个 run 目录名被复用时会追加 `-1`/`-2` 序号（`health.sh:661-666`）。`fast` 之后的 `full` 复用上一轮 fast 的 run 目录（`_entry_reuse_run`，`health.sh:764-782`）。

### 4.6 HTML 模板占位符（`share/report.tpl`）

5 个占位符，**每个必须独占一行**（模板即契约，测试 `share/report.tpl` 有守护）：

```
{{TITLE}}   {{META}}   {{KPI}}   {{FINDINGS}}   {{FOOTER}}
```

---

## 五、关键流程时序

### 5.1 Linux 带内编排（`health.sh:14-20` 文件头注释原文）

```
live_resolve_out（不可写即中止，绝不退 /tmp）→ live_detect →（WinPE 只跑带外）
→ Profile 加载（失败退 generic-linux 并 WARN）→ live_verify_pre 门禁
→ detect_env（先拿机器身份，run 目录名要用）→ run_round（各域采集，fast/full 分级）
→ rules_run → live_trim_raw → live_sanitize_dir（失败即拒出包并返回 2）
→ report_summary/report_json/report_html → 拼接 summary-raw-trim.txt
→ 基线（可选）→ write_next_steps → report_pack → report_manifest → 终端醒目块
```

### 5.2 快检 → 全量（run 目录复用 `_entry_reuse_run`）

- **采集调度顺序固定**（`health.sh:234-244`）：`platform → ras → [pcie，仅 full] → storage → network → software → bmc`。注意 platform 在最前（旧文档写成 storage 开头，与当前代码不符）。
- 快检（`mode=fast`）设置 `SH_SKIP_KEY_GLOBS='pci.* net.*.module.*'`，即跳过 PCIe 逐设备与网卡光模块温度；`full` 清空跳过项（`health.sh:227-231`）并追加逐盘 SMART、全设备 `lspci -vv`。
- `full` 时若上一轮是 `fast` 且 phase、machine_id 相同，则**复用**上一轮 run 目录（`_entry_reuse_run`，`health.sh:764-782`），只补采集被跳过的项，避免生成两份报告。
- 采集器失败不中断整轮：`_entry_collect` 逐个挂起运行，collectors.tsv 记 name/status/reason（`health.sh:187-203`）。

### 5.3 基线 pre / post（`lib/baseline.sh`）

- 基线目录优先级：`BASELINE_DIR` > `<out>/_baseline` > `<pkg>/../server-health-baseline` > `./server-health-baseline`（`baseline.sh:6-7,174-183`）；全部不可写 → 返回 1，**不降级 /tmp**（`baseline.sh:15,25-38`）。
- `--phase pre` 默认 `--baseline-save`（本次健康快照入基线）；`--phase post` 默认 `--baseline-compare`（与上次对比，产物 `<run>/diff.txt`）（`health.sh:716-729`；菜单第 4 项即 `cmd_snapshot --phase post --baseline-compare`，`health.sh:1192-1250`）。
- 对比口径：按 id 对齐，状态优劣序 FAIL>WARN>PASS>INFO>SKIP，只统计"退化 + 新增 FAIL/WARN + 温度上升"，得出"无回归 / 有变化"结论（`baseline.sh:267-315`）；退出码 0/1（`baseline.sh:275`）。
- 基线文件存 `<基线目录>/<machine_id>/<时间戳>.json`（`baseline.sh:199-242`）。

### 5.4 Windows 带外 → 合并 → 对外报告（`windows\` 三个脚本）

```
目标机（无 OS / WinPE / Windows）                 控制端（日常办公机）
┌──────────────────────────┐            ┌─────────────────────────────────────────┐
│ Collect-Bmc.ps1          │            │ Merge-Health.ps1                         │
│  -BmcUrl https://<BMC-IP>│  → out/    │  -RunDir <Linux 运行目录> -OobDir out     │
│  -Out .\out              │ phase-oob/ │  → summary.txt / health.json / report.html│
│  （协议默认 Redfish，     │ findings.tsv│  + server-health-<id>-<ts>.tar.gz(内部)  │
│    -Protocol Ipmi 可切）  │            │  + server-health-summary-<id>-<ts>.zip(对外)│
└──────────────────────────┘            └─────────────────────────────────────────┘
       （带外判定 id：BMC-001..006 + 带外产出的 RAS-002 温度等，见第十二章）
```

- `Collect-Bmc.ps1`：`-Address`（别名 Host/BmcHost/BmcUrl）、`-Protocol`（默认 Redfish）、`-User`、`-Password`（SecureString）、`-Out`、`-MaxRequests`（默认 40，>40 钳到 40，<1 报错退 2）、`-TimeoutSec`（默认 5）（`windows\Collect-Bmc.ps1:44-67`）。
- 退出码 0/1/2；Redfish 401/403/404 不重试，其余失败重试 1 次（`windows\Collect-Bmc.ps1` 采集循环）；产物 `phase-oob/findings.tsv`（11 列）+ `facts/bmc.tsv` + `env.tsv`。
- `Merge-Health.ps1`：判定唯一来源是 findings.tsv，优先级 `<run>/phase-post > <run>/phase-pre > <run>`（`windows\Merge-Health.ps1:17-18`）；`-Out` 默认沿用 `-RunDir`，只给 `-OobDir` 时取 phase-oob 上一级（`windows\Merge-Health.ps1:22`）；`-Mode both|internal|external` 控制两档包/单档（`windows\Merge-Health.ps1:23`）。
- **身份校验**：Linux 运行目录与带外两侧身份完全不重叠才判为"两台机器"，默认拒合并退 2；`-AllowMachineMismatch` 显式放行并在 summary 顶部标注（`windows\Merge-Health.ps1:44,74-75,647-686`）。
- `Invoke-WinPE.cmd`：Live 判定（X: 盘 + winpe.jpg/winpe.ini，`windows\Invoke-WinPE.cmd:32-37`）→ 只跑带外（`-Protocol Ipmi`，`windows\Invoke-WinPE.cmd:128`）→ 卸载 X: 后收集（`windows\Invoke-WinPE.cmd` 尾部）。

### 5.5 CLI 与菜单（`health.sh`）

- 子命令：`snapshot`（默认快检）/ `full` / `menu` / `baseline <list|dir|save|compare>` / `verify-pre [--snapshot-dir DIR]` / `version` / `help`（`health.sh:85-91`）。
- 通用选项：`--out` `--fast|--full` `--profile` `--phase <pre|post>` `--machine-id` `--baseline-dir` `--baseline-save` `--baseline-compare` `--no-color` `--yes`（`health.sh:94-103`）。
- 交互菜单 9 项（`health.sh:1180-1250`）：1 一键巡检（fast→full）2 快检 3 全量 4 修复后验收 5 查看上次 6 BMC 采集指令 7 按故障域深采（本版本只给提示）8 基线 list 9 重新生成报告 0 退出；stdin 非终端自动退化为快检（`health.sh:1180-1184`）。

---

## 六、防假绿机制（当前版本 18 条，逐条有代码落点）

> 「假绿」= 该查的没查到却输出 PASS / 没跑完却给出全绿结论。以下 18 条按代码实际行为核对过；若你在未来版本新增机制，请在本清单补一条并加测试。

1. **采集器不写事实 / 规则键缺失 → 该 id 记 SKIP 而非 PASS**。`missing` 算子明说"这个 key 不存在本身就是问题"；组内实例命中 0 且 skip>0 → SKIP（`rules.sh:21-28,734-739,959-966`）。
2. **快检跳过的项绝不假装检查过**。fast 设 `SH_SKIP_KEY_GLOBS='pci.* net.*.module.*'` 后，命中项 actual 前置「快检不含该项，请用 full 补齐」（`health.sh:227-231`；`rules.sh:557-565,574`）。
3. **全部 SKIP → 报告不输出"全部通过"结论**，只给"本次没有可判定结论"（`report.sh:902,919` `_report_verdict_note`/`_report_skip_note`；测试 `testcase_all_skipped_says_no_conclusion`）。
4. **findings.tsv 缺失或 0 行 → 拒出包**。`_report_findings_usable` 判不可用 → `report_pack` 返回 1 不出包（`report.sh:180-186,1457-1461`）。
5. **报告前 findings 行级校验**：列数不是 11 / 状态非法 → 丢弃该行并在 stderr 明说（`report.sh:259-267`）；合并侧同口径（`windows\Merge-Health.ps1`）。
6. **FAIL/WARN 必须带真实 evidence**（`rules.sh:575-576` emit 护栏）；拿不到可用证据时降级写 `raw/rules-<id>.txt` 说明原因，绝不空口断言（`rules.sh:450-477` audit_ev）。
7. **`delta_gt` 规则层不判定**：直接返回 2（规则层缺少前后基线语境），把"变化"交给 `lib/baseline.sh` 对比（`rules.sh:730`）。
8. **实例展开不足 → 整组 SKIP**：`{inst}` 实例集合命中为空 → SKIP 而非 FAIL（`rules.sh:869-926,959-966`；测试 `testcase_inst_missing_key_is_skip_not_pass`）。
9. **带外 SEL 分页不完整 → 不写 `bmc.sel.critical.count`**，BMC-004 记 SKIP（`windows\Collect-Bmc.ps1:552-557,1062-1063`）。
10. **只有 1 个电源 → 不写 `bmc.psu.redundancy`**，不判"冗余缺失"（`collect-bmc.sh:244-250,300`）。
11. **两端机器身份不一致 → 默认拒合并退 2**，`-AllowMachineMismatch` 才放行（`windows\Merge-Health.ps1:44,647-686`）。
12. **`run_cmd` 恒返回 0**：外部命令真实退出码进 `<outfile>.rc`（超时 124），采集器永不因命令失败中断整轮，但也不会把失败当成功（`common.sh:46-109`）。
13. **实写探针**：输出目录不可写 → 拒绝执行（`live.sh:436-490` `live_resolve_out`；`health.sh:588-593`）；基线目录不可写 → 不降级 /tmp、全部不可写返回 1（`baseline.sh:25-38,173-183`）；raw 目录不可写 → verify-pre 失败退 1（`live.sh:804-813`）。
14. **脱敏失败 → 拒出包退 2**：`live_sanitize_dir` 任一步失败（含写回校验），编排直接报错不产出（`health.sh:705-712`；`live.sh:200-231`）。
15. **规则引擎参数错误 → 返回 1/2**，不产出空结论（`rules.sh` 参数校验区）。
16. **测试框架级兜底**：子 shell 崩溃 / 无 `testcase_` 函数 / 用例缺 `#CASE` 标记 → 框架自己记 FAIL，绝不假绿（`run-tests.sh:22,99-107,127-133,142-143`）。
17. **WinPE 只跑带外**：facts 里 `env.machine_id=winpe-<时间>`、`id_quality=placeholder`，findings 直接置空，不编造带内事实（`health.sh:445-467`）。
18. **快照完整性（verify-pre --snapshot-dir）**：入参带 `--snapshot-dir` 时只查已生成快照，缺文件/损坏直接失败——"查看上次报告"不会读到半成品（`health.sh` verify-pre 子命令分支）。

---

## 七、可测试性设计

### 7.1 测试规模（当前版本实测）

- **226 个 testcase**（`tests/cases/*.sh` 中 `testcase_*()` 函数总数，含 15 个场景用例），分布在 **17 个用例文件**：`test_common / test_facts / test_detect / test_profile / test_collect_platform / test_collect_ras / test_collect_storage / test_collect_network / test_collect_software（含 bmc 采集器用例） / test_rules / test_report / test_health_entry / test_live / test_baseline / test_scenarios / test_framework / test_encoding`。
- **15 个端到端场景**（`tests/cases/test_scenarios.sh` 的 `testcase_scn01..scn15`，期望在 `tests/expectations/scnNN-*.expected`），另加 1 个契约守卫用例 `contract_rule_keys_covered_by_facts`。
- **10 个 scenario 夹具目录**（`tests/fixtures/scenario-*`）+ oob-*、merge-run、bmc-present 等非 scenario 夹具。
- **Windows 侧 4 个测试**（`tests/windows/test_collect_bmc.ps1 / test_merge_health.ps1 / test_pack.ps1 / test_winpe_bootstrap.ps1`），入口 `tests/run-win-tests.ps1`。

### 7.2 run-tests.sh 计数口径与框架级兜底

- **计数以 `testcase_` 函数为单位**（`run-tests.sh:19-22`）：函数返回 0 记 PASS，非 0 记 FAIL，输出末行 `PASS n / FAIL m`（`run-tests.sh:172`）。
- **框架级兜底，绝不假绿**：子 shell 崩溃 / 用例文件里没有 `testcase_` 函数 / 运行中缺 `#CASE` 标记 → 框架自己记 FAIL 并说明原因（`run-tests.sh:142-157`）。
- `SH_TEST_CASES_DIR` 可覆盖用例目录（`run-tests.sh:165`）；断言基元在 `tests/lib/assert.sh`（`fails / assert_eq / assert_contains / assert_file_eq / assert_json_field 等`）。

### 7.3 夹具机制（CASE_DIR 夹具树 + SH_ROOT 假根 + PATH 假命令）

- **CASE_DIR 夹具树**：run-tests.sh 为每个用例设置 `CASE_DIR=tests/fixtures/<用例名>`、`FIXTURES=tests/fixtures` 绝对路径，没有夹具目录时退到 `$SH_TMP/work/<用例名>`，避免在仓库造空目录（`run-tests.sh:14,16,28,62-67`）。
- **SH_ROOT 假根**：`SH_ROOT` 是系统文件读取前缀（与 `common.sh` 的 `read_sys` 同口径，`live.sh:35-36`）；用例把 `SH_ROOT=<夹具树根>` 注入环境（如 `test_scenarios.sh:111`、`test_health_entry.sh:74`，`test_live.sh:113`），让 `etc/os-release`、`proc/cpuinfo`、`sys/class/...` 全部读自夹具树，测试即对夹具做白盒断言。
- **PATH 假命令**：夹具树的 `bin/` 在 PATH 前置，注入假 `ipmitool / smartctl / systemctl / lspci / ip / journalctl` 等，采集器在无真实硬件的测试机上"假装"读到固定输出；假命令返回码/输出由用例按场景编排，验证采集器的失败内化路径。
- 每个用例独立 `SH_TMP` 工作区。

### 7.4 契约守卫与 allowlist

- `tests/expectations/contract-allowlist.txt`：放行"由 Windows 带外侧产出、Linux rules 侧未知"的 key（当前 3 条：`pci.{inst}.presence_detected`、`pci.{inst}.downstream_empty` 来自 `lib/collect-ras.sh`，`bmc.asset.problem` 来自 `windows/Collect-Bmc.ps1`）。
- 守卫用例 `contract_rule_keys_covered_by_facts`：规则文件引用的每个 key 必须能被事实层产出路径覆盖，否则测试 FAIL。
- 其余守护：HTML 占位符独占一行（`test_report.sh`）、编码 CRLF（`test_encoding.sh`）、每个规则 id 都有 runbook（`test_rules.sh`）等。

---

## 八、扩展指南

### 8.1 新增一个判定（规则行 + runbook）

1. 在 `rules/` 对应前缀文件加一行 `id|status|severity|key|op|value|title|hint|runbook|impact`（10 列；`rules.sh:15`）。
2. 判定 id 前缀约定：SYS/APP→10-platform、RAS/PCI→30-ras-pcie、STO→40-storage、NET→50-network、SW/BMC→60-software（见第十二章）。
3. 新建 `docs/runbook/<id>.md`（**必须**：`pack.ps1:236-258` 打包自检会校验；`test_rules.sh` 的 `testcase_every_rule_id_has_runbook` 也守护）。
4. 到 `tests/cases/` 补一个 `testcase_*`（至少一个 FAIL 路径 + 一个不触发的 PASS/SKIP 路径）。
5. 若规则引用了 facts 层还没产出的 key——先按 8.2 加采集，再更新 `tests/expectations/contract-allowlist.txt`（本章 7.4）。
6. 要在 pre/post 间看"变化"而不是绝对值？规则层没有 delta 判定（`rules.sh:730` 返回 2），请交给 `lib/baseline.sh` 的对比逻辑。

### 8.2 新增一个采集器（`collect_<domain>` 契约）

- 函数签名：`collect_<domain>` 恒返回 0（`health.sh:187-203` 逐个挂起执行的约定）；真正的失败内化为"少写事实 / 写可用性事实"，绝不抛错中断整轮。
- 只允许两处副作用（`health.sh:28`）：写 `raw/<file>` 原始输出（先过 `run_cmd` 或 `sanitize_text`），经 `facts.sh` 写 `facts/<domain>.tsv`（5 列）。
- 新域不设列表白名单（`facts.sh:53-60` 只校验字符集 `[A-Za-z0-9_-]`），但请遵守命名段：第二段起语义化（如 `storage.hba.<inst>.driver`）。
- 在 `health.sh:36-62` 的 source 链表里追加 `lib/collect-<domain>.sh`，并在 `run_round` 调度（`health.sh:234-244`）加调度行。
- 给每个外部命令设置独立超时变量（默认 20s，SMART/lspci 类 30s，见第十章），并配测试：命令缺失时产出"可用性事实"而不是崩溃。

### 8.3 新增一个 Profile

- 复制 `generic-linux.profile` 起手，按 `[target]`（model/vendor/os/os_version/kernel/kernel_lock/pkgmgr/secure_boot）、`[expected_pci]`（`pci.N = <id>|<count>|<driver>|<role>`）、`[expected_absent]`、`[modules]`（vermagic）、`[thresholds]`、`[ignore]` 填机型预期。
- `[meta] verified`：`yes` = 该机型已人工核实过预期（Profile 不匹配 → FAIL）；`no`/缺省 = 期望不可信，最坏只给 WARN（`profile.sh:165-173`；`rules.sh:620,658` 附近）。
- `[target] kernel_lock`：`base|exact|off`（默认 base）——base 只比内核 X.Y.Z 主版本、补丁差归 WARN；exact 严格一致；off 该项 SKIP（`profile.sh:179-189`；规则层对应行为 `rules.sh:633,644-652`）。
- 找不到 Profile 时回退 `generic-linux` 并 WARN（`health.sh:603-613`）。

### 8.4 改共享契约的注意（跨任务契约，非 `build\Sync-Shared.ps1`）

> 仓库规则里的 `build\Sync-Shared.ps1` 与本包无关（那是共享 GUI 层的同步工具）；这里说的是**本包内部跨脚本的不变式**。改动任一项必须同步全部消费方与测试期望：

- **facts 5 列列序**（key/value/source/evidence/excerpt）：`facts.sh:163-168`、`Merge-Health.ps1`、`test_facts.sh`。
- **findings 11 列列序**：`rules.sh:7` 产出、`report.sh:259-267` 归一化、`Merge-Health.ps1` 解析、15 份 expectations。
- **health.json 顶层 8 键 + findings 8 字段 + evidence {file,lines} 对象数组**：`report.sh:685-785,634-662`、`Merge-Health.ps1`、`test_report.sh` 的 JSON schema 用例。
- **HTML 模板 5 个占位符（每占位符独占一行）**：`share/report.tpl`、`report.sh` 渲染、`test_report.sh`。
- **fact source 白名单 6 项**：`facts.sh:34`；新增来源要在这里加白名单，否则事实被拒。
- **规则行 10 列与算子名**：新增算子在 `rules.sh` 判定分发处与文档第十二章同步。

---

## 九、已知边界与不在范围内

### 9.1 不在范围内（设计明确不做的）

- **不做修复**：判定 FAIL 后由人按 `docs/runbook/` 处置，巡检包无写目标机/改配置能力（`health.sh:26` 只读）。
- **不做安全扫描/基线加固**：只做健康体检；凭据/证书/木马检测不在列。
- **不做性能基准**：不做 bandwidth/IOPS 压测，只做"是否有故障迹象"。
- **不做长期监控**：巡检是点状快照；"趋势"只能靠多次基线 diff 外推。
- **不做 Windows 带内 OS 体检**：Windows 侧只做带外（BMC）与 WinPE；Windows 系统级状态不在范围内。
- **不做跨机型基线对比**：基线按 machine_id 归档，不同机型基线不互相比较（`baseline.sh:40-48` 身份白名单）。
- **不做内核/固件刷写与在线更新规则**：零依赖、离线交付决定"规则更新 = 换包"。
- **非 x86_64 架构不保证**：PCIe/SMART/EDAC 判据面向服务器 x86_64。

### 9.2 已知边界（当前版本如实说明）

- **命令缺失即降级**：`have` 探测缺失 → 该域采集器写出"不可用"事实并让相应 id SKIP（如 ipmitool 缺失 → `bmc.available=no`）；快检本就跳过 PCIe/光模块温（`health.sh:227-231`）。
- **超时是硬截止**：`run_cmd` 超时写 124 并按命令的 ".rc" 处理，不会无限制等待；但单域采集时间 = 该域命令数 × 超时，慢端到端耗时是"任务条数 × 超时"量级（见第十章耗时档位）。
- **BMC 带内走 IPMI**（`ipmitool`），要求服务器带内可达 BMC（ipmi_si/ipmi_devintf）；没有带内 IPMI 时请走 Windows 侧 `Collect-Bmc.ps1` 带外（Redfish 默认）。
- **脱敏是行/列/字段级**，不是语义级：同一行里混着"非敏感值 + 敏感串"时整行被丢弃（`common.sh:162-164` 行级过滤）或整格替换（TSV 按列），宁可少证据不多泄；`.json` 文件整类跳过脱敏（`live.sh:187-193`），因此 **json 原文不允许进 raw/**（`pack.ps1:88-96` 打包也排除 `*.json`）。
- **e2e 场景夹具**：`tests/fixtures/scenario-*` 是"足够真实"的最小复现树，不是真实服务器翻录条数；数字以代码与测试为准。
- **WinPE 带外身份是占位**：`env.machine_id=winpe-<时间>`、`id_quality=placeholder`（`health.sh:445-467`），合并时靠 `-AllowMachineMismatch` 或换取正式身份后再合并。

---

## 十、运行环境与资源预算

### 10.1 目标平台与依赖命令（`live_verify_pre` 门禁，`lib/live.sh`）

- 目标平台：Ubuntu 22.04 / 24.04、麒麟 Kylin V10 SP3（x86_64）；shell 要求 **bash ≥ 4**（`live.sh:733-737`）。
- 基座：awk 必须存在（GNU awk 最佳，非 gawk WARN；`live.sh:739-748`）、cat date mkdir rm mv cp find du wc tr sort head tail grep sed od mktemp dirname basename df 必需（`live.sh:751`）。
- 域采集可选命令（由 `_have`/`run_cmd` 按序探测，缺失即该域降级，不阻塞）：ipmitool（bmc）、smartctl（storage SMART）、lspci（ras/pcie）、journalctl/systemctl（software）等。
- 运行期输出目录可写（`live.sh:762-776`）且剩余空间 ≥ 200MB（`live.sh:778-787`）；Profile 可加载（`live.sh:789-802`）；raw 目录可写（`live.sh:804-813`）。任一项硬失败 → verify-pre 返回 1，编排退 2 前拦截。

### 10.2 超时预算（默认值，全部可被同名环境变量覆盖）

| 采集点 | 默认超时 | 出处 |
| --- | --- | --- |
| detect_env | 10s | `detect.sh:24` |
| platform | 20s | `collect-platform.sh:28` |
| ras（EDAC/MCE/dmesg） | 20s | `collect-ras.sh:54` |
| pcie（full 才跑，lspci -vv） | 30s | `collect-ras.sh:55` |
| storage（lsblk/df/mdadm） | 20s | `collect-storage.sh:74` |
| 逐盘 SMART | 30s | `collect-storage.sh:76` |
| network | 10s | `collect-network.sh:59` |
| network full | 20s | `collect-network.sh:60` |
| software（systemctl/journalctl） | 20s | `collect-software.sh:38` |
| bmc（带内 IPMI） | 20s | `collect-bmc.sh:34` |
| raw 体积测量 du：单文件 / 单目录 | 10s / 30s | `live.sh:834,854` |
| BMC 带外单次 HTTP（Windows） | 5s | `windows\Collect-Bmc.ps1:67` |

`run_cmd` 超时行为：GNU `timeout` → `setsid` → `set -m` 三级降级（`common.sh:53-58`），超时退出码统一 124 进 `.rc`。

### 10.3 raw 总量上限与裁剪（`live_trim_raw`，`lib/live.sh`）

- 上限 `SH_RAW_LIMIT_MB` 默认 **200MB**（`live.sh:58`）；磁盘剩余门禁 `SH_PRE_MIN_FREE_MB` 默认 200MB（`live.sh:59`）。
- 超限裁剪策略：**关键文件不裁**（findings 第 7 列与 facts 第 4 列 evidence 指向的文件，`live.sh` `_live_critical_raws`），其余按**头部 200 行 + 尾部 200 行**保留（`SH_TRIM_HEAD_LINES/SH_TRIM_TAIL_LINES` 默认 200，`live.sh:60-61`），中间用一行剪裁标记；若裁剪后仍超限则循环再裁。
- 裁剪记录进 `RAW-TRIM-NOTICE.txt` + `summary-raw-trim.txt`，summary.txt 会附注"raw 被裁剪过"（`live.sh` trim 区；`report.sh` `_report_summary_body` 合并该 NOTICE）。
- 裁剪量不是"越切越小"：`before <= head+tail+1` 时不裁（`live.sh:952`）。

### 10.4 预期耗时档位（量级描述，不承诺秒数）

- **快检**：菜单文案「T0，目标 ≤90 秒」（`health.sh:1194`，面向普通业务机）；实际为少任务 × 20s 档以下单域超时之和。
- **全量**：显著更慢——按被加测项数量级：逐盘 SMART（每盘 30s 超时档）＋全设备 `lspci -vv`（30s 档）＋module 温度读取。**具体秒数取决于盘数与硬件规模，本文不编数字**；观察点在 summary.txt 的 `duration_s`。
- **BMC 带外**：单请求默认 5s 超时（`windows\Collect-Bmc.ps1:67`），请求数受 40 上限约束（见 10.5），最坏档 = 40 × 5s 量级；失败路径重试 1 次（401/403/404 不重试）。

### 10.5 BMC 请求预算（40 次上限，两平台同口径）

- 带内：`_bmc_request` 有**硬上限 `SH_BMC_MAX_REQUESTS` 默认 40**（`collect-bmc.sh:101`），达上限即停并保留已采事实；`_bmc_fetch` 失败重试 **1 次**即停（`collect-bmc.sh:123-135`）。
- 带外：`-MaxRequests` 默认 40，传 >40 会被钳到 40，<1 报错退 2（`windows\Collect-Bmc.ps1:1398-1404`）；每条请求失败重试 1 次（401/403/404 除外）。

---

## 十一、证据与脱敏流转

### 11.1 证据链（从命令到报告的完整路径）

```
外部命令                        .rc 文件                    raw 证据                      事实/判据
smartctl -a /dev/sda ──► <outfile>（stdout+stderr）──► raw/collect-storage-smart-sda.txt ──► facts: storage.smart.sda.health
                          <outfile>.rc（真实退出码；                 （裁剪+脱敏后定稿）          evidence 列 = "raw/collect-storage-smart-sda.txt:12"
                          超时 = 124）
```

1. `run_cmd <timeout> <outfile> <cmd...>`：stdout+stderr 落 `<outfile>`，**真实退出码写 `<outfile>.rc`**（超时 124），函数本身恒返回 0（`common.sh:46-109`）。
2. 采集器把 `<outfile>` 放进该域 run 目录的 `raw/`，`fact_add` 第 4 列为证据引用，形如 `raw/<file>:<line>` 或 `raw/<file>:<起>-<止>`，证据**不许为空**（`facts.sh:150-153`）。
3. 规则层写 findings 时，evidence（第 7 列）直接抄事实证据或经 `audit_ev` 兜底到 raw 文件（`rules.sh:450-477,575-576`）。
4. 报告层把 evidence 字符串拆成 JSON 对象数组 `{file, lines}`（`report.sh:634-662`）。
5. `health.json` / `report.html` / 两档包里的证据均指向 `raw/`（内部包）或 `evidence/`（对外包，只含 FAIL/WARN 引用文件）。

### 11.2 三层脱敏（顺序：落盘前 → 归档裁剪后 → 出对面包前）

| 层 | 动作 | 覆盖物 | 出处 |
| --- | --- | --- | --- |
| ① 落盘前逐行过滤 | `sanitize_stream`/`sanitize_text`：整行命中敏感词即丢 | 采集器直接落的 raw 文本（带内 BMC 走 `_bmc_request` 输出过 sanitize） | `common.sh:154,162-164`；`collect-bmc.sh:96` |
| ② 归档裁剪后整目录清洗 | `live_sanitize_dir`：TSV 按列整格替换、其他文本按行过滤；`*.json` **整类跳过**；二进制/空文件跳过；写回后校验行数与大小 | 全部 raw/ 与 facts/ | `live.sh:171-231`（json 跳过 187-193；TSV 按列 114-160） |
| ③ 对外包逐行二次脱敏 | `sanitize_text < src > dst`（同一敏感词阈值再跑一遍） | 对外 zip 的 `evidence/` 全部文件 | `report.sh:1547` |

- 敏感词默认值：`password|passwd|token|secret|authorization|private[ _-]?key|psk`（`common.sh:154`，`SH_SANITIZE_PATTERN` 可覆盖）；替换标记默认「（已脱敏）」（`live.sh:47`）。
- **字段级脱敏（redact）**：findings 归一化时对 title/actual/expected/evidence/impact/hint/runbook 逐个做字段级命中检查，命中则整格换为「（已脱敏：本字段命中敏感词）」，判定结论本身（status/severity/id）不受影响（`report.sh:244-251,292`）。
- **整体命中**：某文本文件所有行都被过滤时，保留一行占位说明（`live.sh` `_live_sanitize_textfile`），不假装"这个证据不存在"。
- **NEXT-STEPS 路径中性化**：对外文本里运行目录/输出目录替换成 `<运行目录>`/`<输出目录>` 占位（`report.sh:1428-1449`）。
- **脱敏失败是硬失败**：任一步失败编排退 2、拒出包（`health.sh:705-712`），绝不带着可能泄密的 raw 出包。

### 11.3 两档包（内部 vs 对外）

| | 内部 `server-health-<id>-<ts>.tar.gz` | 对外 `server-health-summary-<id>-<ts>.zip` |
| --- | --- | --- |
| 内容 | summary + health.json + report.html + **带内 raw/facts 全量**（或带外 phase-oob 全量） | summary + health.json + report.html + NEXT-STEPS + `evidence/`（只含 FAIL/WARN 引用文件，逐行二次脱敏） |
| 拼接 | `tar --exclude='*.tar.gz' --exclude='*.zip' --exclude='pack' --exclude='manifest.sha256'`（`report.sh:1485-1486`） | zip 命令（缺省/失败 → 同名 tar.gz 降级，`report.sh:1571-1587`） |
| 前提 | findings 不可用 → 拒出包返回 1（`report.sh:1457-1461`） | 同左 |
| 归档格式 | tar 缺失 → 目录 `pack/internal/` 降级（`report.sh:1499-1503`） | zip 缺省 → tar.gz 降级并注明（`report.sh:1589` 附近写入 summary.txt） |
| 清单 | `manifest.sha256`（sha256sum→shasum→md5sum 降级，`report.sh:1304-1313`） | 同左 |

「实际打包格式 ×2」会追加进 summary.txt（`report.sh:1398-1409`）。Windows 侧 `Merge-Health.ps1` 产出同样的两档包（`windows\Merge-Health.ps1:26-29`）。

---

## 十二、判定域映射（采集器 → facts → 规则文件 → id → runbook）

### 12.1 总览（当前版本实测）

| 采集器（`lib/`） | 产出域 facts 前缀 | 规则文件 | 判定 id 前缀 | 规则行数 | 唯一 id 数 |
| --- | --- | --- | --- | --- | --- | --- |
| `detect.sh` | `env.*`（18 键清单：os.id os.version kernel arch model serial uuid board bios.version bios.date bmc.version secure_boot tainted hostname machine_id id_quality virtual pkgmgr） | —（供 profile_eq/身份用） | — | — | — |
| `collect-platform.sh` | `platform.*`（cpu/dimm/bios.version/kernel.cmdline/tainted 等） | `rules/10-platform.rules` | SYS-*、APP-* | 9 | 9 |
| `collect-ras.sh` | `ras.*` + `pci.*`（edac.ce/ue、mce.count、aer.fatal.count、dmesg.oom.count、dmesg.mlx5.health_fatal、pci.<id>.count/driver/link_speed/link_width/presence_detected/downstream_empty、pci.bar.no_space.count） | `rules/30-ras-pcie.rules` | RAS-*、PCI-* | 12 | 11 |
| `collect-storage.sh` | `storage.*`（hba.vermagic/smart/df/md/root.on_hba/lvm） | `rules/40-storage.rules` | STO-* | 9 | 9 |
| `collect-network.sh` | `net.*` + `nic.*`（operstate/admin_up/bdf/l3/route.default.count/dns/module.alarm/module.temp_c、nic.<bdf>.netdev_count） | `rules/50-network.rules` | NET-* | 11 | 10 |
| `collect-software.sh` | `sw.*`（failed_units/journal_err/pkg.mgr/pkg.audit/timesync） | `rules/60-software.rules` | SW-*、BMC-* | 11 | 11 |
| `collect-bmc.sh` | `bmc.*`（available/sensor/psu.count/psu.redundancy/sel.critical.count）〔`bmc.asset.problem` 仅带外产出〕 | `rules/60-software.rules`（BMC 段） | BMC-* | 见上 | 见上 |
| Windows 带外 `Collect-Bmc.ps1` | `bmc.*`（phase-oob/facts/bmc.tsv） | 消费方：带外 findings.id | BMC-*（BMC-005 只由带外产出） | +0 行 | +1（唯一 id） |

**合计：规则文件 5 份、规则行 52 行、唯一判定 id 50 个**（PCI-002 / NET-004 各占两行 AND，BMC-005 只有 runbook 没有规则行——这是 50 ≠ 51 的原因）。

### 12.2 规则文件明细（当前版本）

- **`10-platform.rules`（9 行，9 个唯一 id）**：SYS-001..SYS-006（model/bios/kernel 的 profile_eq、secure_boot、tainted、cmdline iommu）+ APP-001..APP-003（secure_boot=unknown、virtual=裸机、id_quality=placeholder）。
- **`30-ras-pcie.rules`（12 行，11 个唯一 id）**：RAS-001..RAS-006（EDAC UE/CE〔ce>100 记 WARN〕、MCE、AER fatal、OOM、`[expected_absent]` 命中记 INFO〔profile_absent，绝不 FAIL〕）+ PCI-001..PCI-005（PCI 清单与 Profile 比对〔profile_pci〕、下行空槽〔PCI-002 两行 AND：`pci.{inst}.downstream_empty eq 1` 且 `presence_detected eq 1` 同时成立才 FAIL，`rules.sh:22-24` 组语义〕、链路宽度、BAR 空间、链路速率）。
- **`40-storage.rules`（9 行，9 个唯一 id）**：STO-001..STO-009（HBA 驱动缺失、HBA 驱动 vermagic 与内核一致、SMART 自评失败〔命中集合含 WARN，仍判 FAIL〕、重映射扇区、分区使用率超 warn/fail 水位〔gt_profile 取 Profile `[thresholds]`，默认 85/90〕、软 RAID 降级、inode 超危险水位、根盘不在 HBA 之后或接法未确认）。
- **`50-network.rules`（11 行，10 个唯一 id）**：NET-001..NET-010（PCI 层期望网卡未全部枚举〔profile_pci net〕、网口无法映射到 PCI〔虚拟口/bond/vlan，anchor:net.*.operstate 展开〕、驱动已绑定但无 netdev、链路 down〔NET-004 两行 AND：`admin_up eq yes` 且 `operstate eq down`〕、无默认路由、光模块告警、光模块温度超 Profile 阈值〔默认 70℃〕、Mellanox fatal、L3 未配置——无路由地址、DNS 未配置〔0 个 nameserver 是有效事实，文件不可读才 SKIP〕）。
- **`60-software.rules`（11 行，11 个唯一 id）**：SW-001..SW-006（failed systemd 单元、本次启动 err 日志 >50、包完整性校验异常、时间未同步、时间同步状态无法判定〔INFO〕、包管理器未知）+ BMC-001..BMC-004、BMC-006（带内 IPMI 不可用〔INFO，只由带内产出〕、传感器非 ok、PSU 冗余降级、SEL Critical 计数、资产信息缺失/占位〔带外为主，带内行只作 SKIP 兜底〕）。

### 12.3 runbook 51 篇与 50 个唯一 id 的关系（当前版本）

- `docs/runbook/` 下共 **51 个 .md**，与 50 个唯一 id 的关系：
  - 50 个 id 各有 1 篇 `runbook/<id>.md`（`pack.ps1:236-258` 自检 + `test_rules.sh` 用例强制）；
  - **`BMC-005.md` 是第 51 篇**：只有 runbook、**没有对应规则行**，其判定由 Windows 带外 `Collect-Bmc.ps1` 直接产出（SKIP 未采集 / WARN 降级 / PASS 完整，`windows\Collect-Bmc.ps1:1178-1194`）。
- PCI-002 与 NET-004 的"两行 AND"体现在同一 id 两行规则、一行 findings（`rules.sh:977-989` 组内 actual 用 ` / ` 拼接）。

### 12.4 新增映射的落点速查

新判定新 id → 按 12.1 前缀规则选文件 + 加 runbook（8.1）；新采集器产新域 → 事实层字符集放行（8.2）；Profile 相关判定（profile_eq/profile_pci/profile_absent）→ 先补 `[target]`/`[expected_pci]`/`[expected_absent]`（8.3）。带外新增判定更是"两平台四文件"：Collect-Bmc.ps1 产出 → Merge-Health.ps1 透传 → allowlist 放行 → runbook 补篇。

---

## 十三、硬编码数值索引（当前版本全量，含出处）

> 修改任何数值前先查此表：改默认值要同步同名环境变量的文档与测试期望（`tests/cases/` 有多个"默认值回退"用例）。

### 13.1 上限 / 预算

| 数值 | 含义 | 出处 |
| --- | --- | --- |
| 40 | BMC 带内请求单次硬上限（`SH_BMC_MAX_REQUESTS` 默认） | `lib/collect-bmc.sh:101` |
| 40 | BMC 带外 `-MaxRequests` 默认（>40 钳到 40，<1 报错退 2） | `windows\Collect-Bmc.ps1:64,1398-1404` |
| 5（s） | 带外单请求超时 `-TimeoutSec` 默认 | `windows\Collect-Bmc.ps1:67` |
| 1（次） | 带内失败重试（attempt<2） | `lib/collect-bmc.sh:123-135` |
| 1（次） | 带外失败重试（401/403/404 不重试） | `windows\Collect-Bmc.ps1` 采集循环 |
| 200（MB） | raw 总量上限 `SH_RAW_LIMIT_MB` | `lib/live.sh:58` |
| 200（MB） | 运行前剩余空间门禁 `SH_PRE_MIN_FREE_MB` | `lib/live.sh:59` |
| 200（行） | raw 裁剪保留头部 `SH_TRIM_HEAD_LINES` | `lib/live.sh:60` |
| 200（行） | raw 裁剪保留尾部 `SH_TRIM_TAIL_LINES` | `lib/live.sh:61` |
| 200（字节） | findings actual 截断上限 `SH_RULES_MAX_ACTUAL` | `lib/rules.sh:56` |

### 13.2 超时默认（s）

| 数值 | 含义 | 出处 |
| --- | --- | --- |
| 10 | detect_env | `lib/detect.sh:24` |
| 20 | platform | `lib/collect-platform.sh:28` |
| 20 / 30 | ras / pcie（full） | `lib/collect-ras.sh:54-55` |
| 20 / 30 | storage / 逐盘 SMART | `lib/collect-storage.sh:74,76` |
| 10 / 20 | network / network full | `lib/collect-network.sh:59-60` |
| 20 | software | `lib/collect-software.sh:38` |
| 20 | bmc（带内） | `lib/collect-bmc.sh:34` |
| 10 / 30 | du 单文件 / 单目录测量 | `lib/live.sh:834,854` |
| 124 | `run_cmd` 超时退出码（写 .rc） | `lib/common.sh` run_cmd 实现 |
| 0 / 1 / 2 / 3 | 契约退出码 | `health.sh:22,105,114-122` |

### 13.3 规则 / 判定阈值（规则文件内置数值）

| 数值 | 含义 | 出处 |
| --- | --- | --- |
| 100 | RAS-002：`ras.edac.{inst}.ce gt 100` | `rules/30-ras-pcie.rules` |
| 50 | SW-002：`sw.journal_err.count gt 50` | `rules/60-software.rules` |
| 120（字符） | `sw.journal_err.top` excerpt 截断 | `lib/collect-software.sh:18` |
| 2000（条） | journalctl 采样条数 `-n` | `lib/collect-software.sh:15` |
| 105 / 115 / 130（℃） | MLX ASIC 温 warn / critical / emergency（Profile `[thresholds]`） | `profiles/h620-g50-ubuntu2404.profile` 等 |
| 85 / 90（%） | 磁盘使用率 warn / fail 水位 | 同 Profile `[thresholds]` |
| 85 / 95（%） | inode 使用率 warn / fail 水位 | 同 Profile `[thresholds]` |

### 13.4 计数性事实（当前版本，改规则/测试时回查）

| 数值 | 含义 | 出处 |
| --- | --- | --- |
| 5 / 11 / 10 | facts / findings / 规则行列数 | `facts.sh:163-168`、`rules.sh:7,15` |
| 16 | 判定算子总数（7 通用 + 9 特殊） | `rules.sh` pred/dispatch |
| 8 | health.json 顶层键 | `report.sh:685-785` |
| 5 | HTML 占位符（各独占一行） | `share/report.tpl` |
| 5 | 状态五态（PASS/WARN/FAIL/INFO/SKIP） | `rules.sh`、`report.sh` |
| 9 | 交互菜单项数 | `health.sh:1192-1250` |
| 5 | 规则文件份数 | `rules/*.rules` |
| 52 / 50 / 51 | 规则行 / 唯一 id / runbook 篇数 | `rules/*.rules`、`docs/runbook/` |
| 226 / 17 / 15 / 10 / 4 | testcase / 用例文件 / 场景 / scenario 夹具 / Windows 测试 | `tests/`（实测） |
| 0.1.0 | 当前 VERSION | `VERSION:1` |

### 13.5 平台常量

| 数值 | 含义 | 出处 |
| --- | --- | --- |
| ≤90（s） | 快检目标耗时（菜单文案「T0，目标 ≤90 秒」，非硬承诺） | `health.sh:1194` |
| 3（保留） | 退出码 3 当前保留不使用 | `health.sh:22,114-122` |
| X: / winpe.jpg / winpe.ini | WinPE 活体判定标记 | `windows\Invoke-WinPE.cmd:32-37` |
| `-I lanplus -N 1 -R 1` | WinPE 下 ipmitool 通道参数（超时 1s、重试 1 轮） | `windows\Invoke-WinPE.cmd:111` |

---

*本文档与代码同步维护；发现行号漂移请先 grep 验证再改。*