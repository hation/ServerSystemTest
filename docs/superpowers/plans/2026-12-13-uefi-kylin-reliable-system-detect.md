# V30 麒麟(Linux)系统存在性可靠检测 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把麒麟(Linux)启动项"是否有系统"的判据从"GPT 类型标签"换成"分区原始内容的文件系统超级块签名 + 启动项自身证据"，使已清除系统的麒麟启动项被正确判为可删（对话框出现复选框），并且读不到时一律保守保留。

**Architecture:** 全部改动在 `src\uefi_clean.c`：新增按 4096 字节对齐的只读原始盘读 `ReadDiskBytes`、纯签名扫描 `ScanFsSigsInBlocks`、区域全零 `RegionAllZero`、单分区三态探测 `ProbeLinuxFsSignature`（含自检覆盖位 `g_sysProbeOverride`）；重写 `UefiClassifyEntries` 的麒麟 `SystemExists` 判定（自身证据 > 内容证据 > 类型标签，类型标签只用于挑选"哪些分区值得探"）；`-uefitest` 增加 `FsSig[...]` 逐分区内容诊断；重连并扩展合成断言。

**Tech Stack:** 纯 C89 + TCC(tcc-0.9.27)、原生 Win32、只读。`SetFilePointerEx` 已由 TCC `include\winapi\winbase.h` 声明且在 `lib\kernel32.def` 导出；`ReadFile` 亦已导出。均为基础 API，直接调用，无需新增库、无需 `GetProcAddress`。

**Spec:** `docs/superpowers/specs/2026-12-13-uefi-kylin-reliable-system-detect-design.md`

## Global Constraints

- 纯 C89/TCC 编译；**不得新增源文件**（`build.ps1` 的 `$sources` 保持不变，本增量只改 `src\uefi_clean.c` 与 `dist\README.txt`）。
- **不得新增 import 库**；非基础 API 一律 `GetProcAddress` 动态解析（本增量用的 `SetFilePointerEx`/`ReadFile`/`CreateFileA`/`CloseHandle` 都是基础 API，直接调用）。
- 源码注释中文；**日志/自检输出字符串必须纯 ASCII**；UI 文本是 GBK `\x` 宏（本增量不改 UI）。
- 只读增量：**绝不写分区、文件、固件变量**（只用 `CreateFileA(GENERIC_READ)` + `SetFilePointerEx` + `ReadFile`）。
- `Deletable` 是唯一删除闸门；`SystemExists` 只是它的输入。不放松闸门到"因读不到就判无系统"。
- 麒麟判据**只探 `linuxfs` 与 `linuxlvm`**（不探 `linuxswap`）。偏移 `0x438`(ext)/`0x0`(XFS)/`0x10040`(btrfs)/`0x200`(LVM2)，都在 4 GiB 内，但分区 `StartOffset` 可达数百 GB，**必须 64 位定位**。
- 所有原始读**必须按 4096 字节对齐块**（非对齐 `ReadFile` 对 `\\.\PhysicalDriveN` 必然 `ERROR_INVALID_PARAMETER` 失败）。

## Review Focus

1. Linux 分区可读、内容非零、但不是任何已知签名（f2fs/LUKS/bcachefs）→ **必须判 `-1`（保留）**，绝不判 `0`。→ 由任务 1 的 `ScanFsSigsInBlocks`（返回 0）与 `RegionAllZero`（为假）合成断言，以及任务 2 的 `override=-1` 路径覆盖。
2. 原始读偏移未 4096 对齐 → 必须安全返回失败，不得崩溃/误读。→ 任务 1 合成断言 `ReadDiskBytes(0, 0x438, buf, 0x1000) == 0`。
3. 分区不可读（驱动未就绪、`Disk=9999`）→ **保守保留**（`SystemExists=-1` → `cannot_confirm`）。→ 任务 2 断言 `A3`。
4. 启动项自身证据优先：分区已不存在（`Verdict=2`）或引导文件确证缺失（`FileMissing=1`）时，**即使存在活着的 Linux 文件系统**也判 `SystemExists=0`。→ 任务 2 断言 `A2`。
5. 非麒麟族不受影响：Windows 恒 `cannot_confirm`、Other 恒 `unknown_system`、BootCurrent 恒禁删。→ 任务 2 保留断言 `C/D/E/F/G`。

