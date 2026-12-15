#ifndef FIRPE_UEFI_CLEAN_H
#define FIRPE_UEFI_CLEAN_H
#include <windows.h>

/* 单条 UEFI 启动项的解析与判定结果 */
typedef struct {
    unsigned short BootNumber;   /* Boot#### 编号 */
    unsigned int  Attributes;    /* EFI_LOAD_OPTION.Attributes（如 LOAD_OPTION_ACTIVE=1） */
    char  Description[128];      /* UTF-16→ASCII 描述 */
    int   HasHdNode;             /* 1=含 HD 设备路径节点 */
    unsigned char Signature[16]; /* HD 节点分区签名（GPT=PartitionId GUID；MBR=签名4B+填充） */
    int   IsGpt;                 /* HD 节点分区类型：1=GPT(签名16B)、0=MBR(签名低4B) */
    unsigned int  PartitionNumber;
    unsigned long long PartitionStart;
    unsigned long long PartitionSize;
    int   IsBootCurrent;         /* 1=本次实际引导项（受保护） */
    int   Verdict;               /* 0=unknown 1=valid 2=invalid */
    char  Reason[64];            /* 判定依据（ASCII） */

    /* 诊断字段（仅 -uefitest 自检输出用，不参与判定逻辑）。
     * 用途：抓取真实固件 EFI_LOAD_OPTION 的原始字节与设备路径节点，
     * 定位「真实启动项 hasHd=0」这类解析差异（宁漏不删前先看清原始布局）。 */
    int            RawLen;               /* Boot#### 原始字节数 */
    unsigned char  Dump[96];             /* 原始字节前缀（最多 96B） */
    unsigned short FpLen;               /* EFI_LOAD_OPTION.FilePathListLength */
    int            NodeCount;            /* 已记录的设备路径节点数（<=12） */
    unsigned char  NodeType[12];        /* 各节点 Type */
    unsigned char  NodeSub[12];         /* 各节点 SubType */
    unsigned short NodeLen[12];         /* 各节点 Length */
    int            HasFilePathNode;      /* 1=含 FilePath(0x04/0x04) 节点 */
    char           FilePath[128];        /* FilePath 节点解码出的 .efi 路径（ASCII） */
    int            FpAfterHd;            /* 1=FilePath 节点是 HD 节点的直接后继，仅此情形才可对引导文件做存在性校验 */

    /* 引导文件存在性校验结果（VerdictEntry 内 CheckBootFile 只读填写，
     * 供诊断输出与判定参考；宁漏不删：校验不可用一律不判缺失）。 */
    int    FileMissing;        /* 1=引导文件缺失（仅当能对到挂载卷且文件确实不存在） */
    char   VolCheck[8];        /* 文件校验结果（ASCII）：skip / exists / missing */

    /* V28 分类结果（UefiClassifyEntries 只读填写） */
    int    Family;            /* 0=Other 1=Windows 2=Kylin */
    int    FileExists;        /* 1=存在 0=缺失 -1=无法确认 */
    int    SystemExists;      /* 1=有系统 0=无系统 -1=未探测/无法确认 */
    int    Deletable;         /* 1=可删 0=禁删 */
    char   BlockReason[32];   /* ASCII：ok / bootcurrent / cannot_confirm /
                               * windows_has_system / kylin_has_system / unknown_system */
} UefiBootEntry;

/* 清理结果（供 GUI/CLI 展示） */
typedef struct {
    int   IsUefi;                /* 1=UEFI 环境 */
    int   FirmwareReadable;      /* 1=能读固件变量 */
    int   Writable;              /* 1=能写（删除能力） */
    int   Degraded;              /* 1=走降级路径（只能列清单） */
    int   EntryCount;            /* 枚举到的启动项总数 */
    UefiBootEntry Entries[64];
    int   HaveBootCurrent;       /* 1=已成功识别并标记当前引导项（BootCurrent 有效且对应 Boot#### 已标记）；0=无法确定 */
    int   InvalidCount;          /* 判定为无效的项数 */
    int   DeletedCount;          /* 实际删除成功数 */
    int   FailedCount;           /* 删除失败数 */
    int   WriteAttempted;        /* 1=删除流程中至少对固件发起过一次写尝试（用于「曾写即保备份」判定） */
    char  Detail[512];           /* 摘要（ASCII），用于日志/UI */
} UefiCleanResult;

