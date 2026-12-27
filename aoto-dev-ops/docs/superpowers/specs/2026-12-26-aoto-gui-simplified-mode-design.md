# Aoto 批量装机 GUI 精简模式 + 自动推导 + 中科可控品牌识别修复 设计文档

- 日期：2026-12-26
- 状态：待评审
- 范围：`aoto-dev-ops`（GUI + Core + GUI 品牌清单 + 文档）、`shared/powershell`（品牌识别，跨三 GUI）、`h3c-bios-config/tests/test-brand-detect.ps1`（补用例）
- 发布版本：`1.4.0`（新增功能，次版本 +1；开发期不动，仅打包发布前递增）

## 1. 意图与背景

用户要在一台**中科可控**服务器上批量装**麒麟 V10 SP3**（ISO 在 `C:\Users\ganxin01\Documents\装机工具\系统及相关驱动\麒麟V10SP2\Kylin-Server-V10-SP3-2403-Release-20240426-x86_64-LD-3260.iso`），实际走一遍 GUI 后暴露两类问题：

1. **配置项过重**：
   - 「主机与计划」页把 30+ 字段全部摊开（`deploy.json` 的 share/raid/firmware/windows/callback + 主机表 6 列 + 凭据对话框三段 + 输出目录）；
   - 多数字段可由少量输入推导或由工具自动准备：`share.path` 必须等于 ISO 所在目录、`share.unc` 需要本机与 BMC 同网段网卡的 IP（留空会按默认路由选到 WLAN）、输出目录要求空目录、`share` 需要本机 Windows 账号（含目录读权限）、`sysUser`/两套口令、`windows.imageName` 装麒麟用不到、`raid.*`/`firmware.*` 常默认；
   - 用户明确要求：**只做「精简模式 + 自动推导」，生成计划与开始安装仍分两步**（不做一键合并）。
2. **中科可控被识别成 H3C / 品牌与界面不符**：
   - 共享发现层 `Resolve-RfBrand` 把 H3C 与 XorcoreBMC 都挂 `Oem.BMC` 键，仅靠有无 `Fru` 子节点区分，且按文档顺序命中即返回；中科可控根文档若 `Oem.BMC` 无 `Fru` 会先被判成 H3C；
   - GUI `gui/brands/h3c.brand.json` 缺 `id` 字段，启动即被 `BrandRegistry` 跳过（`app.log` 每次 WARN），只剩内置 H3C 兜底，GUI 品牌下拉只有 H3C，选不到 `XorcoreBMC`；
   - `hosts.csv` 里 10.0.0.10 现有旧记录 `brand=Huawei`（12/12 旧版本写入），同样错误。

## 2. 目标 / 非目标 / 反目标

### 目标

- 「主机与计划」页默认进入**精简视图**：只呈现必填项；其余收进可展开的「高级设置」。
- 精简模式下自动推导并落盘：`share.path`、`share.unc`、品牌、输出目录、`sysUser`、统一系统口令。
- 自动准备 share 一侧所需资源：专用共享根、ISO 链接、本机共享账号 `osdeploy` + 随机口令（DPAPI 存 `credentials.json`）。
- 修复中科可控识别：发现结果为 `XorcoreBMC`；GUI 品牌下拉可选 `XorcoreBMC`；`H3C + XorcoreBMC` 候选默认勾选。
- 生成计划 → 开始安装仍为两步；CLI 参数、JSON 输出、三份数据文件格式零变化。
- 补齐单测与文档；发布前按流程打包部署。

### 非目标

- 不合并"生成计划 + 开始安装"。
- 不改 `Batch-OSDeploy.ps1` / `scripts/*.ps1` 的参数、契约、执行语义。
- 不改 `hosts.csv` / `deploy.json` / `credentials.json` 的结构。
- 不自动决定 RAID 建卷（无可用逻辑盘时仍走默认规则/提示，见 4.2）。
- 不修改 `.worktrees/**`。
- 不实现"旧 hosts.csv 自动迁移品牌"（由用户删行重扫或高级里手工改，见 4.4）。

