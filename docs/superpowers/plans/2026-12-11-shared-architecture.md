# 共享架构重构 实现计划（底层 PS + 发现契约 + GUI 复用 + 打包统一）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 h3c-bios-config 与 aoto-dev-ops 共有的底层 Redfish/IPMI 能力、发现契约、GUI 公共基础设施抽为仓库根 `shared/` 单一事实来源，并通过物化+校验防止再次漂移，同时保证两工具各自可独立打包运行。

**Architecture:** `shared/`（PS 库/品牌/发现入口 + 两个 GUI 类库）为 canonical；`build/Sync-Shared.ps1` 把 canonical 物化到各工具本地路径（本地副本转为 gitignore 生成物）；`build/Test-SharedSync.ps1` 哈希校验防漂移并接入既有 PS runner；各 pack 脚本改"先 sync 再打包"，zip 内自带物化副本；GUI 保持 single-file 自包含。

**Tech Stack:** PowerShell 5.1、curl.exe、.NET 8（`net8.0` 类库 / `net8.0-windows` WPF）、HandyControl 3.5.1、ClosedXML、System.Security.Cryptography.ProtectedData 8.0.0。

**Spec:** `docs/superpowers/specs/2026-12-11-shared-architecture-design.md`

## Global Constraints

- 唯一 git 仓库：`c:\Users\ganxin01\Documents\trae-work\ServerSystemTest`；`h3c-bios-config/`、`aoto-dev-ops/` 为其子目录。
- PowerShell 5.1；HTTP 一律 `curl.exe`；GUI 为 .NET 8（Core `net8.0`，WPF `net8.0-windows`）。
- 禁止删除用户数据/输入/交付物；**源码级重复件允许删除**（`git rm`）并改为生成物（用户已确认）。
- 改动脚本须同步 README/操作手册 + 递增版本 + 产出带/不带版本号两个 zip（两 zip 内容必须一致）。
- 版本位 3 个：`h3c-bios-config/VERSION`（当前 `1.12.0`，CLI）、`h3c-bios-config/gui/VERSION`（当前 `1.13.1`，h3c GUI）、`aoto-dev-ops/VERSION`（当前 `1.2.1`）。共享层变更只 bump 受影响层。
- PS 库文件名保持 `H3C-*.ps1` 不改名。
- GUI 发布保持 single-file 自包含（`PublishSingleFile=true`/`SelfContained=true`/`win-x64`），zip 内不得出现独立共享 dll/pdb。
- Conventional Commits（含原因/改动/影响）。每个 Task 结束即提交。
- 测试按影响面分级：局部改动跑定向用例；仅改公共层才跑全量；禁止无脑全量回归。

## Review Focus

- **h3c 退出码语义反转**：`H3C-Discover.ps1` 由 `2=未发现/1=参数错` 改为统一 `0=有候选/1=零候选/2=参数或库缺失`；任何残留旧判断点都会静默误报，需全量检索 h3c 退出码判断点并覆盖测试。
- **物化副本 + gitignore 的边界**：`scripts/` 是"混装目录"（生成物 + h3c 源脚本共存），gitignore 必须精确到文件，不能整个目录忽略，否则会吞掉 `H3C-Config.ps1` 等源脚本。
- **单独分发缺共享件**：任一 pack 若漏 sync，zip 解压后工具将因缺库/品牌/发现组件或 GUI 缺单文件依赖而无法运行。
- **GUI 合并的语义漂移**：h3c 两 Core 近似但已微漂移（命名空间差异）、aoto 为"同概念不同实现"（JSON 数组 vs CSV、`RedactLine` vs `Redact`、DPAPI 前缀/熵）；机械搬移会改变行为。
- **WPF 资源键 与 Dark 主题加载**：`DesignSystem.xaml` 三份资源键一致但各自 App 独立引用；`ThemeOverrides.Dark.xaml` 仅 h3c 两份且由 `App.xaml.cs` 按 pack URI 运行时加载，共享化须连同该加载逻辑并保留各壳的 AssemblyName pack URI。

---

## Phase 0 — 共享层搭建（canonical）

> 并行度：Task 1 与 Task 5 无共享状态，可并行；Task 2 依赖 Task 1；Task 6→Task 7→Task 8 串行；Task 3 依赖 Task 1+2；Task 4 依赖 Task 3。

### Task 1: `shared/powershell/` canonical（库 + 品牌）

**Files:**
- Create: `shared/powershell/H3C-Redfish-Lib.ps1`
- Create: `shared/powershell/H3C-Brand-Lib.ps1`
- Create: `shared/powershell/brands/*.brand.json`、`shared/powershell/brands/*.brand.ps1`
- 来源：`h3c-bios-config/scripts/` 下同名文件（与 `aoto-dev-ops/vendor/` 字节一致）

**Interfaces:**
- Produces: canonical 路径 `shared/powershell/H3C-Redfish-Lib.ps1`、`shared/powershell/H3C-Brand-Lib.ps1`、`shared/powershell/brands/`；供 Task 3 的 Sync 映射与 Task 2 的发现入口 dot-source。

- [ ] **Step 1: 建立目录并拷贝 canonical**

拷贝 `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1`、`H3C-Brand-Lib.ps1` 与 `branches` 目录 `h3c-bios-config/scripts/brands/` 到 `shared/powershell/`（brands 下含 9 个 `.brand.json` + 3 个 `.brand.ps1`）。

- [ ] **Step 2: 验证 canonical 与两处现存副本一致**

