/* uefi_clean.c - 清理残留 UEFI 启动项（探测/枚举/判定/删除+降级）
 *
 * 只读路径（RunUefiSelfTest / UefiScanEntries）：探测 UEFI 环境、尝试提权、枚举
 *   BootOrder/Boot####、判定 valid/invalid/unknown，绝不写固件变量。
 * 删除路径（UefiCleanupInvalid）：仅删确认无效项；保护 BootCurrent；维护
 *   BootOrder；逐条回读校验；失败即降级。仅由 CLI/GUI（Task 5）调用。
 * 硬约束：
 *   - 绝不写分区/文件；固件变量仅在 UefiCleanupInvalid 内写；
 *   - 固件/令牌 API 一律经 GetProcAddress 动态解析，不依赖 TCC 的 import 符号；
 *   - 日志字符串纯 ASCII；源码注释中文。
 */

#include <stdio.h>
#include <string.h>
#include "app.h"          /* windows.h + patches.h + BootLog/AppendLog */
#include "uefi_clean.h"

/* Task 4：删除/降级所需错误码兜底（TCC 头可能未定义） */
#ifndef ERROR_GEN_FAILURE
#define ERROR_GEN_FAILURE 31
#endif
#ifndef ERROR_INVALID_DATA
#define ERROR_INVALID_DATA 13
#endif
/* V33：删除失败原始码映射所需（TCC 头可能未定义） */
#ifndef ERROR_WRITE_PROTECT
#define ERROR_WRITE_PROTECT 19
#endif
#ifndef ERROR_NOT_SUPPORTED
#define ERROR_NOT_SUPPORTED 50
#endif
#ifndef ERROR_OUTOFMEMORY
#define ERROR_OUTOFMEMORY 14
#endif
#ifndef ERROR_NOT_ENOUGH_MEMORY
#define ERROR_NOT_ENOUGH_MEMORY 8
#endif
#ifndef ERROR_NOACCESS
#define ERROR_NOACCESS 998
#endif
#ifndef ERROR_DISK_FULL
#define ERROR_DISK_FULL 112
#endif

/* 降级路径统一提示（Task 4 Step 3 指定文案，纯 ASCII） */
#define UEFI_DETAIL_DEGRADED \
    "firmware boot entries cannot be deleted here; reboot and remove them in BIOS/UEFI setup"

/* ---- 固件变量 API（经 GetProcAddress 动态解析，解析不到置 NULL） ---- */
static PFN_GetFirmwareEnvironmentVariableA pGetFwVar = NULL;
static PFN_SetFirmwareEnvironmentVariableA pSetFwVar = NULL;
/* V33：带 Attributes 的删除/写入变体（老系统可能无此导出 → 置 NULL） */
static PFN_SetFirmwareEnvironmentVariableExA pSetFwVarEx = NULL;
static PFN_GetFirmwareType                 pGetFwType = NULL;

/* ---- 令牌特权 API（advapi32；TCC 的 advapi32.def 未导出，故同样动态解析） ---- */
typedef BOOL (WINAPI *PFN_OpenProcessToken)(HANDLE, DWORD, HANDLE*);
typedef BOOL (WINAPI *PFN_LookupPrivilegeValueA)(LPCSTR, LPCSTR, LUID*);
typedef BOOL (WINAPI *PFN_AdjustTokenPrivileges)(HANDLE, BOOL, TOKEN_PRIVILEGES*, DWORD, TOKEN_PRIVILEGES*, DWORD*);

static PFN_OpenProcessToken      pOpenProcessToken = NULL;
static PFN_LookupPrivilegeValueA pLookupPrivilegeValue = NULL;
static PFN_AdjustTokenPrivileges pAdjustTokenPrivileges = NULL;

/* ---- 卷枚举 API（kernel32；同样经 GetProcAddress 动态解析，
 *      解析不到置 NULL → 文件校验一律 skip，宁漏不删） ---- */
typedef HANDLE (WINAPI *PFN_FindFirstVolumeA)(LPSTR, DWORD);
typedef BOOL   (WINAPI *PFN_FindNextVolumeA)(HANDLE, LPSTR, DWORD);
typedef BOOL   (WINAPI *PFN_FindVolumeClose)(HANDLE);

static PFN_FindFirstVolumeA  pFindFirstVolumeA  = NULL;
static PFN_FindNextVolumeA   pFindNextVolumeA   = NULL;
static PFN_FindVolumeClose   pFindVolumeClose   = NULL;

/* GetFirmwareType 原始返回值（写进自检文件用）；-1=未取到 */
static int g_fwTypeRaw = -1;
/* advapi32 模块句柄缓存（LoadLibraryA 一次） */
static HMODULE g_hAdvapi32 = NULL;

/* 从 advapi32.dll 解析导出符号 */
static FARPROC adv_export(const char* name)
{
    if (!g_hAdvapi32) g_hAdvapi32 = LoadLibraryA("advapi32.dll");
    if (!g_hAdvapi32) return NULL;
    return GetProcAddress(g_hAdvapi32, name);
}

/* 解析固件 API + 令牌特权 API 到文件级 static；解析不到置 NULL（上层降级） */
static void ResolveFirmwareApi(void)
{
    HMODULE k32 = GetModuleHandleA("kernel32.dll");

    pGetFwVar = NULL;
    pSetFwVar = NULL;
    pSetFwVarEx = NULL;
    pGetFwType = NULL;
    pOpenProcessToken = NULL;

    if (k32) {
        pGetFwVar  = (PFN_GetFirmwareEnvironmentVariableA)(void*)GetProcAddress(k32, "GetFirmwareEnvironmentVariableA");
        pSetFwVar  = (PFN_SetFirmwareEnvironmentVariableA)(void*)GetProcAddress(k32, "SetFirmwareEnvironmentVariableA");
        /* V33：Ex 变体（带 Attributes），老系统可能没有 → 允许为 NULL */
        pSetFwVarEx = (PFN_SetFirmwareEnvironmentVariableExA)(void*)GetProcAddress(k32, "SetFirmwareEnvironmentVariableExA");
        pGetFwType = (PFN_GetFirmwareType)(void*)GetProcAddress(k32, "GetFirmwareType");
        pOpenProcessToken = (PFN_OpenProcessToken)(void*)GetProcAddress(k32, "OpenProcessToken");
    }
    if (!pOpenProcessToken)
        pOpenProcessToken = (PFN_OpenProcessToken)(void*)adv_export("OpenProcessToken");
    pLookupPrivilegeValue  = (PFN_LookupPrivilegeValueA)(void*)adv_export("LookupPrivilegeValueA");
    pAdjustTokenPrivileges = (PFN_AdjustTokenPrivileges)(void*)adv_export("AdjustTokenPrivileges");

    /* 卷枚举 API（CheckBootFile 只读定位挂载卷用；解析不到 → 校验跳过） */
    pFindFirstVolumeA = (PFN_FindFirstVolumeA)(void*)GetProcAddress(k32, "FindFirstVolumeA");
    pFindNextVolumeA  = (PFN_FindNextVolumeA)(void*)GetProcAddress(k32, "FindNextVolumeA");
    pFindVolumeClose  = (PFN_FindVolumeClose)(void*)GetProcAddress(k32, "FindVolumeClose");
}

/* 探测是否 UEFI 环境：优先 GetFirmwareType(==2 FirmwareTypeUefi)；
 * 不可用则回退读 BootCurrent（成功或错误码非 ERROR_INVALID_FUNCTION 视为 UEFI） */
static int DetectUefi(void)
{
    int ft = 0;
    if (pGetFwType) {
        if (pGetFwType(&ft)) {
            g_fwTypeRaw = ft;
            return (ft == 2) ? 1 : 0;   /* FIRMWARE_TYPE: 0=Unknown 1=Bios 2=Uefi 3=Max */
        }
    }
    if (pGetFwVar) {
        unsigned char buf[8];
        SetLastError(0);
        if (pGetFwVar("BootCurrent", EFI_GLOBAL_VARIABLE_GUID_STR, buf, sizeof(buf)) > 0)
            return 1;
        if (GetLastError() != ERROR_INVALID_FUNCTION)
            return 1;
    }
    return 0;
}

/* 尝试启用 SeSystemEnvironmentPrivilege（访问固件 NVRAM 所需）。
 * 任一 API 缺失/失败返回 0（降级），不致命。 */
static int EnableSystemEnvPrivilege(void)
{
    HANDLE hToken = NULL;
    TOKEN_PRIVILEGES tp;
    LUID luid;

    if (!pOpenProcessToken || !pLookupPrivilegeValue || !pAdjustTokenPrivileges)
        return 0;
    if (!pOpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, &hToken))
        return 0;
    if (!pLookupPrivilegeValue(NULL, "SeSystemEnvironmentPrivilege", &luid)) {
        CloseHandle(hToken);
        return 0;
    }
    tp.PrivilegeCount = 1;
    tp.Privileges[0].Luid = luid;
    tp.Privileges[0].Attributes = SE_PRIVILEGE_ENABLED;
    if (!pAdjustTokenPrivileges(hToken, FALSE, &tp, sizeof(tp), NULL, NULL)) {
        CloseHandle(hToken);
        return 0;
    }
    /* AdjustTokenPrivileges 即使未真正授予也可能返回 TRUE，须查 GetLastError */
    {
        DWORD err = GetLastError();
        CloseHandle(hToken);
        return (err == ERROR_SUCCESS) ? 1 : 0;
    }
}

/* 读取固件变量到 buf。返回读到的字节数(>0) 或负错误码；同时写 *outSize。
 * 说明：该 API 在缓冲区过小时只置 ERROR_INSUFFICIENT_BUFFER、不回传所需大小，
 * 故此处用调用方给定的缓冲单次读取（BootOrder/Boot#### 都远小于缓冲）。 */
static int ReadFirmwareVar(const char* name, unsigned char* buf, int cap, int* outSize)
{
    DWORD got;
    if (outSize) *outSize = 0;
    if (!pGetFwVar) return -(int)ERROR_INVALID_FUNCTION;
    SetLastError(0);
    got = pGetFwVar(name, EFI_GLOBAL_VARIABLE_GUID_STR, buf, (DWORD)cap);
    if (got > 0) {
        if (outSize) *outSize = (int)got;
        return (int)got;
    }
    {
        DWORD e = GetLastError();
        return -(int)(e ? e : ERROR_FILE_NOT_FOUND);
    }
}

/* 小端读 UINT16（调用方须先保证 p+2 <= end） */
static unsigned short rd_u16(const unsigned char* p)
{
    return (unsigned short)(p[0] | (p[1] << 8));
}

/* 小端读 UINT32 */
static unsigned int rd_u32(const unsigned char* p)
{
    return (unsigned int)(p[0] | (p[1] << 8) | (p[2] << 16) | ((unsigned int)p[3] << 24));
}

/* 小端读 UINT64（分两段 32 位拼接） */
static unsigned long long rd_u64(const unsigned char* p)
{
    unsigned long long lo = (unsigned long long)rd_u32(p);
    unsigned long long hi = (unsigned long long)rd_u32(p + 4);
    return lo | (hi << 32);
}

/* =====================================================================
 * Task 3：现存分区枚举 + 启动项有效性判定
 * - EnumerateExistingPartitions：只读遍历 \\.\PhysicalDrive0..N，用
 *   IOCTL_DISK_GET_DRIVE_LAYOUT_EX 收集现存 GPT 分区的 PartitionId(16B)
 *   与 MBR 磁盘签名（DRIVE_LAYOUT_INFORMATION_MBR.Signature，DWORD）。
 *   任一盘打不开/查不到 → enumOk=0（保守：宁漏不删）。
 * - VerdictEntry：把启动项 HD 节点签名与现存集合比对，
 *   判 valid(1)/invalid(2)/unknown(0)。
 * 绝不对物理盘/分区做任何写操作（仅 DeviceIoControl 只读查询）。
 * ===================================================================== */

#define MAX_EX_GPT_PARTITIONS 256
#define MAX_EX_MBR_DISKS      64

/* 现存 GPT 分区逐条记录：GUID + 所属物理盘号 + 起始字节偏移。
 * 盘号/偏移供 CheckBootFile 按 (disk, byteOffset) 定位挂载卷，
 * 对启动项引用的 .efi 引导文件做只读存在性校验（宁漏不删）。 */
typedef struct {
    unsigned char  Guid[16];          /* GPT PartitionId（与 HD 节点签名比对） */
    unsigned char  TypeGuid[16];      /* GPT PartitionType（分类用：是否 Linux 文件系统） */
    int            Disk;              /* 所属物理盘号 */
    unsigned long long StartOffset;   /* 分区起始字节偏移（来自 layout，权威值） */
} ExGptPart;

/* GPT Linux filesystem 类型 GUID（0FC63DAF-8483-4772-8E79-3D69D8477DE4，小端字节序） */
static const unsigned char LINUX_GPT_GUID[16] =
    { 0xAF,0x3D,0xC6,0x0F, 0x83,0x84, 0x72,0x47, 0x8E,0x79, 0x3D,0x69,0xD8,0x47,0x7D,0xE4 };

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

/* 将 16 字节小端 GUID 规范化为大写文本（Data1/2/3 小端反转）。
 * out 至少 37 字节（含 '\0'）。仅用于 -uefitest 诊断输出（纯 ASCII）。 */
static void guid_canon(const unsigned char g[16], char* out)
{
    sprintf(out,
        "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
        g[3],g[2],g[1],g[0], g[5],g[4], g[7],g[6], g[8],g[9],
        g[10],g[11],g[12],g[13],g[14],g[15]);
}

/* GPT 分区类型（PartitionType GUID）归类名，供 -uefitest 诊断输出。
 * 命中置 *is_ms / *is_linux 标志并返回名字；未命中返回 "unknown" 且两标志置 0。
 * 比对用小端字节常量（memcmp 16 字节），LINUX_GPT_GUID 复用为 linuxfs。 */
static const char* gpt_kind_name(const unsigned char t[16], int* is_ms, int* is_linux)
{
    /* ESP   C12A7328-F81F-11D2-BA4B-00A0C93EC93B (ms) */
    static const unsigned char esp[16] =
        { 0x28,0x73,0x2A,0xC1, 0x1F,0xF8, 0xD2,0x11, 0xBA,0x4B, 0x00,0xA0,0xC9,0x3E,0xC9,0x3B };
    /* MSR   E3C9E316-0B5C-4DB8-817D-F92DF00215AE (ms) */
    static const unsigned char msr[16] =
        { 0x16,0xE3,0xC9,0xE3, 0x5C,0x0B, 0xB8,0x4D, 0x81,0x7D, 0xF9,0x2D,0xF0,0x02,0x15,0xAE };
    /* BASIC EBD0A0A2-B9E5-4433-87C0-68B6B72699C7 (ms) */
    static const unsigned char basic[16] =
        { 0xA2,0xA0,0xD0,0xEB, 0xE5,0xB9, 0x33,0x44, 0x87,0xC0, 0x68,0xB6,0xB7,0x26,0x99,0xC7 };
    /* RECOVERY DE94BBA4-06D1-4D40-A16A-BFD50179D6AC (ms) */
    static const unsigned char recovery[16] =
        { 0xA4,0xBB,0x94,0xDE, 0xD1,0x06, 0x40,0x4D, 0xA1,0x6A, 0xBF,0xD5,0x01,0x79,0xD6,0xAC };
    /* LINUXLVM E6D6D379-F507-44C2-A23C-238F2A3DF928 (linux) */
    static const unsigned char linuxlvm[16] =
        { 0x79,0xD3,0xD6,0xE6, 0x07,0xF5, 0xC2,0x44, 0xA2,0x3C, 0x23,0x8F,0x2A,0x3D,0xF9,0x28 };
    /* LINUXSWAP 0657FD6D-A4AB-43C4-84E5-0933C84B4F4F (linux) */
    static const unsigned char linuxswap[16] =
        { 0x6D,0xFD,0x57,0x06, 0xAB,0xA4, 0xC4,0x43, 0x84,0xE5, 0x09,0x33,0xC8,0x4B,0x4F,0x4F };

    *is_ms = 0;
    *is_linux = 0;
    if (memcmp(t, esp, 16) == 0)           { *is_ms = 1;    return "esp"; }
    if (memcmp(t, msr, 16) == 0)           { *is_ms = 1;    return "msr"; }
    if (memcmp(t, basic, 16) == 0)         { *is_ms = 1;    return "basic"; }
    if (memcmp(t, recovery, 16) == 0)      { *is_ms = 1;    return "recovery"; }
    if (memcmp(t, linuxlvm, 16) == 0)      { *is_linux = 1; return "linuxlvm"; }
    if (memcmp(t, linuxswap, 16) == 0)     { *is_linux = 1; return "linuxswap"; }
    if (memcmp(t, LINUX_GPT_GUID, 16) == 0){ *is_linux = 1; return "linuxfs"; }
    return "unknown";
}

/* 递归只读枚举某卷 EFI 目录下所有 .efi 引导文件（扩展名大小写不敏感）。
 * 仅供 -uefitest 诊断：打印 EspEfi[<n>]: path=<卷内相对路径> size=<字节数>。
 * dir 为含结尾 '\\' 的检索目录；relPrefix 为相对卷根前缀（如 "EFI\\"）；
 * depth 防目录环；count 为跨调用累计计数指针（*count++ 逐条递增）。
 * 只读：仅 FindFirstFileA/FindNextFileA，绝不写盘/删文件。 */