### 反目标（做了也算失败）

- 口令出现在命令行、日志、界面回显之外的文件或明文落盘。
- 自动创建管理员组账号，或改动用户目录（如 `C:\Users\<user>`）的 ACL。
- 在精简模式里静默清盘 / 静默建 RAID 卷 / 静默跨卷复制 4.7GB ISO。
- 放宽识别规则到"任意 200 响应/任意 OEM 键都算某品牌"造成误报。

## 3. 约束

- Windows + PowerShell 5.1 + .NET 8；`AotoDevOpsGui.Core` 仍为 `net8.0`（不引用 WPF；Windows 专用调用须 `[SupportedOSPlatform("windows")]` + 运行前 `OperatingSystem.IsWindows()` 守卫，与 `CredentialsFileService.Save` 同风格）。
- 不新增任何 NuGet / 外部程序依赖；仅用 Windows 内置（netapi32、`System.Net.NetworkInformation`）。
- 口令/凭据只走 `SecretProtector`（DPAPI）+ `CredentialsFileService`；`AppSettings` 不得出现口令字段。
- 共享层改动（`shared/powershell/H3C-Brand-Lib.ps1`）必须 `build\Sync-Shared.ps1` + `build\Test-SharedSync.ps1`，并按 AGENTS.md 回归 `build.ps1 -Target all -Test`，单独独立复审。
- 日志与界面文本统一 `LogRedactor.Redact`。
- 界面文案中文；代码注释中文；不引入 emoji。

## 4. 详细设计

### 4.1 精简 / 高级 视图（`Views/PlanView.xaml`）

「主机与计划」页默认显示**精简视图**（每次进入默认精简，不持久化切换状态）：

左侧主机表：
- 精简模式只显示/可编辑两列：`IP`、`主机名`；`品牌`、`磁盘序号`、`允许重装`、`备注` 隐藏（仍保留数据，不丢字段）。
- 按钮行保留：新增行 / 删除选中 / 从 CSV 导入… / 保存主机（精简视图下主要由「生成计划」自动保存）。

右侧精简区（必填，自上而下）：
1. `操作系统`：ComboBox（默认 `kylin`，保留 `windows` 可选项）。
2. `ISO 路径` + 浏览…（沿用 `OnBrowseIsoClick`）。
3. `BMC 账号` / `BMC 口令`（对当前主机表全部 IP 生效；口令框为 PasswordBox，不落 `settings.json`）。
4. `新系统用户名`（默认值 `kylin`，可改）/ `系统口令`（一个框，同时用于普通用户与 root；旁注"可在高级设置/编辑凭据里拆分"）。
5. 推导结果只读摘要（灰色文本，帮助用户看清自动结果）：
   - `共享目录：<自动推导>`
   - `共享地址：<自动推导>`
   - `输出目录：<点击生成计划时自动新建>`
6. 主按钮：`生成计划`（沿用 `OnGenerateClick` → 生成后切执行页，第二步仍由执行页「开始安装」触发）。

「高级设置」Expander（默认折叠）内放**现有全部控件**（原样迁移，不删）：主机表完整 6 列、`share.path`、`share.unc`、`share.credentialRef`、`raid.mode`、`raid.level`、`raid.createIfAbsent`、`firmware.minHdm`、`firmware.onUnsupported`、`windows.imageName`、`callback`、输出目录 + 浏览…、`编辑凭据…`、`保存安装配置`。

- 高级模式与精简模式共用同一套 `DeployProfile` 与 `_hosts` 数据；双向同步（切换只切 Visibility）。
- **模式判定（展开即高级模式，收起即精简模式）**：
  - 精简模式（Expander 收起，默认）：点击「生成计划」时，`share.path`、`share.unc`、输出目录、系统口令/账号、品牌来源一律按 4.2/4.3 的推导与精简输入写入，**覆盖** `deploy.json` 中的旧值（旧版手填的 share 配置在精简模式下不沿用）；`hosts.csv` 只补主机名/保留其他列。
  - 高级模式（展开 Expander）：完全沿用现有手工行为——表单值为准、现有校验、不触发 4.3 自动共享准备/账号创建、不自动新建输出目录、不改警告为阻断。
  - 收起 Expander 回到精简模式后，推导值重新接管（不做"上次推导值"记忆或跨进程持久化）。
