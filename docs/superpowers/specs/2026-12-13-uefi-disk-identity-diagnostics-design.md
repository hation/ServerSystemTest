# v31 设计：① 物理盘身份诊断　② 强制删除开关（备份后删除，可完全恢复）

日期：2026-12-13
状态：已批准（用户 2026-12-13 批准「按此实现」；同日后追加②「强制删除开关」并要求「补充到本次的设计里，也一起实现」）
关联：V30《麒麟/Linux 系统存在性可靠判定》`2026-12-13-uefi-kylin-reliable-system-detect-design.md`
影响文件：`firpe-cleaner-native/src/uefi_clean.c`、`firpe-cleaner-native/src/build.ps1`（仅定位修正）、`firpe-cleaner-native/src/main.c`（② 强制删除开关）、`firpe-cleaner-native/dist/README.txt`

> 本文档含两部分：**① 物理盘身份诊断**（§1–§7，已实现前评审通过）与 **② 强制删除开关**（§8，用户后追加，本次一并实现）。

## 1. 背景与问题

目标机反馈「麒麟引导分区仍不可删」。核对 V30 的 `-uefitest` 日志后确认：工具读到的是**真实文件系统内容**（`FsSig[4] xfs=1`、`FsSig[5] lvm2=1`，`read=ok empty=0`），且两条麒麟启动项的 `\EFI\kylin\shimx64.efi`/`grubx64.efi` 均 `exists`——并非误判。

但日志显示 **全部 6 个 GPT 分区都报在 `disk=1`**（ESP+MSR+Windows+Recovery 与 linuxfs+linuxlvm 同盘），与用户「Win 一块盘、麒麟一块盘且麒麟盘已清空」的描述冲突。现有 `-uefitest` 日志无法排除这一冲突，因为：

- 只有 GPT 分区行带盘号（`GptPart[i]: disk=N`），**没有任何「每块物理盘的型号/容量/分区样式/分区数」信息**，无法把 `disk=N` 对应到具体物理盘；
- MBR 磁盘只打印签名（`MbrSig[i]: sig=…`），**不带盘号**，无法定位签名属于哪块盘。

## 2. 目标

在 `-uefitest` 输出中新增「物理盘身份」清单，使每块可见物理盘可被唯一识别：

- 盘号 ↔ 型号 / 序列号 / 容量 / 总线类型 / 可移动标志 / 分区样式(GPT|MBR|RAW) / 分区数 / MBR 签名 / 该盘内 Linux(linuxfs+linuxlvm) 分区数；
- 现有 `GptPart[i]:`、`FsSig[i]:` 行追加所属盘型号 `model="…"`，把「Linux 分区」直接绑到具体物理盘。

**只新增诊断输出，不改任何判定/删除逻辑。**

## 3. 非目标

- 不改麒麟/Linux 系统存在性判定、不改可删性判定表的**默认**结论（强制删除仅由用户在勾选对话框显式开启，见 §8）；
- 不写任何分区/固件（除 §8 强制删除复用现有删除链路外）；① 部分保持纯只读；
- ① 部分不改 GUI、不改清理流程。

## 4. 设计

### 4.1 新增（仅诊断，全部在 `uefi_clean.c`）

1. 纯格式化函数（便于自检断言，无副作用）：
   `static int FormatDiskInfoLine(char* out,int cap,int drv,const char* model,const char* serial,unsigned long long sizeBytes,int removable,int bus,const char* style,int parts,unsigned int mbrSig,int linuxParts);`
   输出单行 `DiskInfo[...]:`（格式见 4.2），返回写入字符数。

