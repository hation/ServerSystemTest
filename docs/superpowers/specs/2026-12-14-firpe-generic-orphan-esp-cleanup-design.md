# v38 设计：通用「孤儿 ESP 引导目录」清理（替代麒麟专用按钮）

日期：2026-12-14
状态：待评审（用户 2026-12-14 在对话中批准方向：「按这个方案来，认不出身份的目录先不碰」）
关联：v36《无启动项时备份+清理 ESP 麒麟引导文件》`2026-12-13-...`（v36 节）、v33 麒麟 NVRAM 启动项真删、v31②强制删除开关
影响文件：`firpe-cleaner-native/src/uefi_clean.c`、`uefi_clean.h`、`main.c`、`backup.c`、`backup.h`、`dist/README.txt`

## 1. 背景与问题

v36 新增了「清理麒麟引导文件」按钮，解决的问题是：**麒麟盘的分区已被清掉，但麒麟的 `\EFI\kylin` 引导目录仍残留在（被挂到）Windows 盘的 ESP 上**，固件在无对应 NVRAM 项时仍会从 ESP 文件枚举出 kylin，导致 BIOS 启动菜单里挥之不去。

v36 的实现是**麒麟专用**的：

- `EspFindKylinVols`（`uefi_clean.c`）硬编码 `EFI\kylin`；
- `BackupCopyKylinFiles` / `BackupRemoveKylinFiles`（`backup.c`）硬编码 `EFI\kylin`；
- 按钮文案/日志/消息全部写死「麒麟」。

用户指出：这套逻辑本质上是通用的——**「一个属于某操作系统的 ESP 引导目录，其所属系统已不存在，且没有任何启动项再引用它」→ 就是残留，可清理**。麒麟只是其中一个实例。同一个问题也会出现在别的名字（`\EFI\ubuntu`、`\EFI\debian`、`\EFI\Microsoft` 等）上。用户提出把专用按钮**泛化为「通用清理」**，并明确三条边界：

1. **认不出身份的目录，先不碰**（只有能识别归属的目录才可能成为候选）；
2. **不对 Microsoft 开特权**：`\EFI\Microsoft` 走**同一套**存在性检查，若 Windows 被确证不存在，它同样可删（"Win也不是绝对就有的…如果win不满足，也是可以删的"）；
3. **宁漏不删**、**先备份后删除、确保可完全恢复**。

用户同时提到：v36 麒麟按钮是「专门处理引导区被挂错」的兜底手段，**如果后续确认麒麟相关已彻底清干净，这个专用按钮就可以删掉**——本方案即以通用按钮**取代**它（而非并存）。

## 2. 目标

新增／改造为**通用「孤儿 ESP 引导目录」清理**能力：

- 扫描所有 ESP 分区上的 `\EFI\<name>` 一级子目录，逐个判定是否属于「孤儿」；
- 对判定为孤儿的目录：**二次确认 → 先备份（写 manifest，可恢复）→ 再删 ESP 上该目录子树**；
- 只删识别出归属、且确证所属系统不存在、且无任何启动项引用的目录；
- 恢复链路复用既有「恢复备份」对话框（`BackupRestore` + `hasfiles=1`）。

## 3. 非目标

- 不重建、不恢复任何启动项；不写固件变量（本功能全程 `nums=NULL,count=0`，同 v36）；
- 不删任何磁盘分区（仅删 ESP 上的引导目录文件）；
- 不改动 `ExecuteBootDeletion`（勾选删除链路）、`UefiCleanupInvalid`、无效启动项判定表；
- 不改 v36 已实现的「麒麟族勾选删除时移动 ESP 文件」链路的行为（仍按 `\EFI\kylin` 处理）；
- 不引入 CLI 入口（沿用 v31② 原则：无备份编排的删除不开放）。

## 4. 硬约束（不可违反）

