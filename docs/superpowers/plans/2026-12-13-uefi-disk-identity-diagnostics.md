# 实施计划：-uefitest 增强「物理盘身份」诊断（v31）

关联设计（已批准）：`docs/superpowers/specs/2026-12-13-uefi-disk-identity-diagnostics-design.md`
工作分支：`feat/firpe-kylin-system-detect`（worktree：`.worktrees/firpe-kylin`）
执行方式：Subagent-driven development（每任务独立 implementer + 新 reviewer，结尾整支复查）。

## 目标

在 `-uefitest` 输出中新增每块物理盘的身份清单（盘号 ↔ 型号/序列号/容量/总线/可移动/样式/分区数/MBR 签名/该盘 Linux 分区数），并给现有 `GptPart[i]`/`FsSig[i]` 行追加 ` model="…"`，用于定位「Linux 分区究竟落在哪块物理盘」。**只增诊断输出，不改任何判定/删除逻辑；纯只读。**

## 技术栈与约束

- 纯 C + TCC 原生 Win32；cwd = `firpe-cleaner-native`。
- 构建：`powershell -ExecutionPolicy Bypass -File build.ps1`（同时出 x86/x64）。
- 自检：`.\dist\FirpeCleaner64.exe -uefitest` → 在 exe 同目录生成 `uefi-test.txt`。
- 硬约束：绝不写盘/固件；日志纯 ASCII；源码注释中文。
- 只动 `feat/firpe-kylin-system-detect` 分支的 worktree。**不得在主检出提交 firpe 改动。**

---

## Task 1：源码层（build.ps1 定位修正 + 诊断实现 + 断言）

### 1.1 `firpe-cleaner-native/build.ps1` 定位修正

- 将第 7 行 `$root = "C:\Users\ganxin01\...\ServerSystemTest\firpe-cleaner-native"` 改为 `$root = $PSScriptRoot`（脚本所在目录，使脚本在任意检出内自洽）。
- `$tcc` 绝对路径保持不变。

### 1.2 `firpe-cleaner-native/src/uefi_clean.c` 新增（仅诊断）

在文件级 static 区新增：

```c
/* 物理盘型号缓存（供 GptPart/FsSig 行追加 model="…"）；索引=盘号。 */
static char g_diskModel[128][40];
```

新增纯格式化函数（无副作用，便于断言）：

```c
static int FormatDiskInfoLine(char* out, int cap, int drv,
                              const char* model, const char* serial,
                              unsigned long long sizeBytes, int removable, int bus,
                              const char* style, int parts,
                              unsigned int mbrSig, int linuxParts);
```

- 输出单行：`DiskInfo[%d]: model="%s" serial="%s" size=%lluB(%.1fGiB) bus=%d removable=%d style=%s parts=%d mbrsig=0x%08X linuxparts=%d\n`
- `size` 同时给字节与 GiB（GiB = sizeBytes / 1073741824.0）。
- 返回写入字符数（`vsnprintf`/`snprintf` 到 out）。空参数容错：`model`/`serial`/`style` 为 NULL 时按空串输出。

新增物理盘扫描（只读）：

```c
static void DumpPhysicalDiskIdentities(FILE* f);
```

- 遍历 `\\.\PhysicalDrive0..127`：
  - `CreateFileA(GENERIC_READ, FILE_SHARE_READ|FILE_SHARE_WRITE, OPEN_EXISTING)`；失败再退 0 access 重试一次（与 `EnumerateExistingPartitions` 一致）。
  - 打开失败：`ERROR_FILE_NOT_FOUND`/`ERROR_PATH_NOT_FOUND` → 跳过（盘号不存在）；其它错误 → 打印 `DiskInfo[%d]: open_failed err=%lu\n` 并 `continue`。
  - 打开成功：
    - 型号/序列号/可移动/总线：`IOCTL_STORAGE_QUERY_PROPERTY`（`STORAGE_PROPERTY_QUERY{PropertyId=StorageDeviceProperty, QueryType=PropertyStandardQuery}`），输出缓冲 1024B。**按真实 SDK 偏移解析原始缓冲**：`Size@4`、`RemovableMedia@10`、`VendorIdOffset@12`、`ProductIdOffset@16`、`SerialNumberOffset@24`、`BusType@28`；每个偏移做边界校验（`offset != 0 && offset < Size && offset < bufLen`），字符串按 NUL 结尾并从偏移处截断到缓冲末尾、去尾空格（含 `\r\n`）。`model` = vendor 去尾空格 + `" "` + product 去尾空格（二者皆空时 `model=""`）。
    - 容量：`IOCTL_DISK_GET_DRIVE_GEOMETRY_EX` → `DISK_GEOMETRY_EX.DiskSize`（失败则 size=0）。
    - 样式/分区数/MBR 签名：`IOCTL_DISK_GET_DRIVE_LAYOUT_EX`（复用 64KB static 缓冲即可）。`PartitionStyle`：`PARTITION_STYLE_GPT`→"GPT"、`PARTITION_STYLE_MBR`→"MBR"、否则"RAW"；`parts=PartitionCount`；MBR 时 `mbrSig=Mbr.Signature`，否则 0。
    - `linuxParts`：统计 `g_exGptParts[0..g_exGptCount)` 中 `Disk==drv` 且 `gpt_kind_name(...)=="linuxfs"||"linuxlvm"` 的条数。
    - 调 `FormatDiskInfoLine` 拼行并 `fputs(out, f)`；把 `model` 存入 `g_diskModel[drv]`（`drv<128`）。
  - 仅用 IOCTL，不做原始扇区读，无对齐要求。
