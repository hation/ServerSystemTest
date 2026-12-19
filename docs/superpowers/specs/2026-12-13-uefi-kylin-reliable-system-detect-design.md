# V30 设计：麒麟(Linux)系统存在性 —— 可靠检测（改判据）

日期：2026-12-13
项目：FirPE Disk Cleaner（纯 C + TCC 原生 Win32，WinPE/FirPE 可用）
增量针对：`firpe-cleaner-native`（仅此项目）
前置增量：V29（诊断可观测性 + 勾选对话框展示友好化），已完成。

## 1. 背景与问题

V29 让 `-uefitest` 输出了逐条分类、真实 GPT 分区类型、Linux 卷标志探测。
目标机回传（`uefi-test.txt`）现已**唯一确定**了根因，不是数据缺口：

```
GptPart[4]: disk=1 start=536869863424 type=0FC63DAF-... kind=linuxfs  linux=1
GptPart[5]: disk=1 start=537943605248 type=E6D6D379-... kind=linuxlvm linux=1
LinuxProbe=0 vol="" reason="none"
Classify[Boot000B]: family=2 file=1 sys=1 deletable=0 reason=kylin_has_system
Classify[Boot000C]: family=2 file=1 sys=1 deletable=0 reason=kylin_has_system
```

**同一次回传日志中的关键旁证**（说明这不是数据缺口）：

```
Boot000B: filepath="\EFI\kylin\shimx64.efi" filecheck=exists     ← 引导目标文件仍在 ESP 上
Boot000C: filepath="\EFI\kylin\grubx64.efi" filecheck=exists     ← 同上
GptPart[4]: kind=linuxfs  linux=1   (disk=1, start≈536.9GB)      ← Linux 文件系统分区仍在
GptPart[5]: kind=linuxlvm linux=1   (disk=1, start≈537.9GB)      ← Linux LVM 分区仍在
```

即：**当前这份日志里，麒麟引导项的目标执行程序、以及两个 Linux 分区都还在**。
所以"把没有的识别为有的"的这一条，用本日志**尚不能坐实**；能坐实的是判据
**本身不可靠**（见下）。修复方向不变：把判据从"类型标签"换成"真实内容/自身证据"，
并务必再取一次**清除分区之后**的新日志做闭环。

### 用户提出的原则（本增量采纳）

> "他既然有引导，那么引导最终肯定会指向一个启动执行程序的，但是如果现在这个
>  执行程序没有了，那不就意味着没了。"

采纳为**可靠判据的一条**：启动项最终指向一个**引导执行程序**（`FilePath`，如
`\EFI\kylin\shimx64.efi`）；若它**确证不存在**，该启动项已无处可引导 → 判"无系统"→ 可删。
这与 UEFI 清理的通行做法一致（"boot entry refers to a PARTUUID / file that no longer
exists → stale"）。

### 联网核实（Kylin 专属标记）

用户问"麒麟有没有专属标记"。核实结果：**麒麟的专属标记全部位于根文件系统内部**——
`/etc/kylin-release`、`/etc/.kyinfo`、`/etc/kylin-version/kylin-system-version.conf`、
以及 `/etc/os-release` 里的 `NAME="Kylin"` / `ID=kylin`。这些**WinPE 下不可达**
（ext4/LVM 未挂载，需自写 ext4/LVM 解析，成本过高）。因此"读根分区里的麒麟标记"
**不作为本增量的判据**；可用的可靠证据只有两条：**（a）引导目标执行程序是否存在；
（b）Linux 分区里是否真有文件系统超级块**（见 §3）。

即：`Boot000B/C`（麒麟引导项）被判 `SystemExists=1`，**唯一依据是"现存分区表里有
一条 Linux 文件系统类型 GUID 的分区"**（`uefi_clean.c` L693-698）。这是一条
**不可靠判据**：

- 它读的是分区的**类型标签**（GPT PartitionType GUID），不是分区里的**真实内容**。
- 类型标签是"用户曾把它标成 Linux 文件系统"，等同于"曾经装过/曾格式化过"，
  **不蕴含"现在这里确实存在一个可用的 Linux 文件系统"**。
- 用户已在目标机上删除了麒麟系统的磁盘分区；但类型标签可能仍存在（残留/未清），
  于是被判"还有系统"→ `BlockReason=kylin_has_system` → `Deletable=0` → 无法删除。

用户原话（本次指令）：
> "你自己得找到一个靠谱的检查方案核实真实有系统，才保留，不要用不靠谱的方案，
>  把没有的识别为有的。"

