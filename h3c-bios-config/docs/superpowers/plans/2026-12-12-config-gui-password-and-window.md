# 配置 GUI：简单密码创建账号失败 + 配置页窗口溢出 修复 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让配置页窗口在任何常见分辨率/缩放下完整落在工作区内且居中可拖动，并在设备允许时一键先关密码复杂度再建/改账号、失败时透出真实原因。

**Architecture:** 分两个相互独立的子系统。(A) GUI 尺寸收敛：在 `H3CConfigGui.Core` 新增纯函数 `WindowSizing.Fit`，`ConfigWindow` 构造时按其结果设 `Width/Height`，XAML 补最小尺寸。(B) 脚本层密码复杂度：给共享 lib 的 PATCH 加 ETag/If-Match 通道、补齐标准品牌兜底候选、把真实 API 错误与人工步骤同时透出、把「密码含用户名」翻译成可读提示。**本计划当前只执行子系统 A**；子系统 B 与另一会话（xorcore 目录任务）修改同一批共享文件，按用户决定延后到对方合并后执行。

**Tech Stack:** C# / .NET 8（WPF, xUnit 2.9.2）；PowerShell 5.1（curl.exe 承载 HTTP）；共享 PS 库物化机制 `build/Sync-Shared.ps1`。

**Spec:** [2026-12-12-config-gui-password-and-window-design.md](file:///c:/Users/ganxin01/Documents/trae-work/ServerSystemTest/h3c-bios-config/docs/superpowers/specs/2026-12-12-config-gui-password-and-window-design.md)

## Global Constraints

- 保持脚本对外接口不变（参数名/顺序/默认值），GUI 调参不受影响。
- 脚本改动须按「函数所在 lib」同步文档行号引用（`H3C-Redfish-Lib.ps1` 与 `H3C-Config.ps1` 分别计行）。
- 共享层纪律：`scripts/H3C-Redfish-Lib.ps1` 是 `shared/powershell/H3C-Redfish-Lib.ps1` 的物化副本。任何该文件的改动只落 `shared/powershell/` canonical，然后 `cwd = c:\Users\ganxin01\Documents\trae-work\ServerSystemTest` 执行
  `powershell -NoProfile -ExecutionPolicy Bypass -File build/Sync-Shared.ps1` 与
  `powershell -NoProfile -ExecutionPolicy Bypass -File build/Test-SharedSync.ps1`（退出码必须为 0）。
  `scripts/H3C-Config.ps1` **不在映射表内**，可直接修改。
- 不改登录页、FRU 页窗口行为；不改账号数据模型、Excel 模板/导入导出格式、结果 JSON 结构。
- 不自动改写用户密码；不绕过设备策略。
- 版本：`gui/VERSION` 现在工作树为 `1.13.4`（未提交）。**不得写死版本号**，打包前读取当时 `gui/VERSION` 与实际合并结果对齐（FRU-gui-fixes 会话计划改为 `1.14.0`），再产出内容一致的双 zip。
- If-Match 只用于复杂度相关 PATCH，不改变 `Patch-Rf` 对其它写入（BIOS/网络/协议）的默认行为。
- 仅收敛 `ConfigWindow` 尺寸，登录页不动。

## Review Focus

- 极小工作区（工作区 − 2×边距 < 最小宽高）：窗口必须仍 **不低于最小宽高**，且宽高为正有限值，不得出现 0/负值。
- 首选尺寸小于最小尺寸：必须向上收敛到最小尺寸。
- 独立裁剪（不等比）：宽富余、高不足时，宽保持首选、仅高压到工作区内；验证不要出现等比缩放。
- Core 纯净性：`H3CConfigGui.Core` 不得引入 WPF（`SystemParameters` 等），以保证 `net8.0` 单测可跑；工作区取值只允许出现在 WPF 层调用方。
- 小屏 + 125% 缩放下 `CenterScreen` 居中后标题栏可见：由「高度 ≤ 工作区高」+ 最小高度保证，回归时目视确认。

---

## 子系统 A（本次执行）

### Task 1: `WindowSizing.Fit` 纯函数 + 单测

**Files:**
- Create: `gui/src/H3CConfigGui.Core/WindowSizing.cs`
- Test: `gui/tests/H3CConfigGui.Tests/WindowSizingTests.cs`

**Interfaces:**
- Produces:
  - `H3CConfigGui.Core.WindowSizing.DefaultMargin` → `const double = 40d`
  - `H3CConfigGui.Core.WindowSizing.Fit(double preferredWidth, double preferredHeight, double workAreaWidth, double workAreaHeight, double margin, double minWidth, double minHeight)` → `(double Width, double Height)`（宽、高各自独立收敛，不做等比）

- [ ] **Step 1: 写失败测试**

创建 `gui/tests/H3CConfigGui.Tests/WindowSizingTests.cs`（namespace `H3CConfigGui.Tests`，`xUnit` 为全局 using，无需再 `using Xunit`）：

```csharp
using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class WindowSizingTests
{
    [Fact]
    public void Fit_1080pAt125_HeightClampedToWorkArea()
    {
        // 1536×824 工作区（1080p@125%）→ 高收敛到 824-2×40=744，宽不超上限保持首选
        var (w, h) = WindowSizing.Fit(1100, 920, 1536, 824, 40, 900, 600);
        Assert.Equal(1100, w);
        Assert.Equal(744, h);
        Assert.True(h <= 824 - 2 * 40);
    }

    [Fact]
    public void Fit_LargeWorkArea_KeepsPreferred()
    {
        var (w, h) = WindowSizing.Fit(1100, 920, 3840, 2000, 40, 900, 600);
        Assert.Equal(1100, w);
        Assert.Equal(920, h);
    }

    [Fact]
    public void Fit_TinyWorkArea_NotBelowMinimum()
    {
        // 工作区减去边距后小于最小尺寸 → 退化为最小宽高，不得更小
        var (w, h) = WindowSizing.Fit(1100, 920, 400, 400, 40, 900, 600);
        Assert.Equal(900, w);
        Assert.Equal(600, h);
    }

    [Fact]
    public void Fit_PreferredBelowMinimum_ClampsUp()
    {
        // 首选小于最小 → 向上收敛到最小
        var (w, h) = WindowSizing.Fit(500, 300, 1920, 1040, 40, 900, 600);
        Assert.Equal(900, w);
        Assert.Equal(600, h);
    }

    [Fact]
    public void Fit_AxesIndependent_NoAspectPreservation()
    {
        // 宽很富余、高不足：宽保持首选、仅高压到工作区（验证不是等比缩放）
        var (w, h) = WindowSizing.Fit(2000, 920, 1920, 700, 40, 900, 600);
        Assert.Equal(1840, w); // 1920-2×40
        Assert.Equal(620, h);  // 700-2×40
    }
}
```

- [ ] **Step 2: 运行确认失败**

Run（cwd = `h3c-bios-config\gui`）: `dotnet test tests\H3CConfigGui.Tests\H3CConfigGui.Tests.csproj -c Release --filter WindowSizingTests`
Expected: FAIL 编译错误（`WindowSizing` 不存在）。

- [ ] **Step 3: 实现 `WindowSizing`**

创建 `gui/src/H3CConfigGui.Core/WindowSizing.cs`（namespace `H3CConfigGui.Core`，`public static class`，纯 BCL，不得 `using System.Windows`）：

```csharp
namespace H3CConfigGui.Core;

/// <summary>
/// 窗口尺寸收敛：把首选宽高各自独立收敛到 [最小值, 工作区-2×边距]，不做等比缩放。
/// 工作区减去边距后小于最小值时退化为最小值，保证窗口不低于可用下限。
/// </summary>
public static class WindowSizing
{
    /// <summary>默认边距（DIP）：窗口在水平/垂直方向各边预留的量。</summary>
    public const double DefaultMargin = 40d;

    public static (double Width, double Height) Fit(
        double preferredWidth, double preferredHeight,
        double workAreaWidth, double workAreaHeight,
        double margin, double minWidth, double minHeight)
        => (ClampAxis(preferredWidth, workAreaWidth, margin, minWidth),
            ClampAxis(preferredHeight, workAreaHeight, margin, minHeight));

    private static double ClampAxis(double preferred, double workArea, double margin, double minimum)
    {
        var max = Math.Max(minimum, workArea - 2 * margin);
        return Math.Min(Math.Max(preferred, minimum), max);
    }
}
```

- [ ] **Step 4: 运行确认通过**

Run（cwd = `h3c-bios-config\gui`）: `dotnet test tests\H3CConfigGui.Tests\H3CConfigGui.Tests.csproj -c Release --filter WindowSizingTests`
Expected: PASS（5 个用例全绿）。

- [ ] **Step 5: 提交**

```bash
cd h3c-bios-config
git add gui/src/H3CConfigGui.Core/WindowSizing.cs gui/tests/H3CConfigGui.Tests/WindowSizingTests.cs
git commit -m "feat(gui): 新增窗口尺寸收敛纯函数 WindowSizing.Fit

- 原因：配置页固定 920 高在 1080p@125% 下被顶出屏幕，标题栏不可见
- 改动：新增宽高独立收敛的纯函数（收敛到 [最小, 工作区-2×边距]）及 5 个单测
- 影响：仅新增 Core 纯函数与测试，不动共享 PS 库与打包版本"
```

---

### Task 2: `ConfigWindow` 接入尺寸收敛

**Files:**
- Modify: `gui/src/H3CConfigGui/ConfigWindow.xaml:1-10`（根元素补 `MinWidth`/`MinHeight`）
- Modify: `gui/src/H3CConfigGui/ConfigWindow.xaml.cs:39-51`（构造函数内按 `SystemParameters.WorkArea` 收敛尺寸）

**Interfaces:**
- Consumes: Task 1 的 `WindowSizing.Fit` 与 `WindowSizing.DefaultMargin`。
- Produces: 无（终端集成点）。

- [ ] **Step 1: XAML 根元素补最小尺寸**

将 `gui/src/H3CConfigGui/ConfigWindow.xaml` 根 `hc:Window` 的尺寸行由：

```xml
           Width="1100" Height="920"
           WindowStartupLocation="CenterScreen"
```

改为：

```xml
           Width="1100" Height="920"
           MinWidth="900" MinHeight="600"
           WindowStartupLocation="CenterScreen"
```

（`Width/Height` 保留作为「首选尺寸」；`WindowStartupLocation=CenterScreen` 不变。）

- [ ] **Step 2: 构造函数内收敛尺寸**

在 `gui/src/H3CConfigGui/ConfigWindow.xaml.cs` 构造函数 `InitializeComponent();` 之后（`Context = context;` 前后均可，建议紧跟 `InitializeComponent()`）插入：

```csharp
        // 按主屏工作区收敛首选尺寸：避免 1080p@125% 下窗口被顶出屏幕、标题栏不可见
        var workArea = SystemParameters.WorkArea;
        var fit = WindowSizing.Fit(Width, Height, workArea.Width, workArea.Height,
            WindowSizing.DefaultMargin, MinWidth, MinHeight);
        Width = fit.Width;
        Height = fit.Height;
```

（文件顶部已有 `using System.Windows;` 与 `using H3CConfigGui.Core;`，无需新增 using。`SystemParameters` 只出现在此 WPF 层，Core 保持纯净。）

- [ ] **Step 3: 编译验证**

Run（cwd = `h3c-bios-config\gui`）: `dotnet build H3CConfigGui.sln -c Release`
Expected: 构建成功，0 error。

- [ ] **Step 4: 回归 GUI 单测（确认 Core 未被污染，全部通过）**

Run（cwd = `h3c-bios-config\gui`）: `dotnet test H3CConfigGui.sln -c Release`
Expected: 全部 PASS（含 Task 1 的 5 个用例与既有用例）。

- [ ] **Step 5: 提交**

```bash
cd h3c-bios-config
git add gui/src/H3CConfigGui/ConfigWindow.xaml gui/src/H3CConfigGui/ConfigWindow.xaml.cs
git commit -m "fix(gui): 配置页窗口按工作区收敛尺寸并补最小宽高

- 原因：固定 920 高在 1080p@125% 下 CenterScreen 居中后顶部为负，标题栏被顶出屏幕
- 改动：ConfigWindow 构造时按 SystemParameters.WorkArea 收敛宽高；XAML 加 MinWidth=900/MinHeight=600
- 影响：仅配置页窗口；登录页/FRU 页不动；不改共享 PS 库与版本"
```

---

## 子系统 B 脚手架（本次执行 — 隔离 git worktree）

> **背景：** 子系统 B 依赖的共享文件（`shared/powershell/H3C-Redfish-Lib.ps1`、`scripts/H3C-Config.ps1`、`tests/Mock-Redfish-Server.ps1`）被 xorcore 会话占用。经用户决定，本次**只在隔离 git worktree 中**完成「不碰共享 lib」的 mock 侧脚手架：给 mock 加一个独立开关，令 `AccountService/PasswordPolicy` 的 PATCH 强制 `If-Match`。**本任务绝不触碰 `shared/powershell/H3C-Redfish-Lib.ps1` 与 `scripts/H3C-Config.ps1`。**
>
> - worktree 分支：`feat/config-gui-password-scaffold`（基于 `feat/multi-brand-redfish` 提交 `854e99d`）。
> - worktree 路径：`c:\Users\ganxin01\Documents\trae-work\ServerSystemTest-scaffold`。
> - 所有命令 cwd = 该 worktree 下的 `c:\Users\ganxin01\Documents\trae-work\ServerSystemTest-scaffold\h3c-bios-config`。
> - 完成后待 xorcore 会话落地，再把该分支合并回 `feat/multi-brand-redfish`（预期冲突仅在 mock 参数块相邻行，易解）。

### Task 3: Mock `AccountService/PasswordPolicy` If-Match 强校验（脚手架）

**Files:**
- Modify: `tests/Mock-Redfish-Server.ps1`（新增独立开关 `-RequireIfMatchAccountService`）
- Create: `tests/test-accountservice-ifmatch.ps1`

**Interfaces:**
- 新增开关 `-RequireIfMatchAccountService`（同其它 mock 开关，`[switch]`）。
- 开启后：`GET /redfish/v1/AccountService/PasswordPolicy` 响应带 `ETag` 头（会话弱 ETag `W/"n"`）；`PATCH` 同路径必须带 `If-Match` 且等于当前 ETag，否则 412（`Base.1.0.PreconditionFailed`，与 xorcore 的 BIOS 412 同风格）；成功则 ETag 递增、响应带新 ETag。
- 关闭（默认）时行为完全不变：PATCH 无需 If-Match。
- 与 xorcore 的 `-RequireIfMatch`（仅 BIOS 路由）**相互独立**，互不影响。

**实现要点（照 xorcore 既有 `-RequireIfMatch` 管线逐点对齐，新增一处并列项）：**
1. 脚本头注释（约 L6 用法行、L23 路由说明）补 `[-RequireIfMatchAccountService]` 与上述行为。
2. 顶层 param 块：紧随 `[switch]$RequireIfMatch,` 之后加 `[switch]$RequireIfMatchAccountService,`。
3. `Start-Mock` param 块：紧随 `[switch]$RequireIfMatch,`（约 L572）之后加同项。
4. `Start-Mock` 复用签名串：紧随 `"RequireIfMatch=$([bool]$RequireIfMatch)",` 行后加 `"RequireIfMatchAccountService=$([bool]$RequireIfMatchAccountService)",`。
5. `Start-Mock` 子进程 argList：紧随 `if ($RequireIfMatch) { $argList += '-RequireIfMatch' }`（约 L664）后加 `if ($RequireIfMatchAccountService) { $argList += '-RequireIfMatchAccountService' }`。
6. `Resolve-MockRoute` param 块：紧随 `[bool]$RequireIfMatch,` 后加 `[bool]$RequireIfMatchAccountService,`。
7. `Start-MockServer` param 块：紧随 `[bool]$RequireIfMatch,` 后加同项；并在其调用 `Resolve-MockRoute` 处透传 `-RequireIfMatchAccountService:$RequireIfMatchAccountService`。
8. `Start-MockServer` 的 `Remove-Variable` 清理列表（约 L1925）加 `RequireIfMatchAccountService`。
9. 文件模式启动处调用 `Start-MockServer`（约 L1936）透传 `-RequireIfMatchAccountService:$RequireIfMatchAccountService`。

**会话 ETag：** 新增 `$script:MockAccountEtag = 1`（初始化于其它 `$script:Mock*` 状态旁），helper `Get-MockAccountEtag` 返回 `('W/"' + $script:MockAccountEtag + '"')`；成功 PATCH 后 `$script:MockAccountEtag++`。复位端点（`ComputerSystem.Reset`，约 L25）内一并 `$script:MockAccountEtag = 1`。

**PasswordPolicy 路由（约 L959 GET / L967 PATCH）：**
- GET：响应 `Headers` 追加 `ETag: $(Get-MockAccountEtag)`。
- PATCH：若 `$RequireIfMatchAccountService` 为真：
  - `[string]::IsNullOrWhiteSpace($IfMatchHeader)` 或 `$IfMatchHeader -ne (Get-MockAccountEtag)` → 返回 412（`Base.1.0.PreconditionFailed`）。
  - 否则正常处理，成功后 `$script:MockAccountEtag++`，响应头带新 ETag。
- 非 PasswordPolicy 路由（BIOS 等）不受此开关影响。

**Test `tests/test-accountservice-ifmatch.ps1`：** dot-source `test-helpers.ps1` + `Mock-Redfish-Server.ps1`；用 `curl.exe` 直发请求取 `%{http_code}` 与 `ETag` 头：

```powershell
$ErrorActionPreference = 'Stop'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
$script:MockBase = Get-TestMockBase
$pp = '/redfish/v1/AccountService/PasswordPolicy'

function Get-Etag([string]$Path) {
    $hdr = (& curl.exe -sk --http1.1 --noproxy * -o NUL -D - "$($script:MockBase)$Path") 2>$null
    $m = [regex]::Match(($hdr -join "`n"), '(?im)^ETag:\s*(.+?)\s*$')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return ''
}
function Patch-Code([string]$Path, [string]$Json, [string]$IfMatch) {
    $a = @('-sk','--http1.1','--noproxy','*','-X','PATCH','-H','Content-Type: application/json','--data-binary',$Json,'-o','NUL','-w','%{http_code}')
    if ($IfMatch) { $a += @('-H', "If-Match: $IfMatch") }
    $a += "$($script:MockBase)$Path"
    return ([string]((& curl.exe @a))).Trim()
}

