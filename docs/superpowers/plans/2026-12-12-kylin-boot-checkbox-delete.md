# V28 UEFI 引导项勾选删除（麒麟）+ 备份/恢复 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: 使用 `subagent-driven-development` 逐任务实现本计划（用户固定执行方式：每任务由独立 subagent 实现、由新 reviewer 复查后进入下一个、结尾整支复查）。步骤用 checkbox（`- [ ]`）语法跟踪。

**Goal:** 把「清理残留启动项」按钮改为勾选式引导项删除：勾选 Windows 项且识别到 Windows 有系统 → 禁删提示；勾选麒麟项且识别已无麒麟系统 → 允许删除，删除行为 = 先把 ESP 上麒麟引导文件移到 U 盘 FirPE 备份区（exe 同目录 `backup\`）再删引导项，供内置恢复按钮还原。

**Architecture:** 三个模块增量接入现有 V27 骨架——`uefi_clean.c/h` 增加只读分类（归属/文件存在/系统存在/可删性）与固件写回（恢复变量），新增 `backup.c/h` 纯 kernel32 文件层（备份清单、递归拷贝、校验、恢复、删除备份），`main.c` 把 V27 麒麟直接删除分支替换为勾选对话框 + 恢复对话框并编排"快照→删引导项→移文件→写 manifest"执行顺序。构建仍为 `build.ps1`（TCC x86/x64）。

**Tech Stack:** 纯 C + TCC（tcc.exe / x86_64-win32-tcc.exe）、Win32 GUI 子系统（-mwindows）、kernel32 基础文件 API（CreateFileA/CopyFileA/FindFirstFileA 等）、固件变量全部 GetProcAddress 动态解析（pGetFwVar/pSetFwVar）。

**Spec:** `docs/superpowers/specs/2026-12-12-kylin-boot-checkbox-delete-design.md`（本计划从该设计文档论证，执行者两文同读）。

## Global Constraints

- 纯 C + TCC 编译；GUI 子系统 `-mwindows`；产物 `dist\FirpeCleaner32/64.exe`。构建命令：在 `firpe-cleaner-native` 目录跑 `powershell build.ps1`。
- 固件变量 API 一律 GetProcAddress 动态解析，不得静态链接。
- 界面文案：中文一律 GBK 字节转义宏（CN_*，main.c 顶部）；日志字符串纯 ASCII；源码注释中文。
- 宁漏不删：识别不确定一律按「有系统」禁删；BootCurrent 永不删；不得动 `\EFI\Microsoft\` 与任何 Windows 卷/分区；除 `backup\` 目录与 ESP 上 `\EFI\kylin\` 子树外不写任何文件/分区。
- 执行顺序固定：先快照（删除前读回变量字节）→ 删引导项（UefiCleanupBootNums）→ 全部成功后移文件 → 写 manifest；固件删失败即中止且 ESP 文件未触碰、清理半成品备份目录。
- 备份区 = exe 同目录 `backup\`（FirPE U 盘，自动识别，不分配盘符）；恢复 = 工具内置按钮；备份不自动删、手动清（「删除所选备份」随本版交付）。
- 不 git commit（用户规则）。

## Review Focus

（spec 未明说、但任一任务测试都覆盖不到时最可能咬人的输入与预期行为）

1. **勾选了 Windows 族且引导文件在** → 无论能否找到 `\Windows` 卷都必须禁删（防误删 win 引导；文件在但找不到卷 = BitLocker/加密，禁删「无法确认」）。→ Task 1 自检断言。
2. **分区表枚举不可靠（enumOk=0）** → 一切「无系统→可删」判定失效，麒麟项即使文件在也禁删。→ Task 1 自检断言。
3. **引导项删除中途固件失败** → 必须中止且 ESP 文件未被触碰；半成品备份目录（无 manifest）被清理，不留孤儿目录。→ Task 3 执行编排 + Task 4 复查。
4. **ESP 卷未挂载/分区 GUID 已不存在（无效项）** → 备份仅固件快照（Boot%04X.bin+bootorder.bin）；恢复时跳过文件部分、仅写回固件变量并注明。→ Task 2 接口 + Task 3 恢复对话框。
5. **引导项描述/路径含非 ASCII（解码成 '?'）** → 不得据此判有系统或无系统（宁漏不删，保持既有的 filecheck=skip 语义）。→ Task 1 归属判定（只认已解码 ASCII 字段，沿用 V25 规则）。
6. **备份目录被占用/写不进（U 盘只读等）** → 文件移动失败 = 引导项已删、原文件仍在 ESP，无损失，提示走恢复入口，不得回滚固件变量。→ Task 3 结果弹窗。

---

### Task 1: uefi_clean 扩展——引导项分类 + 固件写回接口

**Files:**
- Modify: `firpe-cleaner-native/src/uefi_clean.h`（UefiBootEntry 新字段 + 三个新函数声明）
- Modify: `firpe-cleaner-native/src/uefi_clean.c`（ExGptPart 加 TypeGuid、UefiClassifyEntries、FindPartitionVolByGuid、UefiRestoreBootVar、UefiRestoreBootOrder、UefiScanEntries 内调分类、RunUefiSelfTest 加合成断言）
- Test: `firpe-cleaner-native/dist/uefi-test.txt`（dev 机 `-uefitest` 只读自检输出）

**Interfaces:**
- Consumes: 既有 `UefiBootEntry`（HasHdNode/IsGpt/Signature/PartitionNumber/PartitionStart/PartitionSize/IsBootCurrent/FilePath/FpAfterHd/VolCheck/FileMissing/Verdict/Reason）、`g_exGptParts[]`（Guid/Disk/StartOffset）、`FindVolumeForPartition(disk, byteOffset, volPath, volCap)`、`EnumerateExistingPartitions()` 返回 enumOk、`ReadFirmwareVar(name, buf, cap, &size)`（静态）、`pGetFwVar/pSetFwVar`。
- Produces（后续任务使用）:
  - `UefiBootEntry` 新增字段：`int Family;`（0=Other 1=Windows 2=Kylin）、`int FileExists;`（1=存在 0=缺失 -1=无法确认）、`int SystemExists;`（1=有系统 0=无系统 -1=未探测/无法确认）、`int Deletable;`（1=可删 0=禁删）、`char BlockReason[32];`（ASCII：`ok` / `bootcurrent` / `cannot_confirm` / `windows_has_system` / `kylin_has_system` / `unknown_system`）。
  - `int UefiClassifyEntries(UefiCleanResult* out, int enumOk)`：对 `out->Entries[0..EntryCount)` 逐条填充上述字段，只读；返回 0 成功。在 `UefiScanEntries` 内部、逐条 `VerdictEntry` 之后调用。
  - `int FindPartitionVolByGuid(const unsigned char* guid, char* volPath, int volCap)`：在 `g_exGptParts` 中按 16B GUID 匹配，命中则调 `FindVolumeForPartition` 填 `\\?\Volume{GUID}\` 卷路径；返回 1=找到 / 0=未找到（分区已删或卷未挂载）。
  - `int UefiRestoreBootVar(unsigned short num, const unsigned char* raw, int len)`：raw==NULL 直接返回 0；否则 pSetFwVar 写回 `Boot%04X`（GUID=EFI_GLOBAL_VARIABLE_GUID，Attributes=rd_u32(raw)）并回读校验，返回 0 成功。
  - `int UefiRestoreBootOrder(const unsigned char* raw, int len)`：raw==NULL/len==0 返回 0；否则 pSetFwVar 写回 `BootOrder` 并回读校验，返回 0 成功。

- [ ] **Step 1: 在 `uefi_clean.h` 的 `UefiBootEntry` 尾部追加五个字段并在文件尾声明三个新函数**

字段名/类型/枚举值照 Interfaces 块逐字写；在 `UefiCleanupBootNums` 声明后追加 `UefiClassifyEntries` / `FindPartitionVolByGuid` / `UefiRestoreBootVar` / `UefiRestoreBootOrder` 四个函数声明（各带一行 ASCII 注释）。

- [ ] **Step 2: `ExGptPart` 加 `TypeGuid[16]` 并在 `EnumerateExistingPartitions` 填充分区类型 GUID**

`ExGptPart` 增加 `unsigned char TypeGuid[16];`。在 `EnumerateExistingPartitions` 中当前 memcpy `PartitionId`（`Gpt.PartitionId`）的同一处，再 memcpy `Gpt.PartitionType`（该结构偏移 0，现存代码已能读 PartitionId 说明 TCC 布局正确）。合成/自检段重填 `g_exGptParts` 时对未显式设置的样例 memset 为 0。

- [ ] **Step 3: 在 `uefi_clean.c` 定义 Linux 分区类型 GUID 常量**

`static const unsigned char LINUX_GPT_GUID[16] = { 0xAF,0x3D,0xC6,0x0F, 0x83,0x84, 0x72,0x47, 0x8E,0x79, 0x3D,0x69,0xD8,0x47,0x7D,0xE4 };`（即 0FC63DAF-8483-4772-8E79-3D69D8477DE4，小端字节序）。

- [ ] **Step 4: 实现 `UefiClassifyEntries`（逐条按下面判定表填充）**

判定表（实现者直译，逐条独立）：

```
Family: FilePath 含 "\\EFI\\Microsoft\\" 或 Description 含 "Windows" → 1
        FilePath 含 "\\EFI\\kylin\\" 或 Description 含 "Kylin"/"kylin" → 2
        其他 → 0
