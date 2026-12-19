# FirPE 清盘工具：清理残留 UEFI 启动项 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为自研工具 `firpe-cleaner-native` 新增「清理残留启动项」功能：清盘后（或独立入口）经固件变量 API 清理指向已被清空/不存在分区的**无效** UEFI 启动项（`Boot####`）；PE 内删不掉时退化为「列出完整清单 + 指引去 BIOS 手动删」。绝不误删有效项、绝不删当前引导项（`BootCurrent`）。

**Architecture:** 新增独立纯 C 模块 `src/uefi_clean.c/.h`（纯 Win32 API，TCC 可编译，WinPE 兼容），流程 5 步：①探测 UEFI 环境 + 提权 → ②枚举 `BootOrder`/`Boot####` → ③解析 `EFI_LOAD_OPTION` 的 HD 设备路径节点并与现存分区比对判定 有效/无效/unknown → ④仅删无效项（保护 `BootCurrent`、维护 `BootOrder`、回读校验）→ ⑤任一前置失败走降级路径（只列清单 + 指引进 BIOS）。GUI 复用现有 Win32 骨架（新增按钮 + worker 线程 + 弹窗确认），CLI 复用现有 `strstr` 开关模式。

**Tech Stack:** 纯 C + TCC（`native-tcc\tcc`，x86 `tcc.exe -mwindows` / x64 `x86_64-win32-tcc.exe -mwindows`）；产物两 exe `FirpeCleaner32.exe` / `FirpeCleaner64.exe`；固件变量 API 经 `GetProcAddress` 动态解析（避免 TCC 缺 import 符号）；分区枚举 `DeviceIoControl(IOCTL_DISK_GET_DRIVE_LAYOUT_EX)`。