2. 物理盘扫描（只读）：
   `static void DumpPhysicalDiskIdentities(FILE* f);`
   遍历 `\\.\PhysicalDrive0..127`：
   - `CreateFileA` 失败：`ERROR_FILE_NOT_FOUND`/`ERROR_PATH_NOT_FOUND` → 跳过（该盘号不存在）；其它错误 → 打印 `DiskInfo[drv]: open_failed err=<N>` 后继续。
   - 打开成功：
     - 型号/序列号/可移动/总线：`IOCTL_STORAGE_QUERY_PROPERTY`（`StorageDeviceProperty`，`PropertyStandardQuery`），输出缓冲 1024B；**按真实 SDK 偏移解析原始缓冲**（`RemovableMedia@10`、`VendorIdOffset@12`、`ProductIdOffset@16`、`SerialNumberOffset@24`、`BusType@28`），并做边界校验（偏移 `< Size` 且 `< bufLen`）；`model="VENDOR PRODUCT"`（各自去尾空格后拼接）。
     - 容量：`IOCTL_DISK_GET_DRIVE_GEOMETRY_EX` → `DISK_GEOMETRY_EX.DiskSize`。
     - 样式/分区数/MBR 签名：`IOCTL_DISK_GET_DRIVE_LAYOUT_EX`（`PARTITION_STYLE`：GPT / MBR / RAW）。
     - `linuxParts`：统计 `g_exGptParts` 中 `Disk==drv` 且类型为 linuxfs/linuxlvm 的条数。
     - 打印一行；把 `model` 存入 `static char g_diskModel[128][40]`。
   - 所有原始读 4096 字节对齐规则不涉及（本函数只用 IOCTL，不做原始扇区读）。

3. 关联行：现有 `GptPart[i]:` 与 `FsSig[i]:` 行末尾追加 ` model="…"`（取 `g_diskModel[disk]`；为空时输出 `model=""`）。

### 4.2 输出格式（纯 ASCII）

```
DiskInfo[0]: model="SEAGATE ST1200MM0009" serial="Z4A1XXXX" size=1200243695616B(1117.9GiB) bus=11 removable=0 style=GPT parts=6 mbrsig=0x00000000 linuxparts=2
DiskInfo[2]: model="ASolid USB" serial="01234567" size=15504965632B(14.4GiB) bus=7 removable=1 style=MBR parts=1 mbrsig=0x348282B7 linuxparts=0
GptPart[4]: disk=1 model="SEAGATE ST1200MM0009" start=536869863424 kind=linuxfs type=0FC63DAF-8483-4772-8E79-3D69D8477DE4
```

（`size` 同时给出字节与 GiB；`mbrsig` 为 MBR 磁盘签名，GPT/RAW 时输出 `0x00000000`。）

### 4.3 调用点

在 `RunUefiSelfTest` 的「真实数据」区、打印 `VisibleDisks=…` 之后、`Real GPT partitions` 之前调用 `DumpPhysicalDiskIdentities(f)`，以保证 `g_diskModel` 在打印 `GptPart`/`FsSig` 行前已填好。合成断言区（会重置 `g_exGptParts`）之前执行。

### 4.4 构建脚本定位修正（支撑改动）

`build.ps1` 现把 `$root` 硬编码为**主检出**绝对路径，导致从 worktree 运行时会编译到别处的源码。改为 `$root = $PSScriptRoot`（脚本所在目录），使 `build.ps1` 在任意检出内自洽。`$tcc` 绝对路径保持不变。

## 5. 自检与验证

- 保留既有合成断言：`fsig_synth_allok` / `classify_synth_allok` / `verdict_synth_allok`。
- 新增 `diskinfo_synth_allok`：用固定输入调用 `FormatDiskInfoLine`，断言输出包含正确的 `model="…"`、`style=…`、`linuxparts=N`、`size=…`，并写入 `-uefitest` 文件。
- 构建绿（x86/x64 均通过）。
- 本机 `-uefitest` 输出出现 `DiskInfo[` 行，且既有断言仍全绿。

## 6. 版本与交付

- `dist/README.txt` 首行 `v30 → v31`，新增 v31 变更说明（含 ① 物理盘身份诊断 与 ② 勾选对话框「强制删除」开关：先备份后删除、可经“恢复备份”完全还原）。
- 产出 `dist/FirpeCleaner-Native-v31.zip`（布局与 v30 一致：`FirpeCleaner32.exe`、`FirpeCleaner64.exe`、`README.txt`、`drivers\ps3stor.*`）。
- 目标机重跑：把 v31 包放到 U 盘 → FirPE 内运行 `FirpeCleaner64.exe -uefitest` → 取回 `uefi-test.txt`，据 `DiskInfo[*]` 判定 Linux 分区究竟落在哪块物理盘、该盘型号为何。

