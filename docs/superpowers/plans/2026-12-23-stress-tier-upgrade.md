# 压测档位升级与磁盘引擎双轨 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 `offline-stress-pkg` 中新增 soak（24/48/72h）与 extreme 两个测试档位、PSI 饱和采集、preflight 前置体检、内存硬闸门、导出完整性校验、hdd 日志按盘命名与报告扩展，同时让现有 `full`/`all` 的默认参数、时长与判定口径零变化。

**Architecture:** 只做"追加式"改造：新能力通过新参数（默认值等于旧行为）与新档位（新菜单项/新子命令）暴露；monitor.csv 只在末尾追加列；判定按批次 `run-config.txt` 的 `档位:` 字段分叉（旧档位走原判定路径）；磁盘压测引入 fio 作为可选引擎，默认仍 classic，fio 缺失或冒烟失败自动回落。

**Tech Stack:** bash（目标 Kylin V10 SP3 / el8 系）、awk、Windows Git Bash 做回归、PowerShell 5.1 做打包与门禁、可选 fio（离线 rpm）。

**Spec:** `docs/superpowers/specs/2026-12-23-stress-tier-upgrade-design.md`

## Global Constraints

- 现有菜单 1–10 的编号与文案逐字不变；`full` 默认 10h、朋友规则推导公式、`FULL_CPU/FULL_VM/FULL_VMBYTES` 覆盖语义不变。
- 显式 `--vm-bytes` 默认"原样保留、只告警不裁剪"（即 `--mem-guard warn`）。
- monitor.csv 前 9 列与每盘吞吐列的**位置与含义不变**；PSI 只能追加在**最末尾**。
- 新增外部命令一律走接缝环境变量：`PSI_ROOT`（默认 `/proc/pressure`）、`FIO_BIN`（默认 `fio`）；沿用既有 `LSCPU_BIN/NPROC_BIN/DMI_BIN/LSBLK_BIN/FINDMNT_BIN/DMESG_BIN` 风格。
- 旧档位（`all/full/hdd/cpu/mem/sysdisk`）判定阈值与结论取值完全沿用现状；`通过（有条件）` 只在新档位出现。
- `.worktrees/**`、`test-souce-data/**` 只读；不 commit、不推送（除非用户明确要求）。
- 包内不得写入真实口令/密钥/本机数据；dev 测试脚本放 `tools/dev/stress/`，**不进交付包**。
- 版本递增到 `1.7.0`，产出 `offline-stress-pkg.zip` 与 `offline-stress-pkg-v1.7.0.zip`（内容一致），旧 zip 保留。
- 所有脚本改动必须通过 `bash -n`；每个任务结束前跑本任务的测试，最后统一跑全量。

## Review Focus

1. **PSI 在缺少 `/proc/pressure` 的内核上**（麒麟最小化可能裁剪 PSI）：期望写 `NA` 且报告照常生成、退出码不变，而不是脚本报错或整列错位。
2. **fio 二进制存在但跑不动**（缺库、控制器不支持 libaio、权限不足）：期望该盘自动回落 classic 并在 run-config/报告写明原因，批次不失败。
3. **旧批次数据（无 PSI 列、无档位字段、旧日志名）出报告**：期望走 legacy 分支，判定与旧版逐字一致，不出现 `通过（有条件）`。
4. **`soak --hours 48` 与 `--timeout 10h` 同时给出**：期望报错退出 1，绝不静默只跑 10h。
5. **磁盘日志名带设备名后**（`error-HDD01-sdb.log`）：期望既有 `error-HDD*.log` 通配、summary 计数、ENOSPC 判定全部继续命中，不出现"错误数为 0 但实际有错"。

---

### Task 0: 建立 dev 侧 mock 回归骨架

**Files:**
- Create: `tools/dev/stress/tests/run-all.sh`
- Create: `tools/dev/stress/tests/lib/mock.sh`
- Create: `tools/dev/stress/tests/test-harness.sh`

**Interfaces:**
- Consumes: 无
- Produces: `mock_init <用例名>`（创建 `$TMP/<用例名>/bin` 与 `work`，导出 `TMP`、`BIN`；用例结束后 `mock_cleanup`）；`mock_cmd <名字> <脚本体>`（在 `$BIN` 写可执行假件并 chmod +x）；`assert_eq <实际> <期望> <消息>`、`assert_contains <大文本> <子串> <消息>`、`assert_rc <实际码> <期望码> <消息>`；`run-all.sh` 返回 0 表示全绿。

- [ ] **Step 1: 写失败用例** `test-harness.sh`

```bash
#!/bin/bash
source "$(dirname "$0")/lib/mock.sh"
mock_init harness
mock_cmd fake-echo '#!/bin/bash
echo hello-from-mock'
out=$("$BIN/fake-echo")
assert_eq "$out" "hello-from-mock" "mock 假件应可执行并输出"
rc=0; ( exit 3 ) || rc=$?
assert_rc "$rc" 3 "assert_rc 应能捕获非零退出"
assert_contains "abc-def" "cd-" "assert_contains 子串命中"
mock_cleanup
echo "PASS test-harness"
```

- [ ] **Step 2: 跑一次确认失败**

