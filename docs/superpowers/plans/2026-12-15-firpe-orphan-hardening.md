# v38「孤儿 ESP 引导目录」清理 — Parked Minor 加固 实现计划

**Goal:** 落实 v38 整支 final review 中用户已批准的 4 个加固项（FM1/FM2/FM4/FM5），不改变 v38 既有对外行为，只做防御性/可测性加固。

**Spec:** v38 规格 `docs/superpowers/specs/2026-12-14-firpe-generic-orphan-esp-cleanup-design.md`（本计划是其 §9/final-review 层面的加固延续）。
**前序:** 计划 `docs/superpowers/plans/2026-12-14-firpe-generic-orphan-esp-cleanup.md`（Task1–4 已完成，整支 final review = Spec=PASS/Quality=APPROVED，0 Crit/0 Imp/6 Minor）。
**FM3/FM6 不改动**（版本串/评审范围属既有 WIP 的表述差异，无需代码变更）。

## 用户批准的 4 个加固项

- **FM4/M1 探测缓存**：`uefi_clean.c EspFindEfiSubdirs` 顶部已算 `winPresent/linuxPresent`，但逐子目录经 `SysStateForFamily` 重复探测系统存在性 → 改为「每族只探测一次」。
- **FM5/M2 补合成断言**：(a) 引用降级——`UefiBootEntry.FilePath` 含 `?` → `REF_UNKNOWN`；(b) 内容判族——把「文件名→族」的纯逻辑抽出，使其可被合成断言直接调用（`bootmgfw.efi→1`、`grubx64.efi/shimx64.efi→2`、仅 `BOOTX64.EFI` 时 `dirname==BOOT`→0 否则 -1）。保留 `orphan_synth_allok=1`。
- **FM2 还原路径校验**：`backup.c BackupRestore` 读取 `info.txt` 的 `subdir=` 值并校验；非法（含 `..`、路径分隔符 `/` `\`、冒号、绝对路径或其它不安全）→ 拒绝该条恢复并写 ASCII 日志行。
- **FM1 非候选置灰**：`main.c EspOrphanProc` 的列表对非候选行由「移除勾选框」改为「行文字置灰/禁用」（自定义绘制）。

## Global Constraints（沿用 v38 验收标准）

- 构建：cwd=`firpe-cleaner-native`，`powershell -ExecutionPolicy Bypass -File build.ps1`，**末行必须为 `== Build OK ==`**。
- 自检：`.\dist\FirpeCleaner64.exe -uefitest` 与 `-lvtest` **退出码 0**（GUI 子系统：`Start-Process -Wait -PassThru` 读 `.ExitCode`）。
- `dist\uefi-test.txt` 必须保持 `fsig_synth_allok=1`、`classify_synth_allok=1`、`verdict_synth_allok=1`、`diskinfo_synth_allok=1`、`orphan_synth_allok=1`（共五断言）。
- 硬约束：先备份后删除、认不出身份不碰、宁漏不删、候选默认不勾选、`\EFI\Microsoft` 无特权、只读探测不写固件/写盘。
- 日志字符串纯 ASCII；源码注释中文；版本号维持 v38（本次加固不改版本）。
- **不执行任何 `git commit`/`git push`**。任务收尾 = 构建 + 自检通过，改动保留在工作区。

## 无提交环境适配（关键）

- 评审包改用 `git stash create` 树 SHA（不动工作区、不产生 commit）：任务前 `BASE=$(git stash create)`（空→`git rev-parse HEAD`），任务后 `HEAD2=$(git stash create)`，`git diff -U10 $BASE $HEAD2 -- <files>` 重定向到本工作区唯一文件。
- `bash.exe` = WSL（Windows 路径不通）。**不要**调用 skill 的 bash 脚本；工作区/评审包手动生成，task-brief 用 Read 读本 plan 的行区间。

---

### Task H1: uefi_clean.c — 探测缓存（FM4）+ 判族/引用合成断言（FM5）

**Files:**
- Modify: `firpe-cleaner-native/src/uefi_clean.c`（仅此一文件）
- Test: `-uefitest` 自检（`RunUefiSelfTest` 内合成断言）

**Interfaces:**
- Consumes（既有，勿改语义）：`EspFindEfiSubdirs`、`ProbeWindowsSystemState`/`ProbeLinuxSystemState`/`SysStateForFamily`、`SubdirFamilyByContent`/`ScanEfiNamesForFamily`、`SubdirRefState`、`OrphanDecide`/`OrphChk`、枚举 `REF_*`/`SYS_*`。
- Produces（供断言调用；均 `static`）：
  - `static int EfiNameKind(const char* fileName);` —— 单个文件名 → `1`(Windows: bootmgfw.efi/bootmgr.efi) / `2`(Linux: grubx64.efi/grubia32.efi/grubaa64.efi/shimx64.efi/shimaa64.efi) / `0`(其它)。
  - `static int FamilyFromFlags(int win, int linux, const char* dirName);` —— `win`→1；否则 `linux`→2；否则 `dirName==BOOT`（大小写不敏感）→0；否则 -1。
  - `static int SysStateFromCache(int family, int winState, int linuxState);` —— `1→winState`、`2→linuxState`、其它→`SYS_ABSENT`。

**Steps:**

- [ ] **Step 1（FM5 抽取纯逻辑）**：把 `ScanEfiNamesForFamily` 内「文件名大小写不敏感匹配签名」抽为 `EfiNameKind`，`ScanEfiNamesForFamily` 改为 `int k=EfiNameKind(fd.cFileName); if(k==1)*win=1; else if(k==2)*linux=1;`。把 `SubdirFamilyByContent` 内「win/linux→族」的合并抽为 `FamilyFromFlags`，`SubdirFamilyByContent` 末段改为 `return FamilyFromFlags(win, linux, name);`。行为完全不变（纯重构）。

- [ ] **Step 2（FM4 缓存）**：`EspFindEfiSubdirs` 顶部把 `winPresent/linuxPresent` 改为保留完整三态：`int winState=ProbeWindowsSystemState(); int linuxState=ProbeLinuxSystemState();`，`winPresent=(winState==SYS_PRESENT)` 等仍用于 `genericHasOtherValidSys`。逐子目录处 `sysState = SysStateForFamily(fam);` 改为 `sysState = SysStateFromCache(fam, winState, linuxState);`。**每族探测仅一次**（`ProbeWindowsSystemState`/`ProbeLinuxSystemState` 各调用一次）。`SysStateForFamily` 若无其它调用点则删除（避免死代码）；如有保留。

- [ ] **Step 3（FM5 合成断言）**：在 `RunUefiSelfTest` 的 v38 `orphan_synth_allok` 段内追加断言（保持 `fprintf(f,"orphan_synth_allok=%d\n", pass?1:0);` 单行输出末尾）：
  - 内容判族（不读盘）：
    - `EfiNameKind("bootmgfw.efi")==1`、`EfiNameKind("bootmgr.efi")==1`、`EfiNameKind("BOOTMGFW.EFI")==1`；
    - `EfiNameKind("grubx64.efi")==2`、`EfiNameKind("shimx64.efi")==2`、`EfiNameKind("grubaa64.efi")==2`；
    - `EfiNameKind("BOOTX64.EFI")==0`、`EfiNameKind("readme.txt")==0`；
    - `FamilyFromFlags(1,0,"ubuntu")==1`、`FamilyFromFlags(0,1,"ubuntu")==2`；
    - `FamilyFromFlags(0,0,"BOOT")==0`、`FamilyFromFlags(0,0,"boot")==0`、`FamilyFromFlags(0,0,"custom")==-1`；
    - `FamilyFromFlags(1,0,"custom")==1`（win 优先）。
  - 引用降级（`SubdirRefState`，不读盘）：构造局部 `UefiBootEntry` 数组：
    - 条目 A：`HasFilePathNode=1`，`FilePath="\\EFI\\foo\\boot.efi"`，name=`foo` → `SubdirRefState(&A,1,"foo")==REF_FOUND`；
    - 条目 B：`HasFilePathNode=1`，`FilePath="\\EFI\\?oo\\boot.efi"`（含 `?`，无精确前缀）→ name=`foo` → `==REF_UNKNOWN`；
    - 条目 C：`HasFilePathNode=0`，`FilePath="\\EFI\\foo\\x.efi"` → name=`foo` → `==REF_NONE`（不构成引用）；
    - 条目 D：`HasFilePathNode=1`，`FilePath="\\EFI\\bar\\x.efi"` → name=`foo` → `==REF_NONE`；
    - 条目 E：`HasFilePathNode=1`，`FilePath="\\EFI\\FOO\\boot.efi"`（大小写不敏感）→ name=`foo` → `==REF_FOUND`。
  - **输出仍只有原有那行 `orphan_synth_allok=1`**（追加断言并入同一 `pass` 变量）。

- [ ] **Step 4 构建+自检**：`build.ps1` 末行 `== Build OK ==`；`-uefitest`/`-lvtest` 退出码 0；`dist\uefi-test.txt` 五断言全 1，且 `== ESP EFI subdirs (read-only) ==` 段存在。

**验证要点（Review Focus 对应）**：Step 3 覆盖 Review Focus #5（引用降级 `?`→UNKNOWN）与 #2（内容判族 bootmgfw/grubx64/shimx64）；Step 2 覆盖 FM4 探测只一次。

---

### Task H2: backup.c — `BackupRestore` 子目录名校验（FM2）

**Files:**
- Modify: `firpe-cleaner-native/src/backup.c`（仅此一文件；`backup.h` 无需改）
- Test: 无单测框架；由构建 + `-lvtest`（含 backup 自检路径，如无则至少构建通过）覆盖，重点为逻辑自证与代码审查。

**Interfaces:**
- Consumes：`BackupEntry.Subdir`、既有 `bak_log_err`（ASCII 日志）。
- Produces：`static int subdir_name_safe(const char* s);` —— 安全返回 1，否则 0。

**Steps:**

- [ ] **Step 1（安全判定纯函数）**：新增 `static int subdir_name_safe(const char* s)`：安全返回 1。不安全（返回 0）条件：`s==NULL` 或空串（空串按不安全处理——`BackupRestore` 已有 `sd = Subdir[0]?Subdir:"kylin"` 兜底，空串分支不应走到此校验，见 Step 2）；长度 `>=64`；含任一分隔/非法字符 `/ \ : * ? " < > |`；等于 `.` 或 `..`；含子串 `..`；首字符为空白或路径分隔（已含）。用 `strlen`/`strchr`/`strstr` 实现，纯 ASCII，不读全局、无副作用。

