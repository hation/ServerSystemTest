# 压测工具链符合性修正（v1.8.0）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 `offline-stress-pkg` 的 6 处方法论偏差（fio 段并行/占用算错、PSI 只采 avg、判定方向性错误、72h 段间误杀、缺 SMART 差分、趋势只看斜率）修正为可被公开方法论支持的实现，版本升到 1.8.0。

**Architecture:** 四层改动，按文件所有权分波：(W0) `stress-lib-common.sh` 补齐采集原语（PSI total、介质判定、zoneinfo 低水位、diskstats IO 统计、SMART 快照）；(W1 并行) `stress-lib-commands.sh` 重做 fio job，`stress-lib-monitor.sh` 追加采集列与收尾 SMART；(W2 串行) `stress-lib-report.sh` 依次改判定口径（F2/F3）、趋势与周期性（F6/F4）、介质健康章节（F5）；(W3/W4) 全量回归 + 文档与打包。所有改动只走"追加"路径，legacy 档位判定与 classic argv 逐字不变。

**Tech Stack:** bash 4.2（Kylin V10 SP3）+ awk（mawk/gawk 兼容）+ PowerShell 5.1（仅打包）；测试用仓库内 `tools/dev/stress/tests` 的 mock 骨架（不进交付包）。

**Spec:** `docs/superpowers/specs/2026-12-23-stress-toolchain-conformance-design.md`

## Global Constraints

- 菜单 1–10 编号与文案逐字不变；`full`/`all` 的 10h 默认与朋友规则推导不变。
- 不带 `--disk-engine` 时 classic 的 stress argv 逐字不变（`test-disk-engine.sh` 第 9 条断言为门禁）。
- legacy 批次（无 `档位:` 字段）判定与结论字符串与 v1.7.1 逐字一致；新判据只在 `soak`/`extreme` 生效。
- `monitor.csv` 只追加列：前 9 列、每盘吞吐列、PSI 9 列、`temp_c_max` 的位置与含义不变。
- 新档位判定常量一律进 `stress-lib-report.sh` 顶部常量区（`REPORT_*`），不在函数里散落魔法数。
- 零新依赖：只用 bash/awk/coreutils + 可选 `nvme`/`smartctl`（缺失不阻断）；不改 `rpms/`。
- 包内不得含 dev 测试；`tools/dev/**` 不进包。
- `.worktrees/**`、`test-souce-data/**` 只读，不纳入搜索/打包。
- 不执行 `git commit` / `git push`（用户规则）；每个任务以回归通过收尾。
- 脚本注释与用户可见文案一律中文；改判定口径必须同步改注释里的口径说明。

## 偏差记录（相对 spec，实施时按此执行）

| # | spec 写法 | 本计划决定 | 理由 |
| --- | --- | --- | --- |
| D1 | `size = quota / (4 × numjobs)`，总占用 = quota | `size = quota / numjobs`，四段**共用同一个文件**（段间 `stonewall` 串行），文件名 `fio-<结果目录名>-<dev>.dat` **不含 `$jobnum`**；总占用 = `numjobs × size` = quota | 两处坑：① spec 的 `/4` 与「`[precond]` 把 quota 写满一遍」自相矛盾（按 `/4` 每段各建文件，precond 只填 1/4，rand-read 读到空洞）；② fio 的 `$jobnum` 是**全局线程号**（跨 4 个 job 段连续递增），带它命名必然建 `4 × numjobs` 个文件 = 4×quota（extreme 档会 ENOSPC）。去掉 `$jobnum` 后：SATA 档 `numjobs=1` 单文件 = quota；NVMe 档靠 `offset_increment=size` 让 4 线程各占一段，文件总大小 = quota |
| D2 | 清理结果「在 `error.log` 记一行」 | 写 `<结果目录>/fio-cleanup-<dev>.log` | `rp_error_hits` 把 `error*.log` 的任何非注释行都计为错误（`stress-lib-report.sh:1593`），写进去会造成「清理成功 → 报告判不通过」的假失败 |
| D3 | 磁盘主判据含「写带宽达到**该介质基线**的 ≥85%」 | 主判据改为「该盘 `busy%`（Δ`io_ticks`/Δt）区间均值 ≥ 90」+ `w_await`/`aqu-sz` 作排队证据；带宽仍用既有 `REPORT_DISK_MIN_MBPS=500` 兜底 | 「介质基线带宽」没有公开规范值，硬编码经验数不可复核；`busy%` 就是 `iostat -x %util` 同源定义，与介质无关且对 SSD 有效 |
| D4 | 文件名带 `任务ID`（oneclick 任务号） | 令牌用结果目录名（`basename "$dir"`，如 `20261223-101500-hdd`） | `fio_start` 的调用点（`stress-lib-commands.sh:908`）只传结果目录；传任务号要新增 CLI 参数，会改动 argv。结果目录名在 `cmd_start` 里已保证同批唯一（同秒冲突顺延），extreme 同盘两条任务必不撞名 |

## Review Focus

1. 内核无 `CONFIG_PSI`（`/proc/pressure` 不存在）→ 报告必须走「无 PSI 时降级为实测口径」，不得因缺列判「未压到位」。
2. 旧批次 `monitor.csv` 缺 `psi_*_total` / `<dev>_busy_pct` 列 → 报告不得报错、不得改变 legacy 结论字符串。
3. fio 中途失败/被 kill → 残留数据文件必须清掉；清理记录不得写进 `error*.log`。
4. 设备名不是 `nvme*` 也不是 `sd*`（`dm-0`/`md0`/`mmcblk0`）→ 介质判定回落 `unknown`，不得误用 NVMe 参数。
5. 极短时长（`--timeout 10s` 级别）与结果目录名含空格 → 四段 runtime 不得算出 0 或负数（fio 会把 `runtime=0` 当无限制）。

