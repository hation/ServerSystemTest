# 服务器健康巡检工具 server-health-pkg 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 交付一个纯 bash（Linux 侧）+ PowerShell 5.1（Windows 侧）的离线只读巡检包，一条命令产出现场证据、当场结论、可发人的 HTML 报告，并支持带内/带外双平台合并与前后基线对比。

**Architecture:** Linux 侧 `health.sh` 编排 6 个采集器，采集器只写 `raw/` 原始输出与 `facts/*.tsv` 归一化事实；声明式规则引擎只读 facts 产出 findings；报告层把 findings 渲染成 summary.txt / health.json / report.html / 两档交付包。Windows 侧 `Collect-Bmc.ps1` 只做带外采集与带外判定，`Merge-Health.ps1` 只做拼接、计数与渲染，不重新判定。

**Tech Stack:** bash 4+、GNU awk、coreutils；PowerShell 5.1（`Invoke-RestMethod` / `ConvertFrom-Json` / `Compress-Archive`）；无 jq / python / YAML 解析器 / 任何二进制依赖。测试用自带极简 bash 断言框架，在 WSL 或 Linux 上运行。

**Spec:** `docs/superpowers/specs/2026-12-25-server-health-v2-design.md`

## Global Constraints

- 目标平台：Ubuntu 22.04/24.04、Kylin V10 SP3；bash ≥ 4.0；不得使用 bash 5 独有语法。
- 禁止引入运行时依赖：不用 jq、python、yq、YAML 解析器、任何需编译的二进制。
- 默认严格只读：不写目标系统盘、不改网络/驱动/BIOS/BMC/RAID、不联网、不安装任何包。
- 默认输出目录 `./server-health-out/`，可用 `--out` 覆盖；禁止默认写 `/tmp` 或 `/var/lib`。
- 退出码固定：`0` 无 FAIL、`1` 存在 FAIL、`2` 参数或运行错误、`3` 保留。
- 状态固定五态：`PASS` `WARN` `FAIL` `INFO` `SKIP`；缺工具/无权限/无数据源一律 `SKIP` 且必须写原因。
- 单命令超时默认 20 秒，逐盘 SMART 30 秒；超时记 `partial` 并继续，不中断整体。
- BMC 访问硬上限：单次运行最多 40 个请求、每资源只取一次、失败重试 1 次后停止。
- 报告与产物全部中文；HTML 自包含，不得出现 `http://` / `https://` 外链与外部字体。
- 凭据红线：密码/令牌/私钥/Authorization 不打印、不落盘；BMC 账号只从交互或环境变量进入。
- raw 总量默认上限 200MB，超出时按"非关键文件保留头尾各 200 行"裁剪并在 summary 注明。
- 文件编码：所有 `.sh` / `.rules` / `.profile` / `.tpl` 必须 LF；`.ps1` 用 CRLF。
- 提交信息格式：`type: 中文描述`（`feat:` / `fix:` / `refactor:` / `test:` / `docs:`）。
- 全部工作在 `server-health-pkg/` 内新增，不修改仓库内任何既有脚本。

## Review Focus

以下 5 类是规格隐含但最容易被实现者踩、且用户现场一定会遇到的失败模式；每一项都必须有对应测试挂到拥有它的任务里。

1. **CRLF 混入 bash 脚本**（`.sh`/`.rules`/`.profile` 在 Windows 上被保存成 CRLF）→ 现场报 `$'\r': command not found`。归属 Task 1。
2. **值里含 tab、引号、尖括号、中文**（`lspci` 输出与主机名）破坏 TSV 列对齐与 JSON 合法性。归属 Task 1（转义）与 Task 9（规则读入）。
3. **同一 key 多行**（多网口、多盘、多传感器）被"只取第一行"逻辑吞掉。归属 Task 6 与 Task 9。
4. **路径含空格**（U 盘挂载点 `/mnt/My USB`）导致输出目录、tar、复制失败。归属 Task 10 与 Task 13。
5. **命令存在但返回非零**（非 root、设备不支持）被误判成"值为空"而不是 `SKIP`。归属 Task 1（`run_cmd` 记录退出码）与 Task 8（规则缺 key 退 SKIP）。

---

## 文件结构

全部新增于 `server-health-pkg/`：

| 文件 | 职责 |
|---|---|
| `VERSION` | 语义化版本，打包读取 |
| `health.sh` | 唯一入口：菜单 + 子命令分发 |
| `lib/common.sh` | 初始化、日志、超时执行、JSON 转义、脱敏、时间 |
| `lib/facts.sh` | fact 写入/读取/计数（唯一跨任务契约） |
| `lib/detect.sh` | 环境探测（OS/内核/机型/SN/Secure Boot/taint/machine_id） |
| `lib/profile.sh` | Profile 加载、期望 PCI、阈值查询 |
| `lib/collect-platform.sh` | L0 平台与固件采集 |
| `lib/collect-ras.sh` | L2 内存/RAS/PCIe 采集 |
| `lib/collect-storage.sh` | L3 存储采集 |
| `lib/collect-network.sh` | L4 网络采集 |
| `lib/collect-software.sh` | L5 软件采集（apt + rpm 双分支） |
| `lib/collect-bmc.sh` | L1 带内 IPMI 采集 |
| `lib/rules.sh` | 声明式规则解释器 |
| `lib/report.sh` | summary / health.json / HTML / manifest / 两档包 |
| `lib/baseline.sh` | 基线保存与 diff |
| `lib/live.sh` | Live/WinPE/只读介质处理 |
| `profiles/*.profile` | 6 份 Profile |
| `rules/*.rules` | 5 份规则文件 |
| `share/report.tpl` | HTML 模板（两端共用） |
| `windows/Collect-Bmc.ps1` | 带外采集 + 带外判定 |
| `windows/Merge-Health.ps1` | 合并 + 渲染 + 打包 |
| `tests/` | 断言库、用例、夹具、Windows 回归 |
| `docs/` | README / 操作手册 / runbook |
| `pack.ps1` | 双版本 zip 打包 |

**可测试性核心约定（贯穿全部任务）**：所有对系统文件的读取必须经 `read_sys <路径>`（内部拼 `$SH_ROOT` 前缀，默认空）；所有外部命令必须经 `run_cmd`。测试通过设置 `SH_ROOT` 指向夹具目录、并把假命令放进 `PATH` 来零硬件复现。

---

### Task 1: 骨架、公共库、断言框架