## 7. 风险与回退

- `STORAGE_DEVICE_DESCRIPTOR` 字段偏移：`patches.h` 版本可能缺 `ProductRevisionOffset`，故**一律按真实 SDK 偏移解析原始缓冲**，不依赖结构体字段名。
- `DISK_GEOMETRY_EX` 结构可用性：编译验证；若不可用，退化为 `IOCTL_DISK_GET_DRIVE_GEOMETRY` 由 C×H×S×B 计算容量。
- 64KB 静态布局缓冲仅诊断路径使用，不影响生产路径。
- 回退：本改动纯增诊断输出，删除新函数与调用即可完全回退，判定逻辑零改动。

---

## 8. ② 强制删除开关（备份后删除，可完全恢复）

### 8.1 背景与目标

真实场景中：麒麟系统已迁走/清除，但其 `\EFI\kylin\*.efi` 仍留在**与 Windows 共用的 ESP** 上，且（据日志）Linux 分区仍有真实文件系统内容 → 工具按保守策略判 `kylin_has_system` 而**禁删**。用户需要：在勾选对话框里**显式开启「强制删除」**后能删除这些被保护项，且过程必须**先备份再删除，保证可完全恢复**。

### 8.2 复用现状（不改）

「先备份再删除、可完全恢复」的链路**已经存在**，② 只需打通 GUI 勾选层：

- 备份编排：`main.c` `ExecuteBootDeletion` —— 二次确认 → `BackupCreate`（建 `<exe>\backup\bak-YYYYMMDD-HHMMSS\`）→ 逐条读回 `Boot####` 原始字节 + `BootOrder` 落盘（`BackupSnapshotBootVars`）→ `UefiCleanupBootNums` 删固件变量 → 移 ESP `EFI\kylin` 文件入备份区 → `BackupFinalize` 写清单。
- 恢复：恢复对话框 → `BackupList` → `BackupRestore`（回调 `UefiRestoreBootVar`/`UefiRestoreBootOrder` 写回 + 文件回拷）。
- `UefiCleanupBootNums(out,nums,count)` 已是「按显式编号删除、**不重判 Verdict**」的强删原语。

→ **不改 `uefi_clean.c` 的删除/恢复/判定逻辑**；②只改 `main.c` 勾选对话框与删除确认。

### 8.3 设计（全部在 `src/main.c`）

1. 勾选对话框（`BootPickerProc` WM_CREATE）新增复选框「强制删除（忽略“检测到系统”保护）」（`BS_AUTOCHECKBOX`），默认**未勾选**；控件用新增 `IDD_PICKER_FORCE` 标识。
2. 统一「行可勾选」判定，抽成 helper（“强制”开关状态用文件级 `static int g_pickerForce;`，对话框 WM_CREATE 置 0）：
   ```c
   static int picker_row_selectable(int row)   /* 行越界→0 */
   {
       UefiBootEntry* e = &g_uefiResult.Entries[row];
       if (e->Deletable) return 1;
       return (g_pickerForce && !e->IsBootCurrent);   /* 强制仅解锁“非当前引导项” */
   }
   ```
   - **BootCurrent 始终硬保护**（即使开启强制也不可勾选）。
3. 应用到三处：行初始化（现 `if (!e->Deletable)` 隐藏勾选框一段）、`LVN_ITEMCHANGING` 放行条件（现 `Entries[row].Deletable`）、以及开关切换刷新。
4. 强制开启时，对「被强制解锁」的行（`!Deletable && picker_row_selectable`）在判定列文本前加前缀「【强制】」；关闭时还原为 `verdict_text(e)`。切换开关**只刷新**勾选框可见性/勾选态与判定列文本，**不重建列表**；对变为不可勾的行清除其勾选态。
5. 汇总行随开关刷新（重算“可勾选/可删除 N 项”文本）。
6. 「删除勾选」收集逻辑不变（收集全部勾选态行）。
7. `ExecuteBootDeletion` 增强确认：原二次确认（默认否）通过后，若所选含任一 `Deletable==0` 的项，再弹一次**更强**的强制确认——
   「强制删除：所选包含被系统保护的项目，删除后对应操作系统可能无法启动；本操作已先备份，可用“恢复备份”完全还原。确认强制删除？」
   （`MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2`，默认否）；未确认则中止、不备份不删除。
