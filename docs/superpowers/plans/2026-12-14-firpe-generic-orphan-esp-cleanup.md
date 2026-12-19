# 通用「孤儿 ESP 引导目录」清理 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 v36 的麒麟专用「清理麒麟引导文件」按钮替换为通用的「孤儿 ESP 引导目录」清理：扫描所有 ESP 上的 `\EFI\<name>` 一级子目录，对「身份可识别 + 无启动项引用 + 所属系统确证不存在」的目录，先备份后删除。

**Architecture:** 分三层落地——(1) `uefi_clean.c` 新增纯函数 `OrphanDecide`（判定）与只读枚举 `EspFindEfiSubdirs`（枚举+预计算+调用判定），并在 `RunUefiSelfTest` 增加只读 dump 段与合成断言；(2) `backup.c` 把麒麟硬编码的文件操作参数化为「ESP 相对子目录名」，并在 `info.txt` 记录 `subdir=` 供恢复按名回拷；(3) `main.c` 用通用入口（后台只读扫描 → 目录列表对话框，候选可勾选、非候选灰色禁选 → 逐项先备份后删除）替代 v36 按钮链路。

**Tech Stack:** 原生 Win32 C（TCC 编译，无 .rc 资源，自建窗口 + 模态循环），`build.ps1` 构建，`-uefitest`/`-lvtest` 自检。

**Spec:** `docs/superpowers/specs/2026-12-14-firpe-generic-orphan-esp-cleanup-design.md`

## Global Constraints

- 构建：cwd=`firpe-cleaner-native`，`powershell -ExecutionPolicy Bypass -File build.ps1`，**末行必须为 `== Build OK ==`**。
- 自检：`.\dist\FirpeCleaner64.exe -uefitest` 与 `-lvtest` **退出码 0**；`dist\uefi-test.txt` 必须保持 `fsig_synth_allok=1`、`classify_synth_allok=1`、`verdict_synth_allok=1`、`diskinfo_synth_allok=1`，并新增 `orphan_synth_allok=1`。
- 本项目无单测框架：「测试」即 `-uefitest` 自检断言。纯函数用合成断言验证（先写断言、再实现，同任务内完成）。
- 硬约束（规格 §4）：先备份后删除、可完全恢复；认不出身份不碰；**宁漏不删**；候选**默认不勾选**；**不对 Microsoft 开特权**（Windows 确证不存在时 `\EFI\Microsoft` 同样可删）；只读探测不得写固件/写盘（删除仅在 `ExecuteGenericOrphanClean` 内、且备份成功之后）。
- 固件不可读（`FirmwareReadable==0` 或 `Degraded==1`）→ **一律不产生候选**（`reason=firmware_unreadable`）。
- 日志字符串纯 ASCII；源码注释中文；版本号递增（`v37` → `v38`）。
- **不执行任何 `git commit`/`git push`（用户明确要求）。** 每个任务收尾 = 构建 + 自检通过，改动保留在工作区（**不提交**）。

## Review Focus

规格隐含、但无自动化测试覆盖、最易被使用者撞上的五类情形（每类在其所属任务里补一条自检断言或明确验证）：

1. **固件启动项不可读/降级**：任何目录都不得成为候选（否则「无引用」被误判为空集恒真）。
2. **名字表未命中但目录内容可判族**：目录含 `bootmgfw.efi` → Windows、含 `grubx64.efi`/`shimx64.efi` → Linux；两者皆无 → 不识别、跳过。
3. **`\EFI\Microsoft` 不得有特权**：Windows 确证不存在时同样候选；Windows 探测遇「不可检查的卷/分区」→ 判 unknown → 保留。
4. **恢复按子目录名回拷**：删除 `\EFI\Microsoft`/`\EFI\ubuntu` 后，恢复须回拷到原 `\EFI\<name>`（不能固定 kylin）；旧备份（无 `subdir=` 行）默认 kylin。
5. **引用检测的降级信号**：`FilePath` 含 `?`（非 ASCII 被替换）→ 视为「可能引用」→ 阻断；`HasFilePathNode==0` → 不构成引用。

---

### Task 1: uefi_clean — OrphanDecide 纯函数 + EspFindEfiSubdirs 只读枚举 + 自检

**Files:**
- Modify: `firpe-cleaner-native/src/uefi_clean.h`（新增枚举、`OrphanVerdict`、`EspSubdirInfo`、两个函数声明）
- Modify: `firpe-cleaner-native/src/uefi_clean.c`（实现 + 名字表 + 内容兜底 + 引用检测 + 系统存在性探测聚合 + 自检段/断言）
- Test: `-uefitest` 自检（`uefi_clean.c` 内 `RunUefiSelfTest`）