**Files:**
- Create: `server-health-pkg/VERSION`
- Create: `server-health-pkg/health.sh`
- Create: `server-health-pkg/lib/common.sh`
- Create: `server-health-pkg/lib/facts.sh`
- Create: `server-health-pkg/tests/run-tests.sh`
- Create: `server-health-pkg/tests/lib/assert.sh`
- Create: `server-health-pkg/tests/cases/test_common.sh`
- Create: `server-health-pkg/tests/cases/test_facts.sh`
- Create: `server-health-pkg/tests/cases/test_encoding.sh`

**Interfaces:**
- Produces:
  - `sh_init`：导出 `SH_ROOT`（默认空）、`SH_PKG_DIR`、`SH_VERSION`（读 `VERSION`）、`SH_TMP`
  - `log_info <msg>` / `log_warn <msg>` / `log_err <msg>`：写 stderr，格式 `[INFO] ...`
  - `have <cmd>` → 0/1
  - `run_cmd <timeout_s> <outfile> <cmd...>`：stdout+stderr 落 `<outfile>`，退出码写 `<outfile>.rc`，超时写 `124`，返回 0 恒成功（调用方读 `.rc`）
  - `read_sys <abs_path>`：`cat "$SH_ROOT$abs_path"`，文件不存在返回 1 且不输出
  - `json_escape <str>` → 转义后的字符串（`\` `"` 制表 换行 控制符）
  - `sanitize_text`：从 stdin 读，过滤 `password|passwd|token|secret|Authorization|private key|psk` 整行
  - `ts_now` → `%Y-%m-%dT%H:%M:%S%z`
  - `fact_reset` / `fact_add <domain> <key> <value> <evidence> [excerpt]` / `fact_get <domain> <key>` / `fact_count <domain> <key>`

- [ ] **Step 1: 写失败用例（`tests/cases/test_common.sh`）**

```bash
testcase_json_escape() {
  assert_eq 'a\"b\\c' "$(json_escape 'a"b\c')" "引号与反斜杠"
  assert_eq 'a\tb' "$(json_escape "$(printf 'a\tb')")" "制表转义为字面 \\t"
  assert_eq '中文ok' "$(json_escape '中文ok')" "中文原样保留"
}
testcase_read_sys_and_run_cmd() {
  SH_ROOT="$CASE_DIR/root"
  assert_eq 'fake-model' "$(read_sys /sys/class/dmi/id/product_name)" "read_sys 带 SH_ROOT 前缀"
  read_sys /sys/does-not-exist >/dev/null; assert_eq 1 "$?" "缺文件返回 1"
  run_cmd 2 "$SH_TMP/o.txt" bash -c 'sleep 5'
  assert_eq 124 "$(cat "$SH_TMP/o.txt.rc")" "超时记为 124"
  run_cmd 5 "$SH_TMP/p.txt" bash -c 'echo hi; exit 3'
  assert_eq 3 "$(cat "$SH_TMP/p.txt.rc")" "非零退出码被记录"
  assert_contains "$(cat "$SH_TMP/p.txt")" 'hi' "输出被保留"
}
testcase_sanitize_text() {
  assert_eq '' "$(printf 'password=abc123\ncpu ok\n' | sanitize_text | grep -c password)" "密码行被过滤"
}
```

- [ ] **Step 2: 写失败用例（`tests/cases/test_facts.sh`）**

```bash
testcase_fact_add_escapes_tab_and_counts_multi_row() {
  fact_reset
  fact_add net 'net.eth0.operstate' 'down' 'raw/ip.txt:7'
  fact_add net 'net.eth1.operstate' 'up'   'raw/ip.txt:8'
  fact_add net 'net.eth0.speed' "$(printf '1000\tMb')" 'raw/ip.txt:7'
  assert_eq 2 "$(fact_count net 'net.*.operstate')" "同 key 多行都要计入"
  assert_eq 'down' "$(fact_get net 'net.eth0.operstate')" "取值取第一条"
  assert_eq 0 "$(grep -c $'\t' "$FACTS_DIR/net.tsv" | awk '{print $1-3}')" "每行恰好 5 列（4 个分隔符）"
  assert_eq 1 "$(grep -c "$(printf '1000 Mb')" "$FACTS_DIR/net.tsv")" "值里的 tab 被替换为空格"
}
```

- [ ] **Step 3: 写失败用例（`tests/cases/test_encoding.sh`）**

```bash
testcase_no_crlf_in_scripts() {
  local bad
  bad=$(grep -rlU $'\r' "$SH_PKG_DIR" --include='*.sh' --include='*.rules' --include='*.profile' --include='*.tpl' || true)
  assert_eq '' "$bad" "禁止 CRLF 混入脚本/规则/模板"
}
```

- [ ] **Step 4: 运行测试，确认全部失败**

Run: `wsl bash server-health-pkg/tests/run-tests.sh`
Expected: 失败，报 `json_escape: command not found` 与 `No such file or directory`。

- [ ] **Step 5: 实现 `health.sh` / `lib/common.sh` / `lib/facts.sh` / 断言库**

`health.sh` 只做：`set -uo pipefail`、定位自身目录、`source lib/common.sh`、`source lib/facts.sh`、解析 `--version|help|` 与子命令名分发到 `cmd_*`，未知子命令退出码 2。`common.sh` 按 Interfaces 实现，`run_cmd` 用后台进程 + 轮询实现可移植超时（不依赖 GNU `timeout` 一定存在，存在时优先用）。`facts.sh` 的 `fact_add` 必须把 value 中的 `\t` 替换为空格、`\n` 替换为空格后再写入。

- [ ] **Step 6: 运行测试，确认通过**

Run: `wsl bash server-health-pkg/tests/run-tests.sh`
Expected: `PASS 3 / FAIL 0`。

- [ ] **Step 7: 提交**

```bash
git add server-health-pkg
git commit -m "feat: 新增 server-health 巡检包骨架与 fact/公共库契约"
```

---

### Task 2: 环境探测与 Profile 加载

**Files:**
- Create: `server-health-pkg/lib/detect.sh`
- Create: `server-health-pkg/lib/profile.sh`
- Create: `server-health-pkg/profiles/generic-linux.profile`
- Create: `server-health-pkg/profiles/generic-kylin-v10.profile`
- Create: `server-health-pkg/tests/cases/test_detect.sh`
- Create: `server-health-pkg/tests/cases/test_profile.sh`
- Create: `server-health-pkg/tests/fixtures/detect-h620/root/**`
- Create: `server-health-pkg/tests/fixtures/detect-placeholder/root/**`

