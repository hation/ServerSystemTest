# 服务器健康巡检包（server-health）

离线、只读的服务器现场巡检工具：在目标机上跑一条命令，产出现场证据、当场结论和一份可以直接发给别人的 HTML 报告；有 BMC 时再用 Windows 侧补一段带外数据，合成一份完整报告。

- 版本：见包内 `VERSION`（当前 `0.1.0`）
- 目标平台：Ubuntu 22.04 / 24.04、Kylin V10 SP3（bash ≥ 4.0 + GNU awk + coreutils）
- Windows 侧：Windows PowerShell 5.1（Win10/11、Server 2016+、WinPE 均可），零外部依赖
- 红线：**严格只读**。不写目标系统盘、不改网络/驱动/BIOS/BMC/RAID、不联网、不装包；口令不打印不落盘

## 一、包里有什么

```
server-health-pkg/
├── health.sh            唯一入口（Linux 侧；快检/全量/基线/自检）
├── lib/                 采集器、规则引擎、报告层、基线、Live 处理
├── profiles/            机型期望值（6 份，含通用配置 generic-linux）
├── rules/               声明式判定规则（5 份文件 / 50 个判定 id；NET-004、PCI-002 各两行 AND）
├── share/report.tpl     HTML 报告模板（两端共用）
├── windows/             Windows 侧：Collect-Bmc.ps1 / Merge-Health.ps1 / Invoke-WinPE.cmd
├── docs/                本 README、架构说明、使用手册、命令行参考、操作手册、Windows 速查、runbook/（每条判定的处理手册）
├── VERSION              包版本
└── pack.ps1             打 zip 包（体积很小，留着便于现场重新打包分发）
```

`tests/`、`dist/`、运行产物（`server-health-out/`、`*.json`、`*.log`）**不在发布包里**。

## 二、一键上手

三条前提：Linux 侧用 `sudo`（否则大量判定退成 SKIP）；输出目录必须在可写介质（U 盘、本机盘都行，**不会**默认写到 `/tmp`）；路径含空格一律加引号。

### Linux 带内（目标机或救援 U 盘的 Live 系统）

```bash
cd /path/to/server-health-pkg      # 解压后的包目录（U 盘挂载点也行，如 /media/user/USB/server-health-pkg）
sudo bash health.sh                # 不带参数 = 交互菜单
```

菜单里选 **`1` 一键巡检**：先快检出结论，再自动接着跑全量取证，共用同一个 run 目录（快检结果自动留档到 `history/fast/`，不会被覆盖）。

不想进菜单，直接一条：

```bash
sudo bash health.sh full --out /path/to/sh-out       # 全量取证（慢一些，证据最全）
sudo bash health.sh snapshot --out /path/to/sh-out   # 只要 ≤90 秒的快检结论
sudo bash health.sh full --out /path/to/sh-out --profile h620-g50-ubuntu2404   # 指定机型
```

### U 盘（Linux Live 引导现场）

```bash
cd "/media/user/USB/server-health-pkg"
sudo bash health.sh verify-pre --out "/media/user/USB/sh-out"   # 可选：7 项自检，先把环境问题挡住
sudo bash health.sh full --out "/media/user/USB/sh-out"         # 证据直接落在 U 盘，重启不丢
```

写保护没放开时工具会直接中止并报中文原因——放开写保护开关，或把 `--out` 指到可写目录，重跑即可。

### Windows 接 BMC（只跑带外）

口令只从环境变量或交互输入进，不写命令行、不落盘：

```powershell
$env:SH_BMC_USER = 'svc-oob'      # 只读账号
$env:SH_BMC_PASS = '******'       # 口令；不写进命令行历史

powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 `
    -Address 192.168.1.20 -Out D:\oob -SkipCertCheck