8. 备份/删除/恢复链路完全复用 §8.2：强制删除同样先落 `Boot####`/`BootOrder` 快照 + 麒麟 ESP 文件，故**可完全恢复**。

### 8.4 非目标 / 边界

- **不提供 CLI 强制删除**（CLI 无备份编排，为守住「备份后再删除」原则）。
- **BootCurrent 不可强制删除**。
- 不改 `UefiClassifyEntries`/`VerdictEntry` 的默认结论（`Deletable` 字段本身不变；“强制”只发生在 GUI 选择层）。

### 8.5 验证

- 构建绿（x86/x64）。
- `-lvtest`（GUI 数据链路验证）仍通过。
- 人工验证：开启强制后，原本禁删的 `kylin_has_system` 行出现勾选框；关闭后勾选框消失；`BootCurrent` 行**始终无勾选框**。
- 删除确认回归：所选不含禁删行 → 只出现原二次确认；所选含禁删行 → 追加强制确认（默认否）。

---

## 9. 备份位置对齐 FirPE 约定（v32）

### 9.1 背景

FirPE 官方把工具产生的内容放在 U 盘的 `X:\FirPE\` 根下——日志写入 `X:\FirPE\Log`、驱动注入 `X:\FirPE\Drivers`（均经 `FindFirpeSubDir("Log"/"Drivers", …)` 扫盘定位）。而备份区原在 `<exe 所在目录>\backup`：既不与 Log/Drivers 同根，又依赖 exe 所在目录（U 盘数据分区）可写，一旦用户把 exe 放在只读环境或与其它工具混放，备份位置就与 FirPE 约定不一致。

### 9.2 方案

复用同一套盘符扫描定位逻辑，并保持“扫盘失败仍可用”：

- `backup.c` 内新增静态取根函数 `backup_root(char* out, int cap)`：
  先调 `FindFirpeSubDir("Backup", out, cap)`，成功（返回 1 且 `out[0] != '\0'`）时 out 已是 `X:\FirPE\Backup` 绝对路径，直接返回；
  失败则回退到原逻辑：保留为独立静态辅助函数 `exe_dir_backup_root`（`GetModuleFileNameA` → 去文件名 → 拼宏 `BACKUP_ROOT`（值仍为 `"backup"`，现仅作回退目录名））。
- `manifest_path`（`BackupList` 经它间接取根）、`bak_log_err`、`BackupCreate`、`BackupFinalize`、`BackupRestore`、`BackupDelete` 中所有原 `exe_backup_root(...)` 调用改为 `backup_root(...)`（共 6 处调用点）。
- 保证契约不变：out 始终非空、始终为绝对路径或至少 `BACKUP_ROOT`，不引入空串。

### 9.3 影响文件

- `firpe-cleaner-native/src/backup.c`：新增 `#include "driver.h"`；新增 `exe_dir_backup_root` 与 `backup_root`；6 处调用点改名；更新头部“路径约定”与相关函数注释。
- `firpe-cleaner-native/src/backup.h`：更新描述备份路径的文档注释；`#define BACKUP_ROOT "backup"` 保留不动（现为回退目录名）。
- `firpe-cleaner-native/dist/README.txt`：首行 `v31 → v32`，新增 v32 变更说明。

### 9.4 恢复自动跟随，无需迁移