**Interfaces:**
- Produces:
  - `detect_env`：写 `$WORK/env.tsv`，key 固定为 `os.id` `os.version` `kernel` `arch` `model` `serial` `uuid` `board` `bios.version` `bios.date` `bmc.version` `secure_boot` `tainted` `hostname` `machine_id` `id_quality` `virtual` `pkgmgr`
  - `profile_load <name>` → 0/1；导出 `PROFILE_NAME`
  - `profile_get <section> <key> [default]`
  - `profile_expected_pci` → 每行 `id|count|driver|role`
  - `profile_threshold <key> <default>` → 数字
  - `profile_ignored <text>` → 0 表示命中 ignore 列表
  - `machine_id_quality <candidate>` → `sn|uuid|placeholder`

- [ ] **Step 1: 写失败用例（`tests/cases/test_detect.sh`）**

```bash
testcase_detect_h620() {
  SH_ROOT="$FIXTURES/detect-h620/root"
  PATH="$FIXTURES/detect-h620/bin:$PATH"
  detect_env
  assert_eq 'H620-G50' "$(fact_get env 'model')" "机型"
  assert_eq '6.8.0-71-generic' "$(fact_get env 'kernel')" "内核"
  assert_eq 'disabled' "$(fact_get env 'secure_boot')" "Secure Boot"
  assert_eq 'sn' "$(fact_get env 'id_quality')" "序列号可信"
}
testcase_detect_placeholder_id() {
  SH_ROOT="$FIXTURES/detect-placeholder/root"
  PATH="$FIXTURES/detect-placeholder/bin:$PATH"
  detect_env
  assert_eq 'placeholder' "$(fact_get env 'id_quality')" "白牌占位序列号降级"
}
```

夹具：`detect-h620/root/etc/os-release`、`root/sys/class/dmi/id/{product_name,product_serial,bios_version}`、`root/proc/cmdline`；`bin/uname` 打印假内核；`detect-placeholder` 的 `product_serial` 内容为 `To be filled by O.E.M.`。

- [ ] **Step 2: 写失败用例（`tests/cases/test_profile.sh`）**

```bash
testcase_profile_h620() {
  profile_load h620-g50-ubuntu2404
  assert_eq 'H620-G50' "$(profile_get target model)" "机型"
  assert_eq '15b3:101d|2|mlx5_core|25g-data' "$(profile_expected_pci | head -1)" "期望 PCI 首行"
  assert_eq '105' "$(profile_threshold temp.mlx_asic_warn_c 999)" "阈值来自 profile"
  assert_eq '999' "$(profile_threshold temp.not_exist_c 999)" "缺省回退"
  profile_ignored 'ps3stor module verification failed'; assert_eq 0 "$?" "命中 ignore"
}
testcase_profile_kylin_not_locked() {
  profile_load generic-kylin-v10
  assert_eq '' "$(profile_get target kernel)" "麒麟通用 Profile 不锁内核"
  assert_eq 'rpm' "$(profile_get target pkgmgr)" "包管理器为 rpm"
}
```

- [ ] **Step 3: 运行，确认失败**

Run: `wsl bash server-health-pkg/tests/run-tests.sh`
Expected: `detect_env: command not found`。

- [ ] **Step 4: 实现 `detect.sh` 与 `profile.sh` 与两份 generic Profile**

`detect.sh` 只用 `read_sys` + `run_cmd`：`model` ← `/sys/class/dmi/id/product_name`，`serial` ← `product_serial`，`uuid` ← `product_uuid`，`bmc.version` ← 优先 `/dev/ipmi0` 存在时 `ipmitool mc info`，否则空；`secure_boot` ← `mokutil --sb-state` 解析，无 mokutil 时读 `read_sys /sys/firmware/efi/efivars/SecureBoot-*`，都没有写 `unknown`；`pkgmgr` ← 存在 `dpkg` 则 `apt`，存在 `rpm` 则 `rpm`，否则 `unknown`。`machine_id_quality` 对 `To be filled by O.E.M.|Default string|Not Specified|^0+$|^$` 返回 `placeholder`。

- [ ] **Step 5: 运行，确认通过并提交**

Run: `wsl bash server-health-pkg/tests/run-tests.sh` → `PASS 7 / FAIL 0`

```bash
git add server-health-pkg && git commit -m "feat: 环境探测与 Profile 加载"
```

---

### Task 3: 平台/固件采集 + RAS/PCIe 采集

**Files:**
- Create: `server-health-pkg/lib/collect-platform.sh`
- Create: `server-health-pkg/lib/collect-ras.sh`
- Create: `server-health-pkg/tests/cases/test_collect_platform.sh`
- Create: `server-health-pkg/tests/cases/test_collect_ras.sh`
- Create: `server-health-pkg/tests/fixtures/pci-empty-bridge/bin/lspci`
- Create: `server-health-pkg/tests/fixtures/dmesg-fatal/root/var/log/dmesg`

**Interfaces:**
- Consumes: `run_cmd` `read_sys` `fact_add` `detect_env` 的 env keys
- Produces:
  - `collect_platform`：facts domain `platform`（`platform.cpu.count` `platform.cpu.model` `platform.dimm.count` `platform.dimm.size_mb` `platform.bios.version` `platform.bmc.version`、`platform.kernel.cmdline`、`platform.tainted`）
  - `collect_ras`：facts domain `ras`（`ras.edac.mc0.ce` `ras.edac.mc0.ue` `ras.mce.count` `ras.aer.fatal.count` `dmesg.mlx5.health_fatal` `dmesg.oom.count`）
  - `collect_pcie`：facts domain `pci`（`pci.<vendor:device>.count` `pci.<vendor:device>.driver` `pci.<bdf>.link_speed` `pci.<bdf>.link_width` `pci.<bdf>.presence_detected` `pci.<bdf>.downstream_empty` `pci.bar.no_space.count`）

- [ ] **Step 1: 写失败用例（PCIe 空桥）**

```bash
testcase_pci_empty_bridge_detected() {
  PATH="$FIXTURES/pci-empty-bridge/bin:$PATH"
  collect_pcie
  assert_eq '1' "$(fact_get pci 'pci.0000:00:02.1.downstream_empty')" "PresDet+ 但下游为空"
  assert_eq '2.5GT/s' "$(fact_get pci 'pci.0000:00:02.1.link_speed')" "链路速率被解析"
}
testcase_dmesg_fatal_signature() {
  SH_ROOT="$FIXTURES/dmesg-fatal/root"
  collect_ras
  assert_eq '1' "$(fact_get ras 'dmesg.mlx5.health_fatal')" "高温 fatal 被识别"
}
```

- [ ] **Step 2: 运行确认失败** — Run: `wsl bash server-health-pkg/tests/run-tests.sh`

- [ ] **Step 3: 实现三个采集函数**

