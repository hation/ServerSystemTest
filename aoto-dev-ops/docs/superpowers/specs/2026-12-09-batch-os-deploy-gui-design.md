# 批量 Redfish 装系统 GUI 设计文档

- 日期：2026-12-09
- 状态：待评审
- 承载目录：`aoto-dev-ops/gui/`
- 依赖：`aoto-dev-ops/Batch-OSDeploy.ps1`（CLI，VERSION 1.1.0）
- 参考实现：`h3c-bios-config/gui/src/H3CConfigGui`、`H3CFruGui`、`gui-template/`

## 1. 背景与目标

`aoto-dev-ops` 已具备完整的命令行批量装系统能力，但现场使用要求操作者记住 8 个子命令、大量参数、CSV/JSON 格式和退出码。目标是在不改变 CLI 行为的前提下，提供一个 Windows 桌面 GUI：

1. 把 `discover → prepare → install → status/retry → cleanup → bmc-account` 全流程可视化；
2. 用表格编辑 `hosts.csv` 与 `deploy.json`，在 GUI 内完成白名单与运行参数校验；
3. 安装过程中实时展示每台主机阶段、状态、原因与日志，支持停止、重试失败、收尾清理；
4. 凭据只进内存或以 DPAPI 加密文件保存，任何日志、命令行、异常消息都不出现明文口令；
5. 通过品牌注册表预留多品牌扩展点，后续新增品牌不需要改 UI 代码。

**成功标准：** 操作者不打开 PowerShell 也能完成一次批量安装，并能从 GUI 判断每台机器处于什么阶段、失败原因是什么、下一步该做什么。

## 2. 已确认决策

| 决策 | 结论 | 来源 |
|---|---|---|
| 功能范围 | 全流程：discover/prepare/install/status/retry/cleanup/bmc-account | 用户确认 |
| 集成方式 | GUI 以子进程调用 `Batch-OSDeploy.ps1 -Json`，C# 只解析结果 | 用户确认 |
| 多品牌 | 定义品牌接口 + JSON 品牌清单，当前只实现 H3C，后续加品牌不改 UI | 用户确认 |
| 凭据 | GUI 可创建/选择 DPAPI 加密凭据文件；BMC 口令仅运行时输入、不落明文 | 用户确认 |
| 技术栈 | .NET 8 WPF + HandyControl 3.5.1 + xUnit，沿用两个参考 GUI | 参考实现 |
| 发布形态 | 自包含单文件 exe + 脚本/配置/品牌清单，打成 zip | 参考实现 |

## 3. 非目标

- 不修改 `Batch-OSDeploy.ps1`、`scripts/`、`vendor/` 的现有接口与行为。
- 不把 CLI 逻辑重写为 C#；GUI 不直接调用 Redfish。
- 不实现 PXE/DHCP/交换机配置，不实现安装后的业务部署。
- 不在本期实现 H3C 之外的品牌适配；只保证扩展点可用。
- 不做多用户/远程/Web 版 GUI。
- 不自动绕过 `allowReinstall` 或 `-Yes` 二次确认。

## 4. 架构总览

```
┌──────────────────────── Aoto-DevOps-Gui.exe（WPF） ────────────────────────┐
│  MainWindow（Tab：连接 / 发现 / 主机与计划 / 执行 / 账号 / 日志）           │
│    │ 事件处理器只做：取值 → 校验 → 调 Core → 更新 UI                        │
│    ▼                                                                        │
│  AotoDevOpsGui.Core（纯 .NET 8，可单测）                                    │
│    ├─ CliArgBuilder      子命令参数装配 + 安全转义                          │
│    ├─ PowerShellInvoker  生成临时 runner（口令走环境变量）→ 启动 powershell  │
│    ├─ BatchCliClient     7 个子命令的强类型方法 + 退出码映射                │
│    ├─ JsonResultParser   -Json 输出 / plan / journal 容错解析               │
│    ├─ JournalTailer      按字节偏移增量读取 journal.jsonl                   │
│    ├─ HostsCsvService    hosts.csv 读写、校验、模板                         │
│    ├─ DeployProfileService deploy.json 读写、校验                           │
│    ├─ CredentialsFileService DPAPI 凭据文件创建/更新/校验                   │
│    ├─ BrandRegistry      IBrandProvider + gui/brands/*.brand.json            │
│    ├─ ProcessRunner      进程启动、UTF-8、取消、超时、杀进程树              │
│    └─ Logging/Redaction  app.log / cmdlog.txt / 口令脱敏                    │
└───────────────────────────────┬────────────────────────────────────────────┘
                                │ powershell.exe -NoProfile -ExecutionPolicy Bypass
                                ▼
                 Batch-OSDeploy.ps1 -Command <cmd> ... -Json
                                │
                                ├─ plan-<id>.json / journal.jsonl / summary.csv
                                └─ Redfish / SMB / 目标服务器
```

