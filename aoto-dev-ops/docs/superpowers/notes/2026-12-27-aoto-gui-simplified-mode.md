# 交付记录：Aoto 批量装机 GUI 精简模式 + 自动推导 + 中科可控品牌识别修复（v1.4.0）

- 日期：2026-12-27
- 规格：`aoto-dev-ops/docs/superpowers/specs/2026-12-26-aoto-gui-simplified-mode-design.md`
- 计划：`aoto-dev-ops/docs/superpowers/plans/2026-12-26-aoto-gui-simplified-mode.md`
- 执行方式：subagent 分工并行（Task A/C/D 并行 → B → E/F 并行 → G），每任务独立复查，收尾整支复查

## 1. 交付内容

### 1.1 精简模式（主机与计划页）
- 默认精简视图：只填 5 项——主机名、操作系统（默认 `kylin`）、ISO、主机 BMC 账号/口令、新系统用户名（默认 `kylin`）/系统口令（同值用于 sys 与 root）。
- 「高级设置」Expander 展开即高级模式（完全沿用原手工流程：`PlanOutputValidator`、品牌仅警告、`credentialsRef` 手工、不触发自动共享准备）；收起回精简模式，**每次进入本页默认精简**。
- 生成计划与开始安装仍分两步；CLI 参数/JSON 契约/三份数据文件格式零变化。

### 1.2 自动推导与自动准备
- `share.path` = `C:\ProgramData\AotoDevOps\share`（自动创建）；ISO 同卷 NTFS 硬链接进共享根（零拷贝，不改原文件）；跨卷/硬链接失败不复制 ISO，提示改高级手填。
- `share.unc` = `\\<与 BMC 同网段的以太网卡 IP>\OSDEPLOY`（复用 `LocalIpConfig.ReadAdapters()` 过滤虚拟网卡；多命中取有网关再按名；无命中回退有网关/按名并黄色提示；多主机跨 /24 黄色提示）。
- 输出目录每次自动新建 `%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-<yyyyMMdd-HHmmss>`，仅在 prepare 成功后写回设置。
- `share` 账号：无凭据时自动创建本机非管理员账号 `osdeploy`（CSPRNG 24 位随机口令，DPAPI 存 `credentials.json`，`UF_DONT_EXPIRE_PASSWD=0x00010000`，`NetUserAdd` P/Invoke 不暴露命令行，`icacls` 绝对路径 + 参数数组授共享根读权限；授读失败回滚删号）；已有 `share` 凭据复用并对共享根补授读（`TryGrantRead`）；已有同名账号但无凭据不重置、提示走编辑凭据。
- 流程顺序：阶段 A 全部无副作用校验（主机/主机名/品牌/OS/ISO/BMC 凭据/系统口令/`ValidateForPrepare` 预校验）→ 阶段 B 副作用（共享根/硬链接 → 补授读 → 输出目录 → Ensure → 立即落盘凭据 → 落盘 hosts/deploy → prepare）；系统调用 `Task.Run` 不阻塞 UI，busy 单次获取覆盖全流程；成功后清空口令框。

### 1.3 品牌修复
- 共享层 `Resolve-RfBrand` 调序：Override → `requiresOemSubPath` 强证据（跨 Root/System/Manager 找 `Oem.BMC.Fru`）→ 厂商/型号文本两阶段 → OEM 键兜底（跳过 requires profile，保留 excludes）→ System Id → Unknown。中科可控（`Oem.BMC` 无 Fru + 厂商文本中科可控/GreatWall/Sugon）不再被抢先判 H3C。
- `h3c-bios-config/tests/test-brand-detect.ps1` 新增 6 条用例（既有 14 条 + 新增 6 条 = 20 条）。
- GUI 品牌清单改为 GUI 自有：`gui/brands/h3c.brand.json`（GUI schema，补 `id`）、`xorcore.brand.json`；`build/SharedSync.Map.ps1`/`Sync-Shared.ps1`/`Test-SharedSync.ps1` 解除 gui/brands 物化映射（79→78 项）；`.gitignore` 移除对 `gui/brands/h3c.brand.json` 的忽略；`pack-gui.ps1` required 增 `gui/brands/xorcore.brand.json`。
- 发现页：H3C 与 XorcoreBMC 候选默认勾选；提示文案更新。精简模式品牌要求规范 id（别名如 `HDM`/`中科可控` 不放行并阻断）；高级模式保持原警告不阻断。
- 旧 `hosts.csv` 中 `10.0.0.10,...,Huawei` 属旧识别结果，需删行重扫或高级里改为 `XorcoreBMC`。