Run: `Get-FileHash` 对比 `shared/powershell/H3C-Redfish-Lib.ps1`、`h3c-bios-config/scripts/H3C-Redfish-Lib.ps1`、`aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1` 三者 SHA256。
Expected: 三者相同（`H3C-Brand-Lib.ps1` 同）。brands 逐文件比对一致。

- [ ] **Step 3: 冒烟：dot-source canonical 库不报错**

Run:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". 'shared/powershell/H3C-Redfish-Lib.ps1'; (Get-Command Find-HdmScan).Name"
```
Expected: 输出 `Find-HdmScan`，无报错（`brands/` 相对 lib 目录可被 Brand-Lib 定位）。

- [ ] **Step 4: Commit**

```bash
git add shared/powershell
git commit -m "feat(shared): 新增底层 Redfish/品牌 PS 库 canonical（原因：去重复制式共享；改动：shared/powershell 库+brands；影响：后续 Sync 物化来源）"
```

### Task 2: `shared/powershell/discovery/` 统一发现入口 + 契约

**Files:**
- Create: `shared/powershell/discovery/Invoke-HdmDiscovery.ps1`
- Create: `shared/powershell/discovery/HdmDiscovery.contract.md`
- 基准来源：`aoto-dev-ops/components/HdmDiscovery/Invoke-HdmDiscovery.ps1`、`HdmDiscovery.contract.md`

**Interfaces:**
- Consumes: Task 1 的 `shared/powershell/H3C-Redfish-Lib.ps1`（入口以 `-LibDir` 定位库）。
- Produces: 统一契约；参数 `-Ranges -Ports -TimeoutSec -User -PassEnv -Brands -SessionCachePath -Json -ProbeScript -LibDir [-OutDir]`；JSON `{command, ranges[], candidates[], scanned[], summary{hosts,targets,open,candidates,elapsedSec}}`；退出码 `0/1/2`；供 Task 10/15 物化到两工具。

参数与 JSON 契约**逐字段照抄** `aoto-dev-ops/components/HdmDiscovery/HdmDiscovery.contract.md`，并做以下三处扩展（其余不动）：

1. **候选为超集**：`candidates[]` 在原 `ip,port,brand,base,source,authRequired` 基础上追加 `scheme,user,product,serial,vendor`（值分别取 `scheme`、`User`、`Product`、`Serial`、`Vendor`；缺失时为空串）。
2. **新增可选 `-OutDir`**：非空时把与 stdout 同构的 JSON 以 UTF-8 **无 BOM**写入 `<OutDir>\result.json`（供 h3c GUI 解析）。
3. **口令**：与基准一致——只读 `-PassEnv` 环境变量，命令行不接受明文。

- [ ] **Step 1: 写扩展后的契约文档**

在 `shared/powershell/discovery/HdmDiscovery.contract.md` 基于基准文档补：候选超集字段表、`-OutDir` 行为、`result.json` 无 BOM、退出码 `0/1/2`（明确 `1=零候选`、`2=参数或库缺失`）。

- [ ] **Step 2: 写统一入口实现**

在 `shared/powershell/discovery/Invoke-HdmDiscovery.ps1` 内，以基准实现为基，追加候选超集字段与 `-OutDir` 落盘逻辑；`$LibDir` 为空时仍取 `Join-Path $PSScriptRoot '..\..\vendor'`（物化后各工具 vendor 相对位置不变）。

- [ ] **Step 3: 定向契约冒烟（用 -ProbeScript 注入，不联网）**

Run（以 `-ProbeScript` 注入两条候选）:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". 'shared/powershell/H3C-Redfish-Lib.ps1'; & 'shared/powershell/discovery/Invoke-HdmDiscovery.ps1' -LibDir 'shared/powershell' -Ranges @('10.9.9.9','10.9.9.10','10.9.9.11') -Ports @(443) -PassEnv '' -Json -ProbeScript { param($t) if ($t -like '10.9.9.9*') { [pscustomobject]@{Vendor='H3C'} } }"
```
Expected: 退出码 0；JSON 含 `command='discover'`、`candidates.Count=2`、每候选含全部超集字段、`scanned.Count=3`、`10.9.9.11` 的 `state='closed'`。

- [ ] **Step 4: `-OutDir` 落盘冒烟**

Run: 同上追加 `-OutDir $env:TEMP\hdmtest`；断言 `$env:TEMP\hdmtest\result.json` 存在、无 BOM、可 `ConvertFrom-Json` 且与 stdout 同构。

- [ ] **Step 5: Commit**

```bash
git add shared/powershell/discovery
git commit -m "feat(shared): 统一 HdmDiscovery 发现契约（原因：消除两套发现契约；改动：discovery 入口+契约，候选取超集、增 -OutDir；影响：Task10/15 物化、h3c 退出码反转）"
```

### Task 3: `build/Sync-Shared.ps1` 物化脚本

**Files:**
- Create: `build/Sync-Shared.ps1`
- Modify: 仓库根 `.gitignore`（若无则创建）

**Interfaces:**
- Consumes: Task 1 `shared/powershell/**`；Task 2 `shared/powershell/discovery/**`。
- Produces: 幂等映射——canonical → 各工具本地路径（下表）；供 Task 4 校验、Task 9/15 转生成物、各 pack 前置调用。

物化映射（源 → 目标，目标目录不存在则创建；覆盖式拷贝）：