1. **先备份后删除**：`BackupCreate` → 拷贝成功（文件数 > 0）→ `BackupFinalize(hasFiles=1)` 全绿，**才**执行删除；任一步失败 → 跳过该目录、不删（宁漏不删）。
2. **可完全恢复**：备份目录 + manifest 登记后，可经「恢复备份」把该 `\EFI\<name>` 子树原样回拷到原 ESP。
3. **认不出身份不碰**：目录名/内容无法归入已知族 → 直接跳过，不列候选。
4. **无引用才删**：当前 NVRAM 中**任一** `Boot####` 引用了该目录下的文件 → 跳过。
5. **所属系统必须「确证不存在」**：探测为「存在」或「无法确认」→ 跳过。
6. **默认不勾选**：候选目录默认全部**未勾选**，用户须逐个显式勾选。
7. 只读探测不得写固件/写盘；日志纯 ASCII；源码注释中文；版本号必须递增。

## 5. 设计

### 5.1 候选判定（核心规则）

一个 ESP 上的一级子目录 `\EFI\<name>` 成为候选，**当且仅当同时满足**：

- **(R1) 可识别身份**：`<name>`（大小写不敏感）能唯一归入一个已知族（见 5.2）；
- **(R2) 无启动项引用**：当前枚举到的**所有** `Boot####` 中，**没有任何一条**的 `FilePath` 指向该目录（见 5.4）；
- **(R3) 所属系统确证不存在**：按族探测该操作系统**确证不在本机**（见 5.3；「存在」或「无法确认」都判否）。

三条全中 → **候选**（默认未勾选）；否则 → 不作为候选展示（或展示但禁选并给出原因，见 5.6）。

> 关键取舍：R3 是最保守、也最关键的一道闸。**只有「确证不存在」才放行**；任何探测不确定（读不到、被加密、不可挂载、逻辑无法覆盖）都落到「保留」。

### 5.2 目录身份识别（R1）——尽可能广覆盖

用户要求「尽可能多地识别系统，做好兼容」。识别分两步：**先查名字表**（命中即归族）；**再按内容兜底**（名字表未命中时，读该目录内 `.efi` 文件名判族）。两步都认不出 → 跳过（「认不出身份的目录先不碰」）。

**族只有两大类：`Windows` 与 `Linux`。** 原因：只有这两类能可靠探测「系统是否仍在」；其余系统（macOS/BSD/ChromeOS 等）在 WinPE 下无从证其不存在，识别了也不能删，故**不纳入**（见 5.3）。

**步骤一：名字表（整名、大小写不敏感）。** 东方不亮西方亮：命名空间很大，故名字表**尽量列全、宁多勿漏**——多列一个名字，最坏也只是「永不命中→跳过」，无害：

| 族 | 目录名 |
|---|---|
| **Windows** | `Microsoft` |
| **Linux（含全部发行版与国产 Linux，统一归此族）** | **通用/引导器**：`grub`、`systemd`<br>**RedHat 系**：`redhat`、`rhel`、`centos`、`fedora`、`rocky`、`almalinux`、`alma`、`oracle`、`scientific`、`opensuse`、`opensuse-leap`、`suse`、`sles`、`mageia`<br>**Debian 系**：`debian`、`ubuntu`、`mint`、`linuxmint`、`kali`、`pop`、`pop_os`、`elementary`、`zorin`、`raspbian`<br>**Arch 系**：`arch`、`archlinux`、`manjaro`、`endeavouros`、`garuda`<br>**其它**：`gentoo`、`nixos`、`alpine`、`void`、`slackware`、`solus`、`clear`<br>**国产**：`kylin`、`neokylin`、`openkylin`、`uos`、`deepin`、`dde`、`openeuler`、`euler`、`euleros`、`fangde`、`redflag`、`hongqi`、`isoft`、`puhua`、`sugon`、`yiming`、`zt`、`zteg` |

**步骤二：内容兜底（名字表未命中时读目录内 `.efi` 文件名）**
- 含 `bootmgfw.efi` / `bootmgr.efi` → Windows 族；
- 含 `grubx64.efi` / `grubia32.efi` / `grubaa64.efi` / `shimx64.efi` / `shimaa64.efi` → Linux 族；
- 仅含 `BOOTX64.EFI` 等回退镜像、或无 `.efi` → 见 Generic；
- 都认不出 → **跳过**。

**`\EFI\BOOT`（Generic，及内容仅含回退镜像者）**：归属不定（可能是任一系统的回退拷贝）；**判定保守化**——除 R2 外，还要求「本机不存在任何仍有效的 Windows/Linux 系统族目录」才可候选；否则跳过。（builder's call，见 §9。）