### 1.4 文档与版本
- `VERSION` 1.2.8 → **1.4.0**；`README.md`、`docs/gui-manual.md`（新增 2.5 简化流程、0.1 分模式必填表、报错表）、`docs/operation-manual.md`（§14.2/§14.3）、`gui/README.md`、`docs/架构设计文档.md` 同步。

## 2. 关键裁决（Rulings）

- `/25` 子网示例断言：计划文字掩码算错，按正确语义（`10.0.0.10` 与 `10.0.0.110` 同属 `/25` 网段 → true；`10.0.0.130` → false）写测试。
- `UF_DONT_EXPIRE_PASSWD` 计划注释写 0x40 有误，实现用正确值 `0x00010000` 并以测试锁死。
- 共享根读权限：建号后无条件对共享根 `icacls` 授读（比"先校验再授权"更严格），复用旧凭据时也调用 `TryGrantRead` 补授读；不改用户目录 ACL。
- `gui/brands` 归属：判定为 GUI 自有清单，解除共享物化映射并同步更新 `.gitignore` 与架构文档（否则干净克隆打包缺清单）。
- `osdeploy` 已有但凭据无口令：不重置账号，阻断并提示走高级/编辑凭据。
- 每次进入主机与计划页复位为精简模式（实现，而非改文档承诺）。
- 品牌阻断仅精简模式生效；高级模式维持既有"警告不阻断"。

## 3. 验证结果

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 共享物化 | `build\Sync-Shared.ps1` + `build\Test-SharedSync.ps1` | 78 项 0 漂移 |
| 品牌识别 | `h3c-bios-config\tests\test-brand-detect.ps1` | 全过（20 条 + 断言） |
| 发现 CLI | `aoto-dev-ops\tests\test-discover-cli.ps1` | 通过 |
| 全量回归 | `tools\dev\build.ps1 -Target all -Test` | 9 构建 0 警告 0 错误；Core.Tests 387 / FRU 221 / Config 94 / Aoto 283 / Restore 260 全过；仅 `BarcodeScanGui.Tests.AtomicFileWriterTests.Write_MoveThrowsIOException_FallsBackToSameVolumeSiblingKeepingTargetIntact` 在全量并行负载下偶发失败，单独运行通过（该模块未改动，既有 flaky；另 `ServerTools.Gui.Core.Tests.PowerShellSessionTests` 一条计时用例亦曾偶发失败、单跑通过） |
| 最终修复后 aoto | `tools\dev\build.ps1 -Target aoto -Test` | 290 通过 / 0 失败，0 警告 |
| 打包 | `aoto-dev-ops\gui\pack-gui.ps1` | `dist\aoto-dev-ops-gui.zip` 与 `-v1.4.0.zip` 各 66,941,552 字节、40 entries，含 `gui/brands/h3c.brand.json`、`gui/brands/xorcore.brand.json`、`VERSION=1.4.0` |
| 部署 | `tools\dev\deploy.ps1 -Target aoto` | `C:\aoto-dev-ops-gui` VERSION=1.4.0，40 文件与 zip 逐一哈希一致，旧 exe 备份 `.bak` |

未提交 git（用户未要求提交；新增文件如 `gui/brands/*.brand.json`、`PlanAutoFill.cs`、`Share*.cs`、测试与 notes 等为未跟踪状态）。

## 4. 待真机验收（用户侧）

1. `C:\aoto-dev-ops-gui\Aoto-DevOps-Gui.exe` 启动（管理员），「发现」扫描 `10.0.0.0/24`：10.0.0.10 应显示 `XorcoreBMC` 且默认勾选（先只读抓 `/redfish/v1` 原始 JSON 复核 §4.4.1 规则）。
2. 删除 `C:\aoto-dev-ops-gui\config\hosts.csv` 里旧的 `10.0.0.10,Huawei` 行后重新「加入 hosts.csv」。
3. 精简流程跑一台麒麟：主机名 → ISO（`C:\Users\ganxin01\Documents\装机工具\系统及相关驱动\麒麟V10SP2\Kylin-Server-V10-SP3-2403-Release-20240426-x86_64-LD-3260.iso`）→ BMC 账号/口令 → 系统口令 → 生成计划 → 开始安装 → 清理收尾。
4. 确认控制机防火墙放行 TCP 445（SMB）；验证 `osdeploy` 可 SMB 登录并读到共享根与硬链接 ISO（`net use \\10.0.0.110\OSDEPLOY /user:osdeploy <口令>`）。
5. 复用已有非 `osdeploy` share 账号时，确认 `TryGrantRead` 授权成功（失败会给出编辑凭据指引）。

