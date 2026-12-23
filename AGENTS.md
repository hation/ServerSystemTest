# AGENTS.md —— 项目约定（AI agent 与协作者共用）

## 1. 仓库结构

四个 WPF 工具 + 两个共享库 + 各自测试工程（`barcode-scan` 自带 Core，不使用 `shared\gui`）：

| 模块 | GUI 工程 | 共享/Core | 测试工程 | 打包脚本 | 产物 |
| --- | --- | --- | --- | --- | --- |
| FRU | `h3c-bios-config\gui\src\H3CFruGui\H3CFruGui.csproj` | `h3c-bios-config\gui\src\H3CFruGui.Core` | `h3c-bios-config\gui\tests\H3CFruGui.Tests` | `h3c-bios-config\gui\pack-gui.ps1` | `h3c-bios-config\dist\h3c-fru-gui.zip` |
| BIOS Config | `h3c-bios-config\gui\src\H3CConfigGui\H3CConfigGui.csproj` | `h3c-bios-config\gui\src\H3CConfigGui.Core` | `h3c-bios-config\gui\tests\H3CConfigGui.Tests` | `h3c-bios-config\gui\pack-config-gui.ps1` | `h3c-bios-config\dist\h3c-config-gui.zip` |
| 批量装机 | `aoto-dev-ops\gui\src\AotoDevOpsGui\AotoDevOpsGui.csproj` | `aoto-dev-ops\gui\src\AotoDevOpsGui.Core` | `aoto-dev-ops\gui\tests\AotoDevOpsGui.Tests` | `aoto-dev-ops\gui\pack-gui.ps1` | `aoto-dev-ops\dist\aoto-dev-ops-gui.zip` |
| 手机拍码汇总 | `barcode-scan\gui\src\BarcodeScanGui\BarcodeScanGui.csproj` | `barcode-scan\gui\src\BarcodeScanGui.Core` | `barcode-scan\gui\tests\BarcodeScanGui.Tests` | `barcode-scan\gui\pack-gui.ps1` | `barcode-scan\dist\barcode-scan-gui.zip` |

共享层：

- `shared\gui\ServerTools.Gui.Core\ServerTools.Gui.Core.csproj`（net8.0）
- `shared\gui\ServerTools.Gui.Wpf\ServerTools.Gui.Wpf.csproj`（net8.0-windows）
- 测试：`shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj`

运行目录 / 进程名：`C:\h3c-fru-gui`（`H3C-FRU-Gui`）、`C:\h3c-config-gui`（`H3C-Config-Gui`）、`C:\aoto-dev-ops-gui`（`Aoto-DevOps-Gui`）、`C:\barcode-scan-gui`（`Barcode-Scan-Gui`，手机拍码汇总）。

VERSION：`h3c-bios-config\gui\VERSION`（FRU 与 Config 共用）、`aoto-dev-ops\VERSION`、`barcode-scan\VERSION`。

开发期脚本：`tools\dev\build.ps1`、`tools\dev\deploy.ps1`（见 `tools\dev\README.md`）。

## 2. 环境

- Windows + PowerShell 5.1
- .NET 8（`net8.0` / `net8.0-windows`），CI 与本地一致
- 测试框架 xUnit

## 3. 常用命令

```powershell
# 单工程构建/测试
dotnet build shared\gui\ServerTools.Gui.Core\ServerTools.Gui.Core.csproj
dotnet test aoto-dev-ops\gui\tests\AotoDevOpsGui.Tests\AotoDevOpsGui.Tests.csproj

# 增量构建/测试（开发期首选）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target fru -Test
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target shared -Test -Filter "FullyQualifiedName~FileCredentialStore"
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target barcode -Test

# 部署（先 close 进程或用 -Force）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target fru
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target barcode

# 打包（仅验收前）
powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\gui\pack-gui.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File h3c-bios-config\gui\pack-config-gui.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\gui\pack-gui.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File barcode-scan\gui\pack-gui.ps1
```

## 4. 硬性规则

- **`.worktrees\**` 是其它分支的副本，禁止改动，也不要纳入任何脚本/搜索/打包范围。**
- 三个 GUI 共用 `shared\gui\ServerTools.Gui.*`；改共享层必须回归三个 GUI（打包前 `build\Sync-Shared.ps1` + `build\Test-SharedSync.ps1` 会校验漂移）。
- 口令/凭据只允许 `SecretProtector`（DPAPI）+ `FileCredentialStore` / `LoginPreferencesStore`，禁止明文落盘；`AppSettings` 类不允许出现口令字段。
- VERSION：`h3c-bios-config\gui\VERSION` 由 FRU 与 Config 共用，改任一都要同时重新打包两个；只在发布前递增，开发期不动。
- 部署只能经 `tools\dev\deploy.ps1`（保证占用检测与 exe 备份），不要手工覆盖运行目录。
- 提交信息用 `feat:` / `fix:` / `refactor:` / `docs:` / `test:` + 中文描述。

## 5. 验证入口

| 改动范围 | 必跑 |
| --- | --- |
| 共享层（`shared\gui\**`） | `build.ps1 -Target all -Test`（Core.Tests + FRU/Config/aoto 测试） |
| 仅 FRU | `build.ps1 -Target fru -Test` |
| 仅 BIOS Config | `build.ps1 -Target config -Test` |
| 仅批量装机 | `build.ps1 -Target aoto -Test` |
| 仅手机拍码汇总 | `build.ps1 -Target barcode -Test` |
| 脚本（`*.ps1`） | 对应工具测试 + 手动跑一次受影响脚本 |
| UI 验收 | `h3c-bios-config\docs\使用手册-命令版.md` 对应章节；批量装机见 `aoto-dev-ops\docs\operation-manual.md` |

## 6. 任务执行方式

- 实现与复查分离：实现由 subagent 完成，复查由独立的 reviewer 完成。
- 小改动（纯删除 / 文案 / 单文件且无逻辑风险）合并为一个任务，只在末尾做一次整体复查。
- 涉及**加密、持久化、跨层接口、脚本底层改动**的，必须单独独立复审，不能并入末尾整体复查。

## 7. 增量验证原则

- 只构建受影响的工程（`build.ps1 -Target ...`），不要每轮 `-Target all`。
- 只跑相关用例：`-Test -Filter "FullyQualifiedName~<类名或方法名>"`。
- 开发期不打包、不递增 VERSION；验收前才 `pack*.ps1`，然后 `deploy.ps1` 部署。
