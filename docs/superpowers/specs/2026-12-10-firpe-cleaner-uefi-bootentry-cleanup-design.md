# FirPE 清盘工具：清理残留 UEFI 启动项 设计文档

日期：2026-12-10
状态：待用户评审
关联工具：`firpe-cleaner-native`（纯 C + TCC，WinPE 兼容，产物 FirpeCleaner32/64.exe）
前置文档：`docs/superpowers/specs/2026-11-26-firpe-cleaner-gui-design.md`

---

## 1. 背景与诊断结论

### 1.1 现象

用户机器为**两块独立物理盘、每块都装了操作系统**。用本工具清理了「第二块盘」：

- 日志证据：`D:\FirPE\Log\cleanup-20261127-193723.log` 记录 `Clean start: PhysicalDrive2` → `Clean finished: 1 disk(s) cleaned.`；`cleanup-20261127-193428.log` 记录驱动自愈（Linkdata PS3Stor，`VEN_1FF2&DEV_20A2`）后同样 1 盘清理成功。
- 用户在 FirPE 里用 **DiskGenius 确认该盘分区已被清掉**。
- 但 **BIOS 启动菜单里仍能看到/进入「该盘的系统」**。

### 1.2 结论

1. **清理是成功的**：被清盘的分区表/分区已不存在（DiskGenius 与日志双向印证）；分区表都没了，该盘物理上不可能再引导出系统。
2. BIOS 里「还能看到的系统」来自**固件 NVRAM 中残留的 UEFI 启动项**（`Boot####` 变量），它**不在硬盘上**，不随清盘消失。用户看到的多半是「清盘前该系统写进固件的那条启动项」仍在固件启动列表里。
3. 也可能叠加「另一块未清盘的系统启动项」，但用户已确认是两块独立盘（序列号不同），与本次清盘无因果关系。

### 1.3 用户直问：需要用 `bcdedit` 才行吗？

**不必需，且 `bcdedit` 不是对症手段。** `bcdedit` 默认改的是**盘上 ESP 分区里的 BCD 存储**，不是固件 NVRAM。清盘已经把 ESP 一起清掉，`bcdedit` 已无处可改；BIOS 菜单里的项来自固件，不来自盘上 BCD。

真正能删固件启动项的途径有三：
- **BIOS/UEFI 设置界面手动删除**（最通用、最稳）；
- **能访问 UEFI 变量**的环境下用固件变量 API / `bcdedit /enum firmware`（仅 UEFI 模式下可用，成功率随主板固件差异很大）；
- **UEFI Shell `bcfg boot rm`**（需 UEFI Shell 环境）。

因此本功能的目标不是「替代 bcdedit」，而是：**在 WinPE 内尝试经固件变量 API 清理无效启动项，成功则删、不成功则列出清单并指引用户进 BIOS 删**。

---

## 2. 需求边界（用户已确认，实现前定稿）

| 维度 | 决策 |
|------|------|
| 引导模式 | 仅处理 **UEFI**（非 UEFI 启动直接降级提示） |
| 功能范围 | **只清「无效项」**＝指向已被清空/不存在的分区的启动项；仍有效的一项都不动 |
| 触发方式 | **两者都要**：清盘成功后自动执行 + 独立入口（GUI 按钮，兼 CLI 开关） |
| 安全兜底 | **删前先列完整清单** + **默认保护当前引导项**；PE 里删不掉则退化为「列出清单 + 指引去 BIOS 手动删」 |

---

## 3. 术语与原理