- 发现页提示文案：`当前安装链路仅支持 H3C` → `H3C 与中科可控（XorcoreBMC）候选默认勾选；其他品牌需手动勾选，安装链路尚未验证`。

### 4.2 自动推导规则（Core 纯函数，可单测）

新增 `AotoDevOpsGui.Core/Config/PlanAutoFill.cs`（静态纯函数）。网卡枚举直接复用 `ServerTools.Gui.Core.LocalIpConfig.ReadAdapters()`（见 4.2.2），不再新增枚举器。

#### 4.2.1 `share.path` 与 ISO

- 精简模式下 `share.path` 不由用户填，由 4.3 的共享准备流程产出（固定 `C:\ProgramData\AotoDevOps\share`）。
- 传给 `prepare` 的 `-Iso` 为**共享根下的链接路径**（见 4.3），保证 CLI `Assert-BatIsoInSharePath` 通过。
- 精简模式不看 `deploy.json` 里旧的 `share.path`，每次按推导覆盖写入（旧值不沿用）。
- 高级模式：保留现有手工 `share.path` 校验（`DeployProfileService.Validate` 原样）与现有流程，不触发 4.3 的共享根/链接与账号准备（用户自备共享目录与 share 账号）。

#### 4.2.2 `share.unc`

- 网卡来源：**复用 `ServerTools.Gui.Core.LocalIpConfig.ReadAdapters()`**（`AotoDevOpsGui.Core` 已引用 `ServerTools.Gui.Core`）。它已有 `IsEthernet`（类型 Ethernet/GigabitEthernet + 名称/描述不含 Hyper-V/vEthernet/WSL/VMware 等虚拟标记）、`IsUp`、`IPv4`、`PrefixLength`、`Gateway`，与 FRU/Config 的“设置本机 IP”弹窗、DHCP 发现弹窗同一判定，避免自造过滤漏掉 vEthernet。
- 选择规则（纯函数 `SelectShareAddress(bmcIp, IReadOnlyList<NetworkAdapterInfo>) -> ShareAddressChoice{ Ip, UsedFallback, Reason }`）：
  1. 候选 = `IsUp && IsEthernet && 非回环 && IPv4 非空且非 169.254.*`；
  2. 按候选网卡的 `PrefixLength` 判断与 BMC IP **同子网**：命中 1 块 → 取它；命中多块 → 优先有 `Gateway` 的，仍并列按 `Name` 序取第一；
  3. 无命中 → 回退：候选中第一个有 `Gateway` 的，否则按 `Name` 序第一块；候选为空 → 返回空并报错提示；
  4. `UsedFallback=true` 时**黄色提示**"未找到与 BMC 同网段的以太网网卡，已回退本机地址 X；若 BMC 挂不上请到高级设置手填 share.unc"。
- 回退是近似实现（不查路由表度量，不等价 CLI 的 `Get-NetRoute` 最小 RouteMetric）；因 GUI 会显式传 `share.unc`，CLI 侧回退不再触发。
- 结果写入 `share.unc = \\<ip>\OSDEPLOY`。
- 多主机跨网段：只支持一个 `share.unc`（CLI 契约）；主机 IP 落在不同 /24 时给出黄色提示但不阻断（以首台主机推导）。

#### 4.2.3 输出目录

- 精简模式：每次点击「生成计划」都自动新建 `%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-<yyyyMMdd-HHmmss>`（重名追加 3 位序号/毫秒），不要求用户清空旧目录。生成成功后写回 `settings.OutputDirectory` 与 `LastOutputDir`（供下一次默认展示）。
- 高级模式：保留现有 `PlanOutputValidator.IsUsable` 校验与输入框。