用户症状（两条，同一根因）：
1. 麒麟引导项**删不掉**（被判"还有系统"）。
2. 勾选对话框里**没有任何一条能勾选**（15 条全 KEEP → 无复选框 → 无法测试删除流程）。

## 2. 目标 / 非目标 / 反对目标

### 目标（本增量）
1. **把"是否有系统"的判据从"类型标签"换成"分区内容的真实证据"**：只有在一个
   Linux 类型分区里**实际读到一个合法的 Linux 文件系统超级块签名**，才判"有系统"。
2. 让"没有系统"的情形被正确识别为 `SystemExists=0` → `Deletable=1` →
   对话框出现复选框、可删除（同时解决症状 1、2）。
3. 在 `-uefitest` 增加**逐分区文件系统签名诊断行**，让下一次回传日志能直接印证
   判据给出的结论（"这条 Linux 分区里到底有没有 ext4/XFS/LVM"）。

### 非目标
- 不改动 Windows 族判定（Windows 始终 `SystemExists=-1` → 保持只读保护）。
- 不改动删除/备份/恢复执行路径（`UefiCleanupInvalid`/`UefiCleanupBootNums`/
  `UefiRestore*`）与 `Deletable` 作为唯一删除闸门的地位。
- 不改动勾选对话框的展示门控（展示仍列全部项，仅 `Deletable=1` 可勾选）。
- 不解析 ext4/XFS 目录树去区分"系统分区"还是"数据分区"（成本过高，见 §6 局限）。

### 反对目标（即使功能"能跑"也算失败）
- 用"类型标签存在"当"有系统"（就是本次要修掉的不靠谱判据）。
- 为了能删而**放宽判据到误删**：判据不可读时**必须**保守保留，绝不因读不到就判"无系统"。

## 3. 可靠判据（本增量的核心决定）

**定义：`SystemExists=1` ⟺ 能从某个 Linux 类型分区的原始字节里读到合法的
Linux 文件系统超级块签名（或命中已挂载卷的 Linux 卷标志）。否则为 0（确证无）
或 -1（读不到，无法确证）。**

类型 GUID 从此**只用来挑选"哪些分区值得去读内容"**，不再直接决定"有系统"。

### 3.1 逐分区超级块签名（在分区起始偏移之上读原始字节）

| 文件系统 | 读偏移(相对分区起始) | 签名(小端字节) | 覆盖场景 |
|---|---|---|---|
| ext2/3/4 | `0x438` | `53 EF`（LE `0xEF53`） | 麒麟 / 根分区主流 |
| XFS | `0x0` | `58 46 53 42`（"XFSB"） | 麒麟 / xfs 根 |
| btrfs | `0x10040`(=0x10000+0x40) | `"_BHRfS_M"` | 遇 btrfs 布局 |
| LVM2 PV | `0x200` | `"LABELONE"`(8B) | 麒麟高级服务器常用 LVM |

- **只探 `linuxfs` 与 `linuxlvm` 两类**（回传日志里的两类，覆盖 ext/XFS/btrfs 根
  与 LVM 根）。**不探 `linuxswap`**：swap 不是"系统"，纳入只会制造噪声（我的决定）。
- 探测偏移都 < 4 GiB，但分区 `StartOffset` 可达数百 GB，故**必须 64 位定位**。
- **必须按扇区对齐读**：Windows 对 `\\.\PhysicalDriveN` 的 `ReadFile` 只接受
  512 字节对齐的偏移与长度（非对齐会 `ERROR_INVALID_PARAMETER` 而**必然失败** →
  全部退化为"读不到"→ 永远保留 → 不修任何东西）。故**所有原始读一律按
  4096 字节对齐块**读入缓冲区，再在缓冲区内切片：
  - `linuxfs`：读块 `[0x0000, 0x1000)` 覆盖 ext2/3/4(`0x438`) 与 XFS(`0x0`) 两个签名；
    再读块 `[0x10000, 0x11000)` 覆盖 btrfs(`0x10040`)。
  - `linuxlvm`：读块 `[0x0000, 0x1000)` 覆盖 LVM2 PV 头 `LABELONE`(`0x200`)。

### 3.2 读盘方式（只读）

- 复用现有 `\\.\PhysicalDriveN` 打开方式（`GENERIC_READ` +
  `FILE_SHARE_READ|FILE_SHARE_WRITE`，见 `EnumerateExistingPartitions` L297）。
- 定位用 `SetFilePointerEx`（64 位、块对齐偏移），读取用 `ReadFile`（块对齐长度）。
- 已核实：TCC 自带 `lib\kernel32.def` **同时导出 `SetFilePointerEx` 与 `ReadFile`**
  （`embedman.c` 已在用 `ReadFile`），**无需新增导入库、无需 GetProcAddress 动态解析**。
