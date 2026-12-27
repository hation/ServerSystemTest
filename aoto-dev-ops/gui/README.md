# Aoto DevOps GUI

`Batch-OSDeploy.ps1` 的 Windows WPF 图形界面：把 CLI 的发现、计划、执行、收尾与 BMC 账号操作封装为 6 个页签，命令仍由同一个 CLI 脚本执行。

界面只负责组织输入、调用 CLI、解析 JSON 输出并展示结果；真正的安装逻辑、白名单与安全约束全部保留在 CLI 中。

## 环境要求

- Windows 10/11 x64 或 Windows Server 2019+，管理员权限运行（应用清单声明了 `requireAdministrator`）。
- 开发/构建：.NET 8 SDK（含 Windows Desktop 运行时）。
- 运行发布包：无需安装 .NET（self-contained win-x64 单文件）。
- 控制机需满足 CLI 的前置条件：可访问 H3C/中科可控 BMC 管理网、HDM 固件 ≥ `3.31`、需要时开放 SMB/TCP 445 等，详见上级目录 [README](../README.md) 与 [操作手册](../docs/operation-manual.md)。

## 源码目录

```
gui/
  AotoDevOpsGui.sln            # 解决方案
  run-gui-tests.ps1            # 测试入口（默认单元测试，-Integration 只跑集成测试）
  pack-gui.ps1                 # 发布并打包 dist/aoto-dev-ops-gui*.zip
  brands/h3c.brand.json        # H3C 品牌清单（GUI 自有清单，手工维护）
  brands/xorcore.brand.json    # 中科可控（XorcoreBMC）品牌清单（GUI 自有清单，手工维护）
  src/AotoDevOpsGui/           # WPF 应用（视图、对话框、AppState）
  src/AotoDevOpsGui.Core/      # CLI 调用、配置、解析、凭据、日志等核心逻辑
  tests/AotoDevOpsGui.Tests/   # 单元测试与标记为 Integration 的集成测试
```

## 构建与运行

```powershell
# 构建（Release）
dotnet build .\gui\AotoDevOpsGui.sln -c Release

# 开发态运行（需管理员终端；CLI 与 brands 会自动向上查找）
dotnet run --project .\gui\src\AotoDevOpsGui\AotoDevOpsGui.csproj -c Release
```

首次启动时会自动探测：

- CLI：从 `AppContext.BaseDirectory` 逐级向上查找 `Batch-OSDeploy.ps1`。
- 品牌目录：先找同级的 `brands/`，再找 `gui/brands/`，同样逐级向上。

探测失败时在“连接”页手动选择 `Batch-OSDeploy.ps1` 与 `powershell.exe`。

## 测试

```powershell
# 单元测试（默认，排除 Category=Integration）
powershell -NoProfile -ExecutionPolicy Bypass -File .\gui\run-gui-tests.ps1

# 集成测试（只跑 Category=Integration）
powershell -NoProfile -ExecutionPolicy Bypass -File .\gui\run-gui-tests.ps1 -Integration
```

测试使用 `dotnet test -c Release`；集成测试依赖本机环境（PowerShell、临时目录等），不触达真实 BMC。

## 打包

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\gui\pack-gui.ps1
```

脚本行为：

1. 读取并校验 `../VERSION`（正则 `^\d+\.\d+\.\d+$`）。
2. `dotnet publish` Release / win-x64 / self-contained / single-file。
3. 在临时目录中组装发布包，再压缩为：
   - `dist/aoto-dev-ops-gui.zip`
   - `dist/aoto-dev-ops-gui-v<version>.zip`
4. 用 `Compare-Object` 比较两个 zip 的条目列表，不一致直接报错退出。
5. 每次运行先删除旧的 `dist/aoto-dev-ops-gui*.zip` 并清理临时目录，重复打包结果一致。

`dist/` 已在 `.gitignore` 中忽略，打包产物不进入版本库。

### 发布包目录布局

zip 根目录即运行目录：

```
Aoto-DevOps-Gui.exe              # 单文件自包含应用
VERSION                          # 版本号（窗口标题显示 v<version>）
README.md
Batch-OSDeploy.ps1               # CLI 单入口（与 exe 同目录，ScriptLocator 可直接命中）
scripts/*.ps1
templates/*
config/deploy.sample.json
config/hosts.sample.csv
vendor/H3C-Redfish-Lib.ps1
vendor/H3C-Brand-Lib.ps1
docs/operation-manual.md
gui/brands/h3c.brand.json        # H3C 品牌清单（GUI 自有清单，手工维护）
gui/brands/xorcore.brand.json    # 中科可控（XorcoreBMC）品牌清单（GUI 自有清单，手工维护）
```

> `gui/brands/*.brand.json` 是 GUI 层自有清单（`id/displayName/aliases/...` 格式），与 `shared/powershell/brands/` 的 vendor profile 不同，不由 `build/Sync-Shared.ps1` 物化；改品牌下拉请直接维护本目录。

不包含 `tests/`、`docs/superpowers/`、`.superpowers/`、`dist/`、`outputs/`、`*.bak*`、`credentials.json`、真实 `hosts.csv`/`plan-*.json`/`journal.jsonl`，也不包含带本机路径的 `appsettings.json`。

## 配置与数据位置

- 应用设置：`%AppData%\AotoDevOpsGui\settings.json`（含 CLI/PowerShell 路径、输出目录、最近计划等，不保存口令）。
- 运行日志：`%AppData%\AotoDevOpsGui\app.log`（5 MB 滚动，保留 3 份，写入前脱敏）。
- 默认配置目录：CLI 根目录下的 `config/`，即 `hosts.csv`、`deploy.json`、`credentials.json`；也可在界面中显式指定。
- 计划输出：精简模式下每次生成计划自动新建 `outputs\run-<时间戳>`；高级模式在“主机与计划”页手工选择输出目录。生成 `plan-<planId>.json`、`journal.jsonl`、`summary.csv`、`summary.md`。
- 连接页的 BMC 口令只保存在内存，关闭应用即失效，不写入设置、日志或计划。

### 凭据与 DPAPI

- `credentials.json` 中 `dpapi:` 前缀的口令由 Windows DPAPI 加密，作用域是**当前用户 + 当前机器**。
- 因此凭据文件不能跨账号、跨机器复制使用；换人/换机后必须重新录入口令，否则解密失败会表现为 `CREDENTIAL_MISSING`。
- 界面中新输入的口令在保存时自动加密；已有的明文口令默认原样保留，需在凭据对话框中显式点击“加密明文口令”。
- 本次 BMC 登录口令与 `bmc-account` 的新口令只在运行时使用，不落盘。