FileExists: VolCheck=="exists" → 1；"missing" → 0；其他(skip) → -1
SystemExists（默认 -1，只对 Kylin 族探测）:
  若 enumOk==0 → -1
  否则: 任一 g_exGptParts[i].TypeGuid==LINUX_GPT_GUID → 1
        或任一已挂载卷上存在 Linux 卷标志（GetFileAttributesA 卷路径+"\\boot\\grub" 或 "\\etc\\kylin-release" 存在）→ 1
        否则 → 0
Deletable / BlockReason:
  IsBootCurrent → 0, "bootcurrent"
  否则 FileExists==0 → 1, "ok"          /* 无效项：任何族都可删 */
  否则 FileExists==-1 → 0, "cannot_confirm"
  否则 (FileExists==1):
    Family==1(Windows) → 0, SystemExists==1 ? "windows_has_system" : "cannot_confirm"
    Family==2(Kylin)  → SystemExists==-1 → 0,"cannot_confirm"
                         SystemExists==1  → 0,"kylin_has_system"
                         否则            → 1,"ok"
    Family==0(Other)  → 0, "unknown_system"
```

卷标志探测复用既有卷遍历（`FindVolumeForPartition` 所在函数的 FindFirst/NextVolume 循环），对每个卷 `GetFileAttributesA("\\?\Volume{GUID}\\boot\\grub")` / `...\\etc\\kylin-release`，任一命中即返回。探测读失败（GetFileAttributesA==INVALID 且 GetLastError 非 NOT_FOUND）不构成"不确定"，仅按未命中处理（分区表类型 GUID 为权威信号，卷标志只是附加正信号）。

- [ ] **Step 5: 在 `UefiScanEntries` 内、`VerdictEntry` 逐条判定之后调用 `UefiClassifyEntries(&r, enumOk)`**

`enumOk` 用该函数内已算出的局部值。返回非 0 仅记日志，不改变既有错误处理。

- [ ] **Step 6: 实现 `FindPartitionVolByGuid` / `UefiRestoreBootVar` / `UefiRestoreBootOrder`**

`FindPartitionVolByGuid`：遍历 `g_exGptParts[0..g_exGptCount)` 比对 16B GUID，命中即 `FindVolumeForPartition(part.Disk, part.StartOffset, volPath, volCap)`，找到返回 1，遍历完返回 0。
`UefiRestoreBootVar`：raw==NULL 返回 0；`pSetFwVar("Boot%04X", EFI_GLOBAL_VARIABLE_GUID_STR, raw, len, rd_u32(raw))`，写后立即 `ReadFirmwareVar` 回读（存在且内容前缀一致）才算成功。
`UefiRestoreBootOrder`：raw==NULL/len==0 返回 0；pSetFwVar 写回 `BootOrder` + 回读校验。

- [ ] **Step 7: `RunUefiSelfTest` 追加分类合成断言 `classify_synth_allok`**

在既有合成段（`verdict_synth_allok` 之前）追加：构造 `g_exGptParts`（1 条，TypeGuid=LINUX_GPT_GUID，Disk=9999 使卷探测必然不可用），逐条填 `UefiBootEntry` 并直接调 `UefiClassifyEntries` 断言：
- A：Kylin 族 FileExists=1 + 分区表有 Linux 类型 → Deletable=0 且 BlockReason=="kylin_has_system"
- B：Kylin 族 FileExists=1 + 分区表无 Linux 类型（TypeGuid 置 0）+ enumOk=1 → Deletable=1 且 BlockReason=="ok"
- C：Kylin 族 FileExists=1 + enumOk=0 → Deletable=0
- D：Windows 族 FileExists=1 + 卷上找不到 \Windows（Disk=9999 保证）→ Deletable=0（cannot_confirm）
- E：Windows 族 FileExists=0 → Deletable=1（无效项）
- F：IsBootCurrent=1（任意族）→ Deletable=0
- G：Other 族 FileExists=1 → Deletable=0（unknown_system）
合成集合用后清空 `g_exGptCount=0`。输出 `classify_synth_allok=0/1`（全部通过=1）。

- [ ] **Step 8: 构建 + dev 机 -uefitest 只读自检**

Run: 在 `firpe-cleaner-native` 目录 `powershell build.ps1`（须两 exe 均产出）。
Run: `Start-Process -Wait -PassThru "$dist\FirpeCleaner64.exe" -ArgumentList '-uefitest'` 后读 `dist\uefi-test.txt`，断言 `verdict_synth_allok=1` 且 `classify_synth_allok=1`。

---

### Task 2: backup 模块——备份清单、拷贝、恢复、删除备份

**Files:**
- Create: `firpe-cleaner-native/src/backup.h`
- Create: `firpe-cleaner-native/src/backup.c`
- Test: 编译（build.ps1）+ Task 3 集成后 dev 机勾选对话框验证

**Interfaces:**
- Consumes: `UefiRestoreBootVar` / `UefiRestoreBootOrder`（Task 1 产出，作为恢复回调传入）、`GetModuleFileNameA` 定位 exe 目录（main.c 已有 `make_exe_dir_path` 同法）。
- Produces（Task 3 使用）:
  - `typedef struct { char Dir[MAX_PATH]; char Date[32]; unsigned char EspGuid[16]; unsigned short BootNums[64]; int BootNumCount; int HasKylinFiles; } BackupEntry;`
  - `int BackupCreate(const unsigned char* espGuid, const unsigned short* nums, int count, char* bakDirOut, int bakCap)`：建 `backup\`（不存在则建）与 `backup\bak-YYYYMMDD-HHMMSS\`，写 `info.txt`（ASCII：来源 GUID、时间、BootNums）；返回 0 成功，bakDirOut 填新目录路径。
  - `int BackupSnapshotBootVars(const char* bakDir, const unsigned short* nums, int count)`：对每个编号读回 `Boot%04X` 完整字节写 `Boot%04X.bin`（读失败不算整体失败，仅缺该 bin 并记下）；读 `BootOrder` 写 `bootorder.bin`（可缺省）。返回 0 成功（至少有 bootorder 或任一 bin）。
  - `int BackupCopyKylinFiles(const char* bakDir, const char* espVol)`：递归拷贝 `espVol\EFI\kylin\` → `bakDir\EFI\kylin\`（CreateDirectoryA + CopyFileA + FindFirstFileA 递归）；逐文件 `GetFileSize` 源/目标比对，不等=失败。返回拷贝文件数（源目录不存在/无文件 → 0 成功）；负值=失败。
  - `int BackupRemoveKylinFiles(const char* espVol)`：删除 `espVol\EFI\kylin\` 下全部文件与子目录（仅该子树，递归删，文件只读先清属性）。返回 0 成功。
  - `int BackupFinalize(const char* bakDir, const unsigned char* espGuid, const unsigned short* nums, int count, int hasFiles)`：向 `backup\manifest.txt` 追加一行 ASCII：`date|dir|esp-guid|bootnum1,bootnum2,...|hasfiles`（date=YYYYMMDD-HHMMSS，dir=备份目录名，esp-guid=16B 大端十六进制无连字符，hasfiles=0/1）。返回 0 成功。
  - `int BackupList(BackupEntry* entries, int max)`：解析 `backup\manifest.txt` 填 entries（每行一条），返回条目数；负值=文件不可读。
  - `int BackupRestore(const BackupEntry* be, const char* espVol, int (*restoreVar)(unsigned short, const unsigned char*, int), int (*restoreOrder)(const unsigned char*, int))`：espVol 非空且 `bakDir\EFI\kylin\` 存在 → 递归拷回（存在则覆盖，逐文件比对）；随后对每条 BootNums 读 `Boot%04X.bin` 调 restoreVar；最后读 `bootorder.bin` 调 restoreOrder。返回 0 成功（任一环节失败返回负值，但已成功的环节不回滚——恢复是尽力而为，结果在调用方弹窗说明）。
  - `int BackupDelete(const BackupEntry* be)`：递归删 `be->Dir` 整目录；重写 `manifest.txt`（去掉该行）。返回 0 成功。

- [ ] **Step 1: 写 `backup.h`（结构体 + 7 个函数原型，逐字按 Interfaces 块）**

ASCII 注释。`#include <windows.h>`；`#define BACKUP_ROOT "backup"`。