static void EspWalkEfi(const char* dir, const char* relPrefix, int depth,
                       int* count, FILE* f)
{
    char pat[MAX_PATH];
    char sub[512];
    char relFull[512];
    WIN32_FIND_DATAA fd;
    HANDLE hFind;
    int need;

    if (!dir || !relPrefix || !count || !f) return;
    if (depth > 16) return;                    /* 目录深度上界，防环/防栈溢出 */

    need = (int)strlen(dir) + 2;               /* dir 已带尾 '\\'，再加 "*" 与 '\0' */
    if (need > (int)sizeof(pat)) return;
    sprintf(pat, "%s*", dir);

    hFind = FindFirstFileA(pat, &fd);
    if (hFind == INVALID_HANDLE_VALUE) return;

    do {
        if (strcmp(fd.cFileName, ".") == 0 || strcmp(fd.cFileName, "..") == 0)
            continue;

        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            int nn = (int)strlen(fd.cFileName);
            if ((int)strlen(dir) + nn + 2 > (int)sizeof(sub)) continue;
            if ((int)strlen(relPrefix) + nn + 2 > (int)sizeof(relFull)) continue;
            sprintf(sub, "%s%s\\", dir, fd.cFileName);
            sprintf(relFull, "%s%s\\", relPrefix, fd.cFileName);
            EspWalkEfi(sub, relFull, depth + 1, count, f);
        } else {
            int nl = (int)strlen(fd.cFileName);
            const char* ext;
            unsigned long long size64;
            if (nl < 4) continue;
            ext = fd.cFileName + nl - 4;        /* 末尾 4 字符独立比对（大小写不敏感） */
            if (ext[0] != '.') continue;
            if (ext[1] != 'e' && ext[1] != 'E') continue;
            if (ext[2] != 'f' && ext[2] != 'F') continue;
            if (ext[3] != 'i' && ext[3] != 'I') continue;
            if ((int)strlen(relPrefix) + nl + 1 > (int)sizeof(relFull)) continue;
            size64 = ((unsigned long long)fd.nFileSizeHigh << 32)
                     | (unsigned long long)fd.nFileSizeLow;
            sprintf(relFull, "%s%s", relPrefix, fd.cFileName);
            fprintf(f, "EspEfi[%d]: path=%s size=%llu\n", (*count)++, relFull, size64);
        }
    } while (FindNextFileA(hFind, &fd));
    FindClose(hFind);
}

static ExGptPart    g_exGptParts[MAX_EX_GPT_PARTITIONS];
static int          g_exGptCount = 0;
static unsigned int g_exMbrSigs[MAX_EX_MBR_DISKS];
static int          g_exMbrCount = 0;

/* 物理盘型号缓存（供 GptPart/FsSig 行追加 model="…"）；索引=盘号。 */
static char g_diskModel[128][40];

/* 最近一次 EnumerateExistingPartitions 中「打开成功且 layout 查询成功」的物理盘数。
 * 因 RunUefiSelfTest 需在真实枚举完成后输出该统计（VisibleDisks），故用文件级 static；
 * 供自检判断驱动/设备是否已挂载（FirPE 从 U 盘启动时 U 盘必为可见盘）。 */
static int layoutOkCount = 0;

/* 遍历物理盘、收集现存分区签名。返回 enumOk（1=完整枚举成功，0=不可靠）。 */
static int EnumerateExistingPartitions(void)
{
    static unsigned char layoutBuf[65536];
    int enumOk = 1;
    int drv;
    int scanned = 0;   /* 实际探测过的高号盘号上界打点 */
    int present = 0;   /* 成功枚举到分区的盘数 */
    char b[160];

    g_exGptCount = 0;
    g_exMbrCount = 0;
    layoutOkCount = 0;

    /* 上界提到 128：盘号不存在时 open 快速失败，代价可忽略；
     * 盘号可能存在断层（如仅 0、2 号盘），绝不能因某号缺失就提前终止。 */
    for (drv = 0; drv < 128; drv++) {
        char dev[32];
        HANDLE h;
        DWORD bytes = 0;
        DWORD err;
        DRIVE_LAYOUT_INFORMATION_EX* layout;

        scanned++;
        sprintf(dev, "\\\\.\\PhysicalDrive%d", drv);
        /* 先以 GENERIC_READ 打开，失败再退 0 access（无读权限场景） */
        h = CreateFileA(dev, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                        NULL, OPEN_EXISTING, 0, NULL);
        if (h == INVALID_HANDLE_VALUE) {
            err = GetLastError();
            h = CreateFileA(dev, 0, FILE_SHARE_READ | FILE_SHARE_WRITE,
                            NULL, OPEN_EXISTING, 0, NULL);
        }
        if (h == INVALID_HANDLE_VALUE) {
            err = GetLastError();
            /* 盘号不存在 → 该号无盘，继续探测下一个盘号（绝不 break） */
            if (err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND)
                continue;
            /* 其余（权限/共享冲突等）→ 该盘可能真实存在但无法枚举，
             * 保守置 enumOk=0（全部项将归 unknown），仍继续探测其余盘号 */
            sprintf(b, "U3 disk %d open failed err=%lu -> enumOk=0",
                    drv, (unsigned long)err);
            AppendLog(b);
            enumOk = 0;
            continue;
        }

        if (!DeviceIoControl(h, IOCTL_DISK_GET_DRIVE_LAYOUT_EX, NULL, 0,
                             layoutBuf, sizeof(layoutBuf), &bytes, NULL)) {
            sprintf(b, "U3 disk %d layout query failed err=%lu -> enumOk=0",
                    drv, (unsigned long)GetLastError());
            AppendLog(b);
            CloseHandle(h);
            enumOk = 0;
            continue;
        }
        layoutOkCount++;   /* 该盘打开成功且 layout 查询成功 → 可见物理盘计数 +1 */
        CloseHandle(h);

        /* 至少能读到 PartitionStyle(@0)+PartitionCount(@4)+磁盘级 union(@8..@47)。
         * 0 分区磁盘 IOCTL 只回传 48 字节表头（无 PartitionEntry），也必须接受；
         * 结构正确布局：PartitionStyle@0、PartitionCount@4、union@8、
         * PartitionEntry[1]@48（见 patches.h）。 */
        if (bytes < 48) {
            sprintf(b, "U3 disk %d layout too small (%lu) -> enumOk=0",
                    drv, (unsigned long)bytes);
            AppendLog(b);
            enumOk = 0;
            continue;
        }
        layout = (DRIVE_LAYOUT_INFORMATION_EX*)layoutBuf;

        if (layout->PartitionStyle == PARTITION_STYLE_GPT) {
            int i;
            int cnt = (int)layout->PartitionCount;
            /* 按回传字节数夹取：可容纳的分区项数上界，防固件/驱动回传的
             * PartitionCount 大于实际回传数据时越界读。 */
            int maxCnt = ((int)bytes - 48) / (int)sizeof(PARTITION_INFORMATION_EX);
            if (cnt > maxCnt) cnt = maxCnt;
            if (cnt < 0) cnt = 0;
            for (i = 0; i < cnt; i++) {
                if (g_exGptCount >= MAX_EX_GPT_PARTITIONS) {
                    /* 容量触顶：现存分区未收全 → 枚举不可靠，置 enumOk=0（宁漏不删） */
                    AppendLog("U3 GPT partition cap exceeded -> enumOk=0");
                    enumOk = 0;
                    break;
                }
                g_exGptParts[g_exGptCount].Disk        = drv;
                g_exGptParts[g_exGptCount].StartOffset =
                    (unsigned long long)layout->PartitionEntry[i].StartingOffset.QuadPart;
                memcpy(g_exGptParts[g_exGptCount].Guid,
                       &layout->PartitionEntry[i].Gpt.PartitionId, 16);
                memcpy(g_exGptParts[g_exGptCount].TypeGuid,
                       &layout->PartitionEntry[i].Gpt.PartitionType, 16);
                g_exGptCount++;
            }
            sprintf(b, "U3 disk %d GPT partitions=%d", drv, cnt);
            present++;
        } else if (layout->PartitionStyle == PARTITION_STYLE_MBR) {
            if (g_exMbrCount >= MAX_EX_MBR_DISKS) {
                /* 容量触顶：现存磁盘签名未收全 → 枚举不可靠，置 enumOk=0（宁漏不删） */
                AppendLog("U3 MBR disk cap exceeded -> enumOk=0");
                enumOk = 0;
            } else {
                g_exMbrSigs[g_exMbrCount++] = layout->Mbr.Signature;
            }
            sprintf(b, "U3 disk %d MBR sig=%08lX parts=%d", drv,
                    (unsigned long)layout->Mbr.Signature, (int)layout->PartitionCount);
            present++;
        } else {
            sprintf(b, "U3 disk %d RAW/other style=%d", drv, (int)layout->PartitionStyle);
            present++;
        }
        BootLog(b);
    }

    /* 零盘可见守卫（宁漏不删）：所有盘扫描完成后，若没有一块盘能打开成功
     * 且成功查询 layout，且现存 GPT/MBR 集合均为空，说明驱动未挂载/设备不可见
     * （FirPE 从 U 盘启动时 U 盘必为可见物理盘，一块盘都枚举不到意味着分区集合
     * 不可靠）→ 置 enumOk=0，全部启动项归 unknown，绝不用残缺集合判 partition missing。 */
    if (layoutOkCount == 0 && g_exGptCount == 0 && g_exMbrCount == 0) {
        AppendLog("U3 zero disks visible -> enumOk=0 (drivers not ready?)");
        enumOk = 0;
    }

    sprintf(b, "U3 enum: scanned=%d present=%d enumOk=%d gpt=%d mbr=%d",
            scanned, present, enumOk, g_exGptCount, g_exMbrCount);
    AppendLog(b);
    return enumOk;
}

/* v31 纯格式化：拼一条物理盘身份诊断行到 out（无副作用，便于自检断言）。
 * model/serial/style 为 NULL 时按空串处理。
 * 返回值语义：直接透传 snprintf 结果（正常为写入字符数，截断时为所需长度）。 */
static int FormatDiskInfoLine(char* out, int cap, int drv,
                              const char* model, const char* serial,
                              unsigned long long sizeBytes, int removable, int bus,
                              const char* style, int parts,
                              unsigned int mbrSig, int linuxParts)
{
    if (!model)  model  = "";
    if (!serial) serial = "";
    if (!style)  style  = "";
    return snprintf(out, (size_t)cap,
        "DiskInfo[%d]: model=\"%s\" serial=\"%s\" size=%lluB(%.1fGiB) "
        "bus=%d removable=%d style=%s parts=%d mbrsig=0x%08X linuxparts=%d\n",
        drv, model, serial, sizeBytes,
        (double)sizeBytes / 1073741824.0,
        bus, removable, style, parts, mbrSig, linuxParts);
}

/* v31 从 STORAGE_DEVICE_DESCRIPTOR 原始缓冲按偏移取字符串：
 * 偏移须非 0、< Size(@4) 且 < 实际回传字节数；按 NUL 收尾并截断到缓冲末尾。
 * 逐字符做白名单清洗——仅保留可打印 ASCII(0x20..0x7E)；遇 <0x20、0x7F、或 '"'
 * 一律替换为 '.'（替换而非丢弃，避免相邻 token 粘连；同时防止控制字节混入日志、
 * 防止 '"' 破坏 model="…" 字段定界）。清洗后再去尾部空白（空格/CR/LF）。
 * src 越界或为空 → 输出空串。不依赖结构体字段名。 */
static void DiskStrAt(const unsigned char* buf, int bufLen, unsigned int off,
                      unsigned int size, char* dst, int dstCap)
{
    int i = 0;
    unsigned int lim;
    const unsigned char* p;

    if (!dst || dstCap <= 0) return;
    dst[0] = '\0';
    if (off == 0 || off >= size || off >= (unsigned int)bufLen) return;
    p = buf + off;
    lim = (unsigned int)bufLen - off;   /* 该偏移起可用字节上界 */
    while (i < dstCap - 1 && (unsigned int)i < lim && p[i] != '\0') {
        unsigned char c = p[i];
        dst[i] = (c >= 0x20 && c <= 0x7E && c != '"') ? (char)c : '.';
        i++;
    }
    dst[i] = '\0';
    while (i > 0 && (dst[i - 1] == ' ' || dst[i - 1] == '\r' || dst[i - 1] == '\n'))
        dst[--i] = '\0';
}

/* v31 安全取盘号对应的型号缓存：索引须落在 [0,128)，越界返回空串，
 * 供 GptPart/FsSig 行复用，避免未来越界访问。 */
static const char* DiskModelAt(int drv)
{
    return (drv >= 0 && drv < 128) ? g_diskModel[drv] : "";
}

/* v31 -uefitest 诊断：只读遍历 \\.\PhysicalDrive0..127，打印每块可见物理盘身份
 * （盘号/型号/序列号/容量/总线/可移动/分区样式/分区数/MBR 签名/该盘 Linux 分区数），
 * 并把 model 缓存进 g_diskModel 供 GptPart/FsSig 行追加。纯 IOCTL 只读，绝不写盘。 */
static void DumpPhysicalDiskIdentities(FILE* f)
{
    BYTE sdBuf[1024];
    int drv;

    memset(g_diskModel, 0, sizeof(g_diskModel));

    for (drv = 0; drv < 128; drv++) {
        char dev[32];
        HANDLE h;
        DWORD bytes = 0;
        DWORD err;
        char vendor[64], product[64], serial[64], model[40];
        char out[256];
        unsigned long long sizeBytes = 0;
        int removable = 0, bus = 0, parts = 0;
        const char* style = "RAW";
        unsigned int mbrSig = 0;
        int linuxParts = 0, i;

        sprintf(dev, "\\\\.\\PhysicalDrive%d", drv);
        /* 先以 GENERIC_READ 打开，失败再退 0 access（与 EnumerateExistingPartitions 一致） */
        h = CreateFileA(dev, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                        NULL, OPEN_EXISTING, 0, NULL);
        if (h == INVALID_HANDLE_VALUE) {
            err = GetLastError();
            h = CreateFileA(dev, 0, FILE_SHARE_READ | FILE_SHARE_WRITE,
                            NULL, OPEN_EXISTING, 0, NULL);
        }
        if (h == INVALID_HANDLE_VALUE) {
            err = GetLastError();
            if (err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND)
                continue;   /* 盘号不存在 → 跳过 */
            fprintf(f, "DiskInfo[%d]: open_failed err=%lu\n",
                    drv, (unsigned long)err);
            continue;
        }

        /* 型号/序列号/可移动/总线：按真实 SDK 原始偏移解析（patches.h 结构体
         * 缺 ProductRevisionOffset，故一律按偏移读取原始缓冲，不用字段名）：
         * Size@4、RemovableMedia@10、VendorIdOffset@12、ProductIdOffset@16、
         * SerialNumberOffset@24、BusType@28。 */
        vendor[0] = '\0'; product[0] = '\0'; serial[0] = '\0';
        {
            STORAGE_PROPERTY_QUERY q;
            memset(&q, 0, sizeof(q));
            q.PropertyId = StorageDeviceProperty;
            q.QueryType  = PropertyStandardQuery;
            memset(sdBuf, 0, sizeof(sdBuf));
            if (DeviceIoControl(h, IOCTL_STORAGE_QUERY_PROPERTY, &q, sizeof(q),
                                sdBuf, sizeof(sdBuf), &bytes, NULL)
                && bytes >= 32) {
                unsigned int size = rd_u32(sdBuf + 4);
                unsigned int vo   = rd_u32(sdBuf + 12);
                unsigned int po   = rd_u32(sdBuf + 16);
                unsigned int so   = rd_u32(sdBuf + 24);
                removable = sdBuf[10] ? 1 : 0;
                bus = (int)rd_u32(sdBuf + 28);
                DiskStrAt(sdBuf, (int)bytes, vo, size, vendor,  sizeof(vendor));
                DiskStrAt(sdBuf, (int)bytes, po, size, product, sizeof(product));
                DiskStrAt(sdBuf, (int)bytes, so, size, serial,  sizeof(serial));
            }
        }
        if (vendor[0] && product[0])
            snprintf(model, sizeof(model), "%s %s", vendor, product);
        else if (vendor[0])
            snprintf(model, sizeof(model), "%s", vendor);
        else if (product[0])
            snprintf(model, sizeof(model), "%s", product);
        else
            model[0] = '\0';

        /* 容量：IOCTL_DISK_GET_DRIVE_GEOMETRY_EX.DiskSize（失败则 size=0） */
        {
            DISK_GEOMETRY_EX dge;
            memset(&dge, 0, sizeof(dge));
            if (DeviceIoControl(h, IOCTL_DISK_GET_DRIVE_GEOMETRY_EX, NULL, 0,
                                &dge, sizeof(dge), &bytes, NULL)
                && bytes >= (DWORD)(sizeof(DISK_GEOMETRY) + sizeof(LARGE_INTEGER)))
                sizeBytes = (unsigned long long)dge.DiskSize.QuadPart;
        }

        /* 样式/分区数/MBR 签名：IOCTL_DISK_GET_DRIVE_LAYOUT_EX */
        {
            static unsigned char layoutBuf[65536];
            memset(layoutBuf, 0, 48);
            if (DeviceIoControl(h, IOCTL_DISK_GET_DRIVE_LAYOUT_EX, NULL, 0,
                                layoutBuf, sizeof(layoutBuf), &bytes, NULL)
                && bytes >= 48) {
                DRIVE_LAYOUT_INFORMATION_EX* layout =
                    (DRIVE_LAYOUT_INFORMATION_EX*)layoutBuf;
                parts = (int)layout->PartitionCount;
                if (layout->PartitionStyle == PARTITION_STYLE_GPT) {
                    style = "GPT";
                } else if (layout->PartitionStyle == PARTITION_STYLE_MBR) {
                    style = "MBR";
                    mbrSig = layout->Mbr.Signature;
                } else {
                    style = "RAW";
                }
            }
        }
        CloseHandle(h);

        /* 该盘内 Linux 分区数（linuxfs/linuxlvm；仅统计真实枚举结果） */
        for (i = 0; i < g_exGptCount; i++) {
            int is_ms, is_lin;
            const char* k;
            if (g_exGptParts[i].Disk != drv) continue;
            k = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms, &is_lin);
            if (strcmp(k, "linuxfs") == 0 || strcmp(k, "linuxlvm") == 0)
                linuxParts++;
        }

        FormatDiskInfoLine(out, (int)sizeof(out), drv,
                           model, serial, sizeBytes, removable, bus,
                           style, parts, mbrSig, linuxParts);
        fputs(out, f);
        snprintf(g_diskModel[drv], sizeof(g_diskModel[drv]), "%s", model);
    }
}

/* 找到 (disk, byteOffset) 对应的已挂载卷的 \\?\Volume{GUID}\ 路径。
 * 返回 1=找到并写入 volPath；0=未找到/API 不可用。只读。 */