- 每次读 4096 字节对齐块（上表）；不写任何字节。

### 3.3 三态与聚合（保守：只有"确证为空"才判无系统）

**单分区**探测返回三态：

- `1 = PRESENT`：读到已知 Linux 文件系统/卷头签名（ext/XFS/btrfs/LVM2 `LABELONE`）。
- `0 = EMPTY`：读成功，且探测区域内**全为 0**（**正面证据**：这里已无文件系统）。
- `-1 = UNKNOWN`：打不开/读失败（块对齐后仍失败），或读到**非零但无法识别**的内容
  （可能是 f2fs / LUKS 加密根 / bcachefs 等未覆盖的真实文件系统 → **不得**判"无"）。

**聚合**（Family==2 麒麟项）：

```
if 无任何 linuxfs/linuxlvm 分区:              SystemExists = 0   /* 盘上已无 Linux 分区 */
else:
    anyPresent = 0; anyUnknown = 0; allEmpty = 1
    for 每个 linuxfs/linuxlvm GPT 分区:
        r = ProbeLinuxFsSignature(disk, start)
        if r ==  1: anyPresent = 1
        if r == -1: anyUnknown = 1
        if r !=  0: allEmpty  = 0
    if anyPresent:                 SystemExists =  1
    else if anyUnknown:            SystemExists = -1   /* 有分区读不到/内容不可识别 → 无法确证，保留 */
    else (allEmpty):               SystemExists =  0   /* 所有 Linux 分区均确证为空 → 无系统 */

if SystemExists != 1 且 ProbeLinuxVolumeFlag() == 1: SystemExists = 1  /* 已挂载卷 Linux 正信号 */
```

即：**只有在"该盘根本无 Linux 分区"或"所有 Linux 分区都被确证为空"时才判 `0`（可删）**，
其余一律 `1` 或 `-1`（保留）。这满足 §2 反对目标（绝不放宽到误删），也不会把
"未识别的真实文件系统"错判成"无系统"。`enumOk=0` 仍一律 `-1`、`Deletable=0`
（保留 V28 宁漏不删）。三态语义与 V28 完全一致，仅**来源**从类型标签变为内容证据；
下游判定表不动。

### 3.4 启动项自身证据优先（用户原则落地）

在 §3.3 的内容判据之前，先看**启动项自身**是否已无处可引导（这两条本就可靠、
且已在代码里）：

- 引用的分区已不存在（`VerdictEntry` = invalid，`partition missing`）→ `SystemExists=0`。
- 引用的引导执行程序确证缺失（`FileMissing=1`，`filecheck=missing`）→ `SystemExists=0`。

即：**对麒麟族，绝不让"类型标签有系统"去压过"引导目标已没了"**——这正是当前
`reason=kylin_has_system` 的毛病（它凌驾于 `file=` 与 `verdict=` 之上）。修复后
判定优先级为：**启动项自身证据（分区/目标文件没了 → 无系统）＞ Linux 分区内容证据
（§3.3）＞ 类型标签（仅用于挑选要读的分区，不再作判据）**。

> 注：本日志里 `Boot000B/C` 的 `filecheck=exists`、分区存在 → 前置两条都不触发 →
> 落到 §3.3 内容判据。故**必须**在用户"清除分区之后"再取一次日志，闭环才成立。

### 3.5 测试接缝（供 `-uefitest` 合成断言）

V29 的自检用 `g_exGptParts[0].TypeGuid = LINUX_GPT_GUID` + `Disk=9999` 来断言
`classifyA_kylin_hassys`。新判据下 `Disk=9999` 读盘必失败 → 只会得到
`cannot_confirm`，断言失效。故新增**仅自检使用**的覆盖位：

```c
static int g_sysProbeOverride = -1;   /* -1=真实探测；0/1=自检强制结果 */
```

`ProbeLinuxFsSignature` 在其 != -1 时直接返回该值（不读盘）。
`-uefitest` 在断言段前后设置/复位，使 `classifyA_kylin_hassys`（覆盖=1 →
`kylin_has_system`）与 `classifyB_kylin_nosys`（覆盖=0 → `ok`）继续成立。
真实分类路径下该位恒为 -1，不参与生产逻辑。**这是本增量唯一为测试引入的接缝，需在
设计评审时明示。**

## 4. 诊断输出（`-uefitest` 新增段，纯 ASCII）

在"Real GPT partitions"段之后、"Per-entry classification"之前插入：

