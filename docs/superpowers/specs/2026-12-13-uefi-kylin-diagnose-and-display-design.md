# V29 设计：麒麟引导项识别诊断（可观测性）+ 勾选对话框展示友好化

日期：2026-12-13
项目：FirPE Disk Cleaner（纯 C + TCC 原生 Win32，WinPE/FirPE 可用）
增量针对：`firpe-cleaner-native`（仅此项目）

## 1. 背景与问题

目标机（2026-12-13 回传的 `uefi-test.txt`）实测：
- `EntryCount=15`、`InvalidCount=0`、`Writable=1`。
- `Boot000B`（desc="Kylin Linux Advanced Server"，filepath=`\EFI\kylin\shimx64.efi`）、
  `Boot000C`（desc="Kylin Grubx64(UEFI SEAGATE ST1200MM0009)"，
  filepath=`\EFI\kylin\grubx64.efi`）：`filecheck=exists`、`verdict=1`。
- 另 11 条为固件内置噪音项：8 条网卡 PXE/HTTP（v4/v6，2 张网卡）+ 3 条
  Enter Setup / Boot Device List / Network Boot（`verdict=0 no HD node`）。
- `VisibleDisks=3 GptParts=6 MbrDisks=2`；`volfind_real` 定位 ESP 成功
  （disk=1 offset=1048576）。
- 自检行含 `classifyA_kylin_hassys` … `verdict_synth_allok=1`（证明 exe 已含 V28 分类逻辑）。

用户症状：
1. **麒麟引导项清理不掉**（"还不能识别麒麟的引导项"）——即 `Boot000B/C` 在勾选
   对话框里不可勾选/无法删除。
2. **展示不友好**（"识别出了一些乱七八糟的引导项"、"我根本不知道这是麒麟系统
   啊""我看还有好多，那些都是什么呢"）——对话框把 15 条全列出，用户看不懂每条
   是什么、属于哪个系统、为什么不能删。

根因目前**不可观测**，二选一（现有 `uefi-test.txt` 无法区分）：
- (a) 麒麟项被判 `SystemExists=1`（现存 GPT 中存在 Linux 文件系统类型 GUID 的分区，
  或 `ProbeLinuxVolumeFlag()` 命中某已挂载卷）→ `BlockReason=kylin_has_system` → 禁删。
- (b) `enumOk=0`（分区枚举不可靠）→ `SystemExists=-1` → `BlockReason=cannot_confirm` → 禁删。

现有自检输出**缺少**：逐条引导项的分类结果、全部真实 GPT 分区的类型 GUID、
Linux 卷标志探测命中的具体卷。这是无法定位根因的关键缺口。

## 2. 目标 / 非目标

目标（本增量，纯只读 + UI 展示）：
1. **诊断可观测性**：让 `-uefitest` 的输出足以唯一确定 (a)/(b) 及其触发源。
2. **展示友好化**：勾选对话框让用户一眼看懂每条是谁、归属什么系统、能否删、为什么。

非目标（下一增量，需拿到回传数据后再单独设计评审）：
- 调整"有系统"分类策略本身（放宽/收紧判定、是否排除可移动介质/PE 自身卷等）。
- 清理/备份/恢复执行逻辑的改动。

## 3. 交付物

- `src/uefi_clean.c`：`RunUefiSelfTest` 新增诊断段落；新增 `ProbeLinuxVolumeFlagEx`
  （返回命中卷与原因）；新增 GUID/类型名辅助函数。
- `src/main.c`：勾选对话框（`BootPickProc`）展示增强 + 新增 GBK 文案宏。
- 构建产物：`dist\FirpeCleaner32.exe`、`dist\FirpeCleaner64.exe`（V29）。
- **无任何新增写操作**：本增量只读 + UI；不写固件变量、不写分区、不写文件。

## 4. 诊断可观测性设计（src/uefi_clean.c）

### 4.1 插入位置
在 `RunUefiSelfTest` 内、`volfind_real` 段（约 1034 行）之后、合成 verdict 段
（约 1036 行起，该段会重填 `g_exGptParts`）**之前**插入新段落。原因：此刻
`g_exGptParts/g_exGptCount/g_exMbrSigs/g_exMbrCount` 仍是 `UefiScanEntries`
里 `EnumerateExistingPartitions` 的真实现存分区结果；且 `r.Entries[i]` 已被
`UefiClassifyEntries` 填好 `Family/FileExists/SystemExists/Deletable/BlockReason`。