**分层原则：**

- UI 不拼参数、不解析 JSON、不读写 CSV/凭据；全部由 Core 完成。
- Core 不引用 WPF，可在无桌面环境单测。
- GUI 只通过 CLI 的公开契约交互，CLI 仍可独立使用。
- 品牌差异收敛在 `IBrandProvider` 与品牌清单，UI 只绑定注册表。

## 5. 工程结构

```
aoto-dev-ops/
  gui/
    AotoDevOpsGui.sln
    src/
      AotoDevOpsGui/                 # WinExe, net8.0-windows, WPF
        AotoDevOpsGui.csproj
        Program.cs                   # DPI + 软件渲染 + STA
        App.xaml / App.xaml.cs       # 主题、全局异常
        app.manifest                 # Release requireAdministrator, PerMonitorV2
        MainWindow.xaml / .cs
        Dialogs/                     # 凭据编辑、确认、日志查看、关于
        Themes/DesignSystem.xaml
        Themes/ThemeOverrides.Dark.xaml
      AotoDevOpsGui.Core/            # net8.0, 无 WPF
        Models/
        Cli/
        Parsing/
        Config/
        Security/
        Runtime/
        Logging/
    tests/
      AotoDevOpsGui.Tests/           # xUnit，引用 Core
        Fixtures/                    # 真实 CLI JSON 金样
        Integration/                 # 调真实 CLI 的契约测试
    gui/brands/
      h3c.brand.json
    pack-gui.ps1
    run-gui-tests.ps1
    README.md
```

工程引用：`Gui → Core`，`Tests → Core`；`Core` 通过 `InternalsVisibleTo` 向测试暴露内部方法。与参考实现一致，不引入 DI 容器、MVVM 框架或 ORM。

## 6. 功能规格

### 6.1 连接（Tab 1）

| 控件 | 行为 |
|---|---|
| CLI 路径 | 自动探测：先查 exe 同目录，再从 exe 所在目录逐级向上（到盘符根为止）查找 `Batch-OSDeploy.ps1`，兼容开发态多层 `bin/<cfg>/net8.0-windows/` 布局；可手动选择。缺失时红字提示并禁用后续操作 |
| PowerShell 路径 | 默认 `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe`；启动时校验版本 ≥ 5.1，可覆盖 |
| 输出目录 | 默认 `%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-<yyyyMMdd-HHmmss-fff>`（exe 可能位于 Program Files，不可写）；必须可写且 prepare 前为空目录 |
| BMC 用户名/口令 | 口令用 `PasswordBox`，仅存内存；可“记住用户名”（不记口令） |
| 凭据文件 | 选择已有 `credentials.json`；“创建/更新加密凭据”打开凭据编辑器 |
| 品牌 | 从 `BrandRegistry` 多选，拼接为逗号分隔的单个 `-Brands` 值（重复开关会被后者覆盖）；当前只有 H3C |
| 环境检查 | 校验 CLI/脚本目录/vendor/templates/config、PowerShell 版本、管理员权限、输出目录可写；显示逐项结果 |

环境检查不触达 BMC；需要验证凭据时由用户主动点“开始发现”。

### 6.2 发现（Tab 2）

- 输入品牌过滤（来自连接页），执行 `discover -User <user> -Pass <secret> -Brands <ids> -Json`。
- 结果表格列：`ip / port / brand / base / source`，支持全选、反选、按品牌/IP 过滤。
- “加入主机清单”把选中候选写入当前 `hosts.csv`（默认 `config/hosts.csv`），已存在的 IP 跳过并提示。
- 发现失败（退出码 1 无候选 / 2 错误）必须在界面显示 stderr 摘要与处置建议，不吞错。

