# Server Restore —— 服务器状态还原工具（M1：只读）

把压测/测试完的服务器**还原到装机前的状态**，并用报告**证明**它真的回去了。
本工具是仓库里第四套桌面工具，与 FRU / BIOS Config / 批量装机同构：GUI + CLI + 共享 Core。

## 1. 定位：还原到 P0，不是"恢复出厂"

| | 恢复出厂设置 | 本工具（目标形态：还原到 P0） |
| --- | --- | --- |
| 目标值来源 | 厂商默认值 | **P0 快照**：装机前采的那一份 |
| BIOS | 回到厂商默认 | 回到 P0 里的启动模式 / Secure Boot / 各项属性 |
| RAID | 通常删光 | 按 P0 还原**有无 VD、级别、成员盘**（P0 本来无 VD 就一直无 VD） |
| BMC | 网络/用户全重置（常失联） | 增量 PATCH 回 P0 的 IP / 用户 / 服务开关，**不做恢复出厂** |
| 结果 | 机器能开机，但不是你的配置 | 与压测前逐项一致，且报告可举证 |

> **注意阶段**：表中"按 P0 还原 RAID / 增量 PATCH BMC / 与压测前逐项一致"是**目标形态（M2 写能力）**。
> 当前 M1 **只读**：只做 probe / capture / verify / report 的"采集与证明"，不会写 BIOS/RAID/BMC，也不会重启设备。

它也不是清盘工具、装机工具、压测工具或监控平台。

### 1.1 已确认决策（2026-12-18 评审通过）

| 项 | 决策 |
| --- | --- |
| 还原目标 | **P0 快照**；无 P0 时报告明确标"无基线"（`Unverified`），不假装等价 |
| RAID 还原范围 | 只含有无 VD / 级别 / 成员盘；**不还原**条带、缓存、读写策略 |
| BMC 还原方式 | **只做增量 PATCH**，不采用"恢复出厂"，避免改网后失联 |
| 连接入口 | **登录一次后脱机可用**：首启登录并记住主机，之后直接进主窗口；在线动作再按需补登录 |

## 2. 当前状态

- **M1「能证明」已完成（只读）**：`probe` / `capture` / `verify` / `report` 四个 CLI 子命令 + GUI。
  M1 只发 GET，不写 BIOS/RAID/BMC，不重启设备。报告支持 `--mask` 脱敏（掩 SN/IP/MAC/主机名/BMC 用户名）后再对外分享。
- 测试：260 个用例全绿（`tools\dev\build.ps1 -Target restore -Test`）。
- **M2 才做写设备**（RESET 清盘/删 VD + REPLAY 回灌 BIOS/RAID/BMC + 断点续跑）。
- M1 明确不采 `os` 域：P0 采集发生在装机前，此时机器上没有系统可采。

## 3. 目录结构

```
server-restore/
├─ VERSION                     # 工具版本（独立于 h3c-bios-config）
├─ README.md                   # 本文件
├─ docs/
│  └─ 使用手册-命令版.md        # CLI 命令版手册（参数/退出码/典型流程）
├─ dist/                       # 打包产物（不入库）
│  └─ server-restore-gui.zip
└─ gui/
   ├─ ServerRestore.sln
   ├─ pack-gui.ps1             # 打包：publish → 组包 → 打 zip → 校验条目
   ├─ src/
   │  ├─ ServerRestore.Core/   # 领域逻辑（net8.0）：品牌、采集、diff、校验、报告、存储
   │  │  ├─ Brands/            # 读 shared/powershell/brands/*.brand.json
   │  │  ├─ Collect/           # identity / firmware / bios / boot / raid / bmc 采集器
   │  │  ├─ Connect/           # RedfishSession、能力探测
   │  │  ├─ Discovery/         # Redfish 资源定位（不假设 URI）
   │  │  ├─ Diff/              # 快照差异
   │  │  ├─ Model/             # Snapshot / 各域 Section
   │  │  ├─ Probe/             # 能力探测 → ProbeReport
   │  │  ├─ Report/            # Markdown 报告
   │  │  ├─ rules/             # default.rules.json（随程序发布到输出 rules\）
   │  │  ├─ Serialization/     # 快照 JSON
   │  │  ├─ Store/             # SnapshotStore（只增不覆盖）
   │  │  ├─ Transport/         # RedfishClient（只 GET）
   │  │  └─ Verify/            # 规则引擎 / Verdict
   │  ├─ ServerRestore.Cli/    # CLI（net8.0）→ ServerRestore.Cli.exe
   │  └─ ServerRestoreGui/     # WPF（net8.0-windows）→ Server-Restore.exe
   └─ tests/
      └─ ServerRestore.Tests/  # xUnit（260 用例，全离线）
```