---

## Task 1: 原始盘按块读 + 文件系统签名扫描 + 单分区三态探测 + `FsSig` 诊断

**Files:**
- Modify: `src\uefi_clean.c`（新增宏与 4 个 static helper；本任务**不改** `UefiClassifyEntries` 判定逻辑，仅新增自检诊断与纯函数断言）
- Test: `src\uefi_clean.c` 内 `RunUefiSelfTest`（`-uefitest` 自检），断言写入 `dist\uefi-test.txt`

**Interfaces — Produces（任务 2 依赖）:**

```c
/* 自检覆盖位：-1=真实探测；0/1=强制返回该聚合值（不读盘）。全局唯一测试接缝。 */
static int g_sysProbeOverride = -1;

/* 只读读原始盘：\\.\PhysicalDrive<disk> 的 [offset, offset+len) 读入 buf。
 * offset/len 必须 4096 对齐；成功返回 len，否则 0（含未对齐）。 */
static int ReadDiskBytes(int disk, unsigned long long offset, unsigned char* buf, int len);

/* 在已读入的两块缓冲里比对已知签名，返回位掩码（FSIG_EXT4|FSIG_XFS|FSIG_BTRFS|FSIG_LVM2）。
 * blkA 覆盖 [0,0x1000)：ext4@0x438("53 EF")、XFS@0x0("XFSB")、LVM2@0x200("LABELONE")；
 * blkB 覆盖 [0x10000,0x11000)：btrfs@"_BHRfS_M"（缓冲内偏移 0x40）；haveB=0 时不看 btrfs。 */
static int ScanFsSigsInBlocks(const unsigned char* blkA, const unsigned char* blkB, int haveB);

/* 返回 p[0..n) 是否全为 0（1=全零，0=存在非零字节）。 */
static int RegionAllZero(const unsigned char* p, int n);

/* 单 Linux 分区三态：1=PRESENT(命中已知签名)/0=EMPTY(读成功且探测区全零)/-1=UNKNOWN(读失败或非零不可识别)。
 * g_sysProbeOverride != -1 时直接返回该值（仅自检）。 */
static int ProbeLinuxFsSignature(int disk, unsigned long long start);
```

- [ ] **Step 1: 先写合成断言（引用尚不存在的 helper）**

在 `RunUefiSelfTest` 内、现有 classify 合成块（`/* ---- V28 classify 合成断言 ... */`，约 L1256）**之前**，插入：