### 6.3 主机与计划（Tab 3）

**主机表格**（直接编辑 `hosts.csv`）：

- 列：`ip`、`brand`、`hostname`、`diskIndex`、`allowReinstall`、`note`。
- 校验：`ip` 必填、IPv4 合法、全表唯一；`brand` 必须在品牌注册表中（未知品牌给黄色警告但不阻断）；`diskIndex` 为 ≥0 整数；`allowReinstall` 接受 `true/1/yes`。
- 操作：新增行、删除行、从 CSV 导入、导出 CSV、从发现结果加入、生成模板。
- 保存前再次全表校验；保存用临时文件替换，保留 UTF-8 BOM 兼容性。

**安装配置**（直接编辑 `deploy.json`）：

- 字段：`share.path`、`share.unc`、`share.credentialRef`、`raid.mode`、`raid.level`、`raid.createIfAbsent`、`firmware.minHdm`、`firmware.onUnsupported`、`windows.imageName`、`callback`（CLI 会读取并写入计划）。
- 保存 `deploy.json` 时必须保留未识别的字段（读取为 `JsonNode` 后仅改已知字段），避免丢失 `callback` 等扩展项。
- 校验：`share.path` 为绝对路径；ISO 的父目录必须与 `share.path` **完全相等**（`OrdinalIgnoreCase`，比较对象是 `share.path` 而非 `share.unc`，与 CLI `Assert-BatIsoInSharePath` 一致）；Windows 安装时 `windows.imageName` 非空。
- OS 选择：Kylin / Windows；ISO 路径选择器按文件类型过滤。
- 提供“载入样例配置”从 `config/deploy.sample.json` 复制，不覆盖已有文件（需确认并备份）。

**生成计划：**

- 执行 `prepare -Os <os> -Iso <iso> -Hosts <csv> -Profile <json> -CredentialsFile <file> -OutputDir <dir> -Json`。
- 执行前要求输出目录为空或不存在（CLI 的 `planId` 是秒级时间戳，GUI 无法预知最终文件名）；目录已有文件时提示“请选择空目录”，避免覆盖或误判旧计划。
- 成功后显示 `planPath`、主机数、allowed 数；自动切到执行页并填入计划路径。
- Windows 的 ISO 挂载 + `dism` 校验可能耗时数分钟：显示不确定进度条与实时日志，可取消（取消后提示计划可能已生成）。
- 若用户修改了主机表/配置而计划未重新生成，执行页顶部显示“计划可能已过期，请重新生成”的黄色提示。

### 6.4 执行（Tab 4）

| 控件 | 行为 |
|---|---|
| 计划文件 | 默认取最近一次 prepare 结果；可手动选择 `plan-*.json` |
| 并发 | 默认 8，≥1；`-Concurrency` |
| 安装超时 | 默认 3600 秒，≥60；`-InstallTimeoutSec` |
| StopOnError | 可选；`-StopOnError` |
| 仅失败主机 | 仅用于 `retry`；`install` 默认全量 |
| 允许重装/危险确认 | 勾选后才传 `-Yes`；勾选时弹确认框列出 `allowReinstall=false` 的主机 |
| 开始安装 | `install -Plan ... -Json` |
| 重试失败 | `retry -Plan ... -Json`（CLI 内部强制 OnlyFailed） |
| 刷新状态 | `status -Plan ... -Json`（不连 BMC，可随时执行） |
| 清理介质 | `cleanup -Plan ... -Yes -Json`，二次确认 |
| 停止 | 取消当前子进程并杀进程树；提示“介质可能仍挂载，建议执行清理” |

**实时进度：**

- 安装是长阻塞命令，唯一实时信号是 `<PlanDir>\journal.jsonl`。
- `JournalTailer` 每 500ms 按字节偏移读取新增行；UI 依据 `ip + state + reason + ts` 更新主机行与日志。
- 主机行阶段映射：`PRECHECK / RAID / ANSWER / MEDIA / START / WAIT / CLEANUP` → 中文阶段；最终 `DONE_UNVERIFIED / FAILED*` 覆盖阶段。
- 总体进度 = 已有最终状态主机数 / allowed 主机数；结束前显示“进行中”，不伪造百分比。
- 结束后自动执行一次 `status -Json`，以计划文件为准刷新状态，并展示 `summary.csv` / `summary.md` 路径。
- 结束后若存在 `FAILED*`，高亮“可重试失败主机”按钮。

