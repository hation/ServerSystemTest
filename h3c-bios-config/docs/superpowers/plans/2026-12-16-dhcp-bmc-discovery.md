# DHCP 配址发现 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为三套 WPF GUI（FRU、BIOS Config、批量装机）增加「本机临时起 DHCP 服务器给 BMC 配址并发现」的能力，并延伸为「发现后批量下发 BIOS/FRU」与「本机 DHCP 按 MAC 保留固定地址」。

**Architecture:** 唯一实现在共享脚本 `Invoke-HdmDhcpDiscovery.ps1`（canonical 在 `shared/powershell/discovery/`，经 `build/Sync-Shared.ps1` 物化到 h3c 与 aoto 两侧）；三套 GUI 共用共享弹窗 `DhcpDiscoverDialog` 与共享执行器（`ElevatedScriptRunner`）；脚本在管理网卡上加池外临时 IP、起 UDP/67 最小 DHCP（应答 DISCOVER/REQUEST、记租约、支持保留分配），租约产生后先探测后还原，最终输出契约 JSON。批量下发 = 对现有单机脚本（`H3C-Config.ps1` / `H3C-FRU.ps1`）的串行编排，不新建改写引擎。

**Tech Stack:** PowerShell 5.1（.NET 无第三方依赖，仅 dot-source `H3C-Redfish-Lib.ps1`）；C# net8.0 / net8.0-windows（WPF）；xUnit；脚本测试用仓库自带轻量断言（`tests/test-helpers.ps1` 的 `Assert-Equal`）。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-16-dhcp-bmc-discovery-design.md`

## Global Constraints

- 平台：Windows + PowerShell 5.1；.NET 8（`net8.0` / `net8.0-windows`）；测试框架 xUnit。
- 共享层改动必须回归三 GUI：改 `shared/gui/**` 后跑 `build.ps1 -Target all -Test`。
- 脚本共享化：`shared/powershell/**` 是单一事实来源；物化后必须 `build/Sync-Shared.ps1` + `build/Test-SharedSync.ps1` 无漂移。
- 口令/凭据只允许 `SecretProtector`(DPAPI) / `FileCredentialStore` / `LoginPreferencesStore` / 环境变量（脚本侧 `-PassEnv`，默认 `AOTO_GUI_SECRET`）；禁止明文落盘；`AppSettings` 类不得出现口令字段。
- 合约 JSON 一律 UTF-8 **无** BOM 写 `result.json`（`test-discover-script.ps1#L53` 同口径）；`Get-Content -Encoding UTF8` 读取。
- 脚本退出码约定：发现脚本 0=有候选、1=正常结束 0 候选、2=参数/环境错误（§7.8）；批量编排脚本 0=全成功、1=存在失败、2=参数/环境错误（§14.3）。
- 所有路径参数（`-OutDir`/`-StopFile`/`-StatePath`/`-LibDir`/`-ReservationsFile`/`-FruJsonFile`/`-ConfigScript`/`-FruScript`/`-Plan`/`-HostsCsv`）必须是绝对路径，参数校验阶段拒绝相对路径。
- 开发期不打包、不递增 VERSION；提交信息用 `feat:` / `fix:` / `refactor:` / `docs:` / `test:` + 中文描述。
- `.worktrees\**` 禁止改动，也不得纳入任何脚本/搜索/打包范围。
- 增量验证：只跑受影响的 `build.ps1 -Target ...`，不每轮 `-Target all`。
- BMC 保持 DHCP 不变：**不改** `AddressOrigin`、**不**调用 network 写入（§15）。

## Review Focus

- **现场已有第二个 DHCP 服务器**：BMC 可能先拿到别人的地址，工具却把记录当成可用候选 → 期望：只把 Redfish 探测通过的地址列为候选，记录「同一 MAC 多服务器应答」告警，弹窗强制安全确认。
- **临时网络配置未还原**：结束（含异常/取消/被硬杀）后网卡多出临时 IP 或防火墙多出 `H3C-DHCP-Discovery-*` 规则 → 期望：`finally` 还原 + `dhcp-state.json` 残留自清理 + `network.restored=false` 时 GUI 红字提示并给「清理残留」入口。
- **误向非 BMC 设备发包**：在办公/业务网起 DHCP 给普通设备发地址造成冲突 → 期望：默认池 `10.0.0.10–10.0.0.250/24`、可选 `-ClientKeywords` 白名单、安全确认未勾选则「开始」禁用。
- **先探测后还原的顺序被颠倒**：先删临时 IP 会丢失到租约网段的路由，探测必然全失败 → 期望：探测只在持有临时 IP 的窗口内做，点「停止」时跳过探测直接还原。
- **批量 BIOS 误带 network 行**：`H3C-Config.ps1 -Action Apply` 会无条件 PATCH `AddressOrigin`，带入 network 行会把 BMC 改成 Static（违背 §15）→ 期望：编排脚本在每台执行前校验并拒绝 network/账号/协议行；批量 FRU 一律走 `-JsonFile`。

---

## File Structure

**新增（脚本，canonical 在 shared，物化到 h3c + aoto）**
- `shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1` — DHCP 发现唯一实现（发现/清理两动作）。
- `shared/powershell/batch/Invoke-HdmBatchApply.ps1` — 批量 BIOS/FRU 串行编排。
- `shared/powershell/H3C-Config.ps1`、`shared/powershell/H3C-FRU.ps1`、`shared/powershell/bios-targets.json` — 由 h3c 提升为 canonical（内容不变，仅位移）。

**新增（C# 共享 Core `shared/gui/ServerTools.Gui.Core`）**
- `DhcpModels.cs` — `DhcpReservation` / `DhcpLease` / `DhcpNetworkInfo` / `DhcpProgress` / `DhcpDiscoverRequest` / `DhcpDiscoverOutcome`。
- `DhcpReservationStore.cs` — 本地 `dhcp-reservations.json` 读写（仅 MAC/IP，无口令）。
- `IDhcpDiscoverService.cs` — 发现服务接口（无 WPF 依赖）。
- `BatchMutationModels.cs` — `BatchMutationRequest` / `BatchHostResult` / `BatchHostProgress` / `BatchOutcome`。
- `BatchMutationRunner.cs` — 串行编排 + 进度 + 聚合。
- `IBatchMutationService.cs` — 批量服务接口（无 WPF 依赖）。
- `BatchRequestFactory.cs` — 批量请求组装 + 校验（纯逻辑）。
- `ElevatedScriptRunner.cs` — `runas + UseShellExecute + 等待退出 + 读 result.json`（提权模式），已管理员走 `ProcessRunner`。
- `DhcpProgressReader.cs` — 轮询 `<OutDir>\progress.json` → `DhcpProgress`。

**新增（C# 共享 WPF `shared/gui/ServerTools.Gui.Wpf`）**
- `DhcpDiscoverDialog.xaml(.cs)` — 共享弹窗（网卡/池/超时/安全确认/进度/租约/候选/固定分配/批量区）。
- `DhcpDiscoverDialogOptions.cs` — 弹窗选项（`Service` / `BatchService` 等，实现 Task 8/16 定义）。

**修改（C# 共享）**
- `DiscoverModels.cs` — `DiscoverResult` 增 `Mode` / `Leases` / `Network`；新增上文模型。
- `DiscoverParser.cs` — 解析新增字段。
- `ServerTools.Gui.Core.Tests/DiscoverParserTests.cs` 等 — 覆盖新字段与新解析。

**修改（三个壳）**
- H3C FRU：`H3CFruGui.Core/FruDhcpDiscoverService.cs`（新）、`H3CFruGui.Core/FruBatchMutationService.cs`（新）、`H3CFruGui/LoginWindow.xaml.cs`（DHCP 入口 + `BatchService` 注入）、共享 `ConnectionPanel.xaml(.cs)`（「DHCP 发现」入口）。
- H3C Config：`H3CConfigGui.Core/ConfigDhcpDiscoverService.cs`（新）、`H3CConfigGui.Core/ConfigBatchMutationService.cs`（新）、`H3CConfigGui/LoginWindow.xaml.cs` 与 `ConfigWindow.xaml(.cs)`（DHCP 入口 + `BatchService` 注入）。
- aoto：`AotoDevOpsGui.Core/Dhcp/AotoDhcpDiscoverService.cs`（新）、`AotoDevOpsGui.Core/Cli/CliArgBuilder.cs`（加 `BuildBiosApply`/`BuildFruSet`）、`Cli/BatchCliClient.cs`（加 `BiosApplyAsync`/`FruSetAsync`）、`Parsing/BatchApplyParser.cs`（新）、`Batch-OSDeploy.ps1`（白名单 + 分发 + 两个 `Invoke-*`）、`Views/DiscoverView.xaml(.cs)`（「DHCP 发现」按钮 + 多选→hosts.csv）。

**修改（构建/契约）**
- `build/SharedSync.Map.ps1` — 新增 4 项单文件映射 + 调整「不物化」注释。
- `build/Sync-Shared.ps1` — 更新文档注释中的映射清单。
- `shared/powershell/discovery/HdmDiscovery.contract.md` — 增 `mode`/`leases`/`network` 说明。
- `h3c-bios-config/tests/test-dhcp-discovery.ps1`（新）、`tests/test-batch-apply.ps1`（新）、`tests/run-all.ps1`（注册）。

---

### Task 1: 单机脚本共享化（H3C-Config / H3C-FRU / H3C-Bios-Snapshot / bios-targets.json / bios-profiles）

**Files:**
- Create: `shared/powershell/H3C-Config.ps1`（内容 = 现 `h3c-bios-config/scripts/H3C-Config.ps1`）
- Create: `shared/powershell/H3C-FRU.ps1`（内容 = 现 `h3c-bios-config/scripts/H3C-FRU.ps1`）
- Create: `shared/powershell/H3C-Bios-Snapshot.ps1`（内容 = 现 `h3c-bios-config/scripts/H3C-Bios-Snapshot.ps1`）
- Create: `shared/powershell/bios-targets.json`（内容 = 现 `h3c-bios-config/scripts/bios-targets.json`）
- Create: `shared/powershell/bios-profiles/**`（17 个文件，内容 = 现 `h3c-bios-config/scripts/bios-profiles/**`）
- Modify: `build/SharedSync.Map.ps1:19-28`（新增 8 条单文件映射）、`build/SharedSync.Map.ps1`（新增 `$SharedSync_DirMap`）、`build/SharedSync.Map.ps1:13`（调整「不物化」注释）
- Modify: `build/Sync-Shared.ps1:74-92`（新增「其它目录映射」段）、`:10-26`（更新物化映射注释）
- Modify: `build/Test-SharedSync.ps1:53-77`（新增「其它目录映射」段，与 Sync 对齐）
- Test: `build/Test-SharedSync.ps1`（漂移校验）

**Interfaces:**
- Consumes: 现有 `h3c-bios-config/scripts/{H3C-Config.ps1,H3C-FRU.ps1,H3C-Bios-Snapshot.ps1,bios-targets.json,bios-profiles/**}`（原样搬迁，接口/参数/返回契约**不变**）。
- Produces: canonical 源 `shared/powershell/{H3C-Config.ps1,H3C-FRU.ps1,H3C-Bios-Snapshot.ps1,bios-targets.json,bios-profiles/**}`；目标 `h3c-bios-config/scripts/**`、`aoto-dev-ops/vendor/**`（同一组相对文件名）。**原因**：`H3C-Config.ps1 -Action Apply` 强制要求 `-BackupPath` 指向已存在文件（`H3C-Config.ps1:1522-1527` throw），批量 BIOS 必须先由 `H3C-Bios-Snapshot.ps1` 生成快照；两者运行时均 dot-source 同目录 `H3C-Redfish-Lib.ps1`/`H3C-Brand-Lib.ps1`，并经 Brand-Lib 传递引用 `bios-profiles/**` 与 `bios-targets.json`，故五者必须同目录物化到 `aoto-dev-ops/vendor/`。后续 Task 12/13/15 依赖这些物化路径。

- [ ] **Step 1: 把五类 h3c 源提升为 canonical**

用文件复制（内容与编码 UTF-8 BOM 保持不变）：
```powershell
Copy-Item h3c-bios-config\scripts\H3C-Config.ps1        shared\powershell\H3C-Config.ps1
Copy-Item h3c-bios-config\scripts\H3C-FRU.ps1           shared\powershell\H3C-FRU.ps1
Copy-Item h3c-bios-config\scripts\H3C-Bios-Snapshot.ps1 shared\powershell\H3C-Bios-Snapshot.ps1
Copy-Item h3c-bios-config\scripts\bios-targets.json     shared\powershell\bios-targets.json
Copy-Item h3c-bios-config\scripts\bios-profiles         shared\powershell\bios-profiles -Recurse
```

- [ ] **Step 2: 新增映射条目**

（a）在 `build/SharedSync.Map.ps1` 的 `$SharedSync_SingleFileMap` 数组（`L19-28`）内追加 8 条：

```powershell
@{ Name = 'H3C-Config.ps1';        Label = 'h3c-bios-config/scripts'; TargetRel = 'h3c-bios-config\scripts\H3C-Config.ps1' }
@{ Name = 'H3C-Config.ps1';        Label = 'aoto-dev-ops/vendor';     TargetRel = 'aoto-dev-ops\vendor\H3C-Config.ps1' }
@{ Name = 'H3C-FRU.ps1';           Label = 'h3c-bios-config/scripts'; TargetRel = 'h3c-bios-config\scripts\H3C-FRU.ps1' }
@{ Name = 'H3C-FRU.ps1';           Label = 'aoto-dev-ops/vendor';     TargetRel = 'aoto-dev-ops\vendor\H3C-FRU.ps1' }
@{ Name = 'H3C-Bios-Snapshot.ps1'; Label = 'h3c-bios-config/scripts'; TargetRel = 'h3c-bios-config\scripts\H3C-Bios-Snapshot.ps1' }
@{ Name = 'H3C-Bios-Snapshot.ps1'; Label = 'aoto-dev-ops/vendor';     TargetRel = 'aoto-dev-ops\vendor\H3C-Bios-Snapshot.ps1' }
@{ Name = 'bios-targets.json';     Label = 'h3c-bios-config/scripts'; TargetRel = 'h3c-bios-config\scripts\bios-targets.json' }
@{ Name = 'bios-targets.json';     Label = 'aoto-dev-ops/vendor';     TargetRel = 'aoto-dev-ops\vendor\bios-targets.json' }
```

（b）在同一文件 `$SharedSync_BrandSingleTarget`（`L40`）之后新增目录映射变量：

```powershell
# 其它整目录映射：canonical <DirRel>/* -> 目标目录（保持原文件名，仅顶层文件）
$SharedSync_DirMap = @(
    @{ DirRel = 'bios-profiles'
       Targets = @(
           @{ Label = 'h3c-bios-config/scripts/bios-profiles'; Rel = 'h3c-bios-config\scripts\bios-profiles' }
           @{ Label = 'aoto-dev-ops/vendor/bios-profiles';     Rel = 'aoto-dev-ops\vendor\bios-profiles' }
       )
    }
)
```

（c）把 `L13`「不物化」一段改为：`不物化：无（bios-targets.json 与 bios-profiles/** 已提升为 shared canonical）`，并按 (b) 同步 `build/Sync-Shared.ps1` 头部 `.DESCRIPTION` 物化映射注释（去掉「不物化」行、补 5 类新映射）。

- [ ] **Step 3: 在两处脚本中消费 `$SharedSync_DirMap`**

在 `build/Sync-Shared.ps1`（品牌目录段 `L74-92` 之后）与 `build/Test-SharedSync.ps1`（品牌目录段 `L53-77` 之后）各追加一致的一段（Sync 版用 `New-Op` + `Write-Error`，Test 版用 `[pscustomobject]` + `Write-Output "ERR: ..."`，风格与各自上文一致）：

```powershell
# 3) 其它目录映射
foreach ($dm in $SharedSync_DirMap) {
    $srcDir = Join-Path $shared $dm.DirRel
    if (-not (Test-Path -LiteralPath $srcDir -PathType Container)) {
        Write-Error "canonical 目录缺失: $srcDir"; exit 1
    }
    $files = Get-ChildItem -LiteralPath $srcDir -File | Sort-Object Name
    if ($files.Count -eq 0) {
        Write-Error "canonical 目录为空: $srcDir"; exit 1
    }
    foreach ($f in $files) {
        foreach ($t in $dm.Targets) {
            [void]$operations.Add((New-Op -Label $t.Label -Source $f.FullName -TargetRel (Join-Path $t.Rel $f.Name)))
        }
    }
}
```