#### 4.2.4 凭据字段

- `sysUser`：默认 `kylin`（精简区可改）。
- `系统口令`：写入 `system.sysPassword` 与 `system.rootPassword`（同值）；`sshPublicKey` 留空。
- `BMC 账号/口令`：写入凭据文件中主机表所有 IP 条目（`{user, pass}`）。口令框留空 → 表示"沿用凭据文件已存口令"（与凭据对话框"留空不修改"语义一致）；主机条目不存在且口令为空 → 校验失败并提示。
- 高级模式下仍可用「编辑凭据…」维护拆分后的三段。
- 保存时机：点击「生成计划」时统一合并（先 Load 现有 `credentials.json`，按上述规则合并后经 `CredentialsFileService.Save` 落盘，DPAPI 加密）。保存失败阻断生成计划。

#### 4.2.5 品牌

- 精简视图不提供品牌编辑；`hosts.csv` 的 `brand` 来自发现结果（修复后中科可控为 `XorcoreBMC`）。
- **仅精简模式**在生成计划前做品牌阻断校验：`host.Brand` 为空，或不在 GUI 品牌清单（`H3C`、`XorcoreBMC`）里 → 提示"请先到发现页重新扫描并加入主机，或在高级设置中补品牌"并阻断。存量 `hosts.csv` 里的 `Huawei`/`Dell` 等旧值同样按此阻断（用户删行重扫或在高级模式处理）。
- **高级模式**保持现有行为：品牌异常只记日志 + 黄色警告，不阻断（`PlanView.CollectBrandWarnings` 原样）。高级表品牌列可改。
- 不做"自动推导值 vs 手工值"的持久化判定：精简/高级由 4.1 的 Expander 状态决定（收起=覆盖式推导，展开=手工优先）。

### 4.3 share 资源自动准备（精简模式）

新增 `AotoDevOpsGui.Core/Security/SharePrepService.cs`（接口 + 决策逻辑可测）与 Windows 实现。

#### 4.3.1 共享根与 ISO 链接（`ShareWorkspacePreparer`）

- 共享根：`C:\ProgramData\AotoDevOps\share`（自动 `CreateDirectory`；`C:\ProgramData` 默认 ACL 为 `BUILTIN\Users:(OI)(CI)(RX)`，新建子目录继承，本地 `osdeploy` 天然可读；准备后仍校验一次可读性，不满足则用 `icacls` 仅对共享根授 `osdeploy:(OI)(CI)R`）。
- ISO 链接：`<共享根>\<原 ISO 文件名>`。
  - 同卷（ISO 与共享根同一 NTFS 卷）：用 `CreateHardLink`（P/Invoke kernel32，零拷贝、不改原文件）。若链接已存在且指向同一文件 → 复用；指向别处 → 重建。
  - 跨卷（硬链接失败 / 非 NTFS）：**不复制 ISO**。返回 `NeedsManual`，界面提示："ISO 不在 C 盘，无法自动建立共享目录；请在高级设置里手填 share.path（= ISO 所在目录）与 share 账号"并阻断生成计划。
- 其余文件（应答镜像 `answer-<planId>-<ip>.img`）由 CLI 写入 `plan.share.path`（即共享根），与现有逻辑一致。

#### 4.3.2 共享账号（`ShareAccountProvisioner`）

决策顺序（纯函数 `DecideShareAccount(credentialsHasShare, localUserExists) -> ReuseStored | CreateNew | NeedsManual`）：
1. `credentials.json` 已有 `share` 条目且 `user` 非空、`pass` 非空（含 DPAPI 密文）→ `ReuseStored`：不动账号、不重写凭据。
2. 本机无同名本地账号 `osdeploy` → `CreateNew`：
   - 生成 24 位随机口令（`RandomNumberGenerator`，含大小写/数字/符号，避开 shell 敏感字符）；
   - 用 Win32 `netapi32.dll`：`NetUserAdd`（level 1：`USER_PRIV_USER`、`UF_SCRIPT | UF_DONT_EXPIRE_PASSWD`、注释 `Aoto DevOps SMB share`），**不加入 Administrators 组**；P/Invoke 传口令，避免口令出现在进程命令行；失败则返回错误；
   - 写入 `credentials.json` 的 `share = { user: "osdeploy", pass: <明文，由 CredentialsFileService 加密为 dpapi:> }`；
   - 写日志只记"已创建本机共享账号 osdeploy（口令已加密保存）"，绝不记口令。