- [ ] **Step 2（接入 `BackupRestore`）**：在 `BackupRestore` 内、计算 `sd` 之后、**使用 `sd` 拼接任何路径之前**加校验：
  ```
  if (!subdir_name_safe(sd)) {
      bak_log_err("restore reject unsafe subdir");
      return -1;            /* 拒绝该条备份的恢复 */
  }
  ```
  `sd` 仍沿用既有 `const char* sd = be->Subdir[0] ? be->Subdir : "kylin";`（空串回退 kylin，安全）。注意：校验点须在 `sd` 定义之后、`snprintf(src,...)` 之前。允许值 `none`（无文件备份）通过校验——源目录 `<root>\<dir>\EFI\none` 不存在，`GetFileAttributes` 失败→无操作，行为不变。
  （Ruling：本条拒绝「整条备份恢复」并 `return -1`（在校验后立即返回，不执行固件变量回写）；理由=最安全、最贴合「拒绝该条恢复」措辞。若误判：被篡改条目本可回写固件快照而一并被拒；此类条目极罕见。）

- [ ] **Step 3 构建+自检**：`build.ps1` 末行 `== Build OK ==`；`-uefitest`/`-lvtest` 退出码 0；五断言仍全 1。

**验证要点**：`subdir=` 含 `..`/`\`/`/`/`:` → 拒绝且写 ASCII 日志；合法名/`kylin`/旧备份缺省（`BackupList` 默认 `kylin`）→ 正常恢复；`none` 通过校验但无实际文件拷贝。

---

### Task H3: main.c — 非候选行文字置灰（FM1）

**Files:**
- Modify: `firpe-cleaner-native/src/main.c`（仅此一文件）
- Test: `-lvtest`（列表/对话框相关自检）+ 构建通过；重点代码审查。

**Interfaces:**
- Consumes：`EspOrphanProc`（列表对话框 WndProc）、`orphan_row_selectable(row)`（既有）、`g_orphanCtx.items[row].candidate`。
- Produces：无新对外符号（新增 `NM_CUSTOMDRAW` 分支 + 语句）。

**Steps:**

- [ ] **Step 1（自定义绘制置灰）**：在 `EspOrphanProc` 的 `case WM_NOTIFY:` 中保留既有 `LVN_ITEMCHANGING` 逻辑，新增 `NM_CUSTOMDRAW` 处理：
  - `CDDS_PREPAINT` → `SetWindowLongPtrA(hwnd,DWLP_MSGRESULT,CDRF_NOTIFYITEMDRAW); return TRUE;`
  - `CDDS_ITEMPREPAINT` → `int row=(int)((NMLVCUSTOMDRAW*)lp)->nmcd.dwItemSpec;` 若 `!orphan_row_selectable(row)` 则 `((NMLVCUSTOMDRAW*)lp)->clrText = RGB(128,128,128);`（灰色）并 `SetWindowLongPtrA(hwnd,DWLP_MSGRESULT,CDRF_DODEFAULT); return TRUE;`。
  - 其它 stage 落到 `break`（默认处理）。
  - 需 `#include <commctrl.h>` 已存在（既用 `WC_LISTVIEWA`/`NMLISTVIEW`，无需新增头）。