```c
        /* ---- V30 fsig 纯函数合成断言（不读盘；验证签名偏移与三态前提）---- */
        {
            static unsigned char bA[0x1000];
            static unsigned char bB[0x1000];
            int m, r;
            int ckExt4, ckXfs, ckLvm2, ckBtrfs, ckUnkZero, ckZeroYes, ckZeroNo, ckUnaligned;

            memset(bA, 0, 0x1000); memset(bB, 0, 0x1000);
            bA[0x438] = 0x53; bA[0x439] = 0xEF;
            m = ScanFsSigsInBlocks(bA, bB, 1);
            ckExt4 = ((m & FSIG_EXT4) != 0);

            memset(bA, 0, 0x1000);
            bA[0]='X'; bA[1]='F'; bA[2]='S'; bA[3]='B';
            m = ScanFsSigsInBlocks(bA, bB, 1);
            ckXfs = ((m & FSIG_XFS) != 0);

            memset(bA, 0, 0x1000);
            memcpy(bA + 0x200, "LABELONE", 8);
            m = ScanFsSigsInBlocks(bA, bB, 1);
            ckLvm2 = ((m & FSIG_LVM2) != 0);

            memset(bA, 0, 0x1000); memset(bB, 0, 0x1000);
            memcpy(bB + 0x40, "_BHRfS_M", 8);
            m = ScanFsSigsInBlocks(bA, bB, 1);
            ckBtrfs = ((m & FSIG_BTRFS) != 0);

            /* 非零但不可识别 → 掩码必须为 0（Review Focus 1） */
            memset(bA, 0, 0x1000);
            bA[0x10] = 0x7F;
            m = ScanFsSigsInBlocks(bA, bB, 1);
            ckUnkZero = (m == 0);

            memset(bA, 0, 0x1000);
            ckZeroYes = (RegionAllZero(bA, 0x1000) == 1);
            bA[100] = 1;
            ckZeroNo  = (RegionAllZero(bA, 0x1000) == 0);

            /* 未对齐偏移必须被拒（不触盘，Review Focus 2） */
            r = ReadDiskBytes(0, 0x438ULL, bA, 0x1000);
            ckUnaligned = (r == 0);

            fprintf(f, "fsig_synth_ext4=%d\n", ckExt4);
            fprintf(f, "fsig_synth_xfs=%d\n", ckXfs);
            fprintf(f, "fsig_synth_lvm2=%d\n", ckLvm2);
            fprintf(f, "fsig_synth_btrfs=%d\n", ckBtrfs);
            fprintf(f, "fsig_synth_unkzero=%d\n", ckUnkZero);
            fprintf(f, "fsig_synth_zero=%d\n", (ckZeroYes && ckZeroNo) ? 1 : 0);
            fprintf(f, "fsig_synth_unaligned=%d\n", ckUnaligned);
            fprintf(f, "fsig_synth_allok=%d\n",
                    (ckExt4 && ckXfs && ckLvm2 && ckBtrfs && ckUnkZero &&
                     ckZeroYes && ckZeroNo && ckUnaligned) ? 1 : 0);
        }
```

- [ ] **Step 2: 编译，确认失败**

Run（cwd = `firpe-cleaner-native`）: `powershell -ExecutionPolicy Bypass -File build.ps1`
Expected: FAIL（TCC 报 `ScanFsSigsInBlocks` / `RegionAllZero` / `FSIG_EXT4` 等未定义）。

- [ ] **Step 3: 在 `src\uefi_clean.c` 实现宏与 4 个 helper**

位置：插入到 `LINUX_GPT_GUID` 定义（约 L212）之后、`guid_canon`（约 L214）之前。代码：