- 进入函数时把 `g_diskModel` 逐项置空串（`memset(g_diskModel, 0, sizeof(g_diskModel))`）。

### 1.3 调用点与关联行（`RunUefiSelfTest`）

- 在 `fprintf(f, "VisibleDisks=%d GptParts=%d MbrDisks=%d\n", ...)`（当前 L1173-1174）**之后**、`volfind_real` 段/`== Real GPT partitions ==` **之前**，插入：
  `DumpPhysicalDiskIdentities(f);`
  （必须早于合成断言段——该段会重置 `g_exGptParts`。）
- `GptPart[i]:` 行（当前 L1205-1208）格式串末尾追加 ` model="%s"`，实参 `g_diskModel[g_exGptParts[i].Disk]`。
- `FsSig[i]:` 行（当前 L1227-1233）格式串末尾追加 ` model="%s"`，实参 `g_diskModel[g_exGptParts[i].Disk]`。
- MbrSig 行不动（DiskInfo 已给每盘 mbrsig）。

### 1.4 新增自检断言 `diskinfo_synth_allok`

在合成断言段（`verdict_synth_allok` 附近）新增：用固定输入调用 `FormatDiskInfoLine`（如 drv=1、model="SEAGATE ST1200MM0009"、serial="Z4A1"、size=1200243695616、removable=0、bus=11、style="GPT"、parts=6、mbrSig=0、linuxParts=2），断言输出同时包含 `model="SEAGATE ST1200MM0009"`、`style=GPT`、`linuxparts=2`、`size=1200243695616B`。结果写 `fprintf(f, "diskinfo_synth_allok=%d\n", ok);`（ok=1）。

### 1.5 验证（Task 1 完成判据）

在 worktree 的 `firpe-cleaner-native` 内：

1. `powershell -ExecutionPolicy Bypass -File build.ps1` → x86/x64 均 `== Build OK ==`。
2. `.\dist\FirpeCleaner64.exe -uefitest` → exit 0。
3. 读 `dist\uefi-test.txt` 断言：
   - 出现 `DiskInfo[` 行（本机至少 1 行）；
   - `GptPart[` 行含 ` model="`；`FsSig[` 行含 ` model="`；
   - `fsig_synth_allok=1`、`classify_synth_allok=1`、`verdict_synth_allok=1`、`diskinfo_synth_allok=1`。

### 1.6 提交

`fix(uefitest): dump physical disk identity; make build.ps1 root-relative (v31 src)`

---

## Task 2：GUI 强制删除开关（`src/main.c`）

依据设计 §8。**只改 `src/main.c`；不改 `uefi_clean.c` 判定/删除/恢复逻辑**（备份→删除→恢复链路已存在并复用）。

### 2.1 新增中文文案常量（`CN_*` 区）

- `CN_FORCE_CHK`：`强制删除（忽略“检测到系统”保护）`
- `CN_FORCE_PREFIX`：`【强制】`
- `CN_FORCE_CONFIRM_HEAD`：`强制删除：所选包含被系统保护的项目，删除后对应操作系统可能无法启动；本操作已先备份，可用“恢复备份”完全还原。确认强制删除？`
- 新增控件 ID：`IDD_PICKER_FORCE`。

### 2.2 勾选对话框（`BootPickerProc`）

- 文件级 `static int g_pickerForce;`，WM_CREATE 置 0。
- 新增 helper（放在 BootPickerProc 之前）：
  `static int picker_row_selectable(int row)`：行越界→0；`Entries[row].Deletable`→1；否则 `g_pickerForce && !Entries[row].IsBootCurrent`。
- WM_CREATE：新增复选框控件「强制删除…」（`BS_AUTOCHECKBOX`，id=`IDD_PICKER_FORCE`），置于汇总行下方空位；行初始化处把 `if (!e->Deletable)` 改为用 `picker_row_selectable(i)`。
- WM_COMMAND：处理 `IDD_PICKER_FORCE` 的 `BN_CLICKED`/`BN_DOUBLECLICKED` → 读勾选态写 `g_pickerForce` → 刷新（见下）。
- 新增 `static void picker_refresh(HWND hwnd)`（或等价内联）：遍历所有行：
  - 若 `picker_row_selectable(i)`：显示勾选框（`LVM_SETITEMSTATE` 置 `LVIS_STATEIMAGEMASK` 为未勾选态，若原本可见则保留其勾选态）；判定列文本 = 该行 `!Deletable` 时加 `CN_FORCE_PREFIX` 前缀 + `verdict_text(e)`，否则 `verdict_text(e)`。
  - 否则：隐藏勾选框并清勾选态；判定列文本 = `verdict_text(e)`。
  - 重算汇总行文本（可勾选/可删除计数）。
