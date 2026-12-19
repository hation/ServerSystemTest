# V29 麒麟引导项诊断 + 展示友好化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让目标机 `-uefitest` 的输出能唯一定位麒麟项被禁删的原因，并把勾选对话框改成一眼可懂的展示。

**Architecture:** 纯只读增量。`src/uefi_clean.c` 的 `RunUefiSelfTest` 在合成段之前插入真实数据诊断段（GPT 分区类型 GUID / MBR 签名 / Linux 卷探测命中卷 / 逐条分类 + 人类可读汇总）；`src/main.c` 的 `BootPickProc` 只改展示层（列、判定文案、提示与统计），删除门禁 `Deletable` 零改动。

**Tech Stack:** 纯 C89 + TCC（tcc-0.9.27），原生 Win32 API（kernel32/comctl32/gdi32/usergdi32），`build.ps1` 构建，产物 `dist\FirpeCleaner32.exe` / `FirpeCleaner64.exe`。无单元测试框架；"测试"= 构建成功 + 运行 `-uefitest` 并核对输出行 + GUI 冒烟。

**Spec:** `docs/superpowers/specs/2026-12-13-uefi-kylin-diagnose-and-display-design.md`

## Global Constraints

- 展示方案：**方案A**（信息增强，行数不变，无筛选复选框）。
- 日志/自检文件字符串**纯 ASCII**；源码注释中文；界面文案 GBK 字节宏（用 .NET GBK 936 生成 `\x` 转义）。
- 固件/令牌/卷 API 一律经 `GetProcAddress` 动态解析；**不新增导入库**。
- TCC 兼容：**不新增源文件**（`build.ps1` `$sources` 不变），不新增需导入的 API。
- 本增量**不写**固件变量/分区/文件；`Deletable` 仍是唯一删除门禁；展示层不得放宽。
- Windows 项、BootCurrent 保护语义不变。
- 构建命令（仓库根 `firpe-cleaner-native`）：`powershell -ExecutionPolicy Bypass -File build.ps1`
- 自检命令：`dist\FirpeCleaner64.exe -uefitest`，输出 `dist\uefi-test.txt`（exe 同目录）。

## Review Focus

1. **ESP 上麒麟引导文件存在、但系统已不存在** → 期望麒麟项可删除；若诊断显示 `sys=present`，须能看到触发源（哪个分区的 type / 哪个卷命中）。
2. **某物理盘 open/layout 失败（enumOk=0）** → 全部 `sys=-1`/`cannot_confirm`；诊断须通过 `VisibleDisks`、`GptParts` 与 `Per-entry classification` 对照暴露。
3. **描述为空的固件内置项（PXE/HTTP/Enter Setup）** → 展示层描述列须显示占位「（UEFI 内置项）」，判定显示「固件内置项，无需清理」，且**不可勾选**。
4. **TypeGuid 全 0 或未知类型的分区** → `kind` 必须是 `unknown`，`ms=0 linux=0`，不得误判为 Microsoft/Linux。
5. **`guid_canon` 小端重排正确性** → Data1/Data2/Data3 必须按小端反转，Data4 顺序不变；用已知 GPT 类型常量（如 ESP）核对输出与规范 GUID 一致。

---

### Task 1: `-uefitest` 真实数据诊断段（src/uefi_clean.c）

**Files:**
- Modify: `src/uefi_clean.c`（新增 static 辅助函数；改写 `ProbeLinuxVolumeFlag`；在 `RunUefiSelfTest` 插入诊断段）
- Verify: `dist\uefi-test.txt`（构建后运行 `-uefitest` 生成）

**Interfaces:**
- Produces（本任务新增，均为文件级 static）：
  - `static void guid_canon(const unsigned char g[16], char* out)` — out 至少 37 字节，输出大写规范 GUID。
  - `static const char* gpt_kind_name(const unsigned char t[16], int* is_ms, int* is_linux)`。
  - `static int ProbeLinuxVolumeFlagEx(char* volOut, int volCap, char* reasonOut, int reasonCap)` — 返回 1/0；命中回填卷名与原因。
  - 保留 `static int ProbeLinuxVolumeFlag(void)`，行为不变（改为对 Ex 的薄封装）。
- Consumes（既有，勿改语义）：`g_exGptParts[]` / `g_exGptCount` / `g_exMbrSigs[]` / `g_exMbrCount` / `layoutOkCount`；`UefiBootEntry` 字段 `Family/FileExists/SystemExists/Deletable/BlockReason/FilePath/Description/VolCheck/IsBootCurrent`。

- [ ] **Step 1: 记录基线自检输出**

Run: `powershell -ExecutionPolicy Bypass -File build.ps1`
然后 `dist\FirpeCleaner64.exe -uefitest`，保存 `dist\uefi-test.txt` 为 `dist\uefi-test.baseline.txt`（供回归对照）。
Expected: 构建成功产出两个 exe；自检文件存在且含既有行 `VisibleDisks=` / `volfind_real:`。