Run: `bash tools/dev/stress/tests/run-all.sh`
Expected: 失败并提示 `No such file or directory`（`lib/mock.sh` 不存在）

- [ ] **Step 3: 实现 `lib/mock.sh` 与 `run-all.sh`**

`lib/mock.sh`：`mock_init` 用 `mktemp -d` 建 `$TMP/<name>`，`BIN=$TMP/<name>/bin`、`work=$TMP/<name>/work` 并 `export`；`mock_cmd` 写文件 + `chmod +x`；三个断言函数失败时 `echo "FAIL: <消息>（实际=<实际> 期望=<期望>）" >&2; exit 1`；`mock_cleanup` 删临时目录。
`run-all.sh`：遍历同目录 `test-*.sh`（按名排序）逐个 `bash` 执行，任一非 0 则汇总失败列表并退出 1，全绿则 `echo "ALL PASS"` 退出 0；开头先对 `offline-stress-pkg/*.sh` 与 `tools/dev/stress/tests/*.sh` 跑 `bash -n`。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/run-all.sh`
Expected: 输出 `PASS test-harness` 与 `ALL PASS`，退出码 0

- [ ] **Step 5: 提交（用户未要求则跳过 commit，仅报告）**

---

### Task 1: PSI 饱和采集（monitor.csv 追加 9 列）

**Files:**
- Modify: `offline-stress-pkg/stress-lib-common.sh`（在文件末尾新增 PSI 函数区）
- Modify: `offline-stress-pkg/stress-lib-monitor.sh:116-121`（表头）、`:192`（数据行）
- Test: `tools/dev/stress/tests/test-psi.sh`

**Interfaces:**
- Consumes: 无
- Produces:
  - `PSI_ROOT`（默认 `/proc/pressure`）
  - `psi_available()` → stdout `1`/`0`，恒返回 0
  - `psi_header()` → stdout `psi_cpu_some_avg10,psi_cpu_full_avg10,psi_cpu_some_avg300,psi_mem_some_avg10,psi_mem_full_avg10,psi_mem_some_avg300,psi_io_some_avg10,psi_io_full_avg10,psi_io_some_avg300`（无前导逗号）
  - `psi_row()` → stdout 9 个值（逗号分隔、无前导逗号；某文件缺失时该文件对应 3 列为 `NA`）
  - monitor 首轮写 `$dir/psi.txt`，内容 `available` 或 `unavailable`

- [ ] **Step 1: 写失败用例** `test-psi.sh`

```bash
source "$(dirname "$0")/lib/mock.sh"
mock_init psi
mkdir -p "$TMP/psi/pressure"
cat > "$TMP/psi/pressure/cpu" <<'EOF'
some avg10=12.34 avg60=5.00 avg300=1.50 total=100
full avg10=0.00 avg60=0.00 avg300=0.00 total=0
EOF
cat > "$TMP/psi/pressure/memory" <<'EOF'
some avg10=45.67 avg60=20.00 avg300=8.00 total=200
full avg10=3.21 avg60=1.00 avg300=0.40 total=20
EOF
# 故意不给 io 文件，验证按文件降级为 NA
source "$PKG/stress-lib-common.sh"
PSI_ROOT="$TMP/psi/pressure"
assert_eq "$(psi_available)" "1" "有 cpu/memory 时应判可用"
assert_eq "$(psi_row)" "12.34,0.00,1.50,45.67,3.21,8.00,NA,NA,NA" "9 列取值与 NA 降级"
PSI_ROOT="$TMP/psi/none"
assert_eq "$(psi_available)" "0" "不存在时应判不可用"
assert_eq "$(psi_row)" "NA,NA,NA,NA,NA,NA,NA,NA,NA" "全部 NA"
assert_eq "$(psi_header | awk -F, '{print NF}')" "9" "表头必须 9 列"
mock_cleanup
echo "PASS test-psi"
```

（`PKG` 由 `mock.sh` 统一导出为 `offline-stress-pkg` 绝对路径。）

- [ ] **Step 2: 跑一次确认失败**

Run: `bash tools/dev/stress/tests/test-psi.sh`
Expected: FAIL，`psi_available: command not found`

- [ ] **Step 3: 实现 PSI 函数并在 monitor 中接线**

`psi_get <kind> <some|full> <avg10|avg300>`：`awk -v k="$2" '$1==k {for(i=2;i<=NF;i++){split($i,a,"="); if(a[1]=="'"$3"'") print a[2]}}' "$PSI_ROOT/$1"`，取不到输出 `NA`。
`psi_available`：`cpu` 与 `memory` 两个文件**都可读**才输出 `1`（io 缺失不影响"可用"，该 3 列写 NA）。
`psi_row`：按表头顺序 9 次调用 `psi_get` 用逗号连接；`psi_get` 结果为空时补 `NA`。
monitor 改动：表头 `hdr="${hdr},$(psi_header)"`；数据行 `echo "$ts,...,$io${dev_suffix},$(psi_row)" >> "$csv"`；表头写完后立刻 `if [ "$(psi_available)" = "1" ]; then echo available > "$dir/psi.txt"; else echo unavailable > "$dir/psi.txt"; fi`。
**不得**改动前 9 列与 `${dev_suffix}` 的拼接顺序。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/test-psi.sh` → `PASS test-psi`
Run: `bash tools/dev/stress/tests/test-psi.sh` 另加一条断言：用 mock `/proc/pressure` 与 mock `devices.txt` 跑一次 `monitor-loop` 的一轮采样（`MONITOR_INTERVAL` 极小 + 提前 `TERM`），断言表头倒数 9 个字段名等于 `psi_header` 输出、数据行 `NF` 等于表头 `NF`。