- [ ] **Step 2: 实现 `BackupCreate` + 时间戳/目录工具**

内部 `static void make_bak_dir_name(char* out, int cap)`：`GetLocalTime` → `bak-YYYYMMDD-HHMMSS`；`static int ensure_dir(const char* p)`：CreateDirectoryA 且忽略 ERROR_ALREADY_EXISTS。`info.txt` 用 `fprintf`（`"ab"` 模式）写 ASCII 三行：`guid=<hex>\r\ndate=<date>\r\nbootnums=<list>\r\n`。

- [ ] **Step 3: 实现 `BackupSnapshotBootVars`**

逐个 `sprintf("%s\\Boot%04X.bin", bakDir, num)` + `fopen("wb")` + fwrite（字节由调用方 Task 3 传入？否——本函数需要读固件变量：backup.c 不直接碰固件 API，改为**调用方在调用本函数前已把字节交给本函数**）。

⚠ 接口修订（避免 backup.c 依赖固件 API）：`BackupSnapshotBootVars` 改为 `int BackupSnapshotBootVars(const char* bakDir, const unsigned short* nums, const unsigned char* const* raws, const int* lens, int count, const unsigned char* bootOrder, int bootOrderLen)`——字节由调用方（main.c 通过 ReadFirmwareVar 读好）传入；bootOrder==NULL 跳过。若仍想保持简单，可保留双签名：本函数只写文件。**以本修订为准：本函数只做文件落盘，读固件在调用方完成。**

