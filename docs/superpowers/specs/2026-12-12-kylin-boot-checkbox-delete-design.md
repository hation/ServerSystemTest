# V28 设计：UEFI 引导项勾选删除（麒麟）+ 备份/恢复

日期：2026-12-12
项目：FirPE Disk Cleaner（纯 C + TCC 原生 Win32，WinPE 可用）

## 1. 意图与背景

- 目标机现状：麒麟数据盘分区已被用户清空；Windows 与麒麟共用同一 ESP
  （PhysicalDrive1，GUID A2A4580A-FDF4-4994-90CA-9B59CCF87686）。
  共用 ESP 上仍残留 `\EFI\kylin\shimx64.efi`、`\EFI\kylin\grubx64.efi`，
  固件里仍有麒麟引导项 Boot000B（"Kylin Linux Advanced Server"）、
  Boot000C（"Kylin Grubx64..."），开机菜单仍显示麒麟项。Windows 项
  Boot000F 正常，USB 项 Boot000D 为当前引导（BootCurrent）。
- 用户诉求：把麒麟引导从开机菜单里去掉，不碰 Windows 引导。
- V27（已实现未在目标机验证）是"检测到麒麟项直接弹窗确认删除"；
  V28 改为**勾选式**：列出引导项，用户勾选；识别该引导项所属系统是否
  还存在——有系统（如 Windows）禁删并提示，无系统（麒麟已无系统）
  允许删除，但删除方式为**先把麒麟引导相关文件移到 U 盘备份区**，再删
  引导项；出问题可从备份恢复。

## 2. 用户已拍板的决策（AskUserQuestion 结果）

1. 「有系统」识别 = **引导文件 + 系统卷双重判定**：
   Windows 需找到带 `\Windows` 的数据卷才算有系统；麒麟需找到
   Linux/麒麟根标志才算有系统；**识别不确定一律当有系统禁止删除**。
2. 恢复方式 = **工具内置恢复按钮**：删除时把 ESP 上麒麟引导文件移到
   备份区，并保存引导项原始字节；工具提供「从备份恢复」：拷回文件并
   重建 Boot000B/C 引导项。
3. 备份保留 = **不自动删，手动清**（放弃 30 天自动删除机制；备份区由
   用户在恢复对话框里手动删除所选备份）。

## 3. 目标与非目标

目标：
- 「清理残留启动项」按钮改为弹出勾选对话框：逐条列出 UEFI 引导项，
  标注归属系统、系统是否存在、可否删除及原因。
- 勾选可删项（麒麟无系统项 / 引导文件缺失的无效项）→ 确认 → 先备份
  后删除。