**Spec:** [2026-12-10-firpe-cleaner-uefi-bootentry-cleanup-design.md](file:///c:/Users/ganxin01/Documents/trae-work/ServerSystemTest/docs/superpowers/specs/2026-12-10-firpe-cleaner-uefi-bootentry-cleanup-design.md)

**工具目录：** `C:\Users\ganxin01\Documents\trae-work\ServerSystemTest\firpe-cleaner-native\`

## Global Constraints

- 纯 C（C89 风格）+ TCC 编译，WinPE 兼容；不引入 WMI / .NET / 第三方库。
- **界面/日志字符串纯 ASCII**（FirPE 无中文字体的风险由现有 `gbk_translate` 兜底）；UI 上要中文的按钮/状态文案用 **GBK 字节转义**（与现有 `CN_*` 常量同风格，字节值须用 .NET GBK 936 实测核对）。
- 全部界面字符串为 ASCII；源码注释用中文。
- **只读写固件 NVRAM 变量，不写任何分区/文件**（遵守「禁止删除用户文件」硬约束）。
- **默认零动作**：所有删除必须经「先清点 → 用户确认」；自动化入口同样弹确认框。
- **只删确认无效项**；有效项 / 无 HD 节点项 / 无法分类项一律不动；`BootCurrent` 永不删。
- **可枚举性门槛**：盘枚举失败 / 盘离线无法确认 → 归 unknown 不删（宁漏不删）。
- **每条删除后回读校验**；失败即记日志并转入降级提示。绝不静默失败、绝不部分乱删。
- 复用现有 `AppendLog` / `BootLog`；新增日志行前缀统一 `U*`（U0/U1/U2…）。
- 版本号递增（当前最新 `FirpeCleaner-Native-v22.zip` → **v23**）；打包须含版本目录。
- 提交消息格式：`type(scope): 一句话` + body 三要素（原因 / 改动 / 影响）。
- 测试顺序：先完成开发 + 单测验证（`-uefitest` 只读自检 + 合成样例）→ 打发布包 → 才触发全量回归；禁止未完成就提前跑全量。
- 固件 API（`GetFirmwareEnvironmentVariableA` / `SetFirmwareEnvironmentVariableA` / `GetFirmwareType`）一律经 `GetProcAddress(GetModuleHandleA("kernel32.dll"), ...)` 动态解析；解析不到即置降级态，**不依赖 TCC 的 import 库符号**。

## Review Focus

1. **绝不误删**：有效项、无 HD 节点项（网络/PXE/Shell）、无法分类项、`BootCurrent` 对应项 —— 一律不删；盘枚举失败/离线 → 归 unknown 不删。
2. **降级路径完整**：非 UEFI / 读不到固件变量 / 写被拒（`ERROR_PRIVILEGE_NOT_HELD` 等）/ 枚举不可靠 → 仍逐条列出清单 + 明确提示「进 BIOS 手动删」，且不静默失败。
3. **回读校验**：每条 `SetFirmwareEnvironmentVariableA` 删除后必须 `GetFirmwareEnvironmentVariableA` 回读确认已不存在；失败逐条记录原因。
4. **BootOrder 一致性**：删除后从 `BootOrder` 数组移除对应编号再回写；不得破坏其余项顺序。
5. **只读自检安全**：`-uefitest` 绝不写固件变量（只读 + 合成样例解析自检）；`-ueficlean` 才做真实删除且受保护策略约束。
6. **不触碰盘上数据**：模块内不得出现对分区/文件的写操作。

---

### Task 1: 类型补丁 + `uefi_clean` 骨架 + 构建接入 + `-uefitest` 固件探测自检

**Files:**
- Modify: `firpe-cleaner-native/src/patches.h`（追加 UEFI/固件变量与 winioctl 类型补丁）
- Create: `firpe-cleaner-native/src/uefi_clean.h`
- Create: `firpe-cleaner-native/src/uefi_clean.c`
- Modify: `firpe-cleaner-native/build.ps1`（`$sources` 追加 `uefi_clean.c`）
- Modify: `firpe-cleaner-native/src/main.c`（WinMain 加 `-uefitest` 分支）

**Interfaces:**
- Consumes: 无（新模块）
- Produces: `UefiCleanResult` 结构、`RunUefiSelfTest(const char* outPath)` 入口；`uefi_clean.h` 供后续 Task 复用

- [ ] **Step 1: 扩展 patches.h（UEFI 类型与固件 API 声明）**

追加（全部 `#ifndef` 保护，避免与 TCC 已有定义冲突）：
- `GUID` 结构（若 TCC 未提供）+ 常量 `EFI_GLOBAL_VARIABLE_GUID`（`{8BE4DF61-93CA-11D2-AA0D-00E098032B8C}`）。
- 固件变量 API 的**函数指针 typedef**（不直接声明原型，全部经 `GetProcAddress` 动态解析）：
  `typedef DWORD (WINAPI *PFN_GetFirmwareEnvironmentVariableA)(LPCSTR, GUID*, PVOID, DWORD);`
  `typedef DWORD (WINAPI *PFN_SetFirmwareEnvironmentVariableA)(LPCSTR, GUID*, PVOID, DWORD);`
  `typedef BOOL (WINAPI *PFN_GetFirmwareType)(int*);`
- 错误码常量（`ERROR_INVALID_FUNCTION 1` / `ERROR_PRIVILEGE_NOT_HELD 1314` / `ERROR_ACCESS_DENIED 5` / `ERROR_INSUFFICIENT_BUFFER 122`），TCC 已有则跳过。
- winioctl 补丁：`IOCTL_DISK_GET_DRIVE_LAYOUT_EX = 0x00070050`；`PARTITION_STYLE_MBR=0` / `PARTITION_STYLE_GPT=1` / `PARTITION_STYLE_RAW=2`；结构 `PARTITION_INFORMATION_MBR`（`Signature` DWORD）、`PARTITION_INFORMATION_GPT`（`PartitionType` GUID + `PartitionId` GUID + flags + `Name[36]`）、`PARTITION_INFORMATION_EX`（`PartitionStyle` + `StartingOffset` LARGE_INTEGER + `PartitionLength` LARGE_INTEGER + `PartitionNumber` DWORD + `RewritePartition` BOOLEAN + union{MBR/GPT}）、`DRIVE_LAYOUT_INFORMATION_MBR`（`Signature` DWORD）、`DRIVE_LAYOUT_INFORMATION_GPT`（`DiskId` GUID）、`DRIVE_LAYOUT_INFORMATION_EX`（`PartitionStyle` DWORD + 各 union + `PartitionCount` DWORD + `PartitionEntry[1]`）。权威值须与本机 SDK 核对。

- [ ] **Step 2: 建 `uefi_clean.h`（公共接口）**

```c
#ifndef FIRPE_UEFI_CLEAN_H
#define FIRPE_UEFI_CLEAN_H
#include <windows.h>

/* 单条 UEFI 启动项的解析与判定结果 */
typedef struct {
    unsigned short BootNumber;   /* Boot#### 编号 */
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
} UefiBootEntry;

/* 清理结果（供 GUI/CLI 展示） */
typedef struct {
    int   IsUefi;                /* 1=UEFI 环境 */
    int   FirmwareReadable;      /* 1=能读固件变量 */
    int   Writable;              /* 1=能写（删除能力） */
    int   Degraded;              /* 1=走降级路径（只能列清单） */
    int   EntryCount;            /* 枚举到的启动项总数 */
    UefiBootEntry Entries[64];
    int   InvalidCount;          /* 判定为无效的项数 */
    int   DeletedCount;          /* 实际删除成功数 */
    int   FailedCount;           /* 删除失败数 */
    char  Detail[512];           /* 摘要（ASCII），用于日志/UI */
} UefiCleanResult;

/* 只读自检：探测 UEFI 环境 + 枚举 + 判定，结果写 outPath（绝不写固件变量）。
 * 返回 0 成功（文件已写）。 */
int RunUefiSelfTest(const char* outPath);

/* 枚举 + 判定（只读；绝不写固件变量）。填充 out。返回 0 成功。 */
int UefiScanEntries(UefiCleanResult* out);

/* 真实清理（删除确认无效项；保护 BootCurrent；维护 BootOrder；回读校验）。
 * 调用方负责「先清点 → 用户确认」；本函数只执行删除。返回 0 成功调用。 */
int UefiCleanupInvalid(UefiCleanResult* out);
#endif
```

- [ ] **Step 3: 建 `uefi_clean.c` 骨架（探测 + 提权 + BootOrder/Boot#### 只读枚举）**

实现：
- `ResolveFirmwareApi()`：`GetModuleHandleA("kernel32.dll")` + `GetProcAddress` 解析三个函数指针到文件级 static；解析不到置 `NULL`。
- `DetectUefi()`：优先 `GetFirmwareType`（返回 3=FirmwareTypeUefi）；不可用则回退读 `BootCurrent`（成功或错误码非 `ERROR_INVALID_FUNCTION` 视为 UEFI）。
- `EnableSystemEnvPrivilege()`：`OpenProcessToken` + `LookupPrivilegeValueA(NULL,"SeSystemEnvironmentPrivilege",...)` + `AdjustTokenPrivileges`（advapi32，已在 `$defs`）。
- `ReadFirmwareVar(name, buf, cap, &size)`：先 `size=0` 取大小（`ERROR_INSUFFICIENT_BUFFER`），再分配读取；返回字节数或负错误码。
- `EnumBootEntries(result)`：读 `BootOrder`（UINT16 数组）→ 逐编号读 `Boot####`；`BootOrder` 不可读则扫 `Boot0000`..`Boot00FF` 探测存在性。填充 `Entries[]`（本 Task 仅填 `BootNumber`/`Description`）。
- `Description` UTF-16→ASCII：手工两字节转字符（`WideCharToMultiByte` 在 patches.h 已声明，直接用 `CP_ACP`）。
- 所有打点用 `BootLog`/`AppendLog`，前缀 `U*`。

- [ ] **Step 4: build.ps1 加源**

`$sources = @("$src\main.c", "$src\disks.c", "$src\diskpart.c", "$src\driver.c", "$src\uefi_clean.c")`

- [ ] **Step 5: main.c 加 `-uefitest` 分支**

在 WinMain 内（`-lvtest` 判定之前）追加：
```c
if (lpCmdLine && strstr(lpCmdLine, "-uefitest")) {
    char path[MAX_PATH];
    make_exe_dir_path(path, "uefi-test.txt");
    RunUefiSelfTest(path);
    BootLog("M0 uefitest mode done");
    return 0;
}
```

- [ ] **Step 6: 构建 + 本机运行验证**

Run: `powershell -File firpe-cleaner-native/build.ps1`
Expected: 两 exe 产出，0 error。
Run: `firpe-cleaner-native/dist/FirpeCleaner64.exe -uefitest`
Expected: 生成 `uefi-test.txt`，含 `FirmwareType=`（本机 UEFI 应为 `3`）、`Uefi=1`、`BootOrder` 编号列表、逐条 `Boot#####: desc="..."`。

- [ ] **Step 7: Commit**

```bash
git add firpe-cleaner-native/src/patches.h firpe-cleaner-native/src/uefi_clean.h firpe-cleaner-native/src/uefi_clean.c firpe-cleaner-native/build.ps1 firpe-cleaner-native/src/main.c
git commit -m "feat(firpe-cleaner): uefi_clean 骨架（固件探测+提权+BootOrder 枚举+-uefitest 自检）"
```

---

### Task 2: `EFI_LOAD_OPTION` 解析器 + HD 设备路径解析（合成样例自检）

**Files:**
- Modify: `firpe-cleaner-native/src/uefi_clean.c`（新增解析函数）
- Modify: `firpe-cleaner-native/src/uefi_clean.h`（导出解析接口供自检/复用）

**Interfaces:**
- Consumes: Task 1 的 `ReadFirmwareVar` / `EnumBootEntries` / `UefiBootEntry`
- Produces: `int ParseLoadOption(const unsigned char* data, int len, UefiBootEntry* out)`（返回 0 成功；解析 `Attributes`/`Description`/HD 节点）

- [ ] **Step 1: 写解析契约（先定自检断言）**

在 `-uefitest` 输出里增加「合成样例」段落，先用**手工构造的** `EFI_LOAD_OPTION` 字节流断言解析结果（对齐 `-parsefake` 风格）：
- 样例 A（GPT + Windows Boot Manager）：`Attributes=LOAD_OPTION_ACTIVE(1)`、描述 `"Windows Boot Manager"`、HD 节点 `IsGpt=1`、给定 `Signature`（16B GUID）、`PartitionNumber=1`、`PartitionStart`、`PartitionSize`。
- 样例 B（MBR）：`IsGpt=0`、`Signature` 低 4 字节为磁盘签名。
断言输出行：`synthA: desc="Windows Boot Manager" hasHd=1 gpt=1 part=1 sig=<hex>`、`synthB: hasHd=1 gpt=0 sig4=<hex>`。
（先写断言 → 运行确认 `-uefitest` 编译并输出，此时解析为空/0，属预期「失败」态。）

- [ ] **Step 2: 实现 `ParseLoadOption`**

按 `EFI_LOAD_OPTION` 结构解析：
`UINT32 Attributes` + `UINT16 FilePathListLength` + `CHAR16 Description[]`（NUL 结尾，UTF-16 LE）+ `EFI_DEVICE_PATH_PROTOCOL FilePathList[]`（长度=FilePathListLength）+ `OptionalData[]`。
遍历设备路径节点：`Type` + `SubType` + `Length[2]`（小端 UINT16）；命中 media 节点（`Type=0x04`、`SubType=0x01`，HD）时解析：
`PartitionNumber(UINT32)` + `PartitionStart(UINT64)` + `PartitionSize(UINT64)` + `PartitionSignature(16B, GPT=分区GUID / MBR=4B签名+4B填充)` + `MBRType(1B)` + `SignatureType(1B)`（`SignatureType==0x02` 判 GPT，其余判 MBR）。
越界/长度异常一律安全返回（不越界读）。

- [ ] **Step 3: 用同一解析器接真实枚举**

`EnumBootEntries` 每条读到 `Boot####` 原始字节后调用 `ParseLoadOption` 填充 `Description`/`HasHdNode`/`Signature`/`IsGpt`/`PartitionNumber`/`PartitionStart`/`PartitionSize`。

- [ ] **Step 4: 构建 + 本机运行验证**

Run: `powershell -File firpe-cleaner-native/build.ps1` → 0 error。
Run: `dist/FirpeCleaner64.exe -uefitest`
Expected: `uefi-test.txt` 中 `synthA:`/`synthB:` 断言行与预期一致；真实段每条 `Boot####` 含解析出的 `desc=`/`hasHd=`/`gpt=`。

- [ ] **Step 5: Commit**

```bash
git commit -m "feat(firpe-cleaner): EFI_LOAD_OPTION + HD 设备路径解析器（合成样例自检）"
```

---

### Task 3: 现存分区枚举 + 有效性判定（valid / invalid / unknown）

**Files:**
- Modify: `firpe-cleaner-native/src/uefi_clean.c`（新增分区枚举 + 判定）
- Modify: `firpe-cleaner-native/src/uefi_clean.h`（如需导出）

**Interfaces:**
- Consumes: Task 2 的 `UefiBootEntry`（含 `HasHdNode`/`Signature`/`IsGpt`）
- Produces: `int EnumerateExistingPartitions(...)`（内部）+ `int VerdictEntry(UefiBootEntry* e, int enumOk)`（0=unknown / 1=valid / 2=invalid）

- [ ] **Step 1: 写判定契约（自检断言）**

`-uefitest` 输出增加判定段（对齐 `-parsefake` 合成样例风格）：
- 合成「现存分区集合」：GPT 分区 `PartitionId={A..}`、MBR 磁盘 `Signature=0xDEADBEEF`；
- 断言：与之一致的启动项 → `verdict=valid`；签名不一致 → `verdict=invalid`；无 HD 节点 → `verdict=unknown`；
- 盘枚举失败场景（`enumOk=0`）→ 全部 `unknown`。
先写断言，运行确认（此时判定未实现，输出 0，预期失败态）。

- [ ] **Step 2: 实现现存分区枚举**

`EnumerateExistingPartitions()`：遍历 `\\.\PhysicalDrive0..N`（`CreateFileA(dev, GENERIC_READ, FILE_SHARE_READ|FILE_SHARE_WRITE, ...)`，失败再退 `0` access），`DeviceIoControl(IOCTL_DISK_GET_DRIVE_LAYOUT_EX, NULL, 0, buf, sizeof(buf), &bytes, NULL)`：
- `DRIVE_LAYOUT_INFORMATION_EX.PartitionStyle==GPT(1)` → 遍历 `PartitionEntry[i].Gpt.PartitionId`；
- `==MBR(0)` → `PartitionEntry[i].Mbr.Signature`；
- 收集为「现存分区签名表」（类型 GPT/MBR + 16B/4B 值）。
- 任一处枚举失败 → 返回 `enumOk=0`（保守）。

- [ ] **Step 3: 实现 `VerdictEntry`**

- `!HasHdNode` → `unknown`，Reason `"no HD node"`。
- `enumOk==0` → `unknown`，Reason `"disk enum failed"`。
- GPT 项：存在于现存 GPT 签名表 → `valid`（Reason `"partition exists"`）；否则 `invalid`（Reason `"partition missing"`）。
- MBR 项：低 4 字节匹配现存 MBR 签名 → `valid`，否则 `invalid`。
- 填充 `Verdict`/`Reason`；`UefiScanEntries` 对每条调用。

- [ ] **Step 4: 构建 + 本机运行验证**

Run: `build.ps1` → 0 error；`dist\FirpeCleaner64.exe -uefitest`。
Expected: `uefi-test.txt` 判定段断言通过；真实段每条含 `verdict=`（本机应有若干 `harddisk` 项判 `valid`）。

- [ ] **Step 5: Commit**

```bash
git commit -m "feat(firpe-cleaner): 现存分区枚举 + 启动项有效性判定（valid/invalid/unknown）"
```

---

### Task 4: 删除流程（`BootCurrent` 保护 + `BootOrder` 维护 + 回读校验）+ 降级路径

**Files:**
- Modify: `firpe-cleaner-native/src/uefi_clean.c`（新增删除 + 降级）

**Interfaces:**
- Consumes: Task 3 的判定结果
- Produces: `int UefiCleanupInvalid(UefiCleanResult* out)`（真实删除）；`Writable`/`Degraded`/`DeletedCount`/`FailedCount`/`Detail`

- [ ] **Step 1: 实现删除单条 + 回读校验**

- `DeleteBootVar(name)`：`SetFirmwareEnvironmentVariableA(name, &EFI_GLOBAL_VARIABLE_GUID, NULL, 0)`（size=0 即删除）。
- 回读校验：`GetFirmwareEnvironmentVariableA(name, guid, ...)` 应返回 `ERROR_FILE_NOT_FOUND`/`ERROR_INVALID_PARAMETER`（不存在）→ 判成功；否则记失败原因（`ERROR_PRIVILEGE_NOT_HELD`/`ERROR_ACCESS_DENIED`/其他）。
- 保护：`Entries[i].IsBootCurrent`（由 `BootCurrent` 变量填充）**跳过不删**。
- `IsBootCurrent` 填充：Task 1 枚举时读 `BootCurrent` 得到编号，标记对应项。

- [ ] **Step 2: 实现 `BootOrder` 维护**

删除某编号后，从 `BootOrder`（UINT16 数组）移除该编号，回写 `SetFirmwareEnvironmentVariableA("BootOrder", guid, buf, newBytes)`；回写后回读校验长度/内容。

- [ ] **Step 3: 实现降级路径**

任一前置失败（非 UEFI / 读不到固件变量 / `ResolveFirmwareApi()==NULL` / 首条删除返回 `ERROR_PRIVILEGE_NOT_HELD` 等写入被拒 / 盘枚举不可靠）→ 置 `Degraded=1`：不再尝试后续删除，`Detail` 填 `"firmware boot entries cannot be deleted here; reboot and remove them in BIOS/UEFI setup"`；仍把 `Entries[]` 完整保留（供上层列清单）。

- [ ] **Step 4: `UefiScanEntries` 兼容降级**

`UefiScanEntries` 在探测阶段即设置 `IsUefi`/`FirmwareReadable`/`Writable`；`Writable=0`（如提权失败或写探测被拒）时只做枚举 + 判定，不做删除。

- [ ] **Step 5: 构建（本机不真删，仅编译通过 + `-uefitest` 仍只读）**

Run: `build.ps1` → 0 error；`dist\FirpeCleaner64.exe -uefitest` 仍**只读**（不产生任何写：`uefi-test.txt` 输出 `Writable=` 探测结论）。
Expected: `uefi-test.txt` 含 `Writable=`（本机非 PE 提权场景可为 0/1，均属正常）；确认无任何文件/分区写操作（代码审查）。

- [ ] **Step 6: Commit**

```bash
git commit -m "feat(firpe-cleaner): 无效启动项删除（BootCurrent 保护+BootOrder 维护+回读校验+降级路径）"
```

---

### Task 5: main.c GUI 集成（按钮 + 消息 + 自动触发 + `-ueficlean` CLI）

**Files:**
- Modify: `firpe-cleaner-native/src/main.c`
- Modify: `firpe-cleaner-native/src/uefi_clean.h`（如需 GUI 展示辅助接口）

**Interfaces:**
- Consumes: Task 4 的 `UefiScanEntries` / `UefiCleanupInvalid` / `UefiCleanResult`
- Produces: 完整 GUI 触发 + 清盘成功后自动执行 + CLI `-ueficlean`

- [ ] **Step 1: 新增控件 ID / 消息 / 中文文案**

- `#define IDC_CLEANBOOT 105`；`#define WM_APP_UEFI_DONE (WM_APP + 3)`。
- 文案（GBK 字节，须用 .NET GBK 936 实测核对）：按钮「清理残留启动项」`CN_CLEANBOOT`、`CN_UEFI_*` 系列状态/弹窗文案。

- [ ] **Step 2: `CreateControls` / `LayoutControls` 加按钮**

`CreateControls` 中创建 `g_cleanBootBtn`（`BUTTON`，文本 `CN_CLEANBOOT`，ID `IDC_CLEANBOOT`），并 `WM_SETFONT` 用 `g_logFont`（中文必须）。
`LayoutControls` 中放到「清除」按钮左侧：把按钮行右侧预留宽度由 90 增至 2 个按钮（如 `MoveWindow(g_cleanBtn, W-100, y_mid, 90, 30)` 不动，新增 `MoveWindow(g_cleanBootBtn, W-100-200, y_mid, 190, 30)`，并相应缩短状态栏宽度）。

- [ ] **Step 3: 新增 `StartUefiCleanup` / `WorkerUefi` / `OnUefiDone`**

- `StartUefiCleanup(int auto)`：`auto` 只影响日志措辞/状态栏；后台线程 `CreateThread(WorkerUefi)` 执行 `UefiScanEntries`（先只读枚举判定）。
- `WorkerUefi`：`UefiScanEntries(&g_uefiResult)` → `PostMessage(g_mainWnd, WM_APP_UEFI_DONE, 0, auto)`。
- `OnUefiDone`：读 `g_uefiResult`：
  - 无无效项 → 只 `AppendLog`，不弹框；
  - 有无效项 → 弹「清单 + 确认」框（`MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2`，逐条列无效项 `Boot####`/描述），用户 `IDYES` → 后台 `UefiCleanupInvalid` → 再 `PostMessage`（或同线程同步执行并刷新）→ 弹结果框（删了几条 / 失败原因 / 或指引进 BIOS）；
  - 降级态 → 弹框列出清单 + 「无法在本环境删除，请重启进 BIOS/UEFI 设置删除」。
（worker 线程内不弹框；弹框在主线程 `OnUefiDone`。）

- [ ] **Step 4: WM_COMMAND 派发 + `OnCleanDone` 自动触发**

- `WndProc` 的 `WM_COMMAND` 加 `IDC_CLEANBOOT` → `StartUefiCleanup(0)`（独立入口）。
- `WM_APP_UEFI_DONE` → `OnUefiDone`。
- `OnCleanDone()` 成功分支末尾追加 `StartUefiCleanup(1)`（清盘成功后自动「检测并列出」）。
- `WM_APP_CLEAN_DONE`/`WM_APP_DRIVER_DONE` 现有行为不变。

- [ ] **Step 5: WinMain 加 `-ueficlean` CLI 分支**

```c
if (lpCmdLine && strstr(lpCmdLine, "-ueficlean")) {
    UefiCleanResult r;
    char buf[512];
    UefiScanEntries(&r);
    if (r.InvalidCount > 0) UefiCleanupInvalid(&r);   /* 自动化入口，调用方已决定清理 */
    sprintf(buf, "U uficlean done: invalid=%d deleted=%d failed=%d degraded=%d",
            r.InvalidCount, r.DeletedCount, r.FailedCount, r.Degraded);
    AppendLog(buf);
    BootLog("M0 uficlean mode done");
    return 0;
}
```

- [ ] **Step 6: 构建 + 本机 GUI 冒烟（dry-run）**

Run: `build.ps1` → 0 error。
Run: `dist\FirpeCleaner64.exe` → 确认新按钮「清理残留启动项」可见、中文正常、点击弹出清单/降级框、不影响原「清除」按钮与列表。
Run: `dist\FirpeCleaner64.exe -lvtest` → 原 7 列 dump 行为不变（回归）。

- [ ] **Step 7: Commit**

```bash
git commit -m "feat(firpe-cleaner): GUI 集成（清理残留启动项按钮+清盘后自动触发+-ueficlean）"
```

---

### Task 6: 文档同步 + 版本递增 + 发布包

**Files:**
- Modify: `firpe-cleaner-native/dist/README.txt`（或 `README` 等同位文件）
- Modify: `firpe-cleaner-native/docs/产品文档/04_用户手册.md`、`03_技术白皮书.md`、`00_要素字典.md`（及 operation-manual 等价文档）
- Create: `firpe-cleaner-native/dist/FirpeCleaner-Native-v23.zip`

**Interfaces:**
- Consumes: Task 5 完成的两 exe
- Produces: v23 发布包 + 同步后的文档

- [ ] **Step 1: 文档同步**

按项目约定更新：
- 用户手册：新增按钮「清理残留启动项」用法 + 降级指引（进 BIOS 手动删）；
- 技术白皮书：固件变量 `Boot####`/`BootOrder`/`EFI_LOAD_OPTION` 原理 + 5 步流程 + 安全策略；
- 要素字典：新增 CLI 开关 `-uefitest`/`-ueficlean` 与新增 UI 要素（按钮/弹窗）。
- `dist/README.txt`：新增开关与按钮说明。

- [ ] **Step 2: 递增版本号并打包**

按现有打包约定（参照 v22 目录/压缩结构）生成 `FirpeCleaner-Native-v23.zip`（含两 exe + `drivers/` + `README.txt`）。版本号递增到 v23。

- [ ] **Step 3: 交付记录**

在 `docs/superpowers/notes/` 写交付记录（本次改动清单 / 验证结果 / 现场实测待办）。

- [ ] **Step 4: Commit**

```bash
git commit -m "docs(firpe-cleaner): 文档同步 + v23 发布包（清理残留启动项）"
```

---

## Self-Review

**Spec coverage:** 需求边界 4 项全覆盖——仅 UEFI(Task1)、只清无效项(Task3/4)、清盘后自动+独立入口(Task5)、安全兜底/降级(Task4/5)。技术方案 5 步：探测提权(Task1)、枚举(Task1/2)、判定(Task3)、删除+BootOrder+回读(Task4)、降级(Task4)。涉及文件（新增 uefi_clean.c/.h、改 main.c/build.ps1/文档）全覆盖。✓
**Step scan:** 每步一个可检查动作（写断言→实现→构建→运行→commit）。✓
**Type consistency:** `UefiBootEntry`/`UefiCleanResult`/`ParseLoadOption`/`UefiScanEntries`/`UefiCleanupInvalid` 跨 Task 命名一致。✓
**Review Focus:** 6 项均有对应实现或自检兜底（不误删→判定门槛；降级→Task4 Step3；回读→Task4 Step1；BootOrder→Task4 Step2；只读自检安全→Task1/4；不碰盘→Task3/4 无写操作）。✓
**Proportion:** 计划规模与 spec 匹配（6 Task ≈ 5 步流程 + GUI + 文档）。✓

> **执行方式：** Subagent-driven development（每 Task 由独立 subagent 实现、由新 reviewer 复查后进入下一个，结尾整支复查）。关键不确定项「PE 内能否写固件 NVRAM」需**用户现场实测**（本机开发仅验证只读枚举与合成样例）。