```c
/* ---- V30 原始内容证据：Linux 文件系统/卷签名（只读探测） ---- */
#define FSIG_EXT4   0x01
#define FSIG_XFS    0x02
#define FSIG_BTRFS  0x04
#define FSIG_LVM2   0x08

/* 自检覆盖位：-1=真实探测；0/1=强制聚合值（不读盘）。全局唯一测试接缝。 */
static int g_sysProbeOverride = -1;

/* 只读读原始盘：\\.\PhysicalDrive<disk> 的 [offset, offset+len) 读入 buf。
 * offset 与 len 必须 4096 对齐（非对齐 ReadFile 对物理盘必然失败），
 * 未对齐或打开/定位/读失败一律返回 0。绝不写盘。 */
static int ReadDiskBytes(int disk, unsigned long long offset, unsigned char* buf, int len)
{
    char dev[32];
    HANDLE h;
    LARGE_INTEGER li;
    DWORD got = 0;

    if (!buf || len <= 0) return 0;
    if ((len & 0xFFF) != 0 || (offset & 0xFFFULL) != 0ULL) return 0;

    sprintf(dev, "\\\\.\\PhysicalDrive%d", disk);
    h = CreateFileA(dev, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                    NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    li.QuadPart = (LONGLONG)offset;
    if (!SetFilePointerEx(h, li, NULL, FILE_BEGIN)) { CloseHandle(h); return 0; }
    if (!ReadFile(h, buf, (DWORD)len, &got, NULL)) { CloseHandle(h); return 0; }
    CloseHandle(h);
    return (int)got;
}

/* 在探测缓冲里比对已知 Linux 文件系统/卷签名，返回命中位掩码。不读盘。 */
static int ScanFsSigsInBlocks(const unsigned char* blkA, const unsigned char* blkB, int haveB)
{
    int mask = 0;
    if (!blkA) return 0;
    if (blkA[0x438] == 0x53 && blkA[0x439] == 0xEF)          mask |= FSIG_EXT4;
    if (blkA[0] == 'X' && blkA[1] == 'F' &&
        blkA[2] == 'S' && blkA[3] == 'B')                    mask |= FSIG_XFS;
    if (memcmp(blkA + 0x200, "LABELONE", 8) == 0)            mask |= FSIG_LVM2;
    if (haveB && blkB && memcmp(blkB + 0x40, "_BHRfS_M", 8) == 0) mask |= FSIG_BTRFS;
    return mask;
}

/* 返回区域 [p, p+n) 是否全为 0。 */
static int RegionAllZero(const unsigned char* p, int n)
{
    int i;
    for (i = 0; i < n; i++) if (p[i] != 0) return 0;
    return 1;
}

/* 单 Linux 分区探测三态（只读）。start 须 4096 对齐（GPT 分区 1MiB 对齐，恒满足）。 */
static int ProbeLinuxFsSignature(int disk, unsigned long long start)
{
    static unsigned char blkA[0x1000];   /* [0, 0x1000)     覆盖 ext4/XFS/LVM2 */
    static unsigned char blkB[0x1000];   /* [0x10000,0x11000) 覆盖 btrfs */
    int rdA, rdB, mask;

    if (g_sysProbeOverride != -1) return g_sysProbeOverride;
    if ((start & 0xFFFULL) != 0ULL) return -1;         /* 非常规对齐 → 保守 */

    rdA = (ReadDiskBytes(disk, start, blkA, 0x1000) == 0x1000);
    if (!rdA) return -1;                               /* 读不到 → UNKNOWN（保留） */

    rdB = (ReadDiskBytes(disk, start + 0x10000ULL, blkB, 0x1000) == 0x1000);
    mask = ScanFsSigsInBlocks(blkA, blkB, rdB);
    if (mask != 0) return 1;                           /* 确证有文件系统 */

    if (!rdB) return -1;                               /* 深区块读不到 → 不能确证为空 */
    if (RegionAllZero(blkA, 0x1000) && RegionAllZero(blkB, 0x1000))
        return 0;                                      /* 确证为空 */
    return -1;                                         /* 非零但不可识别 → 保留 */
}
```

- [ ] **Step 4: 在 `-uefitest` 增加真实分区 `FsSig` 诊断段**

在 `RunUefiSelfTest` 里，`Real GPT partitions` 的 GptPart `for` 循环**结束的 `}`** 之后、`fprintf(f, "\n== Real MBR disks ==\n");`（约 L1121）**之前**，插入：