**结果表列：** `ip / hostname / state / reason / attempts / startedAt / finishedAt / evidence / 最后更新`。
`install/retry -Json` 的 results 行只有 `ip/state/reason/ok`；`hostname/attempts/startedAt/finishedAt/evidence` 由 plan、`status -Json` 与 journal 合并补充，缺失时显示 `-`。
`DONE_UNVERIFIED` 旁固定显示提示：“BMC 侧证据显示完成，需现场抽查”。

### 6.5 BMC 账号（Tab 5）

- 计划文件、`Action=EnsureOps`、运维账号、新口令、角色（默认 `Administrator`）。
- 必须确认后执行 `bmc-account -Plan ... -Action EnsureOps -User ... -NewPass <secret> -Role ... -Yes -Json`。
- 结果表：`ip / ok / action(created/reset) / reason`。
- 新口令只从 `PasswordBox` 读取，执行后立即清空控件；不写入设置、日志或计划。
- 执行前预校验：读取 `plan.credentialsFile`（CLI 从计划取，不是 Tab1 当前选择），必须存在且包含每台计划主机的 `bmcCredRef` 条目，缺失时列出主机并阻止执行（CLI 会返回 `CREDENTIAL_MISSING`）。

### 6.6 日志（Tab 6）

- 合并展示 GUI 操作日志、CLI stdout/stderr、journal 事件；级别过滤（INFO/WARN/ERROR）、关键字搜索、复制、打开日志目录。
- 日志落盘：`%AppData%\AotoDevOpsGui\app.log`（滚动，单文件 5MB，保留 3 份）、`cmdlog.txt`（每次命令一行，含脱敏后的参数）。
- 运行日志另存 `<OutputDir>\gui-run-<yyyyMMdd-HHmmss>.log`，便于现场取证。

## 7. Core 组件契约

### 7.1 命令与参数

`CliArgBuilder` 为每个子命令生成有序参数列表，禁止 UI 直接拼字符串：

```csharp
string BuildDiscover(string user, IReadOnlyList<string> brands, bool json)
string BuildPrepare(string os, string iso, string hostsCsv, string outputDir,
                     string? profile, string? credentialsFile, bool json)
string BuildInstall(string plan, int concurrency, int timeoutSec,
                    bool yes, bool onlyFailed, bool stopOnError, bool json)
string BuildStatus(string plan, bool json)
string BuildRetry(string plan, int concurrency, int timeoutSec, bool yes, bool stopOnError, bool json)
string BuildCleanup(string plan, bool yes, bool json)
string BuildBmcAccount(string plan, string action, string user, string role,
                       bool yes, bool json)
```

- 所有值经单引号包裹并把内部单引号翻倍（沿用参考 `ArgsBuilder` 的保守策略；空值写 `''`）。
- 口令/新口令**不进入参数列表**：由 `PowerShellInvoker` 通过环境变量注入。
- 未知/空必填值抛 `CliValidationException`，包含字段名与修复建议。

### 7.2 口令安全注入

`PowerShellInvoker` 每次执行：

1. 在 `%TEMP%\AotoDevOpsGui\<guid>\` 生成 `run.ps1`，首行固定 `[Console]::OutputEncoding=[Text.Encoding]::UTF8;`（PS 5.1 否则按控制台代码页输出，中文日志与 JSON `reason` 乱码），内容为
   `& '<CLI绝对路径>' -Command <cmd> <非敏感参数> -Pass $env:AOTO_GUI_SECRET ...`；
   文件 ACL 仅当前用户可读写，执行后删除。
2. 通过 `ProcessStartInfo.Environment["AOTO_GUI_SECRET"]` 传值；`-NewPass` 使用 `AOTO_GUI_NEW_SECRET`。
3. 启动 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <run.ps1>`。
4. 日志记录完整命令时，把环境变量名保留、值替换为 `***`。

这样任何进程命令行、`cmdlog.txt`、异常消息都不出现明文口令。CLI 自身仍在同一 PowerShell 进程内被调用，不产生新的命令行暴露面。

### 7.3 进程执行

`ProcessRunner`：