| canonical 源 | 目标 1 | 目标 2 | 目标 3 |
|---|---|---|---|
| `shared/powershell/H3C-Redfish-Lib.ps1` | `h3c-bios-config/scripts/H3C-Redfish-Lib.ps1` | `aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1` | — |
| `shared/powershell/H3C-Brand-Lib.ps1` | `h3c-bios-config/scripts/H3C-Brand-Lib.ps1` | `aoto-dev-ops/vendor/H3C-Brand-Lib.ps1` | — |
| `shared/powershell/brands/*` | `h3c-bios-config/scripts/brands/` | `aoto-dev-ops/vendor/brands/` | `aoto-dev-ops/gui/brands/`（仅 `h3c.brand.json`） |
| `shared/powershell/discovery/Invoke-HdmDiscovery.ps1` | `h3c-bios-config/scripts/discovery/Invoke-HdmDiscovery.ps1` | `aoto-dev-ops/components/HdmDiscovery/Invoke-HdmDiscovery.ps1` | — |
| `shared/powershell/discovery/HdmDiscovery.contract.md` | `h3c-bios-config/scripts/discovery/HdmDiscovery.contract.md` | `aoto-dev-ops/components/HdmDiscovery/HdmDiscovery.contract.md` | — |

**不物化**：`h3c-bios-config/scripts/bios-profiles/**`、`bios-targets.json`（h3c 专属源文件，保持原状）。

- [ ] **Step 1: 实现 `Sync-Shared.ps1`**

接受 `-WhatIf` 预览；用映射表逐项拷贝（`Copy-Item -Force`）；末尾打印每个目标的数量统计；失败即 `exit 1`。

- [ ] **Step 2: 更新 `.gitignore`（精确到生成物文件，不可整目录忽略）**

加入（示例）：
```gitignore
# shared 物化生成物（请勿手改，改 shared/ 后运行 build/Sync-Shared.ps1）
h3c-bios-config/scripts/H3C-Redfish-Lib.ps1
h3c-bios-config/scripts/H3C-Brand-Lib.ps1
h3c-bios-config/scripts/brands/
h3c-bios-config/scripts/discovery/
aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1
aoto-dev-ops/vendor/H3C-Brand-Lib.ps1
aoto-dev-ops/vendor/brands/
aoto-dev-ops/components/HdmDiscovery/Invoke-HdmDiscovery.ps1
aoto-dev-ops/components/HdmDiscovery/HdmDiscovery.contract.md
aoto-dev-ops/gui/brands/h3c.brand.json
```

- [ ] **Step 3: 运行并验证**

Run: `powershell -File build/Sync-Shared.ps1`
Expected: 无错误；对每个目标 `Get-FileHash` 与 canonical 相同。

- [ ] **Step 4: Commit**

```bash
git add build/Sync-Shared.ps1 .gitignore
git commit -m "build: 新增 Sync-Shared 物化脚本与 gitignore（原因：canonical 落位需物化；改动：Sync 映射+忽略生成物；影响：pack 前置与漂移护栏）"
```

### Task 4: `build/Test-SharedSync.ps1` 漂移校验 + 接入两个 runner

**Files:**
- Create: `build/Test-SharedSync.ps1`
- Modify: `h3c-bios-config/tests/run-all.ps1`（在测试清单/前置位置调用校验；清单为固定数组，L23–L57）
- Modify: `aoto-dev-ops/tests/run-tests.ps1`（在扫描执行前调用校验；L7）

**Interfaces:**
- Consumes: Task 3 映射表与 `Sync-Shared.ps1`。
- Produces: `Test-SharedSync.ps1` 退出 0=无漂移 / 1=有漂移；供两 runner 调用。

- [ ] **Step 1: 实现校验脚本**

复用 Task 3 映射表：对每个目标文件重算 SHA256 与 canonical 比对；缺失或不一致即列出并 `exit 1`；全一致 `exit 0`。

- [ ] **Step 2: 验证"检测漂移"能力**

Run: `powershell -File build/Sync-Shared.ps1` 后手改 `aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1` 追加一行 → `powershell -File build/Test-SharedSync.ps1`
Expected: `exit 1` 并指出该文件。再 `Sync-Shared.ps1` 后重跑 → `exit 0`。

- [ ] **Step 3: 接入 `aoto-dev-ops/tests/run-tests.ps1`**

在测试执行前调用 `build/Test-SharedSync.ps1`，失败即以失败计入并 `exit 1`。

- [ ] **Step 4: 接入 `h3c-bios-config/tests/run-all.ps1`**

新增一个前置步骤（或在固定清单内新增一个 `test-shared-sync` 步骤）调用校验，失败即计入失败汇总。

- [ ] **Step 5: 验证两 runner 会因漂移失败**

Run: 分别制造一次漂移，运行 `powershell -File h3c-bios-config/tests/run-all.ps1 -Fast` 与 `powershell -File aoto-dev-ops/tests/run-tests.ps1`。
Expected: 两 runner 均报失败；恢复后均通过。

- [ ] **Step 6: Commit**

```bash
git add build/Test-SharedSync.ps1 h3c-bios-config/tests/run-all.ps1 aoto-dev-ops/tests/run-tests.ps1
git commit -m "build: 新增 Test-SharedSync 漂移校验并接入两 runner（原因：防再次漂移；改动：校验脚本+runner 前置；影响：日常/CI 护栏）"
```