- `LVN_ITEMCHANGING` 放行条件（现 `Entries[row].Deletable &&`）改用 `picker_row_selectable(row) &&`。
- 「删除勾选」收集逻辑不变。

### 2.3 `ExecuteBootDeletion` 增强确认

- 在原二次确认（`MB_DEFBUTTON2`，IDYES 才继续）之后，加：`for i: if (!sel[i]->Deletable) anyProtected=1;`；若 `anyProtected`，弹 `CN_FORCE_CONFIRM_HEAD`（`MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2`），非 IDYES → 中止（不备份不删除）。

### 2.4 验证（Task 2 完成判据）

1. 构建绿（`== Build OK ==` x86/x64）。
2. `.\dist\FirpeCleaner64.exe -lvtest` 通过（GUI 数据链路自检）。
3. 人工：开启「强制删除」后，`kylin_has_system` 行出现勾选框且判定列带「【强制】」；关闭后消失；`BootCurrent` 行始终无勾选框。（无法自动化则截图/日志佐证。）
4. 回归：勾选不含禁删项 → 仅原二次确认；勾选含禁删项 → 追加强制确认。

### 2.5 提交

`feat(gui): add force-delete switch in boot picker (backup-then-delete, restorable)`

---

## Task 3：交付层（README v31 + 构建 + zip）

### 3.1 `firpe-cleaner-native/dist/README.txt`

- 首行 `Firpe Cleaner (Native x86/x64) v30` → `v31`。
- 在 v30 变更段之前新增 `v31 changes` 段，两小节：
  - **disk identity diagnostics**：新增每块物理盘身份诊断（`DiskInfo[...]` 行：型号/序列号/容量/总线/可移动/样式/分区数/MBR 签名/Linux 分区数），并给 `GptPart`/`FsSig` 行追加 `model=`，用于把「Linux 分区」定位到具体物理盘；纯只读、不影响判定。
  - **force delete switch**：勾选对话框新增「强制删除（忽略“检测到系统”保护）」开关；开启后可删除被系统存在性保护的启动项（`BootCurrent` 仍硬保护）；**删除前自动备份 `Boot####`/`BootOrder` 与 ESP 麒麟文件，可用“恢复备份”完全还原**。

### 3.2 构建与打包

在 worktree 的 `firpe-cleaner-native` 内：

1. `powershell -ExecutionPolicy Bypass -File build.ps1` → 绿。
2. `.\dist\FirpeCleaner64.exe -uefitest` → 复验 `DiskInfo[` 存在且四个 `*_synth_allok=1`。
3. 打 `dist\FirpeCleaner-Native-v31.zip`，布局与 v30 一致：根含 `FirpeCleaner32.exe`、`FirpeCleaner64.exe`、`README.txt`、`drivers\ps3stor.*`。
4. 输出两 exe 与 zip 的 SHA256 供核对。

### 3.3 提交

`chore(firpe-cleaner): release v31 (disk identity diagnostics)`

---

## 验收 / 回退

- 验收：Task 1.5 / 2.2 全绿；判定逻辑零改动（`UefiClassifyEntries`/`VerdictEntry` 未动）。
- 回退：删除 `DumpPhysicalDiskIdentities`/`FormatDiskInfoLine`/`g_diskModel` 与 1.3 的调用/追加即可完全回退；`build.ps1` 单行改动可单独回退。
- 交付闭环：v31 zip → 目标机 `FirpeCleaner64.exe -uefitest` → 取回 `uefi-test.txt`，据 `DiskInfo[*]` 判定 Linux 分区落在哪块物理盘、该盘型号。

---

## Task 6（v32 补强）：备份完整性加固

- 实施：`main.c` `ExecuteBootDeletion` 三处改动（快照缓冲 2048；快照读失败区分并前置中止；部分删除 / ESP 拷贝失败时保留备份并写清单）。
- 复查：独立 reviewer 复查通过（GO）。
- 交付：`dist/README.txt` v32 变更补充；重建 `dist/FirpeCleaner-Native-v32.zip`。

---

## Task 7（v34）：识别 ERROR_ENVVAR_NOT_FOUND(203) 为「变量不存在」

依据设计 §11。目标机日志出现 `U5 delete Boot000B failed: write/verify failed (raw=203)`：UEFI 固件下对不存在的变量读写返回 203（`ERROR_ENVVAR_NOT_FOUND`＝`EFI_NOT_FOUND`），旧代码未识别，导致「删除其实成功」被误报失败并误删备份。

