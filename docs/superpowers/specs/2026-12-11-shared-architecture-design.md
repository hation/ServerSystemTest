# 共享架构设计：底层 Redfish/IPMI 能力 + GUI 复用 + 对外契约统一

- 日期：2026-12-11
- 状态：待用户评审（brainstorming + builder check 已完成，见 §11；评审通过后方可进入 writing-plans）
- 适用仓库：`C:\Users\ganxin01\Documents\trae-work\ServerSystemTest`（唯一 git 仓库）

## 1. 背景与意图（Intent & Why）

本仓库下存在多个"同一套架构衍生出的工具"，它们都在通过 **Redfish / IPMI** 操作服务器（BMC/BIOS/FRU/OS 部署等），只是职能不同。当前代表：

- `h3c-bios-config/`：H3C BIOS/BMC 配置与 FRU 工具（PowerShell + 两个 WPF GUI）。
- `aoto-dev-ops/`：批量 OS 部署 / BMC 账号等运维工具（PowerShell + 一个 WPF GUI）。

问题：**共性能力被复制多份**，改一处要改多处，且已经出现"复制后漂移"。

- 底层 PowerShell 库 `H3C-Redfish-Lib.ps1`、`H3C-Brand-Lib.ps1`：在 `h3c-bios-config/scripts/` 与 `aoto-dev-ops/vendor/` 目前字节一致（SHA256 相同），但这是"拷贝式共享"，靠人肉同步。
- 发现契约不一致：`aoto-dev-ops/components/HdmDiscovery/Invoke-HdmDiscovery.ps1` 与 `h3c-bios-config/scripts/H3C-Discover.ps1` 是两套参数、两套 JSON、两套退出码。
- GUI 层重复严重：三个 Core 项目（`H3CConfigGui.Core`、`H3CFruGui.Core`、`AotoDevOpsGui.Core`）存在大量同名近同内容文件（`ProcessRunner`/`LogRedactor`/`DiscoverParser`/凭据/主机存储/本机 IP 等），两个 h3c WPF 项目也各自复制了主题与公共对话框。

意图：把**共性能力抽为单一事实来源（single source of truth）**，实现"改一次，所有衍生工具生效"，同时保持工程化、健壮、不臃肿。

## 2. 目标 / 非目标 / 反目标

### 目标
1. 底层 Redfish/IPMI/品牌能力强制定位到一处共享来源，工具侧不再各自维护副本。
2. 对外（GUI/CLI 交换）**发现契约统一收敛**为唯一一份规范 + 唯一一份解析实现。
3. GUI 层抽出可复用的公共基础设施（Tier A：纯 C# 无 UI）与主题/公共对话框（Tier B：WPF），业务页面各自保留。
4. 各工具打包产物自包含（解压即用），不依赖"并排部署"。
5. 有校验手段防止再次漂移。

### 非目标
- 不合并各工具的业务页面/业务逻辑（Discover 页、Config 页、FRU 主界面、OS 部署页各自保留）。
- 不改动 Redfish/IPMI 的业务语义（请求路径、字段、BIOS 配置逻辑不动）。
- 不为"统一外观"强制重写各工具业务界面；Tier B 只共享主题基座与通用对话框。
- 不引入新语言/新运行时；继续 PowerShell 5.1 + curl.exe + .NET 8（WPF / 类库）。

### 反目标（做了即失败）
- 形成"共享库 + 各工具再次本地拷贝且无人校验"的新漂移。
- 让工具在单独部署时因缺少共享库而无法运行。
- 用一个巨型共享项目把所有 GUI 耦合在一起，导致任一工具改动都触发全量重建/回归。
- 破坏既有调用方（尤其 h3c 现有 GUI/脚本）的可用性而无迁移。

## 3. 约束

