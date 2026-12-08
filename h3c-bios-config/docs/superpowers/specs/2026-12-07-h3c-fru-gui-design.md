# H3C-FRU-Gui 设计文档（FRU 查看/修改/备份恢复 桌面工具）

> 日期：2026-12-07
> 主题：把 `h3c-bios-config/scripts/H3C-FRU.ps1` 包装为 Windows 桌面 exe
> 流程：tool-gui-builder（WPF 壳 + ps1 业务）+ superpowers 工作流

---

## 1. 意图与背景（Why）

现场运维人员需要在一台离线 Windows 机器上：
1. 连上一台 H3C 服务器 HDM，**一键查看** FRU 信息（品牌、序列号、资产标签等）并**导出报告**；
2. 在 GUI 里**直接修改** FRU 字段（写入不可撤销）；
3. 修改前**自动备份** FRU 数据；修改失败时**读取备份恢复**。

现有 `H3C-FRU.ps1` 已实现查看（Show，含 `-Json` 导出）、批量设置（Set，含 `-JsonFile` 回写）、交互式修改（Interactive），业务逻辑**不重写**，只做壳。脚本通过 HDM 网页私有 API（/api/fru、/api/setfru）与 Redfish FruInfo 访问远程 BMC。

> **并发方案对齐（2026-12-07 更新）**：仓库并行演进出**新 FRU 方案**——中科可控设备（XorcoreBMC）上 FRU 字段无法经 Redfish 修改，新方案启用 **IPMI FRU 写入通道**（ipmitool 按字段编辑/EEPROM 镜像备份与恢复）。脚本已新增 `-IpmiTool/-IpmiUser/-IpmiPass/-IpmiPort/-NoIpmi/-BackupDir/-RestoreImage` 参数。**本 GUI 基于最新方案构建，纳入全部 IPMI 能力**。

## 2. 目标 / 非目标 / 反目标

**目标**
- GUI 单机使用，连接单台远程 HDM（IP 可记忆），查看 FRU 并导出 JSON+文本报告。
- GUI 修改 FRU 字段：强确认、改前自动备份到 `backups/`、回读校验、失败可从备份恢复。
- 密码走 Windows 凭据管理器（首次输入后加密保存，可删除）。
- 模板（打包壳）可复用：供本项目其他工具共享。

**非目标**
- 不做批量（一次一台）。
- 不做跨机实时同步。
- 不做品牌/角色的多机自判（工具始终面向"被测服务器 HDM"单角色）。

**反目标**
- 不重写 H3C-FRU.ps1 / H3C-Redfish-Lib.ps1 的业务逻辑。
- 不把密码写进明文文件、命令行回显或日志。
- 不在 GUI 里解析人类可读日志判断进度/结论（读 `progress.jsonl` + `result.json`）。
- 不硬编码颜色/魔法数字（遵守 handycontrol-design-system 规则）。

## 3. 约束

- .NET 8 (`net8.0-windows`) + WPF + HandyControl 3.5.1；自包含单文件发布（约 68MB），目标机零安装。
- exe 与 `scripts/`（H3C-FRU.ps1、H3C-Redfish-Lib.ps1）旁挂，不打进 exe。
- **无需管理员权限**：本工具经网络访问 HDM，app.manifest 改为 `asInvoker`（模板默认 `requireAdministrator` 需覆盖）。
- ps1 含中文，必须保持 UTF-8 BOM（改动后校验首 3 字节 `EF BB BF`）。
- 部署包含 `h3c-fru-gui.zip`（日常用）与 `h3c-fru-gui-vX.Y.Z.zip`（留档）两个 zip，内容一致。
- 设计文档/计划放 `h3c-bios-config/docs/superpowers/`，交付记录按既有约定写 notes。

## 4. 目录结构（模板共享 + 工具逻辑分离）

用户决定：**打包模板类代码放项目最外层共享，工具逻辑层放本工具文件夹**。

