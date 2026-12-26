# 服务器健康巡检 · 使用手册

面向现场工程师。按"你手上是什么情况"直接跳场景，每个场景都给：目的、前置、能直接复制的命令、预期产物、怎么读结论、常见失败怎么处置。

- 逐参数速查 → `docs/cli-reference.md`
- 完整现场流程与排障细节 → `docs/operation-manual.md`
- 每条判定的处置手册 → `docs/runbook/<判定 id>.md`

约定：`<包目录>` 指解包后的 `server-health-pkg`；U 盘挂载点示例用 `/media/user/USB`，实际以 `lsblk -f` / `mount` 为准；`******` 表示口令占位，**永远不要把真实口令写进命令或任何文件**。

---

## 一、30 秒判断该看哪一节

| 你现在的处境 | 去哪 |
| --- | --- |
| 刚到现场，只想尽快知道这台机器有没有问题（≤90 秒出结论） | 场景① 到场先快检 |
| 怀疑硬件问题（掉盘 / 网口消失 / 内存报错 / 风扇狂转），要把完整证据发回内部 | 场景② 全量取证并发回 |
| 刚换了件 / 改了 BIOS / 升级了驱动，要向客户证明"真的变好了" | 场景③ 修前修后基线对比 |
| 机器进不去系统，只能用 U 盘引导 Linux Live 现场跑 | 场景④ U 盘 Linux Live |
| 只能进 WinPE/FirPE，或手上只有 BMC 管理口 | 场景⑤ 只跑带外再合并 |
| 已经有一份采集结果目录，只想重新出一份报告 / 合并成正式报告 | `docs/cli-reference.md` 的 `Merge-Health.ps1` 与菜单 9 |

三条前提（所有场景都适用）：

1. **以 root 跑带内**。普通账号会让 `dmidecode`/`smartctl`/`dmesg`/`/dev/ipmi0` 相关判定全部退成 SKIP。
2. **输出目录必须在可写介质上**（建议就放同一张 U 盘）。工具只写你指定的或默认的 `./server-health-out`，**不会**悄悄改写到 `/tmp` 或 `/var/lib`。
3. **路径含空格必须加引号**：`--out "/media/user/My USB/sh-out"`。

---

## 二、五个典型场景

### 场景① 到场先快检（≤90 秒给结论）

**目的**：用最短时间拿到"这机器有没有必须马上处理的问题"，先贴工单再深挖。

**前置条件**：能进 Linux shell；包已解压到 U 盘或本机；有 root。

**命令**：

```bash
cd "/media/user/USB/server-health-pkg"
sudo bash health.sh verify-pre --out /media/user/USB/sh-out     # 1) 采集前自检（7 项门禁）
sudo bash health.sh snapshot --out /media/user/USB/sh-out       # 2) 快检（默认就是 --fast）
```

**预期产物**：`/media/user/USB/sh-out/server-health-<机器标识>-<时间戳>/`，其中 `phase-pre/` 下有 `summary.txt`、`health.json`、`report.html`、`NEXT-STEPS.txt`、`findings.tsv`、`facts/`、`raw/`；run 目录下有 `manifest.sha256` 与两档交付包。

**怎么读结论**：

- 先看退出码：`0` = 无 FAIL（可有 WARN）；`1` = 有 FAIL；`2` = 参数或运行错误（**不要**当通过）。
- 再看终端最后那块醒目输出：`总判定：FAIL/WARN/PASS    FAIL x / WARN y / SKIP z`。
- 最后一页结论：`cat /media/user/USB/sh-out/server-health-*/phase-pre/summary.txt`。

**常见失败与处置**：

| 现象 | 处置 |
| --- | --- |
| `verify-pre` 有 FAIL | 按 FAIL 行补齐（缺 gawk、输出不可写、空间不足、Profile 缺失），再跑快检 |
| `$'\r': command not found` | `.sh` 被 Windows 编辑器改成 CRLF，转回 LF |
| 报告里 SKIP 一大片 | 没用 root；`sudo bash health.sh ...` 重跑 |
| 退出码 `2` 且提示输出目录不可用 | U 盘写保护 / 只读挂载 / 权限；放开写保护或换 `--out` |