- [ ] **Step 2: 新增 `guid_canon` 与 `gpt_kind_name` 辅助函数**

插入位置：紧邻 `LINUX_GPT_GUID` 定义之后（约 214 行后）。
`guid_canon` 逐字节格式化（Data1/2/3 小端反转）：
```c
static void guid_canon(const unsigned char g[16], char* out)
{
    sprintf(out,
        "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
        g[3],g[2],g[1],g[0], g[5],g[4], g[7],g[6], g[8],g[9],
        g[10],g[11],g[12],g[13],g[14],g[15]);
}
```
`gpt_kind_name` 用下列小端字节常量比对（`memcmp(...,16)==0`），命中返回名字并置标志；未命中返回 `"unknown"`、`*is_ms=0`、`*is_linux=0`：
```c
/* ESP   C12A7328-F81F-11D2-BA4B-00A0C93EC93B  (ms) */
28,73,2A,C1, 1F,F8, D2,11, BA,4B, 00,A0,C9,3E,C9,3B
/* MSR   E3C9E316-0B5C-4DB8-817D-F92DF00215AE  (ms) */
16,E3,C9,E3, 5C,0B, B8,4D, 81,7D, F9,2D,F0,02,15,AE
/* BASIC EBD0A0A2-B9E5-4433-87C0-68B6B72699C7  (ms) */
A2,A0,D0,EB, E5,B9, 33,44, 87,C0, 68,B6,B7,26,99,C7
/* RECOVERY DE94BBA4-06D1-4D40-A16A-BFD50179D6AC (ms) */
A4,BB,94,DE, D1,06, 40,4D, A1,6A, BF,D5,01,79,D6,AC
/* LINUXLVM E6D6D379-F507-44C2-A23C-238F2A3DF928 (linux) */
79,D3,D6,E6, 07,F5, C2,44, A2,3C, 23,8F,2A,3D,F9,28
/* LINUXSWAP 0657FD6D-A4AB-43C4-84E5-0933C84B4F4F (linux) */
6D,FD,57,06, AB,A4, C4,43, 84,E5, 09,33,C8,4B,4F,4F
```
`linuxfs` 复用既有 `LINUX_GPT_GUID`（is_linux=1）。

- [ ] **Step 3: 新增 `ProbeLinuxVolumeFlagEx` 并改写 `ProbeLinuxVolumeFlag`**

`ProbeLinuxVolumeFlagEx` 与既有函数同逻辑，命中时：
- `volOut` 拷贝命中的卷名（如 `\\?\Volume{...}\`），`reasonOut` 拷贝 `"boot\\grub"` 或 `"etc\\kylin-release"`；
- 未命中：`reasonOut` = `"none"`，`volOut[0]=0`（防空指针，调用前判 NULL）。
`ProbeLinuxVolumeFlag()` 改为：`return ProbeLinuxVolumeFlagEx(NULL, 0, NULL, 0);`（语义/返回值不变）。

- [ ] **Step 4: 在 `RunUefiSelfTest` 插入诊断段**

插入位置：`volfind_real` 的 `if (g_exGptCount > 0) {...} else {...}` 块**之后**、注释 `/* 判定段合成样例 */` 段**之前**（约 1034 行与 1036 行之间）。原因：此段之后合成段会重填 `g_exGptParts`。
输出（纯 ASCII，`fprintf(f, ...)`）：
```
== Real GPT partitions (authority for Linux system present) ==
GptParts=<g_exGptCount>
GptPart[<j>]: disk=<Disk> start=<StartOffset> type=<guid_canon> kind=<kind> ms=<0/1> linux=<0/1>

== Real MBR disks ==
MbrDisks=<g_exMbrCount>
MbrSig[<j>]: sig=0x%08X           （j=0..g_exMbrCount-1）

== Linux system probe (volume-level positive signal) ==
LinuxProbe=<0/1> vol="<hit>" reason="<...>"

== Per-entry classification ==
Classify[Boot<%04X>]: family=<0/1/2> file=<1/0/-1> sys=<1/0/-1> deletable=<0/1> reason=<BlockReason> filepath="<FilePath>"
ClassifySrc[Boot<%04X>]: desc="<Description 前60>" filepath="<FilePath 前80>"