## 4.1 v1.4.1 补充：发现页只展示候选 + 探测重试（2026-12-27）

- 现象：10.0.0.10 扫描显示「开放 2，候选 0」，发现页列出 508 行（多数"关闭"）且无勾选。根因：发现探测 curl `--max-time 3`、无重试、无 `--ssl-no-revoke`，该 BMC 的 TLS 重协商/schannel 吊销检查偶发超时 → 请求判失败 → 整台不成候选；GUI 又把 scanned 全部行展开。
- 改动：
  - `Core/Models/DiscoverRowBuilder.cs`：只保留 `IsCandidate == true` 的候选行（CLI `scanned` 契约不变）；`DiscoverView` 副标题/`NoCandidateHint` 文案更新，日志目标数兜底改为 `Summary?.Targets ?? (Scanned.Count>0 ? Scanned.Count : rows.Count)`。
  - `shared/powershell/H3C-Redfish-Lib.ps1` `Invoke-HdmDiscoverRequest`：加 `--ssl-no-revoke`、`--max-time 4`，对退出码 28/7/56 最多重试 3 次（间隔 400ms），其它退出码不重试；仅影响发现探测。
  - 测试：`DiscoverRowBuilderTests` 8 条（混合候选/非候选、全非候选、默认勾选等）；文档 `gui-manual.md`/`operation-manual.md`/`README.md` 与 `VERSION` 升 1.4.1。
- 验证：
  - `build\Sync-Shared.ps1` + `Test-SharedSync.ps1` 78 项 0 漂移；`test-discover-cli.ps1`、`test-hdm-discovery.ps1` 通过。
  - 全量 `build.ps1 -Target all -Test`：15/15 工程成功，Core.Tests 387 / FRU 221 / Config 94 / Aoto 292 / Restore 260 / Barcode 472 全通过、0 警告 0 错误。
  - 真机稳定性：仓库物化组件连跑 5 次 5/5 为 `XorcoreBMC` 候选；部署后的 `C:\aoto-dev-ops-gui` 组件再连跑 5 次 5/5 为 `XorcoreBMC` 候选（run1/2 各经历一次超时重试约 8s，run3-5 约 3.4-4s）。
  - 打包：`aoto-dev-ops-gui.zip` / `aoto-dev-ops-gui-v1.4.1.zip`（66,942,554 字节、40 entries）；部署 `C:\aoto-dev-ops-gui` VERSION=1.4.1，40 文件与 zip 哈希一致；GUI 已重新启动。
- 复查：独立 reviewer 判定通过（无 Critical/Important）；建议的 4 处 Minor（`--max-time 4` 注释、`Find-HdmScan` 注释、`DiscoverRow` 类注释、日志目标数兜底）已顺手修正并重跑 Sync/aoto 测试通过。

## 5. 后续可选项（deferred minors）

- `Resolve-RfBrand` OEM 枚举重复代码、步骤 1 未应用 excludes；`H3C-Redfish-Lib.ps1:1715` 注释与 `h3c-bios-config/docs/使用手册-详细讲解版.md:800` 旧顺序文案。
- `BrandManifestFilesTests` 增加文件数断言；`Sync-Shared.ps1` 硬编码 `'brands'`。
- 精简阶段 B 的取消检查、步骤 13 `SaveSettings` try/catch、`Refresh()` 生成中切页覆盖状态文案（既有）。
- 高级模式展开时精简区仍可见但不生效（可后续隐藏或标注）。
- `docs/工具使用手册/02-aoto-dev-ops/` 旧版手册品牌文案待同步。
- 计划/规格文本小笔误（`/25` 示例、既有用例数 14 非 15、VERSION 基数 1.2.8）未回改。