- `WorkingDirectory` 固定为 CLI 所在目录；所有文件参数（`-Iso`、`-Hosts`、`-Profile`、`-CredentialsFile`、`-OutputDir`、`-Plan`）在进入 `CliArgBuilder` 前统一转为绝对路径（计划内保存的是原样路径，换 cwd 后会导致 `CREDENTIAL_MISSING`）；
- 重定向 stdout/stderr，UTF-8 解码；逐行回调 `Action<string>`；
- 支持 `CancellationToken`，取消时 `Kill(entireProcessTree: true)` 并返回 `Canceled`；
- 可选超时（默认仅发现/准备启用 10 分钟；安装默认不限时，由 CLI 的 `-InstallTimeoutSec` 控制）；
- 返回 `ProcessResult { ExitCode, StdOut, StdErr, TimedOut, Canceled, Duration }`；
- 不因 stderr 有输出而判失败，退出码与 JSON 才是契约。

### 7.4 结果解析

`JsonResultParser`：

- 从 stdout 提取最后一个完整 JSON 对象（容忍 PowerShell 横幅、BOM、日志行）；
- 使用 `System.Text.Json`，`PropertyNameCaseInsensitive = true`；
- 字段缺失给默认值，不抛异常；类型错误降级为字符串并记录诊断；
- 退出码映射：`0` 成功；`1` 成功但存在失败主机/无候选（返回结果对象并标记 `HasFailures`）；`2` 抛 `CliCommandException`（附 stderr 摘要与退出码）。
- 解析失败时抛 `CliResultParseException`，保留 stdout/stderr 前 4KB 供 UI 显示。

### 7.5 计划与 journal

- `PlanReader` 读取 `plan-*.json`：`planId/os/iso/share/credentialsFile/raid/firmware/windows/hosts[]`；host 字段 `ip/brand/hostname/bmcCredRef/diskIndex/allowReinstall/allowed/state/attempts/reason/startedAt/finishedAt/evidence`，对 `imageName/note` 等未知字段容忍。
- `JournalTailer`：
  - 启动时记录 journal.jsonl 当前长度作为基线偏移（retry 会重放旧行，无 runId，不能从头读）；之后只读基线之后的新增行；
  - 只处理以 `\n` 结尾的完整行，半行留到下次；
  - 文件被截断/重建时自动归零重读；
  - 单行 JSON 失败只记诊断，不中断；
  - 暴露 `IAsyncEnumerable<JournalEntry>` 或 `ReadNew()`，由 UI 定时器驱动，便于测试。
- `JournalEntry`：`ts/ip/state/reason/attempt/startedAt/finishedAt/evidence`。
- `status -Json` 的 host 行只含 `ip/hostname/state/reason/attempts`；`startedAt/finishedAt/evidence` 需从 plan 与 journal 合并补充，UI 必须容忍这些字段缺失。

## 8. 多品牌扩展点

`IBrandProvider`：

```csharp
string Id { get; }
string DisplayName { get; }
IReadOnlyList<string> Aliases { get; }
bool SupportsDiscover { get; }
string DefaultFirmwareMin { get; }
string CredentialRefMode { get; }        // 当前 "hostIp"
string? VendorLibRelativePath { get; }
BrandValidationResult ValidateHost(HostEntry host);
```

`BrandRegistry`：

- 启动时加载 `gui/brands/*.brand.json`（GUI 自有 schema），再合并内置 H3C 兜底；
- 与 CLI 的品牌清单是**两套文件**：CLI 侧读 `vendor/brands/*.brand.json`（schema 不同，缺失时用内存兜底）。新增品牌需同时提供 GUI 清单与 CLI 品牌 profile/lib；
- 校验 `id/displayName` 必填、`id` 唯一；非法清单写诊断日志并跳过，不影响启动；
- UI 品牌下拉、发现过滤、`hosts.csv` 校验全部来自注册表；
- 新增品牌不需要重新编译 GUI，但仍需 CLI 支持该品牌。

`gui/brands/h3c.brand.json` 示例：

```json
{
  "id": "H3C",
  "displayName": "H3C（HDM）",
  "aliases": ["H3C", "HDM"],
  "discover": true,
  "defaultFirmwareMin": "3.31",
  "credentialRefMode": "hostIp",
  "vendorLib": "vendor/H3C-Redfish-Lib.ps1",
  "notes": "当前唯一完整支持品牌"
}
```