static int FindVolumeForPartition(int disk, unsigned long long byteOffset,
                                  char* volPath, int volCap)
{
    char vname[64];                 /* "\\?\Volume{GUID}\" 最长约 50 字节 */
    unsigned char extBuf[1024];
    HANDLE hFind;

    if (!pFindFirstVolumeA || !pFindNextVolumeA) return 0;

    hFind = pFindFirstVolumeA(vname, (DWORD)sizeof(vname));
    if (hFind == INVALID_HANDLE_VALUE) return 0;

    for (;;) {
        HANDLE hVol;
        DWORD bytes = 0;
        DWORD maxExt = 0;
        VOLUME_DISK_EXTENTS* exts;
        DWORD i;

        /* 打开卷：优先标准带尾斜杠路径（WinPE/FirPE 常规可用）；
         * 实测个别系统（Win11 26100）对带尾斜杠卷路径返回 PATH_NOT_FOUND，
         * 此时去掉尾斜杠（\\?\Volume{GUID}）重试一次，仍只读。 */
        hVol = CreateFileA(vname, GENERIC_READ,
                           FILE_SHARE_READ | FILE_SHARE_WRITE,
                           NULL, OPEN_EXISTING, 0, NULL);
        if (hVol == INVALID_HANDLE_VALUE) {
            char vn2[64];
            size_t sl = strlen(vname);
            memcpy(vn2, vname, (size_t)sl + 1);
            if (sl > 0 && vn2[sl - 1] == '\\') vn2[sl - 1] = '\0';
            hVol = CreateFileA(vn2, GENERIC_READ,
                               FILE_SHARE_READ | FILE_SHARE_WRITE,
                               NULL, OPEN_EXISTING, 0, NULL);
        }
        if (hVol != INVALID_HANDLE_VALUE) {
            if (DeviceIoControl(hVol, IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS,
                                NULL, 0, extBuf, (DWORD)sizeof(extBuf), &bytes, NULL)) {
                exts = (VOLUME_DISK_EXTENTS*)extBuf;
                /* 按回传字节夹取条目数上界，防驱动回传异常计数时越界读 */
                if (bytes >= (DWORD)sizeof(VOLUME_DISK_EXTENTS))
                    maxExt = (bytes - (DWORD)sizeof(VOLUME_DISK_EXTENTS))
                             / (DWORD)sizeof(VOLUME_DISK_EXTENT) + 1;
                for (i = 0; i < exts->NumberOfDiskExtents && i < maxExt; i++) {
                    if ((int)exts->Extents[i].DiskNumber == disk &&
                        (unsigned long long)exts->Extents[i].StartingOffset.QuadPart == byteOffset) {
                        int n = (int)strlen(vname);
                        CloseHandle(hVol);
                        if (pFindVolumeClose) pFindVolumeClose(hFind);
                        else CloseHandle(hFind);
                        if (volPath && volCap > 0 && n < volCap) {
                            memcpy(volPath, vname, (size_t)n + 1);
                            return 1;
                        }
                        if (volPath && volCap > 0) volPath[0] = '\0';
                        return 0;
                    }
                }
            }
            CloseHandle(hVol);
        }
        if (!pFindNextVolumeA(hFind, vname, (DWORD)sizeof(vname))) break;
    }
    if (pFindVolumeClose) pFindVolumeClose(hFind);
    else CloseHandle(hFind);
    return 0;
}

/* 在 g_exGptParts 中按 16B GUID 匹配分区，命中则用 FindVolumeForPartition
 * 填 \\?\Volume{GUID}\ 卷路径。返回 1=找到（volPath 有效）/ 0=未找到。只读。 */
int FindPartitionVolByGuid(const unsigned char* guid, char* volPath, int volCap)
{
    int i;

    if (!guid || !volPath || volCap <= 0) return 0;
    for (i = 0; i < g_exGptCount; i++) {
        if (memcmp(guid, g_exGptParts[i].Guid, 16) == 0) {
            if (FindVolumeForPartition(g_exGptParts[i].Disk,
                                       g_exGptParts[i].StartOffset, volPath, volCap))
                return 1;
            return 0;   /* GUID 命中但无对应挂载卷 → 按未找到处理 */
        }
    }
    return 0;
}

/* 遍历真实枚举到的 GPT 分区，对 ESP 分区只读递归列出 EFI\**\*.efi（含大小）。
 * 仅供 -uefitest 诊断输出；不参与任何判定或删除逻辑。
 * 每个 ESP 卷先打印 EspEfiVol: 行给出卷路径，其后 EspEfi[..] 行为卷内相对路径。 */
static void DumpEspEfiFiles(FILE* f)
{
    int i;
    int espFound = 0;
    char b[192];

    if (!f) return;

    for (i = 0; i < g_exGptCount; i++) {
        int is_ms, is_linux;
        const char* k = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms, &is_linux);
        char volPath[MAX_PATH];
        char start[MAX_PATH + 8];
        int cnt = 0;

        if (strcmp(k, "esp") != 0) continue;
        if (!FindPartitionVolByGuid(g_exGptParts[i].Guid, volPath, (int)sizeof(volPath)))
            continue;                            /* ESP 未挂载卷 → 无法枚举，跳过 */
        espFound = 1;
        fprintf(f, "EspEfiVol: %s\n", volPath);
        sprintf(start, "%sEFI\\", volPath);      /* volPath 已带尾 '\\' → ...\EFI\ */
        EspWalkEfi(start, "EFI\\", 0, &cnt, f);
        sprintf(b, "U1 esp efi files: %d (vol=%s)", cnt, volPath);
        AppendLog(b);
    }

    if (!espFound) {
        fprintf(f, "EspEfiVol: none (no ESP partition found)\n");
        AppendLog("U1 esp efi files: 0 (no ESP)");
    }
}

/* 只读递归统计目录子树内的文件总数（目录则深入，深度上限 8，超过不再深入）。
 * dir 为含结尾 '\\' 的绝对目录路径；目录不存在/打开失败返回已累计值。
 * 只读：仅 FindFirstFileA/FindNextFileA/FindClose，绝不写盘/删文件。 */
static int CountTreeFilesRec(const char* dir, int depth)
{
    char pat[MAX_PATH];
    char sub[MAX_PATH];
    WIN32_FIND_DATAA fd;
    HANDLE hFind;
    int total = 0;
    int need;

    if (!dir) return 0;
    need = (int)strlen(dir) + 2;               /* dir 已带尾 '\\'，再加 "*" 与 '\0' */
    if (need > (int)sizeof(pat)) return 0;
    sprintf(pat, "%s*", dir);

    hFind = FindFirstFileA(pat, &fd);
    if (hFind == INVALID_HANDLE_VALUE) return 0;

    do {
        if (strcmp(fd.cFileName, ".") == 0 || strcmp(fd.cFileName, "..") == 0)
            continue;

        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            int nn = (int)strlen(fd.cFileName);
            if (depth >= 8) continue;          /* 深度上限，超过不再深入 */
            if ((int)strlen(dir) + nn + 2 > (int)sizeof(sub)) continue;
            sprintf(sub, "%s%s\\", dir, fd.cFileName);
            total += CountTreeFilesRec(sub, depth + 1);
        } else {
            total++;
        }
    } while (FindNextFileA(hFind, &fd));
    FindClose(hFind);
    return total;
}

/* 只读统计 dir 子树内文件总数（见 CountTreeFilesRec）。 */
static int CountTreeFiles(const char* dir)
{
    return CountTreeFilesRec(dir, 0);
}

/* 只读：遍历 g_exGptParts 中的 ESP 分区，查找含 EFI\kylin 目录者。
 * 需先调用 UefiScanEntries 填充 g_exGptParts（否则返回 0）。
 * vols[i]=\\?\Volume{GUID}\ 卷路径（自带尾反斜杠）；guids[i]=该分区 16B 分区 GUID；
 * counts[i]=EFI\kylin 子树内文件总数。返回匹配 ESP 数（0..max）。纯只读。 */
int EspFindKylinVols(char vols[][MAX_PATH], unsigned char guids[][16],
                     int* counts, int max)
{
    int i, j = 0;

    if (!vols || !guids || !counts || max <= 0) return 0;
    for (i = 0; i < g_exGptCount && j < max; i++) {
        int is_ms, is_linux;
        const char* k = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms, &is_linux);
        char vol[MAX_PATH];
        char kdir[MAX_PATH + 16];
        DWORD attr;

        if (strcmp(k, "esp") != 0) continue;
        if (!FindPartitionVolByGuid(g_exGptParts[i].Guid, vol, (int)sizeof(vol)))
            continue;                          /* ESP 未挂载卷 → 无法枚举，跳过 */
        /* vol 已自带尾 '\\' → 拼接 "EFI\kylin\" 不产生双反斜杠；
         * 计数路径必须以 '\\' 结尾，否则 "%s*" 会匹配到 kylin 目录本身而非其内容。
         * GetFileAttributesA 与 CountTreeFiles 均接受带尾反斜杠的目录路径。 */
        if ((int)strlen(vol) + 12 > (int)sizeof(kdir)) continue;
        sprintf(kdir, "%sEFI\\kylin\\", vol);
        attr = GetFileAttributesA(kdir);
        if (attr == INVALID_FILE_ATTRIBUTES) continue;
        if (!(attr & FILE_ATTRIBUTE_DIRECTORY)) continue;

        memcpy(guids[j], g_exGptParts[i].Guid, 16);
        strncpy(vols[j], vol, MAX_PATH - 1);
        vols[j][MAX_PATH - 1] = '\0';
        counts[j] = CountTreeFiles(kdir);
        j++;
    }
    return j;
}

/* 校验启动项引用的 .efi 引导文件是否仍存在（只读）。
 * 返回 1=存在 / 2=缺失 / 0=无法校验（跳过，宁漏不删）。
 * 写入 e->VolCheck 与 e->FileMissing 供诊断与判定。 */
static int CheckBootFile(UefiBootEntry* e, int disk, unsigned long long byteOffset)
{
    char volPath[64];
    char full[260];
    const char* fp;
    int need;

    if (!e) return 0;
    /* FilePath 解码时非 ASCII 一律替换为 '?'（见 ParseLoadOption），而 FAT32/NTFS
     * 文件名禁止 '?'，故 '?' 恒表示真实文件名无法精确复原 → 跳过文件校验（宁漏不删）。 */
    if (strchr(e->FilePath, '?')) {
        e->FileMissing = 0;                  /* 清残留标记，避免污染诊断输出 */
        strcpy(e->VolCheck, "skip");
        return 0;
    }
    /* FilePath 节点不是 HD 节点的直接后继（如多段媒体路径）时无法确定目标卷，
     * 对错卷做存在性校验会误判 → 跳过（宁漏不删）。 */
    if (!e->FpAfterHd) {
        e->FileMissing = 0;                  /* 清残留标记，避免污染诊断输出 */
        strcpy(e->VolCheck, "skip");
        return 0;
    }
    if (!e->HasFilePathNode || e->FilePath[0] == '\0') {
        e->FileMissing = 0;                  /* 清残留标记，避免污染诊断输出 */
        strcpy(e->VolCheck, "skip");
        return 0;
    }
    if (!FindVolumeForPartition(disk, byteOffset, volPath, (int)sizeof(volPath))) {
        e->FileMissing = 0;                  /* 清残留标记，避免污染诊断输出 */
        strcpy(e->VolCheck, "skip");
        return 0;
    }
    /* volPath 以 '\\' 结尾；剥掉 FilePath 前导 '\\' 或 '/' 后拼接 */
    fp = e->FilePath;
    while (*fp == '\\' || *fp == '/') fp++;
    need = (int)strlen(volPath) + (int)strlen(fp) + 1;
    if (need >= (int)sizeof(full) || volPath[0] == '\0') {
        e->FileMissing = 0;                  /* 路径过长/无卷名：无法校验，宁漏不删 */
        strcpy(e->VolCheck, "skip");      /* 路径过长/无卷名：无法校验，宁漏不删 */
        return 0;
    }
    sprintf(full, "%s%s", volPath, fp);
    if (GetFileAttributesA(full) == INVALID_FILE_ATTRIBUTES) {
        /* 仅「路径不存在」类错误（ERROR_FILE_NOT_FOUND / ERROR_PATH_NOT_FOUND）
         * 才可确证文件缺失；其余（权限拒绝、介质错误等）无法确证文件不存在，
         * 一律跳过校验（宁漏不删）。 */
        DWORD le = GetLastError();
        if (le == ERROR_FILE_NOT_FOUND || le == ERROR_PATH_NOT_FOUND) {
            e->FileMissing = 1;
            strcpy(e->VolCheck, "missing");
            return 2;
        }
        e->FileMissing = 0;                  /* 其他错误不可判缺失，清残留标记 */
        strcpy(e->VolCheck, "skip");
        return 0;
    }
    e->FileMissing = 0;                      /* 文件存在，清残留标记 */
    strcpy(e->VolCheck, "exists");
    return 1;
}

/* 判定单条启动项：0=unknown / 1=valid / 2=invalid。
 * 语义：无 HD 节点 → unknown；enumOk=0 → unknown（宁漏不删）；
 * GPT 项签名存在于现存 GPT PartitionId 集合 → valid，否则 invalid；
 * MBR 项签名低 4 字节等于某现存磁盘签名 → valid，否则 invalid。 */
int VerdictEntry(UefiBootEntry* e, int enumOk)
{
    if (!e) return 0;

    if (!e->HasHdNode) {
        e->Verdict = 0;
        strcpy(e->Reason, "no HD node");
        return 0;
    }
    if (!enumOk) {
        e->Verdict = 0;
        strcpy(e->Reason, "disk enum failed");
        return 0;
    }

    if (e->IsGpt) {
        int i, found = -1;
        for (i = 0; i < g_exGptCount; i++) {
            if (memcmp(e->Signature, g_exGptParts[i].Guid, 16) == 0) { found = i; break; }
        }
        if (found >= 0) {
            /* 分区存在 → 追加引导文件存在性校验（只读）。
             * 校验判缺失(2)才可删；无法校验(0)一律视为仍存在（宁漏不删）。 */
            int rc = CheckBootFile(e, g_exGptParts[found].Disk, g_exGptParts[found].StartOffset);
            if (rc == 2) { e->Verdict = 2; strcpy(e->Reason, "boot file missing"); }
            else         { e->Verdict = 1; strcpy(e->Reason, "partition exists"); }
        } else {
            e->Verdict = 2;
            strcpy(e->Reason, "partition missing");
        }
    } else {
        unsigned int sig4 = (unsigned int)(e->Signature[0] |
                            (e->Signature[1] << 8) |
                            (e->Signature[2] << 16) |
                            ((unsigned int)e->Signature[3] << 24));
        int i, found = 0;
        for (i = 0; i < g_exMbrCount; i++) {
            if (sig4 == g_exMbrSigs[i]) { found = 1; break; }
        }
        if (found) { e->Verdict = 1; strcpy(e->Reason, "partition exists"); }
        else       { e->Verdict = 2; strcpy(e->Reason, "partition missing"); }
    }
    return e->Verdict;
}

/* 卷标志探测：遍历已挂载卷，查 boot\grub 或 etc\kylin-release（只读附加正信号）。
 * 返回 1=命中 Linux 卷标志；0=未命中/API 不可用（按未命中处理，不构成"不确定"）。
 * 分区表类型 GUID 才是权威信号，卷标志只作附加正信号。 */
static int ProbeLinuxVolumeFlagEx(char* volOut, int volCap, char* reasonOut, int reasonCap)
{
    char vname[64];
    char full[320];
    HANDLE hFind;

    (void)volCap;      /* 卷名/原因均为内部定长，按接口保留容量参数 */
    (void)reasonCap;
    if (volOut) volOut[0] = '\0';
    if (reasonOut) reasonOut[0] = '\0';

    if (!pFindFirstVolumeA || !pFindNextVolumeA) {
        if (reasonOut) strcpy(reasonOut, "none");
        return 0;
    }

    hFind = pFindFirstVolumeA(vname, (DWORD)sizeof(vname));
    if (hFind == INVALID_HANDLE_VALUE) {
        if (reasonOut) strcpy(reasonOut, "none");
        return 0;
    }

    for (;;) {
        /* 卷路径自带尾斜杠（\\?\Volume{GUID}\），直接拼接，避免出现双反斜杠 */
        sprintf(full, "%sboot\\grub", vname);
        if (GetFileAttributesA(full) != INVALID_FILE_ATTRIBUTES) {
            if (pFindVolumeClose) pFindVolumeClose(hFind);
            else CloseHandle(hFind);
            if (volOut) strcpy(volOut, vname);
            if (reasonOut) strcpy(reasonOut, "boot\\grub");
            return 1;
        }
        sprintf(full, "%setc\\kylin-release", vname);
        if (GetFileAttributesA(full) != INVALID_FILE_ATTRIBUTES) {
            if (pFindVolumeClose) pFindVolumeClose(hFind);
            else CloseHandle(hFind);
            if (volOut) strcpy(volOut, vname);
            if (reasonOut) strcpy(reasonOut, "etc\\kylin-release");
            return 1;
        }
        if (!pFindNextVolumeA(hFind, vname, (DWORD)sizeof(vname))) break;
    }
    if (pFindVolumeClose) pFindVolumeClose(hFind);
    else CloseHandle(hFind);
    if (reasonOut) strcpy(reasonOut, "none");
    return 0;
}

/* 兼容薄封装：沿用「只问是否命中」调用点的语义（返回值不变）。 */
static int ProbeLinuxVolumeFlag(void)
{
    return ProbeLinuxVolumeFlagEx(NULL, 0, NULL, 0);
}

/* =====================================================================
 * v38：通用「孤儿 ESP 引导目录」清理 —— 只读扫描与纯判定
 * - OrphanDecide：候选判定纯函数（无副作用、不读全局）；
 * - 名字表 + 内容兜底：识别 \EFI\<name> 的归属族（Windows/Linux/Generic）；
 * - SubdirRefState：扫描当前启动项是否引用该目录（R2）；
 * - ProbeLinuxSystemState / ProbeWindowsSystemState：存在性探测（R3，宁漏不删）；
 * - EspFindEfiSubdirs：遍历 ESP、枚举一级子目录、预计算 refState/sysState、调 OrphanDecide。
 * 全程只读，绝不写固件/分区/文件。
 * ===================================================================== */