---

### Task 1: 采集原语（PSI total / 介质判定 / 低水位 / diskstats / SMART）

**Files:**
- Modify: `offline-stress-pkg/stress-lib-common.sh`（在 `thermal_max_c` 之后追加新函数区，约 465 行后）
- Test: `tools/dev/stress/tests/test-collect.sh`（新建）

**Interfaces:**
- Consumes: 既有 `PSI_ROOT`/`psi_get`（`stress-lib-common.sh:420-432`）、`awk`。
- Produces（后续任务按此签名调用，不得改名）：
  - `psi_total_header()` → 单行 6 个列名，无前导逗号、末尾换行：`psi_cpu_some_total,psi_cpu_full_total,psi_mem_some_total,psi_mem_full_total,psi_io_some_total,psi_io_full_total`
  - `psi_total_row()` → 单行 6 个值，顺序同上，缺失写 `NA`
  - `QUEUE_ROOT="${QUEUE_ROOT:-/sys/block}"`；`disk_media_kind <dev>` → `nvme|ssd|hdd|unknown`
  - `media_io_params <kind>` → `"<iodepth> <numjobs>"`：`nvme`→`128 4`，其余→`32 1`
  - `ZONEINFO_FILE="${ZONEINFO_FILE:-/proc/zoneinfo}"`；`zone_low_water_kb()` → 所有 zone 的 `low` 水位之和（KB 整数），读不到输出空串
  - `NVME_BIN="${NVME_BIN:-nvme}"`、`SMARTCTL_BIN="${SMARTCTL_BIN:-smartctl}"`；`smart_snapshot <输出文件> [dev...]` → 恒返回 0
  - `per_dev_io_stats <dev>` → `"<writes_done> <ms_writing> <io_ticks> <weighted_ms>"`（`/proc/diskstats` 字段 8/11/13/14），设备不在表中输出空串

- [ ] **Step 1: 写失败用例**

`tools/dev/stress/tests/test-collect.sh`，来源骨架 `source "$(dirname "$0")/lib/mock.sh"` + `mock_init collect`，断言：

```bash
source "$PKG/stress-lib-common.sh"
# PSI total：cpu/memory 有 total、io 缺失 → 6 列，io 两列为 NA
PSI_ROOT="$TMP/psi"; mkdir -p "$PSI_ROOT"
printf 'some avg10=12.34 avg60=5.00 avg300=1.50 total=1000\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n' > "$PSI_ROOT/cpu"
printf 'some avg10=45.67 avg60=20.00 avg300=8.00 total=2000\nfull avg10=3.21 avg60=1.00 avg300=0.40 total=20\n' > "$PSI_ROOT/memory"
assert_eq "$(psi_total_header)" "psi_cpu_some_total,psi_cpu_full_total,psi_mem_some_total,psi_mem_full_total,psi_io_some_total,psi_io_full_total" "total 表头逐字"
assert_eq "$(psi_total_row)" "1000,0,2000,20,NA,NA" "total 行取值与 NA 降级"
assert_eq "$(psi_total_header | awk -F, '{print NF}')" "6" "total 表头必须 6 列"

# 介质判定：nvme 名字优先；rotational 0/1；目录缺失 unknown
mkdir -p "$TMP/q/nvme0n1/queue" "$TMP/q/sda/queue" "$TMP/q/sdb/queue"
printf '0\n' > "$TMP/q/nvme0n1/queue/rotational"
printf '0\n' > "$TMP/q/sda/queue/rotational"
printf '1\n' > "$TMP/q/sdb/queue/rotational"
QUEUE_ROOT="$TMP/q"
assert_eq "$(disk_media_kind nvme0n1)" "nvme" "nvme* 应判 NVMe（即使 rotational=0）"
assert_eq "$(disk_media_kind sda)" "ssd" "rotational=0 应判 SSD"
assert_eq "$(disk_media_kind sdb)" "hdd" "rotational=1 应判 HDD"
assert_eq "$(disk_media_kind dm-0)" "unknown" "无 sysfs 条目应回落 unknown"
assert_eq "$(media_io_params nvme)" "128 4" "NVMe 队列参数"
assert_eq "$(media_io_params hdd)" "32 1" "SATA/HDD 队列参数"
assert_eq "$(media_io_params unknown)" "32 1" "未知介质按 32 1 兜底"

# zoneinfo 低水位：两个 zone 各 low=100/200，page 4096 → (100+200)*4KB = 1200KB
ZONEINFO_FILE="$TMP/zoneinfo"
printf 'Node 0, zone   Normal\n  pages free     1000\n        min      50\n        low      100\n        high     150\n' > "$ZONEINFO_FILE"
printf 'Node 0, zone      DMA\n  pages free     1000\n        min      10\n        low      200\n        high     300\n' >> "$ZONEINFO_FILE"
assert_eq "$(zone_low_water_kb)" "1200" "low 水位汇总应为所有 zone 之和"
ZONEINFO_FILE="$TMP/none"
assert_eq "$(zone_low_water_kb)" "" "zoneinfo 缺失应输出空串"

# SMART 快照：工具缺失 → 写「未采集」，且 rc=0
NVME_BIN=/nonexistent/nvme SMARTCTL_BIN=/nonexistent/smartctl
smart_snapshot "$TMP/smart-before.txt" sdb
assert_rc $? 0 "工具缺失时 smart_snapshot 仍返回 0"
assert_contains "$(cat "$TMP/smart-before.txt")" "未采集" "工具缺失应写未采集"
```