# 1) 开关开：缺/错 If-Match → 412，正确 → 200 且 ETag 递增
Start-Mock -RequireIfMatchAccountService
try {
    $e0 = Get-Etag $pp
    Assert-Equal ($e0 -ne '') $true '开启时应返回非空 ETag'
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheckEnabled":false}' '') '412' '缺 If-Match 应 412'
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheckEnabled":false}' 'W/"999"') '412' '错 If-Match 应 412'
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheckEnabled":false}' $e0) '200' '正确 If-Match 应 200'
    $e1 = Get-Etag $pp
    Assert-Equal ($e1 -ne $e0) $true '成功后 ETag 应递增'
} finally { Stop-Mock }

# 2) 开关关（回归）：不带 If-Match 也能 200
Start-Mock
try {
    Assert-Equal (Patch-Code $pp '{"PasswordComplexityCheckEnabled":false}' '') '200' '默认不要求 If-Match'
} finally { Stop-Mock }

Write-Output 'test-accountservice-ifmatch: ALL PASS'
```

（PATCH 体需能被 mock 现有 PasswordPolicy PATCH 处理接受；若被拒 400，按 mock 现有处理改用等价合法体。）

- [ ] **Step 1: 写测试（先失败）** 创建 `tests/test-accountservice-ifmatch.ps1`（如上）。
- [ ] **Step 2: 运行确认失败**（cwd = worktree 的 `h3c-bios-config`）`powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-accountservice-ifmatch.ps1`；期望因开关未实现而失败或报错。
- [ ] **Step 3: 实现 mock 改动**（按上述 9 点 + ETag + PasswordPolicy 路由）。
- [ ] **Step 4: 运行确认通过**（同 Step 2 命令）；期望打印 `test-accountservice-ifmatch: ALL PASS`。
- [ ] **Step 5: 回归既有 mock 行为**（cwd = worktree 的 `h3c-bios-config`）：
  `powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-accounts.ps1`
  `powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-multibrand-accounts.ps1`
  期望均通过（默认行为未变）。
- [ ] **Step 6: 提交**（cwd = worktree 的 `h3c-bios-config`）

```bash
git add tests/Mock-Redfish-Server.ps1 tests/test-accountservice-ifmatch.ps1
git commit -m "test(mock): 新增 -RequireIfMatchAccountService 令 PasswordPolicy PATCH 强校验 If-Match