- [ ] **Step 5: 确认旧解析不破**

Run: `bash -n offline-stress-pkg/stress-lib-monitor.sh` 与 `bash tools/dev/stress/tests/run-all.sh`
Expected: 全绿

---

### Task 2: `preflight.sh` 前置体检

**Files:**
- Create: `offline-stress-pkg/preflight.sh`
- Test: `tools/dev/stress/tests/test-preflight.sh`

**Interfaces:**
- Consumes: `stress-lib-common.sh`（`mem_total_mb`、`logical_cpus`、`detect_cpu_model`）、`stress-lib-devices.sh`（设备清单函数）、`PSI_ROOT`、`FIO_BIN`
- Produces: `bash preflight.sh [--out <文件>] [--type <tier>] [--timeout <T>] [--dirs "<列表>"]`；stdout 打印同一份内容；`--out` 写文件；退出码恒 0（除非 `--strict-exit` 且内存超限 → 1）

- [ ] **Step 1: 写失败用例**

断言四项：
1. `preflight.sh --out "$TMP/pf.txt"` 后文件存在且包含 6 个段落标题：`## 磁盘清单`、`## 内存上限`、`## 工具版本`、`## dmesg 与内核证据`、`## swap`、`## 结果空间估算`；
2. mock 的 `lsblk` 返回一块 `sdb 480G sata` 与一块 `sdc 58G usb`（`TRAN=usb`）→ 输出中 `sdb` 行结论为 `可测`，`sdc` 行结论含 `跳过` 且原因含 `U盘/可移动`；
3. `FIO_BIN=/nonexistent/fio` 时 `## 工具版本` 段含 `fio 未安装（将回落 classic）`；
4. `--type soak` 且 mock `MemTotal=399000000kB`（约 380G）、计划 208G > 上限 182G 时，输出含 `超限` 与 `strict` 裁剪建议；退出码仍为 0。

- [ ] **Step 2: 跑一次确认失败**（脚本不存在）

- [ ] **Step 3: 实现 `preflight.sh`**

结构：`set -u` + 引入 `stress-lib-common.sh`/`stress-lib-devices.sh`（缺失则 `echo "缺少模块..."; exit 1`）；`emit()` 同时 `echo` 与追加到输出缓冲（用临时文件 `$_buf`，最后 `cat` 打印并按 `--out` 落地），保证 stdout 与文件一致。
磁盘清单复用 `disk-mount.sh` 的候选盘判定（U 盘四规则、系统盘判定），每行格式：`设备  容量  总线  U盘/可移动  文件系统  结论`；结论只能是 `可测` 或 `跳过（<原因>）`，原因取自 `{U盘/可移动, 系统盘, 无文件系统且未启用重建, 容量不足 10G, LVM 无可用 LV}`。
内存段：MemTotal、DIMM 根数与单条容量、三道 cap、`内存分配上限:`、计划值与是否超限。
`## 结果空间估算`：`预计行数 = 时长秒 / MONITOR_INTERVAL`，`预计体积 = 行数 × (200 + 40×盘数) 字节`，与 `/root` 可用空间比较，不足时建议 `--monitor-interval 60`。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/test-preflight.sh` → `PASS test-preflight`

---

### Task 3: `export-data.sh` 导出完整性校验

**Files:**
- Create: `offline-stress-pkg/export-data.sh`
- Test: `tools/dev/stress/tests/test-export.sh`

**Interfaces:**
- Consumes: `stress-lib-common.sh`（`parse_size_mb`）、`stress-lib-report.sh` 的 `rp_field` 不引入（避免副作用），自行用 `grep '^字段:' | cut -d' ' -f2-` 读取 `run-config.txt`
- Produces: `bash export-data.sh [--force] [--out <tar.gz>] [<批次目录>]`；退出码 `0`=已打包、`1`=校验失败未打包、`2`=参数错误

- [ ] **Step 1: 写失败用例**（5 个不完整场景各一条）

构造最小批次目录（`run-config.txt` 含 `超时: 10h` 与 `开始时间: 2026-12-23 10:00:00`、`monitor.csv` 表头+数据行、`status.txt`、每个任务 `*.exitcode`、`summary.txt`），断言：
1. 完整批次 → rc 0 且 tar.gz 存在且 `tar tzf` 含 `monitor.csv`；
2. `status.txt` 内容为 `RUNNING` → rc 1，stdout 含 `仍在中途`；
3. 删掉某个 `*.exitcode` → rc 1，stdout 含 `缺 exitcode`；
4. `monitor.csv` 只有 5 行数据 → rc 1，stdout 含 `采样不足`；
5. 删掉 `summary.txt` → rc 1，stdout 含 `缺 summary.txt`；
6. 场景 2 加 `--force` → rc 0 且 stdout 含 `强制打包`。

- [ ] **Step 2: 跑一次确认失败**

- [ ] **Step 3: 实现 `export-data.sh`**

校验函数 `check_batch <目录>` 逐任务返回问题行；`--force` 时打印 `强制打包（以下问题未解决）` 后继续。计划时长从 `run-config.txt` 的 `超时:` 解析（`10h/30m/90s`），`monitor.csv` 数据行数下限取 `max(10, 计划行数×0.9)`。打包用 `tar czf`，输出默认 `./stress-test-<批次名>.tar.gz`。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/test-export.sh` → `PASS test-export`