- 备份区：exe 所在目录（FirPE U 盘）下 `backup\`。
- 「从备份恢复」：列备份 → 拷回文件 + 重建引导项。
- 手动清理备份（恢复对话框内可删除所选备份）。

非目标（本版不做）：
- 分区删除/清理（用户已自行清空麒麟盘分区）。
- 30 天自动删除备份。
- 勾选时对"清除引导分区会否影响系统启动"的分区级提示（那是旧版残留
  分区方案，本版范围只有引导项）。

## 4. 硬约束（延续既有工程约束）

- 绝不误删/误动 Windows 引导：Boot000F 及其 `\EFI\Microsoft\` 文件
  不可移动、不可删除；BootCurrent 永不删。
- 宁漏不删：识别不确定 → 禁删。枚举失败 → 全部禁删。
- 删除引导项只走既有已验证函数 `UefiCleanupBootNums`（逐条回读校验 +
  BootOrder 维护 + 写入被拒降级停止 + BootCurrent 保护）。
- 固件 API 全部经 GetProcAddress 动态解析（沿用 uefi_clean.c 既有
  pGetFwVar/pSetFwVar/ReadFirmwareVar/DeleteBootVar/RemoveFromBootOrder）。
- 本功能唯一新允许的"写"：备份时移动 ESP 上的麒麟引导文件、删除引导
  项、恢复时写回文件与固件变量。Windows 侧文件只读校验、绝不写。
- 日志字符串纯 ASCII；源码注释中文；UI 中文文案 GBK 字节宏（main.c
  顶部 CN_* 宏区，新增宏用 .NET GBK 936 生成 \x 转义）。
- TCC 兼容：无新增导入库/API（文件拷贝用 CreateFile/ReadFile/WriteFile/
  FindFirstFile 等 kernel32 基础 API；新建 src\backup.c 加入 build.ps1
  $sources 列表）。

## 5. 识别规则（「有系统」判定，核心安全逻辑）

每个引导项先解析（沿用 ParseLoadOption，得到 Description/FilePath/
BootNumber/IsBootCurrent 等），再补两个信息：**归属系统族** 与
**系统是否存在**。

归属系统族（按 FilePath 与 Description 匹配，ASCII）：
- Windows：FilePath 含 `\EFI\Microsoft\` 或 Description 含 "Windows"。
- Kylin：FilePath 含 `\EFI\kylin\` 或 Description 含 "Kylin"/"kylin"。
- Other：其余（USB/网络/未知）。BootCurrent 单独标记。

系统卷探测（只读）：
- Windows 卷：遍历已挂载卷（FindFirstVolumeA/FindNextVolumeA 已在
  uefi_clean.c 解析），检查 `\Windows\System32\winload.efi`（或
  `\Windows` 目录）存在。
- 麒麟/Linux 探测（两级，均只读）：
  (a) 分区表级（权威）：沿用 EnumerateExistingPartitions 枚举结果，
      任一 GPT 分区类型 GUID 为 Linux filesystem
      （0FC63DAF-8483-4772-8E79-3D69D8477DE4）或非 Windows/MSR/
      恢复等已知微软类型 GUID → 视为存在 Linux 系统分区（保守，数据
      分区同 GUID 也按有系统处理，宁错禁删）。
  (b) 卷/原始扇区级（附加正信号，不作为完整性依据）：已挂载卷检查
      `\boot\grub`、`\etc\kylin-release`；对分区起始扇区只读读文件
      系统魔数——ext 系列 0x53EF（superblock offset 0x438）、XFS
      "XFSB"（offset 0）、btrfs "_BHRfS_M"（offset 0x10040）。
      魔数读失败/权限不足**不构成"不确定"**（只是少一个正信号），
      因为(a)分区表枚举才是完整性依据。
- 完整性门（宁漏不删）：enumOk=0（分区表枚举不可靠）或卷枚举 API
  缺失 → 一切"无系统→可删"判定失效 → SystemExists=-1 → 禁删。
- 分类（UefiClassifyEntries 判定结果）与执行守卫（ESP 卷实际可访问性）
  相互独立：分类允许删除 ≠ 必然执行；执行阶段发现 ESP 不可访问仍中止。

可删性判定（逐条，填 Deletable + BlockReason，GBK 文案）：
- 若该引导项是 BootCurrent → 禁删，原因「当前引导项，保护」。
- Windows 族：
  - 引导文件缺失 → 可删（无效项）。
  - 引导文件存在且找到 `\Windows` 卷 → 禁删「Windows 有系统」。
  - 引导文件存在但没找到 `\Windows` 卷 → 禁删「无法确认 Windows 系统
    状态」【防 BitLocker/加密卷/未挂载卷误判】。
- Kylin 族：
  - 引导文件缺失 → 可删（无效项）。
  - 引导文件存在：完整性门 enumOk=0 → 禁删「无法确认，保护」；
    分区表发现 Linux/未知类型 GUID 或探测到麒麟/Linux 标志 → 禁删
    「检测到麒麟系统」；否则（目标机现状：麒麟分区已清空）→ 可删
    「麒麟系统已不存在」。
- Other 族：
  - 引导文件缺失 → 可删（无效项）。
  - 引导文件存在 → 禁删「系统归属未知」。
- 上述任一探测因枚举不完整而无法进行 → 禁删「无法确认，保护」。

实现位置建议：uefi_clean.c 新增公开函数（如 `int UefiClassifyEntries
(UefiCleanResult* out, int* enumOk)`，只读，填充新增的逐项字段），并
新增一个「按分区 GUID 找已挂载卷盘符」helper（供 backup.c 用，沿用
CheckBootFile 的卷定位逻辑）。UefiBootEntry 结构新增字段：
Family(int: 0=Other 1=Windows 2=Kylin)、FileExists(int)、SystemExists(int
: 1=有系统 0=无系统 -1=无法确认)、Deletable(int)、BlockReason[64]。
不动 UefiCleanupInvalid/UefiCleanupBootNums 行为。

## 6. GUI 流程（main.c）

「清理残留启动项」按钮 → 已有 WorkerUefi 只读枚举（不改）→ 新弹窗
「清理残留启动项」（模态，代码自建窗口，非资源对话框）：

- ListView 带复选框（LVS_EX_CHECKBOXES），列：
  「引导项」(Boot%04X) | 「描述」 | 「系统」(Windows/Kylin/Other，
  ASCII) | 「判定」(GBK：可删除 / 有系统，禁止删除 / 当前引导项，保护
  / 无法确认，保护 等)。
- 可删行复选框可用且默认不勾；禁删行复选框禁用（灰），判定列显示原因。
- 按钮三枚：「恢复备份…」「删除勾选」「取消」。
- 删除勾选 → 二次确认弹窗（列出将删除项 + 「将把麒麟引导文件备份到
  U 盘备份区，Windows 不受影响」）→ 确认 → 执行（顺序：先删引导项、
  全部成功后再移文件，避免「文件已移走但引导项未删」的中态）：
  1. 快照（必须在删除前读回，删后变量即不存在）：逐个读回被勾选项的
     Boot%04X 完整字节写 Boot%04X.bin（ReadFirmwareVar，RawLen 已有）
     + BootOrder 快照 bootorder.bin → 临时备份目录。
  2. 调 UefiCleanupBootNums 删除勾选编号（含麒麟项与无效项）。
     任一固件删除失败 → 中止（此时 ESP 文件尚未触碰），清理本次半成品
     备份目录并提示失败原因。
  3. 全部删除成功 → 对每个被勾选的 Kylin 族项：定位 ESP 卷（按来源
     GUID 经 `\\?\Volume{GUID}\` 直接访问，无需分配盘符）→ 递归拷贝
     `\EFI\kylin\` 到备份目录 → 校验（逐个文件比对大小）→ 从 ESP 删除
     原文件（仅删 `\EFI\kylin\`，绝不动 `\EFI\Microsoft\`）。
     文件移动失败 → 中止：引导项已删、原文件仍在 ESP 无损失，提示可
     后续手动清理或从「恢复备份」入口处理。
  4. 全部成功 → 连同来源分区 GUID、时间戳、文件清单写
     `backup\manifest.txt`（ASCII）+ info.txt。
  5. 结果弹窗复用现有 Deleted/Failed/Degraded 分支。
- 无效项（引导文件缺失、或来源分区 GUID 在分区表已不存在）备份 = 仅
  Boot%04X.bin + bootorder.bin 快照（无文件可移）；恢复时按 GUID 找不到
  卷 → 跳过文件部分，仅写回固件变量并注明。
- 恢复备份 → 新子对话框列 backup\manifest.txt 条目（备份名/时间/来源/
  引导项编号）→ 选中 → 「恢复」：定位 ESP（按保存的 GUID 经
  `\\?\Volume{GUID}\` 直接访问，无需分配盘符；找不到卷 → 跳过文件部分，
  仅写回固件变量并在结果中注明「ESP 卷不可访问，仅恢复引导项」）→
  拷回 `EFI\kylin\` 文件（存在则覆盖）→ 对每个 Boot%04X.bin 用
  pSetFwVar 写回变量（EFI_GLOBAL_VARIABLE_GUID）+ 回读校验 → 将恢复的
  编号插入 BootOrder（保留原顺序快照）→ 结果弹窗。
  同一对话框「删除所选备份」= 删备份目录 + manifest 行（手动清理）。

新增 GBK 文案宏：对话框标题/列头/判定文案/确认与结果文案，用 .NET
GBK 936 生成 \x 转义，格式与 main.c 既有 CN_* 一致。

## 7. 备份区结构（exe 同目录 backup\）

```
backup\
  manifest.txt                 # 每行一条记录（ASCII 定长分隔）
  <bak-YYYYMMDD-HHMMSS>\
    EFI\kylin\shimx64.efi     # 拷贝的引导文件（保留目录树）
    EFI\kylin\grubx64.efi
    Boot000B.bin               # 该引导项完整原始变量字节
    Boot000C.bin
    bootorder.bin              # 删除时 BootOrder 快照（恢复时还原顺序）
    info.txt                   # 来源分区 GUID、ESP 卷、时间戳、校验和