`per_dev_io_stats` 的断言按本机 `/proc/diskstats` 现有设备取一条真实盘名（`awk '$3~/^(sd|nvme|vd)/{print $3; exit}' /proc/diskstats`，取不到则跳过该断言），断言输出 4 个数字、且对不存在设备输出空串。

- [ ] **Step 2: 跑用例确认失败**

Run: `bash tools/dev/stress/tests/test-collect.sh`
Expected: FAIL，`psi_total_header: command not found` 或 `FAIL: total 表头逐字`。

- [ ] **Step 3: 实现上述 8 个接口**

`stress-lib-common.sh` 追加一节 `# ---------- v1.8.0 采集原语 ----------`，要点：

- `psi_total_row` 用 `psi_get <cpu|memory|io> <some|full> total` 拼 6 段，空串写 `NA`（沿用 `psi_row` 的写法）。
- `disk_media_kind`：`case "$dev" in nvme*) echo nvme; return;; esac`，再读 `$QUEUE_ROOT/$dev/queue/rotational`，`0`→`ssd`、`1`→`hdd`、读不到→`unknown`。
- `zone_low_water_kb`：awk 逐行匹配 `^[[:space:]]*low[[:space:]]+[0-9]+`，累加 ×4096/1024（`page` 恒 4K，Kylin x86_64/aarch64 均为 4K 页），无命中输出空串。
- `smart_snapshot`：先写 `# 采集时间: <时间>`；对每个 dev 分别跑 `"$NVME_BIN" smart-log <dev>`（仅 `nvme*`）与 `"$SMARTCTL_BIN" -a <dev>`，两者都不可用时写 `未采集（无 nvme-cli/smartctl）`；单设备失败写 `未采集（<dev> <工具> 失败）`；不阻断、不写 stderr。
- `per_dev_io_stats`：`LC_ALL=C awk -v d="$dev" '$3 == d { print $8, $11, $13, $14 }' /proc/diskstats`。

- [ ] **Step 4: 跑用例确认通过**

Run: `bash tools/dev/stress/tests/test-collect.sh`
Expected: `PASS test-collect`。

- [ ] **Step 5: 回归 + 语法门禁**

Run: `bash tools/dev/stress/tests/run-all.sh` 与 `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\check-shell.ps1`
Expected: `ALL PASS`（9 个用例）；`check-shell` 报告 0 违规。

---

### Task 2: fio job 结构重做（段串行 / 占用公式 / 介质分档 / 冒烟校验 / 清理）

**Files:**
- Modify: `offline-stress-pkg/stress-lib-commands.sh`（`fio_smoke` 8-33 行、`fio_start` 40-119 行、`cmd_start` 的 run-config 段 777-846、启动段 900-914）
- Test: `tools/dev/stress/tests/test-disk-engine.sh`（改第 10、11 条断言，新增 12–15 条）

**Interfaces:**
- Consumes: Task 1 的 `disk_media_kind`/`media_io_params`/`QUEUE_ROOT`；既有 `parse_timeout_sec`、`parse_size_mb`、`FIO_BIN`。
- Produces:
  - `fio_smoke <dir> <mp> <dev>`：返回 0/1，语义不变（0=该盘可用 fio），新增"实际文件大小 ≈ 预期（±5%）"校验。
  - `fio_start <dir> <mp> <nn> <dev> <quota> <dur>`：签名不变，行为重写。
  - 新文件产物：`<dir>/fio-HDD<nn>-<dev>.fio`、`<dir>/stress-HDD<nn>-<dev>.log`、`<dir>/error-HDD<nn>-<dev>.log`、`<dir>/stress-HDD<nn>-<dev>.exitcode`（名称不变）、`<dir>/fio-bw-<dev>*.log`、`<dir>/fio-cleanup-<dev>.log`。

- [ ] **Step 1: 写失败用例（改 `test-disk-engine.sh`）**

把原第 10 条（B1：同一 `filename` + `unlink=1`）改为 v1.8.0 口径，新增 4 条：

```bash
# 10) v1.8.0：四段 stonewall 串行 + 每 job 唯一文件名 + 无 unlink + size=quota/numjobs
job="$work/run1/fio-HDD01-sdb.fio"          # 由上方的 fio 启动用例产出
assert_contains "$(cat "$job")" "stonewall=1" "四段必须 stonewall 串行"
assert_eq "$(grep -c '^stonewall=1$' "$job")" "4" "四个 job 段各一行 stonewall"
assert_not_contains "$(cat "$job")" "unlink" "不得再出现 unlink"
assert_contains "$(cat "$job")" 'filename_format=fio-2026' "文件名必须带结果目录令牌"
assert_contains "$(cat "$job")" '$jobnum' "文件名必须每 job 唯一"
# 12) 占用公式：--hdd-bytes 10G、numjobs=1（SATA 档）→ size=10240M
assert_contains "$(cat "$job")" "size=10240M" "size 应等于 quota/numjobs"
# 13) 介质分档：mock QUEUE_ROOT 让 sdb 为 nvme 名字 → iodepth=128 numjobs=4 + offset_increment
# 14) 必加参数：ramp_time / allrandrepeat=0 / verify=0 / continue_on_error=0 / output-format=json
assert_contains "$(cat "$TMP/fio-argv.txt")" "--output-format=json" "fio 必须输出 JSON"
assert_contains "$(cat "$TMP/fio-argv.txt")" "--write_bw_log=" "fio 必须写带宽日志"
assert_contains "$(cat "$job")" "allrandrepeat=0" "随机序列不得每轮固定"
# 15) 清理：任务结束（mock fio 退出）后 <mp>/fio-*.dat 必须被删除，且 fio-cleanup-<dev>.log 存在、error-HDD*.log 无新增清理行
```