### Task 5: `shared/gui/ServerTools.Gui.Core`（Tier A · 第一批：进程/日志/脚本定位）

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/ServerTools.Gui.Core.csproj`（`net8.0`，`RootNamespace=ServerTools.Gui.Core`）
- Create: `shared/gui/ServerTools.Gui.Core/ProcessRunner.cs`（含 `ProcessResult`、`ProcessRunnerOptions`）
- Create: `shared/gui/ServerTools.Gui.Core/LogRedactor.cs`
- Create: `shared/gui/ServerTools.Gui.Core/ScriptLocator.cs`
- Create: `shared/gui/ServerTools.Gui.Core.Tests/`（xunit，可后续补；本 Task 至少覆盖 LogRedactor 与 ScriptLocator）

**Interfaces:**
- Produces（供 Task 6–8 与 Phase 1/2 引用）：
  - `public sealed class ProcessResult { int ExitCode; string StdOut; string StdErr; bool TimedOut; bool Canceled; TimeSpan Duration; }`
  - `public sealed class ProcessRunnerOptions { string? WorkingDirectory; IDictionary<string,string?>? Environment; TimeSpan? Timeout; Action<string>? OnStdOut; Action<string>? OnStdErr; }`
  - `public static class ProcessRunner { Task<ProcessResult> RunAsync(string fileName, IReadOnlyList<string> arguments, ProcessRunnerOptions? options = null, CancellationToken ct = default); Process StartPs1(string scriptPath, string arguments, Action<string>? onOutput = null, Action<int>? onExit = null); }`（融合 h3c 回调式 `StartPs1` + aoto 异步 `RunAsync`）
  - `public static class LogRedactor { string RedactLine(string line); string Redact(string text); }`（两方法名都保留，`Redact` 逐行复用 `RedactLine`）
  - `public static class ScriptLocator`：定位策略抽象——构造入参 `bool searchUpwards`（h3c=false 直接 `AppContext.BaseDirectory` 拼接；aoto=true 向上遍历父目录）。

- [ ] **Step 1: 建工程与 csproj**

`net8.0`、`Nullable=enable`、`ImplicitUsings=enable`、加 `System.Security.Cryptography.ProtectedData 8.0.0`（供 Task 7）。

- [ ] **Step 2: 写失败测试（LogRedactor 脱敏 + ScriptLocator 两策略）**

覆盖：`-Pass xxx` / `-IpmiPass xxx` 被替换为 `***` 且不残留明文；`searchUpwards=false` 命中 `AppContext.BaseDirectory` 下同名文件；`searchUpwards=true` 在父目录命中。

- [ ] **Step 3: 运行测试确认失败**（`dotnet test`）。

- [ ] **Step 4: 实现三文件**（融合 h3c 与 aoto 版本，公开签名如上）。

- [ ] **Step 5: 运行测试确认通过。**

- [ ] **Step 6: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core shared/gui/ServerTools.Gui.Core.Tests
git commit -m "feat(gui-shared): 抽取 Tier A 进程/日志/脚本定位（原因：三 Core 重复；改动：ServerTools.Gui.Core 首批；影响：h3c/aoto Core 将改引用）"
```

### Task 6: Tier A · 第二批：解析与网络（DiscoverParser / ScanRange / LocalSubnet）

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/JsonResultParser.cs`
- Create: `shared/gui/ServerTools.Gui.Core/DiscoverModels.cs`（统一模型：`DiscoverResult`/`DiscoverCandidate`/`DiscoverScan`/`DiscoverSummary`）
- Create: `shared/gui/ServerTools.Gui.Core/DiscoverParser.cs`
- Create: `shared/gui/ServerTools.Gui.Core/ScanRangeParser.cs`
- Create: `shared/gui/ServerTools.Gui.Core/LocalSubnetProvider.cs`
- Test: `shared/gui/ServerTools.Gui.Core.Tests/DiscoverParserTests.cs`、`ScanRangeParserTests.cs`

**Interfaces:**
- Consumes: Task 5 环境。
- Produces：
  - `public static class DiscoverParser { DiscoverResult? Parse(string jsonOrPath, bool fromFile = false); }`（`fromFile=true` 读文件路径，`false` 读 stdout 字符串）
  - 模型字段（统一契约超集）：`DiscoverCandidate { Ip,Port,Brand,Base,Source,AuthRequired, Scheme, User, Product, Serial, Vendor }`；`DiscoverScan { Target,Ip,Port,State,Brand,Reason }`；`DiscoverSummary { Hosts,Targets,Open,Candidates,ElapsedSec }`；`DiscoverResult { Command, Ranges, Candidates, Scanned, Summary }`。
  - `public static class ScanRangeParser { IReadOnlyList<string> Parse(string? text); IReadOnlyList<string> SplitRaw(string? text); bool LooksLikeRange(string? text); string Normalize(string token); }`（照抄 h3c 版本）
  - `public static class LocalSubnetProvider { ... }`（照抄 aoto 版本签名）

- [ ] **Step 1: 写失败测试**（统一契约 JSON 解析出全部超集字段；`scanned[].state` 四枚举；ScanRange 三/四段 Normalize）。
- [ ] **Step 2: 运行测试确认失败。**
- [ ] **Step 3: 实现五文件**（`DiscoverParser` 融合 h3c 的字段名与 aoto 的 `Brand/State/Reason` 到统一模型）。
- [ ] **Step 4: 运行测试确认通过。**
- [ ] **Step 5: Commit**（`feat(gui-shared): 抽取解析与网络复用件...`）。

### Task 7: Tier A · 第三批：存储与凭据

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/HostsStore.cs`（h3c：JSON 数组）
- Create: `shared/gui/ServerTools.Gui.Core/HostsCsvService.cs`（aoto：CSV）
- Create: `shared/gui/ServerTools.Gui.Core/CredentialStore.cs`（`StoredCredential`/`ICredentialStore`/`MemoryCredentialStore`，照抄 h3c）
- Create: `shared/gui/ServerTools.Gui.Core/SecretProtector.cs`（h3c DPAPI，熵 `H3CConfigGui.v1`）
- Create: `shared/gui/ServerTools.Gui.Core/DpapiProtector.cs`（aoto `dpapi:` 前缀版）
- Create: `shared/gui/ServerTools.Gui.Core/LocalIpConfig.cs`、`LocalIpElevation.cs`、`LocalIpStore.cs`（照抄 h3c 三件套）
- Test: 对应快照/单测

