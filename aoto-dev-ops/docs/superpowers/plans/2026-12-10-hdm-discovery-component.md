# HDM 发现组件（通用登录/扫描 BMC）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让 GUI 发现页能扫描到真实服务器；把“登录 + 扫描 BMC”固化为 `components/HdmDiscovery/` 通用组件，其他 HDM 工具可直接复用。

**Architecture:** 新增独立 PowerShell 组件 `components/HdmDiscovery/Invoke-HdmDiscovery.ps1` 作为唯一入口，内部复用 `vendor/` 的 Redfish/Brand 库与 `vendor/brands/` 品牌 profile，输出带 `scanned`/`summary` 的稳定 JSON 契约。CLI `discover` 以子进程方式桥接该组件；GUI 只通过 CLI 调用，新增范围/端口/超时输入、扫描明细表与取消能力。

**Tech Stack:** PowerShell 5.1、.NET 8 WPF（C#）、xUnit、System.Text.Json。

**Spec:** `docs/superpowers/specs/2026-12-10-hdm-discovery-component-design.md`

## Global Constraints

- GUI 只能通过 `Batch-OSDeploy.ps1 <command> -Json` 调 CLI，不得在 C# 中直接调用 vendor 函数。
- 口令只经环境变量注入（GUI→CLI 用 `AOTO_GUI_SECRET`，CLI→组件用 `AOTO_HDM_PASS`）；口令不得出现在命令行参数、JSON、UI 文本、日志与错误消息中。
- 所有落盘/UI 文本必须经 `LogRedactor.Redact`。
- 不得修改 `vendor/H3C-Redfish-Lib.ps1` 与 `vendor/H3C-Brand-Lib.ps1`；`components/HdmDiscovery/` 与 `vendor/` 必须保持 `../../vendor` 相对位置。
- 默认不做品牌过滤；只有 `-Brands` 显式传入时才过滤（大小写不敏感）。
- 发现结果默认只勾选 H3C，非候选行勾选框禁用。
- 组件默认禁用会话缓存（使用一次性临时路径，不读写用户默认缓存）。
- 发布版本升到 `1.2.1`；`_template.*` 不得进入发布包。

## Review Focus

1. `Ranges` 含裸 IPv4（无掩码）→ 组件自动补 `/32`，不得静默丢弃或扫描 0 个目标。
2. `Ranges` 含非法 CIDR 或超过 /22（>1024 地址）→ 退出码 2，错误信息回显非法值，不得回退扫描本机网段。
3. `PassEnv` 指向的环境变量缺失或为空 → 端口探测模式，不抛错，候选 `authRequired=true`。
4. 口令含 `'` `"` `$` 中文 → JSON/日志/错误消息中均不出现。
5. 旧 CLI 输出（只有 `candidates`，无 `scanned`/`summary`）→ GUI 仍能展示并允许勾选。
6. 0 候选 → 退出码 1，但 JSON 仍完整（GUI 可展示 `scanned` 失败原因与 `summary`）。

---

### Task 1: 补齐 `vendor/brands/` 并纳入两套打包

**Files:**
- Create: `vendor/brands/{_default,h3c,dell,hpe,huawei,inspur,lenovo,xorcore,_template}.brand.json`
- Create: `vendor/brands/{dell,hpe,_template}.brand.ps1`
- Modify: `pack.ps1`（vendor 复制段）
- Modify: `gui/pack-gui.ps1:196-238`
- Test: `tests/test-pack.ps1:47-62`

**Interfaces:**
- Consumes: 无。
- Produces: `vendor/brands/*.brand.json` 供 `H3C-Brand-Lib.ps1` 的 `$script:RfBrandLibDir/brands` 解析；`Get-RfBrandProfile -Brand 'H3C'` 返回非空 profile。

- [ ] **Step 1: 复制 12 个 profile 文件**

```powershell
$src = 'C:\Users\ganxin01\Documents\trae-work\ServerSystemTest\h3c-bios-config\scripts\brands'
$dst = 'C:\Users\ganxin01\Documents\trae-work\ServerSystemTest\aoto-dev-ops\vendor\brands'
New-Item -ItemType Directory -Path $dst -Force | Out-Null
Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
```

- [ ] **Step 2: 验证品牌 profile 可被解析**