```
ServerSystemTest/
├── gui-template/                    # 共享模板（最外层，从 tool-gui-builder assets 复制，保持通用命名）
│   ├── GuiTemplate.sln
│   ├── src/GuiTemplate/             # WPF 壳（界面 + 进程编排）
│   ├── src/GuiTemplate.Core/        # 纯逻辑（ProcessRunner/ArgsBuilder/ConfEditor）
│   ├── tests/GuiTemplate.Tests/     # xunit
│   └── src/bin/demo_task.ps1        # 契约演示脚本
└── h3c-bios-config/
    ├── gui/                         # 本工具工程（从 gui-template 复制后全局改名 H3CFruGui）
    │   ├── H3CFruGui.sln
    │   ├── src/H3CFruGui/           # exe：三页（查看/修改/备份恢复）+ 设置
    │   ├── src/H3CFruGui.Core/      # ArgsBuilder/BackupManager/HostsStore/CredentialStore/ProgressScanner/ResultParser
    │   └── tests/H3CFruGui.Tests/   # xunit
    ├── scripts/                     # H3C-FRU.ps1（契约补丁）+ H3C-Redfish-Lib.ps1（不动）
    ├── dist/                        # 打包产物（与既有 pack 约定一致）
    └── docs/                        # 手册/命令逻辑文档同步更新
```

工程名：exe 显示名 **H3C-FRU-Gui**；`AssemblyName=H3C-FRU-Gui`，`RootNamespace=H3CFruGui`。

部署形态（发布目录）：
```
h3c-fru-gui/
├── H3C-FRU-Gui.exe      # 自包含单文件
├── scripts/
│   ├── H3C-FRU.ps1
│   └── H3C-Redfish-Lib.ps1
├── backups/             # 运行时自动创建，GUI 列目录供恢复
└── out/                 # Show 报告（json + txt）+ progress/result 文件
```

## 5. 阶段 1：ps1 契约补丁（只做纯增量，不改既有行为）

在 `scripts/H3C-FRU.ps1` 新增**可选参数**（不破坏 CLI 既有用法）：

| 新增参数 | 类型 | 作用 | GUI 用法 |
|---|---|---|---|
| `-Yes` | switch | 门控所有交互提示：无密码时不再 `Read-Host`（直接报错）；`Read-YesNo` 确认跳过；Interactive 逐字段提示直接保留当前值 | 恒传 |
| `-OutDir` | string | 结果/报告/进度目录：Show 写 `fru-<ts>.json` + `fru-<ts>.txt`；所有模式写 `progress.jsonl` + `result.json` | 恒传 |
| `-BackupFile` | string | Set/Interactive 修改前，把当前可写字段的现值（扁平 API 键 JSON）写入该文件 | 修改时传 `backups/<host>-<ts>-backup.json` |
| `-IpmiTool` | string | 指定 ipmitool.exe 路径（缺省读环境变量 `H3C_IPMITOOL`） | IPMI 配置页 |
| `-IpmiUser` / `-IpmiPass` | string | IPMI 用户名/密码（缺省回退 HDM 账号） | IPMI 配置页 |
| `-IpmiPort` | int（默认 623） | IPMI UDP 端口 | IPMI 配置页 |
| `-NoIpmi` | switch | 禁用 IPMI 通道（仅 Redfish 只读展示） | IPMI 配置页开关 |
| `-BackupDir` | string | IPMI EEPROM 整块镜像备份目录（写前自动备份） | 备份/恢复页 |
| `-RestoreImage` | string | 用 EEPROM 镜像恢复 FRU（要求已启用 IPMI 通道） | 备份/恢复页"镜像恢复" |

**契约六条落地：**
1. 无门控交互 → `-Yes`：密码缺失时 `throw 'HDM 密码不能为空'`（不再卡 `Read-Host`）；写前确认 `-Force` 已有，`-Yes` 时即使无 `-Force` 也跳过。
2. UTF-8 双侧：ps1 已设 `[Console]::OutputEncoding=UTF8`（保持）；C# `ProcessRunner` 设 `StandardOutputEncoding/StandardErrorEncoding = UTF8`。
3. 进度可观测：脚本按阶段写 `progress.jsonl`（JSON Lines：`{"type":"stage","data":{"stage":"connect"}}` 等），结束写 `result.json`。**不依赖 `.done` 标记**。
4. 退出码语义：0 = 正常走完 ≠ 全部通过；结论读 `result.json` 的 `success` 字段。
5. 危险操作开关：Set 强确认由 GUI ConfirmDialog 置位，脚本侧 `-Force`（已有）+ `-Yes`。
6. UTF-8 BOM：补丁后校验首 3 字节 `EF BB BF`。