**Interfaces:**
- Produces: 上述类，签名照抄各自来源（Task 8 与 Phase 1/2 的 Core 直接引用）。**注意 `SecretProtector` 与 `DpapiProtector` 语义不同，二者并存，不做合并**。

- [ ] **Step 1–5**：TDD 同上（先写失败测试→实现→通过→提交）。`LocalIp*` 至少覆盖 `MaskToPrefix`/`PrefixToMask`/`MatchesRequest`/`Validate` 与预设列表。
- [ ] **Step 6: Commit**（`feat(gui-shared): 抽取存储与凭据复用件...`）。

### Task 8: `shared/gui/ServerTools.Gui.Wpf`（Tier B）

**Files:**
- Create: `shared/gui/ServerTools.Gui.Wpf/ServerTools.Gui.Wpf.csproj`（`net8.0-windows`，`UseWPF=true`，`ProjectReference` → Core）
- Create: `shared/gui/ServerTools.Gui.Wpf/Themes/DesignSystem.xaml`、`Themes/ThemeOverrides.Dark.xaml`
- Create: `shared/gui/ServerTools.Gui.Wpf/LogViewerDialog.xaml(.cs)`、`ScanRangeDialog.xaml(.cs)`、`LocalIpDialog.xaml(.cs)`
- Create: `shared/gui/ServerTools.Gui.Wpf/ThemeLoader.cs`（按 pack URI 加载 Dark 覆盖的公开方法）

**Interfaces:**
- Consumes: Task 7（对话框依赖 `LocalIpConfig/LocalIpStore`）。
- Produces：`Themes/DesignSystem.xaml` 资源键照抄现行（`Spacing.*`/`FontSize.*`/`CornerRadius.*`/`ButtonTextBrush` + 3 个隐式样式）；`LogViewerDialog`、`ScanRangeDialog`、`LocalIpDialog` 三窗口；`ThemeLoader.ApplyDarkOverride(string packUri)`。

- [ ] **Step 1: 建工程 + 合并三份 DesignSystem**（以 h3c 版本为基，保留 aoto 根节点 `xmlns:sys` 写法差异；不引入业务键）。
- [ ] **Step 2: 迁入三对话框**（`PreviewDialog`/`ConfirmDialog` 属工具专属，**保留在各壳**，不抽）。
- [ ] **Step 3: 构建验证**：`dotnet build shared/gui/ServerTools.Gui.Wpf` 通过（无 XAML 编译错误）。
- [ ] **Step 4: 目视回归由 Task 13/17 消费者完成**（本 Task 只保证可编译、资源键齐全）。
- [ ] **Step 5: Commit**（`feat(gui-shared-wpf): 抽取设计系统与通用对话框...`）。

---

## Phase 1 — h3c-bios-config 迁移（依赖 Phase 0 完成）

> 并行度：Task 12 与 Task 13 分别改 Core / WPF，可并行；其余串行。

### Task 9: h3c 本地副本转生成物

**Files:**
- Delete（`git rm`）：`h3c-bios-config/scripts/H3C-Redfish-Lib.ps1`、`H3C-Brand-Lib.ps1`、`h3c-bios-config/scripts/brands/**`、`h3c-bios-config/scripts/discovery/**`（后者在本 Task 由 Sync 生成）
- Modify: 仓库根 `.gitignore`（Task 3 已加，复核精确性）

**Interfaces:**
- Consumes: Task 3 `Sync-Shared.ps1`。
- Produces: `scripts/` 变为"生成物 + h3c 源脚本混装"。

- [ ] **Step 1: 校验 Task 3 的 .gitignore 精确命中生成物、且不吞源脚本**（`git check-ignore -v scripts/H3C-Config.ps1` 应"未被忽略"）。
- [ ] **Step 2: `git rm --cached` 生成物文件**（保留工作区副本，避免破坏本地运行）；确认 `H3C-Config.ps1` 等源脚本不在其中。
- [ ] **Step 3: 运行 `Sync-Shared.ps1` 重建，`git status` 应干净**（生成物被忽略、内容与 canonical 一致）。
- [ ] **Step 4: 冒烟**：`powershell -File h3c-bios-config/tests/run-all.ps1 -Fast`
Expected: 通过。
- [ ] **Step 5: Commit**（`refactor(h3c): 本地 PS 副本转为 shared 生成物...`）。

### Task 10: `H3C-Discover.ps1` 改薄包装 + 契约/退出码统一

**Files:**
- Modify: `h3c-bios-config/scripts/H3C-Discover.ps1`（重写为薄包装，原 7,503B 逻辑下沉）

**Interfaces:**
- Consumes: Task 2 统一入口（物化在 `scripts/discovery/Invoke-HdmDiscovery.ps1`，经 Task 9 Sync）、Task 3 映射。
- Produces: 保留原参数 `-User -Pass -Json -OutDir -TimeoutSec -ScanRanges -Yes` 做兼容映射；内部调用统一入口；stdout 输出统一契约 JSON；退出码 `0=有候选 / 1=零候选 / 2=参数或库缺失`。