mock fio 假件需支持：被调用时按 `--write_bw_log` 参数创建空的 `*_bw.1.log`；对冒烟 job 按 job 文件里的 `size=` 参数在 `directory` 下创建对应大小的文件（用 `dd if=/dev/zero of=<file> bs=1M count=<n> status=none`），并打印一行含 `bw=1024MB/s` 的文本；对正式 job 建同样大小文件后退出 0。

- [ ] **Step 2: 跑用例确认失败**

Run: `bash tools/dev/stress/tests/test-disk-engine.sh`
Expected: FAIL `FAIL: 四段必须 stonewall 串行`（job 文件里还没有 `stonewall`）。

- [ ] **Step 3: 实现 `fio_smoke` 强化**

job 内容改为（`<mp>` 下固定 64M、单 job、文本输出便于 grep）：

```
[global]
directory=<mp>
direct=1
ioengine=libaio
group_reporting=1
time_based=1
runtime=10
size=64M
filename_format=fio-smoke-<dev>.$jobnum.dat
[smoke]
rw=write
bs=128k
iodepth=32
numjobs=1
```

fio 退出后：`rc` 非 0 → 1；日志无正带宽 → 1；用 `find "$mp" -maxdepth 1 -name 'fio-smoke-<dev>.*.dat' -size +60M | wc -l` 校验至少 1 个文件且总大小在 64M±5%（`du -cm` 汇总为 61–68M），不满足 → 1；无论成败都 `rm -f "$mp"/fio-smoke-<dev>.*.dat`。

- [ ] **Step 4: 重写 `fio_start`**

1. 令牌：`tok=$(basename "$dir")`（去掉 `|` 与空白，防 shell 特殊字符）。
2. 配额：`size_mb=$(parse_size_mb "$total")`；用 `df -Pm "$mp"` 取可用 MB，若 `size_mb * 105 / 100 > avail` → `size_mb=avail*90/100` 并 `log_op "fio quota clamp mp=$mp from=$total to=${size_mb}M"`。
3. 介质：`kind=$(disk_media_kind "$dev")`；`set -- $(media_io_params "$kind")` 取 `qd`/`nj`；`per_job_mb=$(( size_mb / nj ))`，下限 1。
4. 四段时长：先按 40/25/20/15 切 `total_sec`；`total_sec < 20` 时四段各 `5`；任何一段 `< 5` 提到 `5`（`runtime=0` 会被 fio 当无限制）。
5. `[global]` 参数表：`directory`、`direct=1`、`ioengine=libaio`、`group_reporting=1`、`time_based=1`、`size=<per_job_mb>M`、`filename_format=fio-<tok>-<dev>.dat`（**字面量，不含 `$jobnum`、不含段名**）、`allrandrepeat=0`、`verify=0`、`continue_on_error=0`、`iodepth=<qd>`、`numjobs=<nj>`；`kind=nvme` 时追加 `offset_increment=size`。
6. 四段 job：`[precond] rw=write bs=128k`、`[seq-read] rw=read bs=1M`、`[rand-read] rw=randread bs=4k`、`[rand-write] rw=randwrite bs=4k`；每段都带 `stonewall=1`、`ramp_time=<max(5, 段时长/10)>`、`runtime=<段时长>`；段间不留空行错位（保持 `[段名]` 前有空行便于人读）。
7. 启动 argv：`"$FIO_BIN" "$job" --output-format=json --write_bw_log="$dir/fio-bw-$dev" --log_avg_msec=1000`。
8. 启动包装（沿用 `_` + `sh -c` 形式，保持 `echo $? > exitcode` 的既有语义）：fio 退出后先 `rc=$?`，再 `rm -f "$mp/fio-<tok>-<dev>.dat"`（**精确删，不用 `*.dat` 通配**），把清理结果（`残留文件数=0|1`）写 `<dir>/fio-cleanup-<dev>.log`，最后 `echo $rc > <ec>`。

- [ ] **Step 5: run-config 增加介质行（仅 fio 引擎）**

`cmd_start` 的 run-config 段在 `echo "磁盘引擎: $engine_desc"` 之后追加：

```bash
# 介质仅 fio 引擎落盘（classic 的 run-config 必须与 v1.7.1 逐字一致）
[ "$disk_engine" = "fio" ] && echo "介质: $(disk_media_kind "$(dev_for_mount "${dirs[0]}")")"
```

`dirs` 为空（cpu/mem）时不执行。

- [ ] **Step 6: `cmd_start` 补 smart-before 快照**

在 `write_disk_map "$dir/disk-map.txt"` 之后、启动 stress 之前：从 `devices.txt` 逐行拆 token 收集裸设备名到 `smart_devs` 数组，调用 `smart_snapshot "$dir/smart-before.txt" "${smart_devs[@]}"`。无 devices.txt（cpu/mem）时数组为空 → 文件内容为 `未采集（无目标盘）`，该文件总是产出。

- [ ] **Step 7: 跑用例确认通过**

Run: `bash tools/dev/stress/tests/test-disk-engine.sh`
Expected: `PASS test-disk-engine`（含原第 9 条 classic argv 逐字断言）。

- [ ] **Step 8: 全量回归**

Run: `bash tools/dev/stress/tests/run-all.sh`
Expected: `ALL PASS`。

---

### Task 3: monitor 追加采集列（PSI total、每盘 busy/await/aqu）+ 收尾 SMART