- **单一 git 仓库**：`ServerSystemTest` 是唯一仓库，`h3c-bios-config/`、`aoto-dev-ops/` 是其子目录；无嵌套 `.git`。
- **部署可能分离**：两个工具打包后可能各自独立分发，**不保证并排放置**。
- 运行环境：Windows + PowerShell 5.1；HTTP 一律 `curl.exe`；GUI 为 .NET 8（`net8.0-windows` WPF）+ Core 类库 `net8.0`。
- **禁止删除用户数据/输入/交付物**；源码级重复件允许删除（`git rm`）并改为生成物（已与用户确认，见 §7-8）。改动脚本需同步 README/操作手册并递增版本，产出带/不带版本号两个 zip。
- 效率约束：后续工作要能快速分辨"与目标工具相关的文件"，不浪费资源读无关文件。

## 4. 现状证据（只列与本目标相关的文件）

### 4.1 共享 PowerShell 层（现为两份拷贝）
- `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1`、`h3c-bios-config/scripts/H3C-Brand-Lib.ps1`
- `aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1`、`aoto-dev-ops/vendor/H3C-Brand-Lib.ps1`
  - 上述四个文件两两 **SHA256 相同**（字节一致拷贝）。
- 品牌 profile（多处拷贝）：`h3c-bios-config/scripts/brands/*.brand.json|*.brand.ps1`、`aoto-dev-ops/vendor/brands/*`，以及 aoto GUI 侧 `aoto-dev-ops/gui/brands/h3c.brand.json`（第 4 份，aoto GUI 运行时读取）。
- 公共能力（库内函数）：连接与 HTTP（`Connect-HDM`/`Invoke-Rf`/`Get-Rf`/`Patch-Rf`/`Post-Rf`/`Invoke-CurlRaw`）、BMC 发现（`Find-HdmScan`/`Find-HdmCandidates`/`Get-HdmScanTargets`/`Get-HdmDiscoverySubnets`/`ConvertFrom-HdmCidr`/`Get-HdmCidrHostRange`/`Test-HdmIPv4`）、端口扫描 `Get-HdmOpenTarget`、会话缓存（DPAPI）、FRU/BIOS、`Resolve-RfBrand`/`Get-RfBrandProfile`。
- `aoto-dev-ops/pack.ps1` 已内含"vendor 单一事实来源"逻辑：本地缺失时从 `../h3c-bios-config/scripts/` 复制（但**仅在缺失时复制，不刷新**，漂移仍会发生）。

### 4.2 发现契约不一致（核心待统一项）
| 维度 | `aoto components/HdmDiscovery/Invoke-HdmDiscovery.ps1`（有 `HdmDiscovery.contract.md`） | `h3c scripts/H3C-Discover.ps1` |
|---|---|---|
| 参数 | `-Ranges -Ports -TimeoutSec -User -PassEnv -Brands -SessionCachePath -Json -ProbeScript -LibDir` | `-User -Pass -Json -OutDir -TimeoutSec=15 -ScanRanges -Yes` |
| JSON 顶层 | `{command,ranges,candidates[],scanned[],summary{hosts,targets,open,candidates,elapsedSec}}` | `{success,action="Discover",count,candidates[],scanned[],selected,error}` |
| 候选字段 | `ip,port,brand,base,source,authRequired` | `base,ip,port,scheme,user,vendor,product,serial,authRequired,source` |
| scanned 粒度 | 每 `ip:port` 一行，`state∈open/closed/filtered/error` | 每 IP 一条 |
| 口令 | 只读环境变量（默认 `AOTO_GUI_SECRET`），不接受命令行明文 | `-Pass` 参数 |
| 退出码 | `0` 有候选 / `1` 零候选（JSON 仍完整）/ `2` 参数或库缺失 | `0` 有候选 / `2` 未发现 / `1` 参数错误 |
| 结果落盘 | 无 | `-OutDir` 写 `result.json` |

### 4.3 GUI 层（各自保留 → 本次部分复用）
三个 Core 项目中的同名文件大小/哈希（节选，均为 net8.0）：