### 4.2 新增辅助函数（文件级 static）
- `static void guid_canon(const unsigned char g[16], char* out)`：把 GPT 原始
  小端 16 字节转规范大写 GUID 字符串
  `XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX`（Data1/2/3 小端，Data4 顺序不变）。
- `static const char* gpt_kind_name(const unsigned char t[16])`：按类型 GUID 返回
  `esp|msr|basic|recovery|linuxfs|linuxlvm|linuxswap|linuxtmp|unknown`；并给出
  `is_ms`（Windows/微软已知类型）与 `is_linux`（Linux 家族类型）两个标志。
  已知表（原始小端字节常量，与 `LINUX_GPT_GUID` 同风格）：
  - `esp`    = `C12A7328-F81F-11D2-BA4B-00A0C93EC93B`（is_ms）
  - `msr`    = `E3C9E316-0B5C-4DB8-817D-F92DF00215AE`（is_ms）
  - `basic`  = `EBD0A0A2-B9E5-4433-87C0-68B6B72699C7`（is_ms）
  - `recovery` = `DE94BBA4-06D1-4D40-A16A-BFD50179D6AC`（is_ms）
  - `linuxfs` = `0FC63DAF-8483-4772-8E79-3D69D8477DE4`（is_linux，复用 `LINUX_GPT_GUID`）
  - `linuxlvm` = `E6D6D379-F507-44C2-A23C-238F2A3DF928`（is_linux）
  - `linuxswap` = `0657FD6D-A4AB-43C4-84E5-0933C84B4F4F`（is_linux）
  - 其余为 `unknown`（is_ms=0/is_linux=0）
- `static int ProbeLinuxVolumeFlagEx(char* volOut, int volCap, char* reasonOut, int reasonCap)`：
  与现有 `ProbeLinuxVolumeFlag()` 同逻辑，但命中时回填命中的卷名与命中原因
  （`boot\grub` 或 `etc\kylin-release`）；未命中回填 `reason="none"`、volOut 置空。
  改写 `ProbeLinuxVolumeFlag()` 为对 `ProbeLinuxVolumeFlagEx(NULL,0,NULL,0)` 的薄封装，
  保持既有调用点语义不变。

### 4.3 新增输出段落格式（纯 ASCII，逐行 `fprintf`）
```
== Real GPT partitions (authority for Linux system present) ==
GptParts=<g_exGptCount>
GptPart[<j>]: disk=<Disk> start=<StartOffset> type=<canon guid> kind=<kind> ms=<0/1> linux=<0/1>
（无分区时输出 GptParts=0）

== Real MBR disks ==
MbrDisks=<g_exMbrCount>
MbrSig[<j>]: disk=<?>(见下) sig=0x<8 hex>
（账号无盘号字段时，仅按序号输出 sig）

== Linux system probe (volume-level positive signal) ==
LinuxProbe=<0/1> vol="<hit volume>" reason="<boot\grub|etc\kylin-release|none>"

== Per-entry classification ==
Classify[Boot<NNNN>]: family=<0/1/2> file=<1/0/-1> sys=<1/0/-1> deletable=<0/1> reason=<code> filepath="<...>"
（reason 直接取自 e->BlockReason 的 ASCII 码：ok/bootcurrent/cannot_confirm/
  windows_has_system/kylin_has_system/unknown_system）
并额外逐条输出 family 关键字命中信息（便于核对 Family 判定）：
ClassifySrc[Boot<NNNN>]: desc="<前60字符>" filepath="<前80字符>"

== Friendly summary (all entries) ==
# boot      family   file    sys     verdict   reason
Boot000B    kylin    exists  present BLOCK     kylin_has_system
```
其中：
- `family`：0→`other`、1→`windows`、2→`kylin`。
- `file`：1→`exists`、0→`missing`、-1→`unknown`。
- `sys`：1→`present`、0→`absent`、-1→`unknown`。
- `verdict`：`Deletable? "DELETE" : "KEEP"`。
- `reason`：`BlockReason` 原文。

## 5. 展示友好化设计（src/main.c / BootPickProc）

原则：**不改删除语义**（`Deletable` 仍是唯一门禁；不可删行仍不可勾选）；只改展示。

### 5.1 列结构调整
现列：`引导项 | 描述 | 系统 | 判定` → 改为
`编号 | 描述 | 归属 | 引导文件 | 判定`：
- 编号：`Boot%04X`。
- 描述：来自固件；**为空时显示「（UEFI 内置项）」**（GBK 宏 `CN_DESC_BUILTIN`）。
- 归属：`Windows / 麒麟 / 其它`（GBK：`CN_FAM_WIN / CN_FAM_KYLIN / CN_FAM_OTHER`）。
- 引导文件：`存在 / 缺失 / 未知`（GBK：`CN_FILE_*`，由 `FileExists` 映射）。
- 判定：**自然中文句子**（由 `BlockReason` + `Deletable` 映射，见 5.2）。