/* 解析单条 EFI_LOAD_OPTION 字节流（Attributes/Description/HD 设备路径节点）。
 * data/len 为 Boot#### 变量的原始字节；out 需已 memset 或由调用方重置。
 * 越界/长度异常时安全返回（不越界读）。返回 0 成功，负值参数非法。 */
int ParseLoadOption(const unsigned char* data, int len, UefiBootEntry* out);

/* 判定单条启动项有效性：填充 e->Verdict / e->Reason。
 * 返回 0=unknown / 1=valid / 2=invalid。
 * enumOk: 现存分区枚举是否可靠（0 → 一律 unknown，宁漏不删）。
 * 只读判定，绝不写固件/分区。 */
int VerdictEntry(UefiBootEntry* e, int enumOk);

/* 只读自检：探测 UEFI 环境 + 枚举 + 判定，结果写 outPath（绝不写固件变量）。
 * 返回 0 成功（文件已写）。 */
int RunUefiSelfTest(const char* outPath);

/* 枚举 + 判定（只读；绝不写固件变量）。填充 out。返回 0 成功。 */
int UefiScanEntries(UefiCleanResult* out);

/* 真实清理（删除确认无效项；保护 BootCurrent；维护 BootOrder；回读校验）。
 * 调用方负责「先清点 → 用户确认」；本函数只执行删除。返回 0 成功调用。 */
int UefiCleanupInvalid(UefiCleanResult* out);

/* 按调用方显式给定的编号删除指定 UEFI 启动项（如麒麟引导 Boot000B/C）。
 * 调用方负责收集编号并已向用户确认；本函数只执行删除。
 * 前置门与 UefiCleanupInvalid 相同；逐条回读校验 + BootCurrent 保护 +
 * BootOrder 维护 + 写入被拒降级停止。不重判 Verdict（用户显式指定）。
 * V39：allowBootCurrent!=0 时不再跳过当前启动项（BootCurrent），
 * 允许随「强制删除」一并删除该条目。
 * 返回 0 成功调用；失败置 out->Degraded。 */
int UefiCleanupBootNums(UefiCleanResult* out, const unsigned short* nums, int count,
                        int allowBootCurrent);

/* 对 out->Entries[0..EntryCount) 逐条填充 Family/FileExists/SystemExists/
 * Deletable/BlockReason（只读）。enumOk=0 → SystemExists 一律 -1、Deletable=0。
 * 在 UefiScanEntries 内逐条 VerdictEntry 之后调用。返回 0 成功。 */
int UefiClassifyEntries(UefiCleanResult* out, int enumOk);

/* 在 g_exGptParts 中按 16B GUID 匹配分区，命中则用 FindVolumeForPartition
 * 填 \\?\Volume{GUID}\ 卷路径。返回 1=找到（volPath 有效）/ 0=未找到。 */
int FindPartitionVolByGuid(const unsigned char* guid, char* volPath, int volCap);

/* =====================================================================
 * v38：通用「孤儿 ESP 引导目录」清理 —— 只读扫描与纯判定
 * ===================================================================== */

/* 启动项引用状态（R2）：NONE=无任何 Boot#### 引用；FOUND=确有引用；
 * UNKNOWN=存在文件名不可复原的引用（含 '?'）→ 无法排除引用。 */
enum { REF_NONE = 0, REF_FOUND = 1, REF_UNKNOWN = 2 };

/* 所属系统存在性（R3）：ABSENT=确证不存在；PRESENT=存在；UNKNOWN=无法确认。 */
enum { SYS_ABSENT = 0, SYS_PRESENT = 1, SYS_UNKNOWN = 2 };