| 文件 | H3CConfigGui.Core | H3CFruGui.Core | AotoDevOpsGui.Core |
|---|---|---|---|
| ProcessRunner.cs | 3199B | 2857B | 4456B |
| LogRedactor.cs | 864 | 614 | 1560 |
| DiscoverParser.cs | 7065 | 6908 | 767 |
| ScanRangeParser.cs | 3096 | 3093 | — |
| LocalIpConfig/Elevation/Store | 18595/8013/5262 | 18592/8007/5259 | — |
| CredentialStore.cs | 1510 | 1478 | （DpapiProtector.cs） |
| HostsStore.cs | 2458 | 2386 | （HostsCsvService.cs） |
| Themes/DesignSystem.xaml | 2070 | 2026 | 1829 |

结论：**h3c 内部两个 Core / 两个 WPF 项目之间是"复制后微漂移"**（多数仅差 3~6 字节，疑似命名空间差异）；aoto 的结构与命名另有差异（`ScriptLocator` vs `ScriptPaths`、`JsonResultParser`、`DpapiProtector`），属"同概念不同实现"。

### 4.4 打包、版本与其它共享数据（现状事实）

- **打包单元共 5 个**（非"每工具两个"）：`h3c-bios-config/pack.ps1`、`h3c-bios-config/gui/pack-gui.ps1`、`h3c-bios-config/gui/pack-config-gui.ps1`、`aoto-dev-ops/pack.ps1`、`aoto-dev-ops/gui/pack-gui.ps1`。
- **版本位 3 个**：`h3c-bios-config/VERSION`（CLI）、`h3c-bios-config/gui/VERSION`（h3c GUI，独立）、`aoto-dev-ops/VERSION`。
- h3c GUI 与 aoto GUI 均打包为 **single-file 自包含 exe**（`dotnet publish`），zip 内不出现独立共享 dll。
- **h3c 专属数据**：`h3c-bios-config/scripts/bios-profiles/*`（品牌 BIOS/FRU 映射），aoto 不消费 → 不纳入共享。
- **测试 runner（自建 PS，非 Pester）**：`h3c-bios-config/tests/run-all.ps1`、`aoto-dev-ops/tests/run-tests.ps1`。

## 5. 总体方案

### 5.1 目录布局（仓库根新增 `shared/`）

```
ServerSystemTest/
  shared/
    powershell/                 # 底层共享 PS 能力（单一事实来源）
      H3C-Redfish-Lib.ps1
      H3C-Brand-Lib.ps1
      brands/                   # *.brand.json + *.brand.ps1
      discovery/
        Invoke-HdmDiscovery.ps1 # 统一发现入口（唯一契约实现）
        HdmDiscovery.contract.md
    gui/
      ServerTools.Gui.Core/     # Tier A：net8.0，纯 C# 无 UI 依赖
      ServerTools.Gui.Wpf/      # Tier B：net8.0-windows，共享主题 + 通用对话框
  build/
    Sync-Shared.ps1             # 把 shared/ 物化到各工具本地路径
    Test-SharedSync.ps1         # 校验各工具本地副本与 shared/ 无漂移
  h3c-bios-config/
  aoto-dev-ops/
```

设计取舍：**canonical 放在中性的 `shared/`**，不归属任一工具（工具是对等衍生关系，不应让某个工具"拥有"共享库）。

### 5.2 共享 PowerShell 层：单一来源 + 物化 + 校验

问题：PS 脚本靠 `. "$PSScriptRoot\H3C-Redfish-Lib.ps1"` 按物理路径 dot-source，且 `H3C-Brand-Lib.ps1`/`brands/` 必须与库同目录（库用 `$PSScriptRoot/brands` 定位 profile）；部署时工具可能独立分发。故需要"开发期单一来源 + 打包期自包含"。