- **固件启动项**：UEFI 变量 `Boot0000`…`BootFFFF`，存于主板 NVRAM，全局变量 GUID `{8BE4DF61-93CA-11D2-AA0D-00E098032B8C}`（EFI_GLOBAL_VARIABLE）。
- **`BootOrder`**：`UINT16` 数组，固件启动顺序；删除某项后需从该数组移除其编号。
- **`BootCurrent`**：`UINT16`，本次实际启动用的启动项编号（受保护，绝不删）。
- **`EFI_LOAD_OPTION`** 结构：`UINT32 Attributes` + `UINT16 FilePathListLength` + `CHAR16 Description[]`（NUL 结尾）+ `EFI_DEVICE_PATH_PROTOCOL FilePathList[]` + `UINT8 OptionalData[]`。
- **HD 设备路径节点**：媒体设备路径（Type=0x04, SubType=0x01），内含 `PartitionNumber(UINT32)`、`PartitionStart(UINT64)`、`PartitionSize(UINT64)`、`PartitionSignature(16B；GPT=分区 GUID，MBR=签名 4B + 4B 填充)`。启动项「指向哪个分区」由它决定 —— 这是判定"无效"的关键。

---

## 4. 技术方案

新增独立模块 `uefi_clean.c/.h`，纯 Win32 API（kernel32 + advapi32），TCC 可编译。流程分 5 步：

### 4.1 前置：确认 UEFI 环境 + 提权

- 探测固件类型：优先 `GetProcAddress(kernel32,"GetFirmwareType")`（Win8+），回退读 `GetFirmwareEnvironmentVariableA("BootCurrent", EFI_GLOBAL, ...)` 是否成功/是否 `ERROR_INVALID_FUNCTION`。非 UEFI → 直接置降级态（见 4.6），不进入枚举。
- 启用 `SeSystemEnvironmentPrivilege`：`OpenProcessToken` + `LookupPrivilegeValueA` + `AdjustTokenPrivileges`（advapi32，已在构建链接内）。启用失败不致命，删除阶段会因 `ERROR_PRIVILEGE_NOT_HELD` 退化为降级态。

### 4.2 枚举启动项

- 先读 `BootOrder` 拿到编号列表；再对 `BoatOrder` 内每个编号读 `Boot####` 变量（读长度先 `GetFirmwareEnvironmentVariableA(name, guid, NULL, 0)` 取大小 + `GetLastError()==ERROR_INSUFFICIENT_BUFFER`，再分配读取）。
- 兼容性兜底：若 `BootOrder` 不可读，则尝试扫 `Boot0000`…`Boot00FF` 逐个探测存在性。
- 每条解析出：编号、`Description`（UTF-16→ASCII 转写）、`FilePathList` 中的 HD 节点（分区签名/分区号/LBA/长度）。

### 4.3 判定「有效 / 无效」

对每条含 HD 节点的启动项，与**当前实际存在的分区**比对：

- 枚举物理盘 `\\.\PhysicalDrive0..N`，`DeviceIoControl(IOCTL_DISK_GET_DRIVE_LAYOUT_EX)` 取 `PARTITION_INFORMATION_EX[]`（含 `PartitionNumber`、`StartingOffset`、`Gpt.PartitionId`、`Mbr.Signature`）。
- 判定：若存在某分区其 **GPT `PartitionId` == 启动项 HD 节点签名**（GPT），或 **MBR 签名 == 启动项签名低 4 字节**（MBR）→ **有效**；否则 → **无效**。
- 无 HD 节点的启动项（网络/PXE/Shell 等）→ 归类 **unknown，不处理**（保守）。
- 清盘后该盘 `IOCTL_DISK_GET_DRIVE_LAYOUT_EX` 返回零分区/RAW，其启动项自然被判为无效。

> 判定为「无效」的**前提是能成功枚举到盘**；若枚举失败或某盘离线无法确认，则该盘相关项一律归 unknown、不处理（宁漏删不误删）。

### 4.4 删除（仅对确认无效项）

- 保护：`BootCurrent` 对应项**永不删**；无 HD 节点/无法分类的**不删**；仍有效的**不删**。
- 删除单条：`SetFirmwareEnvironmentVariableA("Boot####", EFI_GLOBAL, NULL, 0)`（size=0 即删除）。
- 维护 `BootOrder`：从数组中移除已删编号后回写 `SetFirmwareEnvironmentVariableA("BootOrder", EFI_GLOBAL, buf, bytes)`。
- 每条删除后**回读校验**：`GetFirmwareEnvironmentVariableA` 确认已不存在；失败逐条记录原因（`ERROR_PRIVILEGE_NOT_HELD` / `ERROR_ACCESS_DENIED` / 其他）。