## 9. 凭据与敏感信息

- `CredentialsFileService` 读写 `credentials.json`：键为引用名。主机与 `share` 条目值为 `{user,pass}`；保留键 `system` 为 `{sysUser,sysPassword,rootPassword,sshPublicKey}`（无 `pass`）。口令以 `dpapi:<Base64>` 保存（`ProtectedData`，`CurrentUser`，**熵必须为 `$null`**——CLI 的 `Read-BatCredentials`/`ConvertFrom-BatDpapi` 均用 `$null` 解密，使用固定熵会导致真机解密失败）。
- 保留键：`share`（SMB）、`system`（`sysUser/sysPassword/rootPassword/sshPublicKey`）、每台主机 IP（`bmcCredRef` 默认等于 IP）。
- 凭据编辑器：
  - 分三区：主机（按 `bmcCredRef` 列出）、`share`（SMB 账号/口令）、`system`（`sysUser/sysPassword/rootPassword/sshPublicKey`）；
  - 密码框留空表示“不修改”；
  - 保存前校验（仅保存 `system` 段时）：Windows 与 Kylin 均要求 `system.sysUser` 与 `system.sysPassword` 非空；Kylin 还要求 `rootPassword`（否则 CLI 返回 `CREDENTIAL_MISSING`）；`share` 条目在 `prepare/install/cleanup` 时必填，仅执行 `bmc-account` 不要求 `system` 与 `share`；
  - 保存前备份原文件为 `credentials.json.bak-<yyyyMMdd-HHmmss>`；
  - 保存后只显示“已加密保存”，不回读明文；
  - 读取已有文件时只展示用户名与是否已设置口令，不展示密文。
- 若文件包含明文 `pass`，界面给出黄色警告并提供“一键加密”操作（需确认）。
- DPAPI 用户作用域限制写入 README 与 UI 提示：换 Windows 用户或换机器后需重新生成。
- `LogRedactor` 对 `-Pass`、`-NewPass`、`pass=`、`password=`、`cifs://user:pass@` 做兜底打码；日志落盘前统一经过它。

## 10. 健壮性设计

| 场景 | 处理 |
|---|---|
| CLI/脚本缺失 | 启动时环境检查红字提示，禁用执行按钮，给出期望路径 |
| 非管理员 | 顶部常驻提示“部分 prepare/cleanup 操作需要管理员”；Release manifest 直接要求提权 |
| PowerShell 版本不符 | 环境检查失败，显示实际版本与要求 |
| 重复启动任务 | `IsBusy` 门禁，运行中禁用会启动新任务的按钮；`status`/日志查看仍可用 |
| 关闭窗口时有任务 | 弹确认；确认后杀进程树并提示清理介质 |
| 用户点停止 | 杀进程树，保留 journal，提示可重试或清理 |
| 长任务休眠 | 运行中用 `SetThreadExecutionState` 阻止系统睡眠，结束后恢复 |
| `-Json` 输出混入日志 | 提取最后一个 JSON；失败时显示原始 stdout/stderr 摘要 |
| 退出码 1 | 视为“完成但有失败”，展示结果与重试入口，不弹“成功” |
| 退出码 2 | 展示 stderr 摘要与常见原因，不崩溃 |
| 计划过期 | 主机/配置修改后标记计划过期，执行前二次提示 |
| CSV 编码/BOM | 读取兼容 UTF-8 BOM 与无 BOM；保存用 UTF-8 BOM 以兼容 Excel |
| 文件被占用 | 保存失败提示具体文件与占用可能，不覆盖 |
| 全局异常 | `DispatcherUnhandledException` 写 `app.log` + Growl，不静默退出 |
| 多实例 | 命名 Mutex 检测，第二个实例提示并退出（避免两个 GUI 争同一输出目录） |

## 11. 测试策略

参考两个 GUI 的 xUnit + Core 单测范式，并补充 CLI 契约测试。

### 11.1 单元测试（默认，目标 <30s）