---

### Task 4: 报告扩展（判定分叉、PSI/趋势/引擎/体检章节、文件名）

**Files:**
- Modify: `offline-stress-pkg/stress-lib-report.sh`（新增函数区 + 判定分支 `rp_judge` 附近 + 文件名生成处）
- Test: `tools/dev/stress/tests/test-report-tier.sh`

**Interfaces:**
- Consumes: monitor.csv 的 `psi_*` 列（Task 1）、`$dir/psi.txt`、`preflight.txt`（Task 2）、`run-config.txt` 的 `档位:` 与 `磁盘引擎:`（Task 6 写入）
- Produces:
  - `rp_tier <run-config>` → `legacy`|`soak`|`extreme`（缺 `档位:` 或值非后两者 → `legacy`）
  - `rp_psi_agg <monitor.csv>` → 一行：`ok:<0|1> some_med:<x> some_ge50:<pct> full_max:<x> full_gt0:<pct>`
  - `rp_trend <monitor.csv> <列号> <桶数>` → 一行：`mean:<x> slope_ratio:<x> buckets:<n>`
  - `rp_verdict_tier` → `pass`|`conditional`|`fail_func`|`fail_pressure`|`fail_trend`

- [ ] **Step 1: 写失败用例**（用构造 CSV，不依赖真实压测）

1. 构造 `monitor.csv`：表头含 PSI 9 列，200 行，`psi_cpu_some_avg10` 恒 80、`psi_mem_full_avg10` 前 100 行 0、后 100 行 5 → 断言 `rp_psi_agg` 输出 `ok:1`、`some_med:80`、`some_ge50:100`、`full_gt0:50`；
2. 构造 `mem_avail` 从 100000 线性降到 90000 的 240 行 CSV → `rp_trend <csv> <mem_avail 列号> 12` 的 `slope_ratio` 约为 `-10`（容差 ±1）；
3. 旧批次（无 PSI 列、无 `档位:`）→ `rp_tier` 输出 `legacy`，`rp_psi_agg` 输出 `ok:0`；
4. `档位: soak` + 无错误 + 带宽衰减 12%（阈值 10%，1.5 倍内）+ `mem_avail` 最低 20% → `rp_verdict_tier` 输出 `conditional`；
5. `档位: soak` + `mem_avail` 最低 8% → 输出 `fail_trend`；
6. 同一批次文件名生成结果包含 `hostname` 与 SN 后 8 位（用 `--hostname`/`--sn` 接缝或 mock `hostname`+`dmidecode` 注入）。

- [ ] **Step 2: 跑一次确认失败**

- [ ] **Step 3: 实现**