- [ ] **Step 4: 物化并做漂移校验**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Test-SharedSync.ps1`
Expected: 两条均 exit 0；`aoto-dev-ops\vendor\{H3C-Config.ps1,H3C-FRU.ps1,H3C-Bios-Snapshot.ps1,bios-targets.json}` 与 `aoto-dev-ops\vendor\bios-profiles\*`（17 个）已生成且与 canonical 字节一致。

- [ ] **Step 5: 验证 aoto 侧 BIOS 脚本可读 manifest（§14.2 依赖核查）**

Run（aoto 侧仅清单，不连 BMC）：
```
powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\vendor\H3C-Config.ps1 -ListCatalog -Brand h3c -Json -OutDir $env:TEMP\dhcp-plan-t1
```
Expected: exit 0，`$env:TEMP\dhcp-plan-t1\result.json` 写出且 JSON 可解析，未抛「找不到 bios-targets.json / bios-profiles」。此命令只读本地目录、不连 BMC，用于证明 vendor 侧 manifest 与 profiles 均已物化。在计划执行记录中写下该实际命令。
（注：`H3C-Config.ps1` **没有** `-DryRun` 参数；`-ListCatalog` 是其离线只读路径。）

- [ ] **Step 6: 回归 h3c 侧脚本未被破坏**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\run-all.ps1`
Expected: 全部通过（脚本已由 canonical 覆盖式物化，行为应不变）。

- [ ] **Step 7: Commit**

```bash
git add shared/powershell/H3C-Config.ps1 shared/powershell/H3C-FRU.ps1 shared/powershell/H3C-Bios-Snapshot.ps1 shared/powershell/bios-targets.json shared/powershell/bios-profiles build/SharedSync.Map.ps1 build/Sync-Shared.ps1 build/Test-SharedSync.ps1 h3c-bios-config/scripts aoto-dev-ops/vendor
git commit -m "refactor: 将 H3C-Config/H3C-FRU/H3C-Bios-Snapshot/bios-targets/bios-profiles 提升为 shared canonical 并纳入物化"
```

---

### Task 2: 契约文档 + Core 模型 + DiscoverParser（mode / leases / network）

**Files:**
- Modify: `shared/powershell/discovery/HdmDiscovery.contract.md`（增 `mode`/`leases`/`network` 段）
- Modify: `shared/gui/ServerTools.Gui.Core/DiscoverModels.cs`
- Modify: `shared/gui/ServerTools.Gui.Core/DiscoverParser.cs:61-66`
- Test: `shared/gui/ServerTools.Gui.Core.Tests/DiscoverParserTests.cs`

**Interfaces:**
- Consumes: 现有 `DiscoverResult`/`DiscoverCandidate`/`DiscoverScan`/`DiscoverSummary`、`DiscoverParser.Parse(string jsonOrPath, bool fromFile = false)`。
- Produces（后续 Task 6/7/8/9 依赖）：
  - `DiscoverResult.Mode`（`string`，默认 `"scan"`）、`DiscoverResult.Leases`（`IReadOnlyList<DhcpLease>`）、`DiscoverResult.Network`（`DhcpNetworkInfo?`）。
  - `DiscoverSummary.Leases`（`int`）、`DiscoverSummary.IgnoredRelayed`（`int`）。
  - `sealed class DhcpLease { string Mac, Ip, Hostname, VendorClass, MessageType, At; bool Reserved; }`（全部 `{ get; init; }`，字符串默认 `""`）。
  - `sealed class DhcpNetworkInfo { int InterfaceIndex, PrefixLength, Reservations; string InterfaceAlias, ServerIp, PoolStart, PoolEnd; bool AddedIp, FirewallRule, Restored; }`。

- [ ] **Step 1: 写失败测试（§7.7 样本）**

在 `DiscoverParserTests.cs` 新增：

```csharp
[Fact]
public void Parse_DhcpMode_PopulatesModeLeasesNetwork()
{
    var json = """
    { "command":"discover","mode":"dhcp",
      "ranges":["10.0.0.12/32"],
      "candidates":[{"ip":"10.0.0.12","port":443,"brand":"H3C","source":"dhcp"}],
      "scanned":[], "leases":[{"mac":"7C:6A:D7:E3:6C:A4","ip":"10.0.0.12",
        "hostname":"HDM-XXXX","vendorClass":"H3C","messageType":"ACK","reserved":true,
        "at":"2026-12-16T19:20:31+08:00"}],
      "network":{"interfaceIndex":17,"interfaceAlias":"以太网","serverIp":"10.0.0.254",
        "prefixLength":24,"poolStart":"10.0.0.10","poolEnd":"10.0.0.250",
        "addedIp":true,"firewallRule":false,"restored":true,"reservations":1},
      "summary":{"hosts":1,"targets":1,"open":1,"candidates":1,"elapsedSec":41.3,"leases":1,"ignoredRelayed":0} }
    """;
    var r = DiscoverParser.Parse(json)!;
    Assert.Equal("dhcp", r.Mode);
    var lease = Assert.Single(r.Leases);
    Assert.Equal("7C:6A:D7:E3:6C:A4", lease.Mac);
    Assert.True(lease.Reserved);
    Assert.Equal(17, r.Network!.InterfaceIndex);
    Assert.True(r.Network!.Restored);
    Assert.Equal(1, r.Summary!.Leases);
    Assert.Equal(0, r.Summary!.IgnoredRelayed);
}

[Fact]
public void Parse_ScanMode_DefaultsModeToScanAndEmptyLeases()
{
    var r = DiscoverParser.Parse("""{ "command":"discover","candidates":[] }""")!;
    Assert.Equal("scan", r.Mode);
    Assert.Empty(r.Leases);
    Assert.Null(r.Network);
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~DiscoverParserTests"`
Expected: 编译失败（`Mode`/`Leases`/`Network`/`DhcpLease` 不存在）。

- [ ] **Step 3: 加模型字段与类型**

在 `DiscoverModels.cs` 的 `DiscoverResult` 增 `Mode`（默认 `"scan"`）、`Leases`（默认 `Array.Empty<DhcpLease>()`）、`Network`（`DhcpNetworkInfo?`）；在 `DiscoverSummary` 增 `Leases`/`IgnoredRelayed`（默认 0）；新增 `DhcpLease`、`DhcpNetworkInfo` 两个 `sealed class`（字段见 Interfaces）。全部 `{ get; init; }`，字符串默认 `""`。

- [ ] **Step 4: 扩展解析器**

在 `DiscoverParser.Parse` 的 `new DiscoverResult{...}`（`L61-66`）中补 `Mode = string.IsNullOrWhiteSpace(parsed.Mode) ? "scan" : parsed.Mode`、`Leases = parsed.Leases ?? Array.Empty<DhcpLease>()`、`Network = parsed.Network`。`JsonResultParser.TryParse<DiscoverResult>` 依靠 `System.Text.Json` 的默认大小写不敏感选项，无需改 `JsonResultParser`。

- [ ] **Step 5: 更新契约文档**

在 `HdmDiscovery.contract.md` 增一节：`mode`（`scan`|`dhcp`，缺省 `scan`）、`leases[]` 字段表（`mac/ip/hostname/vendorClass/messageType/reserved/at`）、`network` 字段表（见 §7.7），并注明「只增字段不改旧字段，`command` 恒为 `discover`」。

- [ ] **Step 6: 运行测试确认通过**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~DiscoverParserTests"`
Expected: PASS（含原有用例）。