**Interfaces:**
- Consumes（既有，勿改语义）：`g_exGptParts`/分区枚举（ESP 分区、`linuxfs`/`linuxlvm` 类型）、`FindPartitionVolByGuid`、`ProbeLinuxFsSignature`（三态 1/0/-1）、`ProbeLinuxVolumeFlagEx`、`UefiScanEntries`、类型 `UefiBootEntry`（含 `FilePath`、`HasFilePathNode`、`Family`）与 `UefiCleanResult`（含 `FirmwareReadable`、`Degraded`、`EntryCount`、`Entries`）。
- Produces（本任务给出，后续任务引用）：
  - `enum { REF_NONE=0, REF_FOUND=1, REF_UNKNOWN=2 };`（启动项引用状态）
  - `enum { SYS_ABSENT=0, SYS_PRESENT=1, SYS_UNKNOWN=2 };`（系统存在性）
  - `typedef struct { int candidate; const char* reason; } OrphanVerdict;`
  - `OrphanVerdict OrphanDecide(int family, int refState, int sysState, int fwReadable, int genericHasOtherValidSys);`
  - `typedef struct { char vol[MAX_PATH]; unsigned char guid[16]; char name[64]; int fileCount; int family; int candidate; char reason[24]; } EspSubdirInfo;`
  - `int EspFindEfiSubdirs(const UefiBootEntry* entries, int entryCount, EspSubdirInfo* out, int max);`（返回条目数 `>=0`，纯只读）
  - 族常量沿用既有 `UefiBootEntry.Family` 取值：`1=Windows`、`2=Linux`；新增 `0=Generic`（`\EFI\BOOT`）与「未识别」用 `-1`。
  - `reason` 取值（ASCII）：`ok` / `boot_ref` / `boot_ref_unknown` / `unknown_identity` / `system_present` / `cannot_confirm` / `firmware_unreadable`。

- [ ] **Step 1: 在 `uefi_clean.h` 声明枚举与结构**

在 `UefiCleanResult` 相关声明附近加入上面 Produces 中的枚举、`OrphanVerdict`、`EspSubdirInfo`、以及 `OrphanDecide`/`EspFindEfiSubdirs` 声明。`family` 参数语义：`1=Windows`、`2=Linux`、`0=Generic`、`-1=未识别`。

- [ ] **Step 2: 在 `uefi_clean.c` 实现 `OrphanDecide`（纯函数，无副作用）**

```c
OrphanVerdict OrphanDecide(int family, int refState, int sysState,
                           int fwReadable, int genericHasOtherValidSys)
{
    OrphanVerdict v; v.candidate = 0; v.reason = "cannot_confirm";
    if (!fwReadable)                 { v.reason = "firmware_unreadable"; return v; }
    if (family < 0)                  { v.reason = "unknown_identity";    return v; }
    if (refState == REF_FOUND)       { v.reason = "boot_ref";            return v; }
    if (refState == REF_UNKNOWN)     { v.reason = "boot_ref_unknown";    return v; }
    /* refState == REF_NONE */
    if (family == 0 /*Generic*/) {
        if (genericHasOtherValidSys) { v.reason = "system_present"; return v; }
        v.candidate = 1; v.reason = "ok"; return v;
    }
    if (sysState == SYS_PRESENT)     { v.reason = "system_present"; return v; }
    if (sysState == SYS_UNKNOWN)     { v.reason = "cannot_confirm"; return v; }
    v.candidate = 1; v.reason = "ok"; return v;   /* SYS_ABSENT */
}
```

（`family` 函数名请避免与既有 `gpt_kind_name`/`family_text` 冲突，可用 `OrphanDecide` 内部直接比对整型常量。）

- [ ] **Step 3: 名字表 + 内容兜底（R1）**

新增静态函数：