- 原因：子系统 B 待给复杂度关闭 PATCH 加 If-Match，需 mock 侧独立可验（不依赖共享 lib）
- 改动：mock 新增独立开关，开启后 PasswordPolicy GET 返回 ETag、PATCH 缺/错 If-Match→412、成功递增；新增直连测试
- 影响：仅 mock 与新增测试；默认行为不变；不碰共享 lib / H3C-Config.ps1 / GUI"
```

---

## 子系统 B（延后执行 — 依赖 xorcore 会话合并）

> **纪律：以下任务在 xorcore 目录会话（计划 `2026-12-12-xorcore-bios-config-catalog-plan.md`，其 Task 6 已实现 `Invoke-Rf`/`Patch-Rf` 的 `-Headers` 与 `Get-RfEtag`）合并进工作树、且用户确认后，才允许执行。执行前先 `git log`/`git status` 确认无并发改动，避免与其它会话同改共享文件。**

### Task B1: 复用 If-Match/ETag 通道并补齐复杂度关闭路径（脚本层）

**Files:**
- Modify: `shared/powershell/H3C-Redfish-Lib.ps1`（canonical；随后 `build/Sync-Shared.ps1` 物化到 `scripts/H3C-Redfish-Lib.ps1`）

**前置核对（执行前必做）：** 读取 canonical，确认是否已存在：
- `Invoke-Rf` 已接受 `[string[]]$Headers=@()` 并透传到 `Invoke-CurlRaw`；
- `Patch-Rf` 已接受 `-Headers`；
- 已存在 ETag 取值函数（xorcore 命名为 `Get-RfEtag -Path`）。

**实现要点（只补缺的，不重复实现）：**
- 若缺 ETag 取值：新增 `Get-RfETag -Path <string>`（GET 同路径，从响应头正则 `(?im)^ETag:\s*(.+)$` 取第一组，`Trim()`，缺失返回 `''`）；若已有 `Get-RfEtag`，复用它（可加 `Set-Alias Get-RfETag Get-RfEtag` 或直接调用）。
- 新增 `Patch-RfIfMatch -Path <string> -Json <string>`：先取 ETag；有值则 `Patch-Rf ... -Headers @("If-Match: $etag")`；无值则按原方式 PATCH。若返回 412/428 且本次带了 If-Match，重取 ETag 再试一次；仍失败抛最后一次原始错误。
- `Disable-PasswordComplexity` 与 `Invoke-RfStandardPasswordComplexityDisable` 中**所有**「关闭复杂度」的 PATCH（legacy 候选 0 / 1a / 1c / 1d / 2；standard 的 PasswordPolicy 端点、内嵌 PasswordPolicy、Oem 字段）统一改用 `Patch-RfIfMatch`。
- 完成 canonical 改动后执行（cwd = 仓库根）：`powershell -NoProfile -ExecutionPolicy Bypass -File build/Sync-Shared.ps1` → `powershell -NoProfile -ExecutionPolicy Bypass -File build/Test-SharedSync.ps1`（退出码 0）；同步更新 `docs/` 中按 lib 计的行号引用。

### Task B2: 标准品牌兜底候选 + 零字段诊断

**Files:** Modify: `shared/powershell/H3C-Redfish-Lib.ps1`（`Invoke-RfStandardPasswordComplexityDisable`）

- 标准品牌路径**仅追加**（不调整既有顺序）两个兜底候选：
  1. AccountService 顶层布尔复杂度字段，**安全子集**：`PasswordComplexityCheck`/`RequireComplexity`/`ComplexityEnabled`/`EnableComplexity`/`PasswordComplexityEnabled`/`PasswordStrengthCheck`/`PasswordComplexityCheckEnabled`；**不含** `Enabled`/`PasswordPolicyEnabled`（保持 `test-multibrand-accounts.ps1` 的 `-PolicyEnabledOnly` 守护断言）。
  2. `Oem.<任意节点>.PassWordRule.<字段>` 嵌套结构。
- 若所有候选都未命中、从未发出 PATCH：`LastComplexityError` 写入诊断 `未发现可写复杂度字段（已探测：AccountService 顶层 / Oem / PasswordPolicy）`。

### Task B3: 错误透出 + 账号失败友好化

**Files:** Modify: `scripts/H3C-Config.ps1`（`Invoke-AccountWrites`，当前 753-761 行附近）；Modify: `shared/powershell/H3C-Redfish-Lib.ps1`（`Ensure-Account`，当前 2197 行起）

- `Invoke-AccountWrites` 在 `complexityOk = false` 时，警告同时包含 `LastComplexityError`（真实 API 错误）与 `LastComplexityManualSteps`（人工步骤），两者都有时不得互相覆盖（当前用 `if/elseif` 只取其一，需改为同时拼接）。
- `Ensure-Account` 的 POST/PATCH 收到 400 且 `Resolution/Message` 含 `should not contain username` 时，将原因翻译为：`密码包含用户名（BMC 复杂度策略禁止）；请先关闭密码复杂度，或改用不含用户名的密码`，并保留原始错误文本于日志。

### Task B4: 脚本测试（Mock + 回归）

**Files:** Modify: `tests/Mock-Redfish-Server.ps1`（新增「AccountService 必须 If-Match」模式，可复用现有 ETag 校验逻辑）；Modify: `tests/test-multibrand-accounts.ps1`

- 新 Mock 模式：`Disable-PasswordComplexity` 返回 `$true`；请求带 `If-Match` 且与 GET 返回 ETag 一致；读回 `PasswordComplexityCheckEnabled=false`。
- 回归：响应无 ETag 的设备维持原行为（不带 If-Match 也能关闭复杂度）。
- 标准路径失败时 warnings 同时含真实 HTTP 错误与人工步骤。
- `should not contain username` 被翻译成可读提示。
- 运行：`powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-accounts.ps1`、`tests/test-multibrand-accounts.ps1`、`tests/test-http-layer.ps1` 全绿。

### Task B5: 打包与版本对齐（延后到全部合并后）

- 读取当时 `gui/VERSION`（不以本计划的任何数字覆盖），与实际合并结果对齐后按补丁号策略确定版本。
- 易冲突文件处理：打包前 `git status` 确认 `gui/VERSION` 无未协同意外改动；若与 FRU/Fru 会话冲突，先协调再打包。
- 命令（cwd = `h3c-bios-config\gui`）：`powershell -NoProfile -ExecutionPolicy Bypass -File pack-config-gui.ps1`（脚本内置 `Sync-Shared` + `Test-SharedSync` 前置校验）。
- 产出内容一致的 `dist/h3c-config-gui.zip` 与 `dist/h3c-config-gui-v<版本>.zip`。

---

## Self-Review

- **Spec coverage**：§4.2 窗口 → Task 1/2；§4.1.1–4.1.2（If-Match/ETag）→ B1；§4.1.4（兜底候选 + 零字段诊断）→ B2；§4.1.5–4.1.6（错误透出 + 用户名翻译）→ B3；§5（测试）→ Task 1 单测 + B4；§6（版本/打包）→ B5（版本改为对齐最终结果，符合用户决定）。§4.1.3 归入 B1 的 PATCH 替换清单。
- **类型一致性**：`WindowSizing.Fit` 返回 `(double Width, double Height)`，Task 2 以 `fit.Width/fit.Height` 消费，一致。B1 的 `Patch-RfIfMatch`/`Get-RfETag` 命名与 xorcore 的 `-Headers`/`Get-RfEtag` 的兼容处理已在 B1 明确（复用优先）。
- **Review Focus 落地**：极小工作区 → `Fit_TinyWorkArea_NotBelowMinimum`；首选小于最小 → `Fit_PreferredBelowMinimum_ClampsUp`；独立裁剪 → `Fit_AxesIndependent_NoAspectPreservation`；Core 纯净性 → Task 2 Step 4 全量 `dotnet test`；小屏居中 → 现场目视（§5 现场验收）。
- **比例**：本计划与 spec 体量相当，无转录式代码堆砌。
- **执行范围**：本次仅执行子系统 A（用户决定）；子系统 B 明确标注延后与前置条件。