**progress.jsonl 阶段顺序**：
- 修改场景：`connect` → `query` → `backup` → `write` → `verify` → `done`
- 查看场景：`connect` → `query` → `done`
- IPMI 镜像恢复场景：`connect` → `restore` → `done`

**result.json 结构**（脚本写入，GUI 结论唯一来源）：
```json
{
  "success": true,
  "action": "Show|Set|Restore",
  "mode": "Web|Redfish|RedfishBmc",
  "vendor": "H3C|Xorcore|unknown",
  "deviceId": 0,
  "host": "10.0.0.10",
  "fields": [ { "key": "asset_tag", "label": "资产标签", "value": "..." } ],
  "writable": ["asset_tag", "..."],
  "written": [ { "key": "...", "label": "...", "old": "...", "new": "..." } ],
  "verify": "passed|failed|noop",
  "skippedAssetTag": false,
  "backupFile": "abs path or empty"
}
```

**IPMI 模式下 writable 与备份**：`$script:FruWriteMode='Ipmi'` 时，可写字段 = 全部 13 字段**除 `configuration_model`**（IPMI 模式该字段只读）。IPMI 写前会自动整块备份 EEPROM 到 `-BackupDir`，result.json 的 `backupFile` 优先取该镜像路径（`$script:IpmiLastBackup`），字段备份（`-BackupFile`）仅作字段级记录。

**Show 报告文件**（写入 `-OutDir`）：
- `fru-<ts>.json`：`-Json` 原始输出（`@($frus)` 数组，`ConvertTo-Json -Depth 6`）。
- `fru-<ts>.txt`：可读文本报告（复用现有非 `-Json` 打印逻辑改写为落盘）。

**恢复机制**：备份文件 = 当前可写字段现值的扁平 JSON（键为 API 键，如 `{"asset_tag_string":"ASSET-001","serial_number_string":"..."}`），可由既有 `-JsonFile` 消费（`Resolve-FruKey` 识别 API 键）。恢复 = `Set -JsonFile <backup> -Force -Yes`，Set-FruInfo 合并进完整 payload 全量提交并回读校验（RedfishBmc 模式仅 asset_tag 可写，备份也只含该键）。

**result.json 全退出路径必写（补丁硬性要求）**：脚本第一步即 `New-Item -Force -Directory $OutDir` 并写首行 progress `{"type":"stage","data":{"stage":"connect"}}`；此后**每一条退出路径**（成功 Show return、Set 成功、verify 失败 exit 1、catch 异常 exit 1、"未修改任何字段" return）都必须先写 result.json 再退出。GUI 的 ProgressScanner 依赖"result.json 出现 = 进度 1.0"，缺少该保证的错误场景会挂起或误报。

**Show 的 result.json 必含 writable/mode/vendor**：脚本在 `Connect-FruSession` 后已确定 `$script:FruAuthMode` 与 `$script:BmcVendor`，Show 的 result.json 一并写入 `writable`（决定修改页可编辑字段集，RedfishBmc 仅 asset_tag）、`mode`、`vendor`，避免修改页额外查询或按 mode 猜测可编辑字段。

**恢复的特殊语义（补丁定义）**：
- 备份值 == 当前值（写入从未生效）→ 走 no-diff 分支，写 result.json `success=true, verify="noop"`，GUI 提示"备份值与当前一致，无需恢复"。
- 备份中 asset_tag 为空 → 跳过该键不提交（设备端 asset_tag 必填非空，提交空值必然失败），并在 result.json 标记 `skippedAssetTag=true`，GUI 提示该字段未恢复。
- 备份文件内记录 `host` 字段；**跨主机恢复硬性禁止**：恢复前校验备份 `host` 与当前连接 HDM 地址一致，不一致直接拒绝（写入不可撤销，禁止把 A 机身份字段写到 B 机），GUI 也在恢复前二次校验并警示。

**打码**：GUI 三处（命令预览、日志流、落盘 cmdlog）统一正则 `(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+)` → `${1}***`。