- `static int SubdirFamilyByName(const char* name)` —— 大小写不敏感整名匹配，返回族：
  - `Microsoft` → 1（Windows）；
  - Linux 族（返回 2）：`grub`、`systemd`、`redhat`、`rhel`、`centos`、`fedora`、`rocky`、`almalinux`、`alma`、`oracle`、`scientific`、`opensuse`、`opensuse-leap`、`suse`、`sles`、`mageia`、`debian`、`ubuntu`、`mint`、`linuxmint`、`kali`、`pop`、`pop_os`、`elementary`、`zorin`、`raspbian`、`arch`、`archlinux`、`manjaro`、`endeavouros`、`garuda`、`gentoo`、`nixos`、`alpine`、`void`、`slackware`、`solus`、`clear`、`kylin`、`neokylin`、`openkylin`、`uos`、`deepin`、`dde`、`openeuler`、`euler`、`euleros`、`fangde`、`redflag`、`hongqi`、`isoft`、`puhua`、`sugon`、`yiming`、`zt`、`zteg`；
  - `BOOT` → 0（Generic）；
  - 未命中 → -1。
  用 `_stricmp`（或 TCC 可用的大小写不敏感比较）逐项比对；表尽量列全（多列一个名字最坏只是「永不命中→跳过」，无害）。
- `static int SubdirFamilyByContent(const char* vol, const char* name)` —— 枚举 `<vol>EFI\<name>*.efi` 的文件名：含 `bootmgfw.efi`/`bootmgr.efi` → 1；含 `grubx64.efi`/`grubia32.efi`/`grubaa64.efi`/`shimx64.efi`/`shimaa64.efi` → 2；否则（仅 `BOOTX64.EFI` 等回退镜像或无 .efi）→ 若目录名为 `BOOT` 返回 0，否则 -1。
- `static int SubdirFamily(const char* vol, const char* name)` —— 先 `SubdirFamilyByName`，命中即返回；未命中再 `SubdirFamilyByContent`。

- [ ] **Step 4: 引用检测（R2）**

新增 `static int SubdirRefState(const UefiBootEntry* entries, int n, const char* name)`：
- 遍历 `entries[0..n)`：`HasFilePathNode==0` → 跳过该条；`FilePath` 含 `?` → 记 `sawUnknown=1`；`stristr(FilePath, "\\EFI\\<name>\\")`（大小写不敏感、`<name>` 逐字）→ 立即返回 `REF_FOUND`。
- 遍历完：`sawUnknown` → `REF_UNKNOWN`；否则 `REF_NONE`。
- 需一个小写化比较辅助（可仿既有 `stristr` 实现，或先转小写副本）。

- [ ] **Step 5: 系统存在性探测（R3）**

- 复用既有 Linux 存在性聚合逻辑（见规格 §5.3）：新增 `static int ProbeLinuxSystemState(void)` —— 遍历 `g_exGptParts` 中 `linuxfs`/`linuxlvm` 分区调 `ProbeLinuxFsSignature`，并调 `ProbeLinuxVolumeFlagEx`；聚合「任一存在→`SYS_PRESENT`；否则任一无法确认→`SYS_UNKNOWN`；全部确证为空且无 Linux 分区→`SYS_ABSENT`」。（若既有代码已有等价聚合函数，直接复用，勿另起炉灶。）
- 新增 `static int ProbeWindowsSystemState(void)` —— 遍历已挂载卷，检查 `<vol>Windows\System32\` 是否存在：存在→`SYS_PRESENT`；否则若存在任一「未能挂载成卷的 NTFS/`basic` 分区」或「`GetFileAttributesA` 返回访问被拒的卷」→`SYS_UNKNOWN`；否则→`SYS_ABSENT`。**独立于 `UefiClassifyEntries`**（不改其 `SystemExists` 语义）。
- `static int SysStateForFamily(int family)` → Windows 走 `ProbeWindowsSystemState`，Linux 走 `ProbeLinuxSystemState`，其它返回 `SYS_ABSENT`。

- [ ] **Step 6: `EspFindEfiSubdirs` 只读枚举**

实现（纯只读；`out` 满则截断）：

```
count = 0
winPresent = (ProbeWindowsSystemState() == SYS_PRESENT)
linuxPresent = (ProbeLinuxSystemState() == SYS_PRESENT)
genericHasOtherValidSys = (winPresent || linuxPresent)
fwReadable = (g_uefiResult.FirmwareReadable && !g_uefiResult.Degraded) ? 1 : 0
for each 分区 p in g_exGptParts where p 是 ESP:
    取 vol = FindPartitionVolByGuid(p.guid)   // 失败则跳过该 ESP
    for each 一级子目录 name under <vol>EFI\:
        fam = SubdirFamily(vol, name)
        if fam < 0: continue                 // 认不出身份 → 不枚举、不碰
        refState = SubdirRefState(entries, entryCount, name)
        sysState = SysStateForFamily(fam)
        v = OrphanDecide(fam, refState, sysState, fwReadable, genericHasOtherValidSys)
        out[count] = { vol, p.guid, name, CountFilesUnder(<vol>EFI\<name>), fam, v.candidate, v.reason }
        count++；若 count == max 则返回