`collect_pcie` 解析 `lspci -Dnnk`（设备清单 + `Kernel driver in use`）与 `lspci -vv`（`LnkSta:` 提取 `Speed`/`Width`，`DevSta:`/`SltSta:` 提取 `PresDet+`）；桥设备下游为空 = 该桥 `secondary bus` 在设备清单里没有任何 `bdf` 命中。`collect_ras` 从 `dmesg -T`（或 `/var/log/dmesg`）grep 签名，并把命中行号写入 evidence。二者都必须：命令不存在 → 该组 key 不写（规则层自然 SKIP），不报错、不中断。

- [ ] **Step 4: 运行确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: 平台/固件与 RAS/PCIe 采集器"
```

---

### Task 4: 存储采集

**Files:**
- Create: `server-health-pkg/lib/collect-storage.sh`
- Create: `server-health-pkg/tests/cases/test_collect_storage.sh`
- Create: `server-health-pkg/tests/fixtures/storage-hba/bin/{lsblk,lsscsi,lspci,modinfo}`
- Create: `server-health-pkg/tests/fixtures/storage-hba/root/sys/block/sda/device`

**Interfaces:**
- Produces facts domain `storage`：
  - `storage.disk.<name>.model` / `.serial` / `.size_gb` / `.rota`
  - `storage.hba.<pciid>.driver` / `.modinfo.vermagic` / `.modinfo.version`
  - `storage.root.disk` / `storage.root.on_hba`（`yes|no|unknown`）
  - `storage.df.<mount>.use_pct` / `.inode_pct`
  - `storage.lvm.vg.count` / `storage.md.degraded.count`
  - `storage.smart.<dev>.health`（`fast` 模式只取 `smartctl -H`；`full` 模式附加 `storage.smart.<dev>.reallocated`）

- [ ] **Step 1: 写失败用例**

```bash
testcase_storage_hba_and_root() {
  PATH="$FIXTURES/storage-hba/bin:$PATH"
  SH_ROOT="$FIXTURES/storage-hba/root"
  collect_storage fast
  assert_eq '2' "$(fact_count storage 'storage.disk.*.model')" "两块盘"
  assert_eq 'ps3stor' "$(fact_get storage 'storage.hba.1ff2:20a2.driver')" "HBA 驱动"
  assert_eq 'yes' "$(fact_get storage 'storage.root.on_hba')" "根盘在 HBA 后"
  assert_eq '' "$(fact_get storage 'storage.smart.sda.reallocated')" "fast 模式不采 SMART 全量"
}
testcase_df_usage_pct() {
  PATH="$FIXTURES/storage-hba/bin:$PATH"; SH_ROOT="$FIXTURES/storage-hba/root"
  collect_storage fast
  assert_eq '91' "$(fact_get storage 'storage.df./.use_pct')" "根分区使用率取整"
}
```

- [ ] **Step 2: 运行确认失败** → Step 3: 实现 `collect_storage <fast|full>`（`df -hP` 必须按行尾保留原文，不按空格分词；`smartctl` 单盘 `run_cmd 30`；缺 `smartctl`/`nvme` 只跳过该盘 SMART）→

- [ ] **Step 4: 运行确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: 存储与 HBA 采集器"
```

---

### Task 5: 网络采集

**Files:**
- Create: `server-health-pkg/lib/collect-network.sh`
- Create: `server-health-pkg/tests/cases/test_collect_network.sh`
- Create: `server-health-pkg/tests/fixtures/net-four-down/bin/{ip,ethtool,readlink}`
- Create: `server-health-pkg/tests/fixtures/net-four-down/root/sys/class/net/**`

**Interfaces:**
- Produces facts domain `net` 与 `nic`：
  - `nic.<bdf>.driver` / `.netdev_count`
  - `net.<if>.operstate` / `.carrier` / `.admin_up` / `.speed_mb` / `.bdf` / `.role`
  - `net.<if>.module.vendor` / `.rx_power_dbm` / `.temp_c` / `.alarm`
  - `net.<if>.crc_err` / `.symbol_err` / `.link_down_events` / `.tx_discard`
  - `net.route.default.count` / `net.dns.count` / `net.mgmt.method`（`netplan|nmcli|ifcfg|none`）

- [ ] **Step 1: 写失败用例**

```bash
testcase_net_four_down() {
  PATH="$FIXTURES/net-four-down/bin:$PATH"
  SH_ROOT="$FIXTURES/net-four-down/root"
  collect_network fast
  assert_eq '4' "$(fact_count net 'net.*.operstate')" "四个口全部出现"
  assert_eq 'no' "$(fact_get net 'net.enp1s0f0np0.admin_up')" "管理 down"
  assert_eq 'down' "$(fact_get net 'net.enp1s0f0np0.operstate')" 
  assert_eq 'none' "$(fact_get net 'net.mgmt.method')" "无 netplan/nmcli"
  assert_eq '0' "$(fact_get net 'net.route.default.count')" "无默认路由"
}
testcase_nic_bound_but_no_netdev() {
  PATH="$FIXTURES/net-four-down/bin:$PATH"; SH_ROOT="$FIXTURES/net-four-down/root"
  collect_network fast
  assert_eq 'mlx5_core' "$(fact_get nic 'nic.0000:01:00.0.driver')" "驱动已绑定"
  assert_eq '1' "$(fact_get nic 'nic.0000:01:00.0.netdev_count')" "有 netdev 时不写 0"
}
```

- [ ] **Step 2: 运行确认失败** → 

- [ ] **Step 3: 实现 `collect_network <fast|full>`**

`fast`：`ip -br link/addr/route`、`/sys/class/net/*/{operstate,carrier,speed,device}`、`netdev→BDF`（`readlink -f`）、`ethtool -i`、`netplan`/`nmcli` 探测、`/etc/resolv.conf` DNS 计数。`full` 追加 `ethtool -S`、`ethtool -m`、`ethtool --show-fec`、`devlink health`、`dmesg | grep mlx5`。**必须**：`ethtool -S` 的键名按"含 crc/symbol_err/link_down/tx_discard"模糊匹配后再归一化，因为不同驱动键名前缀不同。