方案：
1. **canonical**：`shared/powershell/**`（库 + 品牌）与 `shared/powershell/discovery/**`（统一发现入口）。
2. **物化**：`build/Sync-Shared.ps1` 将 canonical 拷贝到各工具"期望的本地路径"：
   - `h3c-bios-config/scripts/`（`H3C-Redfish-Lib.ps1`、`H3C-Brand-Lib.ps1`、`brands/`）
   - `aoto-dev-ops/vendor/`（同上）
   - `h3c-bios-config/scripts/discovery/`（共享发现入口 `Invoke-HdmDiscovery.ps1` + 契约 md，供 `H3C-Discover.ps1` 薄包装定位）
   - `aoto-dev-ops/gui/brands/`（第 4 份品牌副本，v1 先纳入同步以消漂移）
   - `aoto-dev-ops/components/HdmDiscovery/`（发现入口 + 契约 md）
   - 各工具本地副本标记为**生成物**（`git rm` 后加入 `.gitignore`，禁止手改）。
   - **不共享**：`h3c-bios-config/scripts/bios-profiles/`（h3c BIOS 工具专用）。
3. **打包**：各工具 `pack.ps1` 首先运行 `Sync-Shared.ps1`，再打包 → zip 内自带 materialized 副本，保证独立可运行。
4. **校验**：`build/Test-SharedSync.ps1` 重算哈希，断言各本地副本与 `shared/` 一致；任一不一致即失败。**接入既有 runner**（仓库用自建 PS runner，非 Pester）：`h3c-bios-config/tests/run-all.ps1` 与 `aoto-dev-ops/tests/run-tests.ps1` 各调用它，保证日常/CI 执行（防漂移护栏）。

命名：PS 库文件名**保持 `H3C-*.ps1`**（避免全仓 dot-source 点大范围改动，亦符合"禁止删除用户文件"）；`shared/` 目录本身中性。

### 5.3 统一发现契约（唯一规范）

以 `aoto-dev-ops/components/HdmDiscovery/HdmDiscovery.contract.md` 为**基准**（它更完整、面向 GUI 冻结），收敛为**唯一契约**并回到 `shared/powershell/discovery/`：

- **参数**统一：`-Ranges -Ports -TimeoutSec -User -PassEnv -Brands -SessionCachePath -Json -ProbeScript -LibDir [-OutDir]`。
  - 口令一律只读环境变量（默认 `AOTO_GUI_SECRET`）；**取消命令行明文 `-Pass`**（h3c 侧迁移到环境变量）。
- **JSON 顶层**统一为：`{command:"discover", ranges[], candidates[], scanned[], summary{hosts,targets,open,candidates,elapsedSec}}`。
- **候选字段取超集**（兼容 h3c 现有 GUI 展示需求）：`ip,port,brand,base,source,authRequired` + `scheme,user,product,serial,vendor`。
- **scanned**：每 `ip:port` 一行，`state∈open/closed/filtered/error`（采纳 aoto 枚举）。
- **退出码**统一：`0` 有候选 / `1` 零候选（`-Json` 时 JSON 仍完整）/ `2` 参数或库缺失。
  - ⚠️ 这将**改变 h3c 现有语义**（h3c 原为 `2=未发现、1=参数错`），必须同步改造 h3c 调用方与 GUI 解析。
- **结果落盘**：保留 `-OutDir` 写 `result.json`（供 GUI 解析），内容与 stdout JSON 同构。
- **H3C-Discover.ps1 的处置**：改为**薄包装**——保留其原参数名（`-Pass`/`-ScanRanges`/`-Yes` 等）做兼容映射，内部调用共享入口，输出统一契约。降低对既有 h3c 使用者的破坏。

### 5.4 共享 GUI 层

**Tier A｜`shared/gui/ServerTools.Gui.Core`（net8.0）** — 抽取纯逻辑、无 WPF 依赖的公共件：
- 进程与 CLI：`ProcessRunner`（+`ProcessResult`/`ProcessRunnerOptions`）、`PowerShellInvoker`、凭据/DPAPI 保护器、脚本定位 `ScriptLocator`（融合 h3c `ScriptPaths` 与 aoto `ScriptLocator`）。
- 存储：主机列表（CSV）、凭据存储、应用设置存储（合并 `HostsStore`/`HostsCsvService` 等）。
- 网络/解析：CIDR/网段与扫描范围解析（融合 `ScanRangeParser` 与 `LocalSubnetProvider`）、**统一发现结果解析器 `DiscoverParser`**（对应 5.3 契约，唯一实现）、`LocalIpConfig/LocalIpElevation/LocalIpStore`（h3c 现成，aoto 可选接入）。
- 日志：`LogRedactor`（脱敏）。
- 消费者：三个 Core 项目改为 `ProjectReference` 该库；工具特有 ArgsBuilder/业务模型保留在各自 Core。