| 测试类 | 覆盖 |
|---|---|
| `ArgsBuilderTests` | 空格、单引号、分号、逗号、空值、中文路径、引号翻倍 |
| `CliArgBuilderTests` | 7 个子命令的必填/可选/开关组合；`-Brands` 逗号合并为单值；retry 强制 OnlyFailed；bmc-account 必须 Yes；非法并发/超时抛错；路径绝对化 |
| `JsonResultParserTests` | discover/prepare/install/status/cleanup/bmc-account 金样；大小写、额外字段、缺字段、BOM、前后杂行、坏 JSON |
| `PlanReaderTests` | 计划全字段、状态枚举、`DONE_UNVERIFIED`、缺 hosts、坏文件 |
| `JournalTailerTests` | 基线偏移（启动前的旧行不重放）、增量追加、半行、截断重读、坏行跳过、取消 |
| `HostsCsvServiceTests` | 解析/回写、BOM、重复 IP、空 IP、布尔变体、未知列、中文备注 |
| `DeployProfileServiceTests` | 样例默认值、绝对路径校验、ISO 父目录等于 share.path（等值非包含）、Windows 镜像名 |
| `CredentialsFileServiceTests` | DPAPI 往返、明文警告、备份、坏文件、`system`/`share` 段读写、Windows/Kylin `system` 必填预校验、只列键不回读明文（非 Windows 跳过） |
| `BrandRegistryTests` | 内置 H3C、合法清单、非法清单跳过、重复 id、别名匹配 |
| `LogRedactorTests` | 各类口令模式、`cifs://`、大小写、无口令不误伤 |
| `ProcessRunnerTests` | 真实临时 ps1：UTF-8、退出码、stderr、取消、超时 |
| `PowerShellInvokerTests` | 环境变量注入、runner 脚本内容不含口令、执行后清理 |

测试数据放 `tests/AotoDevOpsGui.Tests/Fixtures/`，用真实 CLI 输出生成金样，断言精确字段名，允许额外字段。

**DPAPI 兼容性测试（必须有）：** C# 用 `$null` 熵写入 `dpapi:` 值 → 调用 PowerShell dot-source `scripts/Bat-Plan.ps1` 的 `Read-BatCredentials` 与 `Bat-Deploy-Lib.ps1` 的 `Read-BatSystemSecrets` 分别解密主机/`share` 与 `system` 段，断言得到原文；反向由 PowerShell 加密、C# 解密。该用例防止 GUI 与 CLI 加密参数不一致导致真机凭据失败（集成测试的 Mock 跳过凭据，无法暴露此问题）。

### 11.2 集成测试（`Category=Integration`，目标 <2min）

用真实 `Batch-OSDeploy.ps1` + `-Mock` / `-MockRuntime`，在临时目录执行：

1. `help` 退出码 0；
2. 非法参数退出码 2；
3. `discover -Mock -Json` 解析 2 个候选；
4. `prepare -Mock` 生成计划，字段与主机数正确；
5. `install -MockRuntime` 写 plan/journal/summary，状态 `DONE_UNVERIFIED`；JournalTailer 基线不重放旧行；
6. `status -Json` 计数正确；
7. `retry -MockRuntime`：先把计划中一台改为 `FAILED`，断言只重跑该台并更新状态（验证 OnlyFailed 选择）；
8. `cleanup -Mock` 成功；
9. `bmc-account -Mock -Yes` 结果 `created`；
10. 全流程日志与 `cmdlog` 不含口令哨兵（集成测试把哨兵通过 `AOTO_GUI_SECRET` 注入；即使 Mock 不读口令，也能验证 GUI 的日志/命令行/异常路径不泄漏）；
11. 取消正在运行的 `install -MockRuntime`：进程树被终止，返回 `Canceled`，不残留子进程。

集成测试不访问 BMC，可在 CI/无网环境运行；找不到 PowerShell 或 CLI 时明确 Skip 并输出原因。

### 11.3 UI 冒烟（可选，Windows 桌面）

- STA 线程构造 `MainWindow`，注入假 `BatchCliClient`，断言 6 个 Tab、运行中按钮禁用、关闭确认逻辑；
- 不启动真实进程；无桌面环境自动 Skip。

### 11.4 打包验证

- `run-gui-tests.ps1`：默认 `dotnet test`（单元），`-Integration` 追加集成；
- `pack-gui.ps1`：发布单文件 → staging → 校验必备文件与 VERSION → 生成两个 zip → `Compare-Object` 校验条目一致；
- 连续执行两次打包，断言 zip 条目清单完全相同。

### 11.5 手工验收