/* 最近一次 UefiScanEntries 的固件可读/降级态（供 EspFindEfiSubdirs 判定 fwReadable；
 * 因签名不含 result，用文件级 static 传递）。默认保守：不可读/降级。 */
static int g_lastFwReadable = 0;
static int g_lastDegraded   = 1;

/* 大小写不敏感字符串整串相等 */
static int streq_ci(const char* a, const char* b)
{
    while (*a && *b) {
        char ca = *a, cb = *b;
        if (ca >= 'A' && ca <= 'Z') ca = (char)(ca + 32);
        if (cb >= 'A' && cb <= 'Z') cb = (char)(cb + 32);
        if (ca != cb) return 0;
        a++; b++;
    }
    return (*a == '\0' && *b == '\0');
}

/* 大小写不敏感子串查找（命中返回首次出现位置，否则 NULL） */
static const char* stristr_ci(const char* hay, const char* needle)
{
    if (!needle || !*needle) return hay;
    for (; *hay; hay++) {
        const char* h = hay;
        const char* n = needle;
        while (*h && *n) {
            char ch = *h, cn = *n;
            if (ch >= 'A' && ch <= 'Z') ch = (char)(ch + 32);
            if (cn >= 'A' && cn <= 'Z') cn = (char)(cn + 32);
            if (ch != cn) break;
            h++; n++;
        }
        if (*n == '\0') return hay;
    }
    return NULL;
}

/* OrphanDecide：候选判定纯函数（无副作用、不读全局）。
 * 认不出身份 / 固件不可读 / 被引用 / 系统存在或无法确认 → 非候选；
 * Generic 且本机仍有其它有效系统 → 非候选；否则 → 候选（先备份后删除）。 */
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

/* 自检辅助：断言候选判定结论（candidate 与 reason 同时相符） */
static int OrphChk(OrphanVerdict v, int wantCand, const char* wantReason)
{
    return (v.candidate == wantCand && strcmp(v.reason, wantReason) == 0) ? 1 : 0;
}

/* 目录名 → 族（整名、大小写不敏感）：1=Windows 2=Linux 0=Generic(BOOT) -1=未识别。
 * 名字表尽量列全（多列一个最坏只「永不命中→跳过」，无害）；未命中由内容兜底。 */
static int SubdirFamilyByName(const char* name)
{
    static const char* winNames[] = { "Microsoft", NULL };
    static const char* linuxNames[] = {
        "grub", "systemd",
        "redhat", "rhel", "centos", "fedora", "rocky", "almalinux", "alma",
        "oracle", "scientific", "opensuse", "opensuse-leap", "suse", "sles", "mageia",
        "debian", "ubuntu", "mint", "linuxmint", "kali", "pop", "pop_os",
        "elementary", "zorin", "raspbian",
        "arch", "archlinux", "manjaro", "endeavouros", "garuda",
        "gentoo", "nixos", "alpine", "void", "slackware", "solus", "clear",
        "kylin", "neokylin", "openkylin", "uos", "deepin", "dde",
        "openeuler", "euler", "euleros", "fangde", "redflag", "hongqi",
        "isoft", "puhua", "sugon", "yiming", "zt", "zteg",
        NULL
    };
    int i;
    if (!name) return -1;
    if (streq_ci(name, "BOOT")) return 0;
    for (i = 0; winNames[i]; i++)   if (streq_ci(name, winNames[i]))   return 1;
    for (i = 0; linuxNames[i]; i++) if (streq_ci(name, linuxNames[i])) return 2;
    return -1;
}

/* 单个 .efi 文件名 → 族标志（整名、大小写不敏感）：1=Windows 2=Linux 0=其它。 */
static int EfiNameKind(const char* fileName)
{
    if (!fileName) return 0;
    if (streq_ci(fileName, "bootmgfw.efi") || streq_ci(fileName, "bootmgr.efi")) return 1;
    if (streq_ci(fileName, "grubx64.efi")  || streq_ci(fileName, "grubia32.efi") ||
        streq_ci(fileName, "grubaa64.efi") || streq_ci(fileName, "shimx64.efi")  ||
        streq_ci(fileName, "shimaa64.efi")) return 2;
    return 0;
}

/* 递归扫描目录内 .efi 文件名，按签名累积 win/linux 标志（深度上限 4，防环）。 */
static void ScanEfiNamesForFamily(const char* dir, int depth, int* win, int* linux)
{
    char pat[MAX_PATH];
    char sub[MAX_PATH];
    WIN32_FIND_DATAA fd;
    HANDLE hFind;

    if (!dir || depth > 4) return;
    if ((int)strlen(dir) + 2 > (int)sizeof(pat)) return;
    sprintf(pat, "%s*", dir);
    hFind = FindFirstFileA(pat, &fd);
    if (hFind == INVALID_HANDLE_VALUE) return;
    do {
        if (strcmp(fd.cFileName, ".") == 0 || strcmp(fd.cFileName, "..") == 0) continue;
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            int nn = (int)strlen(fd.cFileName);
            if ((int)strlen(dir) + nn + 2 > (int)sizeof(sub)) continue;
            sprintf(sub, "%s%s\\", dir, fd.cFileName);
            ScanEfiNamesForFamily(sub, depth + 1, win, linux);
        } else {
            int nl = (int)strlen(fd.cFileName);
            const char* ext;
            if (nl < 4) continue;
            ext = fd.cFileName + nl - 4;
            if (ext[0] != '.') continue;
            if ((ext[1] != 'e' && ext[1] != 'E') ||
                (ext[2] != 'f' && ext[2] != 'F') ||
                (ext[3] != 'i' && ext[3] != 'I')) continue;
            int k = EfiNameKind(fd.cFileName);
            if (k == 1) *win = 1;
            else if (k == 2) *linux = 1;
        }
    } while (FindNextFileA(hFind, &fd));
    FindClose(hFind);
}

/* 由 win/linux 标志与目录名判族：win→1；否则 linux→2；否则 BOOT→0；否则 -1。 */
static int FamilyFromFlags(int win, int linux, const char* dirName)
{
    if (win)   return 1;
    if (linux) return 2;
    if (dirName && streq_ci(dirName, "BOOT")) return 0;
    return -1;
}

/* 名字表未命中时，按目录内 .efi 文件名兜底判族（全无 .efi 时，仅 BOOT 目录认作 Generic）。 */
static int SubdirFamilyByContent(const char* vol, const char* name)
{
    char dir[MAX_PATH + 16];
    int win = 0, linux = 0;

    if (!vol || !name) return -1;
    if ((int)strlen(vol) + (int)strlen(name) + 7 > (int)sizeof(dir)) return -1;
    sprintf(dir, "%sEFI\\%s\\", vol, name);
    ScanEfiNamesForFamily(dir, 0, &win, &linux);
    return FamilyFromFlags(win, linux, name);
}

/* 先名字表；未命中再内容兜底。 */
static int SubdirFamily(const char* vol, const char* name)
{
    int f = SubdirFamilyByName(name);
    if (f >= 0) return f;
    return SubdirFamilyByContent(vol, name);
}

/* 扫描当前启动项列表：是否有任一 Boot#### 的 FilePath 引用 \EFI\<name>\（大小写不敏感）。
 * HasFilePathNode=0 跳过；FilePath 含 '?'（文件名不可复原）→ 记「可能引用」。
 * 返回 REF_FOUND / REF_UNKNOWN / REF_NONE。 */
static int SubdirRefState(const UefiBootEntry* entries, int n, const char* name)
{
    char needle[128];
    int i, sawUnknown = 0;

    if (!entries || n <= 0 || !name) return REF_NONE;
    if ((int)strlen(name) + 7 > (int)sizeof(needle)) return REF_UNKNOWN;
    sprintf(needle, "\\EFI\\%s\\", name);
    for (i = 0; i < n; i++) {
        const UefiBootEntry* e = &entries[i];
        if (!e->HasFilePathNode) continue;
        if (strchr(e->FilePath, '?')) sawUnknown = 1;
        if (stristr_ci(e->FilePath, needle)) return REF_FOUND;
    }
    return sawUnknown ? REF_UNKNOWN : REF_NONE;
}

/* Linux 族系统存在性探测（只读、多信号、宁漏不删），返回 SYS_*。
 * 聚合：任一 Linux 分区有 fs 签名、或命中 Linux 卷标志 → PRESENT；
 *       否则任一 Linux 分区无法确认 → UNKNOWN；否则（确证为空/无 Linux 分区）→ ABSENT。 */
static int ProbeLinuxSystemState(void)
{
    int j;
    int anyPresent = 0, anyUnknown = 0;

    for (j = 0; j < g_exGptCount; j++) {
        int ms0 = 0, lx0 = 0, pr;
        const char* k = gpt_kind_name(g_exGptParts[j].TypeGuid, &ms0, &lx0);
        if (strcmp(k, "linuxfs") != 0 && strcmp(k, "linuxlvm") != 0) continue;
        pr = ProbeLinuxFsSignature(g_exGptParts[j].Disk, g_exGptParts[j].StartOffset);
        if (pr == 1) anyPresent = 1;
        else if (pr == -1) anyUnknown = 1;
    }
    if (anyPresent) return SYS_PRESENT;
    if (ProbeLinuxVolumeFlag() == 1) return SYS_PRESENT;
    if (anyUnknown) return SYS_UNKNOWN;
    return SYS_ABSENT;
}

/* Windows 族系统存在性探测（只读、保守、独立于 UefiClassifyEntries），返回 SYS_*。
 * 存在证据：任一已挂载卷含 <vol>Windows\System32\；
 * 无法确认：存在任一「不可检查却可能藏 Windows」的对象（访问被拒的卷、卷名过长、
 *           未能挂载成卷的 NTFS/basic 分区）；
 * 否则 → ABSENT。不写固件、不改 UefiClassifyEntries 语义。 */
static int ProbeWindowsSystemState(void)
{
    char vname[64];
    HANDLE hFind;
    int sawInaccessible = 0;
    int i;

    if (pFindFirstVolumeA && pFindNextVolumeA) {
        hFind = pFindFirstVolumeA(vname, (DWORD)sizeof(vname));
        if (hFind != INVALID_HANDLE_VALUE) {
            for (;;) {
                char full[MAX_PATH + 32];
                if ((int)strlen(vname) + 18 > (int)sizeof(full)) {
                    sawInaccessible = 1;      /* 卷名过长 → 无法构造检查路径，保守 */
                } else {
                    DWORD attr;
                    sprintf(full, "%sWindows\\System32\\", vname);
                    attr = GetFileAttributesA(full);
                    if (attr != INVALID_FILE_ATTRIBUTES) {
                        if (pFindVolumeClose) pFindVolumeClose(hFind); else CloseHandle(hFind);
                        return SYS_PRESENT;
                    }
                    if (GetLastError() == ERROR_ACCESS_DENIED)
                        sawInaccessible = 1;
                }
                if (!pFindNextVolumeA(hFind, vname, (DWORD)sizeof(vname))) break;
            }
            if (pFindVolumeClose) pFindVolumeClose(hFind); else CloseHandle(hFind);
        }
    }

    /* 未挂载成卷的 NTFS/basic 分区 → 可能藏 Windows，无法检查 → 保守判 UNKNOWN */
    for (i = 0; i < g_exGptCount; i++) {
        int is_ms = 0, is_linux = 0;
        const char* k = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms, &is_linux);
        char vp[MAX_PATH];
        if (strcmp(k, "basic") != 0) continue;
        if (!FindPartitionVolByGuid(g_exGptParts[i].Guid, vp, (int)sizeof(vp)))
            sawInaccessible = 1;
    }

    return sawInaccessible ? SYS_UNKNOWN : SYS_ABSENT;
}

/* 从已缓存的三态取值（只读）：family==1→winState，2→linuxState，其它→SYS_ABSENT。
 * 纯函数，不做探测，避免逐子目录重复探测。 */
static int SysStateFromCache(int family, int winState, int linuxState)
{
    if (family == 1) return winState;
    if (family == 2) return linuxState;
    return SYS_ABSENT;
}

/* 只读：遍历 g_exGptParts 中 ESP 分区，枚举 <vol>EFI\ 下一级「身份可识别」子目录，
 * 逐个预计算 refState/sysState 并调 OrphanDecide，写入 out（满则截断）。纯只读。 */
int EspFindEfiSubdirs(const UefiBootEntry* entries, int entryCount,
                      EspSubdirInfo* out, int max)
{
    int i, count = 0;
    int winState, linuxState, winPresent, linuxPresent, genericHasOtherValidSys, fwReadable;

    if (!out || max <= 0) return 0;

    /* fwReadable：来自最近一次 UefiScanEntries（Ruling A：签名不变，用文件级 static 传递） */
    fwReadable = (g_lastFwReadable && !g_lastDegraded) ? 1 : 0;

    /* 每族只探测一次，结果缓存供循环内各族复用（避免逐子目录重复探测） */
    winState     = ProbeWindowsSystemState();
    linuxState   = ProbeLinuxSystemState();
    winPresent   = (winState == SYS_PRESENT);
    linuxPresent = (linuxState == SYS_PRESENT);
    genericHasOtherValidSys = (winPresent || linuxPresent);

    for (i = 0; i < g_exGptCount && count < max; i++) {
        int is_ms, is_linux;
        const char* k = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms, &is_linux);
        char vol[MAX_PATH];
        char efiDir[MAX_PATH + 8];
        char pat[MAX_PATH + 16];
        WIN32_FIND_DATAA fd;
        HANDLE hFind;

        if (strcmp(k, "esp") != 0) continue;
        if (!FindPartitionVolByGuid(g_exGptParts[i].Guid, vol, (int)sizeof(vol)))
            continue;                          /* ESP 未挂载卷 → 无法枚举，跳过 */
        if ((int)strlen(vol) + 6 > (int)sizeof(efiDir)) continue;
        sprintf(efiDir, "%sEFI\\", vol);       /* vol 已带尾 '\\' → ...\EFI\ */
        if ((int)strlen(efiDir) + 2 > (int)sizeof(pat)) continue;
        sprintf(pat, "%s*", efiDir);
        hFind = FindFirstFileA(pat, &fd);
        if (hFind == INVALID_HANDLE_VALUE) continue;

        do {
            char name[64];
            int fam, refState, sysState;
            OrphanVerdict v;
            EspSubdirInfo* o;
            char fdir[MAX_PATH + 96];

            if (count >= max) break;
            if (strcmp(fd.cFileName, ".") == 0 || strcmp(fd.cFileName, "..") == 0) continue;
            if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) continue;
            if ((int)strlen(fd.cFileName) >= (int)sizeof(name)) continue;  /* 名字过长 → 跳过 */
            strcpy(name, fd.cFileName);

            fam = SubdirFamily(vol, name);
            if (fam < 0) continue;             /* 认不出身份 → 不枚举、不碰 */

            refState = SubdirRefState(entries, entryCount, name);
            sysState = SysStateFromCache(fam, winState, linuxState);
            v = OrphanDecide(fam, refState, sysState, fwReadable, genericHasOtherValidSys);

            o = &out[count];
            strncpy(o->vol, vol, MAX_PATH - 1); o->vol[MAX_PATH - 1] = '\0';
            memcpy(o->guid, g_exGptParts[i].Guid, 16);
            strncpy(o->name, name, sizeof(o->name) - 1); o->name[sizeof(o->name) - 1] = '\0';
            o->fileCount = 0;
            if ((int)strlen(vol) + (int)strlen(name) + 8 <= (int)sizeof(fdir)) {
                sprintf(fdir, "%sEFI\\%s\\", vol, name);   /* CountTreeFiles 需带尾 '\\' */
                o->fileCount = CountTreeFiles(fdir);
            }
            o->family = fam;
            o->candidate = v.candidate;
            strncpy(o->reason, v.reason, sizeof(o->reason) - 1);
            o->reason[sizeof(o->reason) - 1] = '\0';
            count++;
        } while (FindNextFileA(hFind, &fd));
        FindClose(hFind);
    }
    return count;
}

/* V28 分类：对 out->Entries[0..EntryCount) 逐条填充 Family/FileExists/SystemExists/
 * Deletable/BlockReason（只读，绝不写固件变量/分区/文件）。
 * enumOk=0 → SystemExists 一律 -1、Deletable=0（宁漏不删）。
 * Windows 族不探测 SystemExists（保持 -1，防 BitLocker 误判）；
 * 仅 Kylin 族探测：启动项自身证据 > Linux 分区原始内容证据（超级块签名）> 类型标签。
 * 返回 0 成功。 */
int UefiClassifyEntries(UefiCleanResult* out, int enumOk)
{
    int i;

    if (!out) return -1;
    for (i = 0; i < out->EntryCount; i++) {
        UefiBootEntry* e = &out->Entries[i];

        /* Family：FilePath/Description 关键字判定 */
        if (strstr(e->FilePath, "\\EFI\\Microsoft\\") || strstr(e->Description, "Windows"))
            e->Family = 1;
        else if (strstr(e->FilePath, "\\EFI\\kylin\\") ||
                 strstr(e->Description, "Kylin") || strstr(e->Description, "kylin"))
            e->Family = 2;
        else
            e->Family = 0;

        /* FileExists：VolCheck 直译 */
        if (strcmp(e->VolCheck, "exists") == 0)      e->FileExists = 1;
        else if (strcmp(e->VolCheck, "missing") == 0) e->FileExists = 0;
        else                                          e->FileExists = -1;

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

        /* Deletable / BlockReason（判定表直译） */
        if (e->IsBootCurrent) {
            e->Deletable = 0;
            strcpy(e->BlockReason, "bootcurrent");
        } else if (e->FileExists == 0) {
            e->Deletable = 1;                       /* 无效项：任何族都可删 */
            strcpy(e->BlockReason, "ok");
        } else if (e->FileExists == -1) {
            e->Deletable = 0;
            strcpy(e->BlockReason, "cannot_confirm");
        } else {                                    /* FileExists == 1 */
            if (e->Family == 1) {
                e->Deletable = 0;
                strcpy(e->BlockReason,
                       (e->SystemExists == 1) ? "windows_has_system" : "cannot_confirm");
            } else if (e->Family == 2) {
                if (e->SystemExists == -1) {
                    e->Deletable = 0;
                    strcpy(e->BlockReason, "cannot_confirm");
                } else if (e->SystemExists == 1) {
                    e->Deletable = 0;
                    strcpy(e->BlockReason, "kylin_has_system");
                } else {
                    e->Deletable = 1;
                    strcpy(e->BlockReason, "ok");
                }
            } else {
                e->Deletable = 0;
                strcpy(e->BlockReason, "unknown_system");
            }
        }
    }
    return 0;
}