- [ ] **Step 4: 运行确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: 网络与链路采集器"
```

---

### Task 6: 软件采集 + 带内 IPMI 采集

**Files:**
- Create: `server-health-pkg/lib/collect-software.sh`
- Create: `server-health-pkg/lib/collect-bmc.sh`
- Create: `server-health-pkg/tests/cases/test_collect_software.sh`
- Create: `server-health-pkg/tests/fixtures/sw-apt-failed/bin/{systemctl,journalctl,dpkg}`
- Create: `server-health-pkg/tests/fixtures/sw-rpm-clean/bin/{systemctl,journalctl,rpm,dnf}`

**Interfaces:**
- Produces facts domain `sw` 与 `bmc`：
  - `sw.failed_units.count` / `sw.failed_units.names`
  - `sw.journal_err.count` / `sw.journal_err.top`
  - `sw.pkg.audit.count` / `sw.pkg.mgr`（`apt|rpm|unknown`）
  - `sw.timesync`（`synced|unsynced|unknown`）
  - `bmc.available`（`yes|no`）、`bmc.sel.critical.count`、`bmc.sensor.<name>.status`、`bmc.psu.count`、`bmc.psu.redundancy`（`ok|degraded|unknown`）
- Consumes: `run_cmd`（BMC 全部命令 20 秒超时）、`/dev/ipmi0` 存在性

- [ ] **Step 1: 写失败用例**

```bash
testcase_sw_apt_failed() {
  PATH="$FIXTURES/sw-apt-failed/bin:$PATH"
  collect_software
  assert_eq '2' "$(fact_get sw 'sw.failed_units.count')" "两个失败服务"
  assert_eq 'apt' "$(fact_get sw 'sw.pkg.mgr')" "apt 分支"
  assert_eq '0' "$(fact_get sw 'sw.pkg.audit.count')" "包审计无异常"
}
testcase_sw_rpm_branch() {
  PATH="$FIXTURES/sw-rpm-clean/bin:$PATH"
  collect_software
  assert_eq 'rpm' "$(fact_get sw 'sw.pkg.mgr')" "rpm 分支"
}
testcase_bmc_absent_is_skip_not_fail() {
  SH_ROOT="$FIXTURES/sw-apt-failed/root"   # 无 /dev/ipmi0
  collect_bmc
  assert_eq 'no' "$(fact_get bmc 'bmc.available')" "无带内 IPMI"
  assert_eq '0' "$(fact_count bmc 'bmc.sensor.*')" "不写任何传感器 key"
}
```

- [ ] **Step 2: 运行确认失败** → Step 3: 实现 → Step 4: 运行确认通过并提交

```bash
git add server-health-pkg && git commit -m "feat: 软件与带内 IPMI 采集器"
```

---

### Task 7: 规则引擎 + 5 份规则文件

**Files:**
- Create: `server-health-pkg/lib/rules.sh`
- Create: `server-health-pkg/rules/10-platform.rules`
- Create: `server-health-pkg/rules/30-ras-pcie.rules`
- Create: `server-health-pkg/rules/40-storage.rules`
- Create: `server-health-pkg/rules/50-network.rules`
- Create: `server-health-pkg/rules/60-software.rules`
- Create: `server-health-pkg/tests/cases/test_rules.sh`

**Interfaces:**
- Consumes: `$FACTS_DIR/*.tsv`
- Produces:
  - `rules_run <rules_dir>`：输出 findings 到 `$WORK/findings.tsv`，列固定 11 列：`id \t status \t severity \t title \t actual \t expected \t evidence \t impact \t hint \t runbook \t source`
  - 规则行格式（10 列 `|` 分隔）：`id|status|severity|key|op|value|title|hint|runbook|impact`
  - 支持 `{inst}` 实例作用域与 `*` 通配；同 id 多行 = AND
  - `rules_summary`：输出 `PASS=n WARN=n FAIL=n INFO=n SKIP=n`

- [ ] **Step 1: 写失败用例**

```bash
testcase_inst_scope_only_bad_instance() {
  fact_reset
  fact_add nic 'nic.0000:01:00.0.driver' 'mlx5_core' 'raw/lspci.txt:1'
  fact_add nic 'nic.0000:01:00.0.netdev_count' '2' 'raw/x.txt:1'
  fact_add nic 'nic.0000:02:00.0.driver' 'mlx5_core' 'raw/lspci.txt:9'
  fact_add nic 'nic.0000:02:00.0.netdev_count' '0' 'raw/x.txt:9'
  rules_run "$SH_PKG_DIR/rules" --only 50-network
  assert_eq '1' "$(findings_count NET-003)" "只有坏的那个实例触发"
  assert_contains "$(findings_actual NET-003)" '0000:02:00.0' "证据指向坏实例"
}
testcase_missing_key_is_skip() {
  fact_reset
  printf 'NET-003|FAIL|P0|nic.{inst}.driver|eq|mlx5_core|t|h|r|i\n' > "$SH_TMP/r.rules"
  rules_run "$SH_TMP" --rules-file "$SH_TMP/r.rules"
  assert_eq 'SKIP' "$(findings_status NET-003)" "缺 key 退 SKIP 而不是 FAIL"
}
testcase_value_with_pipe_and_chinese() {
  fact_reset
  fact_add sw 'sw.journal_err.top' '中文 错误|含竖线' 'raw/j.txt:3'
  rules_run "$SH_PKG_DIR/rules" --only 60-software
  assert_eq 0 "$?"
}
```

夹具辅助函数 `findings_count` / `findings_status` / `findings_actual` 放在 `tests/lib/assert.sh`。

- [ ] **Step 2: 运行确认失败** → 

- [ ] **Step 3: 实现 `rules.sh`（awk 主体）**

解析模型：先按 id 分组；含 `{inst}` 的规则组，把该组内所有 key 用同一 `{inst}` 取值展开成实例集合，只对"实例在所有行上都命中"的实例产出 finding；单行 `*` 规则按通配聚合（`count_lt`/`count_gt` 用于计数类）。值比较时对 `actual` 做长度截断（≤200 字符）并替换 `\t`。规则文件里 `#` 开头为注释。

- [ ] **Step 4: 写 5 份规则文件**（每份 8–15 条，覆盖设计文档 §6 的判定项；`40-storage.rules` 含 85/90 两档，`50-network.rules` 含 NET-001..009，`10-platform.rules` 含 SYS-001..006 与 APP-001..005 中的系统类）

- [ ] **Step 5: 运行全部用例，确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: 声明式规则引擎与五份规则文件"
```

---

### Task 8: 报告层（summary / health.json / HTML / manifest / 两档包）

**Files:**
- Create: `server-health-pkg/lib/report.sh`
- Create: `server-health-pkg/share/report.tpl`
- Create: `server-health-pkg/tests/cases/test_report.sh`

**Interfaces:**
- Consumes: `$WORK/findings.tsv`、`$FACTS_DIR/*.tsv`、`$WORK/env.tsv`
- Produces:
  - `report_summary <out.txt>`：三段（总判定 / 关键 FAIL·WARN / 统计与资产）
  - `report_json <out.json>`：schema 见设计文档 §4.3
  - `report_html <out.html>`：读 `share/report.tpl` 做占位符替换（`{{TITLE}} {{META}} {{KPI}} {{FINDINGS}} {{FOOTER}}`）
  - `report_manifest <run_dir>` → `manifest.sha256`
  - `report_pack <run_dir>` → 内部 `tar.gz` + 对外 `summary.zip`（只含 FAIL/WARN 引用的 raw 文件）

- [ ] **Step 1: 写失败用例**

```bash
testcase_summary_three_sections() {
  seed_findings 'NET-008|FAIL|P0|Mellanox 高温致命|actual|expected|raw/dmesg-mlx5.txt:12-35|影响|hint|docs/runbook/NET-008.md|in-band'
  report_summary "$SH_TMP/s.txt"
  assert_contains "$(cat "$SH_TMP/s.txt")" '总判定' 
  assert_contains "$(cat "$SH_TMP/s.txt")" 'raw/dmesg-mlx5.txt:12-35' "证据路径进 summary"
  assert_contains "$(cat "$SH_TMP/s.txt")" '总判定：FAIL' 
}
testcase_json_valid_and_escaped() {
  seed_findings 'NET-008|FAIL|P0|中文"引号"|a\tb|x|raw/f.txt:1|i|h|r|in-band'
  report_json "$SH_TMP/h.json"
  assert_exit 0 python3 -c 'import json,sys;json.load(open(sys.argv[1]))' "$SH_TMP/h.json"
}
testcase_html_self_contained() {
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/f.txt:1|i|h|r|in-band'
  report_html "$SH_TMP/r.html"
  assert_eq 0 "$(grep -c 'https\?://' "$SH_TMP/r.html")" "无外链"
  assert_contains "$(cat "$SH_TMP/r.html")" 'NET-008'
}
testcase_pack_two_tiers_with_space_path() {
  local run="$SH_TMP/out dir/run1"; mkdir -p "$run/phase-pre/raw"; printf x > "$run/phase-pre/raw/dmesg-mlx5.txt"
  printf 'other\n' > "$run/phase-pre/raw/other.txt"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/dmesg-mlx5.txt:1-2|i|h|r|in-band'
  report_pack "$run"
  assert_eq 1 "$(tar tzf "$run"/*.tar.gz | grep -c 'raw/other.txt')" "内部包含全量 raw"
  assert_eq 1 "$(unzip -l "$run"/*summary.zip | grep -c 'dmesg-mlx5.txt')" "对外含被引用证据"
  assert_eq 0 "$(unzip -l "$run"/*summary.zip | grep -c 'other.txt')" "对外不含无关 raw"
}
```

（`python3` 仅用于测试断言 JSON 合法性，不进运行时。)

- [ ] **Step 2: 运行确认失败** → Step 3: 实现（`report_json` 手写 JSON，每个字符串过 `json_escape`；路径一律加引号处理空格）→

- [ ] **Step 4: 写 `share/report.tpl`**（内联 CSS，顶部 KPI 卡片，findings 表格按状态着色，极简内联 JS 筛选；无外链无外字体）

- [ ] **Step 5: 运行确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: 报告层与两档交付包"
```

---

### Task 9: 基线与 diff

**Files:**
- Create: `server-health-pkg/lib/baseline.sh`
- Create: `server-health-pkg/tests/cases/test_baseline.sh`
- Create: `server-health-pkg/tests/fixtures/baseline/{pre.json,post-regress.json}`

**Interfaces:**
- Produces:
  - `baseline_dir_resolve <out_dir>` → 按 `--baseline-dir` > `$BASELINE_DIR` > `<out>/_baseline/` > `<pkg>/../server-health-baseline/` > `./server-health-baseline/` 依次取第一个可写目录
  - `baseline_save <health.json> <dir>` → `<dir>/<machine_id>/<ts>.json` 并输出保存路径
  - `baseline_latest <dir> <machine_id>` → 最新基线路径
  - `baseline_diff <base.json> <target.json>` → stdout 文本 diff

- [ ] **Step 1: 写失败用例**

```bash
testcase_diff_detects_regression() {
  baseline_diff "$FIXTURES/baseline/pre.json" "$FIXTURES/baseline/post-regress.json" > "$SH_TMP/d.txt"
  assert_contains "$(cat "$SH_TMP/d.txt")" 'NET-005'          "状态退化被发现"
  assert_contains "$(cat "$SH_TMP/d.txt")" '温度上升'          "温度指标退化被发现"
  assert_contains "$(cat "$SH_TMP/d.txt")" '退化'              "明确标注退化"
}
testcase_baseline_dir_prefers_writable() {
  BASELINE_DIR=""
  local d; d=$(baseline_dir_resolve "$SH_TMP/out")
  assert_contains "$d" '_baseline' "默认落到 out 目录下"
}
```

- [ ] **Step 2: 运行确认失败** → Step 3: 实现（diff 只比归一化字段，按设计文档 §7.4；用 `findings` 的 id→status 映射与 `metrics` 数值比较，纯 awk）→ Step 4: 通过并提交

```bash
git add server-health-pkg && git commit -m "feat: 基线保存与前后差异对比"
```

---

### Task 10: 入口编排（菜单 / 子命令 / 快检-全量 / NEXT-STEPS）

**Files:**
- Modify: `server-health-pkg/health.sh`
- Create: `server-health-pkg/lib/live.sh`
- Create: `server-health-pkg/tests/cases/test_entry.sh`

**Interfaces:**
- Consumes: 全部 `collect_*`、`rules_run`、`report_*`、`baseline_*`、`detect_env`、`profile_load`
- Produces:
  - `cmd_snapshot [--phase pre|post] [--profile X] [--fast|--full] [--out DIR] [--baseline-dir DIR] [--machine-id ID]`
  - `cmd_diagnose --focus nic|storage|ras|gpu|software|bmc`
  - `cmd_diff --base P --target P`
  - `cmd_report [--in DIR]`
  - `cmd_bmc_only --bmc-url URL`
  - `cmd_verify_pre --snapshot-dir DIR`（0 完整 / 1 不完整并列出缺失项）
  - `run_round <fast|full>`：并行起各域采集 → 规则 → 报告
  - `write_next_steps <run_dir>`：生成 `NEXT-STEPS.txt` 与终端醒目块

- [ ] **Step 1: 写失败用例**

```bash
testcase_run_round_produces_artifacts() {
  PATH="$FIXTURES/net-four-down/bin:$FIXTURES/sw-apt-failed/bin:$PATH"
  SH_ROOT="$FIXTURES/net-four-down/root"
  cmd_snapshot --fast --out "$SH_TMP/out" --profile generic-linux >/dev/null 2>&1
  assert_file_exists "$(ls "$SH_TMP"/out/server-health-*/phase-pre/summary.txt)"
  assert_file_exists "$(ls "$SH_TMP"/out/server-health-*/phase-pre/health.json)"
  assert_contains "$(cat "$(ls "$SH_TMP"/out/server-health-*/phase-pre/NEXT-STEPS.txt)")" 'Collect-Bmc.ps1' "带外提醒必出"
  assert_file_exists "$(ls "$SH_TMP"/out/server-health-*/*.tar.gz)"
}
testcase_exit_code_fail() {
  seed_fail_facts; cmd_snapshot --fast --out "$SH_TMP/o2" >/dev/null 2>&1
  assert_eq 1 "$?" "有 FAIL 时退出码 1"
}
testcase_fast_then_full_keeps_history() {
  cmd_snapshot --fast --out "$SH_TMP/o3" >/dev/null 2>&1
  cmd_snapshot --full --out "$SH_TMP/o3" >/dev/null 2>&1
  assert_file_exists "$(ls "$SH_TMP"/o3/server-health-*/history/fast/health.json)"
}
testcase_verify_pre_missing_files() {
  cmd_verify_pre --snapshot-dir "$SH_TMP/empty" >/dev/null 2>&1
  assert_eq 1 "$?" "不完整返回 1"
}
```

- [ ] **Step 2: 运行确认失败** → Step 3: 实现 `health.sh` 编排与 `live.sh`（检测只读根、`--out` 不可写、`/tmp` 兜底并提示）→

- [ ] **Step 4: 实现菜单 9 项**（文案与设计文档 §5 完全一致，`read -r` 选号，非交互环境自动打印用法退出 2）→

- [ ] **Step 5: 运行确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: 入口编排、菜单与快检/全量流程"
```