- `rp_tier`：`grep -m1 '^档位:' "$1" | cut -d' ' -f2-`，白名单 `soak|extreme`，其它/空 → `legacy`。
- `rp_psi_agg`：按表头定位列号（`awk -F, 'NR==1{for(i=1;i<=NF;i++) if($i=="psi_cpu_some_avg10") c=i; ...}'`），`NA` 不计入分母；无列或全 `NA` → `ok:0`。
- `rp_trend`：awk 先算桶均值，再对桶序列做最小二乘（`Σ(x-x̄)(y-ȳ)/Σ(x-x̄)²`），`slope_ratio = slope × (桶数-1) / 首桶均值 × 100`，保留 1 位小数。
- 判定分叉：`rp_judge` 末尾 `case "$(rp_tier ...)" in legacy) 走原分支（一行不改） ;; soak|extreme) 调 rp_verdict_tier ;; esac`。
- 新章节只在 `legacy` 之外的批次输出；`legacy` 批次最多输出一行 `资源饱和：未采集（旧档位）`。
- 文件名：`服务器综合压力测试报告-<hostname>-<SN后8位>-<YYYYMMDD>.md`；取值接缝 `HOSTNAME_BIN`（默认 `hostname`）、SN 从 `info-before.txt` 的 `dmidecode -t 1` 段解析 `Serial Number:` 后取末 8 位，取不到写 `unknown`。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/test-report-tier.sh` → `PASS test-report-tier`

- [ ] **Step 5: 回归旧口径**

Run: 用 Task 9 的既有样例批次（构造的 legacy 批次）出报告，断言结论行与改动前的字符串完全一致（把期望字符串硬编码在测试里）。

---

### Task 5: fio 离线依赖打包（可选组件）

**Files:**
- Modify: `offline-stress-pkg/install.sh:24-45`（`RPM_LIST` 增加 fio 组）
- Create: `offline-stress-pkg/rpms/fio-3.19-4.el8.x86_64.rpm`、`...aarch64.rpm` 及其依赖 rpm（两个架构）
- Create: `tools/dev/stress/fetch-fio-rpms.ps1`（下载 + 计算 SHA256 + 打印登记行）

**Interfaces:**
- Consumes: 无
- Produces: `install.sh` 中 fio 组的 6 个字段 `路径|SHA256|包名|判定命令|判定版本|必需0`，**必需位一律 `0`**

- [ ] **Step 1: 写下载脚本并执行**

`fetch-fio-rpms.ps1`：以 `https://mirrors.aliyun.com/almalinux/8.10/{AppStream,BaseOS}/<arch>/os/repodata/repomd.xml` 为源，解析 primary.xml.gz，从 `fio` 出发按 soname 闭包递归解析依赖（映射 `libaio→libaio`、`libibverbs→libibverbs`、`librdmacm→librdmacm`、`libnuma→numactl-libs`、`libpmem→libpmem`、`libpmemblk→libpmemblk`、`librados→librados2`、`librbd→librbd1`、`libnl-3/libnl-route-3→libnl3`、`libceph-common→ceph-common`、`libboost_*→boost-*`、`libndctl→ndctl-libs`、`libdaxctl→daxctl-libs`、`libstdc++→libstdc++`、`libresolv/libm/libc/libdl/libpthread/librt→glibc`），**跳过基础包**（`glibc/bash/zlib/openssl-libs/libgcc/libuuid/libblkid/coreutils/platform-python/krb5-libs/systemd-libs`）与 `*.src.rpm`；按 `<name>-<ver>-<rel>.el8.<arch>.rpm` 落地到 `offline-stress-pkg/rpms/`，同名已存在则跳过；最后输出每包 `包名 SHA256 文件名` 三列。
解析时**必须按 `<arch>` 精确匹配**同架构包（避免取到 i686）。

- [ ] **Step 2: 执行并核对**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev/stress/fetch-fio-rpms.ps1 -Arch x86_64`
Run: 同命令 `-Arch aarch64`
Expected: `rpms/` 新增 fio 及其依赖（每架构 10–25 个），脚本末尾打印每包 SHA256；`Get-ChildItem rpms` 中 `fio-*.rpm` 两架构各一份。

- [ ] **Step 3: 在 `install.sh` 登记**

按现有 `RPM_LIST` 格式追加，fio 组 6 字段为 `rpms/<文件名>|<SHA256>|fio|fio|3.19|0`，依赖库组为 `...|<SHA256>|<包名>|rpm -q <包名>||0`。`install.sh` 的安装顺序必须**先依赖库、后 fio**。
注意：`install.sh` 现在把"可用性判定命令"当命令执行，库的判定用 `rpm` 需要额外参数，实现时若现有循环不支持多词命令，则改为新增 `RPM_DEPS=(...)` 数组 + 独立循环，**不改动原有必需/可选语义**。

- [ ] **Step 4: 校验**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\check-shell.ps1`
Expected: `bash -n` 全通过
Run: `bash -n offline-stress-pkg/install.sh`
Expected: 无输出
断言：`install.sh` 中 fio 组必需位为 `0`（`grep -c '|fio|.*|0$'` ≥1），且依赖库先于 fio 出现（行号比较）。

---

### Task 6: 磁盘引擎双轨 + hdd 日志按盘命名 + `--tier`

**Files:**
- Modify: `offline-stress-pkg/stress-lib-devices.sh`（新增 `dev_for_mount`）
- Modify: `offline-stress-pkg/stress-lib-commands.sh:640-659`（hdd 启动段）、`:513-530`（`stress_args` 拼装前置的参数解析区）、run-config 写入处
- Test: `tools/dev/stress/tests/test-disk-engine.sh`

**Interfaces:**
- Consumes: `stress-lib-common.sh`、`PSI_ROOT` 无关；`FIO_BIN`（默认 `fio`）
- Produces:
  - `dev_for_mount <挂载点>` → 整盘设备名（如 `sdb`），取不到输出空串
  - 新参数 `--disk-engine classic|fio`（默认 `classic`）、`--tier <name>`
  - run-config 新增两行：`档位: <name>`、`磁盘引擎: <classic|fio|fio->classic（<原因>）>`
  - 日志名：`stress-HDD<nn>-<dev>.log`、`error-HDD<nn>-<dev>.log`、`stress-HDD<nn>-<dev>.exitcode`；`dev` 取不到时退回旧名 `stress-HDD<nn>.log`
  - `fio_smoke <结果目录> <挂载点> <设备名>` → rc 0/1，日志写 `<结果目录>/fio-smoke-<dev>.log`
  - `fio_start <结果目录> <挂载点> <nn> <dev> <文件总量> <时长>` → 生成 `<结果目录>/fio-HDD<nn>-<dev>.fio`，后台运行，stdout→`stress-HDD<nn>-<dev>.log`、stderr→`error-HDD<nn>-<dev>.log`、退出码→`stress-HDD<nn>-<dev>.exitcode`

- [ ] **Step 1: 写失败用例**