/* -------- 合成样例：手工构造的 EFI_LOAD_OPTION 字节流（解析器自检用） --------
 * 布局：UINT32 Attributes + UINT16 FilePathListLength + CHAR16 Description[]（NUL 结尾）
 *       + EFI_DEVICE_PATH_PROTOCOL[]（长度=FilePathListLength）+ OptionalData[]。
 * HD 媒体节点(body 38B + 4B 头 = 42B)：PartitionNumber(4) + PartitionStart(8)
 *   + PartitionSize(8) + PartitionSignature(16) + MBRType(1) + SignatureType(1)。
 * 终止节点(0x7F/0xFF/len=4)。FilePathListLength = 42 + 4 = 46(0x2E)。
 * 样例 A：GPT，"Windows Boot Manager"，SignatureType=0x02 → IsGpt=1，
 *   分区签名 {C12A7328-F81F-11D2-BA4B-00A0C93EC93B}（EFI 系统分区 EFI 字节序）。
 * 样例 B：MBR，"Hard Drive"，SignatureType=0x01 → IsGpt=0，签名低 4B=EF BE AD DE（磁盘签名）。 */
static const unsigned char g_synthA[] = {
    0x01, 0x00, 0x00, 0x00,                       /* Attributes = LOAD_OPTION_ACTIVE(1) */
    0x2E, 0x00,                                   /* FilePathListLength = 46 */
    'W',0x00,'i',0x00,'n',0x00,'d',0x00,'o',0x00,'w',0x00,'s',0x00,' ',0x00, /* "Windows " */
    'B',0x00,'o',0x00,'o',0x00,'t',0x00,' ',0x00,'M',0x00,'a',0x00,'n',0x00, /* "Boot Man" */
    'a',0x00,'g',0x00,'e',0x00,'r',0x00,          /* "ager" */
    0x00, 0x00,                                   /* Description NUL 终止 */
    0x04, 0x01, 0x2A, 0x00,                       /* HD 节点：Type=0x04(Media) SubType=0x01(HardDrive) Length=42 */
    0x01, 0x00, 0x00, 0x00,                       /* PartitionNumber = 1 */
    0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, /* PartitionStart = 0x800 */
    0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, /* PartitionSize = 0x100000 */
    0x28, 0x73, 0x2A, 0xC1, 0x1F, 0xF8, 0xD2, 0x11, /* PartitionSignature (16B GUID) */
    0xBA, 0x4B, 0x00, 0xA0, 0xC9, 0x3E, 0xC9, 0x3B,
    0x02, 0x02,                                   /* MBRType=0x02(GPT), SignatureType=0x02(GPT) */
    0x7F, 0xFF, 0x04, 0x00                        /* 设备路径终止节点 */
};

static const unsigned char g_synthB[] = {
    0x00, 0x00, 0x00, 0x00,                       /* Attributes = 0 */
    0x2E, 0x00,                                   /* FilePathListLength = 46 */
    'H',0x00,'a',0x00,'r',0x00,'d',0x00,' ',0x00,'D',0x00,'r',0x00,'i',0x00,'v',0x00,'e',0x00, /* "Hard Drive" */
    0x00, 0x00,                                   /* Description NUL 终止 */
    0x04, 0x01, 0x2A, 0x00,                       /* HD 节点：Type=0x04(Media) SubType=0x01(HardDrive) Length=42 */
    0x03, 0x00, 0x00, 0x00,                       /* PartitionNumber = 3 */
    0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, /* PartitionStart = 0x800 */
    0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, /* PartitionSize = 0x100000 */
    0xEF, 0xBE, 0xAD, 0xDE, 0x00, 0x00, 0x00, 0x00, /* PartitionSignature 低4B=磁盘签名，其余填充 */
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x01, 0x01,                                   /* MBRType=0x01(MBR), SignatureType=0x01(MBR) */
    0x7F, 0xFF, 0x04, 0x00                        /* 设备路径终止节点 */
};

/* 样例 G：GPT 分区 + FilePath 节点（"Kylin Linux Advanced Server" → \EFI\kylin\shimx64.efi）。
 * 用于断言：分区存在但文件校验无法运行（注入 Disk=9999，无对应卷）→ 仍判 valid（宁漏不删）。
 * 布局：Attributes(4) + FilePathListLength(2) + Description(56) + HD 节点(42)
 *       + FilePath 节点(50) + 终止节点(4)；FilePathListLength = 42+50+4 = 96(0x60)。 */
static const unsigned char g_synthG[] = {
    0x01, 0x00, 0x00, 0x00,                       /* Attributes = LOAD_OPTION_ACTIVE(1) */
    0x60, 0x00,                                   /* FilePathListLength = 96 */
    'K',0x00,'y',0x00,'l',0x00,'i',0x00,'n',0x00,' ',0x00, /* "Kylin " */
    'L',0x00,'i',0x00,'n',0x00,'u',0x00,'x',0x00,' ',0x00, /* "Linux " */
    'A',0x00,'d',0x00,'v',0x00,'a',0x00,'n',0x00,'c',0x00,'e',0x00,'d',0x00,' ',0x00, /* "Advanced " */
    'S',0x00,'e',0x00,'r',0x00,'v',0x00,'e',0x00,'r',0x00, /* "Server" */
    0x00, 0x00,                                   /* Description NUL 终止 */
    0x04, 0x01, 0x2A, 0x00,                       /* HD 节点：Type=0x04(Media) SubType=0x01(HardDrive) Length=42 */
    0x01, 0x00, 0x00, 0x00,                       /* PartitionNumber = 1 */
    0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, /* PartitionStart = 0x800 */
    0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, /* PartitionSize = 0x100000 */
    0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, /* PartitionSignature (16B GUID) */
    0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
    0x02, 0x02,                                   /* MBRType=0x02(GPT), SignatureType=0x02(GPT) */
    0x04, 0x04, 0x32, 0x00,                       /* FilePath 节点：Type=0x04(Media) SubType=0x04(FilePath) Length=50 */
    '\\',0x00,'E',0x00,'F',0x00,'I',0x00,'\\',0x00, /* "\EFI\" */
    'k',0x00,'y',0x00,'l',0x00,'i',0x00,'n',0x00,'\\',0x00, /* "kylin\" */
    's',0x00,'h',0x00,'i',0x00,'m',0x00,'x',0x00,'6',0x00,'4',0x00,'.',0x00,'e',0x00,'f',0x00,'i',0x00, /* "shimx64.efi" */
    0x00, 0x00,                                   /* FilePath 串 NUL 终止 */
    0x7F, 0xFF, 0x04, 0x00                        /* 设备路径终止节点 */
};

/* 解析单条 EFI_LOAD_OPTION 字节流。
 * 字段宽度按字节偏移手工解析（不依赖结构体 padding）；所有读取先校验边界，
 * 任一越界/长度异常立即安全返回，绝不越界读。 */
int ParseLoadOption(const unsigned char* data, int len, UefiBootEntry* out)
{
    unsigned short fpLen;
    int descEnd;
    int fpStart, fpEnd, p;
    int lastWasHd;   /* 设备路径遍历中上一节点是否为 HD 节点 */

    if (!data || !out || len < 6) return -1;

    /* 诊断：记录原始字节数与前缀，供 -uefitest 输出真实固件布局 */
    out->RawLen = len;
    {
        int k, n = (len < (int)sizeof(out->Dump)) ? len : (int)sizeof(out->Dump);
        for (k = 0; k < n; k++) out->Dump[k] = data[k];
    }

    /* UINT32 Attributes @0 */
    out->Attributes = rd_u32(data);
    /* UINT16 FilePathListLength @4 */
    fpLen = rd_u16(data + 4);
    out->FpLen = fpLen;   /* 诊断：EFI_LOAD_OPTION.FilePathListLength */

    /* CHAR16 Description[] @6，NUL 结尾，UTF-16LE，逐 2 字节转 ASCII（>0x7F 用 '?'） */
    descEnd = len;                 /* 缺 NUL 时兜底：描述读到缓冲区末尾 */
    {
        int i = 6;
        int j = 0;
        while (i + 1 < len) {
            unsigned short w = rd_u16(data + i);
            if (w == 0) { descEnd = i + 2; break; }
            if (j < (int)sizeof(out->Description) - 1)
                out->Description[j++] = (w <= 0x7F) ? (char)w : '?';
            i += 2;
        }
        out->Description[j] = '\0';
    }

    /* FilePathList[] 区间 [fpStart, fpEnd)，按实际可用长度截断，绝不越过 len */
    fpStart = descEnd;
    if (fpStart > len) fpStart = len;
    fpEnd = fpStart + (int)fpLen;
    if (fpEnd > len) fpEnd = len;

    /* 遍历设备路径节点：Type(1) + SubType(1) + Length(2, 小端) */
    p = fpStart;
    lastWasHd = 0;   /* 上一节点是否为 HD 节点（仅紧邻 HD 的 FilePath 才可做卷校验） */
    while (p + 4 <= fpEnd) {
        unsigned char type = data[p];
        unsigned char sub = data[p + 1];
        unsigned short nodeLen = rd_u16(data + 2 + p);
        if (nodeLen < 4) break;               /* 长度异常：防死循环 */
        if (nodeLen > (unsigned short)(fpEnd - p)) break; /* 节点越界：停止遍历 */
        /* 诊断：记录设备路径节点 trace（最多 12 个） */
        if (out->NodeCount < 12) {
            out->NodeType[out->NodeCount] = type;
            out->NodeSub[out->NodeCount]  = sub;
            out->NodeLen[out->NodeCount]  = nodeLen;
            out->NodeCount++;
        }
        /* HD（Hard Drive）媒体设备路径节点：Type=0x04(Media)、SubType=0x01(HardDrive)、
         * body 38B。注意：Media 节点 Type=0x04（不是 Messaging 的 0x03）；
         * FilePath 节点同为 Type=0x04、SubType=0x04，靠 SubType 区分。 */
        if (type == 0x04 && sub == 0x01 && nodeLen >= 42) {
            int b = p + 4;                    /* body 起始 */
            out->PartitionNumber = rd_u32(data + b);
            out->PartitionStart   = rd_u64(data + b + 4);
            out->PartitionSize    = rd_u64(data + b + 12);
            memcpy(out->Signature, data + b + 20, 16);
            out->IsGpt = (data[b + 37] == 0x02) ? 1 : 0;  /* SignatureType==0x02 → GPT */
            out->HasHdNode = 1;
            lastWasHd = 1;
        } else if (type == 0x04 && sub == 0x04) {
            /* FilePath 媒体节点：body 为 UTF-16LE、NUL 结尾的路径串 → ASCII。
             * 仅作诊断/后续 .efi 存在性校验用，不参与当前判定。
             * 仅 HD 节点直接后继的 FilePath 才可校验，其余（如连续多个 FilePath
             * 节点）一律不校验 → 显式清 0（宁漏不删）。 */
            out->FpAfterHd = lastWasHd ? 1 : 0;
            int q = p + 4;
            int e2 = p + (int)nodeLen;
            int j = 0;
            out->HasFilePathNode = 1;
            while (q + 1 < e2 && j < (int)sizeof(out->FilePath) - 1) {
                unsigned short w = rd_u16(data + q);
                if (w == 0) break;
                out->FilePath[j++] = (w < 0x80) ? (char)w : '?';
                q += 2;
            }
            out->FilePath[j] = '\0';
            lastWasHd = 0;
        } else {
            lastWasHd = 0;   /* 兜底：HD 判定成立但 nodeLen<42 或其它节点 → 后续 FilePath 不可做卷校验 */
        }
        p += (int)nodeLen;                    /* 步进 = 节点长度 */
    }
    return 0;
}

/* 枚举启动项：读 BootOrder（UINT16 数组）逐条读 Boot####；
 * BootOrder 不可读则扫 Boot0000..Boot00FF 探测存在性。
 * 填 BootNumber / Description / IsBootCurrent，并置 HaveBootCurrent
 * （仅当成功标记出当前引导项才为 1）。返回填充条数。 */
static int EnumBootEntries(UefiCleanResult* r)
{
    unsigned char order[1024];
    unsigned char data[2048];
    unsigned short cur = 0xFFFF;
    int haveCur = 0;
    int marked = 0;   /* 是否成功标记出当前引导项对应 Boot#### */
    int n;
    int i;

    r->EntryCount = 0;
    r->HaveBootCurrent = 0;

    /* BootCurrent：用于标记受保护项（只读） */
    n = ReadFirmwareVar("BootCurrent", order, 2, NULL);
    if (n >= 2) {
        cur = (unsigned short)(order[0] | (order[1] << 8));
        haveCur = 1;
    }

    n = ReadFirmwareVar("BootOrder", order, (int)sizeof(order), NULL);
    if (n >= 2) {
        int cnt = n / 2;
        for (i = 0; i < cnt && r->EntryCount < 64; i++) {
            unsigned short num = (unsigned short)(order[i * 2] | (order[i * 2 + 1] << 8));
            char name[16];
            int dn;
            UefiBootEntry* e;
            sprintf(name, "Boot%04X", num);
            dn = ReadFirmwareVar(name, data, (int)sizeof(data), NULL);
            if (dn <= 0) continue;
            e = &r->Entries[r->EntryCount];
            memset(e, 0, sizeof(*e));
            e->BootNumber = num;
            ParseLoadOption(data, dn, e);
            if (haveCur && cur == num) { e->IsBootCurrent = 1; marked = 1; }
            r->EntryCount++;
        }
    } else {
        unsigned int num;
        for (num = 0; num <= 0xFF && r->EntryCount < 64; num++) {
            char name[16];
            int dn;
            UefiBootEntry* e;
            sprintf(name, "Boot%04X", num);
            dn = ReadFirmwareVar(name, data, (int)sizeof(data), NULL);
            if (dn <= 0) continue;
            e = &r->Entries[r->EntryCount];
            memset(e, 0, sizeof(*e));
            e->BootNumber = (unsigned short)num;
            ParseLoadOption(data, dn, e);
            if (haveCur && cur == (unsigned short)num) { e->IsBootCurrent = 1; marked = 1; }
            r->EntryCount++;
        }
    }
    r->HaveBootCurrent = marked;
    return r->EntryCount;
}

int UefiScanEntries(UefiCleanResult* out)
{
    if (!out) return -1;
    memset(out, 0, sizeof(*out));
    /* Ruling A：把本次固件可读/降级态写入文件级 static，供 EspFindEfiSubdirs 判定 fwReadable。
     * 默认保守（不可读/降级），直到本次扫描确认为可读且不降级。 */
    g_lastFwReadable = 0;
    g_lastDegraded   = 1;
    ResolveFirmwareApi();

    out->IsUefi = DetectUefi();
    if (!out->IsUefi) {
        out->Degraded = 1;
        strcpy(out->Detail, "not UEFI firmware; no firmware boot entries to clean");
        AppendLog("U2 not UEFI environment (BIOS/legacy); nothing to clean");
        return 0;
    }

    out->Writable = EnableSystemEnvPrivilege();
    AppendLog(out->Writable
              ? "U2 SeSystemEnvironmentPrivilege enabled"
              : "U2 cannot enable SeSystemEnvironmentPrivilege (read may still work)");

    {
        unsigned char probe[64];
        if (ReadFirmwareVar("BootOrder", probe, (int)sizeof(probe), NULL) > 0)
            out->FirmwareReadable = 1;
    }

    EnumBootEntries(out);
    if (out->EntryCount > 0) out->FirmwareReadable = 1;

    /* Task 3：枚举现存分区 + 逐条判定有效性（valid/invalid/unknown） */
    {
        int enumOk = EnumerateExistingPartitions();
        int i;
        out->InvalidCount = 0;
        for (i = 0; i < out->EntryCount; i++) {
            VerdictEntry(&out->Entries[i], enumOk);
            if (out->Entries[i].Verdict == 2) out->InvalidCount++;
        }
        /* V28：逐条填充分类字段（只读；返回非 0 仅记日志，不改变既有错误处理） */
        if (UefiClassifyEntries(out, enumOk) != 0)
            AppendLog("U2 classify entries error (non-fatal)");
    }

    /* Task 4 Step 4：探测阶段即决定降级态。
     * - 固件变量不可读 → 降级（只能列清单）；
     * - 可读但不可写（提权失败等）→ 降级（本环境删不掉）；
     * - 否则视为可尝试删除（真实可否写由首次删除失败兜底为降级）。
     * 本函数绝不写固件变量。 */
    if (!out->FirmwareReadable) {
        out->Degraded = 1;
        strcpy(out->Detail, "firmware variables not readable; list-only, remove entries in BIOS");
        AppendLog("U2 firmware variables not readable; degraded (list-only)");
    } else if (!out->Writable) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U2 firmware not writable here; degraded (list-only)");
    } else {
        out->Degraded = 0;
        sprintf(out->Detail, "scan ok; %d invalid entr%s found",
                out->InvalidCount, (out->InvalidCount == 1) ? "y" : "ies");
    }

    /* Ruling A：记录最终固件可读/降级态（供 EspFindEfiSubdirs 判定 fwReadable） */
    g_lastFwReadable = out->FirmwareReadable;
    g_lastDegraded   = out->Degraded;
    return 0;
}