---

### 场景② 疑似硬件问题做全量取证并发回内部

**目的**：拿到逐盘 SMART、全设备 `lspci -vv`、全部传感器这类"深水区"证据，让后端/研发能远程判断。

**前置条件**：场景①的快检已经在**同一个** `--out` 下跑过（全量会复用那个 run 目录，把快检结果留档到 `history/fast/`，不会出现两套互相矛盾的结论）。

**命令**：

```bash
cd "/media/user/USB/server-health-pkg"
sudo bash health.sh full --out /media/user/USB/sh-out           # 全量取证（T1）
```

**预期产物**：同一个 run 目录下 `phase-pre/` 被全量结果刷新（快检产物在 `history/fast/`），`raw/` 明显变大；run 目录下新增/刷新 `server-health-<id>-<ts>.tar.gz`（内部全量）与 `server-health-summary-<id>-<ts>.zip`（对外精简）；`manifest.sha256` 一并更新。

raw 超过 200MB 时会裁剪：**非关键文件**保留头尾各 200 行，中间插一行 `[已裁剪]`，说明写在 `raw/RAW-TRIM-NOTICE.txt` 与 `summary-raw-trim.txt`；`findings.tsv` / `facts/` 引用的**关键证据一个字节都不裁**。

**怎么读结论**：和快检一样看退出码与 `summary.txt` 三段；快检里写「快检不含该项，请用 full 补齐」的 SKIP（如 `PCI-*`、光模块 `NET-006/007`）这时应变成 PASS/WARN/FAIL。

**常见失败与处置**：

| 现象 | 处置 |
| --- | --- |
| `full` 新建了另一个 run 目录 | 说明"上一轮同阶段快检"的 `.sh-run-meta` 不匹配（`--out` 不同、`--phase` 不同或 `machine_id` 变了），属正常兜底；想看留档就用同一个 `--out` + 同一阶段连着跑 |
| SMART 依然全 SKIP | 缺 `smartctl`（smartmontools）或没有 root；离线装包装好再跑 |
| 全量耗时过长 | 属正常（逐盘 SMART 有超时保护）；单盘慢可用环境变量把 `SH_STO_SMART_TIMEOUT` 调大 |

**发回内部**：拷整个 run 目录（含 `manifest.sha256`）或直接发 `server-health-*.tar.gz`。

```bash
scp -r /media/user/USB/sh-out/server-health-* ops@10.0.0.9:/incoming/
```

---

### 场景③ 换件/改配置前后做基线对比

**目的**：用同一把尺子证明"改完之后真的变好了"，而不是凭手感。

**前置条件**：修复前必须先跑一次 `pre` 阶段并保存基线；基线目录**必须外置**（放 U 盘或工作目录），否则重装/清盘后基线一起没了。

**命令**：

```bash
cd "/media/user/USB/server-health-pkg"

# 修复前（pre 阶段：默认就保存基线，等价于加了 --baseline-save）
sudo bash health.sh snapshot --out /media/user/USB/sh-out \
     --phase pre --baseline-dir /media/user/USB/sh-baseline

# 修复后（post 阶段：默认先对比再保存，等价于加了 --baseline-compare）
sudo bash health.sh snapshot --out /media/user/USB/sh-out \
     --phase post --baseline-dir /media/user/USB/sh-baseline

cat /media/user/USB/sh-out/server-health-*/diff.txt        # 只看「退化」行
```

**预期产物**：`<run>/diff.txt`（前后差异）、`<run>/baseline/<时间戳>.json`（本次 run 内的基线副本）、以及基线目录里 `<基线目录>/<machine_id>/<时间戳>.json` 逐次累积。

**怎么读结论**：`diff.txt` 里"退化"才是要处理的（判定从 PASS/WARN 掉到更差的状态、固件/内核/驱动版本变化、设备清单减少、错误计数与 SMART 增量上升）。**判定项从 PASS 退成 SKIP 也算退化**——那是失去了判定能力，不是"变干净了"。