- [ ] **Step 7: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core shared/gui/ServerTools.Gui.Core.Tests shared/powershell/discovery/HdmDiscovery.contract.md
git commit -m "feat: 发现契约新增 mode/leases/network 字段与解析"
```

---

### Task 3: 发现脚本骨架（参数校验 / -DryRun / -Action Cleanup / state 与 result.json）

**Files:**
- Create: `shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1`
- Modify: `build/SharedSync.Map.ps1:19-28`（新增 `discovery\Invoke-HdmDhcpDiscovery.ps1` 到 h3c/scripts/discovery 与 aoto/components/HdmDiscovery 两条映射）
- Modify: `build/Sync-Shared.ps1`（映射注释补一行）
- Create: `h3c-bios-config/tests/test-dhcp-discovery.ps1`
- Modify: `h3c-bios-config/tests/run-all.ps1`（注册新测试）

**Interfaces:**
- Consumes: `H3C-Redfish-Lib.ps1`（仅 T6 探测期 dot-source；骨架阶段不加载）。
- Produces: 脚本 CLI 契约（§7.2 全部参数，`param()` 内**不设 `Mandatory`**，改为主流程手校验，便于 dot-source 单测）；函数雏形：`Test-HdmDhcpParams`、`Write-HdmDhcpResult`、`Write-HdmDhcpState`/`Read-HdmDhcpState`/`Remove-HdmDhcpState`、`Get-HdmDhcpPlan`、`Invoke-HdmDhcpCleanup`；`result.json`/`progress.json`/`dhcp-state.json` 均 UTF-8 **无 BOM**。

- [ ] **Step 1: 写失败测试（参数校验 + DryRun + Cleanup 校验）**

`tests/test-dhcp-discovery.ps1`：dot-source `test-helpers.ps1`；`$script = "$PSScriptRoot\..\scripts\discovery\Invoke-HdmDhcpDiscovery.ps1"`；用 helper 子进程执行并断言退出码：

```powershell
. "$PSScriptRoot\test-helpers.ps1"
$script = Join-Path $PSScriptRoot '..\scripts\discovery\Invoke-HdmDhcpDiscovery.ps1'
function Invoke-Discovery { param([string[]]$Args, [string]$OutDir)
    $all = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$script) + $Args
    $p = Start-Process powershell -ArgumentList $all -PassThru -Wait -NoNewWindow
    return $p.ExitCode
}
$tmp = Join-Path $env:TEMP ('hdmdhcp-' + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $tmp | Out-Null

# 池起>止 → exit 2
Assert-Equal (Invoke-Discovery -Args @('-InterfaceIndex','1','-PoolStart','10.0.0.250','-PoolEnd','10.0.0.10','-Json')) 2 '池起>止'
# 前缀越界 → exit 2
Assert-Equal (Invoke-Discovery -Args @('-InterfaceIndex','1','-PrefixLength','40','-Json')) 2 '前缀越界'
# OutDir 相对路径 → exit 2
Assert-Equal (Invoke-Discovery -Args @('-InterfaceIndex','1','-OutDir','relative','-Json')) 2 'OutDir 相对'
# Cleanup 缺 StatePath → exit 2
Assert-Equal (Invoke-Discovery -Args @('-Action','Cleanup','-Json')) 2 'Cleanup 缺 StatePath'
# Cleanup 相对 StatePath → exit 2
Assert-Equal (Invoke-Discovery -Args @('-Action','Cleanup','-StatePath','x.json','-Json')) 2 'Cleanup 相对路径'
# DryRun 合法 → exit 0 且 stdout 有 mode=dhcp 与 network 计划
$out = & powershell -NoProfile -ExecutionPolicy Bypass -File $script -InterfaceIndex 1 -PoolStart 10.0.0.10 -PoolEnd 10.0.0.250 -PrefixLength 24 -DryRun -Json
Assert-Equal $LASTEXITCODE 0 'DryRun 退出码'
Assert-Equal (($out | Out-String) -match '"mode"\s*:\s*"dhcp"') $true 'DryRun 含 mode=dhcp'

Remove-Item -Recurse -Force $tmp
Write-Output 'test-dhcp-discovery: OK'
```

在 `run-all.ps1` 的测试清单里加入 `test-dhcp-discovery.ps1`。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Expected: FAIL（脚本不存在 / 参数未被校验）。

- [ ] **Step 3: 创建脚本骨架**

`Invoke-HdmDhcpDiscovery.ps1` 结构（顺序：`param()` → 函数定义 → lib-only 守卫 → 主流程）：
- `param()` 按 §7.2 列全部参数，均不设 `Mandatory`，`-Action` 默认 `'Discover'`，`-ListenPort` 默认 67，`-PoolStart`/`-PoolEnd` 默认 `10.0.0.10`/`10.0.0.250`，`-PrefixLength` 默认 24，`-TimeoutSec` 默认 60，`-PassEnv` 默认 `'AOTO_GUI_SECRET'`。
- 函数区先放骨架需要的：`Test-HdmDhcpParams`（含绝对路径校验、池合法性、`ServerIp` 不在池内、前缀 1–30、保留 MAC/IP 合法性、`-Reservations`/`-ReservationsFile` 合并且 `-Reservations` 优先）、`Write-HdmDhcpResult`（组装 §7.7 JSON 写 stdout 与 `<OutDir>\result.json`，UTF-8 无 BOM）、`Write-HdmDhcpState`/`Read-HdmDhcpState`/`Remove-HdmDhcpState`、`Get-HdmDhcpPlan`（DryRun 计划对象）、`Invoke-HdmDhcpCleanup`（读 state → 删规则 → 删 IP，幂等）。
- lib-only 守卫：`if ($env:HDM_DHCP_LIB_ONLY -eq '1') { return }`（置于函数定义之后、主流程之前），供 T4 单测 dot-source。
- 主流程：先 `Test-HdmDhcpParams`（失败 `exit 2`）；`-DryRun` → 输出 `Get-HdmDhcpPlan` 的 JSON（`mode=dhcp`）后 `exit 0`；`-Action Cleanup` → `Invoke-HdmDhcpCleanup`（成功 `exit 0`，出错 `exit 2`）；否则进入占位（本任务不做监听，`-Json` 下输出最小契约后 `exit 1`）。

- [ ] **Step 4: 新增脚本物化映射**

在 `build/SharedSync.Map.ps1` 的 `$SharedSync_SingleFileMap` 追加两条：

```powershell
@{ Name = 'discovery\Invoke-HdmDhcpDiscovery.ps1'; Label = 'h3c-bios-config/scripts/discovery';   TargetRel = 'h3c-bios-config\scripts\discovery\Invoke-HdmDhcpDiscovery.ps1' }
@{ Name = 'discovery\Invoke-HdmDhcpDiscovery.ps1'; Label = 'aoto-dev-ops/components/HdmDiscovery'; TargetRel = 'aoto-dev-ops\components\HdmDiscovery\Invoke-HdmDhcpDiscovery.ps1' }
```

同步更新 `build/Sync-Shared.ps1` 的映射清单注释。

- [ ] **Step 5: 物化并跑测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Test-SharedSync.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Expected: 三条均 exit 0。

- [ ] **Step 6: Commit**

```bash
git add shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1 build/SharedSync.Map.ps1 build/Sync-Shared.ps1 h3c-bios-config/scripts/discovery h3c-bios-config/tests aoto-dev-ops/components/HdmDiscovery
git commit -m "feat: 新增 DHCP 发现脚本骨架（参数校验/DryRun/Cleanup/契约输出）与物化映射"
```

---

### Task 4: DHCP 报文编解码与地址分配（纯函数）

**Files:**
- Modify: `shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1`（函数区，dot-source 单测）
- Test: `h3c-bios-config/tests/test-dhcp-discovery.ps1`（追加纯函数用例）

**Interfaces:**
- Consumes: Task 3 的 lib-only 守卫（`$env:HDM_DHCP_LIB_ONLY='1'` 时 dot-source 只加载函数）。
- Produces（Task 6 主流程依赖）：
  - `Read-HdmDhcpPacket([byte[]] $Bytes) -> [hashtable]`，键：`Op`、`Xid`、`Chaddr`（MAC，大写冒号分隔）、`Giaddr`、`MessageType`（option 53，int）、`RequestedIp`（50）、`ServerId`（54）、`Hostname`（12）、`VendorClass`（60）。
  - `New-HdmDhcpReply([hashtable] $Request, [string] $Yiaddr, [int] $MessageType, [string] $ServerIp, [int] $PrefixLength, [string] $Gateway, [string] $DnsServer) -> [byte[]]`（MessageType 2=OFFER、5=ACK）。
  - `Get-HdmDhcpReservationMap([string[]] $Inline, [string] $FilePath) -> [hashtable]`（MAC 大写 → IP；`$Inline` 覆盖 `$FilePath`）。
  - `Get-HdmDhcpLeaseIp([hashtable] $Map, [string[]] $PoolSequence, [string] $Mac, [hashtable] $SessionLeases, [string[]] $Occupied, [string] $ServerIp) -> [string]`（无可用返回 `''`）。

- [ ] **Step 1: 写失败测试（固定字节样本 + 分配）**

在 `test-dhcp-discovery.ps1` 追加（dot-source 加载函数）：
```powershell
$env:HDM_DHCP_LIB_ONLY = '1'; . $script; Remove-Item Env:HDM_DHCP_LIB_ONLY

# 固定 DISCOVER 样本 → 解析
$discover = [byte[]]@(
  1,1,6,0, 0x11,0x22,0x33,0x44, 0,0,0,0, 0,0,0,0,      # op/htype/hlen/hops + xid + secs/flags(前2)
  0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0,
  0x7C,0x6A,0xD7,0xE3,0x6C,0xA4, 0,0,0,0,0,0,0,0,0,0,   # chaddr(16)
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0x63,0x82,0x53,0x63,
  53,1,1, 60,4,0x48,0x33,0x43,0x00, 12,4,0x48,0x44,0x4D,0x31, 50,4,10,0,0,12, 54,4,10,0,0,254, 255)
$p = Read-HdmDhcpPacket $discover
Assert-Equal $p.MessageType 1 'DISCOVER 53'
Assert-Equal $p.Chaddr '7C:6A:D7:E3:6C:A4' 'chaddr'
Assert-Equal $p.Hostname 'HDM1' 'option12'
Assert-Equal $p.RequestedIp '10.0.0.12' 'option50'

# 构造 OFFER → 校验字节
$offer = New-HdmDhcpReply -Request $p -Yiaddr '10.0.0.12' -MessageType 2 -ServerIp '10.0.0.254' -PrefixLength 24
Assert-Equal ($offer.Length -ge 300) $true '长度>=300'
Assert-Equal (($offer[236] -eq 0x63) -and ($offer[237] -eq 0x82)) $true 'magic cookie'
$rt = Read-HdmDhcpPacket $offer
Assert-Equal $rt.MessageType 2 'OFFER 53'
Assert-Equal $rt.Chaddr '7C:6A:D7:E3:6C:A4' 'OFFER chaddr 回填'

# 分配：保留优先 / 同 MAC 复用 / 占用跳过 / 池耗尽
$pool = @('10.0.0.10','10.0.0.11','10.0.0.12')
$map  = @{ '7C:6A:D7:E3:6C:A4' = '10.0.0.11' }
Assert-Equal (Get-HdmDhcpLeaseIp -Map $map -PoolSequence $pool -Mac '7C:6A:D7:E3:6C:A4' -SessionLeases @{} -Occupied @() -ServerIp '10.0.0.254') '10.0.0.11' '保留命中'
Assert-Equal (Get-HdmDhcpLeaseIp -Map @{} -PoolSequence $pool -Mac 'AA:AA:AA:AA:AA:01' -SessionLeases @{} -Occupied @('10.0.0.10') -ServerIp '10.0.0.254') '10.0.0.11' '占用跳过'
Assert-Equal (Get-HdmDhcpLeaseIp -Map @{} -PoolSequence $pool -Mac 'AA:AA:AA:AA:AA:01' -SessionLeases @{ 'AA:AA:AA:AA:AA:01'='10.0.0.12' } -Occupied @() -ServerIp '10.0.0.254') '10.0.0.12' '同 MAC 复用'
Assert-Equal (Get-HdmDhcpLeaseIp -Map @{} -PoolSequence @('10.0.0.10') -Mac 'BB:BB:BB:BB:BB:02' -SessionLeases @{} -Occupied @('10.0.0.10') -ServerIp '10.0.0.254') '' '池耗尽返回空'
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Expected: FAIL（`Read-HdmDhcpPacket` 等函数未定义）。

- [ ] **Step 3: 实现报文编解码**

按 §7.6 实现：BOOTP 头 236 字节 + magic cookie `0x63825363` + options + `0xFF`，总长补足 300。`Read-HdmDhcpPacket` 按 TLV 遍历 option 区，解析 53/50/54/12/60；`Chaddr` 取字节 28–33 格式化为大写冒号分隔 MAC；`Giaddr` 取字节 24–27 点分。`New-HdmDhcpReply` 复制请求的 `xid`/`chaddr`/`flags`，`yiaddr`=分配地址，`siaddr`=ServerIp，回复广播到 `255.255.255.255:68`（由主流程发送），选项顺序：53、54、51(600)、58(300)、59(525)、1(掩码)，`-Gateway` 非空加 3、`-DnsServer` 非空加 6，末尾 255。

- [ ] **Step 4: 实现保留下表与分配**

`Get-HdmDhcpReservationMap`：解析 `-Inline`（`MAC=IP`，`-`/`:` 均可，统一大写冒号）/`$-FilePath`（`[{"mac":..,"ip":..}]` 或 `{"MAC":"IP"}` 两种均兼容），同 MAC 冲突以 Inline 优先。`Get-HdmDhcpLeaseIp`：命中 Map → 返回其 IP；否则若 `SessionLeases` 已有该 MAC → 复用；否则按 `$PoolSequence` 顺序跳过 `$Occupied` 与 `$ServerIp` 取首个空闲；无可用作 → `''`。

- [ ] **Step 5: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Expected: PASS。

- [ ] **Step 6: Commit**

```bash
git add shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1 h3c-bios-config/tests/test-dhcp-discovery.ps1 h3c-bios-config/scripts/discovery
git commit -m "feat: DHCP 报文编解码与地址分配纯函数（含保留分配）"
```

---

### Task 5: 网络配置生命周期（临时 IP / 防火墙 / 残留清理）

**Files:**
- Modify: `shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1`
- Test: `h3c-bios-config/tests/test-dhcp-discovery.ps1`（追加）

**Interfaces:**
- Produces（Task 6 主流程依赖）：
  - `Select-HdmDhcpServerAddress([string[]] $ExistingIps, [string] $PoolStart, [string] $PoolEnd, [int] $PrefixLength, [string[]] $Occupied, [string] $Explicit) -> [hashtable]` `@{ ServerIp; AddedIp(bool) }`（§7.3 3a/3b/3c）。
  - `Add-HdmDhcpTempIp([int] $InterfaceIndex, [string] $ServerIp, [int] $PrefixLength) -> [bool]`（失败最多重试 5 次换下一空闲地址；返回最终是否成功）。
  - `Remove-HdmDhcpTempIp([string] $ServerIp)`（幂等，掩掉「不存在」错误）。
  - `Test-HdmDhcpFirewallEnabled() -> [bool]`；`Add-HdmDhcpFirewall([int] $Pid) -> [string]`（规则名 `H3C-DHCP-Discovery-<pid>`，UDP 67 入站，绑定当前 powershell.exe，Profile=Any；返回规则名）；`Remove-HdmDhcpFirewall([string] $RuleName)`（幂等）。
  - `Clear-HdmDhcpResidualState()`（扫 `%TEMP%\hdm-dhcp-discovery\*.json`，进程不存在则按记录还原，失败仅告警）。

- [ ] **Step 1: 写失败测试（服务器地址选择 + Cleanup 幂等）**

追加：
```powershell
$env:HDM_DHCP_LIB_ONLY='1'; . $script; Remove-Item Env:HDM_DHCP_LIB_ONLY
# 3a：已有同网段且池外 → 直接用，不加 IP
$s = Select-HdmDhcpServerAddress -ExistingIps @('10.0.0.5','192.168.9.9') -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @() -Explicit ''
Assert-Equal $s.ServerIp '10.0.0.5' '3a 复用池外地址'
Assert-Equal $s.AddedIp $false '3a 不加 IP'
# 3b：池内地址不可用 → 从 .254 向下挑
$s2 = Select-HdmDhcpServerAddress -ExistingIps @('10.0.0.12') -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @('10.0.0.254') -Explicit ''
Assert-Equal $s2.ServerIp '10.0.0.253' '3b 向下顺延'
Assert-Equal $s2.AddedIp $true '3b 需加 IP'
# 3c：找不到 → ServerIp 为空
$s3 = Select-HdmDhcpServerAddress -ExistingIps @() -PoolStart '10.0.0.2' -PoolEnd '10.0.0.3' -PrefixLength 24 -Occupied @('10.0.0.254','10.0.0.253','10.0.0.252','10.0.0.251','10.0.0.250','10.0.0.249') -Explicit ''
Assert-Equal $s3.ServerIp '' '3c 找不到'
```
并新增一条子进程用例：构造 `dhcp-state.json`（指向不存在的 IP/规则名），`-Action Cleanup -StatePath <绝对>` → exit 0（幂等容错）。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现地址选择与网络增删**

按 §7.3：`Select-HdmDhcpServerAddress` 先找「同网段且池外」的既有地址（3a）；否则从广播地址 `.254` 起向下（跳过 `.255`/`.0`）找不在 `Occupied`/池内/`.0`/`.255` 的地址（3b）；用尽（重试上限 5 或整段扫完）返回 `ServerIp=''`（3c）。`Add-HdmDhcpTempIp` 用 `New-NetIPAddress`，`Remove-HdmDhcpTempIp` 用 `Remove-NetIPAddress`（`-ErrorAction SilentlyContinue` 幂等）。防火墙用 `Get-NetFirewallProfile -Enabled True` 判断启用；规则用 `New-NetFirewallRule -DisplayName "H3C-DHCP-Discovery-$PID" -Direction Inbound -Protocol UDP -LocalPort 67 -Program "$PSHOME\powershell.exe" -Profile Any -Action Allow`。

- [ ] **Step 4: 实现 state 与残留自清理**

`Write-HdmDhcpState` 在加 IP **之前**写 `@(){interfaceIndex,addedIp,serverIp,firewallRule,pid,createdAt}` 到 `<OutDir>\dhcp-state.json` 并复制一份到 `%TEMP%\hdm-dhcp-discovery\<pid>.json`；还原成功后两处都删。`Clear-HdmDhcpResidualState` 启动时扫 `%TEMP%\hdm-dhcp-discovery\*.json`，若其 pid 的进程不存在 → `Remove-HdmDhcpFirewall` + `Remove-HdmDhcpTempIp`，失败只 `Write-Warning`。

- [ ] **Step 5: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Expected: PASS。

- [ ] **Step 6: Commit**

```bash
git add shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1 h3c-bios-config/tests/test-dhcp-discovery.ps1 h3c-bios-config/scripts/discovery
git commit -m "feat: 临时 IP/防火墙生命周期与残留自清理"
```

---

### Task 6: 监听循环、租约、进度、停止、先探测后还原与结果聚合

**Files:**
- Modify: `shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1`（主流程补全）
- Test: `h3c-bios-config/tests/test-dhcp-discovery.ps1`（追加回环 DORA 用例）

**Interfaces:**
- Consumes: Task 4/5 的全部函数 + `H3C-Redfish-Lib.ps1` 的 `Find-HdmScan`。
- Produces: 完整 `result.json`（§7.7 全部字段）；`progress.json`（§7.5 `phase|elapsedSec|packets|leases|message`）；退出码 0/1/2（§7.8）。`-SkipNetworkChange` 时跳过管理员校验、加 IP 与防火墙，且在提供了显式 `-ServerIp` 时跳过网卡地址校验（供 CI 回环测试）。

- [ ] **Step 1: 写失败测试（回环 DORA + 进度 + 停止）**

追加：
```powershell
# 回环 DORA：-SkipNetworkChange -ServerIp 显式 -ListenPort 高位，避免真实网络变更
$out = Join-Path $env:TEMP ('hdmdhcp-out-' + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $out | Out-Null
$proc = Start-Process powershell -PassThru -NoNewWindow -ArgumentList @(
  '-NoProfile','-ExecutionPolicy','Bypass','-File',$script,
  '-InterfaceIndex','1','-ServerIp','10.0.0.254','-PoolStart','10.0.0.10','-PoolEnd','10.0.0.250',
  '-ListenPort','1067','-SkipNetworkChange','-TimeoutSec','30','-Json','-OutDir',$out)
Start-Sleep -Milliseconds 1500
$cli = New-Object System.Net.Sockets.UdpClient; $cli.EnableBroadcast = $true
$discover = New-TestDiscoverPacket -Mac '00:11:22:33:44:55'   # 测试内构造 DISCOVER(xid/chaddr/53=1)
[void]$cli.Send($discover, $discover.Length, '127.0.0.1', 1067)
$cli.Client.ReceiveTimeout = 5000
$ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
$offer = $cli.Receive([ref]$ep)
$offerInfo = Read-HdmDhcpPacket $offer
Assert-Equal $offerInfo.MessageType 2 '收到 OFFER'
# 进度文件已写
Assert-Equal (Test-Path (Join-Path $out 'progress.json')) $true 'progress.json 存在'
# 停止：写 stop.flag → 脚本优雅退出并还原
Set-Content -Path (Join-Path $out 'stop.flag') -Value 'stop'
$proc.WaitForExit(10000) | Out-Null
$result = Get-Content (Join-Path $out 'result.json') -Encoding UTF8 | ConvertFrom-Json
Assert-Equal $result.mode 'dhcp' 'result mode'
Assert-Equal $result.network.restored $true 'restored=true'
$cli.Close(); Remove-Item -Recurse -Force $out
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Expected: FAIL（无 OFFER / 无 progress.json）。

- [ ] **Step 3: 实现监听循环与租约处理**

按 §7.3 8–10：`UdpClient` 绑 `0.0.0.0:$ListenPort`（`SocketOptionName.ReuseAddress` + `EnableBroadcast`），绑定失败 `exit 2`；循环 `Receive`（带 `-TimeoutSec` 预算与 `StopFile`/`stop.flag` 每秒检查）：仅处理 53=1(DISCOVER)/53=3(REQUEST)，`giaddr!=0` 记录 `ignoredRelayed` 后忽略，`-ClientKeywords` 非空时按 60/12 过滤；DISCOVER→`Get-HdmDhcpLeaseIp`（占用集合取 `Get-NetNeighbor`/`arp -a`）→ 记租约 → 回 OFFER；REQUEST（54 等于本机或未带 54 且 50 等于本机给该 MAC 的租约）→ ACK，54 指向别的服务器 → 忽略。每笔租约写一行日志并覆盖写 `progress.json`（≤1s）。命中「首个 ACK 且未 `-KeepListening`」/ 超时 / stop.flag → 结束循环，关 socket。

- [ ] **Step 4: 先探测后还原 + 结果聚合**

临时 IP 仍在时，对每个租约 IP 以 `/32` 调 `Find-HdmScan`（`-SessionCachePath`/`-User`/`-PassEnv` 透传），命中候选 `Source` 覆写 `'dhcp'`，合并 `scanned`/`summary`；`progress.json` 进 `probe` 阶段。`finally`：删防火墙 → 删临时 IP（`addedIp=true` 才删）→ 删 state → 写 `network.restored`。点「停止」时**跳过**探测直接还原。退出码：有候选 0、0 候选 1、错误 2。

- [ ] **Step 5: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-dhcp-discovery.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\run-all.ps1`
Expected: 全 PASS。

- [ ] **Step 6: Commit**

```bash
git add shared/powershell/discovery/Invoke-HdmDhcpDiscovery.ps1 h3c-bios-config/tests h3c-bios-config/scripts/discovery aoto-dev-ops/components/HdmDiscovery
git commit -m "feat: DHCP 监听循环/租约/进度/停止与先探测后还原"
```

---

### Task 7: Core DHCP 模型、保留表存储、拼参与结果解析

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/DhcpModels.cs`
- Create: `shared/gui/ServerTools.Gui.Core/DhcpReservationStore.cs`
- Create: `shared/gui/ServerTools.Gui.Core/DhcpArgsBuilder.cs`
- Create: `shared/gui/ServerTools.Gui.Core/DhcpOutcomeParser.cs`
- Test: `shared/gui/ServerTools.Gui.Core.Tests/DhcpArgsBuilderTests.cs`、`DhcpReservationStoreTests.cs`

**Interfaces:**
- Consumes: Task 2 的 `DiscoverResult`/`DhcpLease`/`DhcpNetworkInfo`、`DiscoverParser.Parse`。
- Produces（Task 8/9/10/11/15 依赖）：
  - `public sealed record DhcpDiscoverRequest(int InterfaceIndex, string InterfaceAlias, string ServerIp, string PoolStart, string PoolEnd, int PrefixLength, int TimeoutSec, bool KeepListening, string User, string? Password, IReadOnlyList<string> ClientKeywords, IReadOnlyList<DhcpReservation> Reservations);`
  - `public sealed record DhcpReservation(string Mac, string Ip);`
  - `public sealed record DhcpDiscoverOutcome(DiscoverResult Result, IReadOnlyList<DhcpLease> Leases, DhcpNetworkInfo Network, string StatePath);`
  - `public sealed record DhcpProgress(string Phase, double ElapsedSec, int Packets, int Leases, string Message);`
  - `DhcpReservationStore.Load(string path) -> IReadOnlyList<DhcpReservation>`、`Save(string path, IReadOnlyList<DhcpReservation>)`（原子写、去重按 MAC、非法行跳过）、`DefaultPath()`（`%LOCALAPPDATA%\ServerTools\dhcp-reservations.json`）。
  - `DhcpArgsBuilder.Build(DhcpDiscoverRequest request, string outDir, string stopFile, string statePath, string? reservationsFile, string libDir) -> IReadOnlyList<string>`（全部路径转绝对；`-ServerIp`/`-ReservationsFile` 空则不传；`Reservations` 每条生成 `-Reservations "MAC=IP"`；`KeepListening` true 才加开关）。
  - `DhcpOutcomeParser.Parse(string? resultJson, string statePath) -> DhcpDiscoverOutcome?`（内部走 `DiscoverParser.Parse`，保留 leases/network）。

- [ ] **Step 1: 写失败测试**

`DhcpArgsBuilderTests`：
```csharp
[Fact]
public void Build_IncludesServerIpAndReservations()
{
    var req = new DhcpDiscoverRequest(17,"以太网","10.0.0.254","10.0.0.10","10.0.0.250",24,60,
        KeepListening:true, User:"admin", Password:null, ClientKeywords:["H3C"],
        Reservations:[ new DhcpReservation("7c:6a:d7:e3:6c:a4","10.0.0.11") ]);
    var args = DhcpArgsBuilder.Build(req, @"C:\o", @"C:\o\stop.flag", @"C:\o\dhcp-state.json", @"C:\r.json", @"C:\lib");
    Assert.Contains("-ServerIp", args);
    Assert.Contains("10.0.0.254", args);
    Assert.Contains("-KeepListening", args);
    Assert.Contains("-ReservationsFile", args);
    Assert.Contains("7C:6A:D7:E3:6C:A4=10.0.0.11", args);   // MAC 归一大写
    Assert.Contains("-ClientKeywords", args);
}
[Fact]
public void Build_OmitsOptionalWhenEmpty()
{
    var req = new DhcpDiscoverRequest(17,"eth","","","","",24,60,false,"admin",null,[],[]);
    var args = DhcpArgsBuilder.Build(req, @"C:\o", @"C:\o\stop.flag", @"C:\o\dhcp-state.json", null, @"C:\lib");
    Assert.DoesNotContain("-ServerIp", args);
    Assert.DoesNotContain("-ReservationsFile", args);
    Assert.DoesNotContain("-KeepListening", args);
}
```
`DhcpReservationStoreTests`：Save→Load 往返保留 2 条、重复 MAC 去重、`{"bad":1}` 非法行跳过。

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~Dhcp"`
Expected: 编译失败。

- [ ] **Step 3: 实现模型与三个辅助类**

按 Interfaces 写 `DhcpModels.cs`。`DhcpReservationStore` 用 `System.Text.Json`，文件格式 `{ "reservations": [ {"mac":"...","ip":"..."} ] }`，写入用 `File.Replace`/临时文件原子替换，读取容错（坏行跳过不抛）。`DhcpArgsBuilder.Build` 逐项 `-Flag value` 追加并 `Path.GetFullPath` 归一所有路径参数；MAC 归一大写冒号。`DhcpOutcomeParser.Parse`：`DiscoverParser.Parse(json)` 为 null → null；否则用其结果与 `network`/`leases` 组装 `DhcpDiscoverOutcome`。

- [ ] **Step 4: 运行测试确认通过**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~Dhcp"`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core shared/gui/ServerTools.Gui.Core.Tests
git commit -m "feat: 新增 DHCP Core 模型/保留表存储/拼参与结果解析"
```

---

### Task 8: 共享 ElevatedScriptRunner + IDhcpDiscoverService + 进度读取

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/ElevatedScriptRunner.cs`
- Create: `shared/gui/ServerTools.Gui.Core/DhcpProgressReader.cs`
- Create: `shared/gui/ServerTools.Gui.Core/IDhcpDiscoverService.cs`
- Test: `shared/gui/ServerTools.Gui.Core.Tests/ElevatedScriptRunnerTests.cs`、`DhcpProgressReaderTests.cs`

**Interfaces:**
- Consumes: `LocalIpElevation.BuildElevatedStartInfo`/`ScriptEncoding`（复用 `runas` 模式）、`ProcessRunner`、Task 7 的 `DhcpProgress`。
- Produces（Task 9/10/11/15 依赖）：
  - `public sealed record ElevatedRunResult(bool Started, bool Cancelled, bool TimedOut, int ExitCode, string? ResultJson);`
  - `ElevatedScriptRunner.BuildStartInfo(string scriptPath, IReadOnlyList<string> args) -> ProcessStartInfo`（`runas`+`UseShellExecute`，参数拼接含 `-File`）。
  - `ElevatedScriptRunner.Run(string scriptPath, IReadOnlyList<string> args, string resultPath, TimeSpan grace, string? stopFile, CancellationToken ct) -> ElevatedRunResult`（已管理员走 `ProcessRunner` 直跑；否则 `Process.Start(runas)` 等待；UAC 取消（1223）→ `Cancelled=true`；超 `grace` 未退出 → 写 `stopFile` 再等、仍不退出 → `TimedOut=true`）。
  - `DhcpProgressReader.Read(string progressPath) -> DhcpProgress?`（`progress.json` 缺失/损坏 → null）。
  - `public interface IDhcpDiscoverService { string ScriptPath { get; } Task<DhcpDiscoverOutcome?> DiscoverAsync(DhcpDiscoverRequest request, IProgress<DhcpProgress>? progress, CancellationToken ct); Task<bool> CleanupAsync(string statePath, CancellationToken ct); }`（**Core 项目**：接口只依赖 Task 7 的 `DhcpDiscoverRequest`/`DhcpDiscoverOutcome`/`DhcpProgress`，无 WPF 依赖；各壳的 `*DhcpDiscoverService` 实现放在各自 **Core** 工程 `net8.0`，便于被 `net8.0` 的测试工程引用）。

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public void BuildStartInfo_UsesRunas()
{
    var psi = ElevatedScriptRunner.BuildStartInfo(@"C:\x\s.ps1", new[]{ "-Json" });
    Assert.True(psi.UseShellExecute);
    Assert.Equal("runas", psi.Verb);
    Assert.Contains("-File", psi.Arguments);
    Assert.Contains(@"C:\x\s.ps1", psi.Arguments);
}
[Fact] public void ReadProgress_ParsesSample()
{
    var dir = Directory.CreateTempSubdirectory().FullName;
    var p = Path.Combine(dir, "progress.json");
    File.WriteAllText(p, """{"phase":"listen","elapsedSec":12.4,"packets":7,"leases":2,"message":"等待…"}""");
    var pr = DhcpProgressReader.Read(p)!;
    Assert.Equal("listen", pr.Phase); Assert.Equal(7, pr.Packets); Assert.Equal(2, pr.Leases);
    Assert.Null(DhcpProgressReader.Read(Path.Combine(dir, "missing.json")));
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~ElevatedScriptRunner|FullyQualifiedName~DhcpProgressReader"`
Expected: 编译失败。

- [ ] **Step 3: 实现执行器、进度读取与接口**

`ElevatedScriptRunner.BuildStartInfo` 复制 `LocalIpElevation.BuildElevatedStartInfo` 的形式（`FileName="powershell.exe"`、`Arguments="-NoProfile -ExecutionPolicy Bypass -File \"<script>\" <args...>"`、`Verb="runas"`、`UseShellExecute=true`、`CreateNoWindow=true`）。`Run`：`IsAdministrator()`（复用 `LocalIpElevation.IsAdministrator`）→ `ProcessRunner` 直跑并读 `resultPath`；否则 `Process.Start` + `WaitForExit(grace)`，catch `Win32Exception` 1223 → `Cancelled`；超时写 `stopFile` 并再等，超时置 `TimedOut`。`DhcpProgressReader` 用 `System.Text.Json` 解析，任何异常返回 null。`IDhcpDiscoverService` 放 **Core 项目**（仅接口定义，无 WPF 依赖）。

- [ ] **Step 4: 运行测试确认通过**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~ElevatedScriptRunner|FullyQualifiedName~DhcpProgressReader"`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core shared/gui/ServerTools.Gui.Core.Tests
git commit -m "feat: 新增共享提权执行器/进度读取与 IDhcpDiscoverService"
```

---

### Task 9: 共享 WPF 弹窗 DhcpDiscoverDialog + 选项 + 多选模型

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/DhcpSelectionModel.cs`（多选候选行，纯逻辑可测）
- Create: `shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialogOptions.cs`
- Create: `shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialog.xaml`
- Create: `shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialog.xaml.cs`
- Test: `shared/gui/ServerTools.Gui.Core.Tests/DhcpSelectionModelTests.cs`

**Interfaces:**
- Consumes: Task 7 的模型、Task 8 的 `IDhcpDiscoverService`/`DhcpProgress`、现有 `LocalIpConfig.ReadAdapters()`（网卡下拉）、`ScanRangeDialog` 的呈现口径。
- Produces（Task 10/11/15/16 依赖）：
  - `public sealed class SelectableCandidateRow { string Ip, Port, StateText, Brand, Product, Serial, SourceText; bool CanSelect; bool IsSelected; }` + `DhcpSelectionModel.SelectedHosts(IEnumerable<SelectableCandidateRow> rows) -> IReadOnlyList<string>`（返回勾选且 `CanSelect` 的 IP，去重）。
  - `public sealed record DhcpDiscoverDialogOptions { required IDhcpDiscoverService Service; required string User; string? Password; bool ShowPasswordBox; IReadOnlyList<DhcpReservation> Reservations = []; string ReservationsPath = ""; bool EnableBatchButtons; bool EnableAddToHostsCsv; Action<IReadOnlyList<DiscoverCandidate>, IReadOnlyList<DhcpLease>>? OnAddToHostsCsv; }`
  - `public static DhcpDiscoverDialog Show(Window owner, DhcpDiscoverDialogOptions options)`（模态，**永不返回 null**；关闭后读实例属性）；实例结果属性 `string? SelectedHost`（单选「选中该主机」，未选为 null）、`IReadOnlyList<string> SelectedHosts`（多选勾选 IP，去重保序）、`DhcpDiscoverOutcome? Outcome`（最近一次发现结果，取消/失败为 null）、`bool NetworkNotRestored`（`network.restored==false` 时 true）。
  - 弹窗公开结果：`string? SelectedHost`、`IReadOnlyList<DiscoverCandidate> SelectedCandidates`、`IReadOnlyList<DhcpLease> SelectedLeases`、`IReadOnlyList<DiscoverCandidate> AllCandidates`。

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public void SelectedHosts_ReturnsCheckedSelectableDistinct()
{
    var rows = new []
    {
        new SelectableCandidateRow { Ip="10.0.0.12", CanSelect=true, IsSelected=true },
        new SelectableCandidateRow { Ip="10.0.0.12", CanSelect=true, IsSelected=true },
        new SelectableCandidateRow { Ip="10.0.0.13", CanSelect=false, IsSelected=true },
        new SelectableCandidateRow { Ip="10.0.0.14", CanSelect=true, IsSelected=false },
    };
    Assert.Equal(new[]{"10.0.0.12"}, DhcpSelectionModel.SelectedHosts(rows));
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~DhcpSelectionModel"`
Expected: 编译失败。

- [ ] **Step 3: 实现多选模型与选项**

`DhcpSelectionModel.SelectedHosts`：过滤 `CanSelect && IsSelected`，取 `Ip` 去重（保序）。`DhcpDiscoverDialogOptions` 按 Interfaces 定义。

- [ ] **Step 4: 实现弹窗 XAML/代码后置**

按 §8.1：网卡下拉（`LocalIpConfig.ReadAdapters()` 过滤以太网、已连接优先）、池起/止、掩码（默认 24）、超时（30/60/120/180）、「分配成功即停止」勾选（默认勾选）、高级「仅回应含关键字的主机」（默认关）、安全确认勾选（未勾选禁用「开始」并显示原因）；进度区（计时/阶段/包数/租约列表，500ms 轮询 `IProgress<DhcpProgress>` 或 `DhcpProgressReader`）；结果候选表（多选 `SelectableCandidateRow`）；底部「选中该主机」；`EnableBatchButtons` 时显示「批量下发 BIOS / FRU」；`EnableAddToHostsCsv` 时显示「多选加入 hosts.csv」（点击调 `OnAddToHostsCsv`）；「固定分配」区（MAC/IP 增删、可从租约行「固定该 MAC 为…」，持久化走 `DhcpReservationStore` 到 `ReservationsPath`）；结束时成功/0 租约/`network.restored=false` 三种提示（后者红字 + 「清理残留」按钮调 `Service.CleanupAsync`）。「停止」写 `<OutDir>\stop.flag`。

- [ ] **Step 5: 构建共享 WPF 工程确认编译通过**

Run: `dotnet build shared\gui\ServerTools.Gui.Wpf\ServerTools.Gui.Wpf.csproj`
Expected: 构建成功，0 错误。

- [ ] **Step 6: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core shared/gui/ServerTools.Gui.Core.Tests shared/gui/ServerTools.Gui.Wpf
git commit -m "feat: 新增共享 DHCP 发现弹窗/选项/多选模型"
```

---

### Task 10: FRU 壳集成（共享 ConnectionPanel「DHCP 发现」入口 + FruDhcpDiscoverService）

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/IElevatedScriptRunner.cs`
- Create: `h3c-bios-config/gui/src/H3CFruGui.Core/FruDhcpDiscoverService.cs`（放 **Core** 工程：测试工程 `H3CFruGui.Tests` 为 `net8.0`，只引用 `H3CFruGui.Core`）
- Modify: `shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml`（`L24-26` 的 `ScanBmcBtn` 之后新增 `DhcpDiscoverBtn`）、`ConnectionPanel.xaml.cs`（`L38` `ScanRequested` 之后新增 `DhcpDiscoverRequested` 事件与 `DhcpDiscover_Click`）
- Modify: `h3c-bios-config/gui/src/H3CFruGui/LoginWindow.xaml.cs`（构造期订阅 + 新增 `DhcpDiscover()` 方法）
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/FruDhcpDiscoverServiceTests.cs`

**Interfaces:**
- Consumes: Task 7 `DhcpDiscoverRequest` / `DhcpArgsBuilder.Build` / `DhcpOutcomeParser.Parse` / `DhcpReservationStore`；Task 8 `ElevatedRunResult` / `ElevatedScriptRunner.Run` / `IDhcpDiscoverService`；Task 9 `DhcpDiscoverDialog.Show`；现有 `ScriptPaths`（`H3CFruGui.Core`）。
- Produces:
  - `public interface IElevatedScriptRunner { ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath, TimeSpan grace, string? stopFile, CancellationToken ct); }` 与 `public sealed class DefaultElevatedScriptRunner : IElevatedScriptRunner`（`Run` 直接转发 `ElevatedScriptRunner.Run`）。
  - `public sealed class FruDhcpDiscoverService : IDhcpDiscoverService`（构造 `FruDhcpDiscoverService(string scriptsDir, IElevatedScriptRunner? runner = null)`；`ScriptPath = Path.Combine(scriptsDir, "discovery", "Invoke-HdmDhcpDiscovery.ps1")`）。
  - `ConnectionPanel.DhcpDiscoverRequested`（`event EventHandler?`）。

- [ ] **Step 1: 写失败测试**

```csharp
// FruDhcpDiscoverServiceTests.cs
public class FruDhcpDiscoverServiceTests
{
    private sealed class FakeRunner : IElevatedScriptRunner
    {
        public string? Script; public IReadOnlyList<string> Args = Array.Empty<string>();
        public string? StopFile; public ElevatedRunResult Next =
            new(true, false, false, 0, "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
                "\"candidates\":[{\"ip\":\"10.0.0.12\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
                "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}");
        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        { Script = scriptPath; Args = args; StopFile = stopFile; return Next; }
    }

    [Fact]
    public async Task DiscoverAsync_UsesDiscoveryScript_AndParsesCandidate()
    {
        var fake = new FakeRunner();
        var svc = new FruDhcpDiscoverService(@"C:\x\scripts", fake);
        var req = new DhcpDiscoverRequest(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false, "admin", "pw",
            Array.Empty<string>(), Array.Empty<DhcpReservation>());

        var outcome = await svc.DiscoverAsync(req, null, CancellationToken.None);

        Assert.EndsWith(Path.Combine("discovery", "Invoke-HdmDhcpDiscovery.ps1"), fake.Script);
        Assert.Contains("-LibDir", fake.Args);
        Assert.Contains("-StopFile", fake.Args);
        Assert.Contains("-StatePath", fake.Args);
        Assert.Equal("10.0.0.12", outcome!.Result.Candidates[0].Ip);
    }

    [Fact]
    public async Task DiscoverAsync_UacCancelled_ReturnsNull()
    {
        var fake = new FakeRunner { Next = new(false, true, false, 0, null) };
        var svc = new FruDhcpDiscoverService(@"C:\x\scripts", fake);
        var req = new DhcpDiscoverRequest(1, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false, "admin", "pw",
            Array.Empty<string>(), Array.Empty<DhcpReservation>());

        Assert.Null(await svc.DiscoverAsync(req, null, CancellationToken.None));
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test h3c-bios-config\gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj --filter "FullyQualifiedName~FruDhcpDiscoverService"`
Expected: 编译失败（类型 `IElevatedScriptRunner` / `FruDhcpDiscoverService` 未定义）。

- [ ] **Step 3: 实现 `IElevatedScriptRunner` 与 `FruDhcpDiscoverService`**

`IElevatedScriptRunner.cs` 按 Interfaces 定义接口与 `DefaultElevatedScriptRunner`。`FruDhcpDiscoverService.DiscoverAsync`：
- `outDir = Path.Combine(Path.GetTempPath(), "hdm-dhcp-" + Guid.NewGuid().ToString("N"))`；`Directory.CreateDirectory(outDir)`。
- `stopFile = Path.Combine(outDir, "stop.flag")`；`statePath = Path.Combine(outDir, "dhcp-state.json")`；`resultPath = Path.Combine(outDir, "result.json")`。
- `args = DhcpArgsBuilder.Build(request, outDir, stopFile, statePath, reservationsFile: null, libDir: _scriptsDir)`。
- `var r = _runner.Run(ScriptPath, args, resultPath, TimeSpan.FromSeconds(15), stopFile, ct)`。
- `if (r.Cancelled) { return null; }`；否则 `return DhcpOutcomeParser.Parse(r.ResultJson, statePath);`（`TimedOut` 且无 result 时同样返回 null）。
- `ScriptPath` 属性返回构造时拼接的绝对路径。

- [ ] **Step 4: 在共享 ConnectionPanel 加「DHCP 发现」按钮与事件**

`ConnectionPanel.xaml`：在 `ScanBmcBtn` 之后插入
```xml
<Button x:Name="DhcpDiscoverBtn" Content="DHCP 发现" Click="DhcpDiscover_Click"
        Style="{StaticResource ButtonPrimary}" Margin="6,0,0,0"/>
```
（样式名沿用该文件既有「扫描 BMC」按钮所用样式；若不同则复制其 `Style`。）`ConnectionPanel.xaml.cs`：紧邻 `ScanRequested` 声明 `public event EventHandler? DhcpDiscoverRequested;`，并加 `private void DhcpDiscover_Click(object sender, RoutedEventArgs e) => DhcpDiscoverRequested?.Invoke(this, EventArgs.Empty);`。

- [ ] **Step 5: 在 FRU 登录页接线**

`LoginWindow.xaml.cs`：在既有 `Conn.ScanRequested += ...`（`L75`）附近订阅 `Conn.DhcpDiscoverRequested += (_, _) => DhcpDiscover();`，并新增字段 `private readonly IDhcpDiscoverService _dhcpService = new FruDhcpDiscoverService(Path.GetDirectoryName(ScriptPaths.FruScript)!);` 与方法：
```csharp
private void DhcpDiscover()
{
    var resPath = DhcpReservationStore.DefaultPath();
    var options = new DhcpDiscoverDialogOptions
    {
        Service = _dhcpService, User = Conn.UserName, Password = Conn.Password, ShowPasswordBox = true,
        Reservations = DhcpReservationStore.Load(resPath), ReservationsPath = resPath,
        EnableBatchButtons = true, EnableAddToHostsCsv = false,
    };
    var dlg = DhcpDiscoverDialog.Show(this, options);
    if (!string.IsNullOrWhiteSpace(dlg.SelectedHost)) { Conn.HostText = dlg.SelectedHost!; }
    if (dlg.NetworkNotRestored) { /* 复用现有日志/提示通道，红字提示「临时网络配置未还原，请点清理残留」 */ }
}
```

- [ ] **Step 6: 跑测试与构建**

Run: `dotnet test h3c-bios-config\gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj --filter "FullyQualifiedName~FruDhcpDiscoverService"`
Expected: PASS。
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target all -Test`
Expected: 全部通过（本任务动了共享 Core/WPF，必须回归三 GUI）。

- [ ] **Step 7: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core/IElevatedScriptRunner.cs shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml.cs h3c-bios-config/gui/src/H3CFruGui.Core/FruDhcpDiscoverService.cs h3c-bios-config/gui/src/H3CFruGui/LoginWindow.xaml.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/FruDhcpDiscoverServiceTests.cs
git commit -m "feat: FRU 登录页接入 DHCP 发现入口与提权服务"
```

---

### Task 11: Config 壳集成（登录页 + 主窗口「DHCP 发现」入口 + ConfigDhcpDiscoverService）

**Files:**
- Create: `h3c-bios-config/gui/src/H3CConfigGui.Core/ConfigDhcpDiscoverService.cs`（放 **Core** 工程，理由同 Task 10）
- Modify: `h3c-bios-config/gui/src/H3CConfigGui/LoginWindow.xaml.cs`（`L40` 订阅附近新增 `DhcpDiscover` 订阅与方法）
- Modify: `h3c-bios-config/gui/src/H3CConfigGui/ConfigWindow.xaml`（`L105` `RescanBtn` 旁新增 `DhcpDiscoverBtn`）、`ConfigWindow.xaml.cs`（`Rescan_Click` `L456` 之后新增 `DhcpDiscover_Click`/`DhcpDiscover()`）
- Test: `h3c-bios-config/gui/tests/H3CConfigGui.Tests/ConfigDhcpDiscoverServiceTests.cs`

**Interfaces:**
- Consumes: Task 10 的 `IElevatedScriptRunner` / `DefaultElevatedScriptRunner`；Task 7 `DhcpDiscoverRequest` / `DhcpArgsBuilder.Build` / `DhcpOutcomeParser.Parse` / `DhcpReservationStore`；Task 8 `IDhcpDiscoverService`；Task 9 `DhcpDiscoverDialog.Show`；现 `ScriptPaths`（`H3CConfigGui.Core`）。
- Produces: `public sealed class ConfigDhcpDiscoverService : IDhcpDiscoverService`（构造 `ConfigDhcpDiscoverService(string scriptsDir, IElevatedScriptRunner? runner = null)`，`ScriptPath` 同 Task 10 规则）。

- [ ] **Step 1: 写失败测试**

```csharp
// ConfigDhcpDiscoverServiceTests.cs（复制 Task 10 的 FakeRunner 结构）
[Fact]
public async Task DiscoverAsync_UsesDiscoveryScript_AndParsesCandidate()
{
    var fake = new FakeRunner();
    var svc = new ConfigDhcpDiscoverService(@"C:\x\scripts", fake);
    var req = new DhcpDiscoverRequest(1, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false, "admin", null,
        Array.Empty<string>(), Array.Empty<DhcpReservation>());

    var outcome = await svc.DiscoverAsync(req, null, CancellationToken.None);

    Assert.EndsWith(Path.Combine("discovery", "Invoke-HdmDhcpDiscovery.ps1"), fake.Script);
    Assert.Contains("-StatePath", fake.Args);
    Assert.Equal("10.0.0.12", outcome!.Result.Candidates[0].Ip);
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test h3c-bios-config\gui\tests\H3CConfigGui.Tests\H3CConfigGui.Tests.csproj --filter "FullyQualifiedName~ConfigDhcpDiscoverService"`
Expected: 编译失败（`ConfigDhcpDiscoverService` 未定义）。

- [ ] **Step 3: 实现 `ConfigDhcpDiscoverService`**

与 Task 10 的 `FruDhcpDiscoverService` 同构（直接复用 Task 10 的 `DhcpArgsBuilder`/`DhcpOutcomeParser` 逻辑）；差异仅类名与命名空间。**口令不落 GUI 参数时**（Config 走会话缓存）：直接透传 `request.Password`（可为 null），不做其它处理。

- [ ] **Step 4: 登录页接线（不显示口令框）**

`LoginWindow.xaml.cs`：在既有 `Conn.ScanRequested += ...`（`L40`）附近订阅 `Conn.DhcpDiscoverRequested += (_, _) => DhcpDiscover();`；新增字段 `private readonly IDhcpDiscoverService _dhcpService = new ConfigDhcpDiscoverService(Path.GetDirectoryName(ScriptPaths.ConfigScript)!);`（沿用 Config 现有取脚本目录的方式）。`DhcpDiscover()` 与 Task 10 相同，但 `ShowPasswordBox = false`、`EnableBatchButtons = true`、`EnableAddToHostsCsv = false`；回填 `Conn.HostText = dlg.SelectedHost`（与现有扫描一致）。

- [ ] **Step 5: 主窗口入口接线**

`ConfigWindow.xaml`：在 `RescanBtn` 之后插入 `<Button x:Name="DhcpDiscoverBtn" Content="DHCP 发现" Click="DhcpDiscover_Click" .../>`（样式复制 `RescanBtn`）。`ConfigWindow.xaml.cs` 新增：
```csharp
private void DhcpDiscover_Click(object sender, RoutedEventArgs e) => DhcpDiscover();

private void DhcpDiscover()
{
    var resPath = DhcpReservationStore.DefaultPath();
    var options = new DhcpDiscoverDialogOptions
    {
        Service = new ConfigDhcpDiscoverService(Path.GetDirectoryName(ScriptPaths.ConfigScript)!),
        User = /* 当前会话账号，沿用 Rescan_Click 取值方式 */, Password = /* 会话缓存口令 */, ShowPasswordBox = false,
        Reservations = DhcpReservationStore.Load(resPath), ReservationsPath = resPath,
        EnableBatchButtons = true, EnableAddToHostsCsv = false,
    };
    var dlg = DhcpDiscoverDialog.Show(this, options);
    if (!string.IsNullOrWhiteSpace(dlg.SelectedHost)) { /* 复用 Rescan_Click 的候选回填路径，把 SelectedBase 换成 dlg.SelectedHost */ }
}
```

- [ ] **Step 6: 跑测试与回归**

Run: `dotnet test h3c-bios-config\gui\tests\H3CConfigGui.Tests\H3CConfigGui.Tests.csproj --filter "FullyQualifiedName~ConfigDhcpDiscoverService"`
Expected: PASS。
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target all -Test`
Expected: 全部通过。

- [ ] **Step 7: Commit**

```bash
git add h3c-bios-config/gui/src/H3CConfigGui.Core/ConfigDhcpDiscoverService.cs h3c-bios-config/gui/src/H3CConfigGui/LoginWindow.xaml.cs h3c-bios-config/gui/src/H3CConfigGui/ConfigWindow.xaml h3c-bios-config/gui/src/H3CConfigGui/ConfigWindow.xaml.cs h3c-bios-config/gui/tests/H3CConfigGui.Tests/ConfigDhcpDiscoverServiceTests.cs
git commit -m "feat: BIOS Config 登录页与主窗口接入 DHCP 发现入口"
```

---

### Task 12: Core 批量模型 + `BatchMutationRunner` + `IBatchMutationService`

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/BatchMutationModels.cs`
- Create: `shared/gui/ServerTools.Gui.Core/BatchMutationRunner.cs`
- Create: `shared/gui/ServerTools.Gui.Core/IBatchMutationService.cs`
- Test: `shared/gui/ServerTools.Gui.Core.Tests/BatchMutationRunnerTests.cs`

**Interfaces:**
- Consumes: 无（纯新增）。
- Produces（后续 Task 16 依赖）：
  - `public sealed record BatchMutationRequest(IReadOnlyList<string> Hosts, string Kind, string User, string? Password, string? ConfigPath, string? FruSet, int? DeviceId = null)`（`Kind` 取值 `"bios"` / `"fru"`；`DeviceId` 仅 FRU 批量使用，为空时按 `1` 处理）。
  - `public sealed record BatchHostResult(string Host, bool Ok, string Reason)`。
  - `public sealed record BatchHostProgress(string Host, int Index, int Total, string Phase)`（`Index` 从 1 起）。
  - `public sealed record BatchOutcome(IReadOnlyList<BatchHostResult> Results, int Ok, int Failed, double ElapsedSec)`。
  - `BatchMutationRunner.RunAsync(IReadOnlyList<string> hosts, Func<string, CancellationToken, Task<BatchHostResult>> perHost, IProgress<BatchHostProgress>? progress, CancellationToken ct) -> Task<BatchOutcome>`（**串行**、**继续错误**：单台异常归一为 `Ok=false` 并继续下一台）。
  - `public interface IBatchMutationService { Task<BatchOutcome> ApplyAsync(BatchMutationRequest request, IProgress<BatchHostProgress>? progress, CancellationToken ct); }`（**Core 项目**：只依赖 Core 的 `BatchMutationRequest`/`BatchOutcome`/`BatchHostProgress`；各壳实现放各自 **Core** 工程以便单测）。

- [ ] **Step 1: 写失败测试**

```csharp
// BatchMutationRunnerTests.cs
private sealed class CollectingProgress : IProgress<BatchHostProgress>
{
    public List<BatchHostProgress> Items { get; } = new();
    public void Report(BatchHostProgress value) => Items.Add(value);
}

[Fact]
public async Task RunAsync_Serial_ContinuesOnError_AndAggregates()
{
    var calls = new List<string>();
    var prog = new CollectingProgress();
    var runner = new BatchMutationRunner();

    var outcome = await runner.RunAsync(
        new[] { "10.0.0.12", "10.0.0.13", "10.0.0.14" },
        (h, ct) =>
        {
            calls.Add(h);
            return Task.FromResult(new BatchHostResult(h, h != "10.0.0.13", h == "10.0.0.13" ? "exit 1" : ""));
        },
        prog, CancellationToken.None);

    Assert.Equal(new[] { "10.0.0.12", "10.0.0.13", "10.0.0.14" }, calls); // 串行且继续
    Assert.Equal(2, outcome.Ok);
    Assert.Equal(1, outcome.Failed);
    Assert.Equal(3, outcome.Results.Count);
    Assert.Equal("10.0.0.13", outcome.Results[1].Host);
    Assert.False(outcome.Results[1].Ok);
    // 每台至少一条进度，Index 从 1 起且单调
    Assert.Contains(prog.Items, p => p.Index == 1 && p.Total == 3 && p.Host == "10.0.0.12");
    Assert.Contains(prog.Items, p => p.Index == 3 && p.Total == 3 && p.Host == "10.0.0.14");
}

[Fact]
public async Task RunAsync_PerHostThrows_NormalizedToFailed()
{
    var runner = new BatchMutationRunner();
    var outcome = await runner.RunAsync(
        new[] { "10.0.0.12" },
        (h, ct) => throw new InvalidOperationException("boom"),
        null, CancellationToken.None);

    Assert.Equal(0, outcome.Ok);
    Assert.Equal(1, outcome.Failed);
    Assert.Contains("boom", outcome.Results[0].Reason);
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~BatchMutationRunner"`
Expected: 编译失败（类型未定义）。

- [ ] **Step 3: 实现 `BatchMutationModels.cs` 与 `BatchMutationRunner.cs`**

四个 record 按 Produces 定义（`{ get; init; }`）。`RunAsync`：`Stopwatch.StartNew()`；`for i in 0..hosts.Count`：`progress?.Report(new(hosts[i], i+1, hosts.Count, "start"))`；`try { r = await perHost(hosts[i], ct) } catch (Exception ex) { r = new(hosts[i], false, ex.Message) }`；`results.Add(r)`；`progress?.Report(new(hosts[i], i+1, hosts.Count, "done"))`；取消时 `ct.ThrowIfCancellationRequested()` 于每台开始前检查。聚合 `Ok`/`Failed`，`ElapsedSec = sw.Elapsed.TotalSeconds`。

- [ ] **Step 4: 实现 `IBatchMutationService.cs`**

按 Produces 定义接口（`ServerTools.Gui.Core` 命名空间）。

- [ ] **Step 5: 跑测试**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~BatchMutationRunner"`
Expected: PASS。

- [ ] **Step 6: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core/BatchMutationModels.cs shared/gui/ServerTools.Gui.Core/BatchMutationRunner.cs shared/gui/ServerTools.Gui.Core/IBatchMutationService.cs shared/gui/ServerTools.Gui.Core.Tests/BatchMutationRunnerTests.cs
git commit -m "feat: 新增共享批量变更模型、串行编排器与批量服务接口"
```

---

### Task 13: 共享批量编排脚本 `Invoke-HdmBatchApply.ps1` + 物化映射 + 脚本测试

**Files:**
- Create: `shared/powershell/batch/Invoke-HdmBatchApply.ps1`
- Modify: `build/SharedSync.Map.ps1`（`$SharedSync_SingleFileMap` 追加 2 条 `batch\Invoke-HdmBatchApply.ps1`）、`build/Sync-Shared.ps1`（头部物化映射注释）
- Create: `h3c-bios-config/tests/test-batch-apply.ps1`
- Modify: `h3c-bios-config/tests/run-all.ps1`（`L23-63` 注册新测试）

**Interfaces:**
- Consumes: 物化后的 `H3C-Config.ps1` / `H3C-FRU.ps1` / `H3C-Bios-Snapshot.ps1`（Task 1，**子进程**调用，非 dot-source）；`tests/test-helpers.ps1` 的 `Assert-Equal`。
- Produces: `shared/powershell/batch/Invoke-HdmBatchApply.ps1`（参数契约见下），物化到 `h3c-bios-config/scripts/batch/` 与 `aoto-dev-ops/components/HdmBatch/`；产物 `<OutDir>\result.json`、`<OutDir>\progress.json`（均 UTF-8 无 BOM）。后续 Task 14（aoto CLI）依赖此脚本与其结果契约。

**脚本参数（`param()` 全非 Mandatory，校验阶段强制）**
| 参数 | 类型 | 说明 |
| --- | --- | --- |
| `-Kind` | string | `bios` \| `fru`（必填） |
| `-Hosts` | string | hosts 文件绝对路径：JSON 数组 `["10.0.0.12",...]` 或每行一个 IP（必填） |
| `-ConfigPath` | string | `Kind=bios` 必填，BIOS 配置 JSON 绝对路径 |
| `-FruSet` | string | `Kind=fru` 必填，`key=value` 逗号分隔 |
| `-User` | string | 必填 |
| `-Pass` | string | 与 `-PasswordFile` 二选一 |
| `-PasswordFile` | string | 同上 |
| `-OutDir` | string | 必填，绝对路径 |
| `-ScriptsDir` | string | 必填，绝对路径（含三个单机脚本的目录） |
| `-TimeoutSec` | int | 单台子进程超时，默认 `900` |
| `-StopOnError` | switch | 首台失败即停 |
| `-Json` | switch | 打印聚合 JSON 到 stdout |

**结果契约（`result.json`，UTF-8 无 BOM）**
```json
{"command":"bios-apply","kind":"bios","total":2,"ok":1,"failed":1,
 "results":[{"host":"10.0.0.12","ok":true,"reason":""},{"host":"10.0.0.13","ok":false,"reason":"exit 1"}],
 "warnings":[]}
```
`command` = `Kind=bios` → `"bios-apply"`，`Kind=fru` → `"fru-set"`。**退出码**：0=全成功、1=存在失败、2=参数/环境错误。

> **与 spec §14.3 的差异（已记录的简化，实施后同步 spec）**：本计划把该编排脚本的参数名与结果字段做了收敛，与 spec §14.3 文本不完全一致：①`-Action BiosApply|FruSet` → `-Kind bios|fru`；②主机来源三选一（`-Hosts <ip[]>` / `-Plan` / `-HostsCsv`）→ 单一 `-Hosts <file>`（由 aoto 层把 `plan.json` 转成 hosts 文件）；③`-FruJsonFile` → 内联 `-FruSet "k=v,..."`（编排脚本内部再落临时 JSON 传给 `H3C-FRU.ps1 -JsonFile`）；④结果字段取最小集 `host/ok/reason`（去掉 `rows/backupPath/server/written/skippedAssetTag`，GUI 只需成败）。经审视，上述收敛不改变 spec 的对外行为意图（串行、逐台复用单机脚本、仅 BIOS 行、退出码 0/1/2 语义），但**spec §14.3 需在实施完成后回写对齐**。

- [ ] **Step 1: 写失败测试（stub 子脚本驱动）**

`test-batch-apply.ps1`：
```powershell
. "$PSScriptRoot\test-helpers.ps1"
$script = Join-Path $PSScriptRoot '..\scripts\batch\Invoke-HdmBatchApply.ps1'
$tmp = Join-Path $env:TEMP ("hdm-batch-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null

# stub 单机脚本：读 -OutDir 写 result.json，按 HDM_STUB_FAIL 决定退出码
$stub = Join-Path $tmp 'stub.ps1'
@'
param([Parameter(ValueFromRemainingArguments=$true)]$Rest)
$out=$null; for($i=0;$i -lt $Rest.Count;$i++){ if($Rest[$i] -eq '-OutDir'){$out=$Rest[$i+1]} }
New-Item -ItemType Directory -Force $out | Out-Null
$fail = $env:HDM_STUB_FAIL -and ($env:HDM_STUB_FAIL -split ',' -contains ($Rest -join ' '))
'{"success":true}' | Set-Content -Path (Join-Path $out 'result.json') -Encoding UTF8
if ($fail) { exit 1 } else { exit 0 }
'@ | Set-Content -Path $stub -Encoding UTF8

$hosts = Join-Path $tmp 'hosts.json'
'["10.0.0.12","10.0.0.13"]' | Set-Content -Path $hosts -Encoding UTF8

# 1) 全成功
$env:HDM_STUB_FAIL = ''
& powershell -NoProfile -ExecutionPolicy Bypass -File $script -Kind fru -FruSet 'ProductName=X' `
    -Hosts $hosts -User admin -Pass pw -OutDir $tmp -ScriptsDir $tmp `  # 用 -FruScript 指向 stub（见下）
    ...
```

> 注：真实脚本调用的是 `<ScriptsDir>\H3C-FRU.ps1`。测试把 stub 复制为 `<tmp>\H3C-FRU.ps1`、`<tmp>\H3C-Bios-Snapshot.ps1`、`<tmp>\H3C-Config.ps1` 三份，并把 `-ScriptsDir $tmp`，从而在无 BMC 环境下驱动编排逻辑。断言：
> - 全成功：`$LASTEXITCODE -eq 0`；`result.json` 的 `.ok -eq 2`、`.failed -eq 0`、`.command -eq 'fru-set'`；`progress.json` 存在且 `.total -eq 2`。
> - 失败一台（`HDM_STUB_FAIL` 命中 `10.0.0.13` 的调用行）：`$LASTEXITCODE -eq 1`、`.ok -eq 1`、`.failed -eq 1`、`.results[1].ok -eq $false`。
> - 缺参：不传 `-Hosts` → `$LASTEXITCODE -eq 2` 且 stderr/日志含「Hosts」。
> - 护栏：`-Kind bios` + 含 `network` 行的 config → `$LASTEXITCODE -eq 2` 且含「network」；**不**启动任何子进程（用计数器文件断言）。
> - 无 BOM：`(Get-Content result.json -Encoding Byte -TotalCount 3) -join ',' -ne '239,187,191'`。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-batch-apply.ps1`
Expected: FAIL（`scripts\batch\Invoke-HdmBatchApply.ps1` 不存在 → 子进程 exit 2 / 断言失败）。

- [ ] **Step 3: 实现 `Invoke-HdmBatchApply.ps1`**

结构（顶层 `param()` → 函数区 → 主流程 `try/finally`）：
1. **参数校验**：`-Kind` ∈ {bios,fru}；`-Hosts`/`-OutDir`/`-ScriptsDir` 必须 `[System.IO.Path]::IsPathRooted($v)` 且存在/可建；`bios` 需 `-ConfigPath` 绝对存在；`fru` 需 `-FruSet`；`-Pass`/`-PasswordFile` 二选一。任一不满足 → 写 `result.json`（`failed=0`、`warnings` 记原因）后 `exit 2`。
2. `Read-BatchHosts($path)`：`Get-Content -Raw` 后 `ConvertFrom-Json`，失败则按行切分；去空、去重、保序。
3. `Test-BiosConfigSafe($configPath)`：解析 JSON，**拒绝** `network`/`protocol`/`accounts` 任一非空数组（打印含字段名的原因并 `exit 2`）；允许 `bios`。
4. `Write-JsonNoBom($path,$obj)`：`[System.IO.File]::WriteAllText($path,($obj|ConvertTo-Json -Depth 8),[System.Text.UTF8Encoding]::new($false))`。
5. `Write-ProgressFile(...)`：写 `<OutDir>\progress.json` 的 `index/total/host/phase/ok/failed`。
6. 逐台执行（**串行**）：
   - 写 progress `phase=start`。
   - `Kind=fru`：`& $FruScript -Action Set -JsonFile <临时 fru.json> -Base "https://$h" -User $User -Pass $Pass -Json -Yes -Force -OutDir "$OutDir\$h"`。
   - `Kind=bios`：先 `& $SnapshotScript -Action Snapshot -SnapshotPath "$OutDir\snap-$h.json" -Base "https://$h" -User $User -Pass $Pass -Json -Yes -OutDir "$OutDir\$h"`，成功后 `& $ConfigScript -Action Apply -ConfigPath $ConfigPath -BackupPath "$OutDir\snap-$h.json" -Base "https://$h" -User $User -Pass $Pass -Json -Yes -OutDir "$OutDir\$h"`。
   - **判定 `ok`**：以**子进程退出码**为准（`$LASTEXITCODE -eq 0`）。**不得**依赖子结果 JSON 的 `action` 字段——`H3C-FRU.ps1` 传 `-JsonFile` 时其 `result.json` 的 `action` 恒为 `Restore`（`H3C-FRU.ps1:269`）。`reason` = 失败时的 `exit <code>`。
   - 写 progress `phase=done` + 更新计数。
   - `-StopOnError` 且失败 → `break`。
7. `finally`：写 `result.json`；若 `-Json` 也 `Write-Output` 聚合 JSON。
8. 退出码：`failed -eq 0` → 0，否则 1。

- [ ] **Step 4: 新增物化映射**

在 `build/SharedSync.Map.ps1` 的 `$SharedSync_SingleFileMap` 追加：
```powershell
@{ Name = 'batch\Invoke-HdmBatchApply.ps1'; Label = 'h3c-bios-config/scripts/batch'; TargetRel = 'h3c-bios-config\scripts\batch\Invoke-HdmBatchApply.ps1' }
@{ Name = 'batch\Invoke-HdmBatchApply.ps1'; Label = 'aoto-dev-ops/components/HdmBatch'; TargetRel = 'aoto-dev-ops\components\HdmBatch\Invoke-HdmBatchApply.ps1' }
```
同步更新 `build/Sync-Shared.ps1` 头部物化映射注释。

- [ ] **Step 5: 物化 + 注册测试 + 通过**

修改 `h3c-bios-config/tests/run-all.ps1`：把 `test-batch-apply.ps1` 加入 `$script:testFiles`（归属 fast 组）。
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Test-SharedSync.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-batch-apply.ps1`
Expected: 三条均 exit 0。

- [ ] **Step 6: Commit**

```bash
git add shared/powershell/batch/Invoke-HdmBatchApply.ps1 build/SharedSync.Map.ps1 build/Sync-Shared.ps1 h3c-bios-config/scripts/batch aoto-dev-ops/components/HdmBatch h3c-bios-config/tests/test-batch-apply.ps1 h3c-bios-config/tests/run-all.ps1
git commit -m "feat: 新增共享批量 BIOS/FRU 编排脚本并纳入物化"
```

---

### Task 14: aoto CLI 新增 `bios-apply` / `fru-set`（脚本 + 参数白名单 + 客户端 + 解析 + 测试）

**Files:**
- Modify: `aoto-dev-ops/Batch-OSDeploy.ps1`（`L18` `$validCommands`、`L21` 报错文案、新增 `Invoke-BatchApplyCommand`、`L561-570` 分发 switch）
- Modify: `aoto-dev-ops/scripts/Bat-Common.ps1`（`L160` `$stringNames` 加 `ConfigPath`/`FruSet`、`L125-145` 帮助文案加两条）
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/CliArgBuilder.cs`（新增 `BuildBiosApply`/`BuildFruSet`）
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/BatchCliClient.cs`（新增 `BiosApplyAsync`/`FruSetAsync`）
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Parsing/BatchApplyParser.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Cli/CliArgBuilderBatchTests.cs`、`.../Parsing/BatchApplyParserTests.cs`、`aoto-dev-ops/tests/test-bios-apply-cli.ps1`

**Interfaces:**
- Consumes: Task 13 的 `components\HdmBatch\Invoke-HdmBatchApply.ps1` 及 `vendor\{H3C-Config.ps1,H3C-FRU.ps1,H3C-Bios-Snapshot.ps1}`（Task 1）；Task 12 的 `BatchHostResult`（`ServerTools.Gui.Core`）；现有 `PowerShellInvoker`（`-Pass` 经 `$env:AOTO_GUI_SECRET`）、`Import-BatVendorForRealRun`、`Require-CliValue`/`Get-CliValue`/`Test-CliSwitch`、`JsonResultParser.Parse<T>`、`CliValidationException`/`CliResultParseException`。
- Produces:
  - `CliArgBuilder.BuildBiosApply(string user, string plan, string configPath, string? outputDir = null) -> IReadOnlyList<string>`
  - `CliArgBuilder.BuildFruSet(string user, string plan, string fruSet, string? outputDir = null) -> IReadOnlyList<string>`
  - `BatchCliClient.BiosApplyAsync(string plan, string configPath, string? secret, ProcessRunnerOptions? options = null, CancellationToken ct = default, string? user = null, string? outputDir = null) -> Task<ProcessResult>`；`FruSetAsync(...)` 同形（`fruSet` 替 `configPath`）。
  - `public sealed record BatchApplyResult(string Command, string Kind, int Total, int Ok, int Failed, IReadOnlyList<BatchHostResult> Results)` + `BatchApplyParser.Parse(string? stdout) -> BatchApplyResult`（失败抛 `CliResultParseException`）。

- [ ] **Step 1: 写失败测试（C#）**

```csharp
[Fact]
public void BuildBiosApply_IncludesPlanConfigPathOutputDirJson()
{
    var args = new CliArgBuilder().BuildBiosApply("admin", @"C:\t\plan.json", @"C:\t\bios.json", @"C:\t\out");
    Assert.Equal(new[] { "-Plan", @"C:\t\plan.json", "-User", "admin", "-ConfigPath", @"C:\t\bios.json", "-OutputDir", @"C:\t\out", "-Json" }, args);
}

[Fact]
public void BuildFruSet_EmptyFruSet_Throws()
    => Assert.Throws<CliValidationException>(() => new CliArgBuilder().BuildFruSet("admin", @"C:\t\plan.json", "  ", null));

[Fact]
public void BuildBiosApply_RelativePlan_Throws()
    => Assert.Throws<CliValidationException>(() => new CliArgBuilder().BuildBiosApply("admin", "plan.json", @"C:\t\b.json", null));

[Fact]
public void Parse_ValidJson_ReturnsResult()
{
    var json = "{\"command\":\"fru-set\",\"kind\":\"fru\",\"total\":2,\"ok\":1,\"failed\":1," +
               "\"results\":[{\"host\":\"10.0.0.12\",\"ok\":true,\"reason\":\"\"},{\"host\":\"10.0.0.13\",\"ok\":false,\"reason\":\"exit 1\"}]}";
    var r = BatchApplyParser.Parse(json);
    Assert.Equal("fru-set", r.Command);
    Assert.Equal(1, r.Failed);
    Assert.Equal("10.0.0.13", r.Results[1].Host);
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test aoto-dev-ops\gui\tests\AotoDevOpsGui.Tests\AotoDevOpsGui.Tests.csproj --filter "FullyQualifiedName~Batch"`
Expected: 编译失败（`BuildBiosApply`/`BuildFruSet`/`BatchApplyParser` 未定义）。

- [ ] **Step 3: 实现 `CliArgBuilder` 两个方法与 `BatchApplyParser`**

`BuildBiosApply`：`["-Plan", RequireAbsolutePath(plan),"-User", user,"-ConfigPath", RequireAbsolutePath(configPath)]`，`outputDir` 非空则追加 `["-OutputDir", RequireAbsolutePath(outputDir)]`，末加 `"-Json"`。`BuildFruSet` 同形但校验 `fruSet` 非空白并以 `"-FruSet", fruSet` 传出。`BatchApplyParser.Parse`：`JsonResultParser.Parse<BatchApplyResult>(stdout)`（维持 aoto 既有「解析失败抛 `CliResultParseException`」口径）。

- [ ] **Step 4: 实现 `BatchCliClient` 两个方法**

`BiosApplyAsync`/`FruSetAsync` 走既有 `ExecuteAsync("bios-apply"|"fru-set", args, secret, newSecret: null, options, ct)`（`secret` 经 `PowerShellInvoker` 注入 `AOTO_GUI_SECRET`；退出码 2 → `CliCommandException`）。

- [ ] **Step 5: 脚本侧新增命令**

`Bat-Common.ps1`：`$stringNames` 追加 `'ConfigPath','FruSet'`；`Show-BatHelp` 增两行子命令与参数说明：
```
  bios-apply   批量下发 BIOS 设置项（-Plan -User -ConfigPath [-OutputDir] [-Json]）
  fru-set      批量下发 FRU 字段（-Plan -User -FruSet "k=v,..." [-OutputDir] [-Json]）
```
`Batch-OSDeploy.ps1`：`$validCommands` 追加 `'bios-apply','fru-set'`；`L21` 文案追加 `/bios-apply/fru-set`；`switch` 增 `'bios-apply' { Invoke-BatchApplyCommand -Map $cli -Json $jsonMode -Mock $mockMode -Kind 'bios' }`、`'fru-set' { Invoke-BatchApplyCommand -Map $cli -Json $jsonMode -Mock $mockMode -Kind 'fru' }`。新增函数 `Invoke-BatchApplyCommand`：
- `param($Map,[bool]$Json,[bool]$Mock,[string]$Kind)`
- 读 `-Plan`（`Require-CliValue`）、`-User`、`-Pass`（`Get-CliValue`）、`-OutputDir`（默认 `<Plan 目录>\batch-apply`）。
- `$hosts` = `plan.hosts` 经 `Test-BatAllowedHost` 过滤后的非空 `ip` 列表。
- `Kind=bios`：`-ConfigPath` 必填；**护栏**：解析 config JSON，`network`/`protocol`/`accounts` 任一为非空数组即 `throw`（错误文案含字段名）；`Kind=fru`：`-FruSet` 必填。
- `Mock` 分支：每台 `Ok=$true`，聚合。非 Mock：`Import-BatVendorForRealRun`，把 hosts 写 `<OutputDir>\hosts.json`，调 `& powershell -NoProfile -ExecutionPolicy Bypass -File <root>\components\HdmBatch\Invoke-HdmBatchApply.ps1 -Kind $Kind -Hosts <hosts.json> -User $User -Pass $Pass -OutDir $OutputDir -ScriptsDir (<root>\vendor) [-ConfigPath] [-FruSet]`，随后读 `<OutputDir>\result.json`。
- `-Json` 时 `Write-CliJson`（键：`command`、`kind`、`total`、`ok`、`failed`、`results`）。
- `$script:CliExitCode = if ($result.Failed -gt 0) { 1 } else { 0 }`。

- [ ] **Step 6: 脚本级 mock 测试**

`aoto-dev-ops/tests/test-bios-apply-cli.ps1`（沿用该目录既有脚本测试风格）：`& powershell ... Batch-OSDeploy.ps1 -Command bios-apply -Plan <临时 plan.json> -User admin -ConfigPath <临时 bios.json> -Json -Mock`；断言 `$LASTEXITCODE -eq 0` 且 stdout JSON 的 `.command -eq 'bios-apply'`、`.ok -eq <hosts 数>`。再以含 `network` 行的 config 断言 `$LASTEXITCODE -eq 2` 且 stderr 含 `network`。

- [ ] **Step 7: 运行全部相关测试**

Run: `dotnet test aoto-dev-ops\gui\tests\AotoDevOpsGui.Tests\AotoDevOpsGui.Tests.csproj`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-bios-apply-cli.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test`
Expected: 全部通过。

- [ ] **Step 8: Commit**

```bash
git add aoto-dev-ops/Batch-OSDeploy.ps1 aoto-dev-ops/scripts/Bat-Common.ps1 aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/CliArgBuilder.cs aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/BatchCliClient.cs aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Parsing/BatchApplyParser.cs aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests aoto-dev-ops/tests/test-bios-apply-cli.ps1
git commit -m "feat: 批量装机 CLI 新增 bios-apply/fru-set 命令与客户端支持"
```

---

### Task 15: 批量装机壳接入「DHCP 发现」入口（DiscoverView + `AotoDhcpDiscoverService`）

**目标**：在批量装机的「发现」页工具栏新增「DHCP 发现」按钮；点击后用共享 `DhcpDiscoverDialog`（`EnableBatchButtons=false`、`EnableAddToHostsCsv=false`）直接提权调用本机材料化的 `components\HdmDiscovery\Invoke-HdmDhcpDiscovery.ps1`，把返回的候选（以及 `leases`）加入 `DiscoverView` 的候选行（多选），随后复用既有「加入 hosts.csv」流程写文件。**不**新增 `discover-dhcp` CLI 命令、**不**经 `Batch-OSDeploy.ps1`。

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Dhcp/AotoDhcpDiscoverService.cs`（放 **Core** 工程：`AotoDevOpsGui.Tests` 为 `net8.0-windows`，只引用 Core；接口 `IDhcpDiscoverService` 已在 Task 8 落到共享 Core）
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/DiscoverView.xaml`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/DiscoverView.xaml.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Dhcp/AotoDhcpDiscoverServiceTests.cs`

**Interfaces:**
- Consumes: Task 8 `IDhcpDiscoverService`；Task 10 `IElevatedScriptRunner` / `DefaultElevatedScriptRunner`；Task 7 `DhcpDiscoverRequest` / `DhcpArgsBuilder.Build(request, outDir, stopFile, statePath, reservationsFile, libDir)` / `DhcpOutcomeParser.Parse` / `DhcpReservationStore`；Task 9 `DhcpDiscoverDialog.Show` / `DhcpDiscoverDialogOptions`；既有 aoto `DiscoverRowBuilder.Build(DiscoverResult)` / `DiscoverRow` / `AppState`。
- Produces: `public sealed class AotoDhcpDiscoverService : ServerTools.Gui.Core.IDhcpDiscoverService`。
  - 构造：`AotoDhcpDiscoverService(string aotoRoot, IElevatedScriptRunner? runner = null)`。
  - `ScriptPath = Path.Combine(aotoRoot, "components", "HdmDiscovery", "Invoke-HdmDhcpDiscovery.ps1")`（材料化路径见本计划 File Structure / Task 1 的 `discovery\Invoke-HdmDhcpDiscovery.ps1` → `aoto-dev-ops/components/HdmDiscovery`）。
  - `LibDir = Path.Combine(aotoRoot, "vendor")`（`H3C-Redfish-Lib.ps1` 的 aoto 落点，见 `Import-BatVendorLib`）。
  - `StatePath = Path.Combine(Path.GetTempPath(), "aoto-hdm-dhcp-discover.state.json")`；`OutDir = Path.Combine(Path.GetTempPath(), "aoto-hdm-dhcp-discover")`；`StopFile = Path.Combine(Path.GetTempPath(), "aoto-hdm-dhcp-discover.stop")`。

- [ ] **Step 1: 写失败测试**

复制 Task 10 `FruDhcpDiscoverServiceTests` 的两个用例（FakeRunner 注入、写 `result.json`/`progress.json`、UAC 取消返回 null），仅把路径期望改为 aoto 形态：

```csharp
// AotoDhcpDiscoverServiceTests.cs —— 关键断言（FakeRunner 同 Task 10）
[Fact]
public async Task DiscoverAsync_UsesComponentAndVendorLibDir_And_ParsesCandidate()
{
    var root = CreateFakeAotoRoot();   // 建 <root>\components\HdmDiscovery\Invoke-HdmDhcpDiscovery.ps1 占位
    var fake = new FakeRunner(candidateIp: "10.0.0.12", exitCode: 0);
    var svc = new AotoDhcpDiscoverService(root, fake);

    var outcome = await svc.DiscoverAsync(new DhcpDiscoverRequest(user:"admin", password:"pwd"), progress: null, CancellationToken.None);

    Assert.EndsWith(Path.Combine("components", "HdmDiscovery", "Invoke-HdmDhcpDiscovery.ps1"), fake.ScriptPath);
    Assert.Contains("-LibDir", fake.Args);
    Assert.Equal(Path.Combine(root, "vendor"), fake.ArgValue("-LibDir"));
    Assert.Contains("-StopFile", fake.Args);
    Assert.Contains("-StatePath", fake.Args);
    Assert.Equal("10.0.0.12", outcome!.Result.Candidates[0].Ip);
}

[Fact]
public async Task DiscoverAsync_UacCancelled_ReturnsNull()
{
    var svc = new AotoDhcpDiscoverService(CreateFakeAotoRoot(), new FakeRunner(candidateIp: null, exitCode: UacCancelled));
    Assert.Null(await svc.DiscoverAsync(new DhcpDiscoverRequest(user:"admin", password:"pwd"), null, CancellationToken.None));
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test aoto-dev-ops\gui\tests\AotoDevOpsGui.Tests\AotoDevOpsGui.Tests.csproj --filter "FullyQualifiedName~AotoDhcpDiscoverService"`
Expected: 编译失败/用例失败（`AotoDhcpDiscoverService` 尚不存在）。

- [ ] **Step 3: 实现 `AotoDhcpDiscoverService`**

与 Task 10 的 `FruDhcpDiscoverService` **实现体一致**（同构：构造 args → `IElevatedScriptRunner.Run(ScriptPath, args, resultPath, grace, StopFile, ct)` → 读 `progress.json` 用 `DhcpProgressReader` 回报 → UAC 取消返回 null → 非 0 退出返回含错误的 `DhcpDiscoverOutcome` → 读 `result.json` 用 `DhcpOutcomeParser.Parse`），仅三处差异：

1. `ScriptPath`/`LibDir` 取 aoto 形态（见 Produces）。
2. `DhcpArgsBuilder.Build(request, OutDir, StopFile, StatePath, reservationsFile: null, libDir: LibDir)`。
3. 命名空间 `AotoDevOpsGui.Core.Dhcp`；`using ServerTools.Gui.Core;`。

- [ ] **Step 4: DiscoverView 接线**

在 `DiscoverView.xaml` 工具栏（`DiscoverButton` 之后）新增：

```xml
<Button x:Name="DhcpDiscoverButton" Content="DHCP 发现" Margin="6,0,0,0" Click="OnDhcpDiscoverClick" />
```

在 `DiscoverView.xaml.cs` 新增（`using System.IO;` / `using ServerTools.Gui.Core;` / `using ServerTools.Gui.Wpf;`）：

```csharp
private void OnDhcpDiscoverClick(object sender, RoutedEventArgs e)
{
    if (_state is null || _running) return;
    var cli = _state.Settings.CliPath;
    if (string.IsNullOrWhiteSpace(cli) || !File.Exists(cli))
    {
        Growl.Warning("请先在“连接”页完成环境检查（CLI 脚本不存在）。");
        return;
    }
    var user = (_state.Settings.BmcUserName ?? string.Empty).Trim();
    if (user.Length == 0) { Growl.Warning("请先在“连接”页填写 BMC 用户名。"); return; }

    var root = Path.GetDirectoryName(cli)!;
    var resPath = DhcpReservationStore.DefaultPath();
    var options = new DhcpDiscoverDialogOptions
    {
        Service = new AotoDhcpDiscoverService(root),
        User = user,
        Password = string.IsNullOrEmpty(_state.Secret) ? null : _state.Secret,
        ShowPasswordBox = true,
        EnableBatchButtons = false,
        EnableAddToHostsCsv = false,
        Reservations = DhcpReservationStore.Load(resPath),
        ReservationsPath = resPath,
    };

    var dlg = DhcpDiscoverDialog.Show(System.Windows.Window.GetWindow(this), options);
    if (dlg.NetworkNotRestored)
    {
        Growl.Warning("网络配置未完全恢复，请检查本机网络后再重试。");
    }
    AddDhcpDiscoverRows(dlg.Outcome);   // Outcome 为 null 时直接返回
}

private void AddDhcpDiscoverRows(DhcpDiscoverOutcome? outcome)
{
    if (outcome is null) return;
    _rows.Clear();
    foreach (var row in DiscoverRowBuilder.Build(outcome.Result)) { _rows.Add(row); }        // 候选行
    foreach (var lease in outcome.Leases)                                                        // 租约行（与候选一并展示、可多选）
    {
        if (_rows.Any(r => string.Equals(r.Ip, lease.Ip, StringComparison.OrdinalIgnoreCase))) continue;
        _rows.Add(new DiscoverRow(lease.Ip, brand: "", source: "dhcp", canSelect: true, isSelected: false));
    }
    StatusText.Text = $"DHCP 发现：{_rows.Count} 台（候选 {outcome.Result.Candidates.Count}，租约 {outcome.Leases.Count}）。";
}
```

说明：`DiscoverRow` 的构造参数以现有模型为准（`Ip`/`Brand`/`Source`/`CanSelect`/`IsSelected`）；若现有构造为对象初始化式，则改用等价的属性赋值。加入 hosts.csv 仍走既有 `OnAddToHostsClick`（多选 `SelectionMode="Extended"` 已支持）。

- [ ] **Step 5: 构建与测试**

Run: `dotnet test aoto-dev-ops\gui\tests\AotoDevOpsGui.Tests\AotoDevOpsGui.Tests.csproj`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test`
Expected: 全部通过；`AotoDevOpsGui`（net8.0-windows，引用共享 WPF）编译通过。

- [ ] **Step 6: Commit**

```bash
git add aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Dhcp/AotoDhcpDiscoverService.cs aoto-dev-ops/gui/src/AotoDevOpsGui/Views/DiscoverView.xaml aoto-dev-ops/gui/src/AotoDevOpsGui/Views/DiscoverView.xaml.cs aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Dhcp/AotoDhcpDiscoverServiceTests.cs
git commit -m "feat: 批量装机发现页接入 DHCP 发现入口"
```

---

### Task 16: 共享弹窗「批量执行」接缝（选项扩展 + `BatchRequestFactory` + 弹窗编排）

**目标**：给共享 `DhcpDiscoverDialog` 的「批量执行」区接上行为：按选中主机，对 BIOS/FRU 二选一，调用壳提供的 `IBatchMutationService` 串行下发，并展示进度与逐台结果。把「参数校验 + 请求组装」抽成 Core 纯逻辑 `BatchRequestFactory` 以便单测。

**Files:**
- Create: `shared/gui/ServerTools.Gui.Core/BatchRequestFactory.cs`
- Test: `shared/gui/ServerTools.Gui.Core.Tests/BatchRequestFactoryTests.cs`
- Modify: `shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialogOptions.cs`（新增 `IBatchMutationService? BatchService`、`string? DefaultBiosConfigPath`、`int? DefaultDeviceId`）
- Modify: `shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialog.xaml` + `.xaml.cs`（「批量执行」区行为）

**Interfaces:**
- Consumes: Task 12 `BatchMutationRequest` / `BatchHostProgress` / `BatchOutcome` / `IBatchMutationService`。
- Produces: `public static class BatchRequestFactory`：
  - `public const string Bios = "bios";` / `public const string Fru = "fru";`
  - `public static BatchMutationRequest Build(string kind, IReadOnlyList<string> hosts, string user, string? password, string? configPath, int? deviceId, string? fruSet)`。
  - 校验规则（不满足抛 `ArgumentException`）：`kind ∈ {bios, fru}`；`hosts` 去空白/去重后**非空**；`user` 非空；`kind==bios` → `configPath` 非空、为绝对路径且 `File.Exists`；`kind==fru` → `fruSet` 非空且每个逗号分隔项含 `=`。

- [ ] **Step 1: 写失败测试**

```csharp
// BatchRequestFactoryTests.cs
[Fact] public void Build_Bios_Ok() =>
    Assert.Equal("bios", BatchRequestFactory.Build("bios", new[]{"10.0.0.12",""}, "admin", "p", TempConfigJson(), null, null).Kind);

[Fact] public void Build_DedupsAndTrimsHosts()
{
    var req = BatchRequestFactory.Build("bios", new[]{" 10.0.0.12 ", "10.0.0.12", ""}, "admin", null, TempConfigJson(), null, null);
    Assert.Equal(new[]{"10.0.0.12"}, req.Hosts);
}

[Fact] public void Build_Bios_RequiresExistingConfig() =>
    Assert.Throws<ArgumentException>(() => BatchRequestFactory.Build("bios", new[]{"10.0.0.12"}, "admin", null, @"C:\nope.json", null, null));

[Fact] public void Build_Fru_RequiresKeyValueSet() =>
    Assert.Throws<ArgumentException>(() => BatchRequestFactory.Build("fru", new[]{"10.0.0.12"}, "admin", null, null, 1, "ProductNameOnlyNoEquals"));

[Fact] public void Build_UnknownKind_Throws() =>
    Assert.Throws<ArgumentException>(() => BatchRequestFactory.Build("nope", new[]{"10.0.0.12"}, "admin", null, null, null, null));
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~BatchRequestFactory"`

- [ ] **Step 3: 实现 `BatchRequestFactory`**（按 Produces 的校验规则；hosts 去重保持首次出现顺序）。

- [ ] **Step 4: 扩展 `DhcpDiscoverDialogOptions`**（追加三个属性，全部可空，默认 null，保持既有构造/用法不变）。

- [ ] **Step 5: 弹窗「批量执行」区行为**

在 `DhcpDiscoverDialog.xaml` 的「批量执行」区（`EnableBatchButtons` 为真时可见）放置：BIOS/FRU `RadioButton`；BIOS 分支一个只读文本框 + 「浏览…」按钮（`Microsoft.Win32.OpenFileDialog`，初值 `options.DefaultBiosConfigPath`）；FRU 分支一个 `k=v,...` 文本框 + `-DeviceId` 数字框（初值 `options.DefaultDeviceId`）；「批量下发」按钮 + 进度条 + 逐台结果 `ItemsControl`（`Host — 通过/失败(原因)`）。

在 `DhcpDiscoverDialog.xaml.cs` 接线「批量下发」：

```csharp
private async void OnBatchApplyClick(object sender, RoutedEventArgs e)
{
    if (_options.BatchService is null) { MessageBox.Show(this, "当前窗口未提供批量执行服务。"); return; }
    var hosts = SelectedHosts;                      // 已勾选主机
    if (hosts.Count == 0) { MessageBox.Show(this, "请先勾选至少一台主机。"); return; }
    BatchMutationRequest request;
    try
    {
        request = _options.BatchKind == BatchRequestFactory.Fru
            ? BatchRequestFactory.Build("fru", hosts, _options.User, _options.Password, null, DeviceIdOrNull(), FruSetText)
            : BatchRequestFactory.Build("bios", hosts, _options.User, _options.Password, BiosConfigPath, null, null);
    }
    catch (ArgumentException ex) { MessageBox.Show(this, ex.Message); return; }

    SetBatchBusy(true);
    var progress = new Progress<BatchHostProgress>(p =>
    {
        BatchProgress.Value = p.Total == 0 ? 0 : p.Index * 100.0 / p.Total;
        BatchStatus.Text = $"[{p.Index}/{p.Total}] {p.Host} {p.Phase}";
    });
    var outcome = await _options.BatchService.ApplyAsync(request, progress, CancellationToken.None);
    BatchResults.ItemsSource = outcome.Results.Select(r => $"{r.Host} — {(r.Ok ? "通过" : "失败：" + r.Reason)}").ToList();
    BatchStatus.Text = $"完成：{outcome.Ok} 成功 / {outcome.Failed} 失败，用时 {outcome.ElapsedSec:0.0}s。";
    SetBatchBusy(false);
}
```

`EnableBatchButtons == false` 时该区整段不可见（aoto 在 Task 15 已置 false；仅 FRU/Config 弹窗启用）。

- [ ] **Step 6: 构建与测试**

Run: `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj --filter "FullyQualifiedName~BatchRequestFactory"`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target shared -Test`
Expected: 通过；共享 WPF 编译通过。

- [ ] **Step 7: Commit**

```bash
git add shared/gui/ServerTools.Gui.Core/BatchRequestFactory.cs shared/gui/ServerTools.Gui.Core.Tests/BatchRequestFactoryTests.cs shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialogOptions.cs shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialog.xaml shared/gui/ServerTools.Gui.Wpf/DhcpDiscoverDialog.xaml.cs
git commit -m "feat: 共享 DHCP 弹窗接入批量执行（BIOS/FRU）编排"
```

---

### Task 17: FRU 批量下发服务 + 壳接线

**目标**：FRU 壳实现 `IBatchMutationService`，逐台以 `H3C-FRU.ps1 -Action Set -JsonFile <fields.json>` 写入（复用 `FruArgsBuilder.Set`）；把 `BatchService` 传入 `DhcpDiscoverDialogOptions`。判定成败以子进程退出码为准（勿依赖结果 JSON 的 `action`，见 Task 13 说明）。

**Files:**
- Create: `h3c-bios-config/gui/src/H3CFruGui.Core/FruBatchMutationService.cs`
- Modify: `h3c-bios-config/gui/src/H3CFruGui/LoginWindow.xaml.cs`（DHCP 弹窗选项补 `BatchService` / `DefaultDeviceId`）
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/FruBatchMutationServiceTests.cs`

**Interfaces:**
- Consumes: Task 12 `IBatchMutationService` / `BatchMutationRequest` / `BatchOutcome` / `BatchHostProgress` / `BatchMutationRunner`；既有 `H3CFruGui.Core.FruArgsBuilder.Set(baseUrl, user, pass, deviceId, setItems, jsonFile, force, yes, outDir, backupFile)`。
- Produces: `public sealed class FruBatchMutationService : ServerTools.Gui.Core.IBatchMutationService`。
  - 构造：`FruBatchMutationService(string fruScriptPath, string outRoot, Func<string, string, string, CancellationToken, Task<int>>? runAsync = null)`。
  - `runAsync(scriptPath, args, outDir, ct) -> 退出码`：默认实现用共享 `ProcessRunner` 跑 `ScriptPaths.FruScript`（与单机路径一致）；测试注入 fake。
  - `ApplyAsync`：`BatchMutationRunner.RunAsync(hosts, PerHost, progress, ct)`；`PerHost(host)`：把 `FruSet` 解析为 `items`，写临时 `<outRoot>\<host>\fields.json`（UTF-8 无 BOM），`FruArgsBuilder.Set($"https://{host}", user, password ?? "", deviceId ?? 1, setItems: null, jsonFile: <fields.json>, force: true, yes: true, outDir: <outRoot>\<host>)`，退出码 0 → `Ok=true`。

- [ ] **Step 1: 写失败测试**

```csharp
// FruBatchMutationServiceTests.cs
[Fact]
public async Task ApplyAsync_Serial_WritesJsonPerHost_AndMapsExitCode()
{
    var captured = new List<(string Script, string Args)>();
    var svc = new FruBatchMutationService(@"C:\fru\H3C-FRU.ps1", Path.Combine(Path.GetTempPath(), "fru-batch"),
        (script, args, outDir, ct) => { captured.Add((script, args)); return Task.FromResult(script.Contains("13") ? 1 : 0); });

    var outcome = await svc.ApplyAsync(
        new BatchMutationRequest(new[]{"10.0.0.12","10.0.0.13"}, "fru", "admin", "p", null, "ProductName=R4900,SerialNumber=9", 1),
        null, CancellationToken.None);

    Assert.Equal(2, outcome.Results.Count);
    Assert.True(outcome.Results[0].Ok);
    Assert.False(outcome.Results[1].Ok);
    Assert.All(captured, c => Assert.Contains("-JsonFile", c.Args));
    Assert.All(captured, c => Assert.DoesNotContain("-Set ", c.Args)); // 字段走 JsonFile，不携带内联 -Set
}

[Fact]
public async Task ApplyAsync_NonFruKind_AllFail()
{
    var svc = new FruBatchMutationService(@"C:\fru\H3C-FRU.ps1", Path.GetTempPath(), (s,a,o,ct) => Task.FromResult(0));
    var outcome = await svc.ApplyAsync(new BatchMutationRequest(new[]{"10.0.0.12"}, "bios", "admin", null, @"C:\x.json", null, null), null, CancellationToken.None);
    Assert.Equal(0, outcome.Ok);
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test h3c-bios-config\gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj --filter "FullyQualifiedName~FruBatchMutationService"`

- [ ] **Step 3: 实现 `FruBatchMutationService`**（按 Produces；`PerHost` 内异常归一为 `Ok=false`，由 runner 兜底）。

- [ ] **Step 4: FRU 壳接线**

在 `LoginWindow.xaml.cs` 构造 `DhcpDiscoverDialogOptions` 处补：`BatchService = new FruBatchMutationService(ScriptPaths.FruScript, Path.Combine(Path.GetTempPath(), "h3c-fru-batch"))`、`DefaultDeviceId = 1`、`EnableBatchButtons = true`（FRU 弹窗启用批量区）。

- [ ] **Step 5: 构建与测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target fru -Test`
Expected: 通过。

- [ ] **Step 6: Commit**

```bash
git add h3c-bios-config/gui/src/H3CFruGui.Core/FruBatchMutationService.cs h3c-bios-config/gui/src/H3CFruGui/LoginWindow.xaml.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/FruBatchMutationServiceTests.cs
git commit -m "feat: FRU 支持在 DHCP 弹窗内批量下发字段"
```

---

### Task 18: BIOS Config 批量下发服务 + 壳接线

**目标**：Config 壳实现 `IBatchMutationService`，逐台先 `H3C-Bios-Snapshot.ps1` 生成快照，再 `H3C-Config.ps1 -Action Apply -BackupPath <快照>` 应用（复用 `ConfigArgsBuilder`）；把 `BatchService` 传入弹窗选项。

**Files:**
- Create: `h3c-bios-config/gui/src/H3CConfigGui.Core/ConfigBatchMutationService.cs`
- Modify: `h3c-bios-config/gui/src/H3CConfigGui/ConfigWindow.xaml.cs`（DHCP 弹窗选项补 `BatchService` / `DefaultBiosConfigPath`）
- Test: `h3c-bios-config/gui/tests/H3CConfigGui.Tests/ConfigBatchMutationServiceTests.cs`

**Interfaces:**
- Consumes: Task 12 `IBatchMutationService` 等；既有 `H3CConfigGui.Core.ConfigArgsBuilder.Snapshot(...)` / `ConfigArgsBuilder.Apply(baseUrl, user, pass, configPath, backupPath, outDir, reboot, rebootTimeoutSec)`。
- Produces: `public sealed class ConfigBatchMutationService : ServerTools.Gui.Core.IBatchMutationService`。
  - 构造：`ConfigBatchMutationService(string configScriptPath, string snapshotScriptPath, string outRoot, Func<string, string, string, CancellationToken, Task<int>>? runAsync = null)`。
  - `PerHost(host)`：①跑 `snapshotScriptPath`（`ConfigArgsBuilder.Snapshot($"https://{host}", user, password, <outRoot>\<host>\backup.json)`）→ 退出码非 0 即 `Ok=false`；②跑 `configScriptPath`（`ConfigArgsBuilder.Apply(..., configPath, backupPath: <outRoot>\<host>\backup.json, ...)`）→ 退出码非 0 即 `Ok=false`，否则 `Ok=true`。

- [ ] **Step 1: 写失败测试**（注入 fake `runAsync` 记录两次调用脚本名，断言：先 Snapshot 后 Config（顺序）、传了 `-BackupPath`、快照失败时不再 Apply 且该台 `Ok=false`）。

- [ ] **Step 2: 运行测试确认失败**

Run: `dotnet test h3c-bios-config\gui\tests\H3CConfigGui.Tests\H3CConfigGui.Tests.csproj --filter "FullyQualifiedName~ConfigBatchMutationService"`

- [ ] **Step 3: 实现 `ConfigBatchMutationService`**（按 Produces）。

- [ ] **Step 4: Config 壳接线**

在 `ConfigWindow.xaml.cs` 构造 `DhcpDiscoverDialogOptions` 处补：`BatchService = new ConfigBatchMutationService(ScriptPaths.ConfigScript, ScriptPaths.SnapshotScript, Path.Combine(Path.GetTempPath(), "h3c-bios-batch"))`、`DefaultBiosConfigPath = _model.SavePath`（当前配置保存路径，若可用）、`EnableBatchButtons = true`。

- [ ] **Step 5: 构建与测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target config -Test`
Expected: 通过。

- [ ] **Step 6: Commit**

```bash
git add h3c-bios-config/gui/src/H3CConfigGui.Core/ConfigBatchMutationService.cs h3c-bios-config/gui/src/H3CConfigGui/ConfigWindow.xaml.cs h3c-bios-config/gui/tests/H3CConfigGui.Tests/ConfigBatchMutationServiceTests.cs
git commit -m "feat: BIOS Config 支持在 DHCP 弹窗内批量下发配置"
```

---

### Task 19: 共享回归 + 物化漂移校验 + 真机验收清单收口

**目标**：因改动了共享层（`shared/gui/**` 与 `shared/powershell/**`），做一次全量回归与物化一致性校验；随后按 spec §10.2 输出真机验收清单（人工执行）。

**Files:** 无新增（仅校验与记录）。

- [ ] **Step 1: 共享层全量回归**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target all -Test`
Expected: `ServerTools.Gui.Core.Tests` + FRU/Config/aoto 测试全部通过。

- [ ] **Step 2: 物化与漂移校验**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File build\Test-SharedSync.ps1`
Expected: 无漂移；`discovery\Invoke-HdmDhcpDiscovery.ps1`、`batch\Invoke-HdmBatchApply.ps1`、`bios-profiles\**` 均已按 Task 1 映射材料化到两侧目标目录。

- [ ] **Step 3: 脚本级测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\run-all.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-bios-apply-cli.ps1`
Expected: 全部通过。

- [ ] **Step 4: 真机验收（人工，按 spec §10.2）**

按 spec §10.2 逐项执行并记录：三 GUI 各跑一次「DHCP 发现」→ 勾选目标 → （FRU/Config）批量下发 BIOS/FRU；aoto 跑 `bios-apply`/`fru-set`；并验证 §15「DHCP 固定分配（按 MAC 保留）」不改变 `AddressOrigin`、不调用 network 写入。

- [ ] **Step 5: Commit（如有验收记录/文档改动）**

```bash
git add -A
git commit -m "test: DHCP 发现与批量下发全量回归与真机验收记录"
```

---

## Self-Review

对照 spec（§1–§16）与 writing-plans 要求逐项自查。

**1. Spec 覆盖**
- §7 脚本设计 → Task 1（材料化/映射）+ Task 7（`Invoke-HdmDhcpDiscovery.ps1` 参数与结果契约）。
- §8 GUI 设计 → Task 9（共享弹窗）+ Task 10（FRU 壳）+ Task 11（Config 壳）+ Task 15（aoto 壳）。
- §9 异常矩阵 → Task 7（脚本异常）+ Task 8（进度读取/提权取消）+ Task 12（runner 归一）。
- §10.1 自动化 → 各 Task 的单测 + Task 19 全量回归；§10.2 真机 → Task 19 Step 4。
- §14 批量执行 → Task 13（共享批量脚本）+ Task 14（aoto CLI）+ Task 16（共享弹窗接缝）+ Task 17/18（FRU/Config 服务）。
- §15 DHCP 固定分配 → Task 4/5/6（保留项 + 网络恢复 + 不改 `AddressOrigin`）；由 Task 19 Step 4 验收。
- §16 测试补充 → 分散在各 Task 的测试步骤。

**2. 步骤扫描（无占位、命令可跑）**
- 所有 Task 均有「写失败测试 → 运行确认失败 → 实现 → 构建/测试 → commit」；验证命令均为本仓库真实入口（`build.ps1 -Target ...`、`dotnet test`、`run-all.ps1`）。
- Task 1 Step 5 的验证命令已修正为 `H3C-Config.ps1 -ListCatalog`（原 `-DryRun` 不存在）。

**3. 类型/接口一致性**
- `IDhcpDiscoverService`、`IBatchMutationService` 均置于**共享 Core**（无 WPF 依赖）；各壳服务（`Fru`/`Config`/`Aoto`Dhcp/`Batch`MutationService）置于各壳 **Core** 工程，使 `net8.0`/`net8.0-windows` 测试工程均可引用（修正了初稿把接口/服务放 WPF/壳导致单测无法引用的缺陷）。
- `BatchMutationRequest` 增补 `int? DeviceId`，供 FRU 批量使用（`BatchRequestFactory` 与 `FruBatchMutationService` 一致消费）。
- 弹窗结果契约沿用 `ScanRangeDialog` 模式：`DhcpDiscoverDialog.Show(owner, options)` 返回实例、结果读属性（`Outcome`/`SelectedHosts`/`NetworkNotRestored`），永不返回 null。

**4. 遗留 spec 偏差（已记录，实施后回写 spec）**
- §14.3 参数名/主机来源/结果字段与 Task 13/14 的收敛差异，已在 Task 13 内标注（“与 spec §14.3 的差异”）。
- 共享弹窗「批量执行」区 BIOS 配置采用**文件选择**（简化）；spec §14.5 提到的“复用 Config 模板/ExcelConfigService 导入”未纳入本计划——如有需要另立任务。

**5. 验证闭环**
- 改动 `shared/gui/**`/`shared/powershell/**` ⇒ Task 19 必跑 `-Target all -Test` + `Sync-Shared.ps1` + `Test-SharedSync.ps1`，符合 AGENTS.md 硬性规则。

**6. 执行方式**
- 采用 **Subagent-driven development**（每个 Task 由独立 subagent 实现、由新 reviewer 复查后进入下一个；Task 16/17/18 涉跨层接口与脚本契约，单独独立复审）。