## 6. 阶段 2：规格 / 计划 / 用例（四层）

- UT（Core 单测）：ArgsBuilder（每个开关传/不传、`-Pass`/`-Set` 转义、`-JsonFile` 路径）、BackupManager（命名规则、目录、损坏文件跳过）、HostsStore（读写删、去重）、CredentialStore（内存实现接口行为）、ProgressScanner（乱序不倒退、非 JSON 跳过、result.json 出现即 1.0）、ResultParser（success/verify 解析、缺字段容错）。
- PS1（脚本契约测试，`tests/test-fru-contract.ps1`，可离线跑）：`-Yes` 无密码 → 报错不挂起；含中文脚本文件首字节 `EF BB FF`；`progress.jsonl`/`result.json` 由 mock 服务器驱动写入；打码正则断言。
- UI（控件/只读/空状态）：无备份时列表空状态引导；备份列表只读；运行中锁参数区；主题切换后按钮白字。
- E2E（真实流程，需实机）：查看导出 → 修改（强确认）→ 备份出现 → 恢复 → 回读一致。

## 7. 阶段 3：建工程

1. 复制 `tool-gui-builder/assets/gui-template/` → `ServerSystemTest/gui-template/`（共享模板，保持 GuiTemplate 通用命名，供本项目其他工具复用）。
2. 复制 `gui-template/` → `h3c-bios-config/gui/`，全局改名 `GuiTemplate` → `H3CFruGui`（文件内容 + 文件名 + 目录名 + sln 工程名/路径），`dotnet build` 验证。
3. `.gitignore` 含 `bin/`、`obj/`。
4. 复制 `references/handycontrol-design-system.md` → 项目 `.trae/rules/handycontrol-design-system.md`。
5. app.manifest 改为 `asInvoker`（本工具无需管理员）；`Program.cs`（DPI + 软件渲染）保留。
6. 启动骨架必带：`app.manifest`、`Program.cs`、`Themes/DesignSystem.xaml`（含 `ButtonTextBrush`）。
7. 部署包打包脚本 `pack-gui.ps1`：`dotnet publish ... -c Release -r win-x64 --self-contained -p:PublishSingleFile=true` → 组包 `dist/h3c-fru-gui.zip` + `dist/h3c-fru-gui-vX.Y.Z.zip`（先删旧包，内容一致，VERSION 递增，当前 v1.0.0）。

## 8. 阶段 4：Core 组件与必测点

| 组件 | 职责 | 必测点 |
|---|---|---|
| `FruArgsBuilder` | 拼 `H3C-FRU.ps1` 参数：`-Base/-User/-Pass/-Action/-DeviceId/-Set/-JsonFile/-Force/-Yes/-OutDir/-BackupFile/-Json` 及 IPMI 组 `-IpmiTool/-IpmiUser/-IpmiPass/-IpmiPort/-NoIpmi/-BackupDir/-RestoreImage`，单引号翻倍转义 | 每个开关传/不传；`-Set "asset_tag=A'B"` 转义；`-Pass` 恒传且打码；IPMI 参数仅在启用时传 |
| `BackupManager` | `backups/` 列表、命名 `<host>-<ts>-backup.json`、读备份校验 JSON | 命名、去重、损坏文件跳过、空目录 |
| `HostsStore` | `%AppData%\H3C-FRU-Gui\hosts.json` 读写删、去重 | 读写删、非法 JSON 容错、空 |
| `CredentialStore` | `ICredentialStore` 接口；`MemoryCredentialStore` 单测；真实 Windows P/Invoke 留实机 | 读写删、覆盖写 |
| `ProgressScanner` | `progress.jsonl` + `result.json` → 0..1 单调进度 | 乱序不倒退、非 JSON 跳过、result 出现 → 1.0 |
| `ResultParser` | 解析 `result.json` → success/verify/written | 缺字段容错、success=false 不误判 |

## 9. 阶段 5：页面接线

三页（TabControl）+ 状态栏。每页五段式：参数控件 → `FruArgsBuilder` → `ProcessRunner` → 日志流 + 进度 → 结果入口（打开目录）。