配套命令：

```bash
sudo bash health.sh baseline list --baseline-dir /media/user/USB/sh-baseline   # 每台机器有几份基线
sudo bash health.sh baseline dir  --baseline-dir /media/user/USB/sh-baseline   # 基线目录的绝对路径
```

**常见失败与处置**：

| 现象 | 处置 |
| --- | --- |
| 没生成 `diff.txt`，终端提示"基线目录里还没有本机历史基线" | 先跑一次 `pre` 阶段（默认存基线），再做 `post` |
| 对比结果离谱（把别的机器当成本机） | 机器 SN 是占位串（`APP-003` WARN）；先补录 BIOS Product Serial，或用 `--machine-id <固定ID>` 统一口径 |
| 基线目录不可写 | 用 `--baseline-dir` 指到 U 盘；工具不会降级到 `/tmp` |

---

### 场景④ U 盘 Linux Live 现场跑（含只读/写保护、路径含空格）

**目的**：目标机进不去系统，或不想在系统盘上留任何痕迹时，用 Live 环境做完整巡检。

**前置条件**：U 盘能引导进 Linux Live；Live 里能挂载到包所在分区；有 root。

**命令**：

```bash
lsblk -f                                     # 1) 确认 U 盘设备与文件系统
mount | grep -i media                        # 2) 确认挂载点（示例 /media/user/USB）
cd "/media/user/USB/server-health-pkg"       # 3) 进包目录（路径含空格必须加引号）
sudo bash health.sh verify-pre --out "/media/user/My USB/sh-out"    # 4) 自检
sudo bash health.sh snapshot   --out "/media/user/My USB/sh-out"    # 5) 快检
sudo bash health.sh full       --out "/media/user/My USB/sh-out"    # 6) 需要时补全量
```

Live 环境会被自动识别（报告里 `模式 live`，并记录根文件系统是 squashfs/iso9660 还是已安装系统），不需要手工开关。

**预期产物**：与场景①/② 相同，全部落在 U 盘上（证据不会随重启消失）。

**必须注意的四点**：

1. **写保护**：U 盘写保护开关 / 读卡器只读会让写入探针失败，工具会直接中止并给中文原因（"介质写保护"），不会悄悄换目录。放开开关后重跑。
2. **路径含空格**：工具内部按空格处理，但 shell 那一层不加引号会被拆成两个参数。所有路径都加引号。
3. **别把输出放 `/tmp`**：Live 的 `/tmp` 在内存里，重启即丢。工具也拒绝写 `/`、`/proc`、`/sys`、`/dev`、`/etc`、`/boot`、`/usr`、`/bin`、`/sbin`、`/lib`、`/lib64`、`/var/lib`；写 `/opt`、`/root`、`/var` 会**允许但 WARN**（提醒你证据落在系统盘上）。
4. **重装/清盘前的门禁**：

```bash
sudo bash health.sh verify-pre --snapshot-dir "/media/user/My USB/sh-out/server-health-<id>-<ts>"
```

退出码 `0` = 完整（`summary.txt`/`health.json`/`report.html`/`NEXT-STEPS.txt`/`findings.tsv`/`facts/`/`raw/`/`manifest.sha256` 齐全），可以进重装；`1` = 不完整，逐项列出缺什么，先补齐。**重装前把整个 run 目录和外置基线目录一起留在 U 盘上。**

> 真 U 盘、真写保护开关、真只读挂载必须现场验证一遍；夹具覆盖不到介质行为。

---

### 场景⑤ Windows/WinPE 只跑带外，再与带内合并出对外报告

**目的**：机器进不去系统（或只有 BMC 管理口能用）时，用 BMC 侧数据出结论；有能力时再与 Linux 侧带内结果合并成一份完整报告。

**前置条件**：Windows PowerShell 5.1（Win10/11、Server 2016+）；BMC 管理口可达；一个只读账号。