```c
    /* V30 逐 Linux 分区原始内容证据（只读；证明判据结论的来源） */
    fprintf(f, "\n== Linux-partition fs signatures (raw content evidence) ==\n");
    for (i = 0; i < g_exGptCount; i++) {
        unsigned char blkA[0x1000];
        unsigned char blkB[0x1000];
        int is_ms0, is_lnx0, rdA, rdB, mask, empty, probe;
        const char* kind0 = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms0, &is_lnx0);
        if (strcmp(kind0, "linuxfs") != 0 && strcmp(kind0, "linuxlvm") != 0) continue;
        rdA = (ReadDiskBytes(g_exGptParts[i].Disk, g_exGptParts[i].StartOffset,
                             blkA, 0x1000) == 0x1000);
        rdB = (ReadDiskBytes(g_exGptParts[i].Disk,
                             g_exGptParts[i].StartOffset + 0x10000ULL, blkB, 0x1000) == 0x1000);
        mask = ScanFsSigsInBlocks(blkA, blkB, rdB);
        empty = (rdA && rdB && RegionAllZero(blkA, 0x1000) && RegionAllZero(blkB, 0x1000));
        probe = ProbeLinuxFsSignature(g_exGptParts[i].Disk, g_exGptParts[i].StartOffset);
        fprintf(f, "FsSig[%d]: disk=%d start=%llu kind=%s read=%s ext4=%d xfs=%d btrfs=%d lvm2=%d empty=%d probe=%d\n",
                i, g_exGptParts[i].Disk,
                (unsigned long long)g_exGptParts[i].StartOffset, kind0,
                rdA ? "ok" : "fail",
                (mask & FSIG_EXT4) ? 1 : 0, (mask & FSIG_XFS) ? 1 : 0,
                (mask & FSIG_BTRFS) ? 1 : 0, (mask & FSIG_LVM2) ? 1 : 0,
                empty, probe);
    }
```

- [ ] **Step 5: 编译并运行自检，确认通过**

Run（cwd = `firpe-cleaner-native`）:
```
powershell -ExecutionPolicy Bypass -File build.ps1
.\dist\FirpeCleaner64.exe -uefitest
```
然后读 `dist\uefi-test.txt`，确认 `fsig_synth_allok=1` 且出现 `FsSig[...]` 行（`probe=` 为该分区内容证据的聚合结论）。
Expected: 编译 0 错误；`fsig_synth_allok=1`；`FsSig[..]` 行出现（`read=` 视机器权限为 `ok` 或 `fail`，均正常）。旧断言（`classify_synth_allok`、`verdict_synth_allok`）仍为 1（本任务未改判定逻辑）。

- [ ] **Step 6: Commit**

```bash
git add src/uefi_clean.c
git commit -m "feat(uefi): probe raw linux fs signatures for system presence"
```

---

## Task 2: 改判据 —— `UefiClassifyEntries` 麒麟 `SystemExists`（自身证据优先 + 内容证据聚合）

**Files:**
- Modify: `src\uefi_clean.c`（重写 L687-701 的麒麟 `SystemExists` 段落；重连/扩展 classify 合成断言）

**Interfaces:**
- Consumes（来自任务 1）: `ProbeLinuxFsSignature(int, unsigned long long) -> int`、`g_sysProbeOverride`、`gpt_kind_name(...) -> const char*`、`g_exGptParts[]/g_exGptCount`。
- Produces: `UefiClassifyEntries` 新语义 —— 麒麟族：自身证据（`Verdict==2 || FileMissing==1`）优先判 `SystemExists=0`；否则按内容证据聚合（任一 PRESENT→1；否则任一 UNKNOWN→-1；否则全 EMPTY→0；无 linuxfs/linuxlvm 分区→0）；最后 `!=1 且 ProbeLinuxVolumeFlag()==1` 时升为 1。非麒麟族与 `enumOk=0` 行为不变。

- [ ] **Step 1: 先改合成断言，令其在旧逻辑下失败（B/C/A2/A3 期望值依赖新判据）**

在 `RunUefiSelfTest` 的 classify 合成块内，按下列改动：

（a）`A`：旧代码靠 `TypeGuid=LINUX_GPT_GUID` 直接得 `kylin_has_system`；新判据需内容证据。改为强制内容证据命中：