### 4.5 可选二级探测（写入被拒时）

若固件变量 API 写入被拒，尝试 `bcdedit /enum firmware`（复用派生模块的子进程执行模式）判断是否可列出固件项，作为「清单来源」补充；**不依赖 bcdedit 完成删除**。此步为可选，失败即忽略。

### 4.6 退化路径（核心安全网）

任一前置失败（非 UEFI / 无法读固件变量 / 写入被拒 / 枚举不可靠）时：

- 仍然把**能读到的启动项逐条列出**（编号、描述、指向分区、判定结果）；
- 明确提示：**「固件启动项无法在本环境删除，请重启进 BIOS/UEFI 设置删除对应启动项」**；
- 写日志 + UI 展示，绝不静默失败、绝不部分乱删。

---

## 5. 交互与触发

### 5.1 GUI（复用现有 Win32 骨架）

- 新增按钮 `IDC_CLEANBOOT = 105`，文案「清理残留启动项」（GBK 字节，宋体 `g_logFont`）：`CreateControls` 中创建、`LayoutControls` 中布局（放「清除」按钮左侧）、`WM_COMMAND` 中派发。
- 新增消息 `WM_APP_UEFI_DONE = WM_APP + 3`：worker 线程完成后回主线程更新状态/日志/弹窗（与 `WM_APP_CLEAN_DONE`/`WM_APP_DRIVER_DONE` 同约定）。
- 结果反馈复用 `MessageBoxA` 弹窗范式：**删除前**弹「清单 + 确认」框（`MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2`，列出每条无效项）；**删除后**弹结果框（删了几条 / 失败原因 / 或指引进 BIOS）。

### 5.2 清盘后自动执行

`OnCleanDone()` 成功分支末尾追加：调用 `StartUefiCleanup(auto=1)`。
- 语义：**自动「检测并列出」**；若存在无效项则弹确认框，用户确认才删；无无效项则只记日志、不弹框。
- 与「独立入口」共用同一 `StartUefiCleanup(auto)`（`auto` 只影响日志措辞与状态栏，不影响安全策略）。

### 5.3 CLI 开关（沿用现有 `strstr` 模式）

- `-uefitest`：**只读自检**模式（不建窗口、绝不删），生成 `uefi-test.txt`：固件类型、`BootCurrent`/`BootOrder`、逐条启动项解析结果与「有效/无效/unknown」判定，用于本机与 PE 现场核对（对齐 `-driverselftest` 风格）。
- `-ueficlean`：命令行执行一次真实清理（含前置探测；仍受「保护 + 确认由调用方负责」约束，供自动化/进阶使用）。

---

## 6. 安全设计

1. **默认零动作**：所有删除都必须经过「先清点 → 用户确认」；自动化入口同样弹确认框。
2. **只删无效项**：仍有效项、无 HD 节点项、无法分类项一律不动。
3. **保护当前引导项**：`BootCurrent` 永不删。
4. **可枚举性门槛**：盘枚举失败/盘离线无法确认 → 归 unknown 不删（宁漏不误）。
5. **回读校验**：每条删除后回读确认，失败即记日志并转入降级提示。
6. **不触碰盘上数据**：本功能只读写固件 NVRAM 变量，不写任何分区/文件（仍遵守「禁止删除用户文件」硬约束）。
7. **可审计**：删前清单、每次 Set/删除/回读结果全部落日志。

---

## 7. 日志

