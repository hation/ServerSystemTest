# 压测工具链符合性修正（v1.8.0）设计增量

- 日期：2026-12-23
- 前置：`2026-12-23-stress-tier-upgrade-design.md`（v1.7.x 已实现）
- 触发：联网核对 fio / PSI 的公开方法论后发现 6 处偏差，其中 4 处会让结论不可信

## 0. 调研结论摘要（带出处）

| # | 我们当时的做法 | 公开事实 | 影响 |
| --- | --- | --- | --- |
| R1 | 以为 4 个 `[段]` 依次跑 | fio 默认**并行**执行同文件内所有 job，只有 `stonewall` 是串行点（fio_doc） | 40/25/20/15 时间切片不存在；四段同时对同一区域读写，分段带宽无意义 |
| R2 | 认为占用 = `numjobs × size = --hdd-bytes` | `size` 是**每 thread**，且按 `filename` 文件数平分；单文件 + numjobs=2 → 文件 = `size` = hdd/2 | 实际只占一半；extreme 只填 ~35%，报告却写"已覆盖" |
| R3 | 4 段共用 `filename` + `unlink=1` | `unlink` 是"job 结束即删"，逐 job 执行 | 最先结束的段删文件，其余写匿名 inode；若串行则读段读空洞 |
| R4 | extreme 同盘两任务 `filename=fio-<dev>.dat` | 同名文件被两个进程互相 truncate/unlink | 吞吐数字不可信 |
| R5 | CPU 饱和 = `some avg10≥50 的采样占比≥60%` | 内核补丁说明：利用率 100% 且压力为 0 才是"完美利用"（每核一个可运行线程时 `some≈0`） | **方向性错误**：完美满载被判"压不到位" |
| R6 | 30s 采 `avg10`；阈值 50；`MemAvailable>10%`；PSI io 判盘饱和；3×24h 段间差异直接降级 | ① 窗口(10s) < 采样(30s)，2/3 时间盲区，业界要求窗口 ≥4× 采样；② 阈值 50 无出处（systemd-oomd 用 full≥60% 持续 30s；lmkd 用 some 7%/full 70%）；③ 内核只有 `min_free_kbytes ≤ lowmem 5%`，无"留 10% 可用"建议；④ PSI 作者：io 压力统计"所有 IO 延迟"而非竞争，`%util` 对 SSD 无效；⑤ 段间差异无任何公开方法学 | 双向误判 + 方法差异被当成机器差异 |
| R7 | 缺 `ramp_time`、JSON/带宽日志、SMART/温度前后差分 | L10 run-in 做法 = fio + 稳态 + **SMART 增量**；`ramp_time` 是 fio 明确推荐项 | 72h"零错误、带宽漂亮"但盘几乎没被老化 → 假通过 |

保留不动的正确决策：`direct=1` + `libaio`（4.19 无 io_uring）；24/48/72 三档（24h 是事实下限，no normative number）；分桶+归一化斜率与 SNIA 稳态判据同源；内存 `strict` 闸门；日志按盘命名；导出完整性校验。

## 1. 目标 / 非目标

**目标**：让"通过/不通过"的结论能被公开方法论支持——数据采集无混叠、fio 负载真的落到盘上、判定不出现方向性错误、观测能证明盘真的被老化。

**非目标**：不做性能打分（不追求 IOPS 跑分）；不引入 io_uring（内核 4.19 不支持）；不替换 `stress` 的 CPU/内存模型；不改菜单 1–10 与旧档位判定口径。

## 2. F1：fio job 结构重做（阻断）

**段串行**：四个 job 段全部加 `stonewall=1`（段间等待前一段退出）。

**文件与占用口径**（唯一权威公式）：

```
每段每 job 文件大小 size = quota / (段数 × numjobs)
总占用 = 段数 × numjobs × size = quota
```

- 文件名必须**每段每 job 唯一**：`filename=<挂载点>/fio-<任务ID>-<dev>-<段名>-<jobnum>.dat`（`任务ID` 取 oneclick 的任务号，保证 extreme 同盘两条任务不撞名）。
- **去掉 `unlink=1`**；任务收尾统一 `rm -f <挂载点>/fio-<任务ID>-<dev>-*.dat`（成功与失败都要清），并在 `error.log` 记一行清理结果。
- `quota` 来源：classic 档 = `--hdd-bytes`；extreme = 挂载点可用空间 × `DISK_BYTES_RATIO_PCT`%（下限 10G）。跑前用 `df` 复核 `quota × 1.05 ≤ 可用`，否则降 quota 并记日志。
- **冒烟闸门增强**：冒烟后断言"实际文件总大小 ≈ 预期"（误差 >5% 判失败 → 回落 classic），堵住"参数写对但 fio 实际没写那么多"。

**介质分档参数**（新增探测，`QUEUE_ROOT` 默认 `/sys/block`）：

| 介质判定 | 判据 | iodepth | numjobs | 附加 |
| --- | --- | --- | --- | --- |
| NVMe | 设备名匹配 `nvme*` | 128 | 4 | `offset_increment=size`（各 job 不重叠） |
| SATA SSD/HDD | `queue/rotational`=0 或 1 | 32 | 1 | — |
| 未知 | 兜底 | 32 | 1 | run-config 记 `介质: 未知` |