3. 本机已存在 `osdeploy` 但 `credentials.json` 无 `share` 凭据 → `NeedsManual`：**不重置**该账号口令；界面提示"检测到本机已存在 osdeploy 账号，但凭据文件没有它的口令；请在高级设置→编辑凭据…里填写 share 段，或改用其他账号"，阻断生成计划。

#### 4.3.3 与既有共享逻辑的关系

- `Initialize-BatShare`（`scripts/Bat-Media.ps1`）已做：路径存在、共享名正则、同名共享路径一致复用、不存在则 `New-SmbShare -ReadAccess $shareUser`；本次不改脚本。
- 共享名固定 `OSDEPLOY`（`share.unc` 末段），`share.credentialRef` 固定 `share`。
- 原有 `share.unc` 自动回退逻辑保留；GUI 推导后显式传入，二者一致。

### 4.4 品牌识别与清单修复

#### 4.4.1 共享层 `Resolve-RfBrand` 规则调整（`shared/powershell/H3C-Brand-Lib.ps1`）

现状（命中即返回）：① 按 Root→System→Manager 顺序、按文件名序（`h3c` 在 `xorcore` 前）匹配 `Oem.*` 键（`Oem.BMC` 无 `Fru` → H3C）；② 厂商文本正则；③ 型号文本正则；④ System Id 正则。

改为：
1. **Override**（不变）。
2. **强证据 OEM 子路径**：遍历三份文档，任一 profile 的 `requiresOemSubPath` 满足（即任一文档存在 `Oem.BMC.Fru`）→ 直接返回该品牌（`XorcoreBMC`）。保持"Fru 优先于文本"。
3. **厂商/型号文本**（原第 2 步，两阶段：先 manufacturer 再 model，规则不变）→ 命中即返回（`中科可控/GreatWall/Sugon/Xorcore` → `XorcoreBMC`；`H3C/新华三` → `H3C`；其余品牌同现状）。
4. **OEM 键兜底**（原第 1 步，去掉 requiresOemSubPath 分支；`excludesOemSubPath` 仍生效）→ `Oem.BMC` 无 `Fru` 时判 `H3C`（纯 H3C 行为保持）。
5. **System Id 正则**（不变）。
6. `Unknown`。

兼容性核对（对应 `h3c-bios-config/tests/test-brand-detect.ps1` 现有 15 个用例）：H3C via `Oem.BMC`（Manufacturer=H3C）→ 第 3 步命中 H3C ✓；Xorcore via `Oem.BMC.Fru + Manufacturer=H3C` → 第 2 步命中 XorcoreBMC ✓；Dell/HPE/Huawei/Lenovo via `Oem.*`（无文本命中）→ 第 4 步 ✓；Inspur/HPE ProLiant/Lenovo ThinkSystem via 文本 → 第 3 步 ✓；Dell/Inspur via System Id → 第 5 步 ✓；Unknown ✓。

新增用例：
- `Root.Oem.BMC {}`（无 Fru）+ `System.Manufacturer=中科可控` → `XorcoreBMC`（修复前为 H3C）；
- 同上但 `System.Manufacturer=GreatWall` / `Sugon` → `XorcoreBMC`；
- `Root.Oem.BMC {}` + `System.Manufacturer=H3C` → `H3C`（不回退）；
- 无 Oem 键、仅 `System.Product=R6240H0` + `Manufacturer=中科可控` → `XorcoreBMC`；
- 三份文档任一含 `Oem.BMC.Fru`（Root 侧）→ `XorcoreBMC`。