共享层复用（不另行造轮子）：

- `shared\gui\ServerTools.Gui.Core`：DPAPI 凭据存储（`SecretProtector` + `FileCredentialStore`）、登录记忆
- `shared\gui\ServerTools.Gui.Wpf`：主题与 `ConnectionPanel`
- `shared\powershell\brands\*.brand.json`：**品牌唯一真值**，C# 直接读，随构建复制到输出 `brands\`

## 4. 构建与测试

```powershell
# 增量构建 + 测试（开发期首选）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target restore -Test

# 只跑某一类用例
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target restore -Test -Filter "FullyQualifiedName~RuleEvaluator"

# 单工程
dotnet test server-restore\gui\tests\ServerRestore.Tests\ServerRestore.Tests.csproj
```

## 5. 打包

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File server-restore\gui\pack-gui.ps1
```

产物 `server-restore\dist\server-restore-gui.zip`，解压后目录 `server-restore-gui\` 内含：

| 条目 | 说明 |
| --- | --- |
| `Server-Restore.exe` | GUI（自包含单文件，离线零依赖；进程名 `Server-Restore`） |
| `ServerRestore.Cli.exe` | CLI（自包含单文件；与 GUI 同目录，共用 `brands\` 与 `rules\`） |
| `brands\*.brand.json` | 品牌描述（9 个，随发布必须 ≥7 个） |
| `rules\default.rules.json` | 默认校验规则 |
| `VERSION` | 包内版本（当前 `0.1.0`） |
| `README.md` / `docs\使用手册-命令版.md` | 随包文档 |

打包脚本自身会断言：两个 exe、`brands\*.brand.json` ≥ 7、`rules\default.rules.json`、文档齐全，且 zip 内 `VERSION` 与 `VERSION` 文件一致；任一缺失即失败。

## 6. 部署

```powershell
# 预览（不复制、不强杀）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target restore -DryRun

# 实际部署到 C:\server-restore
powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\deploy.ps1 -Target restore
```

部署只经 `deploy.ps1`（含占用检测与 `<exe>.exe.bak` 备份），不要手工覆盖运行目录。
运行目录：`C:\server-restore`；进程名：`Server-Restore`。

## 7. 退出码（CLI / 脚本判定用）

| 码 | 含义 | 出现场景 |
| --- | --- | --- |
| 0 | 成功 / 校验一致 | `probe` 成功；`capture` 完整；`verify`/`report` 结论 Pass 或 PassWithNotes |
| 1 | 参数或连接错误 | 缺参数、未知参数、明文 `--password`、口令文件不存在、连不上、品牌不识、定位失败、快照文件损坏或找不到 |
| 2 | 校验 FAIL | `verify` / `report` 结论 Fail（与 P0 存在规则判定的硬差异） |
| 3 | 被安全护栏拦截 | 预留给 M2 的写操作护栏；M1 只读不会返回 |
| 4 | 完成但不完整 / 未验证 | **`capture` 采到一半（`meta.unknowns` 非空）也返回 4**；`verify`/`report` 结论 Unverified（无基线或缺项） |
| 5 | 中断（可重跑） | Ctrl+C 等取消 |

注意两条容易误读的约定：

- **`capture` 的 4 不是"校验失败"**，而是"快照不完整，不能当干净基线用"。
- **`report` 的退出码沿用校验结论**（Fail → 2、Unverified → 4），所以"只导出报告"在 CI 里也会因结论而失败。

## 8. 数据与安全

| 数据 | 位置 |
| --- | --- |
| 快照库 | `%ProgramData%\ServerRestore\machines\<机型>\<SN>\<阶段>.json`（同名自动加序号，**绝不覆盖**旧快照） |
| GUI 报告 | `%ProgramData%\ServerRestore\reports\report-<SN>-<时间戳>.md` |
| 登录记忆 | `%AppData%\ServerRestoreGui`（DPAPI 密文；未勾选"记住密码"时只记主机并删除该主机密文） |
| CLI 默认快照库 | 同 `%ProgramData%\ServerRestore\machines`，可用 `--store` / `--out` 覆盖 |

口令规矩：

- 只允许 `--password-file <path>` 或交互输入（不回显）；
- **明文 `--password` / `-p` 在参数解析阶段就被拒绝（退出码 1）**，口令不会进日志/命令历史；
- 禁止把口令写进任何 json/配置文件。

## 9. 相关文档

- 命令版使用手册：[`docs/使用手册-命令版.md`](docs/使用手册-命令版.md)
- 产品设计与分阶段路线：`docs/superpowers/specs/2026-12-18-server-restore-tool-design.md`
- 仓库约定：根目录 `AGENTS.md`