- 实施：
  1. `patches.h` 新增 `ERROR_ENVVAR_NOT_FOUND 203`；
  2. `uefi_clean.c`/`uefi_clean.h` 新增单一判定源 `int UefiVarAbsent(int negErr)`（`negErr<0` 且 `|-negErr|∈{2,87,203}` → 1）；
  3. 替换 6 处「本就不存在」内联判定为 `UefiVarAbsent(...)`：`DeleteBootVar` 初次读取、策略1后回读（`got<0` 判定）、策略2后回读（`got<0` 判定）、`UefiCleanupBootNums` 预读、`main.c` 快照 `Boot####`、`main.c` 快照 `BootOrder`；
  4. `ErrText` 新增 `case ERROR_ENVVAR_NOT_FOUND`。
- 不改判定/扫描/备份排序逻辑；不新增中文 UI 文案。
- 复查：独立 reviewer 复查「返回 0/负值语义、回读、权限优先」不变式仍成立。
- 交付：`dist/README.txt` 首行 v33→v34 + v34 变更段（纯 ASCII）；重建 `dist/FirpeCleaner-Native-v34.zip`（10 条目：两 exe + README + `drivers\ps3stor.*` 七件）。

---

## Task 8（v35）：删除路径合规加固（杜绝误删备份）+ ESP .efi 只读枚举

背景（v33 目标机实测）：10:22 run 实际删了 `Boot000B/000C`（日志 `err1=0 err2=203`），但 v33 未识别 203 → 记录为删除失败 → `DeletedCount==0` → `main.c` 步骤5 走 else 分支删除半成品备份目录 `bak-20261214-102350`。**固件变量已不可逆删除，但备份被误删**。v34 已修主因（203 识别为「不存在」）。本任务做二层加固，并新增只读诊断。

硬约束（沿用）：先备份后删除、可完全恢复；宁漏不删（误留备份可接受，误删备份不可接受）；只读诊断绝不写盘/固件；日志纯 ASCII；源码注释中文；**不提交**。

### 8A 删除路径合规加固（「曾写过即保备份」）

判据：**只要本次删除流程对固件发起过任何写尝试，即使最终 `DeletedCount==0`，也必须保留备份目录**（可能存在「其实已删但未确认」的情形）。

- 实施：
  1. `firpe-cleaner-native/src/uefi_clean.h`：`UefiCleanResult` 新增字段 `int WriteAttempted;`（1=删除流程中至少对固件发起过一次写尝试）。加中文注释说明其用于「曾写即保备份」判定。
  2. `firpe-cleaner-native/src/uefi_clean.c` `UefiCleanupBootNums`：逐条循环开始前 `out->WriteAttempted = 0;`；在调用 `rc = DeleteBootVar(name);` **之前**置 `out->WriteAttempted = 1;`（`DeleteBootVar` 内部会发起 `SetFwVarEx/SetFwVar` 写尝试；`RemoveFromBootOrder` 的写仅发生在 `rc==0` 分支，不影响 else 判定，但为完整性可在其写前同样置位，可选）。
  3. 确认只读路径（`UefiScanEntries`/`RunUefiSelfTest`）不会置位（`WriteAttempted` 保持默认 0）。
  4. `firpe-cleaner-native/src/main.c` `ExecuteBootDeletion` 步骤5 else 分支（当前约 L1655-1662）改为：
     - `if (!g_uefiResult.WriteAttempted)`：维持原行为——删半成品备份 + 原提示 + 日志 `backup dir removed (no write attempted)`。
     - `else`：**保留备份**，`BackupFinalize(bakDir, espGuid, nums, nsel, 0)`（失败置 `manFailed` 记日志），弹中文提示（新文案），日志 `backup kept (write attempted, none confirmed)`。
  5. 新增中文文案 `CN_WRITE_UNCONFIRMED`（GBK 字节转义，须用 .NET GBK 936 实测核对）：文案含义「已尝试写入固件但无法确认删除成功，为安全起见保留备份目录；请重启后核对，确认无需恢复再删除该目录」。
- 验证：构建绿；`FirpeCleaner64.exe -uefitest`、`-lvtest` 退出码 0；`WriteAttempted` 默认 0；只读路径不置位；diff 仅限上述文件与文案常量。
- 复查：独立 reviewer 复查「else 分支二义性（写未确认→保备份）」「只读路径不置位」「无新增未使用变量/不可达分支」。

### 8B ESP .efi 只读枚举（诊断）

目标：`-uefitest` 输出新增段落，递归列出各 ESP 分区下 `EFI\**\*.efi`（卷内相对路径 + 大小），并写 ASCII 日志摘要。**纯只读；不参与判定/删除；绝不写盘/固件。**