```
== Linux-partition fs signatures (raw content evidence) ==
FsSig[4]: disk=1 start=536869863424 kind=linuxfs  read=ok  ext4=0 xfs=0 btrfs=0 lvm2=0 empty=1 raw@0=0000...
FsSig[5]: disk=1 start=537943605248 kind=linuxlvm read=ok  lvm2=0 empty=1 raw@200=0000000000000000
```

某分区读失败时输出 `read=fail err=<n>`。`empty=1` 表示探测区域全零（=确证无文件系统）。
该段是"下一次回传可自证判据正确"的关键：若目标机这两个分区确实已被清空，应看到
`empty=1` → `SystemExists=0` → 麒麟项可删；若看到 `read=ok` 且 `ext4=1`/`lvm2=1`
或 `empty=0`（非零不可识别），则说明分区**确实还留有 Linux 内容**，按判据保留。

## 5. 约束（沿用项目硬约束）

- 纯 C89 + TCC（`tcc-0.9.27`）；**不新增源文件**（`build.ps1` 的 `$sources` 不变）；
  **不新增导入库**（`ReadFile`/`SetFilePointerEx` 均在 TCC 自带 kernel32.def）。
- 源码注释中文；日志/自检输出字符串纯 ASCII；UI 文案用 GBK `\x` 字节宏。
- **只读增量**：绝不写分区/文件/固件变量（探测只 `SetFilePointerEx`+`ReadFile`）。
- `Deletable` 仍是唯一删除闸门；不放松展示门控。
- 构建：`powershell -ExecutionPolicy Bypass -File build.ps1`（cwd=`firpe-cleaner-native`）。
- 自检：`dist\FirpeCleaner64.exe -uefitest` → `dist\uefi-test.txt`。

## 6. 已知局限（评审需确认接受）

- **"数据分区/未识别文件系统"也算"有系统"**：只要 Linux 分区里还留有**非空的**
  真实内容（有效 ext4/XFS/LVM 卷头，或无法识别但非零的内容），即判"有系统"→ 保留。
  这是**保守方向**（"宁漏不删"），契合用户"核实真实有系统才保留"的取舍。代价：若
  目标机上残留分区未真正清空，麒麟引导项仍不可删——此时 `FsSig` 会如实显示
  `empty=0`，告诉我们分区里确实还有内容（即用户以为"删干净了"其实没有）。
  要更严需解析 ext4/LVM 目录树找 `/etc/kylin-release`——成本高，本增量不做。
- **只覆盖 Linux 类型分区**：非 Linux 类型标签的分区不做内容探测（麒麟必为 Linux 类型）。
- **不探 `linuxswap`**：swap 非"系统"，纳入只会制造"读不到→无法确证"的噪声。
- 若目标机目标分区**读不到**（驱动异常/离线/块对齐仍失败），结果退回 `-1` → 保留（不误删）。

## 7. 交付物

1. `src\uefi_clean.c`：新增 `ReadDiskBytes` + `ProbeLinuxFsSignature`（含
   `g_sysProbeOverride` 接缝）；改写 `UefiClassifyEntries` 中麒麟族 `SystemExists`
   的权威信号来源；`RunUefiSelfTest` 新增 `FsSig` 诊断段、并把合成断言接上覆盖位。
2. `README.md`：版本记录追加 V30 条目（判据变更说明）。
3. 构建产物 + 自检日志（本机验证 pass）。
4. 交付给用户目标机重跑 `-uefitest` 取回新 `uefi-test.txt` 做闭环验证。

## 8. 验收标准

- 本机 `build.ps1` 通过；`-uefitest` 自检全绿（含 `classifyA/B` 在覆盖位下语义不变、
  `classify_synth_allok=1`、`verdict_synth_allok=1`）。
- 目标机回传日志中：`FsSig[*]` 行如实反映各 Linux 分区内容；若确无 fs 签名，
  则 `Classify[Boot000B/C]` 变 `sys=0 deletable=1 reason=ok`，Friendly summary 显示
  `DELETE`，勾选对话框出现可勾选行。
- 反向保护不变：`Boot000F`(Windows) 仍 KEEP；`Boot000E`(BootCurrent) 仍 KEEP。

## 9. 风险与回退

- 读盘偏移/长度写错 → 只影响诊断与判据，**最坏是误判为"有系统"而保留**（保守），
  不会误删；`SetFilePointerEx` 失败一律按 `-1`（保留）处理。
- 若新判据在任何情况下都读不到签名（环境限制），行为退化为"永远保留"——等于
  回到当前症状，但不会更危险。故 `FsSig` 诊断是必须的验证手段。