return count
```

`static int CountFilesUnder(const char* dir)`：只读递归计数（无文件返回 0）。

- [ ] **Step 7: 自检段「== ESP EFI subdirs (read-only) ==」**

在 `RunUefiSelfTest` 中「`== ESP kylin files (read-only) ==`」段之后、合成断言段之前插入（纯只读，输出到自检文件）：

```c
fprintf(f, "== ESP EFI subdirs (read-only) ==\n");
{
    UefiCleanResult r; memset(&r, 0, sizeof(r));
    UefiScanEntries(&r);                 /* 局部扫描结果，显式传给枚举 */
    EspSubdirInfo items[64];
    int n = EspFindEfiSubdirs(r.Entries, r.EntryCount, items, 64);
    int i;
    for (i = 0; i < n; i++)
        fprintf(f, "EspSubdir[%d]: vol=%s name=%-12s files=%d family=%d candidate=%d reason=%s\n",
                i, items[i].vol, items[i].name, items[i].fileCount,
                items[i].family, items[i].candidate, items[i].reason);
}
```

- [ ] **Step 8: 合成断言 `orphan_synth_allok`**

在 `RunUefiSelfTest` 末尾、既有 `..._synth_allok` 输出附近，加入 `OrphanDecide` 的合成断言，并输出 `orphan_synth_allok=1`：

```
pass = 1
pass &= chk(OrphanDecide(2, REF_NONE,  SYS_ABSENT,  1, 0), 1, "ok");
pass &= chk(OrphanDecide(2, REF_NONE,  SYS_PRESENT, 1, 0), 0, "system_present");
pass &= chk(OrphanDecide(2, REF_NONE,  SYS_UNKNOWN, 1, 0), 0, "cannot_confirm");
pass &= chk(OrphanDecide(2, REF_FOUND, SYS_ABSENT,  1, 0), 0, "boot_ref");
pass &= chk(OrphanDecide(2, REF_UNKNOWN,SYS_ABSENT, 1, 0), 0, "boot_ref_unknown");
pass &= chk(OrphanDecide(2, REF_NONE,  SYS_ABSENT,  0, 0), 0, "firmware_unreadable");
pass &= chk(OrphanDecide(1, REF_NONE,  SYS_ABSENT,  1, 0), 1, "ok");            /* Microsoft 无特权 */
pass &= chk(OrphanDecide(1, REF_NONE,  SYS_UNKNOWN, 1, 0), 0, "cannot_confirm");
pass &= chk(OrphanDecide(0, REF_NONE,  SYS_ABSENT,  1, 0), 1, "ok");            /* Generic 无其它系统 */
pass &= chk(OrphanDecide(0, REF_NONE,  SYS_ABSENT,  1, 1), 0, "system_present");/* Generic 仍有系统 */
pass &= chk(OrphanDecide(-1,REF_NONE,  SYS_ABSENT,  1, 0), 0, "unknown_identity");
fprintf(f, "orphan_synth_allok=%d\n", pass ? 1 : 0);
```

`chk(v, want_cand, want_reason)` 是一个小辅助：`(v.candidate==want_cand && strcmp(v.reason,want_reason)==0)`。

- [ ] **Step 9: 构建**

Run: `powershell -ExecutionPolicy Bypass -File build.ps1`
Expected: 末行 `== Build OK ==`

- [ ] **Step 10: 运行自检**

Run: `.\dist\FirpeCleaner64.exe -uefitest`（Expected 退出码 0）；随后 Read `dist\uefi-test.txt`，确认出现 `== ESP EFI subdirs (read-only) ==` 段，且 `fsig_synth_allok=1`、`classify_synth_allok=1`、`verdict_synth_allok=1`、`diskinfo_synth_allok=1`、`orphan_synth_allok=1`。

- [ ] **Step 11: 收尾（不提交）**

Run: `git status`（Expected：`uefi_clean.c`/`uefi_clean.h` 为已修改）。**不执行 `git commit`。**

---

### Task 2: backup — EFI 子目录参数化 + Subdir 记录/恢复

**Files:**
- Modify: `firpe-cleaner-native/src/backup.h`
- Modify: `firpe-cleaner-native/src/backup.c`
- Modify（仅调用点适配，保持构建）：`firpe-cleaner-native/src/main.c`

**Interfaces:**
- Consumes：Task 1 无依赖（可独立完成）；既有 `copy_tree`/`delete_tree` 辅助、`BackupCreate`/`BackupFinalize`/`BackupList`/`BackupRestore` 既有实现。
- Produces：
  - `int BackupCreate(const unsigned char* guid16, const int* nums, int nnums, const char* subdir, char* bakDirOut, int cap);`（新增 `subdir` 参数）
  - `int BackupCopyEfiSubdir(const char* bakDir, const char* espVol, const char* subdir);`（替代 `BackupCopyKylinFiles`）
  - `int BackupRemoveEfiSubdir(const char* espVol, const char* subdir);`（替代 `BackupRemoveKylinFiles`）
  - `BackupEntry` 新增字段 `char Subdir[64];`
  - `int BackupList(BackupEntry* out, int max);`（签名不变）
  - `int BackupRestore(const BackupEntry* be, const char* espVol, ...);`（签名不变，内部改用 `be->Subdir`）

- [ ] **Step 1: `backup.h` 改签名与结构**

- `BackupEntry` 增加 `char Subdir[64];`。
- `BackupCreate` 声明改为含 `const char* subdir`（置于 `nnums` 之后、`bakDirOut` 之前）。
- 删除 `BackupCopyKylinFiles`/`BackupRemoveKylinFiles` 声明，新增 `BackupCopyEfiSubdir`/`BackupRemoveEfiSubdir` 声明。

- [ ] **Step 2: `BackupCreate` 写 `subdir=`（`backup.c`）**

在 `BackupCreate` 写 `info.txt` 处新增一行：`subdir=<subdir>`；当 `subdir==NULL` 或空串时写 `subdir=none`。其余行不变。

- [ ] **Step 3: 参数化拷贝/删除（`backup.c`）**

- `BackupCopyEfiSubdir(bakDir, espVol, subdir)`：把现 `BackupCopyKylinFiles` 中硬编码的 `EFI\kylin` 改为由 `espVol + "EFI\\" + subdir` 构造源路径，目标 `bakDir\EFI\<subdir>`；**语义保持不变**：源不存在返回 0、递归拷贝返回文件数、失败返回负值、父目录 `EFI` 先补建。
- `BackupRemoveEfiSubdir(espVol, subdir)`：把现 `BackupRemoveKylinFiles` 的 `EFI\kylin` 改为 `espVol + "EFI\\" + subdir`，`delete_tree` + 删顶层目录，语义不变。
- 删除旧函数 `BackupCopyKylinFiles`/`BackupRemoveKylinFiles`（不留包装）。

- [ ] **Step 4: `BackupList` 解析 `subdir=`（`backup.c`）**

parsing manifest 行得到 `be.Dir` 后，打开 `<root>\<be.Dir>\info.txt` 读取 `subdir=` 行写入 `be.Subdir`；**无该行（旧备份）时默认 `kylin`**。manifest 行格式**不变**。

- [ ] **Step 5: `BackupRestore` 按 `be->Subdir` 回拷（`backup.c`）**

把现硬编码的 `bakDir\EFI\kylin`（源）与 `<espVol>EFI\kylin`（目标）改为 `bakDir\EFI\<be->Subdir>` 与 `<espVol>EFI\<be->Subdir>`；其余（提权、失败处理）不变。

- [ ] **Step 6: 适配调用点（`main.c`，保持构建）**

- `ExecuteBootDeletion` 中备份/拷贝/删除调用（v36 后为 `BackupCopyKylinFiles`/`BackupRemoveKylinFiles` 的调用点）：
  - `BackupCreate(...)` 传 `subdir="kylin"`；
  - `BackupCopyKylinFiles(...)` → `BackupCopyEfiSubdir(bakDir, vol, "kylin")`；
  - `BackupRemoveKylinFiles(...)` → `BackupRemoveEfiSubdir(vol, "kylin")`。
- v36 按钮链路（`ExecuteEspKylinClean` 等）中的同类调用点：同样传 `"kylin"`（**本任务只求构建通过；这些函数将在 Task 3 被整体替换/删除**）。
- 其余 `BackupCreate` 调用点（无效启动项/普通清理路径，`subdir==NULL`）传 `NULL`。

- [ ] **Step 7: 构建**

Run: `powershell -ExecutionPolicy Bypass -File build.ps1`
Expected: 末行 `== Build OK ==`

- [ ] **Step 8: 自检不回退**

Run: `.\dist\FirpeCleaner64.exe -uefitest`（Expected 退出码 0，`orphan_synth_allok=1` 及四个既有 =1 保持）；Run: `.\dist\FirpeCleaner64.exe -lvtest`（Expected 退出码 0）。

- [ ] **Step 9: 收尾（不提交）**

Run: `git status`（Expected：`backup.c`/`backup.h`/`main.c` 已修改）。**不执行 `git commit`。**

---

### Task 3: main.c — 通用清理入口（替代 v36 按钮）+ 目录列表对话框 + 先备份后删除

**Files:**
- Modify: `firpe-cleaner-native/src/main.c`

**Interfaces:**
- Consumes：Task 1 的 `EspFindEfiSubdirs`/`EspSubdirInfo`；Task 2 的 `BackupCreate`（含 `subdir`）、`BackupCopyEfiSubdir`、`BackupRemoveEfiSubdir`、`BackupFinalize`；既有 `UefiScanEntries`、`CreateDlgFrame`/`RunModalLoop`、`BootPickerProc` 对话框模式、`delete_dir_tree`（或等价清理辅助）、`AppendLog`/`BootLog`。
- Produces：无对外 API；仅内部 `main.c` 变更。

- [ ] **Step 1: 重命名/新增标识与文案**

- `#define IDC_ESPKYLIN 106` → `#define IDC_ESPORPHAN 106`（数值不变）。
- `WM_APP_ESPKYLIN_DONE (WM_APP + 4)` → `WM_APP_ESPORPHAN_DONE (WM_APP + 4)`。
- 全局 `g_espKylinBtn` → `g_espOrphanBtn`。
- 新增/改文案宏（GBK 字节转义，须按既有 `.NET GBK 936` 方法核对字节）：
  - `CN_ESPORPHAN_CLEAN` —— 按钮文案，如「清理残留引导目录…」（弱化档按钮）。
  - `CN_ESP_NOORPHAN` —— 「未发现可清理的残留引导目录」。
  - `CN_ESPORPHAN_TITLE` —— 对话框标题「选择要清理的残留引导目录」。
  - `CN_ESPORPHAN_HINT` —— 「勾选要清理的目录；灰色不可勾选，右侧「判定」给出原因。」
  - `CN_HDR_VOL`（ESP 卷）、`CN_HDR_DIR`（目录名）、`CN_HDR_FILECNT`（文件数）。
  - 判定列文案（映射 `reason`）：`CN_VER_OK`（ok，复用）、`CN_VER_BOOTREF`（boot_ref）、`CN_VER_REFUNKNOWN`（boot_ref_unknown）、`CN_VER_SYSPRESENT`（system_present）、`CN_VER_CANNOT`（cannot_confirm，复用）、`CN_VER_FWUNREAD`（firmware_unreadable）。
  - `CN_FAM_LINUX`（「Linux」）—— 仅本对话框用，不改动引导项 picker 的 `CN_FAM_KYLIN`。
  - `CN_ESPORPHAN_DONE` —— 「残留引导目录已备份并清理完成」。