1. mock `stress` 与 mock `fio`（记录 argv 到 `$TMP/argv.txt` 后 `exit 0`），mock `devices.txt` 两行（`/mnt/HDD01 sdb`、`/mnt/HDD02 sdc`）→ 跑 `start hdd --timeout 1s --dirs "/mnt/HDD01 /mnt/HDD02"`，`sleep` 到结束，断言生成 `stress-HDD01-sdb.log` 与 `stress-HDD02-sdc.log`（**不再有两个 HDD01**）；
2. 断言 `error-HDD01-sdb.exitcode` 内容为 `0`；
3. `--disk-engine fio` + mock fio 冒烟成功 → 断言存在 `fio-HDD01-sdb.fio` 且 run-config 含 `磁盘引擎: fio`；
4. `--disk-engine fio` + mock fio 冒烟失败（`exit 1`）→ 断言 run-config 含 `fio->classic` 且由 mock `stress` 接管（`$TMP/argv.txt` 含 `--hdd`）；
5. `FIO_BIN=/nonexistent/fio` + `--disk-engine fio` → 断言 run-config 含 `fio->classic（fio 未安装）` 且 rc 仍 0；
6. `--tier soak` → 断言 run-config 含 `档位: soak`；不带 `--tier` → 断言**不含** `档位:` 行；
7. 旧 glob 兼容：`ls error-HDD*.log` 能命中新名；
8. `dev_for_mount /mnt/HDD02` 输出 `sdc`；不存在的挂载点输出空串。

- [ ] **Step 2: 跑一次确认失败**

- [ ] **Step 3: 实现**

- `dev_for_mount`：从 `devices.txt` 逐行匹配挂载点字段，输出同一行的整盘名（`/sys/block` 下存在的 token），多候选取第一个。
- 日志名：`local suffix=""; local dv; dv=$(dev_for_mount "$d"); [ -n "$dv" ] && suffix="-$dv"`，然后 `stress-HDD${num}${suffix}.log`。
- fio job 模板（固定四段，`direct=1`、`ioengine=libaio`、`group_reporting=1`）：顺序写 `bs=1M iodepth=16 numjobs=2`、顺序读 `bs=1M`、随机读 `bs=4k iodepth=32`、随机写 `bs=4k iodepth=32`；`size=<文件总量>/numjobs`；总 `runtime=<时长>` 按 40/25/20/15 比例分配四段。
- `fio_smoke`：`runtime=10`、`size=64M`、`rw=write`，rc 判定 + 解析输出中 `bw=` 是否 >0（用 `grep -q 'bw=' ` 且非 `bw=0`）。
- run-config：在现有 `开始时间:` 行之后追加 `档位:`（仅当 `--tier` 非空）与 `磁盘引擎:`。
- **不得**改动 `--hdd-bytes`、`--dirs`、`--sysdisk` 的既有语义与 combo 的 `stress_args` 拼装。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/test-disk-engine.sh` → `PASS test-disk-engine`

- [ ] **Step 5: 回归 combo 默认路径**

断言不带 `--disk-engine` 时 `stress-ng`/`stress` 的 argv 与改动前逐字一致（把期望 argv 硬编码），且日志名带回退兼容。

---

### Task 7: 内存硬闸门 `--mem-guard`

**Files:**
- Modify: `offline-stress-pkg/stress-lib-commands.sh:346-415`（显式与自动两条分支）
- Test: `tools/dev/stress/tests/test-mem-guard.sh`

**Interfaces:**
- Consumes: Task 6 的参数解析区
- Produces: `--mem-guard warn|strict|off`（默认 `warn`）；`mem_gate <per_mb> <vm> <cap_mb>` → stdout 裁剪后的 `per_mb`（`cap_mb` 为空或 `<=0` 时原样返回）；`strict` 且降至 1G 仍超 → 打印原文案并 `exit 1`

- [ ] **Step 1: 写失败用例**

1. `mem_gate 26624 8 186368`（8×26G=208G，上限 182G）→ 输出 `23040`（8×22.5G 取整到 GiB → 期望 `22528`=22G，测试按"逐 GiB 下调到 ≤上限"断言 `per_mb*vm <= cap_mb` 且 `(per_mb+1024)*vm > cap_mb`）；
2. `mem_gate 1024 8 1024` → 输出 `1024`；
3. 显式 `--vm-bytes 26G --vm 8 --mem-guard warn`（mock `MemTotal` 使上限 182G）→ run-config/stdout 含 `内存硬闸门：超限仅告警`，`命令: stress --vm 8 --vm-bytes 26G`（**不裁剪**）；
4. 同参数改 `--mem-guard strict` → stdout 含 `已按内存硬闸门裁剪：8×26G → 8×22G`，且落盘 `run-config.txt` 的 `vm-bytes` 为 `22G`；
5. `--mem-guard off` → 无任何超限文案；
6. 不带 `--mem-guard` → 行为与 v1.6.5 完全一致（`warn`）。

- [ ] **Step 2: 跑一次确认失败**

- [ ] **Step 3: 实现**

在参数解析区加 `--mem-guard`；显式 `--vm-bytes` 分支保留原值，随后调用 `mem_gate`，仅当 `MEM_GUARD=strict` 时用返回值替换 `vm_bytes_opt`；自动推导分支把现有 while 循环替换为 `mem_gate` 调用（行为等价，保留原裁剪文案与 `log_op mem-clamp`）。`strict` 下的新文案固定为：`已按内存硬闸门裁剪：${vm_opt}×${old}G → ${vm_opt}×${new}G（上限 ${cap_g}G）`。
另加一条（对应设计 §11.1 D1）：当 `DISK_ENGINE=fio` 时，`cap_disk_mb` 计算里的 `DISK_CACHE_FACTOR_PCT` 取 `0`（只保留 `DISK_CACHE_MIN_G` 余量），其余引擎不变。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/test-mem-guard.sh` → `PASS test-mem-guard`