/* 候选判定结果：candidate=1 才是孤儿候选；reason 恒为非 NULL 的 ASCII 常量
 * （ok / boot_ref / boot_ref_unknown / unknown_identity / system_present /
 *   cannot_confirm / firmware_unreadable）。 */
typedef struct { int candidate; const char* reason; } OrphanVerdict;

/* 纯函数（无副作用、不读全局）：按「识别身份 + 引用状态 + 系统存在性 + 固件可读」
 * 判定某 ESP 子目录是否为可清理孤儿。
 * family：1=Windows 2=Linux 0=Generic -1=未识别；
 * refState：REF_*；sysState：SYS_*；fwReadable/genericHasOtherValidSys：布尔。 */
OrphanVerdict OrphanDecide(int family, int refState, int sysState,
                           int fwReadable, int genericHasOtherValidSys);

/* ESP 上一级 EFI 子目录只读枚举结果 */
typedef struct {
    char vol[MAX_PATH];        /* \\?\Volume{GUID}\（自带尾反斜杠） */
    unsigned char guid[16];    /* 所属 ESP 分区 16B 分区 GUID */
    char name[64];             /* \EFI\<name> 的 <name> */
    int  fileCount;            /* 该子目录子树内文件总数 */
    int  family;               /* 1=Windows 2=Linux 0=Generic */
    int  candidate;            /* 1=孤儿候选（默认未勾选）0=非候选 */
    char reason[24];           /* ASCII：ok/boot_ref/... */
} EspSubdirInfo;

/* 只读：遍历 g_exGptParts 中 ESP 分区，枚举 <vol>EFI\ 下一级「身份可识别」子目录，
 * 逐个判定是否孤儿候选，写入 out（满则截断）。entries/entryCount 为「当前启动项」
 * 显式列表（供引用检测 R2）；不隐式读 g_uefiResult。返回写入条目数（>=0）。纯只读。 */
int EspFindEfiSubdirs(const UefiBootEntry* entries, int entryCount,
                      EspSubdirInfo* out, int max);

/* 只读：遍历 g_exGptParts 中的 ESP 分区，查找含 EFI\kylin 目录者。
 * 需先调用 UefiScanEntries 填充 g_exGptParts（否则返回 0）。
 * vols[i]=\\?\Volume{GUID}\ 卷路径（自带尾反斜杠）；guids[i]=该分区 16B 分区 GUID；
 * counts[i]=EFI\kylin 子树内文件总数。返回匹配 ESP 数（0..max）。 */
int EspFindKylinVols(char vols[][MAX_PATH], unsigned char guids[][16],
                     int* counts, int max);

/* 写回单条 Boot#### 固件变量（恢复用；raw==NULL 直接返回 0）。
 * Attributes 取 raw 前 4B（rd_u32）。写后回读校验。返回 0 成功。 */
int UefiRestoreBootVar(unsigned short num, const unsigned char* raw, int len);

/* 写回 BootOrder 固件变量（恢复用；raw==NULL/len==0 返回 0）。写后回读校验。返回 0 成功。 */
int UefiRestoreBootOrder(const unsigned char* raw, int len);

/* 读任意固件变量原始字节（GUID 固定 EFI_GLOBAL_VARIABLE；包装内部 static 读取）。
 * 返回 0 成功（*outLen=字节数，outLen 可传 NULL）；负值 = -GetLastError；
 * pGetFwVar 未解析（非 UEFI 环境）返回 -1。只读，绝不写固件。 */
int UefiReadFwVar(const char* name, unsigned char* buf, int cap, int* outLen);

/* 判定负错误码是否表示「固件变量本就不存在」：
 * ERROR_FILE_NOT_FOUND(2) / ERROR_INVALID_PARAMETER(87) / ERROR_ENVVAR_NOT_FOUND(203)。
 * negErr<0 时其绝对值 ∈{2,87,203} 返回 1，否则 0（negErr>=0 返回 0）。 */
int UefiVarAbsent(int negErr);
#endif