```
manifest.txt 行格式（ASCII）：`date|dir|esp-guid|bootnum1,bootnum2,...`
（GUID 大写无连字符小写均可，格式由实现定，保证可解析）。

- ESP 文件经 `\\?\Volume{GUID}\` 直接读写（无需分配盘符）。
- 无效项（引导文件缺失/来源 GUID 已不存在）的备份目录仅含
  Boot%04X.bin 与 bootorder.bin，无 EFI\kylin\ 文件。

## 8. 风险与兜底

- Windows 误判风险（BitLocker/加密卷）→ Windows 族「文件存在但找不到
  \Windows 卷」按禁删处理（宁漏不删）。
- 麒麟误判为无系统但实际系统还在（LUKS 加密根/未插盘）→ 用户已确认
  清空麒麟盘；且本功能删除前必备份、可恢复，误删可还原。
- 备份区在 FirPE U 盘 → 空间不足时拒绝执行并提示（备份前检查剩余
  空间 ≥ 待拷贝文件总大小）。
- ESP 卷在 WinPE 中未挂载 → 提示并中止（不跳过备份直接删）。
- 恢复时目标 ESP 卷不在 → 跳过文件部分，仅写回固件变量并在结果中注明
  （引导项可恢复；文件需用户后续手动挂载 ESP 后从备份拷回）。
- 固件写失败 → 沿用 IsPrivilegeErr 降级语义，恢复流程同样回读校验。

## 9. 交付与验证

- build.ps1（$sources 加 src\backup.c）→ dist 两个 exe。
- dev 机只做只读验证：-uefitest 无回归（本机无麒麟项）；
  备份/删除/恢复路径在目标机由用户执行。
- README.txt 更新 v28；打包 FirpeCleaner-Native-v28.zip（布局同 v26/v27）。

## 10. 留给实现者的决定

- manifest 行格式细节、备份目录命名、拷贝校验粒度（逐文件大小比对为基，
  可加简单 CRC32，不强制）。
- 勾选对话框的窗口布局与尺寸、按钮摆放。
（恢复对话框的「删除所选备份」已随本版交付：用户已拍板备份不自动删、
  手动清，清理入口必须存在。）