int RunUefiSelfTest(const char* outPath)
{
    UefiCleanResult r;
    FILE* f;
    int i;
    int hdOk = 0;   /* 合成样例 HD 节点解析断言（回归防护） */

    BootLog("U0 uefi selftest start (read-only)");
    UefiScanEntries(&r);

    f = fopen(outPath, "w");
    if (!f) {
        BootLog("U1F -uefitest cannot open output file");
        return -1;
    }

    fprintf(f, "FirmwareType=%d\n", g_fwTypeRaw);
    fprintf(f, "Uefi=%d\n", r.IsUefi);
    fprintf(f, "FirmwareReadable=%d\n", r.FirmwareReadable);
    fprintf(f, "Writable=%d\n", r.Writable);
    fprintf(f, "Degraded=%d\n", r.Degraded);
    fprintf(f, "Api Get=%d Set=%d GetType=%d\n",
            pGetFwVar != NULL, pSetFwVar != NULL, pGetFwType != NULL);
    fprintf(f, "Detail=%s\n", r.Detail);

    /* 合成样例自检：手工构造 EFI_LOAD_OPTION 断言解析器（对齐 -parsefake 风格） */
    {
        UefiBootEntry a, b;
        int k;
        memset(&a, 0, sizeof(a));
        memset(&b, 0, sizeof(b));
        ParseLoadOption(g_synthA, (int)sizeof(g_synthA), &a);
        ParseLoadOption(g_synthB, (int)sizeof(g_synthB), &b);
        /* 回归防护：HD 节点（Type=0x04/SubType=0x01）必须被解析到，否则
         * 判定恒为 unknown（历史上此处常量误写为 0x03，导致自检假通过）。 */
        hdOk = (a.HasHdNode == 1 && b.HasHdNode == 1) ? 1 : 0;
        fprintf(f, "synthA: desc=\"%s\" hasHd=%d gpt=%d part=%u fpAfterHd=%d sig=",
                a.Description, a.HasHdNode, a.IsGpt, a.PartitionNumber, a.FpAfterHd);
        for (k = 0; k < 16; k++) fprintf(f, "%02X", a.Signature[k]);
        fprintf(f, "\n");
        fprintf(f, "synthB: hasHd=%d gpt=%d sig4=", b.HasHdNode, b.IsGpt);
        for (k = 0; k < 4; k++) fprintf(f, "%02X", b.Signature[k]);
        fprintf(f, "\n");
    }

    /* 真实分区枚举诊断：此处 g_exGptParts/g_exMbrCount 仍是真实枚举结果
     * （UefiScanEntries 内 EnumerateExistingPartitions 填充），必须在本行之后
     * 才允许合成断言重填 g_exGptParts。VisibleDisks=打开成功且 layout 查询成功的
     * 物理盘数；若该值异常少（尤其 0），说明驱动未挂载/设备不可见，
     * 请先挂载驱动再重跑 -uefitest。 */
    fprintf(f, "VisibleDisks=%d GptParts=%d MbrDisks=%d\n",
            layoutOkCount, g_exGptCount, g_exMbrCount);

    /* v31 物理盘身份清单（只读）：必须在合成断言段（会重置 g_exGptParts）之前，
     * 以保证 g_diskModel 在打印 GptPart/FsSig 行前已填好。 */
    DumpPhysicalDiskIdentities(f);

    /* 真实卷定位验证：拿真实第一个 GPT 分区跑 FindVolumeForPartition，
     * 验证 IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS 修复在真实环境生效
     * （能返回 \\?\Volume{GUID}\ 路径即证明该 IOCTL 不再必然失败）。 */
    if (g_exGptCount > 0) {
        char vp[64];
        if (FindVolumeForPartition(g_exGptParts[0].Disk, g_exGptParts[0].StartOffset,
                                   vp, (int)sizeof(vp)))
            fprintf(f, "volfind_real: ok disk=%d offset=%llu vol=%s\n",
                    g_exGptParts[0].Disk,
                    (unsigned long long)g_exGptParts[0].StartOffset, vp);
        else
            fprintf(f, "volfind_real: failed disk=%d offset=%llu\n",
                    g_exGptParts[0].Disk,
                    (unsigned long long)g_exGptParts[0].StartOffset);
    } else {
        fprintf(f, "volfind_real: no gpt parts on this machine\n");
    }

    /* ---- 真实数据诊断段（纯只读，供定位「麒麟系统是否存在」的权威信号）----
     * 必须在本段之后才允许合成断言重填 g_exGptParts（见下方合成段）；
     * 逐条分类用真实 r.Entries[0..r.EntryCount)。 */
    fprintf(f, "\n== Real GPT partitions (authority for Linux system present) ==\n");
    fprintf(f, "GptParts=%d\n", g_exGptCount);
    for (i = 0; i < g_exGptCount; i++) {
        char gstr[40];
        int is_ms, is_linux;
        const char* kind;
        guid_canon(g_exGptParts[i].TypeGuid, gstr);
        kind = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms, &is_linux);
        fprintf(f, "GptPart[%d]: disk=%d start=%llu type=%s kind=%s ms=%d linux=%d model=\"%s\"\n",
                i, g_exGptParts[i].Disk,
                (unsigned long long)g_exGptParts[i].StartOffset,
                gstr, kind, is_ms, is_linux,
                DiskModelAt(g_exGptParts[i].Disk));
    }

    /* V30 逐 Linux 分区原始内容证据（只读；证明判据结论的来源） */
    fprintf(f, "\n== Linux-partition fs signatures (raw content evidence) ==\n");
    for (i = 0; i < g_exGptCount; i++) {
        unsigned char blkA[0x1000];
        unsigned char blkB[0x1000];
        int is_ms0, is_lnx0, rdA, rdB, mask, empty, probe;
        const char* kind0 = gpt_kind_name(g_exGptParts[i].TypeGuid, &is_ms0, &is_lnx0);
        if (strcmp(kind0, "linuxfs") != 0 && strcmp(kind0, "linuxlvm") != 0) continue;
        memset(blkA, 0, 0x1000); memset(blkB, 0, 0x1000);
        rdA = (ReadDiskBytes(g_exGptParts[i].Disk, g_exGptParts[i].StartOffset,
                             blkA, 0x1000) == 0x1000);
        rdB = (ReadDiskBytes(g_exGptParts[i].Disk,
                             g_exGptParts[i].StartOffset + 0x10000ULL, blkB, 0x1000) == 0x1000);
        mask = ScanFsSigsInBlocks(blkA, blkB, rdB);
        empty = (rdA && rdB && RegionAllZero(blkA, 0x1000) && RegionAllZero(blkB, 0x1000));
        probe = ProbeLinuxFsSignature(g_exGptParts[i].Disk, g_exGptParts[i].StartOffset);
        fprintf(f, "FsSig[%d]: disk=%d start=%llu kind=%s read=%s ext4=%d xfs=%d btrfs=%d lvm2=%d empty=%d probe=%d model=\"%s\"\n",
                i, g_exGptParts[i].Disk,
                (unsigned long long)g_exGptParts[i].StartOffset, kind0,
                rdA ? "ok" : "fail",
                (mask & FSIG_EXT4) ? 1 : 0, (mask & FSIG_XFS) ? 1 : 0,
                (mask & FSIG_BTRFS) ? 1 : 0, (mask & FSIG_LVM2) ? 1 : 0,
                empty, probe, DiskModelAt(g_exGptParts[i].Disk));
    }

    /* ---- ESP 分区内 EFI 引导文件只读枚举（诊断；不参与判定/删除）----
     * 必须在下方合成断言段（会重置 g_exGptParts）之前，此处仍是真实枚举结果。 */
    fprintf(f, "\n== ESP EFI files (read-only) ==\n");
    DumpEspEfiFiles(f);

    /* ---- ESP 内 EFI\kylin 残留文件只读定位（诊断；不参与判定/删除）----
     * 需在下方合成断言段（会重置 g_exGptParts）之前执行，此处仍是真实枚举结果。 */
    fprintf(f, "\n== ESP kylin files (read-only) ==\n");
    {
        char vols[8][MAX_PATH]; unsigned char gids[8][16]; int cnts[8];
        int nk = EspFindKylinVols(vols, gids, cnts, 8), k;
        if (nk == 0) fprintf(f, "EspKylin: none\n");
        for (k = 0; k < nk; k++)
            fprintf(f, "EspKylin[%d]: vol=%s files=%d\n", k, vols[k], cnts[k]);
    }

    /* ---- ESP 上「通用孤儿引导目录」只读枚举（诊断；不参与判定/删除）----
     * 需在下方合成断言段（会重置 g_exGptParts）之前执行，此处仍是真实枚举结果。 */
    fprintf(f, "\n== ESP EFI subdirs (read-only) ==\n");
    {
        UefiCleanResult r2; memset(&r2, 0, sizeof(r2));
        UefiScanEntries(&r2);                /* 局部扫描结果，显式传给枚举（不引用 g_uefiResult） */
        EspSubdirInfo items[64];
        int n = EspFindEfiSubdirs(r2.Entries, r2.EntryCount, items, 64);
        int k;
        for (k = 0; k < n; k++)
            fprintf(f, "EspSubdir[%d]: vol=%s name=%-12s files=%d family=%d candidate=%d reason=%s\n",
                    k, items[k].vol, items[k].name, items[k].fileCount,
                    items[k].family, items[k].candidate, items[k].reason);
    }

    fprintf(f, "\n== Real MBR disks ==\n");
    fprintf(f, "MbrDisks=%d\n", g_exMbrCount);
    for (i = 0; i < g_exMbrCount; i++)
        fprintf(f, "MbrSig[%d]: sig=0x%08X\n", i, g_exMbrSigs[i]);

    {
        char hit[64];
        char reason[32];
        int found;
        memset(hit, 0, sizeof(hit));
        memset(reason, 0, sizeof(reason));
        found = ProbeLinuxVolumeFlagEx(hit, (int)sizeof(hit), reason, (int)sizeof(reason));
        fprintf(f, "\n== Linux system probe (volume-level positive signal) ==\n");
        fprintf(f, "LinuxProbe=%d vol=\"%s\" reason=\"%s\"\n", found, hit, reason);
    }

    fprintf(f, "\n== Per-entry classification ==\n");
    for (i = 0; i < r.EntryCount; i++) {
        UefiBootEntry* e = &r.Entries[i];
        char d60[61];
        char f80[81];
        strncpy(d60, e->Description, 60); d60[60] = '\0';
        strncpy(f80, e->FilePath, 80);    f80[80] = '\0';
        fprintf(f, "Classify[Boot<%04X>]: family=%d file=%d sys=%d deletable=%d reason=%s filepath=\"%s\"\n",
                (unsigned)e->BootNumber, e->Family, e->FileExists, e->SystemExists,
                e->Deletable, e->BlockReason, f80);
        fprintf(f, "ClassifySrc[Boot<%04X>]: desc=\"%s\" filepath=\"%s\"\n",
                (unsigned)e->BootNumber, d60, f80);
    }

    fprintf(f, "\n== Friendly summary (all entries) ==\n");
    fprintf(f, "# boot      family   file     sys       verdict  reason\n");
    for (i = 0; i < r.EntryCount; i++) {
        UefiBootEntry* e = &r.Entries[i];
        const char* fam = (e->Family == 1) ? "windows" :
                          (e->Family == 2) ? "kylin" : "other";
        const char* fe  = (e->FileExists == 1) ? "exists" :
                          (e->FileExists == 0) ? "missing" : "unknown";
        const char* se  = (e->SystemExists == 1) ? "present" :
                          (e->SystemExists == 0) ? "absent" : "unknown";
        const char* vd  = e->Deletable ? "DELETE" : "KEEP";
        fprintf(f, "Boot%04X   %s %s %s %s %s\n",
                (unsigned)e->BootNumber, fam, fe, se, vd, e->BlockReason);
    }

    /* 判定段合成样例：构造合成「现存分区集合」→ 断言 VerdictEntry。
     * 注意：本段在 UefiScanEntries 之后执行，不影响上面已填充的真实 Entries[]。 */
    {
        const unsigned char synthGptId[16] =
            { 0xAA,0xAA,0xAA,0xAA, 0xBB,0xBB, 0xCC,0xCC,
              0xDD,0xEE,0xFF,0x00,0x11,0x22,0x33,0x44 };
        UefiBootEntry t, g;
        int ok1, ok2, ok3, ok4, ok5, ok6, ok7, ok8;

        /* 合成现存集合：1 个 GPT 分区(PartitionId={AA..}, Disk=0 无实际卷可对) +
         * 1 个 MBR 磁盘签名 0xDEADBEEF（TypeGuid 未显式设置 → 置 0 防脏数据） */
        g_exGptCount = 1;
        memcpy(g_exGptParts[0].Guid, synthGptId, 16);
        memset(g_exGptParts[0].TypeGuid, 0, 16);
        g_exGptParts[0].Disk        = 0;
        g_exGptParts[0].StartOffset = 0;
        g_exMbrCount = 1;
        g_exMbrSigs[0] = 0xDEADBEEF;

        /* A：GPT 签名一致 → valid */
        memset(&t, 0, sizeof(t));
        t.HasHdNode = 1; t.IsGpt = 1; memcpy(t.Signature, synthGptId, 16);
        VerdictEntry(&t, 1);
        fprintf(f, "verdictA_gpt_match: verdict=%d reason=%s\n", t.Verdict, t.Reason);
        ok1 = (t.Verdict == 1);

        /* B：GPT 签名不一致 → invalid */
        memset(&t, 0, sizeof(t));
        t.HasHdNode = 1; t.IsGpt = 1; memcpy(t.Signature, synthGptId, 16); t.Signature[0] ^= 0xFF;
        VerdictEntry(&t, 1);
        fprintf(f, "verdictB_gpt_miss: verdict=%d reason=%s\n", t.Verdict, t.Reason);
        ok2 = (t.Verdict == 2);

        /* C：MBR 签名低 4 字节一致（0xDEADBEEF）→ valid */
        memset(&t, 0, sizeof(t));
        t.HasHdNode = 1; t.IsGpt = 0;
        t.Signature[0] = 0xEF; t.Signature[1] = 0xBE; t.Signature[2] = 0xAD; t.Signature[3] = 0xDE;
        VerdictEntry(&t, 1);
        fprintf(f, "verdictC_mbr_match: verdict=%d reason=%s\n", t.Verdict, t.Reason);
        ok3 = (t.Verdict == 1);

        /* D：MBR 签名不一致 → invalid */
        memset(&t, 0, sizeof(t));
        t.HasHdNode = 1; t.IsGpt = 0;
        t.Signature[0] = 0x01; t.Signature[1] = 0x02; t.Signature[2] = 0x03; t.Signature[3] = 0x04;
        VerdictEntry(&t, 1);
        fprintf(f, "verdictD_mbr_miss: verdict=%d reason=%s\n", t.Verdict, t.Reason);
        ok4 = (t.Verdict == 2);

        /* E：无 HD 节点 → unknown */
        memset(&t, 0, sizeof(t));
        t.HasHdNode = 0;
        VerdictEntry(&t, 1);
        fprintf(f, "verdictE_nohd: verdict=%d reason=%s\n", t.Verdict, t.Reason);
        ok5 = (t.Verdict == 0);

        /* F：enumOk=0（盘枚举失败）→ 即便签名一致也 unknown */
        memset(&t, 0, sizeof(t));
        t.HasHdNode = 1; t.IsGpt = 1; memcpy(t.Signature, synthGptId, 16);
        VerdictEntry(&t, 0);
        fprintf(f, "verdictF_enumfail: verdict=%d reason=%s\n", t.Verdict, t.Reason);
        ok6 = (t.Verdict == 0);

        /* G：分区存在但文件校验无法运行（注入 Disk=9999，无该盘号 → 卷查找必失败）
         * → 仍判 valid（宁漏不删，不得因校验不可用而判缺失）。 */
        memset(&g, 0, sizeof(g));
        ParseLoadOption(g_synthG, (int)sizeof(g_synthG), &g);
        if (g_exGptCount < MAX_EX_GPT_PARTITIONS) {
            memcpy(g_exGptParts[g_exGptCount].Guid, g.Signature, 16);
            memset(g_exGptParts[g_exGptCount].TypeGuid, 0, 16);
            g_exGptParts[g_exGptCount].Disk        = 9999;
            g_exGptParts[g_exGptCount].StartOffset = 0;
            g_exGptCount++;
        }
        VerdictEntry(&g, 1);
        fprintf(f, "verdictG_gpt_filecheck_skip: verdict=%d reason=%s filecheck=%s\n",
                g.Verdict, g.Reason, g.VolCheck);
        ok7 = (g.Verdict == 1);

        /* H：FilePath 含非 ASCII（解码成 '?'）→ 文件校验必须跳过（宁漏不删），
         * 不得因 '?' 路径查不到文件而误判缺失。 */
        memset(&t, 0, sizeof(t));
        t.HasHdNode = 1; t.IsGpt = 1; memcpy(t.Signature, synthGptId, 16);
        t.HasFilePathNode = 1; t.FpAfterHd = 1;
        strcpy(t.FilePath, "\\EFI\\??\\shimx64.efi");
        VerdictEntry(&t, 1);
        fprintf(f, "verdictH_nonascii_path_skip: verdict=%d reason=%s filecheck=%s\n",
                t.Verdict, t.Reason, t.VolCheck);
        ok8 = (t.Verdict == 1 && t.FileMissing == 0);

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
            memset(bA, 0, 0x1000); memset(bB, 0, 0x1000);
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

        /* ---- V28 classify 合成断言（追加在 verdict_synth_allok 之前）----
         * 直接构造 UefiBootEntry 输入字段（Description/FilePath/VolCheck/IsBootCurrent），
         * 让 UefiClassifyEntries 判定表自行出 Family/FileExists/SystemExists/Deletable。
         * 卷枚举 API 临时置 NULL（断言段结束恢复）：卷标志探测是独立的全卷遍历，
         * 若本机恰好存在 Linux 卷会污染断言；置 NULL 后 A-G 完全由分区表 TypeGuid
         * 与输入字段决定（只读自检，允许）。 */
        {
            UefiBootEntry kg, u;
            UefiCleanResult cls;
            PFN_FindFirstVolumeA sv1 = pFindFirstVolumeA;
            PFN_FindNextVolumeA   sv2 = pFindNextVolumeA;
            PFN_FindVolumeClose   sv3 = pFindVolumeClose;
            int ckA, ckB, ckC, ckD, ckE, ckF, ckG, ckA2, ckA3;

            pFindFirstVolumeA = NULL;
            pFindNextVolumeA  = NULL;
            pFindVolumeClose  = NULL;

            memset(&kg, 0, sizeof(kg));
            ParseLoadOption(g_synthG, (int)sizeof(g_synthG), &kg);   /* Kylin 样例 */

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

            /* C：Kylin FileExists=1 + enumOk=0 → 禁删 cannot_confirm */
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 0);
            fprintf(f, "classifyC_kylin_enumfail: deletable=%d reason=%s\n",
                    cls.Entries[0].Deletable, cls.Entries[0].BlockReason);
            ckC = (cls.Entries[0].Deletable == 0 &&
                   strcmp(cls.Entries[0].BlockReason, "cannot_confirm") == 0);

            /* D：Windows FileExists=1（分区表无 Linux 类型）→ 禁删 cannot_confirm */
            memset(&u, 0, sizeof(u));
            strcpy(u.Description, "Windows Boot Manager");
            strcpy(u.FilePath, "\\EFI\\Microsoft\\Boot\\bootmgfw.efi");
            strcpy(u.VolCheck, "exists");
            g_exGptCount = 1;
            memset(g_exGptParts[0].TypeGuid, 0, 16);
            g_exGptParts[0].Disk = 9999;
            g_exGptParts[0].StartOffset = 0;
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            fprintf(f, "classifyD_win_exists: deletable=%d reason=%s\n",
                    cls.Entries[0].Deletable, cls.Entries[0].BlockReason);
            ckD = (cls.Entries[0].Deletable == 0 &&
                   strcmp(cls.Entries[0].BlockReason, "cannot_confirm") == 0);

            /* E：Windows FileExists=0（VolCheck=missing）→ 可删 ok（无效项） */
            memset(&u, 0, sizeof(u));
            strcpy(u.Description, "Windows Boot Manager");
            strcpy(u.VolCheck, "missing");
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            fprintf(f, "classifyE_win_missing: deletable=%d reason=%s\n",
                    cls.Entries[0].Deletable, cls.Entries[0].BlockReason);
            ckE = (cls.Entries[0].Deletable == 1 &&
                   strcmp(cls.Entries[0].BlockReason, "ok") == 0);

            /* F：IsBootCurrent=1（任意族）→ 禁删 bootcurrent */
            memset(&u, 0, sizeof(u));
            strcpy(u.Description, "Kylin Linux Advanced Server");
            strcpy(u.VolCheck, "exists");
            u.IsBootCurrent = 1;
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            fprintf(f, "classifyF_bootcurrent: deletable=%d reason=%s\n",
                    cls.Entries[0].Deletable, cls.Entries[0].BlockReason);
            ckF = (cls.Entries[0].Deletable == 0 &&
                   strcmp(cls.Entries[0].BlockReason, "bootcurrent") == 0);

            /* G：Other 族 FileExists=1（无 Windows/kylin 关键字）→ 禁删 unknown_system */
            memset(&u, 0, sizeof(u));
            strcpy(u.Description, "Custom OS");
            strcpy(u.FilePath, "\\EFI\\custom\\boot.efi");
            strcpy(u.VolCheck, "exists");
            memset(&cls, 0, sizeof(cls));
            cls.EntryCount = 1;
            cls.Entries[0] = u;
            UefiClassifyEntries(&cls, 1);
            fprintf(f, "classifyG_other_unknown: deletable=%d reason=%s\n",
                    cls.Entries[0].Deletable, cls.Entries[0].BlockReason);
            ckG = (cls.Entries[0].Deletable == 0 &&
                   strcmp(cls.Entries[0].BlockReason, "unknown_system") == 0);

            pFindFirstVolumeA = sv1;
            pFindNextVolumeA  = sv2;
            pFindVolumeClose  = sv3;

            fprintf(f, "classify_synth_allok=%d\n",
                    (ckA && ckB && ckC && ckD && ckE && ckF && ckG && ckA2 && ckA3) ? 1 : 0);
        }

        /* ---- v31 diskinfo 纯函数合成断言（不读盘；验证物理盘身份行格式化）---- */
        {
            char line[256];
            int ok;
            FormatDiskInfoLine(line, (int)sizeof(line), 1,
                               "SEAGATE ST1200MM0009", "Z4A1",
                               1200243695616ULL, 0, 11, "GPT", 6, 0u, 2);
            ok = (strstr(line, "model=\"SEAGATE ST1200MM0009\"") != NULL &&
                  strstr(line, "style=GPT") != NULL &&
                  strstr(line, "linuxparts=2") != NULL &&
                  strstr(line, "size=1200243695616B") != NULL) ? 1 : 0;
            fprintf(f, "diskinfo_synth_allok=%d\n", ok);
        }

        /* ---- v38 OrphanDecide 纯函数合成断言（不读盘；验证候选判定真值表）---- */
        {
            int pass = 1;
            pass &= OrphChk(OrphanDecide(2, REF_NONE,   SYS_ABSENT,  1, 0), 1, "ok");
            pass &= OrphChk(OrphanDecide(2, REF_NONE,   SYS_PRESENT, 1, 0), 0, "system_present");
            pass &= OrphChk(OrphanDecide(2, REF_NONE,   SYS_UNKNOWN, 1, 0), 0, "cannot_confirm");
            pass &= OrphChk(OrphanDecide(2, REF_FOUND,  SYS_ABSENT,  1, 0), 0, "boot_ref");
            pass &= OrphChk(OrphanDecide(2, REF_UNKNOWN,SYS_ABSENT,  1, 0), 0, "boot_ref_unknown");
            pass &= OrphChk(OrphanDecide(2, REF_NONE,   SYS_ABSENT,  0, 0), 0, "firmware_unreadable");
            pass &= OrphChk(OrphanDecide(1, REF_NONE,   SYS_ABSENT,  1, 0), 1, "ok");
            pass &= OrphChk(OrphanDecide(1, REF_NONE,   SYS_UNKNOWN, 1, 0), 0, "cannot_confirm");
            pass &= OrphChk(OrphanDecide(0, REF_NONE,   SYS_ABSENT,  1, 0), 1, "ok");
            pass &= OrphChk(OrphanDecide(0, REF_NONE,   SYS_ABSENT,  1, 1), 0, "system_present");
            pass &= OrphChk(OrphanDecide(-1,REF_NONE,   SYS_ABSENT,  1, 0), 0, "unknown_identity");

            /* 内容判族：直接调纯函数（不读盘） */
            pass &= (EfiNameKind("bootmgfw.efi") == 1);
            pass &= (EfiNameKind("bootmgr.efi") == 1);
            pass &= (EfiNameKind("BOOTMGFW.EFI") == 1);
            pass &= (EfiNameKind("grubx64.efi") == 2);
            pass &= (EfiNameKind("shimx64.efi") == 2);
            pass &= (EfiNameKind("grubaa64.efi") == 2);
            pass &= (EfiNameKind("BOOTX64.EFI") == 0);
            pass &= (EfiNameKind("readme.txt") == 0);
            pass &= (FamilyFromFlags(1, 0, "ubuntu") == 1);
            pass &= (FamilyFromFlags(0, 1, "ubuntu") == 2);
            pass &= (FamilyFromFlags(1, 0, "custom") == 1);
            pass &= (FamilyFromFlags(0, 0, "BOOT") == 0);
            pass &= (FamilyFromFlags(0, 0, "boot") == 0);
            pass &= (FamilyFromFlags(0, 0, "custom") == -1);

            /* 引用降级：构造局部启动项（不读盘），直接调 SubdirRefState */
            {
                UefiBootEntry A, B, C, D, E;
                memset(&A, 0, sizeof(A)); A.HasFilePathNode = 1; strcpy(A.FilePath, "\\EFI\\foo\\boot.efi");
                memset(&B, 0, sizeof(B)); B.HasFilePathNode = 1; strcpy(B.FilePath, "\\EFI\\?oo\\boot.efi");
                memset(&C, 0, sizeof(C)); C.HasFilePathNode = 0; strcpy(C.FilePath, "\\EFI\\foo\\x.efi");
                memset(&D, 0, sizeof(D)); D.HasFilePathNode = 1; strcpy(D.FilePath, "\\EFI\\bar\\x.efi");
                memset(&E, 0, sizeof(E)); E.HasFilePathNode = 1; strcpy(E.FilePath, "\\EFI\\FOO\\boot.efi");
                pass &= (SubdirRefState(&A, 1, "foo") == REF_FOUND);
                pass &= (SubdirRefState(&B, 1, "foo") == REF_UNKNOWN);
                pass &= (SubdirRefState(&C, 1, "foo") == REF_NONE);
                pass &= (SubdirRefState(&D, 1, "foo") == REF_NONE);
                pass &= (SubdirRefState(&E, 1, "foo") == REF_FOUND);
            }

            fprintf(f, "orphan_synth_allok=%d\n", pass ? 1 : 0);
        }

        fprintf(f, "verdict_synth_allok=%d\n",
                (hdOk && ok1 && ok2 && ok3 && ok4 && ok5 && ok6 && ok7 && ok8) ? 1 : 0);

        /* 还原集合为空，避免残留合成数据 */
        g_exGptCount = 0;
        g_exMbrCount = 0;
    }

    fprintf(f, "EntryCount=%d\n", r.EntryCount);
    fprintf(f, "HaveBootCurrent=%d\n", r.HaveBootCurrent);
    fprintf(f, "InvalidCount=%d\n", r.InvalidCount);
    fprintf(f, "BootOrder=");
    for (i = 0; i < r.EntryCount; i++)
        fprintf(f, " %04X", (unsigned)r.Entries[i].BootNumber);
    fprintf(f, "\n");
    for (i = 0; i < r.EntryCount; i++) {
        UefiBootEntry* e = &r.Entries[i];
        int k;
        fprintf(f, "Boot%04X: desc=\"%s\" hasHd=%d gpt=%d part=%u verdict=%d reason=%s%s\n",
                (unsigned)e->BootNumber,
                e->Description,
                e->HasHdNode,
                e->IsGpt,
                e->PartitionNumber,
                e->Verdict,
                e->Reason[0] ? e->Reason : "-",
                e->IsBootCurrent ? " (BootCurrent)" : "");
        /* 诊断行：原始长度 / FilePathListLength / 节点数 / 是否含 FilePath 节点 / .efi 路径 */
        fprintf(f, "  diag: rawlen=%d fpLen=%u nodes=%d fp=%d filepath=\"%s\" filecheck=%s\n",
                e->RawLen, (unsigned)e->FpLen, e->NodeCount,
                e->HasFilePathNode, e->FilePath, e->VolCheck);
        /* 节点 trace：每个节点 Type/SubType/Length */
        fprintf(f, "  nodes:");
        for (k = 0; k < e->NodeCount; k++)
            fprintf(f, " %02X/%02X/%u", e->NodeType[k], e->NodeSub[k],
                    (unsigned)e->NodeLen[k]);
        fprintf(f, "\n");
        /* 原始字节前缀（≤96B）十六进制，用于核对真实固件布局 */
        fprintf(f, "  hex:");
        for (k = 0; k < e->RawLen && k < (int)sizeof(e->Dump); k++)
            fprintf(f, "%02X", e->Dump[k]);
        fprintf(f, "\n");
    }
    fclose(f);

    AppendLog("U1 uefitest done (read-only); see uefi-test.txt");
    return 0;
}

