# tools\dev —— 开发期加速脚本

两个脚本，只服务日常开发：**增量构建/测试** 与 **安全部署**。打包仍走各工具的 `pack*.ps1`。

| 脚本 | 作用 |
| --- | --- |
| `build.ps1` | 只构建（可选测试）受影响的工程，避免每轮全量 |
| `deploy.ps1` | 占用检测 + 备份 + robocopy 覆盖，部署到 `C:\*-gui` |

## build.ps1

```powershell
# 改 FRU：只构建 FRU 工程
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target fru

# 改 FRU 并跑 FRU 测试
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target fru -Test

# 只跑某几类用例（--filter 透传）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target shared -Test -Filter "FullyQualifiedName~FileCredentialStore"

# 改共享层（提醒：会影响三个 GUI，验证时建议 all）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target all
```

- `-Target`：`fru` / `config` / `aoto` / `restore` / `barcode` / `shared` / `all`，可逗号分隔，默认 `all`
- `-Test`：按 target 跑对应测试工程（`shared` → Core.Tests + FRU/Config 测试）
- `-NoRestore`：默认开启；工程 `obj\project.assets.json` 缺失时自动补一次还原。强制还原用 `-NoRestore:$false`

## deploy.ps1

```powershell
# 默认部署三个工具（fru / config / aoto；-Target all 与不带参数都只处理这三个）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target fru
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target config

# 进程没关：脚本会拒绝部署；确认后可强杀
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target config -Force

# 指定 zip（仅单个 target）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target aoto -ZipPath .\aoto-dev-ops\dist\aoto-dev-ops-gui.zip

# Server Restore（可选 target，不在 all/默认名单里）：先打包，再显式指定
powershell -NoProfile -ExecutionPolicy Bypass -File server-restore\gui\pack-gui.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target restore
```

`-Target` 可选值：`fru` / `config` / `aoto` / `restore` / `all`。`all` 只展开 `fru/config/aoto`；
`restore`（运行目录 `C:\server-restore`，进程名 `Server-Restore`）必须显式指定，且要求
`server-restore\dist\server-restore-gui.zip` 已存在——这样缺 restore 包时不会挡住既有三件套的部署。

顺序：查进程 → （必要时）强杀 → 解压 → 备份 `<exe>.bak` → robocopy 覆盖 → 打印 VERSION / exe 时间 / 进程状态。

## 退出码

| 码 | 含义 |
| --- | --- |
| 0 | 成功 |
| 1 | 构建/测试失败（`build.ps1`）；前置检查失败（`deploy.ps1`：zip 缺失、参数非法） |
| 2 | 目标进程正在运行，未给 `-Force`（未改动任何文件） |
| 3 | `-Force` 强杀后 10 秒仍未退出 |
| 4 | robocopy 复制失败（可能被占用）或部署后校验失败 |

## 典型日常

改 FRU 逻辑 → `build.ps1 -Target fru -Test` 快速验证 → 需要看界面时 `h3c-bios-config\gui\pack-gui.ps1` 打包 → `deploy.ps1 -Target fru` 部署 → 启动验收。

> 开发期不要打包（publish 约 70MB、几十秒），验收前再 pack。