映射规则：`-ScanRanges`→`-Ranges`；`-Pass`→ 设 `$env:AOTO_GUI_SECRET`（调用后还原）后调统一入口（不再向共享层传明文）；`-OutDir`→ 透传（由统一入口写 `result.json`）；`-User`/`-TimeoutSec` 透传；`-Yes` 保留无副作用。

- [ ] **Step 1: 重写为薄包装。**
- [ ] **Step 2: 定向冒烟**（用 mock，不联网）：
Run: `powershell -File h3c-bios-config/scripts/H3C-Discover.ps1 -ScanRanges 192.0.2.0/32 -Json -OutDir $env:TEMP\h3cd`
Expected: stdout 为统一契约 JSON；`result.json` 存在无 BOM；退出码 1（零候选）。
- [ ] **Step 3: 非法 CIDR 冒烟**：退出码 2。
- [ ] **Step 4: Commit**（`refactor(h3c): H3C-Discover 改薄包装并统一契约/退出码...`）。

### Task 11: h3c 调用方与测试同步（退出码反转）

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CConfigGui.Core/DiscoverParser.cs`（改为引用共享模型 / 或删后由 Task 12 处理）
- Modify: `h3c-bios-config/gui/src/H3CFruGui.Core/DiscoverParser.cs`
- Modify: 调用点 `H3CConfigGui/ConfigWindow.xaml.cs`、`H3CFruGui/ScanRangeDialog.xaml.cs`（退出码/字段解析）
- Modify: `h3c-bios-config/tests/test-discover-script.ps1`、`test-discover-vendors.ps1`、`test-auto-discover-e2e.ps1`
- 全量检索：`grep -n "exit"` 与 `LASTEXITCODE` 于 `h3c-bios-config/`（排除 `input/`、`tools/` 归档）

**Interfaces:**
- Consumes: Task 10 的新退出码与统一契约；Task 6 `DiscoverParser`。
- Produces: 所有 h3c 退出码判断点与新语义一致。

- [ ] **Step 1: 全量检索 h3c 侧退出码判断点**，列出清单（预期：`test-discover-script.ps1` L22–L130、`test-auto-discover-e2e.ps1`、GUI 解析点）。
- [ ] **Step 2: 逐处改写为新语义**（`0=有候选/1=零候选/2=参数或库缺失`），GUI 端读 `result.json` 字段改为统一契约（候选字段 `Brand` 等）。
- [ ] **Step 3: 定向测试**：`powershell -File h3c-bios-config/tests/run-all.ps1 -Filter discover`
Expected: `test-discover-script.ps1`、`test-discover-vendors.ps1`、`test-auto-discover-e2e.ps1` 通过。
- [ ] **Step 4: Commit**（`refactor(h3c): 同步发现退出码与契约改动...`）。

### Task 12: h3c 两个 Core 改引用共享 Core + 删重复件

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CConfigGui.Core/H3CConfigGui.Core.csproj`、`H3CFruGui.Core/H3CFruGui.Core.csproj`（各加 `ProjectReference` → `shared/gui/ServerTools.Gui.Core`）
- Delete: 两 Core 内 `ProcessRunner.cs`、`LogRedactor.cs`、`DiscoverParser.cs`、`ScanRangeParser.cs`、`CredentialStore.cs`、`HostsStore.cs`、`LocalIpConfig.cs`、`LocalIpElevation.cs`、`LocalIpStore.cs`、`SecretProtector.cs`（`H3CFruGui.Core` 无 `SecretProtector`）
- Modify: 其余源文件补 `using ServerTools.Gui.Core;`
- Delete/迁移：`H3CConfigGui.Core/ScriptPaths.cs` → 改用共享 `ScriptLocator`（h3c 策略 `searchUpwards=false`）
- Modify: `h3c-bios-config/gui/src/H3CFruGui/ScriptPaths.cs`（WPF 内，改用共享 `ScriptLocator`）
- Modify: 两测试工程（`tests/*.Tests`）删对应重复测试文件、引用共享测试或保留最小本地测试

**Interfaces:**
- Consumes: Task 5–7 公开签名。
- Produces: 两 Core 仅剩工具专属 `ArgsBuilder`/`ConfigArgsBuilder`/`FruArgsBuilder`/`ExcelConfigService` 等。

- [ ] **Step 1: 加 ProjectReference 并删除重复件（`git rm`）。**
- [ ] **Step 2: 修 `using` / 类型名冲突**（统一命名空间后编译）。
- [ ] **Step 3: 构建**：`dotnet build h3c-bios-config/gui/H3CConfigGui.sln` 与 `H3CFruGui.sln` 通过。
- [ ] **Step 4: 跑 GUI 单测**：两 Tests 工程 `dotnet test` 通过（重复测试删除后仍覆盖等价行为——必要时把共享库测试跑在同一 solution）。
- [ ] **Step 5: Commit**（`refactor(h3c): 两 Core 改引用共享 Tier A 库并删重复件...`）。

### Task 13: h3c 两个 WPF 改引用共享 Wpf + 删重复对话框/主题

**Files:**
- Modify: `H3CConfigGui.csproj`、`H3CFruGui.csproj`（加 `ProjectReference` → `shared/gui/ServerTools.Gui.Wpf`）
- Delete: 两壳 `Themes/DesignSystem.xaml`、`Themes/ThemeOverrides.Dark.xaml`、`LogViewerDialog.*`、`ScanRangeDialog.*`、`LocalIpDialog.*`
- Modify: `App.xaml` MergedDictionaries 改引共享资源；`App.xaml.cs` 的 Dark 加载改用 `ThemeLoader.ApplyDarkOverride`（保留各壳 AssemblyName pack URI）
- 保留工具专属：H3CConfigGui 的 `PreviewDialog.*`、H3CFruGui 的 `ConfirmDialog.*`