**Tier B｜`shared/gui/ServerTools.Gui.Wpf`（net8.0-windows）** — 抽取 WPF 资源与通用对话框：
- 主题基座：`Themes/DesignSystem.xaml`、`ThemeOverrides.Dark.xaml`（以现状最完整的一份为基，合并三份差异）。
- 通用对话框：`LogViewerDialog`、`ScanRangeDialog`、`LocalIpDialog`、`ConfirmDialog`（必要时 `PreviewDialog`）。
- 消费者：h3c 两个 WPF 项目、aoto WPF 项目引用该库；**业务窗口（DiscoverWindow/ConfigWindow/MainWindow 等）各自保留**。

### 5.5 打包与版本

- **打包单元**：现有 5 个 pack 脚本（见 §4.4）；**每个 pack 脚本产出两个 zip（带/不带版本号）→ 共约 10 个产物**（纠正"每工具两个 zip"）。
- 各 `pack.ps1` **先运行 `Sync-Shared.ps1`**，再打包 → zip 内自带物化副本（库/品牌/发现组件），保证独立可运行。
- GUI 打包**保持现状的 single-file 自包含发布**：共享 GUI 库被编译进 exe，zip 内**不出现独立 dll/pdb**。
- **版本位 3 个**（见 §4.4）：共享层变更只 bump 受影响层——纯共享 PS 逻辑改动 → 至少 `h3c-bios-config/VERSION` + `aoto-dev-ops/VERSION`；GUI 共享库改动 → 对应 GUI `VERSION`。同步 README/操作手册。
- 新增校验：打包前断言物化副本与 `shared/` 一致（复用 §5.2 的 `Test-SharedSync.ps1`）。

## 6. 各工具改造点（高层）

### h3c-bios-config
- `scripts/` 下的库、`brands/`、`scripts/discovery/` 改为由 `shared/` 物化（生成物）。
- `H3C-Discover.ps1` 改为薄包装，输出统一契约；退出码语义随之调整。
- 两个 Core 项目删除本地重复件，改引用 `ServerTools.Gui.Core`；两个 WPF 项目改引用 `ServerTools.Gui.Wpf`；`DiscoverParser` 改用共享解析器。
- 同步 README/操作手册，bump `VERSION`。

### aoto-dev-ops
- `vendor/` 与 `components/HdmDiscovery/` 改为由 `shared/` 物化；`pack.ps1` 的"缺失才复制"逻辑替换为"先 sync 再打包"。
- Core 项目删除本地重复件，改引用 `ServerTools.Gui.Core`；WPF 项目改引用 `ServerTools.Gui.Wpf`。
- 同步 README/操作手册，bump `VERSION`。

## 7. 我的决定（builder 可核对）/ 待用户确认

以下为我基于约束做出的判断，请评审时核对（如不同意可覆盖）：

1. **canonical 落位**：仓库根 `shared/`（中性，不归属任一工具）。
2. **物化机制**：`build/Sync-Shared.ps1` 拷贝 + 本地副本 `git rm`→gitignore + `Test-SharedSync.ps1` 校验；打包前自动 sync。
3. **契约基准**：采用 aoto 的 `HdmDiscovery.contract.md` 为基准并扩展候选字段为超集；退出码统一为 `0/1/2`（h3c 语义变更，同步改造）。
4. **h3c 兼容**：`H3C-Discover.ps1` 保留原参数名做薄包装，避免破坏现有调用者。
5. **GUI 共享边界**：Tier A 全量抽取纯逻辑；Tier B 抽取主题基座 + 通用对话框；业务页面各自保留。
6. **PS 文件名**：保留 `H3C-*.ps1` 命名不做重命名（降风险）。
7. **版本**：3 个版本位独立（§4.4）；共享层变更只 bump 受影响层。
8. **删除边界**（已与用户确认）：允许删除源码级重复件并改为生成物；"禁止删除用户文件"仅约束用户数据/输入/交付物。
9. **GUI 发布**：保持 single-file 自包含（zip 内无独立 dll）。
10. **校验落点**：`Test-SharedSync.ps1` 接入既有 `run-all.ps1`/`run-tests.ps1`。