#### 4.4.2 GUI 品牌清单（`aoto-dev-ops/gui/brands/`）与共享物化映射纠正

根因补充：`build/SharedSync.Map.ps1` 的 `$SharedSync_BrandSingleTarget` 把共享 canonical 的 **vendor profile**（`shared/powershell/brands/h3c.brand.json`，字段 `brand/identity/resources/...`，无 `id`）物化到了 `aoto-dev-ops/gui/brands/h3c.brand.json`；而 GUI `BrandRegistry` 要的是 **GUI 清单格式**（`id/displayName/aliases/discover/defaultFirmwareMin/vendorLib`）。两种格式不同，只改 GUI 副本会在打包前被 `Sync-Shared` 覆盖回去，且只改副本会被 `Test-SharedSync` 判漂移。因此：

- **解除该错误映射**（GUI 品牌清单改为 GUI 层自有数据，不再由共享层物化）：
  - `build/SharedSync.Map.ps1`：删除 `$SharedSync_BrandSingleTarget` 变量及头部注释中 `aoto-dev-ops/gui/brands/h3c.brand.json（仅该文件）` 一行。
  - `build/Sync-Shared.ps1`：删除 `$brandSingleTarget = $SharedSync_BrandSingleTarget` 及品牌目录循环里 `if ($bf.Name -eq $brandSingleTarget.Only) { ... }` 分支。
  - `build/Test-SharedSync.ps1`：同步删除品牌目录循环里的 `$SharedSync_BrandSingleTarget` 分支。
  - 物化项由 79 项变为 78 项（少 1 个 gui/brands 目标）；canonical `shared/powershell/brands/h3c.brand.json`（vendor profile）不动。
- 重写 `aoto-dev-ops/gui/brands/h3c.brand.json` 为 GUI 清单格式：
  ```json
  {
    "id": "H3C",
    "displayName": "H3C（HDM）",
    "aliases": ["H3C", "HDM"],
    "discover": true,
    "defaultFirmwareMin": "3.31",
    "vendorLib": "vendor/H3C-Redfish-Lib.ps1"
  }
  ```
- 新增 `aoto-dev-ops/gui/brands/xorcore.brand.json`：
  ```json
  {
    "id": "XorcoreBMC",
    "displayName": "中科可控（XorcoreBMC）",
    "aliases": ["XorcoreBMC", "Xorcore", "中科可控", "Sugon", "GreatWall"],
    "discover": true,
    "defaultFirmwareMin": "",
    "vendorLib": "vendor/H3C-Redfish-Lib.ps1"
  }
  ```
- `gui/pack-gui.ps1`：`required` 列表增加 `gui/brands/xorcore.brand.json`；打包已按 `*.brand.json` 收集无需改收集逻辑；打包前的 `Sync-Shared`/`Test-SharedSync` 会按新映射校验。
- `DiscoverRowBuilder.IsH3C` 改为"可默认勾选品牌集合"：`H3C`、`XorcoreBMC` 默认勾选（更新 `DiscoverView` 提示文案、相关测试）。
- 说明：`DefaultFirmwareMin`/`VendorLibRelativePath` 目前除 `BrandRegistry` 存取外无其它调用点（仅数据属性），切换为文件清单后无行为变化；`BrandRegistry` 仍保留内置 H3C 兜底（清单缺失时不至于空）。

#### 4.4.3 历史数据处理

- `C:\aoto-dev-ops-gui\config\hosts.csv` 已有 `10.0.0.10,...,Huawei`：修复后需删除该行重新扫描加入，或在高级设置品牌列手工改为 `XorcoreBMC`。写入使用手册"升级/修复说明"。
- 是否提供"加入时刷新已存在 IP 的品牌"不在本次范围。

### 4.5 文案与文档

- `docs/gui-manual.md`：新增"简化流程（装麒麟）"小节（按 4.1 步骤）与"高级设置里每项含义"对照；更新版本号引用；补充 share 自动准备说明与回退指引、品牌修复说明。
- `aoto-dev-ops/README.md`：版本号引用、精简模式一句话说明。
- `VERSION`：打包前递增至 `1.4.0`。