**第一步：采带外（正常 Windows）**

```powershell
$env:SH_BMC_USER = 'svc-oob'
$env:SH_BMC_PASS = '******'          # 口令只从环境变量或交互输入进，不进命令行历史、不落盘
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 `
    -Address 192.168.1.20 -Out D:\oob -SkipCertCheck
```

**第一步（备选）：只能在 WinPE 里**

```bat
set SH_BMC_ADDR=192.168.1.20
set SH_BMC_USER=svc-oob
set SH_BMC_PASS=******
set SH_WINPE_OUT=D:\oob
windows\Invoke-WinPE.cmd -Protocol Ipmi -Out D:\oob
```

`Invoke-WinPE.cmd` 会自己判定环境并三选一：① 有 PowerShell → 转调 `Collect-Bmc.ps1`；② 没有 PowerShell 但有 `ipmitool.exe` → 只跑只读 IPMI 命令；③ 两者都没有 → 打印中文手工清单（抄进工单）。分支②③ **恒退 0**，环境不全也不中断重装流程。

**第二步：合并出正式报告（把 Linux 侧 run 目录拷到 Windows）**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 `
    -RunDir 'D:\sh-out\server-health-<机器>-<时间>' -OobDir D:\oob -Out D:\report
```

只有带外数据时：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -OobDir D:\oob -Out D:\report
```