**Interfaces:**
- Consumes: Task 8 资源键与对话框。
- Produces: 两壳业务窗口照常运行。

- [ ] **Step 1: 加引用、删重复件、改 MergedDictionaries 与 Dark 加载。**
- [ ] **Step 2: 构建两壳**：`dotnet build`（含 XAML）通过。
- [ ] **Step 3: 冒烟/目视**（见 Review Focus）：启动两 GUI（可用 mock）确认主题资源键解析、对话框打开正常；无 XAML 找不到资源异常。
- [ ] **Step 4: Commit**（`refactor(h3c): 两 WPF 改引用共享主题与对话框...`）。

### Task 14: h3c pack 脚本先 sync + 文档 + bump VERSION

**Files:**
- Modify: `h3c-bios-config/pack.ps1`、`gui/pack-gui.ps1`、`gui/pack-config-gui.ps1`（打包前调用 `build/Sync-Shared.ps1`；白名单/相对路径复核——现依赖 `scripts/`、`brands/`、`bios-profiles/`、`bios-targets.json` 位置不变，应无需改路径）
- Modify: `h3c-bios-config/VERSION`、`gui/VERSION`（按语义化递增）
- Modify: `h3c-bios-config/docs/使用手册-命令版.md`、`使用手册-详细讲解版.md`（发现退出码/契约等描述同步）

**Interfaces:**
- Consumes: Task 3/4；Task 9–13。
- Produces: 双 zip 自包含。

- [ ] **Step 1: 三 pack 脚本开头调用 `Sync-Shared.ps1`（失败即中止），并断言 `Test-SharedSync.ps1` 通过。**
- [ ] **Step 2: bump `VERSION`（CLI 与 GUI 各按需 +补丁/+次版本）**。
- [ ] **Step 3: 同步手册中退出码/JSON 契约描述。**
- [ ] **Step 4: 跑 pack 至少一端验证自包含**：
Run: `powershell -File h3c-bios-config/pack.ps1`
Expected: 产出 `dist/h3c-bios-config.zip` 与 `dist/h3c-bios-config-vX.Y.Z.zip`，内容一致，含库/品牌/bios-profiles/bios-targets.json。
- [ ] **Step 5: Commit**（`chore(h3c): pack 前置 sync、文档同步与版本递增...`）。

---

## Phase 2 — aoto-dev-ops 迁移（依赖 Phase 0；与 Phase 1 无共享状态，可并行）

### Task 15: aoto vendor/components 转生成物 + `pack.ps1` 改造

**Files:**
- Delete（`git rm`）：`aoto-dev-ops/vendor/H3C-Redfish-Lib.ps1`、`H3C-Brand-Lib.ps1`、`vendor/brands/**`、`aoto-dev-ops/components/HdmDiscovery/Invoke-HdmDiscovery.ps1`、`HdmDiscovery.contract.md`、`aoto-dev-ops/gui/brands/h3c.brand.json`
- Modify: `aoto-dev-ops/pack.ps1`（**删除** L26–L39"缺失才复制"逻辑，替换为打包前调用 `build/Sync-Shared.ps1` + `Test-SharedSync.ps1`）

**Interfaces:**
- Consumes: Task 3/4。
- Produces: aoto 生成物 + 先 sync 打包。

- [ ] **Step 1: `.gitignore` 复核（Task 3 已加），`git rm --cached` 上述生成物。**
- [ ] **Step 2: 改 `pack.ps1`**：移除缺失复制逻辑；开头 `Sync-Shared.ps1`；保留必需条目校验（`vendor/H3C-*`、`vendor/brands/h3c.brand.json`、`components/HdmDiscovery/Invoke-HdmDiscovery.ps1`）。
- [ ] **Step 3: 运行 `Sync-Shared.ps1` 后 `git status` 干净。**
- [ ] **Step 4: Commit**（`refactor(aoto): vendor/发现组件转 shared 生成物并 pack 前置 sync...`）。

### Task 16: aoto Core 改引用共享 Core + 删重复件 + 契约对齐