**Files:**
- Modify: `offline-stress-pkg/stress-lib-monitor.sh`（`cmd_monitor_loop` 表头 119-124、采样 188-203、循环收尾 292-328）
- Test: `tools/dev/stress/tests/test-psi.sh`（追加末端断言）

**Interfaces:**
- Consumes: Task 1 的 `psi_total_header`/`psi_total_row`/`per_dev_io_stats`/`smart_snapshot`；既有 `per_dev_sectors`、`devs` 数组。
- Produces: `monitor.csv` 新列顺序（追加在最末，位置不得再变）：
  1. `psi_*_total` 6 列（Task 1 表头）
  2. 每盘 3 列：`<dev>_busy_pct,<dev>_w_await_ms,<dev>_aqu_sz`（按 `devs` 顺序）
  另产出 `<结果目录>/smart-after.txt`。

- [ ] **Step 1: 写失败用例**

`test-psi.sh` 的集成段（`run4` 之后）新增：

```bash
run5="$TMP/psi/run5"; mkdir -p "$run5"; : > "$run5/stress.pids"
printf 'sdb disk /mnt/HDD01\n' > "$run5/devices.txt"
MONITOR_INTERVAL=1 PSI_ROOT="$TMP/psi/pressure" THERMAL_ROOT="$TMP/psi/no-thermal" \
    DMESG_BIN=/nonexistent/dmesg "$BASH_BIN" "$PKG/stress-test.sh" monitor-loop "$run5"
hdr5="$(head -1 "$run5/monitor.csv")"
assert_contains "$hdr5" "psi_cpu_some_total" "表头必须含 PSI total 列"
assert_contains "$hdr5" "temp_c_max,psi_cpu_some_total" "total 列必须紧跟温度列之后（前 9 列/PSI 9 列/温度列位置不变）"
assert_eq "$(awk -F',' '{print $10}' <<<"$hdr5")" "psi_cpu_some_avg10" "第 10 列仍是 PSI 首个 avg 列名"
assert_eq "$(awk -F, 'NR==2{print NF}' "$run5/monitor.csv")" "$(awk -F, 'NR==1{print NF}' "$run5/monitor.csv")" "数据行 NF 必须等于表头 NF"
assert_file "$run5/smart-after.txt" "收尾必须产出 smart-after.txt"
```

- [ ] **Step 2: 跑用例确认失败**

Run: `bash tools/dev/stress/tests/test-psi.sh`
Expected: FAIL `FAIL: 表头必须含 PSI total 列`。

- [ ] **Step 3: 实现表头与数据行**

表头：`hdr="${hdr},$(psi_header),$(thermal_header),$(psi_total_header)"`，再拼每盘 3 列的 `devio_hdr`（与 `devs` 同序，`for dev in "${devs[@]}"; do devio_hdr="${devio_hdr},${dev}_busy_pct,${dev}_w_await_ms,${dev}_aqu_sz"; done`）。

数据行：`echo "$ts,...,$(psi_row),$(thermal_max_c),$(psi_total_row)${devio_suffix}"`。每盘 3 列在已有的每盘循环里算：
- 维护 `last_io[$dev]="<writes_done> <ms_writing> <io_ticks> <weighted_ms>"` 基线（首轮记 0 值并输出 `0.0,0.0,0.0`）。
- `busy_pct = Δio_ticks / (interval*1000) * 100`，上限 100，1 位小数。
- `w_await_ms = Δms_writing / Δwrites_done`（除数 0 → `0.0`）。
- `aqu_sz = Δweighted_ms / (interval*1000)`，2 位小数。

- [ ] **Step 4: 收尾 SMART 快照**

`cmd_monitor_loop` 循环退出后、`write_status` 之前插入：`smart_snapshot "$dir/smart-after.txt" "${devs[@]}"`（`devs` 为空时仍写文件，内容为 `未采集（无目标盘）`）。

- [ ] **Step 5: 跑用例确认通过**

Run: `bash tools/dev/stress/tests/test-psi.sh`
Expected: `PASS test-psi`。

- [ ] **Step 6: 全量回归**

Run: `bash tools/dev/stress/tests/run-all.sh`
Expected: `ALL PASS`。

---

### Task 4: 判定口径修正 F2 + F3（PSI 区间均值 / CPU / 内存 / 磁盘 / thrashing）

**Files:**
- Modify: `offline-stress-pkg/stress-lib-report.sh`（常量区 41-49、`rp_psi_stat` 之后新增函数、`rp_verdict_tier` 1257-1293、`rp_write_report_tier` 判定章节）
- Test: `tools/dev/stress/tests/test-report-tier.sh`（新增 4 个用例段）

**Interfaces:**
- Consumes: Task 1 的 `zone_low_water_kb`（报告侧只读 `ZONEINFO_FILE`）、Task 3 的 `monitor.csv` 新列。
- Produces:
  - `rp_psi_total_mean <csv> <cpu|mem|io> <some|full>` → `ok:<0|1> pct:<x>`（`(末 total − 首 total)/(末时间 − 首时间) × 100`，两位小数）
  - `rp_disk_io_stat <csv>` → `ok:<0|1> busy:<x> wait:<x> aqu:<x>`（扫描表头所有 `*_busy_pct`/`*_w_await_ms`/`*_aqu_sz` 列，逐行取所有盘的**最大值**后求均值）
  - `rp_low_water_mib` → 低水位 MiB（整数）与来源；实现为 `rp_low_water_mib` 打印数值、`R_TV_LOW_WATER_SRC` 由调用方写入
  - 新常量：`REPORT_TIER_PSI_FULL_MAX_PCT=1`、`REPORT_TIER_THRASH_PCT=20`、`REPORT_DISK_BUSY_MIN_PCT=90`、`REPORT_TIER_LOW_WATER_FALLBACK_PCT=5`
  - 新渲染变量：`R_TV_CPU_SOME`、`R_TV_MEM_FULL`、`R_TV_LOW_WATER_MIB`、`R_TV_LOW_WATER_SRC`（`zoneinfo|回退`）、`R_TV_DISK_BUSY`、`R_TV_DISK_WAIT`、`R_TV_THRASH`