追加断言（同文件内）：`MemTotal` 使上限为 182G、4 股盘流 × `--hdd-bytes 10G` 时，`DISK_ENGINE=classic` 的 `cap_disk` 小于 `DISK_ENGINE=fio` 的 `cap_disk`（前者扣了 1.2 倍页缓存预留），且 fio 下 `cap_disk` 与 `MemTotal - 8G` 相等。

---

### Task 8: 档位编排（菜单 11/12 与 `soak`/`extreme` 子命令）

**Files:**
- Modify: `offline-stress-pkg/oneclick.sh`（`show_menu`、`menu_loop`、`main` 参数解析、`usage`）
- Modify: `offline-stress-pkg/oneclick-lib-run.sh`（计划生成向 `stress-test.sh` 传 `--tier`/`--mem-guard`/`--disk-engine`）
- Test: `tools/dev/stress/tests/test-tier.sh`

**Interfaces:**
- Consumes: Task 2 的 `preflight.sh`、Task 6 的 `--tier`/`--disk-engine`、Task 7 的 `--mem-guard`
- Produces: `soak`、`extreme` 两个模式名；`--hours 24|48|72`；`TIER`、`HOURS`、`MEM_GUARD`（默认 `warn`，soak/extreme 默认 `strict`）、`DISK_ENGINE`（默认 `classic`，extreme 默认 `fio`）、`DISK_BYTES_RATIO_PCT`（默认 `70`，仅 extreme 生效）、`DISK_STREAMS_PER_DISK`（默认 `1`，extreme 为 `2`）；extreme 默认 `--timeout 4h` 且**默认不含系统盘**（`--sysdisk` 显式开启才含，系统盘配额固定 30%）；菜单新增 11/12，选择范围提示 `（0-12）`

- [ ] **Step 1: 写失败用例**

1. `bash oneclick.sh soak --hours 48 --no-hdd` 之类非法组合 → rc 1 且文案含 `--no-hdd 仅支持 all 模式`（沿用既有规则）；
2. `bash oneclick.sh soak --hours 36` → rc 1，文案含 `--hours 只支持 24/48/72`；
3. `bash oneclick.sh soak --hours 48 --timeout 10h` → rc 1，文案含 `冲突`；
4. `bash oneclick.sh soak --hours 24 --quiet` 在 mock 环境（mock `stress-test.sh` 记录 argv）→ `stress-test.sh` 收到的 argv 含 `--tier soak`、`--mem-guard strict`、`--timeout 24h`；
5. `bash oneclick.sh extreme --timeout 10m` → argv 含 `--tier extreme`、`--disk-engine fio`；
6. `bash oneclick.sh full --timeout 10m` → argv **不含** `--tier`、**不含** `--mem-guard`、**不含** `--disk-engine`（旧行为逐字不变）；
7. `STRESS_TIER_DISABLE=soak` 时 `bash oneclick.sh soak --hours 24` → rc 1 且文案含 `已禁用`；菜单输出中不含 `11)`；
8. 菜单输入 `11` 后输入 `72` → 启动的 argv 含 `--tier soak` 与 `--timeout 72h`（用 `printf '11\n72\n' | bash oneclick.sh` 注入）；
9. `bash oneclick.sh extreme --quiet`（mock 环境，`df` 返回 `/mnt/HDD01` 可用 100G）→ 传给 `stress-test.sh` 的 `--hdd-bytes` 为 `70G`；argv 含 `--sysdisk` **为空**（默认不含系统盘）；
10. `bash oneclick.sh extreme --sysdisk --quiet` → argv 含 `--sysdisk`，且系统盘任务不使用 70G 配额（断言计划里系统盘行的 `--hdd-bytes` 为可用空间的 30%）；
11. `bash oneclick.sh extreme --quiet` 无 `--timeout` → argv 含 `--timeout 4h`。

- [ ] **Step 2: 跑一次确认失败**

- [ ] **Step 3: 实现**