### 4.6 错误处理与提示（精简模式）

| 场景 | 行为 |
| --- | --- |
| 主机表为空 / 主机名为空 | 沿用 `HostsCsvService.Validate` 阻断并提示 |
| 未选 ISO / ISO 不存在 | 提示并阻断 |
| ISO 在非 C 盘 / 非 NTFS（无法硬链接） | 提示改用高级设置手填 `share.path` 与 share 账号 |
| BMC 账号为空 / 无已存口令且本次未填 | 提示并阻断 |
| 系统口令为空且无已存口令 | 提示并阻断 |
| 本机已有 `osdeploy` 但凭据无 `share` | 提示走高级/编辑凭据，阻断 |
| 创建本机账号失败（非管理员/策略） | 提示错误并指引手填 share 账号，阻断 |
| 找不到同网段以太网网卡 | 黄色提示回退值，不阻断（用户可见推导出的 UNC） |
| 品牌为空或未知（仅精简模式） | 提示重扫/高级补品牌，阻断；高级模式维持警告不阻断 |
| 新输出目录创建失败 | 提示并阻断 |
| `prepare` 失败 | 沿用现有错误展示（`Redact` 后） |

### 4.7 安全

- 新增敏感数据流：精简区 BMC 口令、系统口令、share 随机口令——只在内存 + `credentials.json`（DPAPI）；不写 `settings.json`、不写日志、不进命令行（prepare 仍走 `AOTO_GUI_SECRET`）。
- `NetUserAdd` 经 P/Invoke 传口令；不创建管理员账号；不改用户目录 ACL；只创建 `C:\ProgramData\AotoDevOps\share` 并在必要时对其授读。
- 随机口令使用 `RandomNumberGenerator`。

## 5. 文件清单（预计）

新增：
- `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/PlanAutoFill.cs`（`SelectShareAddress` / 输出目录命名 / `DefaultSysUser` 等纯函数）
- `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Security/ShareWorkspacePreparer.cs`
- `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Security/ShareAccountProvisioner.cs`
- `aoto-dev-ops/gui/brands/xorcore.brand.json`
- 对应测试（`Config/PlanAutoFillTests.cs`、`Security/SharePrepTests.cs`、`Models/DiscoverRowBuilderTests.cs` 增补、`Brands/BrandRegistryTests.cs` 增补、`Brands` 清单加载测试）

修改：
- `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml` / `PlanView.xaml.cs`
- `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/DiscoverView.xaml`（提示文案）
- `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Models/DiscoverRowBuilder.cs`
- `aoto-dev-ops/gui/brands/h3c.brand.json`（改为 GUI 清单格式）
- `aoto-dev-ops/gui/pack-gui.ps1`
- `build/SharedSync.Map.ps1`、`build/Sync-Shared.ps1`、`build/Test-SharedSync.ps1`（解除 gui/brands 的共享物化映射）
- `shared/powershell/H3C-Brand-Lib.ps1`
- `h3c-bios-config/tests/test-brand-detect.ps1`
- `aoto-dev-ops/docs/gui-manual.md`、`aoto-dev-ops/README.md`、`aoto-dev-ops/VERSION`（发布前）

不改：`Batch-OSDeploy.ps1`、`scripts/*.ps1`、`templates/*`、`hosts.csv/deploy.json/credentials.json` 结构、CLI 参数。

## 6. 兼容性与迁移

- 老用户的 `deploy.json` 手填 `share.path`/`share.unc`：在高级模式下保持生效（原逻辑）；在精简模式下会被推导值覆盖（Expander 收起即精简模式，展开即高级模式，无额外记忆状态）。
- `hosts.csv` 旧记录不改结构；品牌修复属识别层，旧行需手工重扫（4.4.3）。
- `dpapi` 密文仍绑定当前 Windows 用户/机器；换机器需重录（原有约束）。
- 共享层识别改动影响 FRU/Config/aoto 三 GUI 与 `h3c-bios-config` 脚本，需按 AGENTS.md 回归。