== Friendly summary (all entries) ==
# boot      family   file    sys      verdict   reason
<Boot%04X>  <family> <file>  <sys>    <verdict> <reason>
```
映射：family 0→`other` 1→`windows` 2→`kylin`；file 1→`exists` 0→`missing` -1→`unknown`；sys 1→`present` 0→`absent` -1→`unknown`；verdict `Deletable ? "DELETE" : "KEEP"`；reason 用 `e->BlockReason` 原文（ASCII 码）。
遍历用 `r.Entries[0..r.EntryCount)` 与 `r.EntryCount`。

- [ ] **Step 5: 构建并核对新增段**

Run: `powershell -ExecutionPolicy Bypass -File build.ps1` 然后 `dist\FirpeCleaner64.exe -uefitest`，`Read` `dist\uefi-test.txt`。
Expected:
- 四个新段（`== Real GPT partitions` / `== Real MBR disks` / `== Linux system probe` / `== Per-entry classification` / `== Friendly summary`）均出现；
- `GptPart[].type` 是规范大写 GUID；含 ESP 分区时出现 `kind=esp ms=1 linux=0`；
- `Classify[...]` 与既有 `classify*_synth` 行不矛盾；没有 `0x` 乱码或崩溃；
- 既有行（`VisibleDisks=`/`volfind_real:`/`verdict_synth_allok=1`）与 `uefi-test.baseline.txt` 对照**无回归**。

- [ ] **Step 6: 提交**

```bash
git add firpe-cleaner-native/src/uefi_clean.c
git commit -m "feat(uefi): dump real GPT types, linux probe and per-entry classification in -uefitest"
```

---

### Task 2: 勾选对话框展示友好化（src/main.c，方案A）

**Files:**
- Modify: `src/main.c`（CN_* 宏区新增/调整文案；`verdict_text()`/`family_text()`；`BootPickProc` 列与提示、底部统计）
- Verify: 构建 + GUI 冒烟

**Interfaces:**
- Consumes（Task 1 / 既有）：`UefiBootEntry` 字段 `Family/FileExists/Deletable/BlockReason/Description`；`g_uefiResult`；`BootPickProc` 内既有 ListView 句柄与列创建逻辑。
- Produces：仅展示层；不新增对外接口，不改删除取值。

- [ ] **Step 1: 生成新增 GBK 文案宏**

Run（PowerShell）：
```powershell
function G([string]$s){ (([System.Text.Encoding]::GetEncoding(936).GetBytes($s)) | ForEach-Object { '\x{0:X2}' -f $_ }) -join '' }
G "（UEFI 内置项）"; G "其它"; G "存在"; G "缺失"; G "未知"
G "无法确认，禁止删除"; G "检测到麒麟系统，禁止删除"; G "Windows 有系统，禁止删除"
G "固件内置项，无需清理"; G "[固件]"
G "勾选要删除的条目；灰色不可勾选，右侧「判定」给出原因。"
G "共 "; G " 项，可删除 "; G " 项"
```
把结果按既有 `#define CN_xxx "..."` 风格写入 `main.c` `CN_*` 宏区（新增宏：`CN_DESC_BUILTIN`/`CN_FAM_OTHER`/`CN_FILE_EXISTS`/`CN_FILE_MISSING`/`CN_FILE_UNKNOWN`/`CN_VER_CANNOT`/`CN_VER_KYLIN_SYS2`/`CN_VER_WIN_SYS2`/`CN_VER_FW_BUILTIN`/`CN_TAG_FW`/`CN_PICKER_HINT2`/`CN_SUM_PRE`/`CN_SUM_MID`/`CN_SUM_SUF`）。
Expected: 每个宏为可编译的 `\x` 转义字符串（与既有 `CN_*` 同格式）。

- [ ] **Step 2: 调整 `verdict_text()` 与 `family_text()`**

`verdict_text(const UefiBootEntry* e)` 由 `BlockReason` 映射返回：`ok`→`CN_VER_OK`；`bootcurrent`→`CN_VER_BOOTCURRENT`；`cannot_confirm`→`CN_VER_CANNOT`；`kylin_has_system`→`CN_VER_KYLIN_SYS2`；`windows_has_system`→`CN_VER_WIN_SYS2`；`unknown_system`→`CN_VER_FW_BUILTIN`；其它→`CN_VER_UNSURE`。
`family_text()` 增加 `其它`（`CN_FAM_OTHER`）分支（Family==0）。

- [ ] **Step 3: 改造 `BootPickProc` 列与单元格填充**

列（5 列）：`编号 | 描述 | 归属 | 引导文件 | 判定`。
- 编号：`Boot%04X`。
- 描述：`e->Description`；若为空串 → `CN_DESC_BUILTIN`；若 `Family==0 && FileExists!=1`（固件内置）→ 前缀 `CN_TAG_FW`。
- 归属：`family_text(e)`。
- 引导文件：`FileExists==1→CN_FILE_EXISTS`，`==0→CN_FILE_MISSING`，否则 `CN_FILE_UNKNOWN`。
- 判定：`verdict_text(e)`。
- 列宽调整使 5 列在既有窗口宽度内可读（编号≈70、描述≈240、归属≈80、引导文件≈80、判定≈200）。
保留既有：不可删行清勾选态、`LVN_ITEMCHANGING` 禁钩、`IDD_PICKER_DELETE`/`RESTORE`/`IDCANCEL` 逻辑。