```

BMC 是自签证书时必须带 `-SkipCertCheck`；默认 `-Protocol Redfish`，失败自动回退只读 ipmitool。不设环境变量时脚本**交互式**读口令（不回显）；stdin 被重定向且未设 `SH_BMC_PASS` 时只告警不阻塞（自动化跑批安全）。

### WinPE / FirPE

有 PowerShell（最常见）：参数写在命令后面，`.cmd` 会原样转给 `Collect-Bmc.ps1`。

```cmd
windows\Invoke-WinPE.cmd -Address 192.168.1.20 -Out D:\oob -SkipCertCheck
```

没有 PowerShell、只有 `ipmitool.exe`：这时才用环境变量（只读 IPMI，只产 `D:\oob\raw\`，**不产 `findings.tsv`**）。

```cmd
set SH_BMC_ADDR=192.168.1.20
set SH_BMC_USER=svc-oob
set SH_BMC_PASS=******
set SH_WINPE_OUT=D:\oob
windows\Invoke-WinPE.cmd
```

- 有 PowerShell：退出码同 `Collect-Bmc.ps1`（`0` 无 FAIL / `1` 有 FAIL / `2` 参数或运行错误；缺 `windows\Collect-Bmc.ps1` 也是 `2`）。
- 只有 ipmitool：跑只读 IPMI 命令并落盘 `raw\`，恒退 `0`。
- 两者都没有：打印中文只读命令清单，恒退 `0`。

两个分支恒退 `0` 是有意设计——环境不全不中断现场流程。口令同样放 `SH_BMC_USER` / `SH_BMC_PASS`（两个分支都读，不落盘、不打印）。

### 带内 + 带外合并成一份正式报告

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 `
    -RunDir 'D:\sh-out\server-health-<机器>-<时间>' -OobDir D:\oob -Out D:\report
```

只拼接、重计数、渲染、打包，不重判。两端机器身份不一致默认拒绝（退出码 `2`），确认是同一台才加 `-AllowMachineMismatch`。

## 三、跑完看什么（三步）

1. **退出码**：`0` 无 FAIL（可有 WARN）；`1` 有 FAIL；`2` 参数/运行错误（**不要**当通过）。
2. **一页结论**：`<run>/phase-pre/summary.txt`，三段——总判定 → 关键 FAIL/WARN → 统计与资产；直接贴工单。
3. **给人看的报告**：`<run>/phase-pre/report.html`，自包含，双击即开。

发人：先发 `server-health-summary-<id>-<ts>.zip`（对外精简，证据已逐行脱敏）；对方要完整现场时才发 `server-health-<id>-<ts>.tar.gz`（内部全量）。附上 `manifest.sha256`。

## 四、两平台流程

```
                     ┌───────── Linux 目标机 / 救援 U 盘 Live（带内） ─────────┐
                     │ health.sh → 探测 → Profile → 各域采集（平台/RAS/PCIe/  │
                     │ 存储/网络/软件/带内 BMC）→ 带内判定                     │
                     │ 产物：summary.txt / health.json / report.html / raw/    │
                     └───────────────────────┬─────────────────────────────────┘
                                             │ 拷回（U 盘 / scp）
                     ┌───────────────────────▼─────────────────────────────────┐
                     │ Windows（带外）：Collect-Bmc.ps1 → phase-oob/           │
                     │ Merge-Health.ps1 → 合并后的 summary/HTML/两档交付包     │
                     └─────────────────────────────────────────────────────────┘