```c
            /* A：Kylin FileExists=1 + 存在"有文件系统的"Linux 分区 → 禁删 kylin_has_system */
            u = kg;
            strcpy(u.VolCheck, "exists");
            g_exGptCount = 1;
            memcpy(g_exGptParts[0].TypeGuid, LINUX_GPT_GUID, 16);
            g_exGptParts[0].Disk = 9999;
            g_exGptParts[0].StartOffset = 0;
            g_sysProbeOverride = 1;                 /* 强制命中内容证据 */
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            g_sysProbeOverride = -1;
            fprintf(f, "classifyA_kylin_hassys: deletable=%d reason=%s\n",
                    cls.Entries[0].Deletable, cls.Entries[0].BlockReason);
            ckA = (cls.Entries[0].Deletable == 0 &&
                   strcmp(cls.Entries[0].BlockReason, "kylin_has_system") == 0);
```

（b）`B`：改为"存在 Linux 分区但内容全空（EMPTY）→ 可删 ok"：

```c
            /* B：Kylin FileExists=1 + Linux 分区内容确证为空（EMPTY）→ 可删 ok */
            g_exGptCount = 1;
            memcpy(g_exGptParts[0].TypeGuid, LINUX_GPT_GUID, 16);
            g_exGptParts[0].Disk = 9999;
            g_exGptParts[0].StartOffset = 0;
            g_sysProbeOverride = 0;                 /* 强制 EMPTY */
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            g_sysProbeOverride = -1;
            fprintf(f, "classifyB_kylin_nosys: deletable=%d reason=%s\n",
                    cls.Entries[0].Deletable, cls.Entries[0].BlockReason);
            ckB = (cls.Entries[0].Deletable == 1 &&
                   strcmp(cls.Entries[0].BlockReason, "ok") == 0);
```

（c）在 `A` 之后、`C` 之前新增两个断言 `A2`（自身证据优先）与 `A3`（不可读保守保留）：

```c
            /* A2：Kylin 分区已不存在(Verdict=2) —— 自身证据须压过"活着的内容证据"(override=1) */
            u = kg;
            u.Verdict = 2;                          /* 引用的分区已不存在 */
            g_exGptCount = 1;
            memcpy(g_exGptParts[0].TypeGuid, LINUX_GPT_GUID, 16);
            g_exGptParts[0].Disk = 9999;
            g_exGptParts[0].StartOffset = 0;
            g_sysProbeOverride = 1;
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            g_sysProbeOverride = -1;
            fprintf(f, "classifyA2_kylin_selfevidence: sys=%d deletable=%d reason=%s\n",
                    cls.Entries[0].SystemExists, cls.Entries[0].Deletable,
                    cls.Entries[0].BlockReason);
            ckA2 = (cls.Entries[0].SystemExists == 0);

            /* A3：Kylin 分区不可读（Disk=9999, 真实探测）→ 保守保留 cannot_confirm */
            u = kg;
            strcpy(u.VolCheck, "exists");
            g_exGptCount = 1;
            memcpy(g_exGptParts[0].TypeGuid, LINUX_GPT_GUID, 16);
            g_exGptParts[0].Disk = 9999;
            g_exGptParts[0].StartOffset = 0;
            g_sysProbeOverride = -1;                /* 真实探测（必然读失败） */
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            fprintf(f, "classifyA3_kylin_unreadable: sys=%d deletable=%d reason=%s\n",
                    cls.Entries[0].SystemExists, cls.Entries[0].Deletable,
                    cls.Entries[0].BlockReason);
            ckA3 = (cls.Entries[0].SystemExists == -1 && cls.Entries[0].Deletable == 0);
```

（d）声明处把 `int ckA, ckB, ckC, ckD, ckE, ckF, ckG;` 改为：

```c
            int ckA, ckB, ckC, ckD, ckE, ckF, ckG, ckA2, ckA3;
```

（e）结尾 allok 汇总改为：

```c
            fprintf(f, "classify_synth_allok=%d\n",
                    (ckA && ckB && ckC && ckD && ckE && ckF && ckG && ckA2 && ckA3) ? 1 : 0);
```

- [ ] **Step 2: 编译，确认断言失败**