- [ ] **Step 1: 写失败用例**

`test-report-tier.sh` 新增 4 段（沿用该文件既有的"造结果目录 + 调 `rp_report_all`/`rp_verdict_tier`"套路）：

1. **CPU 完美利用**：`cpu_usage%=99.5` 全程、`psi_cpu_some_total` 恒定（Δ=0）、`psi_cpu_some_avg10=0.00` → 断言结论不是 `不通过（未压到位）`，且报告含 `完美利用`。
2. **内存 full 判据**：`psi_mem_full_total` 恒定（区间均值 0%）、`mem_avail` 高于 zoneinfo 低水位 → `R_TV_MEM_OK=1`；再构造 `psi_mem_full` 区间均值 30% → 结论含 `thrashing`。
3. **磁盘忙判据**：`sdb_busy_pct=95` 全程 → `R_TV_DISK_OK=1`；`sdb_busy_pct=40` 且 `disk_write_MBps=100` → `R_TV_DISK_OK=0`。
4. **旧批次兼容**：无 `psi_*_total`、无 `*_busy_pct` 列的 v1.7.1 目录 → 结论字符串与改动前逐字一致（把改动前实际输出硬编码为期望值）。

- [ ] **Step 2: 跑用例确认失败**

Run: `bash tools/dev/stress/tests/test-report-tier.sh`
Expected: FAIL（新断言处，如 `FAIL: CPU 完美利用不应判未压到位`）。

- [ ] **Step 3: 实现 `rp_psi_total_mean` / `rp_disk_io_stat` / `rp_low_water_mib`**

- `rp_psi_total_mean`：awk 用表头名定位 `psi_<res>_<kind>_total`；`NA`/缺列 → `ok:0 pct:NA`；`Δt<=0` → `ok:0`；`pct=(t_last-t_first)*100/(dt*1000000)`（total 单位微秒，dt 秒）。
- `rp_disk_io_stat`：表头里取所有以 `_busy_pct`、`_w_await_ms`、`_aqu_sz` 结尾的列号；每个数据行先对同类列取最大值（NA 跳过），再三类各自求均值；无这类列 → `ok:0`。
- `rp_low_water_mib`：调 `zone_low_water_kb`，输出 MiB（整数）；空串时回退 `MemTotal × 5%` 并把来源置 `回退`。

- [ ] **Step 4: 改 `rp_verdict_tier` 的三项资源判据**

- **CPU**：`cpu_ok=1` 当 `R_CPU_MEAN >= REPORT_CPU_MIN_PCT` 且 `psi_cpu_some` 区间均值 `> 0`（PSI 不可用时只看利用率，与旧降级一致）。`ge`（avg10≥50 占比）不再参与判定，只记录。
- **内存**：`mem_ok=1` 当 `psi_mem_full` 区间均值 `< REPORT_TIER_PSI_FULL_MAX_PCT` **且** `R_AVAIL_MIN_KB/1024 > low_water_mib`。原 `avail_pct>10%` 与 `mem_ratio>=95` 降为记录项，不再单独拦（`avail_pct` 仍用于"内存边界不足"的旧结论路径，保留原判定分支不动，避免 legacy 漂移）。
- **磁盘**：`disk_ok=1` 当 `rp_disk_io_stat` 的 `busy >= REPORT_DISK_BUSY_MIN_PCT` **或** `R_WR_MEAN >= REPORT_DISK_MIN_MBPS`；PSI io 区间均值只写进 `R_TV_*` 作辅证。
- **thrashing**：任一资源（cpu/mem/io）`full` 区间均值 `> REPORT_TIER_THRASH_PCT` → `l2_list` 追加"该资源已 thrashing"，并让该资源判据直接失败。
- 失败原因文案改为新口径（CPU 写"利用率 X% / PSI some 区间均值 Y%"；内存写"可用 X MiB / 低水位 Y MiB（来源）"；磁盘写"最大盘 busy X% / 写均值 Y MB/s"）。

- [ ] **Step 5: 报告章节加判定说明句**

`rp_write_report_tier` 的 L2 资源章节，CPU 行后固定追加一句：
`some≈0 且利用率≈100% 表示完美利用（每核一个可运行线程），不判为"未压到位"。`
磁盘行后追加：`本节 IO 指标来自 <引擎>；classic(buffered) 与 fio(direct) 的 IO 指标不可横向比较。`（引擎取 `run-config.txt` 的 `磁盘引擎:`）。

- [ ] **Step 6: 跑用例确认通过**

Run: `bash tools/dev/stress/tests/test-report-tier.sh`
Expected: `PASS test-report-tier`（含 legacy 逐字用例）。

---

### Task 5: 趋势三件套 F6 + 72h 口径 F4

**Files:**
- Modify: `offline-stress-pkg/stress-lib-report.sh`（`rp_trend` 1055-1103、新增 `rp_seg_trend`、`rp_verdict_tier` L3 段 1295-1321、周期性段 1323-1340、结论段 1361-1370）
- Test: `tools/dev/stress/tests/test-report-tier.sh`（新增 3 段）