/* =====================================================================
 * Task 4：删除流程（BootCurrent 保护 + BootOrder 维护 + 回读校验）+ 降级
 * - 只删 Verdict==2(invalid) 且非 IsBootCurrent 的项；
 * - 每条删除：SetFirmwareEnvironmentVariableA(name,guid,NULL,0) 删除，
 *   随后 GetFirmwareEnvironmentVariableA 回读确认不存在（成功判据）；
 * - 删后从 BootOrder（UINT16 数组）移除该编号并回写 + 回读校验长度/内容；
 * - 任一前置失败 / 首次写入被拒（PRIVILEGE_NOT_HELD/ACCESS_DENIED）→
 *   Degraded=1 且不再尝试后续删除；Entries[] 完整保留供上层列清单。
 * - 仅本函数（由 CLI/GUI 调用）会写固件变量；绝不动分区/文件。
 * ===================================================================== */

/* 负错误码 → 可读原因（ASCII） */
static const char* ErrText(int negErr)
{
    int e = -negErr;
    switch (e) {
    case ERROR_PRIVILEGE_NOT_HELD:  return "ERROR_PRIVILEGE_NOT_HELD";
    case ERROR_ACCESS_DENIED:       return "ERROR_ACCESS_DENIED";
    case ERROR_INVALID_FUNCTION:    return "ERROR_INVALID_FUNCTION";
    case ERROR_FILE_NOT_FOUND:      return "ERROR_FILE_NOT_FOUND";
    case ERROR_INVALID_PARAMETER:   return "ERROR_INVALID_PARAMETER";
    case ERROR_ENVVAR_NOT_FOUND:    return "ERROR_ENVVAR_NOT_FOUND";
    case ERROR_INSUFFICIENT_BUFFER: return "ERROR_INSUFFICIENT_BUFFER";
    case ERROR_GEN_FAILURE:         return "ERROR_GEN_FAILURE";
    case ERROR_WRITE_PROTECT:       return "ERROR_WRITE_PROTECT";
    case ERROR_NOT_SUPPORTED:       return "ERROR_NOT_SUPPORTED";
    case ERROR_OUTOFMEMORY:         return "ERROR_OUTOFMEMORY";
    case ERROR_NOT_ENOUGH_MEMORY:   return "ERROR_NOT_ENOUGH_MEMORY";
    case ERROR_NOACCESS:            return "ERROR_NOACCESS";
    case ERROR_DISK_FULL:           return "ERROR_DISK_FULL";
    case ERROR_INVALID_DATA:        return "ERROR_INVALID_DATA";
    default:                        return "write/verify failed";
    }
}

/* 是否「写入被拒」类错误（→ 转降级并停止后续删除） */
static int IsPrivilegeErr(int negErr)
{
    return (negErr == -(int)ERROR_PRIVILEGE_NOT_HELD ||
            negErr == -(int)ERROR_ACCESS_DENIED);
}

/* 判定负错误码是否表示「固件变量本就不存在」：
 * ERROR_FILE_NOT_FOUND(2) / ERROR_INVALID_PARAMETER(87) / ERROR_ENVVAR_NOT_FOUND(203) */
int UefiVarAbsent(int negErr)
{
    int e;
    if (negErr >= 0) return 0;
    e = -negErr;
    return (e == ERROR_FILE_NOT_FOUND ||
            e == ERROR_INVALID_PARAMETER ||
            e == ERROR_ENVVAR_NOT_FOUND);
}

/* 删除单条 Boot#### 并回读校验（V33：记录原始 Win32 错误码 + 兜底策略）。
 * 策略：先读现有变量取 Attributes（UEFI 变量数据前 4 字节），
 *   1) 若可用，用 SetFirmwareEnvironmentVariableExA(name,guid,NULL,0,attrs) 删除；
 *   2) 仍存在则用传统 SetFirmwareEnvironmentVariableA(name,guid,NULL,0) 删除；
 *   每次后均回读确认；绝不静默。
 * 返回 0=成功（已确认不存在）；负值=失败错误码（原因见 ErrText）。 */
static int DeleteBootVar(const char* name)
{
    unsigned char buf[2048];
    unsigned int attrs = 0;
    DWORD err1 = 0, err2 = 0, rerr = 0;
    int rd, got;
    char b[200];

    if (!pSetFwVar || !pGetFwVar) return -(int)ERROR_INVALID_FUNCTION;

    /* 先读一次现有变量取 Attributes（前 4 字节即 EFI 变量属性）。
     * not-found/invalid-parameter/envvar-not-found → 本就不存在，直接成功返回；
     * 其它读取错误 → 按无属性(0)继续尝试删除。 */
    rd = ReadFirmwareVar(name, buf, (int)sizeof(buf), NULL);
    if (rd < 0) {
        if (UefiVarAbsent(rd))
            return 0;                          /* 变量不存在 → 无需删除 */
        /* 读不出来：attrs 保持 0 */
    } else {
        attrs = rd_u32(buf);                   /* UEFI 变量数据前 4 字节 = Attributes */
    }

    /* 策略1：带 Attributes 的 Ex 变体（可用时）；失败记原始码 */
    if (pSetFwVarEx) {
        SetLastError(0);
        if (!pSetFwVarEx(name, EFI_GLOBAL_VARIABLE_GUID_STR, NULL, 0, (DWORD)attrs))
            err1 = GetLastError();
    }

    /* 回读确认（绝不静默） */
    got = ReadFirmwareVar(name, buf, (int)sizeof(buf), NULL);
    if (got < 0) {
        rerr = (DWORD)(-got);
        if (UefiVarAbsent(got)) {
            sprintf(b, "U5 del %s ok via %s (attrs=%lu err1=%lu)",
                    name, pSetFwVarEx ? "SetExA" : "SetA",
                    (unsigned long)attrs, (unsigned long)err1);
            AppendLog(b);
            return 0;
        }
    }

    /* 策略2：传统 SetA(NULL,0)；失败记原始码 */
    SetLastError(0);
    if (!pSetFwVar(name, EFI_GLOBAL_VARIABLE_GUID_STR, NULL, 0))
        err2 = GetLastError();

    got = ReadFirmwareVar(name, buf, (int)sizeof(buf), NULL);
    if (got < 0) {
        rerr = (DWORD)(-got);
        if (UefiVarAbsent(got)) {
            sprintf(b, "U5 del %s ok via plain SetA (err1=%lu err2=%lu)",
                    name, (unsigned long)err1, (unsigned long)err2);
            AppendLog(b);
            return 0;
        }
    }

    /* 仍存在 / 无法确认：记明细原始码，绝不静默 */
    sprintf(b, "U5 del %s failed: still present err1=%lu err2=%lu rd=%lu got=%d",
            name, (unsigned long)err1, (unsigned long)err2,
            (unsigned long)rerr, got);
    AppendLog(b);

    /* 返回值：优先暴露权限类错误（保证上层 IsPrivilegeErr 仍能识别降级）；
     * 否则返回最后尝试策略的错误码；都无则 ERROR_GEN_FAILURE。 */
    if (err1 == ERROR_PRIVILEGE_NOT_HELD || err1 == ERROR_ACCESS_DENIED)
        return -(int)err1;
    if (err2 == ERROR_PRIVILEGE_NOT_HELD || err2 == ERROR_ACCESS_DENIED)
        return -(int)err2;
    if (err2) return -(int)err2;
    if (err1) return -(int)err1;
    return -(int)ERROR_GEN_FAILURE;
}