Run（cwd = `firpe-cleaner-native`）: `powershell -ExecutionPolicy Bypass -File build.ps1` 后 `.\dist\FirpeCleaner64.exe -uefitest`
Expected: 编译通过（新断言引用的字段已存在），但 `dist\uefi-test.txt` 内 `classify_synth_allok=0`（因判定仍是旧的类型标签逻辑：A 无内容证据仍算有系统、A3 会因类型标签误判有系统、A2 不生效）。

- [ ] **Step 3: 重写 `UefiClassifyEntries` 的麒麟段落**

先更新该函数上方的文档注释（约 L662-663，现文为"分区表 Linux 类型 GUID 为权威信号 + 卷标志附加正信号"）：

```c
 * Windows 族不探测 SystemExists（保持 -1，防 BitLocker 误判）；
 * 仅 Kylin 族探测：启动项自身证据 > Linux 分区原始内容证据（超级块签名）> 类型标签。
 * 返回 0 成功。 */
```

再把 `src\uefi_clean.c` 中现有：

```c
        /* SystemExists：默认 -1，仅 Kylin 族在 enumOk=1 时探测 */
        e->SystemExists = -1;
        if (e->Family == 2 && enumOk) {
            ...
            e->SystemExists = 0;
            for (j = 0; j < g_exGptCount; j++) {
                if (memcmp(g_exGptParts[j].TypeGuid, LINUX_GPT_GUID, 16) == 0) {
                    e->SystemExists = 1;
                    break;
                }
            }
            if (e->SystemExists != 1 && ProbeLinuxVolumeFlag() == 1)
                e->SystemExists = 1;
        }
```

整段（`e->SystemExists = -1;` 起至该 `if` 块结束的 `}`）替换为：

```c
        /* SystemExists：默认 -1，仅 Kylin 族在 enumOk=1 时探测。
         * 优先级：启动项自身证据 > 分区内容证据 > 类型标签（类型标签只用于挑选待探分区）。 */
        e->SystemExists = -1;
        if (e->Family == 2 && enumOk) {
            int j;
            /* §3.4 启动项自身证据：引用的分区已不存在、或引导执行程序确证缺失 → 已无处可引导 */
            if (e->Verdict == 2 || e->FileMissing == 1) {
                e->SystemExists = 0;
            } else {
                /* §3.3 内容证据：逐 linuxfs/linuxlvm 分区读原始超级块签名，三态聚合 */
                int nLinux = 0, anyPresent = 0, anyUnknown = 0;
                for (j = 0; j < g_exGptCount; j++) {
                    int ms0 = 0, lx0 = 0, pr;
                    const char* k = gpt_kind_name(g_exGptParts[j].TypeGuid, &ms0, &lx0);
                    if (strcmp(k, "linuxfs") != 0 && strcmp(k, "linuxlvm") != 0) continue;
                    nLinux++;
                    pr = ProbeLinuxFsSignature(g_exGptParts[j].Disk,
                                               g_exGptParts[j].StartOffset);
                    if (pr == 1) anyPresent = 1;
                    else if (pr == -1) anyUnknown = 1;
                }
                if (nLinux == 0)          e->SystemExists = 0;
                else if (anyPresent)      e->SystemExists = 1;
                else if (anyUnknown)      e->SystemExists = -1;
                else                      e->SystemExists = 0;
            }
            if (e->SystemExists != 1 && ProbeLinuxVolumeFlag() == 1)
                e->SystemExists = 1;
        }
```

- [ ] **Step 4: 编译并运行自检，确认全部通过**