- [ ] **Step 4: 顶部提示行与底部统计**

- `WM_CREATE` 内新增一行静态文本控件（`CN_PICKER_HINT2`），置于 ListView 上方。
- 列表填充完成后，设置底部状态文本：`sprintf(buf, "%s%d%s%d%s", CN_SUM_PRE, EntryCount, CN_SUM_MID, deleteCount, CN_SUM_SUF)`，其中 `deleteCount` = `Deletable` 为真的条数。文本控件用 `g_logFont`（宋体）渲染。

- [ ] **Step 5: 构建与冒烟**

Run: `powershell -ExecutionPolicy Bypass -File build.ps1`
然后 `dist\FirpeCleaner64.exe`（dev 机为 UEFI；点「清理残留启动项」）。
Expected: 构建两个 exe 成功；对话框弹出、5 列表头与内容中文正常渲染（不乱码）、描述为空行显示「（UEFI 内置项）」、固件项显示 `[固件]` 前缀、不可删行复选框灰且不可勾选、底部显示「共 N 项，可删除 M 项」。
（无法目视时，由 reviewer 逐行核对代码映射正确、无行→索引错位。）

- [ ] **Step 6: 提交**

```bash
git add firpe-cleaner-native/src/main.c
git commit -m "feat(gui): friendlier boot-entry picker (5 cols, plain verdict, hints, counts)"
```

---

### Task 3: 构建、dev 验证、打包 V29

**Files:**
- Modify: `firpe-cleaner-native/README.txt`（版本号 → v29；说明诊断段与新展示）
- Create: `firpe-cleaner-native/dist/FirpeCleaner-Native-v29.zip`

**Interfaces:**
- Consumes：Task 1/2 的产物与自检输出。

- [ ] **Step 1: 全量构建与回归自检**

Run: `powershell -ExecutionPolicy Bypass -File build.ps1`，然后 `dist\FirpeCleaner64.exe -uefitest`。
Expected: 两 exe 生成；`dist\uefi-test.txt` 含全部新段；与 `uefi-test.baseline.txt` 对照旧行无回归。

- [ ] **Step 2: 更新 README.txt 版本**

将版本号更新为 v29，追加一句：新增 `-uefitest` 诊断段（GPT 类型/Linux 探测/逐条分类）与勾选对话框友好化展示。
Expected: README 顶部版本为 v29。

- [ ] **Step 3: 打包**

Run（布局同 v28）：
```powershell
Compress-Archive -Path dist\FirpeCleaner32.exe,dist\FirpeCleaner64.exe,firpe-cleaner-native\README.txt -DestinationPath dist\FirpeCleaner-Native-v29.zip -Force
```
Expected: 生成 `dist\FirpeCleaner-Native-v29.zip`。

- [ ] **Step 4: 提交**

```bash
git add firpe-cleaner-native/README.txt
git commit -m "chore: bump to v29 and package distribution"
```
（`dist\*.zip`/`*.exe` 若被 .gitignore 忽略则不入库。）

---

## Self-Review

**1. Spec coverage：** §4 诊断段 → Task 1（辅助函数/Probe Ex/插入位置/输出格式全覆盖）；§5 展示友好化（5.1–5.4 方案A）→ Task 2（列、判定文案、提示、统计、`[固件]` 标记）；§7 验证 → Task 1 Step5 / Task 2 Step5 / Task 3 Step1；§9 交付与打包 → Task 3。§5.5 方案B 明示为可选、未选，不实现。

**2. Step scan：** 每步单一动作 + 可核对结果；GBK 宏由生成命令产出（不臆造字节）；无 "TBD/添加适当校验" 之类空步。

**3. Type consistency：** `guid_canon/gpt_kind_name/ProbeLinuxVolumeFlagEx` 名称与签名在 Task 1 定义、在本文档统一引用；`verdict_text/family_text` 在 Task 2 统一引用；`BlockReason` 取值集合（ok/bootcurrent/cannot_confirm/kylin_has_system/windows_has_system/unknown_system）与既有 `UefiClassifyEntries` 一致。

**4. Review Focus：** Focus1（sys=present 触发源）由 Task1 Step4 的 GPT/LinuxProbe 段覆盖；Focus2（enumOk=0）由 `VisibleDisks`+`GptParts` 对照覆盖；Focus3（空描述/固件项）由 Task2 Step3 覆盖；Focus4（全 0/未知类型）由 Task1 Step2 `kind=unknown` 覆盖；Focus5（guid_canon 小端）由 Task1 Step5 用 ESP 常量核对覆盖。

**5. Proportion：** 计划长度与 spec 相当；代码块仅为签名/常量/命令，未替换实现。