**老化范式**（保留四段以便分段归因，但语义修正）：
1. `[precond]` `rw=write bs=128k`：作为预条件，把 quota 写满一遍（`ramp_time` 后开始计时）；
2. `[seq-read]` `rw=read bs=1M`：读上一段写下的真实数据；
3. `[rand-read]` `rw=randread bs=4k`；
4. `[rand-write]` `rw=randwrite bs=4k`（在已写区域原地覆写，模拟稳态）。

时间比例仍为 40/25/20/15（`--time_based --runtime` 按比例切分），但每段至少 5 秒。

**必加参数**：`ramp_time`（每段 `max(5, 段时长×10%)` 秒）、`allrandrepeat=0`、`norandommap` 保持默认（老化要看覆盖率）、`verify=0`、`continue_on_error=0`（首错即退）、`--output-format=json`、`--write_bw_log=<结果目录>/fio-bw-<dev>` + `--log_avg_msec=1000`。

## 3. F2：PSI 采集补 `total`（消除混叠）

在 monitor.csv **最末尾**（温度列之后）追加 6 列：

```
psi_cpu_some_total,psi_cpu_full_total,psi_mem_some_total,psi_mem_full_total,psi_io_some_total,psi_io_full_total
```

单位微秒（内核原值），缺失写 `NA`。报告用**区间精确均值**：`Δtotal / Δt × 100%`，不再用"avg10≥阈值 的采样占比"。既有 9 个 `avg*` 列保留（兼容 + 人看趋势）。

## 4. F3：判定口径修正（阻断）

| 资源 | 旧判据 | 新判据 |
| --- | --- | --- |
| CPU 饱和 | `some avg10 ≥50 的占比 ≥60%` | `cpu_usage` 均值 ≥75% **且** `psi_cpu_some` 区间均值 >0；`some` 区间均值仅作趋势记录。**并在报告加一句判定说明**：`some≈0 且利用率≈100% 表示完美利用（每核一个可运行线程），不判为"未压到位"` |
| 内存饱和 | `mem_used` ±5% 且 `avail>10%` 且 `some` 有读数 | `psi_mem_full` 区间均值 <1% **且** `MemAvailable` 高于 `zoneinfo` 的 `low` 水位汇总（`LOW_WATER_MIB`，读 `/proc/zoneinfo` 的 `low`×`page_size`，取所有 zone 之和，读不到则回退 5% MemTotal 并标注"回退口径"）；`mem_used` ±5% 降级为"加载成功"记录项 |
| 磁盘饱和 | 写带宽阈值 + `some≥50 占比` | 主判据：`/proc/diskstats` 的 `w_await` 与 `aqu-sz` 相对基线显著上升 **或** 写带宽达到该介质基线的 ≥85%；PSI io 仅作"应用被拖慢"的辅证；报告显式标注 `引擎: classic(buffered) / fio(direct)` 且声明**两者 IO 指标不可横向比较** |
| 阻塞判定 | 无 | 任一资源 `full` 区间均值 >20% 记"该资源已 thrashing"，直接进结论原因 |

## 5. F4：72h 周期性口径修正（避免误杀）

- 主判据改为"**每一段段内都无劣化**"：三个 24h 段各自算斜率/极差比，全部达标才算通过；
- 段间差异**降级为警告**：输出"段间差异 X%（阈值 Y%）→ 建议复测"，**不再**把 `pass/conditional` 降为 `fail_trend`；
- 段间差异若要参与判定，必须在报告中同时给出"段内达标"结论，否则只作信息。

## 6. F5：SMART / 温度前后差分

- 新任务开始前与结束后各采一次：`nvme smart-log <dev>`（或 `nvme id-ctrl`）、`smartctl -a <dev>`；落 `smart-before.txt` / `smart-after.txt`；命令缺失则写"未采集（无 nvme-cli/smartctl）"，不阻断。
- 报告新增「介质健康增量」表：`percentage_used`、`media_errors`、`available_spare`、`Composite Temperature`、`Data Units Written` 的前后值与增量；缺失写"未采集"。
- 判定：`media_errors` 增量 >0 → 直接判"不通过（功能）"；`percentage_used` 增量超过预期（按 quota 与 TBW 估算）→ 记警告。

## 7. F6：趋势三件套

长稳档每个指标同时输出：
1. 归一化斜率（现有实现）；
2. `(max−min)/mean`（SNIA 20% 口径）；
3. 首尾窗均值差（首 1h vs 末 1h）。

判定：斜率超阈值 **或** 极差比 >20% **或** 首尾窗差超阈值，即记该指标劣化（三者任一命中，报告需注明是哪一项）。

## 8. 兼容与版本

- 旧档位（legacy）判定与结论字符串**继续逐字不变**；新判据只在 `soak`/`extreme` 生效。
- monitor.csv 只追加列（本次追加 6 列在最末尾），前 9 列、每盘列、PSI 9 列、温度列位置不变。
- fio 默认仍为 `classic` 引擎（`--disk-engine` 未指定时不启用 fio），因此菜单 1–10 行为不变。
- 版本：`1.7.1 → 1.8.0`（采集列与判定口径变更，属功能/行为增量）。

## 9. 验收要点

- dev 回归全绿，并新增：fio job 文件含 `stonewall`、文件名唯一、无 `unlink`、`size` 满足占用公式；冒烟"文件大小不符"能回落；PSI `total` 列与区间均值算法；CPU 完美利用用例不判"未压到位"；`full` 区间判定；72h 段内主判据 + 段间仅警告；SMART 缺失不阻断且报告写"未采集"。
- legacy 批次报告与 v1.7.1 逐字一致（除生成时间）。
- 真机冒烟三条命令的判据同步更新到文档。