## 8. 风险与回退

| 风险 | 说明 | 缓解 |
|---|---|---|
| 退出码语义变更影响 h3c 调用方 | 原 `2/1` 与统一后相反 | 薄包装兼容 + 全量检索 h3c 退出码判断点并同步改造 + 测试覆盖 |
| GUI 合并引入行为差异 | h3c Config 与 FRU 的 `ProcessRunner` 等虽近似但已漂移 | 以一份为基，逐文件 diff 归并差异点，测试/人工验证 |
| WPF 资源合并样式回归 | 三份 `DesignSystem.xaml` 有差异 | 先做基座合并 + 逐工具目视回归；必要时保留工具级 override |
| 物化副本再次漂移 | 有人手改本地副本 | 本地副本 gitignore + `Test-SharedSync.ps1` 护栏 |
| 单独部署缺共享库 | 工具被分开分发 | 打包时把物化副本一并打入 zip；GUI 单文件 exe 自包含 |
| aoto 结构差异大 | 同名文件实现不同 | 按"概念"归并，不做机械搬移；差异点显式处理 |

回退：每步以工具为粒度独立可回退（h3c 先、aoto 后）；共享库新增而不删除既有业务代码直至验证通过。

## 9. 验收标准

1. `shared/` 为库/品牌/发现契约/共享 GUI 的唯一事实来源；`Test-SharedSync.ps1` 通过（无漂移）。
2. 两工具的发现入口输出**同一契约**（字段/枚举/退出码一致），并有契约测试覆盖。
3. 各打包单元（5 个 pack 脚本）产出的 zip 解压后自包含可运行（含库、品牌、发现组件）；GUI 为 single-file 自包含 exe。
4. Tier A/Tier B 共享库被三个 Core / 三个 WPF 项目正确引用，重复件删除后各工具仍可构建运行。
5. README/操作手册同步更新；受影响版本位（§4.4）递增；每个 pack 脚本产出带/不带版本号两个 zip。
6. 各工具业务页面行为不回归。

## 10. 留给 builder 的（计划阶段细化）

- 逐文件 diff 归并清单（哪些合并、哪些保留、迁移顺序）。
- 发现契约从"现状 → 统一"的字段映射表与调用方改造点清单。
- GUI 共享库的具体 public API 边界与项目引用改造步骤。
- `Sync-Shared.ps1` / `Test-SharedSync.ps1` / `pack.ps1` 的具体实现细节。
- 测试用例清单（契约测试、漂移校验、GUI 冒烟）。

## 11. builder check 结论与处置

派新 subagent 做 builder check，返回 5 项；处置如下：

| # | 问题 | 处置 |
|---|---|---|
| 1 | "禁止删除用户文件"是否含源码重复件 | **用户确认：允许删除源码重复件**（§7-8） |
| 2 | 版本/打包单元粒度（实际 3 版本位、5 pack 脚本） | 采纳，写入 §4.4 / §5.5 / §9 |
| 3 | 物化地图缺口（第 4 份品牌副本、h3c 发现入口、bios-profiles） | 补全 §5.2；bios-profiles 判定为 h3c 专属不共享 |
| 4 | 校验应接入既有 runner | 采纳，§5.2-4 接入 `run-all.ps1`/`run-tests.ps1` |
| 5 | single-file 发布与"zip 含共享 dll"矛盾 | 采纳现状：保持 single-file，验收改为自包含 exe（§5.5 / §9） |

除第 1 项外均为可自行落定的项，无遗留待用户决策项。