```

- **判定不跨端重复**：Linux 侧只判带内（SYS/APP/PCI/RAS/STO/NET/SW），Windows 侧只判带外（BMC-002/003/004/005/006）；`Merge-Health.ps1` 只拼接、计数、渲染，不重算规则。
- **两种 U 盘形态都支持**：
  - Linux Live 引导 → 跑**带内全量**（本 README 第二节）；
  - WinPE / FirPE 引导 → 只跑**带外**（`windows\Invoke-WinPE.cmd` 会自己判定环境，见 `docs/operation-manual.md`）。
- **快检/全量分两档**：先看快检结论，再让全量补齐证据，对应"哪个先出结果就先分析哪个"。

## 五、产物说明

每次运行在 `<out>/server-health-<机器标识>-<时间>/` 下：

| 路径 | 说明 |
| --- | --- |
| `phase-pre/summary.txt` | 一页结论（中文三段：总判定 → 关键 FAIL/WARN → 统计与资产），贴工单就发它 |
| `phase-pre/health.json` | 机器可读结论（基线对比、二次开发的输入） |
| `phase-pre/report.html` | 给人看的报告，自包含（内联样式，无外链、无外部字体），双击即开 |
| `phase-pre/NEXT-STEPS.txt` | 下一步清单：证据在哪、FAIL 什么、怎么发出去、怎么做前后对比、U 盘/WinPE 怎么接（对外精简包里的同名文件会把发送方本机绝对路径替换成 `<运行目录>` / `<输出目录>`） |
| `phase-pre/findings.tsv` | 判定明细（11 列 Tab，每条含实际/期望/证据/影响/建议/手册路径） |
| `phase-pre/facts/` | 归一化事实（TSV，一条一行；判定只读这里） |
| `phase-pre/raw/` | 原始命令输出（超 200MB 时非关键文件保留头尾各 200 行并在 summary 注明） |
| `manifest.sha256` | run 目录的完整性校验清单（发给别人时一并附上） |
| `server-health-<id>-<ts>.tar.gz` | **内部全量包**：summary/health.json/report.html + facts/ + raw/ 全量 |
| `server-health-summary-<id>-<ts>.zip` | **对外精简包**：summary/health.json/report.html/NEXT-STEPS + `evidence/`（只含 FAIL/WARN 引用的证据，逐行脱敏） |
| `diff.txt` | 只在 `--phase post --baseline-compare` 时生成，看「退化」行 |
| `history/fast/` | 快检被全量取证复用 run 目录时的快检留档 |

对外精简包优先发；只有对方要完整现场证据时才发内部全量包。目标机没有 `zip` 命令时对外包自动退化为同名 `.tar.gz`，内容相同。

## 六、退出码

| 码 | 含义 | 现场动作 |
| --- | --- | --- |
| `0` | 无 FAIL（可以有 WARN） | 按 `summary.txt` 第二段跟进 WARN |
| `1` | 存在 FAIL | 先看 `NEXT-STEPS.txt` 的 FAIL 列表（按 P0 → P1 处理） |
| `2` | 参数或运行错误（输出目录不可写、自检未通过、报告写失败、规则引擎失败等） | 按终端中文原因修条件后重跑；**不要**把 2 当通过 |
| `3` | 保留 | 当前版本不会返回 |

Windows 侧同一套语义：`Collect-Bmc.ps1` / `Merge-Health.ps1` 也是 0/1/2；`Invoke-WinPE.cmd` 在"有 PowerShell"分支把退出码原样透传（0/1/2），在"只有 ipmitool"和"两者都没有"两个分支恒退 `0`，避免因为环境不全中断重装现场。

## 七、五态语义

| 状态 | 含义 | 处理预期 |
| --- | --- | --- |
| `PASS` | 判定条件未命中：该条有数据、且符合期望 | 无需动作 |
| `WARN` | 命中预警条件 | 记录并观察/规划处理，不一定要停机 |
| `FAIL` | 命中故障条件 | 按 runbook 处置，优先 P0 |
| `INFO` | 命中"告知类"条件（如运行在虚拟机、装配与 Profile 不一致但属裸机） | 只作说明，不是故障 |
| `SKIP` | 没数据/没权限/没工具，**无法判定** | 必须看原因；以 root 重跑或补装工具后复跑 |

两条硬口径：

- **`SKIP` 不是通过**。缺工具、非 root、设备不支持都会退成 `SKIP` 并写明原因；快检不含的项（如 `PCI-*`、光模块）会在原因里写明「快检不含该项，请用 full 补齐」。
- **有 `SKIP` 就不说"无异常"**。summary 的总判定会写明「其中 N 项因缺数据源未判定，结论仅覆盖已判定项」——只有 `SKIP=0` 时才允许出现"无异常"。
- **全部判定项都 SKIP 时总判定为"不可用"**，spec 规定不允许写成 PASS（宁可不结论，不给假绿）。

总判定口径：有任一 `FAIL` → FAIL；否则有 `WARN` → WARN；否则 PASS。

例外一态：判定结果缺失、0 行判定、或全部判定都 `SKIP` 时，总判定写 **"不可用"**——这不是通过。退出码上：判定缺失 / 常规 0 行判定退 `2`；全部 `SKIP`（以及 WinPE 只带外）退 `0`，但报告已写明未判定项，回去补 root / 补工具 / 重跑。

## 八、常见坑

1. **U 盘写保护 / 只读挂载**：输出目录的写入用"探针文件实测"（不是 `[ -w ]`），不可写会直接中止并给出中文原因和可写候选路径。放开 U 盘写保护开关、或 `--out` 指到可写目录后重跑。工具**不会**悄悄改写到 `/tmp` 或 `/var/lib`（重启/清理就丢证据）。
2. **路径含空格**（如 `/media/user/My USB/...`）：所有路径都必须加引号，例如 `--out "/media/user/My USB/sh-out"`。工具内部已按空格处理，但 shell 那一层不加引号会被拆成两个参数。
3. **非 root 会大面积 SKIP**：`dmidecode`、`smartctl`、`dmesg`、`ipmitool`、`/dev/ipmi0` 等都需要 root。用普通账号跑出来的报告里 `SKIP` 很多，不能当"没问题"。请 `sudo bash health.sh ...` 重跑。
4. **需要 root 的项**（非 root 时必然 SKIP，看原因列）：`SYS-*`（DMI 机型/SN/BIOS）、`STO-003/004`（SMART 逐盘）、`RAS-*`（EDAD/MCE/dmesg）、`BMC-*` 带内（`/dev/ipmi0`）、`SW-001..003`（systemctl/journal/dpkg 只读查询在部分发行版也要求 root）。
5. **`health.sh` 没有可执行位**：zip 解包后 `+x` 不保留。用 `bash health.sh ...` 调用，或先 `chmod +x health.sh`。
6. **`.sh` 被改坏成 CRLF**：握手报 `$'\r': command not found`。在 Windows 上编辑过包内 `.sh` 后必须转回 LF（`dos2unix` 或编辑器里改成 LF）。
7. **Profile 选错会整体失真**：机型不符时 `SYS-001` 会 FAIL 且后续期望值（PCI 数量/驱动/阈值）全部不可信。用 `--profile` 指定正确机型，白牌机用 `generic-linux` 或专门建的 Profile。
8. **占位序列号**（`To be filled by O.E.M.` / `Default string` / `Not Specified` / 全 0 / 空）：机器身份不可信 → `APP-003` WARN，且基线对比会把不同机器当成同一台。处理：先在 BIOS 里补录产品序列号（Product Serial），白牌机至少配唯一 UUID，再重跑。
9. **同一 `--out` 下多次运行**：不会覆盖旧结论，每次新建 `server-health-<id>-<ts>/` 目录；`full` 只复用"上一轮同阶段快检"的那一个。

## 九、文档索引

| 文档 | 给谁看 / 什么时候看 |
| --- | --- |
| [README.md](README.md) | 本文件：包结构、一键上手（带内/U 盘/带外/WinPE/合并）、三步读结论、两平台流程、产物、退出码与五态、常见坑 |
| [architecture.md](architecture.md) | 架构与设计说明：分层、契约（`facts/*.tsv`、`findings.tsv` 11 列、health.json schema）、判定与报告的职责边界 |
| [usage-manual.md](usage-manual.md) | **现场工程师**：按场景选做法（快检 / 全量取证 / 修前修后对比 / U 盘 Live / WinPE 只跑带外），含怎么读报告、交付包怎么发、排障与红线 |
| [cli-reference.md](cli-reference.md) | **逐参数速查**：`health.sh`、`baseline`、`verify-pre`、`Collect-Bmc.ps1`、`Merge-Health.ps1`、`Invoke-WinPE.cmd`、`pack.ps1` 的语法/参数表/退出码/产物/示例，以及环境变量表、错误对照表、文件清单 |
| [operation-manual.md](operation-manual.md) | 完整现场流程：路径①（U 盘 Linux Live 带内）与路径②（WinPE 带外）、合并、五大排障场景 |
| [win-usage.md](win-usage.md) | Windows 侧单页速查：三条典型命令、三个分支、参数表、产物清单 |
| [runbook/](runbook/) | 每条判定的处理手册 `runbook/<判定 id>.md`（`findings.tsv` 第 9 列就是对应路径；50 个判定 id 全部覆盖，另有带外专有的 `BMC-005`，共 51 篇；`pack.ps1` 打包时逐 id 校验） |

重新打包（改完包内文件、或 `-Version` 覆盖）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1
# 产物：dist\server-health-pkg.zip 与 dist\server-health-pkg-v<版本>.zip（内容一致）
```