## 7. 测试与验收

1. Core 单测（xUnit）：
   - `PlanAutoFill`：`SelectShareAddress`（同网段唯一命中 / 多命中取有网关再按名 / 无命中回退有网关 / 无候选返回空 / 跨网段提示）、输出目录命名（重名去重）、系统口令映射。
   - `ShareWorkspacePreparer`：同卷链接、已存在同指向复用、跨卷 `NeedsManual`（路径逻辑注入隔离，不真实动系统）。
   - `ShareAccountProvisioner`：`DecideShareAccount` 三分支、随机口令强度与字符集；Windows 实际创建在受控手工步骤验证（不自动创建真实账号的测试用接口隔离）。
   - `BrandRegistry`：加载 `h3c.brand.json` + `xorcore.brand.json` 无 WARN、可 `Find("XorcoreBMC")`/别名"中科可控"；清单缺失时仍回落内置 H3C。
   - `DiscoverRowBuilder`：H3C 与 XorcoreBMC 默认勾选，其他不勾选。
2. 共享层：`h3c-bios-config/tests/test-brand-detect.ps1` 新增/既有用例全过。
3. 构建/回归：
   - 改共享层（brand lib）与 `build/` 映射：`build\Sync-Shared.ps1` 后 `build\Test-SharedSync.ps1` 必须 0 漂移；`build.ps1 -Target all -Test`。
   - 仅 GUI 改动：`build.ps1 -Target aoto -Test`。
   - 其余工具打包前的 `Sync-Shared`/`Test-SharedSync` 不受移除 gui/brands 映射影响（不涉及其它工具目标）。
4. 打包：`aoto-dev-ops\gui\pack-gui.ps1`（含 `xorcore.brand.json` 必需条目校验）；`tools\dev\deploy.ps1 -Target aoto` 部署 C 盘。
5. 真机验收（用户侧，待 10.0.0.10 上线）：只读 `discover` 应显示 `XorcoreBMC`；按精简流程（扫描→加入→主机名→ISO→BMC 账号口令→系统口令→生成计划→开始安装→清理收尾）跑通一台麒麟。
6. 待真机复核：10.0.0.10 当前离线（ping 不通、443/80 关闭，ARP 有 Stale 条目 `E8-61-1A-B0-0E-E6`），上线后先只读抓 `/redfish/v1` 原始 JSON 确认误判根因与 4.4.1 规则。

## 8. 风险与未决

- **真机 Redfish 文档结构未知**：中科可控根/系统文档的 `Oem` 与 `Manufacturer` 实际值未抓取；4.4.1 规则在 mock 与新用例上可验证，但需上线后真机复核。
- **硬链接方案依赖同卷 NTFS**：用户当前 ISO 在 C 盘、ProgramData 在 C 盘可命中；跨卷回退到高级手动模式（不做 4.7G 复制）。
- **账号自动创建属本机系统改动**：会新建本地用户 `osdeploy`（仅 Users 组）；已有同名账号时绝不重置，改为提示。若用户/安全策略不接受自动建账号，可按评审意见改为"只支持已有 share 凭据或手填"。
- **`Resolve-RfBrand` 调序的跨工具影响**：影响 FRU/Config/aoto 与脚本的品牌识别；已用现有 15 个用例逐一核对顺序变化，回归需全量跑。
- **`build/` 共享物化映射改动**：删除 gui/brands 的物化目标后，`aoto-dev-ops/gui/brands/*.brand.json` 成为手工维护的 GUI 数据，后续不会再被 Sync-Shared 覆盖或校验；需在 mapping 注释写明归属，避免以后误加回。
- **口令经精简区统一填写**：`sysPassword` 与 `rootPassword` 同值；如需不同，走高级/编辑凭据拆开。
- **回退网卡选择为近似实现**：不查路由表度量；同一台机多块以太网卡且都无网关时按接口名取第一块，可能不是系统默认路由网卡（有黄色提示、用户可高级手填）。