- 删除仅 v36 按钮使用的宏（`CN_ESPKYLIN_CLEAN`/`CN_ESP_NOKYLIN`/`CN_ESP_KYLIN_CONFIRM`/`CN_ESP_KYLIN_DONE`），若其未被别处引用。

- [ ] **Step 2: 弱化档按钮（布局）**

`CreateControls`：`g_espOrphanBtn` 用 `CN_ESPORPHAN_CLEAN`、ID `IDC_ESPORPHAN`，字号仍用 `g_logFont`。`LayoutControls` 把该按钮**尺寸调小**并与上方按钮拉层级（如 `x = W-500, y = y_mid + 3, w = 150, h = 24`；具体数值可微调，但须明显小于「清除/清理残留启动项」的 `h=30`）。同步更新 `WM_SETFONT` 行。

- [ ] **Step 3: 判定/族显示辅助（`main.c`）**

- `static const char* OrphanReasonText(const char* reason)` —— 把 ASCII `reason` 映射到上面的中文 `CN_VER_*`。
- `static const char* OrphanFamilyText(int fam)` —— `1→CN_FAM_WIN`、`2→CN_FAM_LINUX`、`0→CN_FAM_OTHER`。
- 二者仅供新对话框使用。

- [ ] **Step 4: 目录列表对话框（类 `ESPORPHAN_CLASS` + `EspOrphanProc`）**