Run:
```powershell
powershell -NoProfile -Command "& { . '.\vendor\H3C-Brand-Lib.ps1'; (Get-RfBrandProfile -Brand 'H3C').brand; (Get-RfBrandProfile -Brand 'Dell').brand }"
```
Expected: 输出两行 `H3C`、`Dell`（大小写以 profile 为准）。

- [ ] **Step 3: 在 `pack.ps1` 复制 brands（排除 `_template.*`）**

在现有 `vendor/*.ps1` 复制逻辑之后追加：

```powershell
$brandSource = Join-Path $root 'vendor/brands'
if (Test-Path -LiteralPath $brandSource -PathType Container) {
    $brandDest = Join-Path $staging 'vendor/brands'
    New-Item -ItemType Directory -Path $brandDest -Force | Out-Null
    Get-ChildItem -LiteralPath $brandSource -File | Where-Object { $_.Name -notlike '_template.*' } |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $brandDest $_.Name) -Force }
}
```

并在打包前加入必需条目校验（`$staging` 为实际暂存目录变量，按文件内既有命名调整）：

```powershell
foreach ($required in @('vendor/H3C-Redfish-Lib.ps1', 'vendor/H3C-Brand-Lib.ps1', 'vendor/brands/h3c.brand.json', 'vendor/brands/_default.brand.json')) {
    if (-not (Test-Path -LiteralPath (Join-Path $staging $required) -PathType Leaf)) {
        throw "发布包缺少必需文件：$required"
    }
}
```

- [ ] **Step 4: 在 `gui/pack-gui.ps1` 做同样处理**

把 `vendor` 复制改为“递归复制 `vendor/**/*.ps1` + `vendor/brands/*.brand.json` + `vendor/brands/*.brand.ps1`（排除 `_template.*`）”，并在 `$required` 数组中追加：

```powershell
'vendor/brands/h3c.brand.json',
'vendor/brands/_default.brand.json',
'vendor/brands/dell.brand.ps1'
```

- [ ] **Step 5: 扩展 `tests/test-pack.ps1` 的包内容断言**

在必需条目断言中加入：

```powershell
'vendor/brands/h3c.brand.json',
'vendor/brands/_default.brand.json'
```

并追加：

```powershell
Assert-True (@($entries | Where-Object { $_ -match '^vendor/brands/.+\.brand\.json$' }).Count -ge 8) '包内应包含品牌 profile'
Assert-True (@($entries | Where-Object { $_ -match '_template\.' }).Count -eq 0) '包内不得包含 _template 文件'
```

- [ ] **Step 6: 运行打包测试并提交**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-pack.ps1`
Expected: `test-pack: PASS`

```bash
git add vendor/brands pack.ps1 gui/pack-gui.ps1 tests/test-pack.ps1
git commit -m "feat(discovery): add vendor brand profiles and ship them in packages"
```

---

### Task 2: 新增 `components/HdmDiscovery` 通用组件

**Files:**
- Create: `components/HdmDiscovery/Invoke-HdmDiscovery.ps1`
- Create: `components/HdmDiscovery/HdmDiscovery.contract.md`
- Create: `components/HdmDiscovery/README.md`
- Test: `tests/test-hdm-discovery.ps1`

**Interfaces:**
- Consumes: `Get-RfBrandProfile`（仅间接，经 `Find-HdmScan`）、`Find-HdmScan`（`vendor/H3C-Redfish-Lib.ps1`）。
- Produces: 组件入口
  ```powershell
  Invoke-HdmDiscovery.ps1
    [-Ranges <string[]>] [-Ports <int[]>] [-TimeoutSec <int>] [-User <string>]
    [-PassEnv <string>] [-Brands <string[]>] [-SessionCachePath <string>]
    [-Json] [-ProbeScript <scriptblock>] [-LibDir <string>]
  ```
  JSON：
  ```json
  {
    "command": "discover",
    "ranges": ["192.168.1.0/24"],
    "candidates": [{ "ip": "", "port": 443, "brand": "", "base": "", "source": "", "authRequired": false }],
    "scanned": [{ "target": "1.2.3.4:443", "ip": "", "port": 443, "state": "open", "brand": "", "reason": "" }],
    "summary": { "hosts": 0, "targets": 0, "open": 0, "candidates": 0, "elapsedSec": 0 }
  }
  ```
  退出码：`0`=有候选；`1`=0 候选（JSON 仍完整）；`2`=参数/范围非法。

- [ ] **Step 1: 写失败测试 `tests/test-hdm-discovery.ps1`**

使用假探针 wrappers 在子进程中验证退出码与 JSON（`exit` 不能发生在测试进程内）：

```powershell
# tests/test-hdm-discovery.ps1
. "$PSScriptRoot/Bat-TestHelpers.ps1"