真实 H3C 环境执行一次 Mock 全流程 + 一次真机 P0（至少 1 台）：发现 → 加白名单 → 生成计划 → 安装 → 状态 → 清理，核对日志、journal、summary 与 GUI 显示一致。

## 12. 打包与发布

- 版本来源：共享 `aoto-dev-ops/VERSION`，本次由 1.1.0 升到 **1.2.0**（GUI 为新功能，minor +1）；不引入独立 GUI 版本号，避免 CLI `VERSION` 报告错乱。
- `pack-gui.ps1` 输出：
  - `aoto-dev-ops/dist/aoto-dev-ops-gui.zip`
  - `aoto-dev-ops/dist/aoto-dev-ops-gui-v<version>.zip`
- 包根目录：

```
Aoto-DevOps-Gui.exe
VERSION
Batch-OSDeploy.ps1
scripts/
templates/
config/*.sample.*
vendor/
gui/brands/h3c.brand.json
docs/operation-manual.md
README.md
```

- 不包含 `tests/`、`docs/superpowers/`、`.superpowers/`、`dist/`、`outputs/`、真实凭据。
- `pack.ps1`（CLI 包）保持独立，不把 GUI 塞进 CLI zip；GUI 包自带 CLI 运行所需文件。
- Release 使用 `requireAdministrator` + PerMonitorV2；Debug 使用 `asInvoker` 便于自动化。
- 单文件发布参数沿用参考：`PublishSingleFile=true`、`SelfContained=true`、`RuntimeIdentifier=win-x64`、`IncludeNativeLibrariesForSelfExtract=true`、`EnableCompressionInSingleFile=true`、`DebugType=none`。

## 13. 文档

- 新增 `aoto-dev-ops/gui/README.md`：构建、运行、测试、打包、目录说明。
- 更新 `aoto-dev-ops/README.md`：增加 GUI 章节与截图占位、GUI 包用法。
- 更新 `aoto-dev-ops/docs/operation-manual.md`：GUI 操作流程、停止/清理、DPAPI 限制、`DONE_UNVERIFIED` 处置。
- 不新增与任务无关的文档。

## 14. 验收标准

1. `dotnet build -c Release` 成功，无警告即错误项。
2. `run-gui-tests.ps1` 全部通过；`-Integration` 全部通过。
3. `pack-gui.ps1` 连续两次成功，两个 zip 条目一致且包含必备文件。
4. GUI 可在无 CLI 时启动并给出明确环境检查错误；有 CLI 时可完成 Mock 全流程。
5. 运行中可实时看到每台主机阶段变化；结束后状态与 `status -Json` 一致。
6. 任何日志、`cmdlog.txt`、进程命令行、异常消息中不出现测试口令哨兵。
7. 停止任务后进程树被终止；关闭窗口有确认；重复点击开始不会并发启动。
8. 新增品牌清单文件后，GUI 重启即可在品牌列表看到，无需改代码。

## 15. 风险与待确认

| 风险 | 缓解 |
|---|---|
| `journal.jsonl` 是唯一实时信号，阶段粒度有限 | 明确阶段映射；结束后以 `status` 为准 |
| journal 无 runId，retry 会重放旧行 | JournalTailer 启动时记录文件长度为基线，只消费基线之后的行 |
| DPAPI 熵与 CLI 不一致 | 强制 `$null` 熵；单测做 C#/PowerShell 双向解密兼容验证 |
| 秒级 `planId` 冲突 | GUI 默认输出目录带毫秒并要求空目录，prepare 前校验 |
| exe 位于 Program Files 时默认输出目录不可写 | 默认输出到 `%LOCALAPPDATA%`，并做可写性检查 |
| DPAPI CurrentUser 换用户/换机不可解密 | 文档与 UI 提示；重新生成凭据 |
| 杀进程树后介质仍挂载 | 停止后提示执行 `cleanup`，不自动清理 |
| Windows ISO 挂载/dism 耗时且需管理员 | 不确定进度 + 可取消 + 管理员提示 |
| CLI 计划文件只在结束时回写 | GUI 不依赖计划实时变化，只依赖 journal |
| `bmc-account` 口令通过环境变量注入 | 仅子进程可见；执行后清除；日志脱敏 |
| 真实多品牌 CLI 能力未实现 | 本期只承诺扩展点与 H3C；品牌清单不夸大能力 |