- 复用 `AppendLog`（会话日志 `cleanup-YYYYMMDD-HHMMSS.log`，路径 `U盘\FirPE\Log\` → `%TEMP%\FirpeCleaner\`）与 `BootLog`（打点）。
- 新增日志行前缀统一 `U*`（U0/U1/U2…），与现有 `M*/W*/C*/D*` 打点风格一致。
- 启动项描述（UTF-16）经现有 `ascii_filter`/`gbk_translate` 处理后进 UI，日志文件保留原文。

---

## 8. 涉及文件与新增模块

### 新增
- `src/uefi_clean.c`：模块实现（探测/枚举/解析/判定/删除/降级）。
- `src/uefi_clean.h`：公共头（结果结构 + 入口函数）。

### 修改
- `src/main.c`：新增控件 ID/消息宏；`CreateControls`/`LayoutControls` 加按钮；`WM_COMMAND` 派发；`OnCleanDone` 成功分支自动调用；`WinMain` 加 `-uefitest`/`-ueficlean` 分支；新增 `StartUefiCleanup`/`WorkerUefi`/`OnUefiDone`。
- `build.ps1`：`$sources` 追加 `uefi_clean.c`；如有需要，补充 kernel32 缺失符号的 `.def`。
- `README`/`operation-manual`/`docs/产品文档/*`：按项目约定同步（新增 CLI 开关、新按钮说明、版本号）。

### 复用（不改或小幅提升可见性）
- 子进程执行：`driver.c` 的 `run_command`/`syscmd_path` 目前为 `static`；若二级探测需跨模块复用，则提升为公共（或在 `uefi_clean.c` 内复制同一 `CreateProcessA`+重定向模式）。
- 日志：`AppendLog`/`BootLog`；盘枚举参考 `disks.c` 的 `DeviceIoControl` 用法。

---

## 9. 构建与文档同步

- TCC 双 exe（`FirpeCleaner32.exe`/`FirpeCleaner64.exe`）构建：`build.ps1` 加源文件后重跑。
- 版本号：按项目约定**递增**（本功能为新增功能 → 次版本号 +1），打包须含版本目录。
- 文档：同步「产品文档」中要素字典/技术白皮书/用户手册涉及的按钮与 CLI 开关说明。

---

## 10. 验证方案

| 阶段 | 验证内容 |
|------|----------|
| 本机单测（无删除） | `-uefitest` 生成 `uefi-test.txt`：解析固件类型、`BootCurrent`/`BootOrder`、逐条判定；合成 `EFI_LOAD_OPTION` 样例验证解析器（对齐 `-parsefake` 风格） |
| 本机构建 | `build.ps1` 通过，两 exe 产出 |
| **PE 现场实测（用户执行，关键不确定项）** | ① FirPE（UEFI 模式）内跑 `-uefitest`，确认能否读到 `Boot####`；② 点按钮/跑清理，确认能否删除；③ 若写权限被拒，确认降级提示可用、清单正确；④ DiskGenius 已清盘验证；⑤ 重启进 BIOS 确认残留项是否消失 |
| 回归 | 清理后自动触发不影响原有清盘流程；原有 8 个 CLI 自检开关行为不变 |

---

## 11. 风险与待确认项

1. **PE 是否可写固件 NVRAM**：随主板固件差异极大，可能整体只能列出不能删除 —— 已用降级路径兜底；**需现场实测确认**。
2. **TCC 头/库是否含 `Get/SetFirmwareEnvironmentVariableA`、`GetFirmwareType`**：不确定则用 `GetProcAddress` 兜底 + `.def` 补符号；实现时先验证。
3. **「无效」判定的边界**：拔掉的盘/离线盘其分区仍在，会被误判吗？——已用「枚举失败即不处理」规避；但「盘在、分区在、仅启动项指向旧签名」属真无效，判删正确。
4. **设计文档落位**：本文件放在工作区根 `docs/superpowers/specs/`（与既有 `2026-11-26-firpe-cleaner-gui-design.md` 一致）。若希望改放工具内 `firpe-cleaner-native/docs/superpowers/specs/`，请在评审时指出。

### 待用户确认
- 上述四项边界与安全策略是否认可；
- 设计文档落位（工作区根 vs 工具目录）；
- 新增按钮文案已定为「清理残留启动项」。

**批准后才进入实现计划（`docs/superpowers/plans/`）与 Subagent-driven 执行。**