Run（cwd = `firpe-cleaner-native`）:
```
powershell -ExecutionPolicy Bypass -File build.ps1
.\dist\FirpeCleaner64.exe -uefitest
```
读 `dist\uefi-test.txt`，确认 `classify_synth_allok=1`、`verdict_synth_allok=1`、`fsig_synth_allok=1`。
Expected: 三者皆 1；`classifyA_kylin_hassys` deletable=0 reason=kylin_has_system；`classifyB_kylin_nosys` deletable=1 reason=ok；`classifyA2_kylin_selfevidence: sys=0`；`classifyA3_kylin_unreadable: sys=-1 deletable=0`；`classifyC/D/E/F/G` 语义与 V29 一致。

- [ ] **Step 5: Commit**

```bash
git add src/uefi_clean.c
git commit -m "fix(uefi): gate kylin system presence on partition content not type label"
```

---

## Task 3: 版本记录 + 最终验收

**Files:**
- Modify: `dist\README.txt`（顶部标题版本 + 新的 `v30 changes` 段，紧随现有 `v29 changes` 段之后）
- 该文件**不**由 `build.ps1` 生成（`build.ps1` 只产出两个 exe），可安全手工维护。

**Interfaces:** 无代码接口；纯文档 + 构建/自检验收。

- [ ] **Step 1: 更新 `dist\README.txt`**

- 第 1 行 `FirPE Disk Cleaner (Native x86/x64) v29` → `... v30`。
- 在 `v29 changes (...)` 段**之前**（即新版本条目置顶）插入：

```text
v30 changes (reliable Kylin/Linux system detection):
- The "is the Kylin system still present?" verdict no longer trusts the
  GPT partition TYPE label alone. It now reads the RAW partition content
  and looks for real on-disk file system signatures at the partition start:
  ext2/3/4 magic 0xEF53 (offset 0x438), XFS "XFSB" (offset 0x0), btrfs
  "_BHRfS_M" (offset 0x10040) and LVM2 PV "LABELONE" (offset 0x200). All
  reads are read-only and 4096-byte aligned; nothing is ever written.
- A boot entry's own evidence wins: if its referenced partition no longer
  exists, or the boot executable it points to is confirmed missing, the
  entry is treated as having no system even if a Linux partition is present.
- Conservative by design: if a Linux partition cannot be read, or its content
  is non-zero but matches no known signature (e.g. f2fs/LUKS/bcachefs), the
  result is "unknown" and the entry is KEPT, never deleted. Only a partition
  that reads back as all-zero is treated as "no system".
- -uefitest now also prints one "FsSig[...]" line per Linux partition
  (read status, each signature hit, empty flag and the final probe verdict),
  so the target machine's log shows exactly which evidence produced the
  verdict. The deletion gate semantics are unchanged.
```

- [ ] **Step 2: 最终构建 + 只读自检验收**

Run（cwd = `firpe-cleaner-native`）:
```
powershell -ExecutionPolicy Bypass -File build.ps1
.\dist\FirpeCleaner64.exe -uefitest
```
Expected: 两个 exe 生成；`dist\uefi-test.txt` 内 `fsig_synth_allok=1`、`classify_synth_allok=1`、`verdict_synth_allok=1`。

- [ ] **Step 3: Commit**

```bash
git add dist/README.txt
git commit -m "docs: record v30 kylin system-detect change"
```

---

## 交付与闭环（人工，非编码任务）

构建完成后，把 `dist\` 整个目录（两个 exe + `README.txt` + `drivers\`）拷到目标机 U 盘，在 FirPE 内运行 `FirpeCleaner64.exe -uefitest`（或 32 位版），回传 `uefi-test.txt`。用回传日志按 §3 判据核对：

- 若麒麟启动项目标文件/分区确已清除：期望对应 `Classify[...]` 为 `sys=0 deletable=1 reason=ok`，`FsSig[...]` 显示 `empty=1 probe=0` 或 `probe=-1`（读不到时保留）。
- 若 `FsSig[...]` 仍显示 `ext4=1/xfs=1/btrfs=1/lvm2=1`（`probe=1`），说明该 Linux 分区里**确实还有文件系统**，判"有系统"正确，需另查明为何未真正清除。
