# Aoto 批量装机 GUI 精简模式 + 自动推导 + 中科可控品牌识别修复 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development 逐任务执行。步骤用 `- [ ]` 勾选。
> 本计划由多个彼此独立的任务组成，文件互不重叠，可按「并行批次」同时派发；每个任务由独立 subagent 实现、由新 reviewer 复查通过后再进入下一批。

**Goal:** 让「主机与计划」页默认精简为少数必填项、其余自动推导/自动准备，同时修复中科可控被识别为 H3C 与 GUI 品牌清单失效的问题；生成计划与开始安装仍是两步，CLI 契约不变。

**Architecture:** 纯逻辑（网卡选择、输出目录命名、共享账号决策、密码生成）下沉到 `AotoDevOpsGui.Core` 可单测；WPF 视图只负责精简/高级布局与流程编排；品牌识别规则在 `shared/powershell/H3C-Brand-Lib.ps1` 调序；GUI 品牌清单改为 GUI 自有数据并解除 `build/SharedSync.Map.ps1` 的错误物化映射。

**Tech Stack:** .NET 8（Core `net8.0`、WPF `net8.0-windows`）、PowerShell 5.1、xUnit、WPF、DPAPI（`ProtectedData`）、Win32 `netapi32`/`kernel32` P/Invoke。

**Spec:** `aoto-dev-ops/docs/superpowers/specs/2026-12-26-aoto-gui-simplified-mode-design.md`（执行前先读；计划与 spec 冲突时以 spec 为准并停下上报）

## Global Constraints

- 不改 `Batch-OSDeploy.ps1`、`scripts/*.ps1`、`templates/*` 的 CLI 参数/JSON 契约/执行语义。
- 不改 `hosts.csv` / `deploy.json` / `credentials.json` 结构。
- `AppSettings` 不允许出现口令字段；新增口令只进内存 + `credentials.json`（DPAPI），不写日志、不进命令行（`LogRedactor.Redact` 后落日志）。
- 不新增 NuGet / 第三方依赖；`AotoDevOpsGui.Core` 保持 `net8.0`，Windows 专用调用加 `[SupportedOSPlatform("windows")]` 并用 `OperatingSystem.IsWindows()` 守卫。
- 禁止改动 `.worktrees/**`；不要碰其它未提交改动（如离线压测包相关文件）。
- 带中文的 PowerShell 脚本必须保持 UTF-8 带 BOM；C# 文件 UTF-8。
- 不执行 git commit（未获提交请求）；不递增 VERSION（Task F 中按 spec 改为 1.4.0，属于发布准备，允许改文件但不提交）。
- 版本引用：本次发布目标 `1.4.0`。
- 每个任务完成后必须：构建/测试命令实际跑过并在汇报里贴结果；不得宣称未验证的通过。

## Review Focus（测试必须钉住的高风险输入）

1. 多网卡/虚拟网卡：存在 WLAN、vEthernet（WSL/Hyper-V）、APIPA、无网关网卡时，挑选结果必须是与 BMC 同网段的 Ethernet；全部不命中时回退且 `UsedFallback=true`。
2. 旧 `hosts.csv` 残留非支持品牌（如 `Huawei`）：精简模式必须阻断并给出可执行指引，不能带着错误品牌生成计划。
3. `credentials.json` 已有 `share` 条目（含 dpapi 密文）时必须复用，绝不重建/重置本机账号；已有同名本机用户但无凭据时必须阻断而非重置口令。
4. ISO 与共享根跨卷/硬链接失败时不得复制大文件，必须返回明确失败文案并指引高级设置；同卷重复调用不得报错。
5. 生成计划时口令为空且凭据文件已存口令时要保留旧口令（不覆盖为空），新主机口令为空要阻断。

---

## 任务与文件归属（并行时不重叠）

| 任务 | 主要文件 | 依赖 |
| --- | --- | --- |
| A 品牌识别调序 | `shared/powershell/H3C-Brand-Lib.ps1`、`h3c-bios-config/tests/test-brand-detect.ps1` | 无 |
| B 共享映射解除 + GUI 品牌清单 | `build/SharedSync.Map.ps1`、`build/Sync-Shared.ps1`、`build/Test-SharedSync.ps1`、`aoto-dev-ops/gui/brands/*.json`、`aoto-dev-ops/gui/pack-gui.ps1`、`gui/tests/.../Brands/BrandManifestFilesTests.cs` | 无 |
| C Core 纯逻辑 | `Core/Config/PlanAutoFill.cs`、`Core/Models/DiscoverRowBuilder.cs`、`Tests/Config/PlanAutoFillTests.cs`、`Tests/Models/DiscoverRowBuilderTests.cs` | 无 |
| D Core 共享资源准备 | `Core/Security/ShareWorkspacePreparer.cs`、`Core/Security/ShareAccountProvisioner.cs`、`Tests/Security/SharePrepTests.cs` | 无 |
| E WPF 精简视图与流程 | `Views/PlanView.xaml`、`Views/PlanView.xaml.cs`、`Views/DiscoverView.xaml` | C、D |
| F 文档与版本 | `aoto-dev-ops/docs/gui-manual.md`、`aoto-dev-ops/README.md`、`aoto-dev-ops/VERSION` | 可并行 E（按 spec 写） |
| G 集成验证与打包部署 | 无新代码；运行同步/全量测试/打包/部署 | A–F |