- [ ] **Step 2（移除「隐藏勾选框」实现，改为置灰）**：在 `WM_CREATE` 的行初始化循环里删除「非候选行 → `LVM_SETITEMSTATE` 置 `LVIS_STATEIMAGEMASK` 为 0（隐藏勾选框）」的分支（即 `if (!o->candidate) { ... }` 整块）。非候选行的禁选**仍由既有 `LVN_ITEMCHANGING` 守卫保证**（`orphan_row_selectable(row)==0` → 拒绝任何勾选态变更）；候选行默认未勾选、可勾不变。
  （Ruling：按 FM1「改用 TEXT 置灰 instead」字面执行——移除隐藏勾选框机制，以文字置灰表达禁用；禁选仍由守卫保证。若误判：非候选行会显示一个不可勾选的灰字勾选框，属外观差异，无功能风险。）

- [ ] **Step 3 构建+自检**：`build.ps1` 末行 `== Build OK ==`；`-uefitest`/`-lvtest` 退出码 0；五断言全 1。

**验证要点**：非候选行文字灰、仍不可勾选；候选行文字正常、可勾选且默认未勾；`IDD_ORPHAN_DO` 只统计候选且已勾选行不变。

---

## 收尾

- 全部任务完成后：整支 final re-review（一次判定，最强 reviewer），收集 `Ruling:` 行，残项裁定留档。
- 更新 ledger（`.superpowers/sdd/2026-12-15-firpe-orphan-hardening/progress.md`）与 todo。
- 最终复验：build `== Build OK ==`；`-uefitest`/`-lvtest` 退出码 0；五断言全 1。**不 commit/push。**