**Interfaces:**
- Consumes: 既有 `rp_trend`、`rp_trim_plan`、`rp_period_cmp`。
- Produces:
  - `rp_trend` 输出扩展为 `mean:<x> slope_ratio:<x> range_ratio:<x> head_tail:<x> buckets:<n>`（新增两个键，既有调用方用 `rp_kvof` 取键不受影响）
  - `rp_seg_trend <csv> <列号> <段数>` → 每段一行 `seg:<k> slope_ratio:<x>`
  - 新常量 `REPORT_TIER_RANGE_MAX_PCT=20`（SNIA 稳态口径）

- [ ] **Step 1: 写失败用例**

1. `rp_trend` 三键：造 3 桶等值数据 → `slope_ratio:0.0 range_ratio:0.0 head_tail:0.0`；造单调下降 50% 数据 → `range_ratio` 约 50、`head_tail` 为负。
2. **段内主判据**：72h 目录，第 3 段内 `disk_write_MBps` 斜率为 -40%（超阈值），段间差异 5%（未超阈值）→ 结论 `不通过（稳定性劣化）` 且原因含"段内"。
3. **段间仅警告**：段内三段都平稳、段间差异 60%（超阈值）→ 结论仍为 `通过`，报告含"段间差异 60%→ 建议复测"，且不含 `不通过（稳定性劣化）`。

- [ ] **Step 2: 跑用例确认失败**

Run: `bash tools/dev/stress/tests/test-report-tier.sh`
Expected: FAIL（`range_ratio` 取值为 `NA` 或结论不符）。

- [ ] **Step 3: 扩展 `rp_trend`**

在同一个 awk 内，用裁剪后窗口的数据行另算：`range_ratio=(max-min)/mean*100`（mean>0 才输出，否则 `NA`）、`head_tail=(末窗均值−首窗均值)/首窗均值*100`（首窗=前 10% 行、末窗=末 10% 行，行数不足 2 时 `NA`）。格式化 1 位小数。

- [ ] **Step 4: 新增 `rp_seg_trend`**

按 `rp_trim_plan` 窗口取数后，把行切成 `seg` 段（与 `rp_period_cmp` 同款按行均分），每段内部复用"分桶均值 + 最小二乘"算出 `slope_ratio`，逐段输出。

- [ ] **Step 5: 改 L3 判定**

- 三项任一命中即记劣化，原因里注明命中的是 `斜率/极差/首尾窗`：`rp_lt "$sr" "-$thr"`、`rp_gt "$range" "$REPORT_TIER_RANGE_MAX_PCT"`、`rp_lt "$ht" "-$thr"`。
- 72h（`R_PLAN_SECS/3600 >= 72`）时，对 `mem_avail`、`disk_write_MBps`、`cpu_usage%` 逐个跑 `rp_seg_trend`：任一段 `slope_ratio` 超 `-thr` → 进 `trend_bad`，文案前缀"段内劣化（第 k 段）"。非 72h 档位不跑段内检查（保持 48h/24h 结论不变）。
- 周期性段：`R_PERIOD_BAD` 不再降级结论，改写 `R_PERIOD_WARN`（文案"段间差异 X%（阈值 Y%）→ 建议复测"）并渲染到报告；`R_TIER_FAIL` 不追加它。

- [ ] **Step 6: 跑用例确认通过**

Run: `bash tools/dev/stress/tests/test-report-tier.sh`
Expected: `PASS test-report-tier`。

---

### Task 6: 介质健康增量 F5（SMART/温度前后差分）

**Files:**
- Modify: `offline-stress-pkg/stress-lib-report.sh`（新增 `rp_health_row`/`rp_health_table`，`rp_verdict_tier` L1 段 1240-1256，`rp_write_report_tier` 新增章节）
- Test: `tools/dev/stress/tests/test-report-tier.sh`（新增 2 段）

**Interfaces:**
- Consumes: Task 2 的 `smart-before.txt`（Task 2 在 `cmd_start` 里调用 `smart_snapshot "$dir/smart-before.txt"`，位置在 `devices.txt` 写完之后、进程启动之前）、Task 3 的 `smart-after.txt`。
- Produces:
  - `rp_health_row <任务目录> <指标名>` → `前<TAB>后<TAB>增量`，任一缺失写 `未采集`
  - `rp_health_table <任务目录>` → 逐行 TSV：`指标<TAB>前<TAB>后<TAB>增量`
  - 指标键：`percentage_used`、`media_errors`、`available_spare`、`Composite Temperature`、`Data Units Written`
  - 新渲染变量 `R_TV_HEALTH_BAD`（`media_errors` 增量 >0 时为非空）

- [ ] **Step 1: 写失败用例**

1. 造 `smart-before.txt`/`smart-after.txt`（含 `media_errors : 0` → `2`、`percentage_used : 3%` → `3%`）：断言 `rp_health_table` 输出中 `media_errors` 行增量为 `2`，结论为 `不通过`（L1 原因含 `media_errors 增量`）。
2. 两个文件都缺失：断言报告章节出现 `未采集`、结论不因健康数据缺失而变化（与不含 SMART 的同一目录结论逐字一致）。

- [ ] **Step 2: 跑用例确认失败**

Run: `bash tools/dev/stress/tests/test-report-tier.sh`
Expected: FAIL（`rp_health_table: command not found`）。

- [ ] **Step 3: 实现解析**

`rp_health_row`：`nvme smart-log` 与 `smartctl -a` 的键值形态都要吃（`key : value` / `key  value` / `Key: value` 冒号两侧空白不定），`awk -F'[:[:space:]]+'` 归一后按名取值；`available_spare` 与 `percentage_used` 去掉 `%`；`Data Units Written` 保留原串。before 或 after 取不到 → 整行 `未采集`。