并行批次：**批次 1 = A、C、D**（B 与 A 共用 `Sync-Shared` 输出，B 延后到 **批次 1b**，或 B 与 A 同时派发但 B 不运行 `Sync-Shared`/`Test-SharedSync`，由批次 2 统一跑）。**批次 2 = B（如未在 1 跑）**。**批次 3 = E、F**。**批次 4 = G**。

---

### Task A：共享层品牌识别调序（中科可控不再被 H3C 抢先）

**涉及独立复审：是（跨层/共享脚本改动）。**

**Files:**
- Modify: `shared/powershell/H3C-Brand-Lib.ps1`（函数 `Resolve-RfBrand`，约 L175–L301）
- Modify: `h3c-bios-config/tests/test-brand-detect.ps1`（顶部 `$cases` 表，约 L20–L35）
- 物化生成物：`h3c-bios-config/scripts/H3C-Brand-Lib.ps1`、`aoto-dev-ops/vendor/H3C-Brand-Lib.ps1`（由 `build\Sync-Shared.ps1` 生成，不手改）

**Interfaces:**
- Consumes: 现有 `Get-RfBrandProfileEntries`、`Test-RfOemSubPath`、`Get-JsonPropertyValue`。
- Produces: `Resolve-RfBrand -RootDoc/-SystemDoc/-ManagerDoc/-Override` 返回品牌名（语义见下），签名不变。

**新判定顺序（在 `Resolve-RfBrand` 内实现，其它逻辑保持逐字不动）：**
1. `Override`：不变。
2. **强证据 OEM 子路径**：遍历 `$entries` 中 `identity.requiresOemSubPath` 非空的 profile；遍历 `@($RootDoc, $SystemDoc, $ManagerDoc)` 的 `Oem` 属性名命中 `identity.oemKeys` 且 `Test-RfOemSubPath -Object $oemValue -Path $requires` 为真 → `return $entry.Brand`（现仅 `XorcoreBMC` 的 `Oem.BMC.Fru`）。
3. **厂商/型号文本**：原「制造商文本」「型号文本」两轮逻辑原样搬到这里，命中即 `return`。
4. **OEM 键兜底**：原 OEM 循环逻辑保留，但跳过 `identity.requiresOemSubPath` 非空的 profile（已在步骤 2 处理）；`excludesOemSubPath` 仍生效（`Oem.BMC` 无 `Fru` → `H3C`）。
5. **System Id 正则**：原逻辑不变。
6. `return 'Unknown'`。

**新增测试用例（加到 `$cases`，期望值必须按新顺序成立）：**
```powershell
@{ Name = 'Xorcore via Root Oem.BMC + 中科可控 Manufacturer'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1'; Manufacturer = '中科可控' }; Manager = $null; Expected = 'XorcoreBMC' },
@{ Name = 'Xorcore via Root Oem.BMC + GreatWall Manufacturer'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1'; Manufacturer = 'GreatWall' }; Manager = $null; Expected = 'XorcoreBMC' },
@{ Name = 'Xorcore via Root Oem.BMC + Sugon Manufacturer'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1'; Manufacturer = 'Sugon' }; Manager = $null; Expected = 'XorcoreBMC' },
@{ Name = 'Xorcore via 中科可控 text only'; Root = $null; System = @{ Id = '1'; Manufacturer = '中科可控'; Product = 'R6240H0' }; Manager = $null; Expected = 'XorcoreBMC' },
@{ Name = 'Xorcore via Root-side Oem.BMC.Fru'; Root = @{ Oem = @{ BMC = @{ Fru = @{ '@odata.id' = '/redfish/v1/Systems/1/FruInfo' } } } }; System = @{ Id = '1'; Manufacturer = 'H3C' }; Manager = $null; Expected = 'XorcoreBMC' },
@{ Name = 'H3C via Oem.BMC no text'; Root = @{ Oem = @{ BMC = @{} } }; System = @{ Id = '1' }; Manager = $null; Expected = 'H3C' }
```
（既有 15 条用例必须全部保持通过；注意 `'H3C via Oem.BMC'` 现有用例带 `Manufacturer='H3C'` 走步骤 3，`'Xorcore via Oem.BMC.Fru + H3C Manufacturer'` 走步骤 2。）

**Steps:**
- [ ] 先给 `test-brand-detect.ps1` 加上述用例，运行确认新增的「中科可控」用例失败、其余通过：
  `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-brand-detect.ps1`