以 `BootPickerProc` 为模板新增：
- 上下文 `static struct { EspSubdirInfo items[64]; int count; int checked[64]; int nsel; HWND lv; int result; } g_orphanCtx;`
- 列表 `LVS_REPORT | LVS_EX_CHECKBOXES | LVS_EX_FULLROWSELECT`，列：ESP 卷 / 目录名 / 归属 / 文件数 / 判定。
- 填充：`candidate==1` 的行 `ListView_SetCheckState` 默认 `FALSE`（不勾选，可勾选）；`candidate==0` 的行置灰禁选（`LVIS_CUT` 风格或仿 picker 的「灰色不可勾选」做法），判定列显示 `OrphanReasonText(reason)`。
- 「清理勾选」按钮：收集勾选行到 `g_orphanCtx.checked[]`/`nsel`，`EndDialog`（`result=IDOK`）；「取消」→ `result=IDCANCEL`。
- `EspOrphanPicker(void)`：populate from `g_orphanCtx`（条目在 Step 6 填充），`CreateDlgFrame` + `RunModalLoop`，返回 `result`。

- [ ] **Step 5: 后台扫描 + 完成回调**

- `static void WorkerEspOrphan(void)`：调用 `UefiScanEntries(&g_uefiResult)`（只读枚举启动项），完成后 `PostMessage(g_mainWnd, WM_APP_ESPORPHAN_DONE, 0, 0)`。
- `static void StartEspOrphanClean(void)`：若 `g_uefiBusy || g_cleaning` 直接返回；置 `g_uefiBusy=1`，`CreateThread(NULL,0,WorkerEspOrphan,...)`。
- `static void OnEspOrphanDone(void)`：
  1. `g_uefiBusy = 0`；
  2. `g_orphanCtx.count = EspFindEfiSubdirs(g_uefiResult.Entries, g_uefiResult.EntryCount, g_orphanCtx.items, 64);`
  3. 计算 `hasCandidate`（任一 `candidate==1`）；无候选 → 状态栏/日志显示 `CN_ESP_NOORPHAN`，**不弹窗**，返回；
  4. 否则 `if (EspOrphanPicker() == IDOK && g_orphanCtx.nsel > 0) ExecuteGenericOrphanClean();`