- [ ] **Step 4: 接进判定与报告**

- L1：`R_TV_HEALTH_BAD` 非空 → `l1` 追加 `<任务> media_errors 增量 N（介质健康）`，结论落 `fail_func`。
- `percentage_used` 增量 >0 → 只写警告行，不改结论。
- `rp_write_report_tier` 在"磁盘/介质"章节后新增表格：`| 指标 | 开始 | 结束 | 增量 |`，缺失整表写 `未采集（无 nvme-cli/smartctl 或未生成 smart-before/after）`。

- [ ] **Step 5: 跑用例确认通过**

Run: `bash tools/dev/stress/tests/test-report-tier.sh`
Expected: `PASS test-report-tier`。

---

### Task 7: 全量回归 + legacy 逐字对照 + 语法门禁

**Files:**
- Modify: 只在发现回归缺陷时改测试或实现（不放宽断言）
- Test: `tools/dev/stress/tests/*.sh`（只追加断言，不改既有期望值）

**Interfaces:**
- Consumes: Task 1–6 全部产物。
- Produces: 一份可复现的回归结论（终端输出即可，不落文件）。

- [ ] **Step 1: 全量用例**

Run: `bash tools/dev/stress/tests/run-all.sh`
Expected: `ALL PASS (9 个用例)`（含新增 `test-collect.sh`）。

- [ ] **Step 2: 语法门禁**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\check-shell.ps1`
Expected: 0 违规、0 解析失败。

- [ ] **Step 3: legacy 逐字对照（人工闸门）**

Run: `git diff --stat -- tools/dev/stress/tests/test-report-tier.sh` 与 `git diff -- tools/dev/stress/tests/test-report-tier.sh`
Expected: 差异只有**新增**用例块与测试数据；`legacy`/`旧档位` 相关的既有 `assert_*` 期望值一行未改。

- [ ] **Step 4: classic argv 闸门复核**

Run: `bash tools/dev/stress/tests/test-disk-engine.sh`
Expected: `PASS test-disk-engine`（第 9 条 argv 逐字断言必须原样通过）。

---

### Task 8: 文档同步 + VERSION 1.8.0 + 双 zip + 包内校验

**Files:**
- Modify: `offline-stress-pkg/README.md`、`offline-stress-pkg/operation-manual.md`、`docs/命令执行逻辑.md`、`offline-stress-pkg/VERSION`
- Create: `offline-stress-pkg.zip`、`offline-stress-pkg-v1.8.0.zip`（仓库根，覆盖 `offline-stress-pkg.zip`，保留 `v1.7.1` 旧包）

**Interfaces:**
- Consumes: Task 1–7 的最终实现。
- Produces: 两个内容一致的 zip（顶层目录 `offline-stress-pkg\`）。

- [ ] **Step 1: 改 VERSION**

`offline-stress-pkg/VERSION` → `1.8.0`（单行，无 BOM，保留行尾换行）。

- [ ] **Step 2: 文档同步（三处口径必须一致）**

- `README.md`：fio 章节改写（`stonewall` 段串行、`filename_format` 每 job 唯一、占用 = `size × numjobs = quota`、介质分档 128/4 与 32/1、`ramp_time`/`allrandrepeat`/JSON/带宽日志、冒烟文件大小校验、数据文件清理位置）；新增「PSI 区间均值」「介质健康增量」「趋势三件套」三段；明确「classic(buffered) 与 fio(direct) IO 指标不可横向比较」。
- `operation-manual.md`：§13/§14 阈值表按新口径重写（CPU 利用率≥75 且 some 区间均值>0；内存 full<1% 且高于 zoneinfo 低水位；磁盘 busy≥90 或写均值≥500MB/s；full>20% 记 thrashing；72h 段内主判据、段间差异仅警告）；真机冒烟三条命令的判据同步。
- `docs/命令执行逻辑.md`：`monitor.csv` 列清单（追加 `psi_*_total` 6 列与每盘 3 列）、判定链路（采集 → 区间均值 → 四层判定 → 结论）。

- [ ] **Step 3: 打包**

```powershell
Compress-Archive -Path 'offline-stress-pkg' -DestinationPath 'offline-stress-pkg.zip' -Force
Copy-Item 'offline-stress-pkg.zip' 'offline-stress-pkg-v1.8.0.zip' -Force
```

- [ ] **Step 4: 包内校验**

```powershell
$z = [System.IO.Compression.ZipFile]::OpenRead("$PWD\offline-stress-pkg.zip")
($z.Entries | Measure-Object).Count          # 期望 93（与 v1.7.1 同，无新增文件）
$z.Entries | Where-Object { $_.FullName -notlike 'offline-stress-pkg/*' }   # 期望空（顶层目录唯一）
$z.Entries | Where-Object { $_.FullName -match 'tools/dev|tests/' }         # 期望空（dev 测试不进包）
$z.Dispose()
Get-FileHash offline-stress-pkg.zip, offline-stress-pkg-v1.8.0.zip -Algorithm SHA256   # 两个哈希必须一致
```

再从 zip 里解出 `offline-stress-pkg/VERSION` 确认为 `1.8.0`。

- [ ] **Step 5: 交付说明交回主会话**

汇报要点：6 处改动各自的判定变化、偏差记录 D1–D4、回归结果（用例数 + 门禁）、包大小与哈希、仍需真机验证的项（fio 实际 QD/带宽、SMART 增量、温度采集、PSI 是否可用）。