---

### Task 11: Windows 带外采集（Collect-Bmc.ps1）

**Files:**
- Create: `server-health-pkg/windows/Collect-Bmc.ps1`
- Create: `server-health-pkg/tests/run-tests.ps1`

**Interfaces:**
- Produces: `bmc-fragment.json`，结构
  ```json
  {"schema_version":"1.0","run":{"machine_id":"","id_quality":"","mode":"bmc-only","source":"redfish"},
   "summary":{},"findings":[],"raw_refs":[]}
  ```
  以及 `raw-redfish/*.json` 原文
- 参数：`-BmcUrl` `-User` `-Password`（缺省交互）`-Out` `-Mode bmc-only|append` `-MaxRequests 40` `-TimeoutSec 5` `-SkipCertCheck`
- 判定 id 契约（供带外使用；与 `rules/60-software.rules` 同一口径，改需评审）：
  - `BMC-001` 带内 IPMI 不可用（INFO/P2，**仅带内产出**，本脚本不得使用该 id）
  - `BMC-002` 传感器非 ok（WARN/P2，两端）
  - `BMC-003` PSU 冗余 degraded 或单 PSU（WARN/P1；单 PSU 两端都 SKIP）
  - `BMC-004` SEL Critical（FAIL/P0，两端；分页未全量判 → SKIP）
  - `BMC-005` 带外采集降级（WARN/P2，**仅带外**）
  - `BMC-006` 带外资产缺失（WARN/P2，**仅带外**；带内恒 SKIP 兜底）