- [ ] **Step 6: `ExecuteGenericOrphanClean`（先备份后删除，逐项）**

主线程同步执行。对 `g_orphanCtx.checked[]` 中每一项 `it`：

```
char bakDir[MAX_PATH];
if (BackupCreate(it.guid, NULL, 0, it.name, bakDir, sizeof(bakDir)) < 0) { 记 skipped; continue; }
int nf = BackupCopyEfiSubdir(bakDir, it.vol, it.name);
if (nf <= 0) { delete_dir_tree(bakDir); 记 skipped; continue; }               /* 半成品清掉，不删 */
if (BackupFinalize(bakDir, it.guid, NULL, 0, 1) != 0) { 记 skipped; continue; }/* 保留备份，不删 */
if (BackupRemoveEfiSubdir(it.vol, it.name) != 0) { 记 skipped; continue; }     /* 原文件仍在 ESP */
记 cleaned;
```

全程 `nums=NULL,count=0`（不写固件）。结束用 `AppendLog` 汇总 `cleaned/skipped`，并弹一次 `CN_ESPORPHAN_DONE`（有成功时）。

- [ ] **Step 7: 接线（替换 v36）**

- 删除 v36 函数：`WorkerEspKylin`/`StartEspKylinClean`/`ExecuteEspKylinClean`/`OnEspKylinDone`（及其专属辅助），由本任务新函数整体替代。
- `WM_COMMAND`：`IDC_ESPKYLIN → StartEspKylinClean` 改为 `IDC_ESPORPHAN → StartEspOrphanClean`。
- `WM_APP_ESPKYLIN_DONE → OnEspKylinDone` 改为 `WM_APP_ESPORPHAN_DONE → OnEspOrphanDone`。
- `WinMain` 类注册：`RESTORE_CLASS` 之后新增 `wc.lpfnWndProc = EspOrphanProc; wc.lpszClassName = ESPORPHAN_CLASS; RegisterClassA(&wc);`
- 确认 `main.c` 中已无 `BackupCopyKylinFiles`/`BackupRemoveKylinFiles` 残留引用（Task 2 的临时 `"kylin"` 调用点随 v36 函数一并删除）。

- [ ] **Step 8: 构建**

Run: `powershell -ExecutionPolicy Bypass -File build.ps1`
Expected: 末行 `== Build OK ==`（且无 unused/undeclared 警告导致的失败）。

- [ ] **Step 9: 自检不回退**

Run: `.\dist\FirpeCleaner64.exe -uefitest`（Expected 退出码 0，五个 `..._synth_allok=1`）；`.\dist\FirpeCleaner64.exe -lvtest`（Expected 退出码 0，`lvtest.txt` 生成）。

- [ ] **Step 10: 人工核对（记录到完成说明）**