- **查看**：HDM 地址（下拉记忆）、用户名、密码（凭据管理器读取，无则输入+可保存）、设备号（默认第一个）、"连接并查看" → 展示字段表（label/value，只读）→ "导出报告"（`Show -Json -OutDir out/<ts>`，自动写 json+txt）→ 打开目录。结论读 result.json。
- **修改**：加载当前值（Show）→ 编辑可写字段（仅 writable 允许；IPMI 模式下可编辑 12 字段不含 configuration_model；Redfish 模式仅 asset_tag），超 32 字节 GUI 侧提示 → **强确认**（ConfirmDialog 输入「确认修改」，列出改动明细 旧→新）→ 自动备份（`-BackupFile`；IPMI 模式同时 `-BackupDir` 镜像备份）→ 提交（`Set -Force -Yes`）→ 显示回读校验结果（result.json verify）。失败时给出"从备份恢复"入口。
- **备份/恢复**：列出 `backups/` 全部备份（字段备份 + IPMI EEPROM 镜像，区分来源/类型）；选择 → "恢复"（字段备份走 `Set -JsonFile <backup> -Force -Yes`；镜像走 `-RestoreImage`，均强确认）→ 回读校验。无备份时显示空状态引导。
- **IPMI 配置**（查看/修改页参数区）：ipmitool 路径、IPMI 用户名/密码/端口、启用开关（默认启用，中科可控设备自动尝试；`-NoIpmi` 时仅 Redfish 只读）。配置持久化到 `%AppData%\H3C-FRU-Gui\ipmi.json`（不存密码，密码走凭据管理器）。
- 运行态共享（MainWindow 持有 `_proc`），切页后停止按钮仍有效。
- 日志批量合并后 Dispatcher 追加；命令预览/日志/cmdlog 三处打码（含 `-IpmiPass`）。

## 10. 阶段 6：打磨

- 空状态引导（无备份/无地址记忆时给下一步动作）。
- 破坏性操作强确认（输入指定文字 + 列出目标）。
- 主题切换：换皮肤 + 重载 Theme.xaml + 重建窗口三步；深色加颜色键覆盖（参考 hard-won-patterns 第 5 节）。
- 主/危险按钮显式 `Foreground="{StaticResource ButtonTextBrush}"`；内容容器 `Background="{DynamicResource BackgroundBrush}"`。
- 界面文本三级语义刷，XAML 内禁止硬编码颜色。

## 11. 阶段 7：发布与部署

- 打包命令：`dotnet publish src/H3CFruGui/H3CFruGui.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true`。
- 部署包 = exe + `scripts/` + `backups/`（运行时建），旁挂同级。
- `pack-gui.ps1` 纪律：逻辑变更才重打；先删旧包再建；产物时间戳与包内关键文件 hash 校验；exe 被占用先关进程再复制。
- 版本：v1.0.0 起步，VERSION 文件同步。

## 12. 阶段 8：验收

**自动化（一条命令跑完）**：
- `dotnet build H3CFruGui.sln -c Release` 0 错误
- `dotnet test ... -c Release` 全绿
- `test-fru-contract.ps1` 全过（`-Yes` 不挂起、BOM、progress/result、打码）

**实机清单（无自动化验证，如实汇报）**：
- 真实 HDM：查看导出、修改强确认、备份生成、恢复回读一致
- IPMI 通道：中科可控设备启用 ipmitool、写非 asset_tag 字段、EEPROM 镜像备份与 `-RestoreImage` 恢复
- 凭据管理器读写删（真实 P/Invoke）
- 双击 exe 无 UAC（asInvoker）
- 深色/浅色切换文字对比度
- 中科可控 XorcoreBMC（RedfishBmc 模式仅 asset_tag 可写）修改与恢复

## 13. 依赖与参考

- `scripts/H3C-FRU.ps1`：契约补丁（新增 `-Yes/-OutDir/-BackupFile` + progress/result/report 落盘）。
- `scripts/H3C-Redfish-Lib.ps1`：不改；复用 `Resolve-FruKey`/`Set-FruInfo`/`New-FruPayload` 等。
- `tool-gui-builder/references/gui-handbook.md`、`hard-won-patterns.md`、`handycontrol-design-system.md`。
- 模板：`tool-gui-builder/assets/gui-template/` → 最外层 `gui-template/`（共享）。