> 说明：名字表 + 内容兜底**只影响「认不认得出」**，不放松删除门槛——认出后仍必须过 R2（无引用）+ R3（确证系统不存在）才成候选，且默认不勾选、先备份后删除。故「尽量广识别」与「宁漏不删」不冲突，反而扩大了可安全清理的覆盖面。

### 5.3 所属系统存在性探测（R3）

沿用 v36/v30 的「只读、多信号、宁漏不删」思路，分族探测：

- **Linux 族（含 Kylin、统信 UOS、Deepin、openEuler、CentOS、Ubuntu、RedHat、openSUSE… 全部发行版）**：复用既有逻辑，探测粒度是**「本机是否存在 Linux」**（不逐发行版）——
  - 分区内容证据：`g_exGptParts` 中 `linuxfs`/`linuxlvm` 分区逐个 `ProbeLinuxFsSignature`（三态：1=有 fs、0=确证为空、-1=无法确认）；
  - 卷标志证据：`ProbeLinuxVolumeFlagEx`（`boot\grub`、`etc\kylin-release`，可扩展更多正信号，如 `etc\os-release`）；
  - 聚合：**任一确证存在（含卷标志命中）→ 存在**；否则**任一无法确认 → 无法确认**；全部确证为空且无 Linux 分区 → 不存在。
  - 所有发行版名（`\EFI\ubuntu`、`\EFI\centos`、`\EFI\uos`…）**共用同一 Linux 存在性结论**。
  - **为何不逐发行版判存在**：WinPE 原生不挂载 ext4/XFS，无法读 `/etc/os-release` 判定「只剩 Kylin、已无 Ubuntu」；逐发行版存在性**不可靠**，强行做会削弱「确证」二字。故**统一按「Linux 是否存在」判定**。副作用：本机尚有任一 Linux 系统时，其余 Linux 族残留目录一律**保留**（宁漏不删）；这是有意取舍。（builder's call，见 §9。）

- **Windows 族**（新增探测，v36 起 `UefiClassifyEntries` 为防 BitLocker 误判**故意不探 Windows**，本功能必须新增一个**独立的、保守的** Windows 不存在探测）：
  - **存在证据**：任一**已挂载卷**含 `Windows\System32\`（或 `Windows\System32\ntoskrnl.exe`）→ Windows 存在；
  - **不存在证据**：所有已挂载卷均无该目录，**且**不存在任何「无法检查、却仍可能藏有 Windows 的卷/分区」；
  - **无法确认**：存在任一「不可检查」对象——未能挂载成卷的 NTFS/`basic` 分区、被 BitLocker/EFS 锁定而打不开的卷、`GetFileAttributesA` 返回访问被拒的卷——一律判「无法确认」，**保留**。
  - **探测函数独立于 `UefiClassifyEntries`**：不改后者（其 `SystemExists` 判定与「Windows 保持 -1」的既有语义不动），新函数只服务本功能。（builder's call，见 §9。）

- **Generic（`\EFI\BOOT`）**：无独立系统；其可删性由「R2 + 见 5.2 附加条件」决定。

### 5.4 启动项引用检测（R2）

- 遍历 `g_uefiResult.Entries[0..EntryCount)`，对每条已解析的 `Boot####`：
  - `FilePath` 含 `\EFI\<name>\`（大小写不敏感）→ **判定被引用**。
  - `FilePath` 含 `?`（解析时非 ASCII 被替换，文件名无法复原）→ **无法排除引用**，视为「可能引用」→ **阻断**（保守）。
  - 无 `FilePath` 节点（`HasFilePathNode=0`）→ 该条不含文件引用，不构成引用。
- 只要有**任一条**被引用/可能引用 → R2 fails → 该目录非候选。
- 注：引用检测只看**当前** NVRAM；已删的 `Boot####` 不留痕（v33 场景即如此）。
- **前置门（不可读即不候选）**：若固件启动项**不可读**（`UefiCleanResult.FirmwareReadable==0` 或 `Degraded==1`），则「无引用」**无法确证**——此时**一律不产生候选**，`reason=firmware_unreadable`。即「空集恒通过」**不成立**：无法读取启动项 ≠ 没有引用。这堵住「宁漏不删」在真实降级环境被绕过的口子。