- [ ] **Step 4: 实现 `BackupCopyKylinFiles`（递归拷贝 + 大小比对）**

内部 `static int copy_tree(const char* srcDir, const char* dstDir, int* count)`：FindFirstFileA/FindNextFileA 遍历，目录（FILE_ATTRIBUTE_DIRECTORY）递归建目录，文件 CopyFileA 后 GetFileSize 比对，任一失败返回 -1。返回 `*count` 累计。

- [ ] **Step 5: 实现 `BackupRemoveKylinFiles`（递归删除该子树）**

内部 `static int delete_tree(const char* dir)`：先删文件（SetFileAttributesA 清只读再 DeleteFileA），再递归删子目录（RemoveDirectoryA）。只作用于传入的 `espVol\EFI\kylin\` 子树。

- [ ] **Step 6: 实现 `BackupFinalize` / `BackupList` / `BackupDelete`（manifest 读写）**

`BackupFinalize`：`backup\manifest.txt` 以 `"ab"` 追加一行（格式见 Interfaces）。`BackupList`：`fopen("r")` 逐行 fgets 解析 5 段（`|` 分隔），GUID 16B 十六进制转字节（两字符一字节），BootNums 逗号分隔。`BackupDelete`：递归删目录后重读 manifest 除该行重写（临时文件+rename 或整写）。

- [ ] **Step 7: 编译验证（build.ps1 暂不加 backup.c——先单文件编译查错）**

Run: `& "$tcc\tcc.exe" -c -o "$env:TEMP\backup.o" "$src\backup.c"`（x86 与 x64 两个 tcc 各跑一次），期望无错退出。**此步骤成功后，Task 3 才把 `backup.c` 加入 build.ps1 $sources。**

---

### Task 3: main.c——勾选对话框 + 恢复对话框 + 执行编排

**Files:**
- Modify: `firpe-cleaner-native/src/main.c`（CN_* GBK 宏、OnUefiDone 替换 V27 麒麟分支、新对话框过程与执行函数）
- Modify: `firpe-cleaner-native/build.ps1`（$sources 加 `"$src\backup.c"`）
- Test: 编译 + dev 机 -uefitest（只读，无麒麟项时勾选对话框应列出全禁删项）

**Interfaces:**
- Consumes: `g_uefiResult`（含分类后的 Entries[]）、Task 1 的 `FindPartitionVolByGuid`/`UefiRestoreBootVar`/`UefiRestoreBootOrder`、Task 2 的全部 backup 函数、`make_exe_dir_path`（定位 exe 同目录 `backup\`）。
- Produces: 无新公开接口（纯 GUI 编排）。

- [ ] **Step 1: 新增 CN_* GBK 宏**

用既有方法生成 GBK 字节（UTF-8 源 + `[System.IO.File]::ReadAllLines(...,[System.Text.Encoding]::UTF8)` + `[System.Text.Encoding]::GetEncoding(936).GetBytes(...)`），追加到 `main.c` 顶部 CN_* 区。需要的文案（实现者逐条生成字节转义）：
`引导项`、`描述`、`系统`、`判定`、`可删除`、`Windows 有系统`、`麒麟系统已不存在`、`无法确认`、`当前引导项，保护`、`系统归属未知`、`恢复备份…`、`删除勾选`、`取消`、`备份中…`、`备份完成`、`恢复中…`、`已恢复`、`删除备份`、`无可用备份`、`备份目录不可写`、`本次无备份可恢复`、`勾选要删除的引导项`、确认框文案（列出将删项 + `将把麒麟引导文件备份到 U 盘备份区，Windows 不受影响` + `确认删除？`）。BlockReason ASCII 值到 GBK 文案的映射 switch（`ok→可删除`、`windows_has_system→Windows 有系统`、`kylin_has_system→麒麟系统已不存在` 反向提示由 UI 文案处理、`cannot_confirm→无法确认`、`bootcurrent→当前引导项，保护`、`unknown_system→系统归属未知`）。

- [ ] **Step 2: 实现勾选对话框过程 `DLG_BootPicker`**

模态对话框（DialogProc + CreateDialogParamA 或纯代码窗口；无 .rc 资源，须 CreateWindowExA 自建，参照 main.c 既有自建控件风格）。控件：ListView（`SysListView32`，`LVS_REPORT|LVS_SINGLESEL` + `ListView_SetExtendedListViewStyle(h, LVS_EX_CHECKBOXES|LVS_EX_FULLROWSELECT)`，列=引导项/描述/系统/判定，宋体 g_logFont）、三按钮「恢复备份…」「删除勾选」「取消」。数据来自 `g_uefiResult.Entries[]`：每行 ListView_InsertItem + 子项文本（引导项=`Boot%04X`，描述=e->Description，系统=Family 中文映射，判定=BlockReason 映射）；`Deletable==0` 行 `ListView_SetItemState(i, 0, LVIS_STATEIMAGEMASK)` 禁用复选框（置灰）并保留显示；`Deletable==1` 行可勾、默认不勾。按钮默认焦点=取消。

- [ ] **Step 3: 实现删除执行 `ExecuteBootDeletion(HWND parent, UefiBootEntry* sel[], int nsel)`**

收集勾选编号后：二次确认 MessageBox（MB_YESNO|MB_DEFBUTTON2，列出将删项）→ 执行：
1. 对每个被勾 Kylin 族项取 `e->Signature`（16B GPT 分区 GUID）作为 espGuid（多个不同 GUID 时以第一个为准并记下，后续按它定位 ESP；同一 ESP 通常全部一致）。
2. `BackupCreate(espGuid, nums, nsel, bakDir, ...)`；失败 → 弹「备份目录不可写」中止（不删任何东西）。
3. 主线程用 `ReadFirmwareVar` 逐个读回 `Boot%04X` 原始字节到临时数组，再读 `BootOrder` → `BackupSnapshotBootVars(bakDir, nums, raws, lens, nsel, bootOrder, bootOrderLen)`。
4. `UefiCleanupBootNums(&g_uefiResult, nums, nsel)`：返回后若 `g_uefiResult.Degraded` 或 `FailedCount>0` → **中止**：`BackupDelete` 清理本次半成品备份目录，弹失败框（引导项未全删，ESP 文件未触碰）。
5. 全部删除成功 → 对被勾 Kylin 族项：`FindPartitionVolByGuid(espGuid, volPath, ...)` 成功 → `BackupCopyKylinFiles(bakDir, volPath)`（返回>=0 继续，<0 → 中止并提示原文件仍在 ESP 可后续处理/恢复）→ `BackupRemoveKylinFiles(volPath)`（失败 → 提示原文件仍在 ESP，不阻断，继续写 manifest 标注 hasfiles=1）。GUID 定位失败（卷未挂载/分区已删）→ 跳过移文件步骤（hasfiles=0，仅快照）。
6. `BackupFinalize(bakDir, espGuid, nums, nsel, hasFiles)`。
7. 结果弹窗：DeletedCount/FailedCount 复用既有分支文案；hasfiles=0 时附加提示「引导文件未能移动到备份区，可能 ESP 卷不可访问」。

- [ ] **Step 4: 实现恢复对话框 `DLG_RestorePicker`**

模态对话框：ListView（列=备份名/时间/来源 GUID/引导项/含文件，`LVS_REPORT`）+ 按钮「恢复」「删除所选备份」「取消」。打开时 `BackupList(entries, 64)`；空 → 提示「无可用备份」并禁用恢复。选中后「恢复」：`FindPartitionVolByGuid(be->EspGuid, volPath, ...)`（成功非空 espVol，失败 espVol=NULL）→ `BackupRestore(&be, espVol, UefiRestoreBootVar, UefiRestoreBootOrder)` → 结果弹窗（espVol==NULL 时注明「ESP 卷不可访问，仅恢复引导项」）。「删除所选备份」：确认后 `BackupDelete(&be)` + 刷新列表。

- [ ] **Step 5: 替换 `OnUefiDone` 的 V27 麒麟分支（L864-927）**

删除该 `if (nk > 0)` 麒麟全选删除块，改为：`UefiClassifyEntries` 已在扫描中完成 → 直接 `DialogBox` 打开勾选对话框（降级态与无无效项分支保持不动；勾选对话框在 IsUefi 且非 Degraded 时总是打开，包含所有条目与禁删提示，用户可全不勾选点取消）。`WM_APP_UEFI_DONE` 处理不变。

- [ ] **Step 6: `build.ps1` 加 backup.c**

`$sources` 追加 `"$src\backup.c"`。

- [ ] **Step 7: 构建 + dev 机验证**

Run: `powershell build.ps1`（两 exe 产出）。
Run: `Start-Process -Wait -PassThru` 跑 `FirpeCleaner64.exe -uefitest`，`uefi-test.txt` 断言 `classify_synth_allok=1`。
Run: 启动 `FirpeCleaner64.exe` 点击「清理残留启动项」→ 勾选对话框应列出 dev 机全部引导项、Windows 项置灰禁勾、判定列显示原因；点「恢复备份…」→ 若无备份显示「无可用备份」。手动关闭，不勾选不删除。

---

### Task 4: 结尾整支复查 + README v28 + 打包

**Files:**
- Modify: `firpe-cleaner-native/dist/README.txt`（升 v28，追加 v28 变更说明）
- Create: `firpe-cleaner-native/dist/FirpeCleaner-Native-v28.zip`（布局同 v26/v27：exe×2 + README.txt + drivers\）
- Test: 打包后 zip 内容校验

**Interfaces:**
- Consumes: Task 1-3 全部产出。

- [ ] **Step 1: 整支复查**

由新 reviewer subagent 复查全部 V28 改动，重点按 Review Focus 六条逐条核对（宁漏不删/执行顺序/中止清理/无效项语义/非 ASCII/备份失败兜底）+ TCC 兼容（无 C99 越界、无未解析符号）+ GBK 字节正确性（CN_* 宏读回验证）。

- [ ] **Step 2: 更新 `dist/README.txt` 为 v28**

追加 v28 变更说明（ASCII 英文，参照 v26/v27 风格）：勾选式删除、Windows 禁删提示、麒麟无系统才可删、先备份到 backup\ 再删、内置恢复按钮、备份不自动删手动清、仅动 ESP `\EFI\kylin\` 子树与固件变量。

- [ ] **Step 3: 打包 v28 zip**

`Compress-Archive -Path dist\FirpeCleaner32.exe, dist\FirpeCleaner64.exe, dist\README.txt, dist\drivers -DestinationPath dist\FirpeCleaner-Native-v28.zip -Force`；展开校验（列内容 4 项齐全）。

---

## Self-Review

- **Spec 覆盖**：§5 识别规则 → Task 1 判定表（Family/FileExists/SystemExists/Deletable/BlockReason，含 enumOk 门、Linux 类型 GUID 权威信号、卷标志附加信号、Windows 族防 BitLocker）；§6 执行顺序（先快照→删→移文件→manifest）→ Task 3 Step 3；§6 勾选/恢复对话框 → Task 3；§7 备份区结构（manifest.txt/info.txt/Boot%04X.bin/bootorder.bin/EFI\kylin\）→ Task 2 + Task 3；§8 ESP 经 `\\?\Volume{GUID}\` 无盘符访问 → `FindPartitionVolByGuid`；无效项备份/恢复语义 → Task 2 BackupSnapshotBootVars（仅快照）+ Task 3 Step 3.5/.6；§10 已定项（恢复内置按钮、手动清、删除所选备份随版）→ Task 3 Step 4。
- **Step 扫描**：每步均为"写一个确定的东西"；判定表给出全部分支与取值；接口块给出全部签名，无 TBD 行。
- **类型一致性**：`BackupSnapshotBootVars` 在 Step 3 有接口修订说明，最终签名以修订为准；`UefiRestoreBootVar`/`UefiRestoreBootOrder` 签名在 Task 1 定义、Task 2 作为回调参数、Task 3 实参传递，三处一致。
- **Review Focus**：6 条每条都有归属任务与验证动作（Task 1 断言 A-G / Task 3 编排与弹窗 / Task 4 复查）。
- **比例**：计划以接口+判定表+执行顺序为主，未转写程序主体；备份模块的递归拷贝/删除为既有模式（参照 CheckBootFile 卷遍历与 V26 的卷路径重试），实现者可自行编写。
