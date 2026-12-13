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
- `manifest_path`/`bak_log_err`，以及 `BackupCreate`/`BackupSnapshotBootVars`/`BackupFinalize`/`BackupList`/`BackupRestore`/`BackupDelete` 中所有原 `exe_backup_root(...)` 调用改为 `backup_root(...)`（共 6 处调用点）。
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