备份内容的文件名/清单格式（`manifest.txt`、`bak-YYYYMMDD-HHMMSS\`）均未变；创建、列举、恢复、删除各流程**统一经 `backup_root` 取根**，因此恢复与删除会自动跟随同一根目录，无需做任何旧备份迁移（当时尚无既有备份）。此改动仅涉及“备份根路径解析”，不动任何判定/删除/恢复业务逻辑。

### 9.5 验证

- 构建绿（x86/x64）。
- `-uefitest` 退出码 0，`DiskInfo[` 行仍在，`diskinfo_synth_allok=1` / `fsig_synth_allok=1` / `classify_synth_allok=1` / `verdict_synth_allok=1` 全绿。
- `-lvtest` 退出码 0。

---

## 10. 备份完整性加固（v32 补强）

### 10.1 背景

对 v32 的「备份→删除→恢复」链路做专项审查，发现四处异常路径会破坏「先备份后删除、可完全恢复」的硬保证：

- 快照缓冲过小：`ExecuteBootDeletion` 中 `raws[64][256]` 仅 256 字节，而删除器 `UefiCleanupBootNums` 回读用 2048 字节。长度在 256~2048 字节之间的 `Boot####` 会「快照读失败被跳过、但随后仍被删除」，导致该条无法恢复。
- 快照读失败不阻断：原实现「读失败即跳过」，不区分「变量本就存在却读不出」与「变量本就不存在」，前者被删后无备份。
- 异常路径清备份：固件删除「部分成功」（`DeletedCount>0` 且 `FailedCount>0`/`Degraded`）或「固件已删成功但 ESP 文件拷贝失败」时，原实现 `delete_dir_tree(bakDir)` 会连同已删项的备份一并删除，使其永久不可恢复。
- BootOrder 快照读失败不阻断：`BootOrder` 读失败时仅置 `bootOrder=NULL`（不落 `bootorder.bin`）。删除会从 `BootOrder` 移除被删编号、恢复时靠 `bootorder.bin` 写回，快照缺失即「已删项无法完整还原」。

### 10.2 改动（全部在 `src/main.c` 的 `ExecuteBootDeletion`）

1. 快照缓冲 `raws[64][256]` → `raws[64][2048]`，与删除器回读缓冲一致，保证「凡可被删除的条目都可被快照」。
2. 快照循环按错误码区分：`UefiReadFwVar` 返回 `-(int)ERROR_FILE_NOT_FOUND`/`-(int)ERROR_INVALID_PARAMETER` 判为「变量本就不存在」（删除阶段同样跳过，不计失败）；其它负值置 `snapFailed=1`。若 `snapFailed`，在动固件之前中止（`delete_dir_tree(bakDir)` + 提示 + return）。
3. 固件删除非全成功分支按 `DeletedCount` 分流：`>0` 时调用 `BackupFinalize(bakDir, espGuid, nums, nsel, 0)` 写清单并**保留备份**（提示附备份路径），使已删项可经「恢复备份…」还原；`==0` 时仍清 `bakDir`。
4. ESP 文件拷贝失败分支（此时固件已删成功）不再清 `bakDir`，改为 `BackupFinalize(..., 0)` 保留备份 + 提示；原 ESP 文件仍在。
5. `BootOrder` 快照读失败按错误码区分：`-(int)ERROR_FILE_NOT_FOUND`/`-(int)ERROR_INVALID_PARAMETER` 判为「本就不存在」（无顺序可恢复，跳过）；其它负值置 `snapFailed=1`，与 `Boot####` 同规则在动固件前中止。
6. manifest 写入失败的人工恢复提示：三处写清单失败分支（部分删除保留、ESP 拷贝失败保留、正常收尾）统一以 `CN_MANIFEST_FAILED` 中文提示备份目录路径，说明该备份未登记进恢复列表、需保留目录并人工恢复；分支 1/2 用 `manFailed` 标志在保底消息中追加该提示。

不改任何判定逻辑与正常成功路径。

### 10.3 影响文件

- `firpe-cleaner-native/src/main.c`（仅 `ExecuteBootDeletion`）。
- `firpe-cleaner-native/dist/README.txt`（v32 变更清单补充）。

### 10.4 验证

- 构建绿（x86/x64）。
- `-uefitest` 退出码 0 且 `fsig_synth_allok=1`/`classify_synth_allok=1`/`verdict_synth_allok=1`/`diskinfo_synth_allok=1` 全绿；`-lvtest` 退出码 0。
- 恢复一致性：异常路径写入的清单行与正常路径同函数、同格式，`hasFiles=0` 可经「恢复备份…」列出并恢复固件变量。

---

## 11. 识别 ERROR_ENVVAR_NOT_FOUND(203) 为「变量不存在」（v34）

### 11.1 背景与根因

目标机强制删除 `Boot000B`/`Boot000C` 时日志出现：

```
U5 del Boot000B failed: still present err1=0 err2=203 rd=203 got=-203
U5 delete Boot000B failed: write/verify failed (raw=203)
```

在 UEFI 固件下，对**不存在**的固件变量，Windows 的 `GetFirmwareEnvironmentVariableA`/`SetFirmwareEnvironmentVariableA` 返回错误码 **203 = `ERROR_ENVVAR_NOT_FOUND`**（即 UEFI 规范 `EFI_NOT_FOUND`「要更新/删除的变量不存在」）。但现有代码只把 `ERROR_FILE_NOT_FOUND(2)`/`ERROR_INVALID_PARAMETER(87)` 当作「本就不存在」，**未包含 203**。

后果链：策略1 `SetFirmwareEnvironmentVariableExA` 已成功删除（`err1=0`）→ 回读返回 203（变量确已消失）→ 代码误判「仍存在」→ 继续策略2（对已不存在的变量删，固件返回 203）→ 最终误报失败 `(raw=203)`、`DeleteBootVar` 返回 `-203` → 上层记为「0 删除」→ 走「none deleted」分支**删除备份目录**。即：变量其实已删除，备份却被丢弃，违反「先备份、后删除、可完全恢复」。

### 11.2 改动

1. **新增错误码常量**：`patches.h` 在既有 `ERROR_FILE_NOT_FOUND`/`ERROR_INVALID_PARAMETER` 附近新增 `#ifndef ERROR_ENVVAR_NOT_FOUND / #define ERROR_ENVVAR_NOT_FOUND 203 / #endif`（TCC 头可能未定义）。
2. **单一判定源 `UefiVarAbsent(int negErr)`**（实现于 `uefi_clean.c`、声明于 `uefi_clean.h`）：`negErr<0` 时其绝对值 ∈{2,87,203} 返回 1，否则 0（`negErr>=0` 返回 0）。所有「本就不存在」判定统一改调它，避免以后再漏改某处。
3. **受影响的 6 处判定**（全部由内联错误码比较改为 `UefiVarAbsent(...)`）：
   - `uefi_clean.c` `DeleteBootVar` 初次读取处（`rd<0` 分支）；
   - `DeleteBootVar` 策略1后回读处（判断由 `got<=0` 改为 `got<0` 时判定，`got==0` 不算 absent）；
   - `DeleteBootVar` 策略2后回读处（同上）；
   - `UefiCleanupBootNums` 预读处（`rv<0` 分支）；
   - `main.c` 备份快照 `Boot####` 处；
   - `main.c` 备份快照 `BootOrder` 处。
4. **ErrText** 新增 `case ERROR_ENVVAR_NOT_FOUND: return "ERROR_ENVVAR_NOT_FOUND";`（防御性，便于日志可读；值 203 不与其他 case 重复）。

### 11.3 对备份保留策略的修复

删除被正确判为成功后，`DeleteBootVar` 返回 0、上层 `DeletedCount>0`，不再误入「none deleted」分支，因此**刚生成的备份目录得以保留**，「先备份、后删除、可完全恢复」的硬保证恢复成立。

### 11.4 语义不变式（复核）

- `DeleteBootVar` 仅在「确认不存在」（初次读取即不存在，或删除后回读得到 `UefiVarAbsent`）时返回 0；
- 权限类错误（`ERROR_PRIVILEGE_NOT_HELD`/`ERROR_ACCESS_DENIED`）优先暴露，转降级路径不变；
- 回读后仍能读到（`got>0`）才判失败；`got==0` 仍按「无法确认」处理（不算 absent）。

### 11.5 影响文件与验证

- `firpe-cleaner-native/src/patches.h`、`uefi_clean.c`、`uefi_clean.h`、`main.c`；`firpe-cleaner-native/dist/README.txt`（首行 v33→v34，新增 v34 变更段，纯 ASCII）。
- 验证：`build.ps1` 以 `== Build OK ==` 结束；`-uefitest`/`-lvtest` 退出码 0，`fsig_synth_allok=1`/`classify_synth_allok=1`/`diskinfo_synth_allok=1`/`verdict_synth_allok=1` 全绿。
- 交付：`dist/FirpeCleaner-Native-v34.zip`（10 条目，布局同 v33）。

## 12. 删除路径合规加固 + ESP .efi 只读枚举（v35）

### 12.1 背景（v33 目标机实测）

某次 run 实际删除了 `Boot000B/000C`（日志 `err1=0 err2=203`），但当时未识别 203 → 记为删除失败 → `DeletedCount==0` → `main.c` 步骤5 走 else 分支**删除了半成品备份目录**。固件变量已不可逆删除，但备份被误删。v34 已修主因（203 识别为「变量不存在」）；v35 做二层加固并新增只读诊断。

### 12.2 改动 A：删除路径「曾写过即保备份」

- `UefiCleanResult` 新增 `int WriteAttempted;`（1=删除流程中至少对固件发起过一次写尝试）。
- `UefiCleanupBootNums`：删除循环前 `out->WriteAttempted = 0;`；`DeleteBootVar` 调用前 `out->WriteAttempted = 1;`（`DeleteBootVar` 内部才会真正发起 `SetFwVarEx/SetFwVar` 写尝试）。只读路径（`UefiScanEntries` 的 `memset`、`RunUefiSelfTest`）保持 0。
- `main.c` `ExecuteBootDeletion` 步骤5 分三分支：`DeletedCount>0` → 保留备份 + `BackupFinalize`；`!WriteAttempted` → 删半成品备份（原行为）；`else`（曾写但一条都未确认）→ **保留备份** + `BackupFinalize` + 新中文文案 `CN_WRITE_UNCONFIRMED`。
- 语义不变式：**任何曾发起固件写的路径都不会删备份；仅在「一条未删且从未写过」时才删备份**（宁多留备份，不误删）。

### 12.3 改动 B：ESP `.efi` 只读枚举（诊断）

- `uefi_clean.c` 新增 `static void EspWalkEfi(...)`（`FindFirstFileA/FindNextFileA/FindClose` 递归，深度上限 16，跳过 `.`/`..`，64 位大小）与 `static void DumpEspEfiFiles(FILE*)`（遍历 `g_exGptParts`，`gpt_kind_name=="esp"` 时经 `FindPartitionVolByGuid` 取卷路径）。
- `RunUefiSelfTest` 在真实 GPT 枚举段之后、合成断言段重填 `g_exGptParts` 之前，输出新段 `== ESP EFI files (read-only) ==`，逐行 `EspEfiVol:` / `EspEfi[i]: path=... size=...`，并 `AppendLog` 一条纯 ASCII 摘要（`U1 esp efi files: N ...`）。
- **纯只读**：不调用任何固件写 API、不写盘/删文件；不参与判定/删除。

### 12.4 影响文件与验证

- `firpe-cleaner-native/src/uefi_clean.h`、`uefi_clean.c`、`main.c`（仅上述改动）。
- 验证：`build.ps1` 以 `== Build OK ==` 结束；`-uefitest`/`-lvtest` 退出码 0，四个 `*_synth_allok=1`；`dist/uefi-test.txt` 出现 `== ESP EFI files (read-only) ==` 段且能列出 `EFI\Microsoft\Boot\bootmgfw.efi` 等。
- 尚未提交（按用户要求）。

## 13. 无启动项时备份+清理 ESP 麒麟引导文件（v36）

### 13.1 背景与问题

v33 已把麒麟 NVRAM 启动项 `Boot000B/000C` 真删（写固件、不可逆、无备份）。用户在新版本中发现工具里**已无麒麟启动项可勾选**，但 BIOS/UEFI 启动菜单**仍显示 kylin**——原因是固件在无对应 NVRAM 项时**从 ESP 文件枚举**（`EFI\kylin\...` 仍在）。现有 `ExecuteBootDeletion` 步骤6 仅当勾选项含麒麟族（`hasKylin`）时才移/删 ESP 文件；无可勾选项 ⇒ ESP 麒麟文件永不清理。**缺口**：无 NVRAM 启动项时缺乏「清理 ESP 麒麟引导文件」的能力。

### 13.2 目标 / 非目标

- 目标：新增**独立 GUI 入口**：扫描 ESP → 定位含 `EFI\kylin` 的 ESP → 二次确认 → **先备份（写 manifest，可恢复）→ 再删 ESP 文件**。
- 非目标：不重建/不恢复启动项；不改动既有 `ExecuteBootDeletion` 与无效启动项清理链路；不删麒麟 linux 分区（仅删 ESP 上引导文件）；不动 Windows 引导文件。

### 13.3 设计

- **13.3.1 只读定位**（`uefi_clean.c`/`.h`）：`int EspFindKylinVols(char vols[][MAX_PATH], unsigned char guids[][16], int* counts, int max)` —— 遍历 `g_exGptParts` 的 ESP 分区（`gpt_kind_name(...)=="esp"`），`FindPartitionVolByGuid` 取卷路径，`GetFileAttributesA("<vol>EFI\\kylin")` 判目录，命中则回填卷路径/分区 GUID/文件数（新增 `static CountTreeFiles` 递归计数）。**纯只读**。
- **13.3.2 自证**（`RunUefiSelfTest`）：在 `== ESP EFI files (read-only) ==` 段后、合成断言段（会重置 `g_exGptParts`）前打印 `== ESP kylin files (read-only) ==`，逐条 `EspKylin[i]: vol=... files=N`（无则 `EspKylin: none`）。纯只读。
- **13.3.3 GUI 入口**（`main.c`）：新增按钮「清理麒麟引导文件」（`IDC_ESPKYLIN` + `g_espKylinBtn`）与消息 `WM_APP_ESPKYLIN_DONE`；`StartEspKylinClean`（`g_uefiBusy`/`g_cleaning` 防重入）→ `WorkerEspKylin`（`UefiScanEntries` 只读枚举）→ `OnEspKylinDone` → `ExecuteEspKylinClean`。
- **13.3.4 备份→删除编排**（`ExecuteEspKylinClean`，主线程同步）：`EspFindKylinVols` 无命中 →「未发现」提示返回；有命中 → 二次确认（列 ESP 卷与文件数、说明仅删麒麟且可恢复）→ 逐 ESP：`BackupCreate` → `BackupCopyKylinFiles` → `BackupFinalize(hasfiles=1)` → **仅当以上全成功**才 `BackupRemoveKylinFiles`。任一失败即**跳过该卷不删**（宁漏不删）；`delete_dir_tree` 仅清半成品备份目录。**不写固件**（`nums=NULL,count=0`）。
- **13.3.5 恢复**：复用既有 `BackupRestore`/恢复对话框，无需改动（`hasfiles=1` + `EspGuid` 即可回拷 `bakDir\EFI\kylin`）。

### 13.4 不变式 / 边界

- 只碰 `<ESP>\EFI\kylin` 子树；Windows 引导零触碰。
- 备份不完整（创建/拷贝/manifest 失败）一律不删。
- 日志纯 ASCII；注释中文；不新增固件写路径。

### 13.5 影响文件与验证

- `firpe-cleaner-native/src/uefi_clean.h`、`uefi_clean.c`、`main.c`；`dist/README.txt`（→v36）、`dist\FirpeCleaner-Native-v36.zip`。
- 验证：`build.ps1` `== Build OK ==`；`-uefitest`/`-lvtest` 退出码 0、四个 `*_synth_allok=1`；`dist/uefi-test.txt` 出现 `== ESP kylin files (read-only) ==` 段。
- 尚未提交（按用户要求）。