### 5.2 判定文案映射（GBK 宏，新增于 main.c 顶部 CN_* 区，用 .NET GBK 936 生成）
- `ok`（可删）：`可删除`
- `bootcurrent`：`当前启动项，保护`
- `cannot_confirm`：`无法确认，禁止删除`
- `kylin_has_system`：`检测到麒麟系统，禁止删除`
- `windows_has_system`：`Windows 有系统，禁止删除`
- `unknown_system`：`固件内置项，无需清理`（非操作系统项，展示层措辞更易懂）

现有 `verdict_text()` 按需要扩展/替换为上述映射；`family_text()` 增加 `其它` 分支。

### 5.3 顶部提示与底部统计（提升可读性）
- 顶部新增静态文本行（GBK 宏 `CN_PICKER_HINT2`）：
  `勾选要删除的条目；灰色不可勾选，右侧「判定」给出原因。`
- 底部新增状态文本：`共 N 项，可删除 M 项`（N/M 运行时计算）。

### 5.4 视觉降噪
- 不可删/固件内置项：在描述列前缀 `[固件]`（GBK 宏 `CN_TAG_FW`）——
  仅当 `Family==0 && FileExists!=1` 时加，避免误标真实 OS 项。

### 5.5 展示方案可选加强（供评审选择）
- **方案A（推荐，默认交付）**：仅做 5.1–5.4（信息增强，行数不变）。
- **方案B（可选）**：在 A 基础上新增"仅显示可删除项"复选框（默认不勾）；
  勾选后隐藏不可删行。实现时需维护「显示行→Entries 索引」映射，
  保证勾选/删除取值仍按真实 `Entries` 索引，避免错删。
评审时由用户二选一；未选默认按 A 交付。

## 6. 硬约束（延续既有工程约束）

- 日志/自检文件字符串**纯 ASCII**；源码注释中文；界面文案 GBK 字节宏。
- 固件/令牌/卷 API 一律经 `GetProcAddress` 动态解析；**不新增导入库**。
- TCC 兼容：不新增源文件（`build.ps1` `$sources` 不变），不新增需导入的 API。
- 只读硬约束：本增量**不写**固件变量/分区/文件；删除语义零改动。
- `Deletable` 仍是唯一删除门禁；展示层不得放宽。
- Windows 项、BootCurrent 的保护语义不变。

## 7. 验证

- dev 机（本机，无麒麟项）运行 `dist\FirpeCleaner64.exe -uefitest`：
  - 新增四个段落均出现且格式正确；`Family/FileExists/SystemExists/Deletable/BlockReason`
    与既有自检行不矛盾；无崩溃。
  - 现有自检行（`classify*`/`verdict*`/`VisibleDisks`/`volfind_real`）**无回归**。
- 构建 `build.ps1` 成功产出两个 exe。
- 勾选对话框在 dev 机（`-lvtest` 或直接运行）目视无异常、中文不乱码、不可删行不可勾选。
- 目标机：用户运行回传新 `uefi-test.txt`（唯一判定 (a)/(b) 的依据）。

## 8. 风险与兜底

- 诊断段插入位置敏感（必须在合成段之前，否则读到被覆盖的假分区表）——
  实现后在 dev 机核对 `GptParts` 与 `GptPart[].type` 是否为真实值。
- `ProbeLinuxVolumeFlag` 两次调用（分类期 + 自检期）均只读、幂等，无副作用。
- 展示层改动若引入行→索引错位将导致错删——方案 B 必须保证映射正确；
  方案 A 无此风险，故默认 A。
- 目标机若 `enumOk=0`，诊断会直接暴露（`LinuxProbe`/`GptParts` 与
  `VisibleDisks` 对照），据此在下一增量修复。

## 9. 留给实现者的决定

- 各新增 GBK 文案宏的具体字节（用 .NET GBK 936 生成并核对）。
- 列宽/窗口尺寸微调（列增至 5 列，需保证 700px 宽内可读）。
- `guid_canon`/`gpt_kind_name` 的常量字节排列（以 memcmp 与既有
  `LINUX_GPT_GUID` 一致为准）。
- 诊断段落内空格对齐、截断长度（desc 60 / filepath 80 为建议值）。