（决策 §5.9-2）

### 5.5 备份与删除（通用化）

把 v36 的麒麟专用文件操作泛化为「按 ESP 相对子目录名参数化」：

- `backup.c` / `backup.h` 新增（或改造）：
  - `int BackupCopyEfiSubdir(const char* bakDir, const char* espVol, const char* subdir);` —— 递归拷贝 `<espVol>EFI\<subdir>` → `<bakDir>\EFI\<subdir>`，返回文件数（>=0），失败负值；语义同现 `BackupCopyKylinFiles`（源不存在返回 0、父目录 `EFI` 先补建）。
  - `int BackupRemoveEfiSubdir(const char* espVol, const char* subdir);` —— 递归删 `<espVol>EFI\<subdir>` 子树，`delete_tree` + 删顶层目录；语义同现 `BackupRemoveKylinFiles`。
- 现 `BackupCopyKylinFiles` / `BackupRemoveKylinFiles`：**改造为带 `subdir` 参数的通用函数并就地更新既有调用点**（`main.c` 的 `ExecuteBootDeletion` L1703/L1721 与 v36 路径 L1866/L1879 传 `"kylin"`）；不留旧名包装，避免双份实现。（builder's call，见 §9。）
- 编排（新增 `main.c` 函数，如 `ExecuteGenericOrphanClean`）逐候选目录：
  1. `BackupCreate(gid, NULL, 0, bakDir, ...)`（失败 → 跳过）；
  2. `BackupCopyEfiSubdir(bakDir, vol, subdir)`（`<=0` → `delete_dir_tree(bakDir)` 清半成品 + 跳过）；
  3. `BackupFinalize(bakDir, gid, NULL, 0, 1)`（失败 → 保留备份目录 + 提示 + 跳过）；
  4. **仅当以上全成功** → `BackupRemoveEfiSubdir(vol, subdir)`（失败 → 原文件仍在 ESP + 跳过）。
- **不写固件**：全程 `nums=NULL,count=0`。

### 5.6 只读扫描与 GUI