- [ ] 按新顺序改 `shared/powershell/H3C-Brand-Lib.ps1`（保持 UTF-8 BOM）。
- [ ] 运行 `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1`，再跑 `build\Test-SharedSync.ps1`（必须 0 漂移；同期 B 任务可能在改映射，若 B 已完成则以 B 后的项数为准）。
- [ ] 运行 `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-brand-detect.ps1` 全绿。
- [ ] 若存在并可行：`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-discover-cli.ps1`（或 `run-tests.ps1` 中对应发现用例）确认无回归；若该脚本需要网络/mock 环境不可跑，在汇报中说明原因。

**验收：** 新增 6 条用例 + 既有 15 条全过；`Test-SharedSync` 0 漂移。

---

### Task B：解除 gui/brands 共享物化 + GUI 品牌清单重写

**涉及独立复审：是（构建/打包底层脚本改动）。**

**Files:**
- Modify: `build/SharedSync.Map.ps1`（删除 L58 `$SharedSync_BrandSingleTarget` 与 L10 注释中的 gui/brands 说明）
- Modify: `build/Sync-Shared.ps1`（删除 L63 `$brandSingleTarget = ...` 与 L102–L104 的 `if ($bf.Name -eq $brandSingleTarget.Only)` 分支；更新头部注释 L17 提及 gui/brands 的文字）
- Modify: `build/Test-SharedSync.ps1`（删除 L71–L76 的 `$SharedSync_BrandSingleTarget` 分支）
- Modify: `aoto-dev-ops/gui/brands/h3c.brand.json`（重写为 GUI 清单格式）
- Create: `aoto-dev-ops/gui/brands/xorcore.brand.json`
- Modify: `aoto-dev-ops/gui/pack-gui.ps1`（`$required` 列表加 `'gui/brands/xorcore.brand.json'`）
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Brands/BrandManifestFilesTests.cs`

**清单内容（精确）：**
`aoto-dev-ops/gui/brands/h3c.brand.json`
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
`aoto-dev-ops/gui/brands/xorcore.brand.json`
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

**测试** `BrandManifestFilesTests`（xUnit，命名空间 `AotoDevOpsGui.Tests.Brands`）：
- 从 `AppContext.BaseDirectory` 逐级向上找含 `aoto-dev-ops/gui/brands` 的目录（找不到则 `Assert.Fail`），`new BrandRegistry(dir)`：
  - `Diagnostics` 为空（关键：修复 `h3c.brand.json 缺少 id` 的 WARN）；
  - `Find("XorcoreBMC")` 非空且 `DisplayName` 含"中科可控"；`Find("中科可控")`（别名）非空；`Find("HDM")` 命中 H3C。
- 断言两个清单文件 `id` 不重复。

**Steps:**
- [ ] 改 `build/*.ps1` 三处（注意保留 UTF-8 BOM；删除后检查没有别处引用 `SharedSync_BrandSingleTarget`）。
- [ ] 重写/新增 GUI 品牌清单、改 `pack-gui.ps1` required。
- [ ] 新增 `BrandManifestFilesTests.cs`。
- [ ] 运行 `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1`，再 `Test-SharedSync.ps1`，期望输出 78 项全部一致（A 任务同时改 canonical 也可，总项数按实际）。
- [ ] 运行 `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~BrandManifestFilesTests|FullyQualifiedName~BrandRegistry"`，期望通过。
- [ ] 检查 `grep -rn "gui\\\\brands\\\\h3c" build aoto-dev-ops/gui/pack-gui.ps1` 无遗留物化引用；`pack-gui.ps1` 仍能列出两份 brand.json 到包（可在 Task G 打包时验证）。

**验收：** `Test-SharedSync` 0 漂移（78 项）；Brand 相关测试通过；`gui/brands` 不再是 Sync 目标。

---

### Task C：Core 自动推导纯逻辑 + 发现默认勾选

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/PlanAutoFill.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Config/PlanAutoFillTests.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Models/DiscoverRowBuilder.cs`
- Modify: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Models/DiscoverRowBuilderTests.cs`

**Interfaces（被 Task E 消费）：**
```csharp
namespace AotoDevOpsGui.Core.Config;

/// <summary>share.unc 的主机地址推导结果。</summary>
public sealed record ShareAddressChoice(string Ip, bool UsedFallback, string Reason);

public static class PlanAutoFill
{
    public const string DefaultSysUser = "kylin";
    public const string DefaultShareName = "OSDEPLOY";

    /// <summary>按 BMC IP 与本机网卡列表挑选共享主机地址（纯函数，不抛异常）。</summary>
    public static ShareAddressChoice SelectShareAddress(string bmcIp, IReadOnlyList<ServerTools.Gui.Core.NetworkAdapterInfo> adapters);

    /// <summary>拼 \\ip\shareName。</summary>
    public static string BuildShareUnc(string ip, string shareName = DefaultShareName);

    /// <summary>run-yyyyMMdd-HHmmss；duplicateIndex=0 时无后缀，>0 追加 "-{index+1}"。</summary>
    public static string DeriveRunFolderName(DateTime now, int duplicateIndex);

    /// <summary>同一子网判定（IPv4，按 prefixLength 掩码）。</summary>
    public static bool IsSameSubnet(string ipA, string ipB, int prefixLength);
}
```
`SelectShareAddress` 规则（逐条实现，不得自行加分支）：
1. 解析 `bmcIp`（非法视为无同网段命中）。
2. 候选 = `adapters` 中 `IsUp && IsEthernet && !IsLoopback && !string.IsNullOrWhiteSpace(Ipv4) && !Ipv4.StartsWith("169.254.") && PrefixLength is >= 0 and <= 32`。
3. 同网段命中 = 候选且 `PrefixLength >= 1` 且 `IsSameSubnet(bmcIp, Ipv4, PrefixLength)` 为真。
   - 命中 1 块 → `new ShareAddressChoice(ip, false, "")`。
   - 命中多块 → 按「有 Gateway 优先（`!string.IsNullOrWhiteSpace(Gateway)`），再 `Name` 序（Ordinal）」取第一 → `UsedFallback=false`，`Reason=""`。
4. 命中 0 块 → 候选按同一排序取第一 → `UsedFallback=true`，`Reason = $"未找到与 BMC 同网段的以太网网卡，已回退本机地址 {ip}；若 BMC 挂载失败请在高级设置手填 share.unc"`。
5. 候选为空 → `new ShareAddressChoice("", true, "未找到可用的以太网网卡；请在高级设置手填 share.unc")`。

`DiscoverRowBuilder`：把 `IsH3C(string brand)` 改为 `IsAutoSelectedBrand(string brand)` → `H3C` 或 `XorcoreBMC`（`OrdinalIgnoreCase`），`FromCandidate`/`FromScan` 都改用它。

**测试：**
- `PlanAutoFillTests`：
  - `SelectShareAddress_MatchesEthernetInSameSubnet`：adapters = [以太网 10.0.0.110/24 有网关, WLAN 192.168.110.36/24 非 Ethernet, vEthernet 172.20.0.1/20 IsEthernet=false]，bmc `10.0.0.10` → `10.0.0.110`, `UsedFallback=false`。
  - `SelectShareAddress_MultiMatchPrefersGateway`：两块以太网同网段，A 无网关 / B 有网关（名字序故意让 A 在前）→ 选 B。
  - `SelectShareAddress_FallbackWhenNoMatch`：只有 192.168.110.36/24 以太网（有网关）→ `UsedFallback=true`、Ip=192.168.110.36、Reason 非空含"高级设置"。
  - `SelectShareAddress_EmptyWhenNoCandidate`：只剩 APIPA/虚拟/未连接网卡 → Ip 空、Reason 非空。
  - `SelectShareAddress_InvalidBmcIpFallsBack`：bmc `"x"` → UsedFallback=true。
  - `IsSameSubnet` 边界：`10.0.0.10` vs `10.0.0.110` /24 true；/25 不同子网 false；/0 false（不参与匹配）。
  - `DeriveRunFolderName`：index 0 → `run-20261226-180000`；index 1 → `-2`；index 2 → `-3`。
  - `BuildShareUnc`：`10.0.0.110` → `\\10.0.0.110\OSDEPLOY`；自定义名。
- `DiscoverRowBuilderTests`：
  - 新增 `Build_DefaultSelectsH3CAndXorcoreBMC`（H3C 选中、XorcoreBMC 选中、Dell 不选）。
  - 既有 `Build_DefaultSelectsOnlyH3C` 保持（只含 H3C/Dell）。

**Steps:**
- [ ] 写 `PlanAutoFillTests` → `powershell ... -File tools\dev\build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~PlanAutoFillTests"`（先确认编译失败/失败）。
- [ ] 实现 `PlanAutoFill.cs`（可 public/internal，测试工程已有 InternalsVisibleTo）。
- [ ] 改 `DiscoverRowBuilder` + 测试。
- [ ] `powershell ... -File tools\dev\build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~PlanAutoFillTests|FullyQualifiedName~DiscoverRowBuilderTests"` 通过。

**验收：** 上述测试全绿。

---

### Task D：Core 共享工作区准备 + 共享账号自动准备

**涉及独立复审：是（凭据/账号/系统改动）。**

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Security/ShareWorkspacePreparer.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Security/ShareAccountProvisioner.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Security/SharePrepTests.cs`

**Interfaces（被 Task E 消费）：**
```csharp
namespace AotoDevOpsGui.Core.Security;

public sealed class ShareWorkspaceResult
{
    public bool Success { get; init; }
    public string ShareRoot { get; init; } = "";
    public string EffectiveIsoPath { get; init; } = "";
    public string Message { get; init; } = "";
    public static ShareWorkspaceResult Ok(string shareRoot, string effectiveIsoPath);
    public static ShareWorkspaceResult Fail(string message);
}

public sealed class ShareWorkspacePreparer
{
    public const string DefaultShareRoot = @"C:\ProgramData\AotoDevOps\share";
    /// createHardLink 默认走 kernel32 CreateHardLinkW；测试可注入。
    public ShareWorkspacePreparer(string shareRoot = DefaultShareRoot, Func<string, string, bool>? createHardLink = null);
    public ShareWorkspaceResult Prepare(string isoPath);
}

public enum ShareAccountDecision { ReuseStored, CreateNew, NeedsManual }

public sealed class ShareAccountOutcome
{
    public bool Success { get; init; }
    public ShareAccountDecision Decision { get; init; }
    public string User { get; init; } = "";
    public string Message { get; init; } = "";
    /// 仅 CreateNew 成功时非空（明文，仅内存交给调用方立即加密落盘，绝不写日志）。
    public string NewPassword { get; init; } = "";
}

public sealed class ShareAccountProvisioner
{
    public const string DefaultAccountName = "osdeploy";
    public ShareAccountProvisioner(
        string shareRoot,
        string accountName = DefaultAccountName,
        Func<string, bool>? localUserExists = null,          // 默认实现：查询本机本地账号
        Func<string, string, bool>? createLocalUser = null,  // 默认实现：netapi32 NetUserAdd
        Func<string, string, bool>? grantRead = null);       // 默认实现：icacls <shareRoot> /grant <user>:(OI)(CI)R
    public static ShareAccountDecision Decide(bool credentialsHasShare, bool localUserExists);
    public static string GeneratePassword(int length = 24);
    /// 仅当 credentialsHasShare=false 时调用：按 Decide 执行。
    public ShareAccountOutcome Ensure(bool credentialsHasShare);
}
```

**`ShareWorkspacePreparer.Prepare` 规则：**
- `isoPath` 为空/文件不存在 → `Fail("ISO 不存在：<path>")`。
- 规范化 `isoFull`、`shareRootFull`（`TrimEnd('\\','/')`）。
- 若 `isoFull` 已位于 `shareRootFull` 下（父目录等于共享根）→ 直接 `Ok(shareRootFull, isoFull)`（若 `shareRoot` 不存在先创建）。
- 确保 `Directory.CreateDirectory(shareRootFull)`。
- `linkPath = Path.Combine(shareRootFull, Path.GetFileName(isoPath))`；若 `File.Exists(linkPath)` → 先 `File.Delete(linkPath)`（失败则 `Fail("共享目录存在同名文件且无法替换：<linkPath>")`）。
- 调用注入的 `createHardLink(linkPath, isoFull)`（顺序按 Win32 `CreateHardLinkW(lpFileName, lpExistingFileName, ...)`：新链接在前）；返回 false → `Fail("无法在共享根建立 ISO 链接（通常因 ISO 与共享目录不在同一 NTFS 卷或权限不足）；请改用高级设置手填 share.path 与 share 账号")`。
- 成功 → `Ok(shareRootFull, linkPath)`。整个过程不抛出（除参数错误），异常转 `Fail`。
- 默认硬链接实现 `[SupportedOSPlatform("windows")]` + `OperatingSystem.IsWindows()` 守卫（非 Windows 返回 false）。

**`ShareAccountProvisioner` 规则：**
- `Decide(credentialsHasShare, localUserExists)`：`true,_` → `ReuseStored`；`false,false` → `CreateNew`；`false,true` → `NeedsManual`。
- `GeneratePassword(length=24)`：`RandomNumberGenerator`；四类字符集（大写去 I/O、小写、数字去 0/1、符号 `!@#$%^*-_=+`），每类至少 1 个，其余随机填充后 CSPRNG 洗牌。
- `Ensure(credentialsHasShare)`：
  - `ReuseStored` → `Success=true, Decision=ReuseStored, User="", Message=""`（调用方不修改凭据）。
  - `NeedsManual` → `Success=false, Decision=NeedsManual, Message="检测到本机已存在 osdeploy 账号，但凭据文件没有它的口令；请在高级设置→编辑凭据…里填写 share 段，或改用其他账号"`。
  - `CreateNew` → 生成口令 → `createLocalUser(accountName, password)` 失败 → `Success=false, CreateNew, Message="创建本机共享账号 osdeploy 失败（需要管理员权限或系统策略限制）：请改用高级设置→编辑凭据…填写 share 账号"`；成功 → `grantRead(shareRoot, accountName)` 失败 → `Success=false, Message="已创建账号 osdeploy 但授予共享目录读权限失败：<…>"`；都成功 → `Success=true, Decision=CreateNew, User=accountName, NewPassword=password`。
- 默认 `localUserExists`：查本机本地用户（如 `System.Security.Principal`/`NetUserGetInfo` 或 `net user <name>` 退出码；不抛，异常视为 false）。
- 默认 `createLocalUser`：P/Invoke `netapi32.dll NetUserAdd` level 1：`{ name, password, passwordAge=0|null, privilege=1 (USER_PRIV_USER), homeDir="", comment="Aoto DevOps SMB share", flags=UF_SCRIPT(0x1)|UF_DONT_EXPIRE_PASSWD(0x40), scriptPath="" }`；返回 `NERR_Success==0`；`[SupportedOSPlatform("windows")]` + 守卫。
- 默认 `grantRead`：同步执行 `icacls <shareRoot> /grant <user>:(OI)(CI)R /Q`，退出码 0 为真（进程参数数组，避免拼接注入）。
- 任何日志都不得包含 `NewPassword`。

**测试 `SharePrepTests.cs`（用 `Path.Combine(Path.GetTempPath(), "aoto-shareprep-"+Guid)` 临时目录，finally 递归删除自己创建的临时目录）：**
- `Prepare_SameVolume_CreatesHardLink`：临时 share 根 + 临时 iso 文件（真实写字节）→ `Success=true`、`EffectiveIsoPath` 在根下、`File.Exists`、内容一致。
- `Prepare_ExistingLinkReplaced`：连续 Prepare 两次 → 都成功。
- `Prepare_IsoAlreadyInShareRoot_NoLinkNeeded`：iso 直接放在 share 根 → `EffectiveIsoPath == iso`。
- `Prepare_HardLinkFails_ReturnsFailWithHint`：注入 `(_,_) => false` → `Success=false`，Message 含"高级设置"。
- `Decide` 四组合断言。
- `GeneratePassword_MeetsPolicy`：长度 24；含大写/小写/数字/符号；两次结果不同；不含 `"`、`'`、`\`、空格。
- `Ensure_ReusesStored`（`credentialsHasShare=true` 时即使 userExists=true 也 Success/ReuseStored）。
- `Ensure_ExistingLocalUserButNoCredential_NeedsManual`：注入 localUserExists=true → Success=false，Message 含"osdeploy"与"编辑凭据"。
- `Ensure_CreatesUserAndGrantsRead`：注入 localUserExists=false、createLocalUser 记录参数返回 true、grantRead 返回 true → Success=true、Decision=CreateNew、User="osdeploy"、NewPassword 非空；断言 create 收到的口令 == outcome.NewPassword；**不调用任何真实系统 API**。
- `Ensure_CreateUserFails_ReturnsFail`：create 返回 false → Success=false、Message 非空。

**Steps:**
- [ ] 写测试（先失败）→ `build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~SharePrepTests"`。
- [ ] 实现两个类。
- [ ] 测试全绿。

**验收：** 上述测试全绿；无任何真实账号在本测试中被创建。

---

### Task E：WPF 精简视图 + 生成计划流程（依赖 C、D）

**Files:**
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/DiscoverView.xaml`（仅提示文案）

**Interfaces：**
- Consumes：`PlanAutoFill.SelectShareAddress/BuildShareUnc/DeriveRunFolderName/DefaultSysUser`、`ShareWorkspacePreparer.Prepare`、`ShareAccountProvisioner.Decide/Ensure`、`CredentialsFileService.Load/Save/ValidateForPrepare`、`LocalIpConfig.ReadAdapters()`。
- Produces：无（叶子任务）。

**界面要求：**
1. 左侧主机表：精简模式下 `品牌`/`磁盘序号`/`允许重装`/`备注` 四列不可见（`DataGridColumn.Visibility` 绑定或代码切换），仅 `IP`/`主机名`；展开高级后全部可见。表格数据、按钮行为不变。
2. 右侧顺序：`操作系统`(OsCombo)、`ISO 路径`+浏览、**BMC 账号**（TextBox `BmcUserBox`）、**BMC 口令**（PasswordBox `BmcPassBox`）、**新系统用户名**（TextBox `SysUserBox`，初值 "kylin"）、**系统口令**（PasswordBox `SysPasswordBox`，旁注"同时用于普通用户与 root，可在高级设置/编辑凭据里拆分"）、只读摘要文本（`DerivedSummaryText`：共享目录/共享地址/输出目录自动说明）、`生成计划` 按钮。
3. `高级设置` 用 `Expander x:Name="AdvancedExpander" Header="高级设置" IsExpanded="False"` 包裹：`share.path`、`share.unc`、`share.credentialRef`、`raid.*`、`firmware.*`、`windows.imageName`、`callback`、输出目录 + 浏览、`保存安装配置`、`编辑凭据…`（原有控件与事件处理器名保持不变，尽量只挪位置）。
4. 状态提示 `StatusText`、`Progress`、`取消生成` 保留。
5. 切到本页 `Refresh()` 时：若 `AdvancedExpander` 收起，实时刷新 `DerivedSummaryText`（ISO 变化/网卡/IP 变化时刷新；ISO 为空显示"请先选择 ISO"；share 地址按主机表第一台 IP 推导，若 UsedFallback 在摘要标出"（已回退）"）。

**生成计划流程（`OnGenerateClick` 改造）：**
- `if (AdvancedExpander.IsExpanded) { await GenerateAdvancedAsync(); return; }`——高级分支把现 `OnGenerateClick` 的校验/保存/调用逻辑原样搬入（含 `PlanOutputValidator`、`CollectBrandWarnings` 只警告、`credentialsArg = File.Exists ? path : null`）。
- 精简分支 `GenerateSimplifiedAsync()` 顺序：
  1. `CommitGridEdits()`；`_hosts` 非空否则提示；`HostsCsvService.Validate` 通过；**额外校验每条 `Hostname` 非空**（报"第 N 条主机（IP）：主机名不能为空"）。
  2. 品牌校验：每条主机 `_state.Brands.Find(host.Brand)` 为空 → 提示"请先到发现页重新扫描并加入主机，或在高级设置中补品牌：[ip: brand]"并阻断。
  3. `os = OsCombo.Text.Trim()` 非空；`iso = IsoBox.Text.Trim()` 且 `File.Exists(iso)` 否则"请选择存在的 ISO 文件"。
  4. `preparer = new ShareWorkspacePreparer()`；`ws = preparer.Prepare(iso)`；`!ws.Success` → 用 `ShowErrors`/`StatusText` 展示 `ws.Message` 阻断。
  5. `choice = PlanAutoFill.SelectShareAddress(hosts[0].Ip, LocalIpConfig.ReadAdapters())`；`choice.Ip` 为空 → 展示 `choice.Reason` 阻断；`choice.UsedFallback` → `Growl.Warning(choice.Reason)`（不阻断，`AppLogger.Warn` 记录）。
  6. 输出目录：`baseOut = Path.Combine(Environment.GetFolderPath(LocalApplicationData), "AotoDevOpsGui", "outputs")`；循环 `i=0..` `name = PlanAutoFill.DeriveRunFolderName(DateTime.Now, i)`，`outputDir = Path.Combine(baseOut, name)`，选第一个 `!Directory.Exists` 并 `Directory.CreateDirectory`；失败 → 阻断提示。
  7. `profile = CollectProfile()` 后覆盖：`SharePath = ws.ShareRoot`、`ShareUnc = PlanAutoFill.BuildShareUnc(choice.Ip)`、`ShareCredentialRef = "share"`；其余字段保持（raid/firmware/callback/windows 用现有值/默认）；同步把这些值写回对应 TextBox（`SharePathBox`/`ShareUncBox`/`ShareCredentialRefBox`/`OutputDirBox`）以便用户展开高级可见；`_state.Settings.OutputDirectory = outputDir`。
  8. 凭据合并（新建 `CredentialsFileService` 实例）：`credPath = _state.ResolveCredentialsPath()`；`doc = File.Exists(credPath) ? svc.Load(credPath) : new CredentialsDocument{ Share=new(), System=new() }`；
     - 主机条目：对每台 host——`user = BmcUserBox.Text.Trim()`（空则沿用 doc 已有 user）；`pwd = BmcPassBox.Password`；若 `user` 为空，或（`pwd` 为空且现有条目无已存口令 `HasPass==false`）→ 阻断"请填写 BMC 账号和口令"；写 `doc.Hosts[ip].User = user`，`pwd` 非空时 `.Pass = pwd`。
     - share：若 `doc.Share != null && !string.IsNullOrWhiteSpace(doc.Share.User) && doc.Share.HasPass` → 复用不动；否则 `outcome = provisioner.Ensure(false)`（`provisioner = new ShareAccountProvisioner(ws.ShareRoot)`）→ `!outcome.Success` → 阻断展示 `outcome.Message`；成功则 `doc.Share ??= new(); doc.Share.User = outcome.User; doc.Share.Pass = outcome.NewPassword;`。
     - system：`sysUser = SysUserBox.Text.Trim()`（空则 `doc.System?.SysUser`，再空用 `PlanAutoFill.DefaultSysUser`）；`sysPwd = SysPasswordBox.Password`；若 `sysPwd` 空且（`doc.System?.HasSysPassword != true` 或 `HasRootPassword != true`）→ 阻断"请填写系统口令"；`doc.System ??= new(); doc.System.SysUser = sysUser;` 若 `sysPwd` 非空 → 同时赋 `SysPassword` 与 `RootPassword`；`SshPublicKey` 保留原值/空。
     - `errors = svc.ValidateForPrepare(doc, os)`；非空 → `ShowErrors` 阻断。
  9. 落盘：`HostsCsv.Save(hostsPath, hosts)`；`_profileService.Save(profilePath, profile)`；`svc.Save(credPath, doc)`；`_state.Settings.CredentialsFile` 保持/设路径并 `SaveSettings()`；失败（IO）→ 提示"保存配置/凭据失败"阻断。
  10. 调 `client.PrepareAsync(os, ws.EffectiveIsoPath, hostsPath, outputDir, profilePath, credPath, options:null, ct)`（`credPath` 必须传，因刚保存）。成功/失败/取消/超时处理复用现有分支代码（可提取 `RunPrepareAsync(...)` 共用）。
  11. 成功后：清空 `BmcPassBox.Password` 与 `SysPasswordBox.Password`；`_hostsDirty=false`；其余提示同现有。
- 精简流程不写 `settings.json` 任何口令字段。
- `DiscoverView.xaml` 第 24 行提示文案改为：`提示：H3C 与中科可控（XorcoreBMC）候选默认勾选；其他品牌需手动勾选，安装链路尚未验证。`

**Steps:**
- [ ] 改 `PlanView.xaml` 布局（先保证 `x:Name` 与事件绑定齐全能编译）。
- [ ] 改 `PlanView.xaml.cs`（拆分 `GenerateAdvancedAsync` / `GenerateSimplifiedAsync` / 共用 `RunPrepareAsync`；列可见性切换；摘要刷新）。
- [ ] 改 `DiscoverView.xaml` 文案。
- [ ] 构建：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test` 必须 0 警告 0 错误、全部用例通过（含 C/D 的测试）。
- [ ] 自查：`PlanView.xaml.cs` 中无口令进 `AppLogger`/`StatusText`；精简分支不出现 `advanced` 字段校验（`PlanOutputValidator` 只在高级分支）。

**验收：** 构建 0 警告 0 错误；aoto 全部测试通过；静态核对上面流程 1–11 均存在。

---

### Task F：文档与版本

**Files:**
- Modify: `aoto-dev-ops/docs/gui-manual.md`
- Modify: `aoto-dev-ops/README.md`
- Modify: `aoto-dev-ops/VERSION`（`1.3.0` → `1.4.0`）

**要求：**
- `VERSION` 单行 `1.4.0`（无多余空行由 Write 工具产生的尾换行保留单换行即可，与现有文件一致）。
- `README.md` 第 10 行版本引用改 `1.4.0`；在概要或使用说明里加一句精简模式说明（默认精简，其余在高级设置）。
- `gui-manual.md`：
  - 顶部适用版本改 `v1.4.0`；2.1 解压示例文件名改 `aoto-dev-ops-gui-v1.4.0.zip`。
  - 新增 `## 2.5 简化流程（装麒麟，精简模式）`（或插入到 2.5 前并顺延编号也可，但需保证全文章节引用一致）：写清只需填的项（操作系统、ISO、BMC 账号/口令、主机名、新系统用户名/系统口令）→ 自动推导内容（共享目录/共享地址/输出目录/share 账号）→ 生成计划 → 执行页开始安装 → 清理收尾；说明「高级设置」展开即高级模式（手工优先，不触发自动共享准备）。
  - 在错误/注意处补充：跨卷 ISO 无法建链接 → 改高级手填；已存在本机 `osdeploy` 但凭据无 share → 编辑凭据；旧 `hosts.csv` 的 `Huawei` 等旧品牌需删除该行重新扫描加入。
  - 0.1 表格补上精简模式后的必填项变化（不必整表重写，但要与精简流程不矛盾）。
- 不写与本项目无关内容；不要引入 emoji。

**Steps:**
- [ ] 修改 3 个文件。
- [ ] 自检：`Select-String -Path aoto-dev-ops\docs\gui-manual.md,aoto-dev-ops\README.md -Pattern '1\.3\.0'` 无输出；`Get-Content aoto-dev-ops\VERSION` 为 `1.4.0`。

**验收：** 上述自检通过；手册步骤与 Task E 实际界面一致（对照 `PlanView.xaml` 的控件名/文案）。

---

### Task G：集成验证、独立复审、打包部署

**Steps:**
- [ ] `powershell -NoProfile -ExecutionPolicy Bypass -File build\Sync-Shared.ps1` 然后 `build\Test-SharedSync.ps1` → 0 漂移（记录项数）。
- [ ] `powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\tests\test-brand-detect.ps1` → 全过。
- [ ] `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target all -Test` → 全绿（共享层改动要求；耗时较长，允许后台执行并读日志）。
- [ ] 全支复查：独立 reviewer subagent 审阅 A–F 全部改动（列出 `git status`/`git diff` 涉及文件）对照 spec 与计划；发现问题回对应任务修复并复跑该任务测试。
- [ ] 写交付记录 `aoto-dev-ops/docs/superpowers/notes/2026-12-26-aoto-gui-simplified-mode.md`（范围、关键决定、验证命令与结果、待真机验收项）。
- [ ] 打包：`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\gui\pack-gui.ps1`；确认 zip 内包含 `gui/brands/h3c.brand.json`、`gui/brands/xorcore.brand.json`，且包内 `VERSION` 为 `1.4.0`。
- [ ] 部署：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target aoto`（若 GUI 在运行则先确认或 `-Force`），核对 `C:\aoto-dev-ops-gui\VERSION`=1.4.0、文件与 zip 一致。
- [ ] 全量回归触发（按用户流程：打包后自动跑）：确认上面 `-Target all -Test` 已完成（若在打包前已跑，仍需在最终改动定型后再跑一次）。

**验收：** 全部测试绿、打包/部署成功、复查无未决问题。

---

## 明确不做的（避免越界）
- 不做「生成计划+开始安装」合并按钮；不改 CLI/脚本契约；不改 `.worktrees`；不自动重置已有同名本机账号；不跨卷复制 ISO；不自动迁移旧 hosts.csv 品牌。
- 不写 git commit。