`show_menu` 在 `10)` 后插入 11/12 两行、提示改 `（0-12）`；`menu_loop` 的 `case` 增加 `11)`（先 `read` 时长，默认 24）与 `12)`；`main` 的模式词表加入 `soak|extreme`，并解析 `--hours`；`run_mode` 对新档位做四件事：设 `TIER`、按档位设默认 `MEM_GUARD`/`DISK_ENGINE`/`DISK_BYTES_RATIO_PCT`/`DISK_STREAMS_PER_DISK` 与默认超时（soak 用 `--hours`，extreme 用 `4h`）、启动前调用 `preflight.sh --out "$batch/preflight.txt" --type "$TIER" --timeout "$TIMEOUT"`（失败不阻断，仅打印）、把档位参数传给计划生成。
计划拼接处（`oneclick-lib-run.sh`）：
- 仅当变量非空才追加 `--tier`/`--mem-guard`/`--disk-engine`，保证 `full` 的 argv 不变；
- extreme 的每盘配额：用 `df -m <挂载点>` 取可用空间，`hdd_bytes = 可用 × DISK_BYTES_RATIO_PCT%`，下限 10G，向上取整到 G；`DISK_STREAMS_PER_DISK=2` 时同一盘生成两条任务、各占一半配额；
- extreme 默认只对数据盘生效；`--sysdisk` 时追加系统盘任务，其配额固定为 `/` 可用空间的 30%（不随 `DISK_BYTES_RATIO_PCT` 变化）。

- [ ] **Step 4: 跑测试确认通过**

Run: `bash tools/dev/stress/tests/test-tier.sh` → `PASS test-tier`

---

### Task 9: 全量回归与真机冒烟准备

**Files:**
- Modify: `tools/dev/stress/tests/run-all.sh`（纳入所有用例）
- Create: `offline-stress-pkg/docs?` → 不新建；冒烟命令写进 `README.md`（由 Task 10 完成）
- Test: 全部

**Interfaces:**
- Consumes: Task 0–8 全部
- Produces: 一份"回归通过"的证据输出（记录到任务完成报告里，不写文件）

- [ ] **Step 1: 跑全量 dev 回归**

Run: `bash tools/dev/stress/tests/run-all.sh`
Expected: `ALL PASS`，退出码 0

- [ ] **Step 2: 跑语法门禁**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\check-shell.ps1`
Expected: 退出码 0

- [ ] **Step 3: legacy 口径对照**

用改前代码（`git stash` 或从 `offline-stress-pkg-v1.6.5.zip` 解包到临时目录）对同一份 legacy 批次数据出报告，逐行 diff 结论段与判定表，差异必须为空。若不为空，修复后重跑。

- [ ] **Step 4: 记下真机冒烟清单**（交 Task 10 写进文档）

`full --timeout 10m`、`soak --hours 24 --timeout 10m`、`extreme --timeout 10m`、`export-data.sh`；判据：错误日志为空、报告生成、档位字段正确、PSI 有值或 NA。

---

### Task 10: 文档同步 + VERSION 1.7.0 + 打包校验

**Files:**
- Modify: `offline-stress-pkg/README.md`、`offline-stress-pkg/operation-manual.md`、`docs/命令执行逻辑.md`、`offline-stress-pkg/VERSION`
- Create: `offline-stress-pkg.zip`、`offline-stress-pkg-v1.7.0.zip`（仓库根目录）

**Interfaces:**
- Consumes: 全部实现
- Produces: 交付包

- [ ] **Step 1: 文档同步**

`README.md`：新增"档位"小节（10h 求稳/中高、soak 24/48/72、extreme）+ "磁盘引擎"小节（classic/fio、回落规则、fio 安装两种方式）+ "前置体检与导出"小节。
`operation-manual.md`：新增 §13.1"档位与分析方法"（照抄设计文档第 7 章的判定矩阵与阈值表，数值一致）；`monitor.csv` 表头说明补 9 个 PSI 列；§13 报告规范补"通过（有条件）"与文件名规则；日志名示例更新为 `error-HDD01-sdb.log`。
`docs/命令执行逻辑.md`：补 `preflight.sh`、`export-data.sh`、`soak`/`extreme` 的执行链路。

- [ ] **Step 2: VERSION**

`offline-stress-pkg/VERSION` 改为 `1.7.0`。

- [ ] **Step 3: 打包**

```powershell
$root='C:\Users\ganxin01\Documents\trae-work\ServerSystemTest'
Compress-Archive -Path "$root\offline-stress-pkg\*" -DestinationPath "$root\offline-stress-pkg-v1.7.0.zip" -Force
Copy-Item "$root\offline-stress-pkg-v1.7.0.zip" "$root\offline-stress-pkg.zip" -Force
```

- [ ] **Step 4: 包内校验**

断言：两个 zip 的文件清单一致；`unzip -l` 中**不含** `tools/dev/`、不含 `tests/`、不含 `*.md` 之外的私密文件；`VERSION` 内容为 `1.7.0`；包内 `bash -n` 全通过（解包到临时目录跑 `check-shell`）。
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\check-shell.ps1`
Expected: 退出码 0

---

## 并行执行编排

| 波次 | 任务（可并行） | 前置 |
| --- | --- | --- |
| W0 | Task 0 | 无 |
| W1 | Task 1、Task 2、Task 3、Task 4、Task 5 | Task 0 |
| W2 | Task 6 → Task 7（同文件串行） | W1 |
| W3 | Task 8 | Task 2、Task 6、Task 7 |
| W4 | Task 9 → Task 10 | 全部 |

同名文件冲突提示：`stress-lib-commands.sh` 被 Task 6 与 Task 7 先后修改，必须串行；其余 W1 任务文件互不重叠。