**预期产物**：`D:\report\` 下的 `summary.txt` / `health.json` / `report.html` / `manifest.sha256` / 两档交付包（`-Mode` 可只出 `internal` 或 `external`）。

**怎么读结论**：合并**不重新判定**——带内判定来自 Linux 侧 `findings.tsv`，带外只判 `BMC-002/003/004/005/006`。跨来源同 id 时严重者胜并在 summary「合并冲突」段列出；只有带外时 summary 会明确写"未做带内采集"，绝不假装带内 PASS。

**常见失败与处置**：

| 现象 | 处置 |
| --- | --- |
| 退出码 `2`「带外目录里找不到 findings.tsv」 | 把 `Invoke-WinPE.cmd` 分支② 的 `raw` 目录当成了 `-OobDir`；回 Windows 用 `Collect-Bmc.ps1 -Protocol Ipmi` 重采一次 |
| 退出码 `2`「机器身份不一致」 | 先确认是否同一台；是同一台但口径变了（重装前占位 SN、用过 `--machine-id`、换过 BMC 主板）才加 `-AllowMachineMismatch`；不确定就分开合并 |
| 带外全 SKIP | 看 `D:\oob\phase-oob\raw\oob-unreachable.txt`；确认网段/Redfish 开关/IPMI over LAN/账号权限；自签证书加 `-SkipCertCheck`；BMC 慢加 `-TimeoutSec 20` |
| `BMC-004` SKIP「分页未全量」 | Redfish 只取到首页；改 `-Protocol Ipmi` 或在 BMC Web 导出完整 SEL 人工确认 |
| `BMC-003` SKIP「单 PSU」 | 确认机型是否本就单电；设计双电却只识别到 1 路要查供电与 PSU 状态 |

> 真 BMC、真 WinPE 必须现场验证一遍：Redfish 是否开启、IPMI over LAN 是否允许、WinPE 里 PowerShell 是否为可选组件（决定走哪个分支）。

---

## 三、怎么读报告

### 3.1 `summary.txt` 三段

| 段 | 内容 | 怎么用 |
| --- | --- | --- |
| 一、总判定 | 总判定（`PASS`/`WARN`/`FAIL`/`不可用`）+ 一句说明 + 五态统计 `PASS/WARN/FAIL/INFO/SKIP（共 N 项）` | 先看这一行，决定"能不能上线/要不要停机" |
| 二、关键 FAIL 与 WARN | 按严重度排序的条目，每条给 `实际 / 期望 / 证据 / 影响 / 建议 / 手册 / 来源` 七行 | 每条按"证据"定位现场、按"手册"处置 |
| 三、统计与资产 | 采集器状态、SKIP 清单（含原因）、OS/内核/BIOS/BMC/SecureBoot、资产计数、指标计数、raw 说明、交付包位置 | 确认"没结论"的部分到底是"没查"还是"没问题" |

### 3.2 总判定口径

- 有任一 `FAIL` → `FAIL`（退出码 `1`）；
- 否则有 `WARN` → `WARN`（退出码 `0`）；
- 否则 `PASS`（退出码 `0`）；
- **全部判定项都被跳过** → 总判定写 `不可用`（不是 PASS），提示以 root 重跑。

硬口径：**`SKIP > 0` 时不会说"无异常"**。summary 会写「其中 N 项因缺数据源未判定，结论仅覆盖已判定项」；只有 `SKIP=0` 才允许出现"无异常"。

### 3.3 五态含义

| 状态 | 含义 | 处理预期 |
| --- | --- | --- |
| `PASS` | 有数据且符合期望 | 无需动作 |
| `WARN` | 命中预警条件（劣化趋势、失去冗余、配置偏差） | 记录并规划处理，不一定停机 |
| `FAIL` | 命中故障条件，业务可能已受影响 | 按 runbook 处置，优先 P0 |
| `INFO` | 告知类（如运行在虚拟机、装配与 Profile 不一致但属裸机） | 只作说明，不是故障 |
| `SKIP` | 没数据/没权限/没工具，**无法判定** | 必须看原因；补权限或工具后复跑 |

`SKIP` 不是通过。快检不含的项（`PCI-*`、光模块 `NET-006/007`）原因里会写明「快检不含该项，请用 full 补齐」。

### 3.4 证据路径怎么用

`findings.tsv` 是 11 列 Tab：`id status severity title actual expected evidence impact hint runbook source`。

- 第 7 列 `evidence` 形如 `raw/dmesg.txt:120-135、raw/lspci-vv.txt:88`，行号可直接对上 `raw/` 里的文件（被裁剪过的文件保留头尾，中间有 `[已裁剪]` 标记行，行号仍可对齐）；
- 第 9 列 `runbook` 就是 `docs/runbook/<id>.md` 的相对路径；
- `facts/*.tsv` 是"归一化事实"（5 列：`key value source evidence excerpt`），判定只读这里，排查时比 raw 好读。

### 3.5 `NEXT-STEPS.txt` 怎么用

`phase-*/NEXT-STEPS.txt` 是给现场的行动清单，五段：

1. **证据在哪里**：结论、机器可读结论、报告、raw、manifest 的绝对路径；
2. **必看的 FAIL 条目**：逐条列 `实际 / 证据 / 手册`，并给"先 P0 再 P1"的顺序；
3. **怎么发给别人**：对外精简包 / 内部全量包 / 只贴 `summary.txt` 三种方式，以及"附上 `manifest.sha256`"；
4. **怎么做前后对比**：本次是否已写基线、是否已产出 diff、重装前要把谁拷到 U 盘；
5. **U 盘 / WinPE 场景下一步**：带外该用哪条命令、合并该用哪条命令。

对外精简包里的同名文件会把发送方的本机绝对路径替换成 `<运行目录>` / `<输出目录>`。

---

## 四、交付包怎么发

| 发什么 | 文件 | 内容 | 什么时候发 |
| --- | --- | --- | --- |
| 只贴文字 | `phase-*/summary.txt` | 一页结论三段 | 贴工单/IM，最快 |
| **对外精简包（默认优先）** | `server-health-summary-<id>-<ts>.zip` | `summary.txt` + `health.json` + `report.html` + `NEXT-STEPS.txt` + `evidence/`（**只含 FAIL/WARN 引用的证据**，逐行脱敏） | 发给客户/对接人 |
| 内部全量包 | `server-health-<id>-<ts>.tar.gz` | 上述三件 + `facts/` + `raw/` **全量** | 对方是内部研发/厂商，要完整现场证据 |
| 完整性校验 | `manifest.sha256` | run 目录逐文件摘要 | **每次都一并附上**，对方可核对未被改动 |

- 目标机没有 `zip` 命令或 zip 打包失败时，对外包自动退化为同名 `.tar.gz`（内容相同），不算失败。
- 给人看的正式报告是 `report.html`：自包含（内联样式）、无外链、无外部字体，双击浏览器打开，不需要联网。
- **不能外发的**：`raw/` 原始输出（可能含主机名、IP、路径、账号名）、内部全量包、`facts/`、以及任何你自己加进 run 目录的截图/凭据文件。对外只发精简包。
- 脱敏是兜底不是许可：`password|passwd|token|secret|authorization|private key|psk` 命中即整行/整格替换，但仍不要在采集现场把口令打进任何命令或文件。

---

## 五、失败与排障

### 5.1 BMC 不可达

现象：`Collect-Bmc.ps1` 退出码 `1`，带外 `BMC-005` 为 SKIP，`bmc.available=no`，报告带外部分全是 SKIP。

```powershell
Get-Content .\oob\phase-oob\raw\oob-unreachable.txt         # 中文总原因
Get-Content .\oob\phase-oob\raw\oob-redfish-error.txt       # 走 Redfish 时的服务根返回码
Get-Content .\oob\phase-oob\raw\oob-ipmi-unreachable.txt    # 走 IPMI 时的探活失败原因
```

处置顺序：`ping <BMC-IP>` 确认同网段 → 确认 BMC 开启 Redfish（老固件常默认关，改 `-Protocol Ipmi`）→ 确认允许 IPMI over LAN → 确认只读账号有 SEL/传感器读权限 → 自签证书加 `-SkipCertCheck`、慢则 `-TimeoutSec 20` → 全都不通就按 `Invoke-WinPE.cmd` 分支③ 的清单在 BMC Web 导出 SEL 并截图。

**不要**把"带外全 SKIP"当成"BMC 正常"。

### 5.2 SEL 分页（只取到首页）

现象：带外 `BMC-004` SKIP，标题形如"BMC SEL Critical 事件未判定（分页未全量）"，`raw\redfish-sel-paged.txt` 写明条目总数与首页条数。

原因：Redfish 的 LogServices 响应带 `Members@odata.nextLink`，首页没有 Critical 不等于整段没有，工具故意不写计数（写 0 就是假绿 P0）。处置：改 `-Protocol Ipmi`（`sel elist` 单次全量），或在 BMC Web 导出完整 SEL 人工确认。

### 5.3 单 PSU

现象：`BMC-003` SKIP（"PSU 冗余未判定（单 PSU）"），`bmc.psu.count` 为 1 但 `bmc.psu.redundancy` **不写**；原因分别在 `raw\oob-psu-single.txt`（带外）与 `raw\bmc-psu-single.txt`（带内）。

原因：只有一路电源时不存在"冗余"，判 `ok` 就是假绿。处置：确认机型是否本就单电（SKIP 可接受，报告注明）；设计双电却只识别到 1 路，查掉电/PSU 故障/PDU 单路供电；两个 PSU 都在但状态非 ok 才是 `BMC-003` WARN（P1）。

### 5.4 占位序列号（机器身份不可信）

现象：`APP-003` WARN，`env.tsv` 里 `id_quality=placeholder`，run 目录名里的机器标识是主机名/时间形态。

口径：`To be filled by O.E.M.`、`Default string`、`Not Specified`、全 0、空 → 一律视为占位。

处置：进 BIOS 补录产品序列号（白牌机至少配唯一 UUID）；现场临时要固定标识用 `--machine-id <ID>`（记为 `id_quality=manual`）；占位身份下**基线对比不可信**（不同机器可能落到同一个 `machine_id` 目录），报告里要注明。

### 5.5 机器身份不一致（合并被拒）

现象：`Merge-Health.ps1` 退出码 `2`，中文报错指出两端 `machine_id`/`serial` 不重叠，没有产出报告。

```powershell
Get-Content 'D:\sh-out\server-health-xxx\phase-pre\facts\env.tsv'   # 带内身份
Get-Content .\oob\phase-oob\env.tsv                                # 带外身份
```

`-AllowMachineMismatch` 的适用场景（确认是同一台，只是口径变了）：

- 带内报告是**重装前**采的（当时 SN 是占位/空），之后补录了真 SN；
- 带内用过 `--machine-id` 手工指定标识（`id_quality=manual`），带外读的是 DMI/Redfish 原始值；
- 换过 BMC 主板 / 整机返修后 BMC FRU 与 DMI 记录不一致，但确定是同一台上同一个故障。

**风险**：加了这个开关就等于自己为"这两份数据属于同一台机器"背书——summary 顶部会标注"已忽略身份不一致"，但拼错机器会把两台机器的故障混成一份报告，后续所有对比结论作废。**不确定就不要加**。

### 5.6 输出目录不可写

现象：退出码 `2`，终端中文原因，可能是"只读挂载点"/"介质写保护"/"磁盘已满"/"权限不足"，并给出可写候选路径。

处置：放开 U 盘写保护开关；清理空间；`--out` 指到可写目录（工具会拒绝 `/`、`/proc`、`/sys`、`/dev`、`/etc`、`/boot`、`/usr`、`/bin`、`/sbin`、`/lib`、`/lib64`、`/var/lib`；写 `/opt`、`/root`、`/var` 允许但 WARN）。工具**不会**自动改写到 `/tmp` 或 `/var/lib`。

### 5.7 非 root 大面积 SKIP

现象：`SKIP` 很多，原因列写着没权限/没数据源。涉及 `dmidecode`、`smartctl`、`dmesg`、`ipmitool`、`/dev/ipmi0`、部分发行版的 `systemctl`/`journalctl`/`dpkg`。

处置：`sudo bash health.sh ...` 重跑。非 root 的报告不能当"没问题"交差。

### 5.8 缺 smartctl / ipmitool

现象：`STO-003/004`（逐盘 SMART）、`BMC-*` 带内项退 SKIP，原因写明缺工具。处置：离线装 `smartmontools` / `ipmitool`（现场无网，用本地源或离线包），或接受这部分 SKIP 并在报告里注明"仅覆盖已判定项"。

---

## 六、安全与红线

**只读承诺**（全包一致，违背即事故）：

- 不写目标系统盘（`/etc`、`/boot`、`/usr`、`/bin`、`/sbin`、`/lib`、`/lib64`、`/var/lib` 一律拒绝写）；
- 不改网络/驱动/BIOS/BMC/RAID，不改分区、不 `mount`/`remount`、不装包、不联网；
- Redfish 只发 `GET`；IPMI 只用 `mc info` / `fru print` / `sel elist` / `sensor list` / `sdr type`，单次运行最多 40 个请求；
- 采集器的单条命令失败只让该项降级为 SKIP，不中断整轮、也不会被当成通过。

**凭据从哪进**：

| 通道 | 用法 | 说明 |
| --- | --- | --- |
| `-Password` | `[System.Security.SecureString]` 参数 | 只接受安全字符串，不落盘 |
| 环境变量 | `$env:SH_BMC_PASS` / `$env:SH_BMC_USER` | 跑批推荐；不进命令行历史 |
| 交互输入 | 不设上面两项且终端可交互时 | 不回显；stdin 被重定向或设了 `SH_BMC_NO_PROMPT=1` 时只告警不阻塞 |
| IPMI 通道 | 脚本内部 `-E` + `IPMI_PASSWORD` | 口令不上命令行、不进异常消息，用完即清 |

**绝不**：把口令写进命令示例、脚本、`summary.txt`、截图、工单正文或任何文件；把带 `raw/` 的内部全量包发给外部。落盘前有脱敏兜底（命中 `password|passwd|token|secret|authorization|private key|psk` 整行/整格替换），但脱敏是最后一道网，不是许可。

---

## 七、手册索引（50 个判定 → `docs/runbook/<id>.md`）

`findings.tsv` 第 9 列与 `summary.txt` 的「手册」行给出的就是这个路径。每组按域名排列：

| 分组 | id 与一句话 |
| --- | --- |
| 平台/固件（SYS） | `SYS-001` 机型与 Profile 不符 · `SYS-002` BIOS 版本不符 · `SYS-003` 内核版本不符 · `SYS-004` Secure Boot 开启 · `SYS-005` 内核 taint 非零 · `SYS-006` 启动参数关了 IOMMU |
| 环境/身份（APP） | `APP-001` Secure Boot 状态无法判定 · `APP-002` 运行在虚拟化/容器环境 · `APP-003` 机器身份不可信（SN/UUID 占位） |
| 内存/RAS（RAS） | `RAS-001` 内存 UE · `RAS-002` 内存 CE 过多 · `RAS-003` Machine Check · `RAS-004` PCIe AER Fatal · `RAS-005` 内核 OOM · `RAS-006` 期望不存在的组件实际存在 |
| PCIe（PCI） | `PCI-001` PCI 清单与 Profile 不符 · `PCI-002` 桥下设备缺失（链路未建立） · `PCI-003` 链路宽度降为 x1 · `PCI-004` BAR 空间分配失败 · `PCI-005` 链路速率回落到 2.5GT/s |
| 存储（STO） | `STO-001` HBA 未加载驱动 · `STO-002` HBA 驱动 vermagic 不匹配 · `STO-003` SMART 自评失败 · `STO-004` 重映射扇区 >0 · `STO-005` 分区使用率超警戒 · `STO-006` 分区使用率超危险线 · `STO-007` 软 RAID 降级 · `STO-008` inode 使用率超危险线 · `STO-009` 根盘接法在 HBA 之后或无法确认 |
| 网络（NET） | `NET-001` 期望网卡未全部枚举 · `NET-002` 网口无法映射到 PCI 设备 · `NET-003` 驱动绑定但无网口 · `NET-004` 管理 up 但链路 down · `NET-005` 无默认路由 · `NET-006` 光模块告警 · `NET-007` 光模块温度过高 · `NET-008` Mellanox 高温/固件致命错误 · `NET-009` 网口无可路由地址 · `NET-010` 未配置可用 DNS |
| 软件/系统（SW） | `SW-001` 存在失败的 systemd 单元 · `SW-002` 启动后错误日志过多 · `SW-003` 软件包完整性异常 · `SW-004` 系统时间未同步 · `SW-005` 时间同步状态无法判定 · `SW-006` 包管理器未知 |
| BMC（带内 + 带外） | `BMC-001` 带内 IPMI 不可用（只由 Linux 侧产出） · `BMC-002` 传感器状态非 ok · `BMC-003` PSU 冗余降级 · `BMC-004` SEL 存在 Critical · `BMC-006` BMC 资产缺失/占位 |

另有 `docs/runbook/BMC-005.md`（带外采集降级）：该判定只由 `windows\Collect-Bmc.ps1` 产出，`rules/*.rules` 里没有对应规则行，所以 runbook 共 51 篇、规则判定 id 共 50 个。

处理优先级按 severity：`P0`（业务已受影响或随时会掉）→ `P1`（失去冗余或关键能力）→ `P2`（劣化趋势）→ `P3`（说明性）。

---

## 八、需要真机验证的步骤

以下三类无法用夹具覆盖，交付/验收前必须现场跑一遍：

1. **真 BMC**：Redfish 是否开启、`-SkipCertCheck` 是否有效、`-Protocol Ipmi` 回退、SEL 分页与单 PSU 的中文原因文件是否按预期落盘。
2. **真 U 盘**：写保护开关、只读挂载、`vfat/exfat` 下的写入探针、路径含空格、Live 环境识别（`模式 live`）。
3. **真 WinPE**：PowerShell 是否为可选组件（决定走分支①/②/③）、`ipmitool.exe` 是否随包携带、`Invoke-WinPE.cmd` 的中文输出是否乱码（文件为 UTF-8 无 BOM + CRLF + `chcp 65001`）。