/* 从 BootOrder（UINT16 数组）移除编号 num，回写并回读校验长度/内容。
 * 未找到该编号 → 无需改动（返回 0）。返回 0=成功；负值=失败错误码。 */
static int RemoveFromBootOrder(unsigned short num)
{
    unsigned char buf[1024];
    unsigned char wbuf[1024];
    unsigned short kept[512];
    int n, cnt, i, j, k, newBytes;
    char b[160];

    if (!pSetFwVar || !pGetFwVar) return -(int)ERROR_INVALID_FUNCTION;

    n = ReadFirmwareVar("BootOrder", buf, (int)sizeof(buf), NULL);
    if (n < 2) return -(int)ERROR_FILE_NOT_FOUND;

    cnt = n / 2;
    if (cnt > 512) cnt = 512;
    j = 0;
    for (i = 0; i < cnt; i++) {
        unsigned short v = (unsigned short)(buf[i * 2] | (buf[i * 2 + 1] << 8));
        if (v == num) continue;          /* 移除该编号，其余顺序不变 */
        kept[j++] = v;
    }
    if (j == cnt)
        return 0;                        /* 未找到：无需改动 */

    newBytes = j * 2;
    for (k = 0; k < j; k++) {
        wbuf[k * 2]     = (unsigned char)(kept[k] & 0xFF);
        wbuf[k * 2 + 1] = (unsigned char)((kept[k] >> 8) & 0xFF);
    }

    SetLastError(0);
    if (!pSetFwVar("BootOrder", EFI_GLOBAL_VARIABLE_GUID_STR, wbuf, (DWORD)newBytes)) {
        DWORD e = GetLastError();
        sprintf(b, "U6 BootOrder write failed err=%lu", (unsigned long)e);
        AppendLog(b);
        return -(int)(e ? e : ERROR_GEN_FAILURE);
    }

    /* 回读校验长度 + 内容 */
    n = ReadFirmwareVar("BootOrder", buf, (int)sizeof(buf), NULL);
    if (n != newBytes) {
        sprintf(b, "U6 BootOrder readback size mismatch got=%d want=%d", n, newBytes);
        AppendLog(b);
        return -(int)ERROR_INVALID_DATA;
    }
    if (memcmp(buf, wbuf, newBytes) != 0) {
        AppendLog("U6 BootOrder readback content mismatch");
        return -(int)ERROR_INVALID_DATA;
    }
    sprintf(b, "U6 BootOrder updated: removed %04X newCount=%d", (unsigned)num, j);
    AppendLog(b);
    return 0;
}

int UefiCleanupInvalid(UefiCleanResult* out)
{
    char b[200];
    int enumOk;
    int i;

    if (!out) return -1;
    out->DeletedCount = 0;
    out->FailedCount = 0;

    ResolveFirmwareApi();
    AppendLog("U5 cleanup start (delete invalid boot entries; BootCurrent protected)");

    /* ---- 前置门：任一不满足即降级，绝不尝试删除 ---- */
    if (!out->IsUefi) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: not UEFI");
        return 0;
    }
    if (!pSetFwVar || !pGetFwVar) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: firmware write API unavailable");
        return 0;
    }
    if (!out->FirmwareReadable) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: firmware variables not readable");
        return 0;
    }
    if (!out->Writable) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: not writable (privilege not held)");
        return 0;
    }

    /* 盘枚举可靠性门（宁漏不删）：重新枚举现存物理分区签名取 enumOk */
    enumOk = EnumerateExistingPartitions();
    if (!enumOk) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: disk enumeration unreliable (enumOk=0)");
        return 0;
    }

    if (out->InvalidCount == 0) {
        out->Degraded = 0;
        strcpy(out->Detail, "no invalid boot entries to delete");
        AppendLog("U5 cleanup: no invalid entries");
        return 0;
    }

    /* 安全门：必须能确定当前引导项，否则不得删除。
     * BootCurrent 读取失败 / 未得到有效编号 / 未标记出对应 Boot#### →
     * 无法保证「BootCurrent 永不删」，视同降级，停止删除保留清单。 */
    if (!out->HaveBootCurrent) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degrade: BootCurrent unknown, no delete");
        return 0;
    }

    /* ---- 逐条删除（仅 invalid 且非 BootCurrent）---- */
    for (i = 0; i < out->EntryCount; i++) {
        UefiBootEntry* e = &out->Entries[i];
        char name[16];
        int rc;
        int rv;

        if (e->Verdict != 2) continue;           /* 只删确认无效项 */
        /* 删除前用最新分区集合重判，避免扫描期到删除期之间集合变化导致误删；
         * 重判仍为 invalid(2) 才继续删除，否则跳过（宁漏不删）。 */
        rv = VerdictEntry(e, enumOk);
        if (rv != 2) {
            sprintf(b, "U5 skip Boot%04X (recheck verdict=%d)", (unsigned)e->BootNumber, rv);
            AppendLog(b);
            continue;
        }
        if (e->IsBootCurrent) {                  /* 保护当前引导项 */
            sprintf(b, "U5 skip Boot%04X (BootCurrent protected)", (unsigned)e->BootNumber);
            AppendLog(b);
            continue;
        }

        sprintf(name, "Boot%04X", (unsigned)e->BootNumber);
        rc = DeleteBootVar(name);
        if (rc == 0) {
            out->DeletedCount++;
            sprintf(b, "U5 deleted %s (%s)", name, e->Description[0] ? e->Description : "-");
            AppendLog(b);
            rc = RemoveFromBootOrder(e->BootNumber);   /* 维护 BootOrder */
            if (rc != 0) {
                out->FailedCount++;
                sprintf(b, "U5 BootOrder update failed for %s: %s", name, ErrText(rc));
                AppendLog(b);
                if (IsPrivilegeErr(rc)) {
                    out->Degraded = 1;
                    strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
                    AppendLog("U5 degraded: BootOrder write rejected, stop further deletes");
                    return 0;
                }
            }
            continue;
        }

        /* 删除失败：逐条记原因；写入被拒则降级并停止后续删除 */
        out->FailedCount++;
        sprintf(b, "U5 delete %s failed: %s", name, ErrText(rc));
        AppendLog(b);
        if (IsPrivilegeErr(rc)) {
            out->Degraded = 1;
            strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
            AppendLog("U5 degraded: write rejected, stop further deletes");
            return 0;
        }
    }

    /* ---- 汇总 ---- */
    out->Degraded = 0;
    if (out->FailedCount == 0)
        sprintf(out->Detail, "deleted %d invalid boot entr%s",
                out->DeletedCount, (out->DeletedCount == 1) ? "y" : "ies");
    else
        sprintf(out->Detail, "deleted %d, failed %d invalid boot entries",
                out->DeletedCount, out->FailedCount);
    AppendLog(out->Detail);
    return 0;
}

/* =====================================================================
 * V27：按调用方显式给定的编号删除 UEFI 启动项（如麒麟引导 Boot000B/C）。
 * - 调用方负责收集编号（Description/FilePath 匹配麒麟特征）并已向用户确认；
 * - 本函数只执行删除：前置门与 UefiCleanupInvalid 相同（宁漏不删）；
 * - 逐条：BootCurrent 保护 → 回读确认变量存在 → DeleteBootVar → BootOrder 维护；
 * - 不重判 Verdict（用户显式指定删除，不再按 valid/invalid 过滤）；
 * - 绝不动分区/文件；固件变量仅在删除路径内写。
 * V39：allowBootCurrent!=0 时不再跳过当前启动项（随「强制删除」放开）。
 * ===================================================================== */
int UefiCleanupBootNums(UefiCleanResult* out, const unsigned short* nums, int count,
                        int allowBootCurrent)
{
    char b[200];
    int enumOk;
    int i;

    if (!out) return -1;
    out->DeletedCount = 0;
    out->FailedCount = 0;

    if (!nums || count <= 0) {
        AppendLog("U5 cleanup: no boot numbers requested");
        strcpy(out->Detail, "no boot numbers requested");
        return 0;
    }

    ResolveFirmwareApi();
    /* V40：措辞修正——allowBootCurrent!=0 时当前启动项并非受保护，日志应反映实际模式 */
    if (allowBootCurrent)
        AppendLog("U5 cleanup start (delete requested boot entries; current boot entry allowed)");
    else
        AppendLog("U5 cleanup start (delete requested boot entries; BootCurrent protected)");

    /* ---- 前置门：任一不满足即降级，绝不尝试删除（与 UefiCleanupInvalid 相同） ---- */
    if (!out->IsUefi) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: not UEFI");
        return 0;
    }
    if (!pSetFwVar || !pGetFwVar) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: firmware write API unavailable");
        return 0;
    }
    if (!out->FirmwareReadable) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: firmware variables not readable");
        return 0;
    }
    if (!out->Writable) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: not writable (privilege not held)");
        return 0;
    }

    /* 盘枚举可靠性门（宁漏不删）：重新枚举现存物理分区签名取 enumOk */
    enumOk = EnumerateExistingPartitions();
    if (!enumOk) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degraded: disk enumeration unreliable (enumOk=0)");
        return 0;
    }

    /* 安全门：必须能确定当前引导项，否则不得删除（BootCurrent 未知则无法保证保护） */
    if (!out->HaveBootCurrent) {
        out->Degraded = 1;
        strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
        AppendLog("U5 degrade: BootCurrent unknown, no delete");
        return 0;
    }

    /* ---- 逐条处理显式指定的编号 ---- */
    out->WriteAttempted = 0;   /* 曾写即保备份：进入删除循环前清零，删除尝试中置 1 */
    for (i = 0; i < count; i++) {
        unsigned short num = nums[i];
        UefiBootEntry* e = NULL;
        const char* desc;
        char name[16];
        int j, rc, rv, dup = 0;
        unsigned char buf[2048];

        /* 重复编号只处理一次 */
        for (j = 0; j < i; j++) {
            if (nums[j] == num) { dup = 1; break; }
        }
        if (dup) continue;

        sprintf(name, "Boot%04X", (unsigned)num);

        /* 线性查找对应条目（用于 Description/IsBootCurrent；找不到按 e=NULL 处理） */
        for (j = 0; j < out->EntryCount; j++) {
            if (out->Entries[j].BootNumber == num) { e = &out->Entries[j]; break; }
        }
        desc = (e && e->Description[0]) ? e->Description : "-";

        /* 保护当前引导项：仅当未放开（allowBootCurrent==0）时跳过（不计失败）。
         * V39：allowBootCurrent!=0 时改为强制删除该当前启动项 */
        if (e && e->IsBootCurrent && !allowBootCurrent) {
            sprintf(b, "V39 skip Boot%04X (current boot, protected)", (unsigned)num);
            AppendLog(b);
            continue;
        }
        if (e && e->IsBootCurrent) {
            /* 放开保护：记录将删除当前启动项（随后走正常删除路径） */
            sprintf(b, "V39 force delete Boot%04X (current boot entry)", (unsigned)num);
            AppendLog(b);
        }

        /* 回读确认变量仍存在：不存在 → skip；读不可确认 → 按删除失败处理 */
        rv = ReadFirmwareVar(name, buf, (int)sizeof(buf), NULL);
        if (rv < 0) {
            if (UefiVarAbsent(rv)) {
                sprintf(b, "U5 skip %s (already absent)", name);
                AppendLog(b);
                continue;                 /* 本就不存在：不计成功不计失败 */
            }
            out->FailedCount++;
            sprintf(b, "U5 delete %s failed: %s (raw=%d)", name, ErrText(rv), -rv);
            AppendLog(b);
            if (IsPrivilegeErr(rv)) {
                out->Degraded = 1;
                strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
                AppendLog("U5 degraded: write rejected, stop further deletes");
                return 0;
            }
            continue;
        }

        /* DeleteBootVar 内部会发起 SetFwVarEx/SetFwVar 写尝试（即便最终回读失败） */
        out->WriteAttempted = 1;
        rc = DeleteBootVar(name);
        if (rc == 0) {
            out->DeletedCount++;
            sprintf(b, "U5 deleted %s (%s)", name, desc);
            AppendLog(b);
            rc = RemoveFromBootOrder(num);   /* 维护 BootOrder（找不到条目同样处理） */
            if (rc != 0) {
                out->FailedCount++;
                sprintf(b, "U5 BootOrder update failed for %s: %s", name, ErrText(rc));
                AppendLog(b);
                if (IsPrivilegeErr(rc)) {
                    out->Degraded = 1;
                    strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
                    AppendLog("U5 degraded: BootOrder write rejected, stop further deletes");
                    return 0;
                }
            }
            continue;
        }

        /* 删除失败：逐条记原因（带原始 Win32 码）；写入被拒则降级并停止后续删除 */
        out->FailedCount++;
        sprintf(b, "U5 delete %s failed: %s (raw=%d)", name, ErrText(rc), -rc);
        AppendLog(b);
        if (IsPrivilegeErr(rc)) {
            out->Degraded = 1;
            strcpy(out->Detail, UEFI_DETAIL_DEGRADED);
            AppendLog("U5 degraded: write rejected, stop further deletes");
            return 0;
        }
    }

    /* ---- 汇总（与 UefiCleanupInvalid 同风格） ---- */
    out->Degraded = 0;
    if (out->FailedCount == 0)
        sprintf(out->Detail, "deleted %d requested boot entr%s",
                out->DeletedCount, (out->DeletedCount == 1) ? "y" : "ies");
    else
        sprintf(out->Detail, "deleted %d, failed %d requested boot entries",
                out->DeletedCount, out->FailedCount);
    AppendLog(out->Detail);
    return 0;
}

/* =====================================================================
 * V28：固件变量写回接口（恢复引导项用，由后续备份/恢复模块调用）。
 * - 仅作为函数实现存在；扫描/判定路径绝不调用（本文件其余路径保持只读）；
 * - pSetFwVar 仍经 GetProcAddress 动态解析；写后立即回读校验；
 * - raw==NULL（BootOrder 另含 len==0）视为无内容 → 直接返回 0（无需恢复）。
 * ===================================================================== */

/* patches.h 的 PFN_SetFirmwareEnvironmentVariableA 只声明 4 参（删除路径仅用
 * NULL/0，不需要 Attributes）；写回接口必须传 Attributes（第 5 参），此处就地
 * 声明 5 参类型，将已动态解析的 pSetFwVar 转 5 参指针调用（仍为动态解析）。 */
typedef BOOL (WINAPI *PFN_SetFwVarFull)(LPCSTR, LPCSTR, PVOID, DWORD, DWORD);

/* 写回单条 Boot#### 固件变量（恢复用；raw==NULL 直接返回 0）。
 * Attributes 取 raw 前 4B（rd_u32）。写后回读校验。返回 0 成功。 */
int UefiRestoreBootVar(unsigned short num, const unsigned char* raw, int len)
{
    char name[16];
    unsigned char rb[2048];
    int n, m;

    if (!raw) return 0;
    if (!pSetFwVar) return -1;
    if (len < 4) return -(int)ERROR_INVALID_PARAMETER;   /* Attributes 取前 4B，须够读 */

    sprintf(name, "Boot%04X", (unsigned)num);
    SetLastError(0);
    if (!((PFN_SetFwVarFull)pSetFwVar)(name, EFI_GLOBAL_VARIABLE_GUID_STR,
                                       (void*)raw, (DWORD)len, rd_u32(raw)))
        return -(int)(GetLastError() ? GetLastError() : ERROR_GEN_FAILURE);

    /* 写后回读校验：变量存在且内容前缀一致（前 min(len, 回读字节数) 字节相等） */
    n = ReadFirmwareVar(name, rb, (int)sizeof(rb), NULL);
    if (n < 0) return -(int)ERROR_INVALID_DATA;
    m = (len < n) ? len : n;
    if (memcmp(raw, rb, (size_t)m) != 0) return -(int)ERROR_INVALID_DATA;
    return 0;
}

/* 写回 BootOrder 固件变量（恢复用；raw==NULL/len==0 返回 0）。写后回读校验。返回 0 成功。 */
int UefiRestoreBootOrder(const unsigned char* raw, int len)
{
    unsigned char rb[1024];
    int n, m;

    if (!raw || len == 0) return 0;
    if (!pSetFwVar) return -1;

    SetLastError(0);
    if (!((PFN_SetFwVarFull)pSetFwVar)("BootOrder", EFI_GLOBAL_VARIABLE_GUID_STR,
                                       (void*)raw, (DWORD)len, 0))
        return -(int)(GetLastError() ? GetLastError() : ERROR_GEN_FAILURE);

    /* 写后回读校验：长度与内容前缀一致 */
    n = ReadFirmwareVar("BootOrder", rb, (int)sizeof(rb), NULL);
    if (n < 0) return -(int)ERROR_INVALID_DATA;
    m = (len < n) ? len : n;
    if (memcmp(raw, rb, (size_t)m) != 0) return -(int)ERROR_INVALID_DATA;
    return 0;
}

/* 读任意固件变量原始字节（供备份/恢复模块做快照；包装 static ReadFirmwareVar）。
 * GUID 固定 EFI_GLOBAL_VARIABLE_GUID_STR。返回 0 成功（*outLen=字节数）；
 * pGetFwVar 未解析返回 -1；其余负值 = -GetLastError。只读。 */
int UefiReadFwVar(const char* name, unsigned char* buf, int cap, int* outLen)
{
    int n;

    if (pGetFwVar == NULL) return -1;
    n = ReadFirmwareVar(name, buf, cap, outLen);
    return (n > 0) ? 0 : n;
}