**Files:**
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/AotoDevOpsGui.Core.csproj`（加 `ProjectReference` → 共享 Core）
- Delete: `Runtime/ProcessRunner.cs`、`Runtime/ProcessResult.cs`、`Runtime/ProcessRunnerOptions.cs`、`Logging/LogRedactor.cs`、`Parsing/JsonResultParser.cs`、`Parsing/DiscoverParser.cs`、`Net/LocalSubnetProvider.cs`、`Runtime/ScriptLocator.cs`（改引共享）、`Security/DpapiProtector.cs`（引共享）
- 保留（形态不同，作为适配层）：`Security/CredentialsFileService.cs`、`Config/HostsCsvService.cs`、`Brands/*`、`Cli/*`、`Models/*`（`DiscoverResult`/`DiscoverRow` 等——按需改用共享模型）
- Modify: 其余 `using`；`Models/DiscoverResult.cs` 若与共享模型冲突则映射

**Interfaces:**
- Consumes: Task 5–7。
- Produces: aoto Core 编译通过、xunit 通过。

- [ ] **Step 1: 加引用、删重复件（`git rm`）。**
- [ ] **Step 2: 改 `using` 与适配**（`Redact` 方法名由共享 `LogRedactor.Redact` 提供；`DiscoverParser.Parse(stdout)` 由共享解析器提供）。
- [ ] **Step 3: 构建**：`dotnet build aoto-dev-ops/gui/AotoDevOpsGui.sln` 通过。
- [ ] **Step 4: 单测**：`powershell -File aoto-dev-ops/gui/run-gui-tests.ps1` 通过。
- [ ] **Step 5: Commit**（`refactor(aoto): Core 改引用共享 Tier A 库并删重复件...`）。

### Task 17: aoto WPF 改引用共享 Wpf

**Files:**
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/AotoDevOpsGui.csproj`（加 `ProjectReference` → 共享 Wpf）
- Delete: `Themes/DesignSystem.xaml`（改由共享提供）
- Modify: `App.xaml` MergedDictionaries 引共享 DesignSystem（aoto 无 Dark，不引 Dark）
- 保留 aoto 业务 `Views/*`、`Dialogs/CredentialsDialog.*`

**Interfaces:**
- Consumes: Task 8。
- Produces: aoto GUI 构建/运行正常。

- [ ] **Step 1: 加引用、删 DesignSystem、改 MergedDictionaries。**
- [ ] **Step 2: 构建 `dotnet build`**（含 XAML）通过。
- [ ] **Step 3: 冒烟**：启动 GUI 确认资源键解析正常。
- [ ] **Step 4: Commit**（`refactor(aoto): WPF 改引用共享设计系统...`）。

### Task 18: aoto 契约/文档/版本

**Files:**
- Modify: `aoto-dev-ops/VERSION`（按语义化递增）
- Modify: `aoto-dev-ops/README.md`、`docs/operation-manual.md`、`components/HdmDiscovery/README.md`（若有契约/退出码描述同步；注意 `components/HdmDiscovery/*` 已是生成物，README 若保留则改由 shared 或标注）
- Modify: `aoto-dev-ops/tests/test-hdm-discovery.ps1`、`test-discover-cli.ps1`（若统一入口超集字段/`-OutDir` 引入断言变更）

**Interfaces:**
- Consumes: Task 2 统一入口（经生成物）。
- Produces: 契约测试覆盖统一入口。

- [ ] **Step 1: 契约测试复核/补充**（候选超集字段、`scanned` 四枚举、退出码 0/1/2）。
- [ ] **Step 2: 跑 `powershell -File aoto-dev-ops/tests/run-tests.ps1`** 通过。
- [ ] **Step 3: bump VERSION + 同步文档。**
- [ ] **Step 4: Commit**（`chore(aoto): 契约/文档同步与版本递增...`）。

---

## Phase 3 — 打包产物与整支复查（依赖 Phase 1+2）

### Task 19: 5 个 pack × 双 zip 产出与一致性校验

**Files:**
- 运行：`h3c-bios-config/pack.ps1`、`h3c-bios-config/gui/pack-gui.ps1`、`h3c-bios-config/gui/pack-config-gui.ps1`、`aoto-dev-ops/pack.ps1`、`aoto-dev-ops/gui/pack-gui.ps1`

**Interfaces:**
- Consumes: Task 14/18。
- Produces: 10 个 zip（各脚本带/不带版本号各一）。

- [ ] **Step 1: 逐个运行 5 个 pack 脚本。**
- [ ] **Step 2: 校验每对 zip 内容一致**（`Compare-Object` 条目列表）且自包含（解压后库/品牌/发现组件/（h3c）bios-profiles+bios-targets.json 就位；GUI 为 single-file，无独立 dll/pdb）。
- [ ] **Step 3: 记录产物清单。**
- [ ] **Step 4: Commit（若脚本本身无改动则仅记录；否则提交脚本/版本修正）**。

### Task 20: 整支复查与验收

**Files:**
- 只读全量改动（`git diff` 自基线到 HEAD）。

**Interfaces:**
- Produces: 复查结论；对照 Spec §9 验收标准逐条勾选。

- [ ] **Step 1: 派新 reviewer subagent 整支复查**（对照 Spec §9 六条验收 + Review Focus 五项）。
- [ ] **Step 2: 修复复查发现的问题（每个问题由新 subagent 修 + 新 reviewer 复核）。**
- [ ] **Step 3: 最终验收**：`Test-SharedSync.ps1` 通过；两 runner 通过；5×2 zip 自包含；README/手册与 3 版本位一致。

---

## Self-Review（计划自审）

- **Spec 覆盖**：§5.1 布局→T1/T3/T5/T8；§5.2 单一来源+物化+校验→T1–T4/T9/T15；§5.3 统一契约→T2/T10/T11/T18；§5.4 GUI 复用→T5–T8/T12/T13/T16/T17；§5.5 打包与版本→T14/T18/T19；§9 验收→T20。无缺口。
- **步骤粒度**：每步单一可核对动作（写测试→跑失败→实现→跑通过→提交）。
- **类型一致**：`ServerTools.Gui.Core`/`ServerTools.Gui.Wpf` 的公开签名在 T5–T8 定义、T12/T16/T13/T17 消费，命名一致（`ProcessRunner.RunAsync`/`ProcessResult`、`DiscoverParser.Parse`、`ScriptLocator`、`LogRedactor.RedactLine`/`Redact`）。
- **Review Focus**：五项均在 T10（退出码）、T9（混装 gitignore）、T14/T19（自包含）、T12/T16（语义漂移）、T13/T17（WPF 资源/Dark 加载）有对应测试或冒烟步骤。
- **比例**：计划以"接口 + 步骤"为主，未转录实现代码。