$root = Split-Path -Parent $PSScriptRoot
$component = Join-Path $root 'components/HdmDiscovery/Invoke-HdmDiscovery.ps1'
$tmp = Join-Path $env:TEMP ('hdm-discovery-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

$wrapper = Join-Path $tmp 'run.ps1'
$cachePath = Join-Path $tmp 'cache.json'
@'
param([string]$Component, [string]$Cache, [string[]]$Extra)
$probe = {
    param($t)
    switch ([string]$t.Ip) {
        '10.9.9.9'  { [pscustomobject]@{ Vendor = 'H3C';  AuthRequired = $false } }
        '10.9.9.10' { [pscustomobject]@{ Vendor = 'Dell'; AuthRequired = $true } }
        default     { $null }
    }
}
& $Component -Ranges @('10.9.9.9', '10.9.9.10', '10.9.9.11') -Ports @(443) -TimeoutSec 5 `
    -User 'admin' -PassEnv '' -SessionCachePath $Cache `
    -ProbeScript $probe -Json @Extra
exit $LASTEXITCODE
'@ | Set-Content -LiteralPath $wrapper -Encoding UTF8

function Invoke-Child {
    param([string[]]$Arguments)
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $wrapper @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
}

try {
    $run = Invoke-Child -Arguments @('-Component', $component, '-Cache', $cachePath)
    Assert-Equal $run.Code 0 $run.Output
    $json = $run.Output.Substring($run.Output.IndexOf('{'))
    $result = $json | ConvertFrom-Json
    Assert-Equal @($result.candidates).Count 2 '应发现 2 个候选'
    Assert-Equal @($result.scanned).Count 3 '应记录 3 个扫描目标'
    Assert-Equal $result.summary.targets 3 'summary.targets'
    Assert-Equal $result.summary.hosts 3 'summary.hosts'
    Assert-Equal $result.summary.open 2 'summary.open'
    Assert-Equal $result.summary.candidates 2 'summary.candidates'
    Assert-Equal (@($result.scanned | Where-Object { $_.ip -eq '10.9.9.11' })[0].state) 'closed'

    $filtered = Invoke-Child -Arguments @('-Component', $component, '-Cache', $cachePath, '-Extra', '-Brands', 'h3c')
    $fr = ($filtered.Output.Substring($filtered.Output.IndexOf('{'))) | ConvertFrom-Json
    Assert-Equal @($fr.candidates).Count 1 '品牌过滤应只留 H3C'
    Assert-Equal (@($fr.scanned | Where-Object { $_.ip -eq '10.9.9.10' })[0].state) 'filtered'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-hdm-discovery.ps1`
Expected: FAIL（组件文件不存在）。

- [ ] **Step 3: 实现组件入口**

`Invoke-HdmDiscovery.ps1` 关键实现约定：

- 参数默认值：`$Ranges=@()`、`$Ports=@(443,80)`、`$TimeoutSec=0`、`$PassEnv='AOTO_GUI_SECRET'`、`$Brands=@()`、`$SessionCachePath=''`、`$LibDir=''`。
- `$LibDir` 为空时取 `Join-Path $PSScriptRoot '..\..\vendor'`；`H3C-Redfish-Lib.ps1` 不存在时 `throw` 并 `exit 2`。
- 范围规范化：按 `[,;\s]+` 拆分每个 `-Ranges` 元素；裸 IPv4 追加 `/32`；用 `ConvertFrom-HdmCidr` 校验，非法则 `Write-Error "非法扫描范围：<原值>"` 后 `exit 2`；`Get-HdmCidrHostRange` 计算 `Count`，`> 1024` 时输出与 vendor 一致的中文提示并 `exit 2`。
- 超时：显式 `-TimeoutSec>0` 用它；否则显式 `Ranges` 用 `90`，自动网段用 `15`。
- 口令：仅从 `$env:<PassEnv>` 读取；变量不存在/为空则 `$pass=''`。
- 会话缓存：未传 `-SessionCachePath` 时用 `%TEMP%\aoto-hdm-discovery-nocache-<PID>.json`，并设 `$env:H3C_NO_SESSION_CACHE='1'`（组件进程内，退出即消失）。
- `Ranges` 非空时调用 `Find-HdmScan ... -CommonTargets @()`，避免扫描常用默认地址。
- 映射 `scanned`：
  - `Found=true` → `state=open`，`brand=Vendor`。
  - `Status='未响应'` → `closed`。
  - `Status='未扫描（超时）'` → `error`，`reason='未扫描（超时）'`。
  - `Status='端口开放，非 BMC 或认证失败'` → `open`，`reason=Status`。
- `-Brands` 非空时按大小写不敏感包含匹配过滤 `candidates`；被过滤候选对应的 `scanned` 行改为 `state='filtered'`、`reason='品牌不匹配'`。
- `summary.hosts` = `scanned` 去重 IP 数（无 `scanned` 时用候选 IP 数）；`targets`=`scanned.Count`；`open`=`state=open` 行数；`elapsedSec` 保留 1 位小数。
- `-Json` 时只输出一个 `ConvertTo-Json -Depth 6` 对象（第 0 列开始），随后按候选数 `exit 1/0`。

- [ ] **Step 4: 补齐契约文档与复用说明**

`HdmDiscovery.contract.md` 写清参数表、JSON 字段、退出码、口令环境变量语义、目录相对位置要求；`README.md` 给出两个调用示例（本仓库路径、复制到其他工具后的 `-LibDir` 覆盖方式）。

- [ ] **Step 5: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-hdm-discovery.ps1`
Expected: 退出码 0，无断言失败。

- [ ] **Step 6: 提交**

```bash
git add components/HdmDiscovery tests/test-hdm-discovery.ps1
git commit -m "feat(discovery): add reusable HDM discovery component"
```

---

### Task 3: CLI `discover` 桥接组件并扩展 JSON

**Files:**
- Modify: `scripts/Bat-Common.ps1`（`ConvertFrom-BatCliArgs` 参数白名单）
- Modify: `Batch-OSDeploy.ps1`（`Invoke-DiscoverCommand`）
- Test: `tests/test-discover-cli.ps1`（新建）

**Interfaces:**
- Consumes: Task 2 的组件入口与 JSON 契约。
- Produces: `Batch-OSDeploy.ps1 discover -User <u> [-Pass <p>] [-Brands a,b] [-Subnets <cidrs>] [-Ports <p1,p2>] [-TimeoutSec <n>] [-Json]`；JSON 与组件一致（含 `command='discover'`）。

- [ ] **Step 1: 写失败测试 `tests/test-discover-cli.ps1`**

```powershell
# tests/test-discover-cli.ps1
. "$PSScriptRoot/Bat-TestHelpers.ps1"

$root = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $root 'Batch-OSDeploy.ps1'

function Invoke-Cli {
    param([string[]]$Arguments)
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $cli @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
}

$mock = Invoke-Cli -Arguments @('discover', '-Mock', '-User', 'admin', '-Json')
Assert-Equal $mock.Code 0 $mock.Output
$mockJson = $mock.Output.Substring($mock.Output.IndexOf('{')) | ConvertFrom-Json
Assert-Equal @($mockJson.candidates).Count 2 'mock 候选数'
Assert-Equal @($mockJson.scanned).Count 2 'mock 扫描明细数'
Assert-Equal $mockJson.summary.candidates 2 'mock summary'

$real = Invoke-Cli -Arguments @('discover', '-User', 'admin', '-Subnets', '127.0.0.1/32', '-Ports', '1', '-TimeoutSec', '3', '-Json')
Assert-Equal $real.Code 1 $real.Output
$realJson = $real.Output.Substring($real.Output.IndexOf('{')) | ConvertFrom-Json
Assert-Equal $realJson.command 'discover' 'command 字段'
Assert-Equal @($realJson.scanned).Count 1 '应记录 1 个扫描目标'
Assert-Equal $realJson.summary.targets 1 'summary.targets'

$env:AOTO_GUI_SECRET = 'S3cret-不该出现'
$bad = Invoke-Cli -Arguments @('discover', '-User', 'admin', '-Subnets', '10.0.0.0/16', '-Json')
Assert-Equal $bad.Code 2 '非法范围应退出 2'
Assert-True ($bad.Output -notmatch 'S3cret-不该出现') '错误输出不得包含口令'
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover-cli.ps1`
Expected: FAIL（`-Subnets` 等参数未识别，mock 缺 `scanned`）。

- [ ] **Step 3: 扩展参数白名单**

在 `ConvertFrom-BatCliArgs` 中把 `Subnets`、`Ports` 加入字符串参数集合，把 `TimeoutSec` 加入整数参数集合（保持 `Ports` 为字符串，由 CLI 拆分）。

- [ ] **Step 4: 重写 `Invoke-DiscoverCommand`**

- 解析 `Subnets`（保留逗号分隔原文）、`Ports`（拆分为 `int[]`）、`TimeoutSec`（`int`）。
- Mock 分支输出包含 `candidates`、`scanned`（由候选生成 `state='open'` 行）、`summary`。
- 真实分支：
  1. `Import-BatVendorForRealRun`（保留“缺少 vendor 即 exit 2”的既有行为）。
  2. 校验组件存在：`components/HdmDiscovery/Invoke-HdmDiscovery.ps1`，缺失则 `throw '前置条件不满足：缺少 HDM 发现组件'`。
  3. `$env:AOTO_HDM_PASS = $pass`，用 `try/finally` 恢复。
  4. 子进程调用：`powershell -NoProfile -ExecutionPolicy Bypass -File <component> -User <u> -PassEnv AOTO_HDM_PASS [-Brands <逗号串>] [-Ranges <每段一个 token>] [-Ports <每个端口一个 token>] [-TimeoutSec <n>] -Json 2>&1`。
     - 数组参数必须按 token 展开：`-Ranges 10.0.0.0/24 10.0.1.0/24`、`-Ports 443 80`；单个 `443,80` token 在 `-File` 模式下不会绑定为 `int[]`。
     - `-Brands` 传逗号串（组件自行拆分，大小写不敏感）。
  5. 组件退出码 2 → 原样写入 stderr 并 `$script:CliExitCode=2`；0/1 → 输出组件 JSON（`-Json` 时原样输出，文本模式解析后打印候选表），退出码沿用 1/0。
- 删除 CLI 侧重复的品牌 `-like` 过滤，改为把 `-Brands` 透传给组件。

- [ ] **Step 5: 运行 CLI 与全量 PS 测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover-cli.ps1`
Expected: 全部断言通过。

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-tests.ps1`
Expected: 全部 `PASS`。

- [ ] **Step 6: 提交**

```bash
git add Batch-OSDeploy.ps1 scripts/Bat-Common.ps1 tests/test-discover-cli.ps1
git commit -m "feat(discovery): bridge CLI discover to the reusable component"
```

---

### Task 4: GUI Core 模型、解析与参数构造

**Files:**
- Modify: `gui/src/AotoDevOpsGui.Core/Models/DiscoverResult.cs`
- Create: `gui/src/AotoDevOpsGui.Core/Models/DiscoverRow.cs`
- Create: `gui/src/AotoDevOpsGui.Core/Parsing/DiscoverParser.cs`
- Create: `gui/src/AotoDevOpsGui.Core/Net/LocalSubnetProvider.cs`
- Modify: `gui/src/AotoDevOpsGui.Core/Cli/CliArgBuilder.cs`
- Modify: `gui/src/AotoDevOpsGui.Core/Cli/BatchCliClient.cs`
- Test: `gui/tests/AotoDevOpsGui.Tests/Cli/CliArgBuilderTests.cs`
- Test: `gui/tests/AotoDevOpsGui.Tests/Parsing/DiscoverParserTests.cs`
- Test: `gui/tests/AotoDevOpsGui.Tests/Models/DiscoverRowBuilderTests.cs`
- Test: `gui/tests/AotoDevOpsGui.Tests/Net/LocalSubnetProviderTests.cs`
- Test fixture: `gui/tests/AotoDevOpsGui.Tests/Fixtures/discover-scanned.json`
- Modify: `gui/tests/AotoDevOpsGui.Tests/Integration/CliIntegrationTests.cs`（`Discover_MockJson_ReturnsTwoCandidates` 追加 `Scanned`/`Summary` 断言）

**Interfaces:**
- Consumes: CLI 输出（Task 3）。
- Produces:
  ```csharp
  // DiscoverResult.cs（沿用现有 IReadOnlyList + init 风格）
  public sealed class DiscoverScan { public string Target {get;init;} = ""; public string Ip {get;init;} = ""; public int Port {get;init;} public string State {get;init;} = ""; public string Brand {get;init;} = ""; public string Reason {get;init;} = ""; }
  public sealed class DiscoverSummary { public int Hosts {get;init;} public int Targets {get;init;} public int Open {get;init;} public int Candidates {get;init;} public double ElapsedSec {get;init;} }
  // DiscoverCandidate 追加：public bool AuthRequired {get;init;}
  // DiscoverResult 追加：
  //   public IReadOnlyList<DiscoverScan> Scanned {get;init;} = Array.Empty<DiscoverScan>();
  //   public DiscoverSummary? Summary {get;init;}
  //   public IReadOnlyList<string> Ranges {get;init;} = Array.Empty<string>();

  public static class DiscoverParser { public static DiscoverResult Parse(string? stdout); }

  public sealed class DiscoverRow : INotifyPropertyChanged {
      public string Target/Ip/Brand/Base/Source/State/Reason/StatusText {get;}
      public int Port {get;}
      public bool IsCandidate/CanSelect {get;}
      public bool IsSelected {get;set;}
  }
  public static class DiscoverRowBuilder { public static IReadOnlyList<DiscoverRow> Build(DiscoverResult result); }

  public static class LocalSubnetProvider {
      public static IReadOnlyList<string> GetLocalSubnets();
      public static bool IsVirtualAdapter(string name);
      public static string ToSlash24(IPAddress address);
  }

  // CliArgBuilder（现有参数顺序不变，追加可选参数）
  public IReadOnlyList<string> BuildDiscover(string user, IEnumerable<string>? brands,
      string? subnets = null, string? ports = null, int? timeoutSec = null);

  // BatchCliClient（返回类型保持 Task<ProcessResult>，由 GUI 侧解析 JSON；参数追加在 ct 之后）
  public Task<ProcessResult> DiscoverAsync(string user, IEnumerable<string>? brands,
      string? secret, ProcessRunnerOptions? options = null, CancellationToken ct = default,
      string? subnets = null, string? ports = null, int? timeoutSec = null);
  ```

- [ ] **Step 1: 写失败的 Core 测试**

`DiscoverParserTests`：
```csharp
[Fact]
public void Parse_NewContract_ReadsScannedAndSummary() { /* 读 Fixtures/discover-scanned.json，断言 Scanned.Count==3、Summary.Targets==3、Ranges[0]=="10.9.9.0/24" */ }

[Fact]
public void Parse_LegacyJson_LeavesScannedEmpty() { /* 只有 candidates 的 JSON，断言 Scanned 为空且 Candidates.Count==2 */ }
```

`DiscoverRowBuilderTests`：
```csharp
[Fact]
public void Build_DefaultSelectsOnlyH3C() { /* H3C/Dell 两候选 → H3C IsSelected=true CanSelect=true；Dell IsSelected=false CanSelect=true */ }

[Fact]
public void Build_ClosedAndFilteredRowsCannotSelect() { /* state=closed / filtered 且无候选 → CanSelect=false，StatusText 分别为 关闭/已过滤 */ }

[Fact]
public void Build_LegacyResult_SynthesizesRowsFromCandidates() { /* Scanned 为空 → 行数==候选数，全部可选 */ }
```

`LocalSubnetProviderTests`：
```csharp
[Theory]
[InlineData("Hyper-V Virtual Ethernet Adapter", true)]
[InlineData("VMware Network Adapter VMnet8", true)]
[InlineData("VirtualBox Host-Only Network", true)]
[InlineData("vEthernet (WSL)", true)]
[InlineData("Bluetooth Network Connection", true)]
[InlineData("以太网", false)]
[InlineData("WLAN", false)]
public void IsVirtualAdapter_MatchesExpected(string name, bool expected) => Assert.Equal(expected, LocalSubnetProvider.IsVirtualAdapter(name));

[Fact]
public void ToSlash24_MasksLastOctet() => Assert.Equal("192.168.1.0/24", LocalSubnetProvider.ToSlash24(IPAddress.Parse("192.168.1.77")));
```

`CliArgBuilderTests` 更新/新增：
```csharp
[Fact]
public void BuildDiscover_IncludesRangesPortsTimeoutAndOmitsBrands() { /* 断言参数序列包含 -Subnets、-Ports、-TimeoutSec，且不包含 -Brands */ }

[Fact]
public void BuildDiscover_OmitsOptionalArgsWhenNull() { /* 只传 user → 不出现 -Subnets/-Ports/-TimeoutSec/-Brands */ }
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File gui/run-gui-tests.ps1`
Expected: 编译失败或新测试失败（类型/方法不存在）。

- [ ] **Step 3: 实现模型与解析**

- `DiscoverParser.Parse` 调用 `JsonResultParser.Parse<DiscoverResult>(stdout)`，并把 `Candidates`、`Scanned`、`Ranges` 的 `null` 归一为空列表（属性为 init-only，用新实例复制字段实现）。
- `DiscoverRowBuilder.Build` 按 Spec：`Scanned` 为空时由候选合成行；否则按 `ip+port` 关联候选；`StatusText` 映射 `open→开放`、`closed→关闭`、`filtered→已过滤`、其它→`异常`；`CanSelect=候选存在`；`IsSelected` 默认 `Brand.Equals("H3C", OrdinalIgnoreCase)`。
- `IsSelected` 触发 `INotifyPropertyChanged`，供“全选/全不选”刷新 UI。

- [ ] **Step 4: 扩展 `CliArgBuilder` 与 `BatchCliClient`**

- `BuildDiscover` 在 `-User` 后按顺序追加：`-Subnets`（非空）、`-Ports`（非空）、`-TimeoutSec`（有值），最后 `-Json`；不再默认追加 `-Brands`。
- `DiscoverAsync` 把新参数透传给 `BuildDiscover`，其余行为（env 注入口令、取消、退出码 2 抛 `CliCommandException`）保持不变。

- [ ] **Step 5: 运行 GUI 单测**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File gui/run-gui-tests.ps1`
Expected: 全部通过。

- [ ] **Step 6: 提交**

```bash
git add gui/src/AotoDevOpsGui.Core gui/tests/AotoDevOpsGui.Tests
git commit -m "feat(gui): parse discovery details and build range-aware discover args"
```

---

### Task 5: GUI 发现页输入、明细表与取消

**Files:**
- Modify: `gui/src/AotoDevOpsGui/Views/DiscoverView.xaml`
- Modify: `gui/src/AotoDevOpsGui/Views/DiscoverView.xaml.cs`

**Interfaces:**
- Consumes: Task 4 的 `DiscoverRowBuilder`、`DiscoverParser`、`LocalSubnetProvider`、扩展后的 `BatchCliClient.DiscoverAsync`。
- Produces: 发现页 UI：范围/端口/超时输入、`scanned` 明细、仅 H3C 默认勾选、取消扫描、0 结果 summary 与排查建议。

- [ ] **Step 1: XAML 增加参数区与状态区**

在标题行与结果表之间加入一行 `WrapPanel`：
- `RangesBox`（宽 320，提示“CIDR 或 IPv4，逗号分隔；留空=本机网段”）
- `PortsBox`（宽 100，默认文本 `443,80`）
- `TimeoutBox`（宽 70，提示“秒，留空=默认”）
- `FillLocalButton`（“填入本机网段”，`Click="OnFillLocalClick"`）
- `DiscoverButton`、`CancelButton`（“取消”，`IsEnabled="False"`，`Click="OnCancelClick"`）
- `SelectAllButton`（“全选”）、`SelectNoneButton`（“全不选”）
- `StatusText`、`TimerText`

结果表列改为：勾选框（`DataGridTemplateColumn`，`CheckBox IsChecked="{Binding IsSelected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" IsEnabled="{Binding CanSelect}"`）、IP、端口、品牌、状态（`StatusText`）、说明（`Reason`）、来源（`Source`）。

- [ ] **Step 2: 代码后置改造**

- `_rows` 改为 `ObservableCollection<DiscoverRow>`，`CandidatesGrid.ItemsSource` 绑定保持不变。
- `Initialize` 末尾：若 `RangesBox.Text` 为空，则填入 `string.Join(",", LocalSubnetProvider.GetLocalSubnets())`。
- `OnDiscoverClick`：
  - 校验 `PortsBox`（1–65535）、`TimeoutBox`（5–600，可空）；非法时 `Growl.Warning` 并返回。
  - 调用 `client.DiscoverAsync(user, brands: null, _state.Secret, options, _cts.Token, subnets: RangesBox.Text.Trim(), ports: PortsBox.Text.Trim(), timeoutSec: <解析后的 int?>)`。
  - 退出码为 0 或 1 时都用 `DiscoverParser.Parse(result.StdOut)` + `DiscoverRowBuilder.Build` 填充表格并展示 `scanned`/`summary`；其他退出码走既有失败分支。
  - 删除 `BuildBrandFilter` 与固定 `-Brands` 相关代码。
  - `Summary` 非空时显示：`"扫描 {targets} 个目标（{hosts} 个主机），开放 {open}，候选 {candidates}，用时 {elapsedSec:F1} 秒。"`
  - 0 候选时追加建议：`"未发现候选 BMC。请检查：扫描范围是否正确、BMC 管理口是否在同网段、443/80 是否被防火墙拦截、BMC 凭据是否匹配。"`
- `OnFillLocalClick`：填入本机网段；为空时提示。
- `OnSelectAllClick` / `OnSelectNoneClick`：遍历 `CanSelect` 行设置 `IsSelected`。
- `OnCancelClick`：调用 `_cts?.Cancel()`，`StatusText` 显示“正在取消…”。
- `_timer`（`DispatcherTimer`，1 秒）+ `Stopwatch`：扫描期间更新 `"已用时 {n} 秒"`；`SetBusy(true/false)` 控制按钮可用性与计时器启停。
- `OnAddToHostsClick`：改为收集 `Rows.Where(r => r.IsSelected && r.CanSelect)`；其余写 CSV/去重逻辑保持不变。
- 删除 `DiscoverCandidateRow` 与固定 `-Brands` 相关代码。

- [ ] **Step 3: 构建 GUI**

Run: `dotnet build gui/AotoDevOpsGui.sln -c Release --nologo`
Expected: 0 errors。

- [ ] **Step 4: 手动冒烟（可选，无真实 BMC 时跳过）**

启动 exe，确认：范围框已自动填入本机网段；点击“扫描”后计时器跳动、可取消；结果表状态列显示“开放/关闭”；仅 H3C 行默认勾选；“加入 hosts.csv”只写入勾选行。

- [ ] **Step 5: 提交**

```bash
git add gui/src/AotoDevOpsGui/Views/DiscoverView.xaml gui/src/AotoDevOpsGui/Views/DiscoverView.xaml.cs
git commit -m "feat(gui): add discovery range inputs, scan details and cancel"
```

---

### Task 6: 版本 1.2.1、文档与整包验证

**Files:**
- Modify: `VERSION`
- Modify: `docs/operation-manual.md`（发现章节）
- Modify: `README.md`（如包含发现命令说明）
- Modify: `tests/test-pack.ps1`（如版本相关断言存在）

**Interfaces:**
- Consumes: Task 1–5 全部产物。
- Produces: `dist/aoto-dev-ops-gui-v1.2.1.zip`、`dist/aoto-dev-ops-gui.zip`、`dist/h3c-batch-osdeploy-v1.2.1.zip`。

- [ ] **Step 1: 升版本**

`VERSION` 内容改为 `1.2.1`；若 `gui/src/AotoDevOpsGui/AotoDevOpsGui.csproj` 显式写死版本，同步更新。

- [ ] **Step 2: 更新发现章节文档**

补充：默认扫描本机网段、可手动输入 CIDR/IP、`-Subnets/-Ports/-TimeoutSec` 示例、0 候选排查建议、组件目录与复用方式（引用 `components/HdmDiscovery/README.md`）。

- [ ] **Step 3: 全量 PS 测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-tests.ps1`
Expected: 全部 `PASS`。

- [ ] **Step 4: GUI 单元与构建**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File gui/run-gui-tests.ps1`
Expected: `Passed!` 且 0 failed。

Run: `dotnet build gui/AotoDevOpsGui.sln -c Release --nologo`
Expected: 0 errors。

- [ ] **Step 5: 打包**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File gui/pack-gui.ps1`
Expected: 生成 `dist/aoto-dev-ops-gui.zip` 与 `dist/aoto-dev-ops-gui-v1.2.1.zip`。

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1`
Expected: 生成 `dist/h3c-batch-osdeploy.zip` 与 `dist/h3c-batch-osdeploy-v1.2.1.zip`。

- [ ] **Step 6: 提交**

```bash
git add VERSION docs/operation-manual.md README.md
git commit -m "chore(release): bump version to 1.2.1 and document discovery inputs"
```