- 实施（`firpe-cleaner-native/src/uefi_clean.c`）：
  1. 新增文件级 ESP 类型 GUID 常量（`C12A7328-F81F-11D2-BA4B-00A0C93EC93B`，小端字节序，14 处比对与 `gpt_kind_name` 一致）。
  2. 新增 `static void DumpEspEfiFiles(FILE* f)`：
     - 遍历 `g_exGptParts[0..g_exGptCount)`；对 `TypeGuid==ESP` 的分区，用 `FindPartitionVolByGuid(g_exGptParts[i].Guid, volPath, ...)` 取 `\\?\Volume{GUID}\` 卷路径。
     - 递归遍历 `%sEFI\` 下所有子目录/文件（`FindFirstFileA`/`FindNextFileA`，跳过 `.`/`..`，目录递归，深度上限 16 防环），命中扩展名 `.efi`（大小写不敏感）则 `fprintf(f, "EspEfi[%d]: vol=%s path=%s size=%llu\n", ...)`；`path` 为相对卷根的路径（如 `EFI\Microsoft\Boot\bootmgfw.efi`）。
     - 无 ESP 分区 / 卷不可访问：输出 `EspEfi: none (no ESP) / not accessible` 行，不报错。
     - 统计条目数，`AppendLog` 一条纯 ASCII 摘要（如 `U1 esp efi files: %d`）。
  3. `RunUefiSelfTest` 在「Real GPT partitions」段之后、合成断言段（会重填 `g_exGptParts`）之前新增：
     ```c
     fprintf(f, "\n== ESP EFI files (read-only) ==\n");
     DumpEspEfiFiles(f);
     ```
  4. 不新增中文 UI 文案（仅诊断输出）。
- 验证：构建绿；`FirpeCleaner64.exe -uefitest` 退出码 0；`dist\uefi-test.txt` 出现 `== ESP EFI files (read-only) ==` 段，且存在 ESP 时出现 `EspEfi[` 行（应含 `EFI\Microsoft\Boot\bootmgfw.efi` 之类），无 ESP 时出现 none 行。
- 复查：独立 reviewer 复查「纯只读（无任何 SetFwVar/写盘调用）」「递归无越界/无环」「段落位置早于合成断言段」。

### 8C 文档与交付

- 更新本 plan 与本目录 spec（`docs/superpowers/specs/2026-12-13-uefi-disk-identity-diagnostics-design.md`）相应章节。
- `dist/README.txt` 首行 v34→v35 + v35 变更段（纯 ASCII）：`hardened: keep backup whenever a firmware write was attempted; added read-only ESP EFI file listing in -uefitest`。
- 重建 `dist/FirpeCleaner-Native-v35.zip`（10 条目，布局同 v34）。
- **不提交**（按用户要求）。

### 执行方式

Subagent-driven：8A 独立 implementer → 新 reviewer 复查 → 8B 独立 implementer → 新 reviewer 复查 → 结尾整支复查（8A+8B 全部未提交改动）。

---

## Task 9（v36）：无 NVRAM 启动项时备份 + 清理 ESP 麒麟引导文件

背景（用户目标机实测）：v33 已把 NVRAM 启动项 `Boot000B/000C` **真删**（写固件、不可逆）。但 BIOS/UEFI 启动菜单里**仍能看到 kylin**——因为固件在无对应 NVRAM 项时会**从 ESP 文件枚举**（`EFI\kylin\...` 仍在）。现有删除链路（`main.c` `ExecuteBootDeletion`）只在「勾选项含麒麟族（`hasKylin`）」时才移/删 ESP 文件；启动项已不存在 ⇒ 无可勾选项 ⇒ 步骤6 永不触发 ⇒ ESP 麒麟文件一直残留。v35 已加只读 ESP `.efi` 枚举可确认文件仍在。

目标：新增**独立 GUI 入口**，在**没有任何 NVRAM 启动项可勾选**时，也能：扫描 ESP → 定位麒麟引导目录 → 二次确认 → **先备份（写 manifest、可恢复）→ 再删 ESP 文件**。

硬约束（沿用）：先备份后删除、可完全恢复；**只碰 `EFI\kylin`，绝不碰 Windows 引导**；宁漏不删（备份不完整就不删）；日志纯 ASCII；源码注释中文；**不提交**。

### 9A 只读 ESP 麒麟定位（`firpe-cleaner-native/src/uefi_clean.c` + `uefi_clean.h`）

新增只读 helper（头文件加声明 + 中文注释；`MAX_PATH` 已由 `windows.h` 提供）：

```c
/* 只读：遍历 g_exGptParts 中的 ESP 分区，查找含 EFI\kylin 目录者。
 * 需先调用 UefiScanEntries 填充 g_exGptParts（否则返回 0）。
 * vols[i]=\\?\Volume{GUID}\ 卷路径（自带尾'\\'）；guids[i]=该分区 16B 分区 GUID；
 * counts[i]=EFI\kylin 子树内文件总数。返回匹配 ESP 数（0..max）。 */
int EspFindKylinVols(char vols[][MAX_PATH], unsigned char guids[][16],
                     int* counts, int max);
```

- 实现：遍历 `g_exGptParts[0..g_exGptCount)`；`gpt_kind_name(g_exGptParts[i].TypeGuid,...)=="esp"` 时 `FindPartitionVolByGuid(g_exGptParts[i].Guid, vol, ...)` 取卷路径；`GetFileAttributesA("<vol>EFI\\kylin")` 判定目录存在；命中则 `memcpy(guids[j], g_exGptParts[i].Guid, 16)`、记录 `vols[j]`、`counts[j]=CountTreeFiles(...)`。
- 新增 `static int CountTreeFiles(const char* dir)`：`FindFirstFileA` 递归（跳过 `.`/`..`；目录递归，深度上限 8），累加文件数；目录不存在返回 0。**纯只读**。
- **纯只读**：仅 `GetFileAttributesA`/`FindFirstFileA`/`FindNextFileA`，绝不写盘/删文件/写固件；不新增中文 UI 文案。

### 9B `-uefitest` 只读自证段（`RunUefiSelfTest`）

在 `== ESP EFI files (read-only) ==` 段之后、合成断言段（会重置 `g_exGptParts`）**之前**新增：

```c
fprintf(f, "\n== ESP kylin files (read-only) ==\n");
{
    char vols[8][MAX_PATH]; unsigned char gids[8][16]; int cnts[8];
    int nk = EspFindKylinVols(vols, gids, cnts, 8), k;
    if (nk == 0) fprintf(f, "EspKylin: none\n");
    for (k = 0; k < nk; k++)
        fprintf(f, "EspKylin[%d]: vol=%s files=%d\n", k, vols[k], cnts[k]);
}
```

纯只读，用于自动化验证 9A 生效（本机存在 ESP 麒麟文件时应出现 `EspKylin[0]: ... files=N`；否则 `EspKylin: none`）。

### 9C GUI 入口 + 备份→删除编排（`firpe-cleaner-native/src/main.c`）

1. 新增按钮控件：`#define IDC_ESPKYLIN 106`；文件级 `static HWND g_espKylinBtn;`；在 `CreateControls` 中仿 `g_cleanBootBtn` 创建、在 `LayoutControls` 中与其并排布局；文案常量 `CN_ESPKYLIN_CLEAN`（GBK 936 实测转义，含义「清理麒麟引导文件」）。
2. 新增自定义消息 `#define WM_APP_ESPKYLIN_DONE (WM_APP + 4)`。
3. 新增 `StartEspKylinClean(void)`、`WorkerEspKylin`、`OnEspKylinDone(void)`、`ExecuteEspKylinClean(HWND parent)`：
   - `StartEspKylinClean`：`g_uefiBusy||g_cleaning` → 忽略；置 `g_uefiBusy=1`、`EnableWindow(g_cleanBootBtn,FALSE)`、`EnableWindow(g_espKylinBtn,FALSE)`、状态 `CN_UEFI_DETECTING`；`CreateThread(WorkerEspKylin)`（失败恢复按钮/状态）。
   - `WorkerEspKylin`：`UefiScanEntries(&g_uefiResult)`（只读，填充 `g_exGptParts`）→ `PostMessage(g_mainWnd, WM_APP_ESPKYLIN_DONE, 0, 0)`。
   - `WndProc` 新增 `case WM_APP_ESPKYLIN_DONE: OnEspKylinDone(); return 0;`；`WM_COMMAND` 新增 `else if (LOWORD(wParam) == IDC_ESPKYLIN) { if (g_uefiBusy||g_cleaning) return 0; StartEspKylinClean(); }`。
   - `OnEspKylinDone`：`g_uefiBusy=0`；恢复两按钮；`ExecuteEspKylinClean(g_mainWnd)`。
   - `ExecuteEspKylinClean`（主线程同步）：
     - `n = EspFindKylinVols(vols, gids, cnts, 8)`；`n<=0` → `MessageBoxA(CN_ESP_NOKYLIN, MB_OK|MB_ICONINFORMATION)`；日志 `V36 esp kylin: none`；返回。
     - 二次确认：正文逐条列 `vol` 与 `files=N`，接 `CN_ESP_KYLIN_CONFIRM`（备份到 U 盘备份区、**仅删麒麟引导文件、Windows 不受影响**、可经「恢复备份」完全还原）；`MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2`；非 IDYES → 状态 `CN_READY`、日志、返回。
     - 逐 ESP 处理（各自独立备份目录 → 独立 manifest 行 → 独立可恢复）：
       1. `BackupCreate(gids[i], NULL, 0, bakDir, sizeof(bakDir)) != 0` → 记日志，跳过该卷（**不删**）。
       2. `cnt = BackupCopyKylinFiles(bakDir, vols[i])`；`cnt<=0` → `delete_dir_tree(bakDir)`、记日志、跳过该卷（**不删**）。（`<=0`：拷贝失败或无可备文件）
       3. `BackupFinalize(bakDir, gids[i], NULL, 0, 1) != 0` → **保留备份目录、不删文件**、记日志、警告（复用 `CN_MANIFEST_FAILED` 语义），跳过该卷。
       4. `BackupRemoveKylinFiles(vols[i])`：`==0` → `success++`；`!=0` → 记日志（原文件仍在 ESP，非致命）。
     - 收尾：`MessageBoxA` 汇总（成功卷数/跳过数），状态栏 `CN_DONE`；日志纯 ASCII（如 `V36 esp kylin clean: ok=%d skip=%d`）。
   - **本路径不写固件**：`nums=NULL, count=0`，无任何 `Uefi*` 写调用；只做文件备份/删除。
4. 恢复：既有 `BackupRestore`/恢复对话框 **无需改动**——`bootnums` 空段 + `hasfiles=1` 的条目会跳过固件变量、用 `be->EspGuid` 经 `FindPartitionVolByGuid` 定位卷后把 `bakDir\EFI\kylin` 回拷（见 `backup.c` `BackupRestore` L506-521 与 `main.c` 恢复分支 L1439）。**实现者需先读代码确认该路径成立，勿改**。
5. `LayoutControls` 需为新增按钮留位（与 `g_cleanBootBtn` 并排，不改动既有控件行为）。

### 9D 文档与交付

- 追加本 plan Task 9 与 spec `## 13`。
- `dist/README.txt`：首行 `v34`→`v36`；新增 `v35 changes`（删除路径「曾写过即保备份」+ ESP `.efi` 只读枚举）与 `v36 changes`（无启动项时备份+清理 ESP 麒麟引导文件）两段（纯 ASCII）。
- 重建 `dist\FirpeCleaner-Native-v36.zip`（10 条目：两 exe + README + `drivers\ps3stor.*` 七件）。
- **不提交**。

### 验证（Task 9 完成判据）

1. `powershell -ExecutionPolicy Bypass -File build.ps1`（cwd=`firpe-cleaner-native`）→ x86/x64 均 `== Build OK ==`。
2. `.\dist\FirpeCleaner64.exe -uefitest` → 退出码 0；`dist\uefi-test.txt` 出现 `== ESP kylin files (read-only) ==` 段，且有 `EspKylin[0]:` 行（本机 ESP 上有麒麟文件）或 `EspKylin: none`；既有 `fsig/classify/verdict/diskinfo_*_synth_allok=1` 不回归。
3. `.\dist\FirpeCleaner64.exe -lvtest` → 退出码 0。
4. 人工（无法自动化）：点「清理麒麟引导文件」→ 确认框列出 ESP 卷与文件数；确认后到 U 盘 `Firpe\Backup\` 出现新备份目录（含 `EFI\kylin\...` 与 manifest 行 `hasfiles=1`）；ESP 上 `EFI\kylin` 被删；「恢复备份」可把 `EFI\kylin` 回拷。

### 复查要点（reviewer）

- **纯只读**：9A/9B 无任何写盘/删文件/写固件；9C 仅在用户确认后调用 `BackupRemoveKylinFiles`（且只在备份完整后）。
- **只碰 kylin**：删除仅限 `<vol>EFI\kylin` 子树，Windows 引导路径零触碰。
- **宁漏不删**：备份创建/拷贝/manifest 任一步失败都**不删**；`delete_dir_tree` 仅用于清理半成品备份目录。
- **无回归**：`ExecuteBootDeletion`、判定逻辑、既有按钮流程未改；新增按钮不与人机交互竞态（`g_uefiBusy` 防重入）。
- 无明显残角/死代码（含 `WM_APP_ESPKYLIN_DONE` 有处理、`g_espKylinBtn` 有创建与布局）。

### 执行方式

Subagent-driven：9A/9B 独立 implementer → 新 reviewer 复查 → 9C 独立 implementer → 新 reviewer 复查 → 结尾整支复查（含构建/自检）。全部未提交。

## Task 10（v36 修复）：ESP 麒麟文件备份失败的根因修复（backup.c 中间目录）

### 背景（实测证据）

用户真机用功能 2（旧勾选对话框）删除 NVRAM 麒麟项（Boot000B/000C）后，读取其备份区 `D:\FirPE\Backup`：

- `bak-20261214-161158\` 只有 `info.txt`、`Boot000B.bin`(242B)、`Boot000C.bin`(242B)、`bootorder.bin`(30B)，**没有 `EFI\` 子目录**；
- `backup.log` 唯一一行：`[16:11:58] copy kylin mkdir dst (err=3)`，时间戳与该备份目录一致。

据此定位：`BackupCopyKylinFiles`（`src/backup.c`）用**一次** `CreateDirectoryA` 创建 `bakDir\EFI\kylin`，但从未先建中间目录 `bakDir\EFI`。`CreateDirectoryA` 不创建中间目录 → 必然 `ERROR_PATH_NOT_FOUND(3)`。已用 P/Invoke 实测：无 `EFI` 父目录时 `ok=False err=3`，补齐 `EFI` 后成功（本机复现，与日志完全吻合）。

后果：拷贝恒失败 → 功能 2 移文件步骤在 `cnt<0` 分支直接 `return`、v36 新按钮在 `cnt<=0` 分支直接 `skip`，**两者都永不删除 ESP 上 `EFI\kylin`**，用户问题（固件从 ESP 枚举 Kylin）无法解决。既有只读自检 `-uefitest` 从不走拷贝路径，故先前复查未能发现。

### 10A 修复（`firpe-cleaner-native/src/backup.c`）

在 `BackupCopyKylinFiles` 中，建 `bakDir\EFI\kylin` **之前**先建 `bakDir\EFI`；两级均沿用现有「成功或 `ERROR_ALREADY_EXISTS` 即通过」判定，任一级失败仍 `bak_log_err(...)` 并 `return -1`（保持「失败即不删」语义）。仅此一处改动，不改调用方、不改 `BackupRestore`（还原目标是 ESP 上的 `EFI\kylin`，ESP 根已有 `EFI`）。

### 验证（Task 10 完成判据）

1. `powershell -ExecutionPolicy Bypass -File build.ps1`（cwd=`firpe-cleaner-native`）→ x86/x64 均 `== Build OK ==`。
2. `-uefitest` / `-lvtest` 退出码 0；`dist\uefi-test.txt` 的 `fsig/classify/verdict/diskinfo_*_synth_allok=1` 不回归。
3. 拷贝路径不再 `err=3` 失败：对存在的源 `EFI\kylin`，`bakDir\EFI\kylin\...` 被正确创建且文件数与源一致（`copy_tree` 已做逐文件大小比对）。
4. 失败分支语义不变：拷贝失败仍不删 ESP 文件；功能 2 与 v36 的中止/保留备份逻辑不动。
5. **不提交**。

### 执行方式

Subagent-driven：10A 独立 implementer → 新 reviewer 复查 → 本轮构建/自检。

## Task 11（v37 修复）：`EspKylin files=` 计数显示恒为 0 的修复（uefi_clean.c 计数路径补尾反斜杠）

### 背景（实测证据）

用户真机用 v36「清理麒麟引导文件」按钮执行删除**之前**，先跑了一次 `-uefitest`（只读扫描，产物 `D:\tmp\uefi-test.txt`，mtime `16:50:10`，日志 `cleanup-20261214-165008.log`）。该产物中：

- `EspEfi[7..10]` 明列 `EFI\kylin\fbx64.efi / mmx64.efi / shimx64.efi / grubx64.efi`（文件确实存在）；
- 但 `EspKylin[0]: vol=… files=0`。

据此定位：`EspFindKylinVols`（`src/uefi_clean.c`）用 `sprintf(kdir, "%sEFI\\kylin", vol)` 生成 `kdir`——因 `vol` 自带尾 `\`，`kdir` 形如 `\\?\Volume{…}\EFI\kylin`（**无尾反斜杠**），却直接传给 `CountTreeFiles(kdir)`；而 `CountTreeFilesRec` 内部 `sprintf(pat, "%s*", dir)` → 模式 `…\EFI\kylin*`，把 `\EFI\` 下名为 `kylin` 的**目录本身**当作匹配项，再拼成 `…\EFI\kylinkylin\` 递归 → 恒返回 0。后果：`counts[]` 恒 0 → 诊断行 `EspKylin[..] files=0` 与删除确认框的文件数**永久显示 0**（误导用户以为无事可做）。删除/备份实际走 `copy_tree`/`delete_tree`，**不受影响**。

### 11A 修复（`firpe-cleaner-native/src/uefi_clean.c`，仅 `EspFindKylinVols`）

让计数路径以 `\` 结尾：把 `kdir` 生成为 `"%sEFI\\kylin\\"`（同时用于 `GetFileAttributesA` 与 `CountTreeFiles`，两 API 均接受带尾反斜杠的目录路径），并把长度守卫 `strlen(vol)+10` 相应放宽（`EFI\kylin\` 比 `EFI\kylin` 多 1 字符，改为 `+12` 以留裕量）。仅此一处，**不改任何删除/备份/判定逻辑**，不改 `CountTreeFiles*` 本身。

### 验证（Task 11 完成判据）

1. `build.ps1` → x86/x64 均 `== Build OK ==`。
2. `-uefitest` / `-lvtest` 退出码 0；`fsig/classify/diskinfo/verdict_synth_allok=1` 不回归。
3. 计数正确性（本机 ESP 无 kylin，用 harness 复现）：对含 3 个文件的临时目录，`CountTreeFiles("<dir>\\")` 返回 3；旧写法 `CountTreeFiles("<dir>")` 返回 0（对照证明修复有效）。或在真机 ESP 有 kylin 时，`EspKylin[i] files=N`（N>0）与实际一致。
4. **不提交**。

### 交付（11B 重新打包 v37）

- 用修复后二进制重建 `dist\FirpeCleaner-Native-v37.zip`（10 条目：两 exe + README + `drivers\ps3stor.*` 七件，条目名反斜杠分隔）。v36.zip 已恢复为修复前内容，二者不同。
- README 新增 `v37 changes` 段补一行纯 ASCII 说明该计数显示修复。

### 执行方式

Subagent-driven：11A 独立 implementer → 新 reviewer 复查 → 构建/自检 → 重新打包 v36。全部未提交。