- [ ] **Step 1: 写失败用例（`tests/run-tests.ps1`）**

```powershell
Test-Case 'redfish mock 采集产出 fragment' {
  $out = Join-Path $env:TEMP 'sh-test-bmc'
  & "$PSScriptRoot/../windows/Collect-Bmc.ps1" -BmcUrl 'http://127.0.0.1:PORT/redfish/v1/' -MockFixture "$PSScriptRoot/fixtures/redfish-h620" -Out $out -SkipCertCheck
  $f = Get-Content (Join-Path $out 'bmc-fragment.json') -Raw | ConvertFrom-Json
  Assert-Equal 'redfish' $f.run.source '来源标注'
  Assert-True ($f.findings.id -contains 'BMC-002') '传感器异常被发现'
  Assert-True ($f.run.requests -le 40) '请求数受限'
}
Test-Case 'ipmitool 回退' { ... }
Test-Case '全部不可用时输出 SKIP 且退出 0' { ... }
```

`-MockFixture` 让脚本从本地目录读 JSON 而不发网络请求（测试专用开关，不影响现场）。

- [ ] **Step 2: 运行确认失败** — Run: `powershell -ExecutionPolicy Bypass -File server-health-pkg/tests/run-tests.ps1`
- [ ] **Step 3: 实现**（Redfish 只走 DMTF 标准路径；PS5.1 自签证书用 `ServerCertificateValidationCallback`；请求计数到 40 立即停止并记 `BMC-005`；`ipmitool.exe` 存在时用 `-I lanplus` 回退；都不行输出 `SKIP` 且退出 0）
- [ ] **Step 4: 运行确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: Windows 带外 BMC 采集脚本"
```

---

### Task 12: Windows 合并与对外报告（Merge-Health.ps1）

**Files:**
- Create: `server-health-pkg/windows/Merge-Health.ps1`
- Modify: `server-health-pkg/tests/run-tests.ps1`
- Create: `server-health-pkg/tests/fixtures/merge/{inband.json,bmc.json,inband-machineB.json}`

**Interfaces:**
- 参数：`-In <dir>` `-Out <dir>` `-Pair <a.json,b.json>` `-MachineId <id>`
- 产出：`health.json`（合并）、`summary.txt`、`report.html`、`server-health-merged-<id>-<ts>.zip`
- 合并规则：按 `machine_id` 分组；同 id 取最严重状态并写 `sources[]`；多机或 placeholder 多分片且未指定 `-Pair`/`-MachineId` → 报错退出 2

- [ ] **Step 1: 写失败用例**

```powershell
Test-Case '合并保留最严重状态并记录来源' { ... Assert-Equal 'FAIL' $f.status; Assert-True ($f.sources.Count -eq 2) }
Test-Case '多机未指定配对时报错退出2' { ... Assert-Equal 2 $LASTEXITCODE }
Test-Case '渲染 HTML 无外链且含 FAIL id' { ... Assert-Equal 0 ([regex]::Matches($html,'https?://').Count) }
Test-Case '脱敏：输出不含 password 值' { ... Assert-False ($html -match 'password=\S+') }
```

- [ ] **Step 2: 运行确认失败** → Step 3: 实现（`ConvertFrom-Json` 合并；HTML 复用 `share/report.tpl` 做占位符替换；`Compress-Archive` 打 zip）→

- [ ] **Step 4: 运行确认通过并提交**

```bash
git add server-health-pkg && git commit -m "feat: Windows 合并、HTML 渲染与对外包"
```

---

### Task 13: Live / WinPE / 脱敏 / verify-pre

**Files:**
- Modify: `server-health-pkg/lib/live.sh`
- Modify: `server-health-pkg/lib/common.sh`（`sanitize_text` 强化）
- Modify: `server-health-pkg/windows/Collect-Bmc.ps1`（WinPE 分支）
- Create: `server-health-pkg/tests/cases/test_live.sh`
- Create: `server-health-pkg/tests/cases/test_sanitize.sh`

**Interfaces:**
- Produces:
  - `live_detect` → 设 `SH_MODE=inband|live`；只读根或输出不可写时置 `live`
  - `live_resolve_out <requested>` → 可写路径（`requested` 不可写时提示并退 `/tmp`）
  - `sanitize_stream` → 从 stdin 过滤敏感行后输出
- WinPE 行为：`$PSVersionTable` 不可用 → 只用 `ipmitool.exe`；两者都不可用 → 打印手工清单，退出 0

- [ ] **Step 1: 写失败用例**

```bash
testcase_live_mode_when_root_readonly() {
  SH_ROOT="$FIXTURES/live/root"     # /proc/mounts 里 / 为 squashfs ro
  live_detect
  assert_eq 'live' "$SH_MODE" "识别 Live"
}
testcase_sanitize_blocks_credentials() {
  out=$(printf 'user=admin\npassword=Secret123\nAuthorization: Basic eHg=\n--private key--\n正常行\n' | sanitize_stream)
  assert_eq 0 "$(printf '%s' "$out" | grep -ci 'secret123\|basic eHg')" "凭据被清除"
  assert_contains "$out" '正常行'
}
```

- [ ] **Step 2: 运行确认失败** → Step 3: 实现 → Step 4: 通过并提交

```bash
git add server-health-pkg && git commit -m "feat: Live/WinPE 模式与凭据脱敏"
```

---

### Task 14: 夹具回归 15 例

**Files:**
- Create: `server-health-pkg/tests/cases/test_scenarios.sh`
- Create: `server-health-pkg/tests/fixtures/scenario-*/**`（12 组）
- Create: `server-health-pkg/tests/expectations/*.expected`

**Interfaces:**
- Consumes: 全部采集器与规则；夹具形态 = `bin/` 假命令 + `root/` 假 `/sys` `/proc` `/etc`
- Produces: 每个场景一个断言，验证 findings id/status 与退出码

- [ ] **Step 1–2: 写 15 个场景用例并确认失败**

覆盖设计文档 §11.1 的 15 项：旧内核无 15b3、高温 fatal、驱动绑定无网口、四口全 DOWN、光模块 RX 低、HBA vermagic 不符、Secure Boot 开、缺工具、非 root、正常机、白牌占位、裸机空、Kylin/rpm、四口坏一口、两档包。

- [ ] **Step 3: 补齐夹具直到全部用例通过** — Run: `wsl bash server-health-pkg/tests/run-tests.sh` → Expected: `PASS 15 / FAIL 0`

- [ ] **Step 4: 提交**

```bash
git add server-health-pkg && git commit -m "test: 15 组现场场景夹具回归"
```

---

### Task 15: 打包与文档

**Files:**
- Create: `server-health-pkg/pack.ps1`
- Create: `server-health-pkg/docs/README.md`
- Create: `server-health-pkg/docs/operation-manual.md`
- Create: `server-health-pkg/docs/runbook/*.md`（8 篇）
- Create: `server-health-pkg/docs/win-usage.md`

**Interfaces:**
- `pack.ps1`：读 `VERSION`，产出 `dist/server-health-pkg.zip` 与 `dist/server-health-pkg-vX.Y.Z.zip`，两者内容一致（排除 `tests/`、`dist/`、`docs/runbook` 保留）

- [ ] **Step 1: 写打包脚本并跑一次** — Run: `powershell -ExecutionPolicy Bypass -File server-health-pkg/pack.ps1` → Expected: 两个 zip 生成，`unzip -l` 内容一致

- [ ] **Step 2: 写文档**（README 含 5 分钟上手与两平台流程；operation-manual 含 U 盘 Live 与 WinPE 两条路径；runbook 覆盖 NET-001/003/005/006/008/009、STO-001/002、SYS-004、PCI-003）

- [ ] **Step 3: 包内容核对** — 断言包内无 `server-health-out/`、无 `*.json` 运行数据、无本机绝对路径：`unzip -l dist/*.zip | grep -c 'server-health-out\|/Users/\|C:\\'` → Expected `0`

- [ ] **Step 4: 提交**

```bash
git add server-health-pkg && git commit -m "docs: 巡检包打包脚本与使用手册"
```

---

## 执行顺序与并行批次

**串行前置**：Task 1 → Task 2（契约冻结：`fact_add` 签名、env keys、`run_cmd`/`read_sys` 行为）。

**第一批并行**（互不依赖，只需 Task 1/2 的契约）：Task 3、Task 4、Task 5、Task 6、Task 8、Task 9。

**第二批并行**：Task 7（依赖 3–6 的 fact key 命名，靠夹具联调）、Task 11、Task 12（依赖 §4.2 finding 结构）、Task 13。

**收口**：Task 10（依赖 3–9 全部）、Task 14（依赖 7/10）、Task 15（全绿后）。

**末尾整支复查**：全量回归 + 包内容核对 + 真机快检一次。

---

## 自检结论

- 规格覆盖：设计文档 §3.3 的 24 个文件全部落到任务；§6 六层采集 → Task 3–6；§7 判定/退出码/产物 → Task 7/8/10；§8 双平台 → Task 11/12/13；§9 安全 → Task 1/8/13；§10 Profile → Task 2；§11 验收 → Task 14/15。
- 未覆盖并已知延后（明确不在首版）：压测模块、Prometheus/Zabbix、厂商私有 SEL 解码、GPU 深采（仅 lspci + 驱动判定）。
- Review Focus 5 项均已挂测试：CRLF→Task 1 Step 3；特殊字符→Task 1 Step 1 + Task 7 Step 1；同 key 多行→Task 1 Step 2 + Task 7 Step 1；路径含空格→Task 8 Step 1；非零退出码→Task 1 Step 1 + Task 7 Step 1。