- **只读扫描**（`uefi_clean.c`/`.h`）新增：
  - `int EspFindEfiSubdirs(const UefiBootEntry* entries, int entryCount, ...)`：**显式接收启动项列表**（不隐式读 `g_uefiResult`；调用方传 `g_uefiResult.Entries/EntryCount`，自检传局部扫描结果），遍历 `g_exGptParts` 中 ESP，经 `FindPartitionVolByGuid` 取卷路径，枚举 `<vol>EFI\` 下一级子目录，输出 `{vol, 分区GUID, 子目录名, 文件数, 族, candidate, reason}` 列表。纯只读。
  - **回传所有「身份可识别」的一级目录**（含 `candidate=0` 者），**不只回传候选**。
  - 候选判定（5.1–5.4）拆成**纯函数**：`OrphanDecide(name, family, refState, sysState, fwReadable, genericHasOtherValidSys) → {candidate, reason}`，入参为**预计算**枚举——`refState ∈ {ref_none, ref_found, ref_unknown}`、`sysState ∈ {absent, present, unknown}`——不读全局、无副作用（供 §6 自检断言）。`EspFindEfiSubdirs` 负责「枚举 + 预计算 refState/sysState + 调 `OrphanDecide`」。
  - `reason` 取值（ASCII）：`ok` / `boot_ref` / `boot_ref_unknown` / `unknown_identity` / `system_present` / `cannot_confirm` / `firmware_unreadable`。
  - （决策 §5.9-3）
- **自证**（`RunUefiSelfTest`）：在 `== ESP EFI files (read-only) ==` / `== ESP kylin files (read-only) ==` 段之后、合成断言段之前，输出新段，如
  ```
  == ESP EFI subdirs (read-only) ==
  EspSubdir[0]: vol=\\?\Volume{...}\ name=Microsoft files=42 family=Windows candidate=0 reason=system_present
  EspSubdir[1]: vol=\\?\Volume{...}\ name=kylin     files=9  family=Kylin   candidate=1 reason=ok
  ```
  纯只读。
- **GUI 分层**（`main.c`）：把现有「清理麒麟引导文件」按钮**改造/替换**为**通用清理**入口，并按「三级优先级」重排按钮区（5.7）：
  - 点击 → 后台 `Worker` 只读扫描 → 弹**目录列表对话框**：**列出全部「身份可识别」的一级目录**（每行：ESP 卷 / 目录名 / 族 / 文件数 / 判定 / 原因）；**候选行可勾选、默认未勾选**；**非候选行灰色禁选**并在「判定」列显示原因（与 v29 picker「灰色不可勾选 + 右侧判定给出原因」一致）；
  - 确认 → `ExecuteGenericOrphanClean` 对勾选项逐项「先备份后删除」；
  - **「未发现可清理的残留引导目录」的提示条件 = 无候选**（即使列表里仍有非候选行）。（决策 §5.9-4）
- 文案/日志由「麒麟」改为通用措辞（如「清理残留引导目录」）；日志前缀 `V36 esp kylin` → 通用前缀。

### 5.7 按钮分层（优先级）

按用户要求突出主次，避免误导：

| 层级 | 按钮 | 定位 | 变更 |
|---|---|---|---|
| 1（主） | **清除** | 常规清磁盘 | 不动 |
| 2 | **清理残留启动项** | 出问题后（勾选删除 NVRAM 项） | 不动 |
| 3（兜底，弱化） | **通用清理**（原「清理麒麟引导文件」） | 引导区被挂错/文件残留兜底 | 改造 + **字号/尺寸调小、弱化视觉权重** |

- tier-3 按钮文案改为通用（建议「清理残留引导目录…」），**宽度/高度调小**、与上方按钮拉开层级（builder's call：具体尺寸见 §9）。
- 现 `LayoutControls` 中 `g_espKylinBtn` 位置作相应调整。

### 5.8 恢复

复用既有「恢复备份」对话框，但 `BackupRestore` **必须改造**：现实现把 `bakDir\EFI\kylin` 硬编码（`backup.c` 第 517/518 行），而 manifest 行格式 `<date>|<dir名>|<guid>|<bootnums>|<hasfiles>` **不含原始子目录名** → 若不记录，恢复 `\EFI\Microsoft`/`\EFI\ubuntu` 会**静默回拷零文件**（源 `bakDir\EFI\kylin` 不存在 → 跳过、无报错），使硬约束 §4.2 失效。

**决策（§5.9-1）**：备份时把原始子目录名落盘，恢复时按它回拷：

- `BackupCreate` 写入的 `info.txt` 新增一行 `subdir=<name>`（无子目录/无效项场景写 `subdir=none`）；
- `BackupEntry` 新增 `char Subdir[64]`；`BackupList` 解析 `subdir=` 行；**旧备份无该行时默认 `kylin`**（v33–v37 的 `hasfiles=1` 备份全是麒麟，此默认是准确的兼容语义，非兼容 hack）；
- `BackupRestore` 由硬编码改为按 `be->Subdir` 回拷到 `<espVol>EFI\<subdir>`；
- **manifest 行格式不变**（子目录名走 `info.txt`，不动 manifest）。

对 v36 麒麟路径与 v38 通用路径**同一套**恢复逻辑，二者皆可完全恢复。

### 5.9 builder-check 已决项（设计者定夺）

评审者提出的 4 个「动手前必须弄清」的问题，均按「宁漏不删 + 可完全恢复」原则由设计者定夺，无需用户裁决：

1. **恢复如何得知原始子目录名** → 备份 `info.txt` 记 `subdir=`，`BackupEntry.Subdir` + `BackupRestore` 按它回拷；旧备份默认 `kylin`。见 §5.8。
2. **固件不可读/降级时 R2** → 视为「无法确证无引用」→ **一律不产生候选**，`reason=firmware_unreadable`。见 §5.4。
3. **判定切分与自检取数** → 判定拆为纯函数 `OrphanDecide(...)`；`EspFindEfiSubdirs` 显式接收 `entries` 列表；自检用**局部** `UefiScanEntries(&r)` 的结果构造输入，不依赖 `g_uefiResult`。见 §5.6。
4. **对话框列哪些目录** → 列出**全部身份可识别**目录（非候选灰色禁选 + 原因）；「未发现」提示条件 = **无候选**。见 §5.6。

（用户补充要求「尽可能多支持识别其他系统、做好兼容」后追加定夺）：

5. **识别广覆盖** → 名字表**尽量列全**（Windows 单列；Linux 覆盖 RedHat/Debian/Arch 系及国产麒麟·统信 UOS·Deepin·openEuler·方德·红旗·普华等）+ **内容兜底**（按目录内 `.efi` 文件名判族）。名字匹配**整名大小写不敏感**；未命中内容也认不出 → 跳过。见 §5.2。
6. **族只分 Windows / Linux 两类** → 只有这两族能可靠探测存在性；macOS/BSD 等不纳入（识别了也删不了）。见 §5.2/§5.3。
7. **Linux 存在性不逐发行版** → WinPE 不挂载 ext4/XFS，无法读 `/etc/os-release`；统一按「本机是否存在任一 Linux」判定。副作用：本机尚有 Linux 时其余 Linux 族残留一律保留（宁漏不删，有意取舍）。见 §5.3。

## 6. 自检与验证

- 保留既有合成断言：`fsig_synth_allok` / `classify_synth_allok` / `verdict_synth_allok` / `diskinfo_synth_allok`。
- 新增 `orphan_subdir_synth_allok`：用固定输入调用候选判定纯函数（身份识别 + 引用检测 + 存在性聚合），断言典型用例结论正确（认不出→否；被引用→否；系统存在→否；三条件全中→是），并写入 `-uefitest` 文件。
- 构建绿（x86/x64）；`-uefitest` / `-lvtest` 退出码 0。
- `dist/uefi-test.txt` 出现 `== ESP EFI subdirs (read-only) ==` 段，且既有断言全绿。
- 人工验证：候选对话框默认未勾选；对「已确证系统不存在且无引用」的目录可勾选；勾选后「先备份→再删除」；恢复备份可回拷。

## 7. 版本与交付

- `dist/README.txt`：首行 `v37 → v38`，新增 `v38 changes (...)` 段，说明「麒麟专用按钮 → 通用孤儿 ESP 引导目录清理」、候选判定三条件、默认不勾选、先备份后删除可恢复、Microsoft 不再豁免。
- 产出 `dist\FirpeCleaner-Native-v38.zip`（10 条目，反斜杠分隔，布局同 v37）。
- **不提交**（按用户要求）。

## 8. 风险与回退

- **Windows 不存在误判**：最大风险。缓解：存在任何不可检查的卷/分区即判「无法确认」→ 保留；R2 已挡住「仍有 `\EFI\Microsoft` 启动项」的常见情形。默认不勾选 + 先备份，构成第二、三道防线。
- **身份表覆盖不全**：名字表 + 内容兜底后仍未识别的目录一律跳过，只漏不误删；多列名字无副作用。
- **`\EFI\BOOT` 误删**：其归属不定，附加「无其它有效系统族」条件；仍不确定则跳过。
- **回退**：本功能为新增入口 + 通用化文件操作；回退即恢复 v36 麒麟按钮与其专用函数。

## 9. 留给实现者（builder's calls）

1. **Windows 不存在探测的具体实现**：卷/分区的可检查性如何界定（哪些 `gpt_kind` 视为「可能藏 Windows」、如何识别 BitLocker/访问被拒）——只要保持「不确定即保留」即可。
2. **`\EFI\BOOT`（Generic）**：是否纳入本轮、其附加条件的精确表述。
3. **名字表名单与内容签名集合**：§5.2 的名单/`.efi` 签名可继续增补（整名匹配的实现细节，如大小写不敏感比对）；「Linux 统一族、不逐发行版判存在」已定，勿再细分。
4. **文件操作函数签名**：通用化是「新增通用函数 + 删除旧包装」还是「原地改签名」，以及 `subdir` 校验（禁止 `..`、空串、含路径分隔符）。
5. **GUI 细节**：候选对话框的控件形态（ListView/多选）；tier-3 按钮的具体文案与尺寸/字体。
6. **是否保留 v36 的 `EspFindKylinVols` 只读诊断段**（可保留用于回归对比，或随通用段一并替代）。
7. **标识符命名**：`IDC_ESPKYLIN`/`g_espKylinBtn`/`WM_APP_ESPKYLIN_DONE` 等是否改名为通用名。
