# firpe-cleaner-native v23 交付记录（清理残留 UEFI 启动项）

- 日期：2026-12-10
- 版本：v23（发布包 FirpeCleaner-Native-v23.zip）
- 关联：计划 `docs/superpowers/plans/2026-12-10-firpe-cleaner-uefi-bootentry-cleanup.md`；设计 `docs/superpowers/specs/2026-12-10-firpe-cleaner-uefi-bootentry-cleanup-design.md`
- 功能：清盘后（或独立入口）经固件变量 API 清理指向已被清空/不存在分区的**无效** UEFI 启动项（`Boot####`）；不可清理时降级为「列完整清单 + 指引进 BIOS/UEFI 手动删」；绝不误删有效项与当前引导项。
- 提交状态：**未执行 git commit / push / add**（按任务硬约束）。

## 改动清单

### 源码（Task 1~5，本任务不改动）
- `src/uefi_clean.c` / `src/uefi_clean.h`：新增模块（`UefiCleanResult` / `UefiBootEntry`、`RunUefiSelfTest` / `UefiScanEntries` / `UefiCleanupInvalid`、`ParseLoadOption`；固件 API 经 `GetProcAddress` 动态解析）。
- `src/main.c`：新增按钮「清理残留启动项」（`IDC_CLEANBOOT=105`）、清盘成功后自动触发 `StartUefiCleanup(1)`、`-uefitest` / `-ueficlean` 分支。
- `src/patches.h`：UEFI/固件变量与 winioctl 类型补丁。`build.ps1`：`$sources` 追加 `uefi_clean.c`。

### 文档同步（本任务）
| 文件 | 改动 |
|---|---|
| `dist/README.txt` | 标题 v22→v23；新增 `v23 changes (clean up stale UEFI boot entries)` 英文 ASCII 段（按钮 / 自动触发 / 降级 / 只写固件变量）；`Diagnostic modes` 补 `-uefitest` / `-ueficlean`；**历史版本段未改动** |
| `docs/产品文档/00_要素字典.md` | 版本 v22→v23、发布包 v23（约 0.98MB）；磁盘功能组新增「残留启动项清理」「UEFI 启动项判定」；诊断参数新增两开关、诊断输出新增 `uefi-test.txt`；源码模块新增 `uefi_clean.c/.h`；打包方式 v17~v23；新增 `v23 变更` 条目 |
| `docs/产品文档/03_技术白皮书.md` | 版本/发布包 v23；新增 **5.5 残留启动项清理模块（uefi_clean.c）**（固件变量与 `EFI_LOAD_OPTION` 原理 + 五步流程 + 安全策略）；构建链顺延为 5.6；架构图/模块数四→五、诊断 8→10 项、输出清单加 `uefi-test.txt`；第 8 章新增 v23 演进行；附录 A 一致性清单同步 |
| `docs/产品文档/04_用户手册.md` | 新增 **3.6 「清理残留启动项」按钮说明** + **4.8 使用/降级指引**；状态栏与故障排查新增条目；诊断 8→10 项；版本/发布包 v23；修订记录新增 v23 行 |

### 发布包
- `dist/FirpeCleaner-Native-v23.zip`（约 0.98MB，**10 条目**，结构与 v22 完全一致；根目录直接放两 exe + README.txt + `drivers\` 子目录，**无版本号子目录**）：

| 条目 | 字节 |
|---|---|
| FirpeCleaner32.exe | 73216 |
| FirpeCleaner64.exe | 86528 |
| README.txt | 12655 |
| drivers\ps3stor.cat | 12771 |
| drivers\ps3stor.cat.md5 | 33 |
| drivers\ps3stor.inf | 17330 |
| drivers\ps3stor.inf.md5 | 33 |
| drivers\ps3stor.pdb | 2437120 |
| drivers\ps3stor.sys | 486824 |
| drivers\ps3stor.sys.md5 | 33 |

- 打包前重跑 `build.ps1` 确认两 exe 为最新；诊断产物（`uefi-test.txt` / `lvtest.txt` / `startup.log` 等）**未打入包内**。

## 验证结果

- **构建**：`powershell -File build.ps1` → 两 exe 产出，**0 error**。
- **`-uefitest` 只读自检**（本机，输出 `dist/uefi-test.txt`）：
  - `FirmwareType=2(UEFI) / Uefi=1 / FirmwareReadable=1 / Writable=1 / Degraded=0`；`Api Get=1 Set=1 GetType=1`。
  - 合成样例解析与判定断言全部通过：`synthA`(GPT+Windows Boot Manager) / `synthB`(MBR) 解析正确；`verdictA_gpt_match=1`、`verdictB_gpt_miss=2`、`verdictC_mbr_match=1`、`verdictD_mbr_miss=2`、`verdictE_nohd=0`、`verdictF_enumfail=0`；`verdict_synth_allok=1`。
  - 实测枚举：`EntryCount=8 / HaveBootCurrent=1 / InvalidCount=0`；`BootOrder= 0015 0016 0017 0018 0019 001A 001B 001C`；8 条启动项均为无 HD 节点项（NVMe:/USB/PCI LAN 等，`verdict=0`），故无无效项、**无删除动作**。
- **未运行真实删除**：未执行 `-ueficlean`，未删除本机任何启动项（自检路径为纯只读）。

## 现场实测待办（需用户在目标机验证）

- **PE 内固件 NVRAM 可写性**：本机（普通 Windows）`Writable=1`，但**目标 FirPE WinPE 内能否成功写入固件变量（`SetFirmwareEnvironmentVariableA`）尚需现场实测**——部分固件/PE 组合会返回 `ERROR_PRIVILEGE_NOT_HELD` 等，届时产品按设计走降级路径（只列清单 + 指引进 BIOS）。
- **清盘→清理联动实测**：在 FirPE 内对含 UEFI 启动项的目标盘清盘，确认自动触发检测、命中无效项时的确认框（默认"否"）与删除回读校验表现。
- **降级路径实测**：在写被拒 / 非 UEFI 环境下确认清单展示与「重启进 BIOS/UEFI 设置手动删除」提示正确。

## 发现的不一致（未在本次改动范围内）

- v23 两 exe 实际体积为 73216B(71.5KB) / 86528B(84.5KB)，而 00/03/04 中「产物体积 52KB/62KB」（v22 旧值）未随之更新（本次聚焦功能同步，保持一致未动）。
- `docs/产品文档/01_产品介绍.md`、`02_产品彩页`、`05_构建发布流程SOP.md`、`08_版本驱动速查手册.md` 不在计划 Task 6 编辑清单内，仍含 v22 / 「8 项」等旧引用，与已升版的 00/03/04 存在跨文档不一致。