启动 GUI，确认按钮文案为通用措辞；点击后若本机无候选应显示「未发现可清理的残留引导目录」提示（不弹空列表对话框）；若列表中同时存在候选与非候选行，确认**候选默认未勾选、非候选行灰色禁选**、判定列给出原因。

- [ ] **Step 11: 收尾（不提交）**

Run: `git status`（Expected：`main.c` 已修改）。**不执行 `git commit`。**

---

### Task 4: README v38 节 + 打包（不提交）

**Files:**
- Modify: `firpe-cleaner-native/dist/README.txt`
- Create: `firpe-cleaner-native/dist/FirpeCleaner-Native-v38.zip`

**Interfaces:**
- Consumes：Task 1–3 的构建产物 `dist\FirpeCleaner32.exe`、`dist\FirpeCleaner64.exe`。

- [ ] **Step 1: 升版本 + 追加 v38 节（`dist/README.txt`）**

- 首行 `FirPE Disk Cleaner (Native x86/x64) v37` → `v38`。
- 在既有 `v37 changes (...)` 节之前追加 `v38 changes (...)` 节，记述：通用「孤儿 ESP 引导目录」清理取代麒麟专用按钮；名字表 + `.efi` 内容兜底的广谱系统识别（含国产 Linux）；判定规则（可识别身份 + 无启动项引用 + 所属系统确证不存在、默认不勾选、先备份后删除）；`\EFI\Microsoft` 无特权；备份 `info.txt` 记录 `subdir=`、恢复按名回拷（旧备份默认 kylin）。

- [ ] **Step 2: 打包（10 条目，反斜杠分隔，`dist\FirpeCleaner-Native-v38.zip`）**

用 `Add-Type -AssemblyName System.IO.Compression(.FileSystem)` + `[System.IO.Compression.ZipArchive]` 创建 zip，条目名使用**反斜杠**分隔，正好 10 条：

`FirpeCleaner32.exe`、`FirpeCleaner64.exe`、`README.txt`、`drivers\ps3stor.cat`、`drivers\ps3stor.cat.md5`、`drivers\ps3stor.inf`、`drivers\ps3stor.inf.md5`、`drivers\ps3stor.pdb`、`drivers\ps3stor.sys`、`drivers\ps3stor.sys.md5`

- [ ] **Step 3: 校验打包**

Run: `Add-Type -AssemblyName System.IO.Compression.FileSystem; (Get-Item dist\FirpeCleaner-Native-v38.zip).Length` 与枚举 `ZipArchive.Entries | % FullName`。
Expected: zip 存在、条目名恰为上列 10 个（反斜杠）、可读。

- [ ] **Step 4: 收尾（不提交）**

Run: `git status`（Expected：`dist/README.txt` 已修改、新增 zip）。**不执行 `git commit`。**

---

## Self-Review

- **Spec coverage**：§5.1 候选规则 → Task1 Step2–6；§5.2 识别（名字表+内容兜底）→ Task1 Step3；§5.3 存在性探测 → Task1 Step5；§5.4 引用检测+固件前置门 → Task1 Step2/4/6；§5.5 备份删除参数化+编排 → Task2 + Task3 Step6；§5.6 只读扫描+GUI → Task1 Step6–8 + Task3；§5.7 按钮分层 → Task3 Step1–2；§5.8 恢复 → Task2 Step4–5；§5.9 已决项 → 全程（固件不可读不候选、Subdir 记录、纯函数拆分、对话框列全部已识别目录、名字表列全、族只分两类、Linux 不逐发行版）。版本/打包 → Task4。
- **类型一致性**：`OrphanDecide`/`EspSubdirInfo`/`EspFindEfiSubdirs` 名称在 Task1 定义、Task3 使用一致；`BackupCreate` 的 `subdir` 参数、`BackupCopyEfiSubdir`/`BackupRemoveEfiSubdir`、`BackupEntry.Subdir` 在 Task2 定义、Task3 使用一致；`WM_APP_ESPORPHAN_DONE`/`IDC_ESPORPHAN`/`g_espOrphanBtn` 在 Task3 内自洽。
- **Review Focus 覆盖**：1→Task1 Step8（firmware_unreadable 向量）；2→Task1 Step3/8（内容兜底 + 未识别跳过）；3→Task1 Step8（Microsoft absent 可候选、Windows unknown 保留）；4→Task2 Step4/5；5→Task1 Step4 + Step8（boot_ref_unknown 向量）。
- **比例**：以签名/断言/行为为主，未逐行转写实现体。
