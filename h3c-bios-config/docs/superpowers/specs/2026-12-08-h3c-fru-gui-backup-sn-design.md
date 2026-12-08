# H3C-FRU-Gui 设计文档（备份命名改 SN 唯一标识）

> 日期：2026-12-08
> 主题：备份文件命名从 IP 改为产品 SN 码（唯一）；恢复跨主机校验从 host 改为 SN
> 前置：v1.1.1 已交付（备份机制：每次修改前自动备份）
> 流程：tool-gui-builder + superpowers 工作流

---

## 1. 意图与背景（Why）

现场反馈：备份文件以 IP 命名会重复（同 IP 复用/多设备同网段）、不便阅读。产品 SN 码唯一，应作为备份文件名与跨主机校验依据。

现状：
- 字段备份：`<host>-<ts>-backup.json`（GUI `BackupManager.FileName` 命名，脚本照写）
- IPMI 镜像：`FRU-<host>-<ts>.bin`（脚本 `H3C-IpmiFru.ps1 Backup-IpmiFruImage` 用 `Get-IpmiHostPart` 命名）
- 备份文件内容含 `host` 字段；恢复跨主机校验比 host（脚本 + GUI 双层）

## 2. 目标 / 非目标 / 反目标

**目标**
- 新备份命名：字段 `<SN>-<ts>-backup.json`；IPMI 镜像 `FRU-<SN>-<ts>.bin`；SN 非法字符（空格/斜杠/冒号等）按 `Get-IpmiHostPart` 同款规则清洗为 `-`。
- 恢复页兼容解析旧 host 命名备份（照常列出可恢复），不迁移物理文件。
- 备份文件内容新增 `sn` 字段；恢复跨主机校验改用 SN（备份 SN ≠ 当前连接 HDM SN → 拒绝）。
- GUI `BackupManager` 的 `FileName/List/IsSameHost` 适配；GUI 修改页备份命名与恢复页跨主机校验接线。
- 文档同步（手册备份/恢复章节）。

**非目标**
- 不迁移/重命名旧备份文件（只兼容解析）。
- 不改既有恢复语义（每次修改前备份、可回滚任意历史）。
- 不重写脚本业务逻辑核心。

**反目标**
- 不把 SN 写进明文密码相关；不破坏 v1.1 功能。
- SN 缺失（无法从 result 获取）时回退 host 命名，不阻断流程。

## 3. 约束

- 脚本侧：`H3C-FRU.ps1` 备份写入加 `sn` 字段、恢复校验改 SN；`H3C-IpmiFru.ps1` 镜像命名用 SN（需能从连接会话取到 SN）。
- GUI 侧：`BackupManager.FileName(host→sn)`、`List` 新旧命名双解析、`IsSameHost` 改 SN（无 SN 回退 host）。
- SN 来源：连接时 result.json 的 `fields` 中 `product_serial_number`（Xorcore `serial_number_string`）；GUI 已有 ResultParser。
- 兼容旧命名：字段 `<host>-<ts>-backup.json`、镜像 `FRU-<host>-<ts>.bin`、旧 `-backup.bin` 均继续解析。
- 版本：VERSION 1.1.1 → 1.1.2；重打双 zip；部署到 C:\h3c-fru-gui。
- 提交纪律：只 add 本任务文件，不卷入并发会话改动。

## 4. 目录结构（增量，无新文件）

```
h3c-bios-config/
├── gui/src/H3CFruGui.Core/BackupManager.cs      # FileName/List/IsSameHost 改 SN + 兼容旧
├── gui/src/H3CFruGui/MainWindow.xaml(.cs)        # 修改页备份命名传 SN；恢复页跨主机校验
├── gui/tests/H3CFruGui.Tests/                    # BackupManagerTests 更新
├── scripts/H3C-FRU.ps1                           # 备份写 sn 字段；恢复校验 SN
├── scripts/H3C-IpmiFru.ps1                       # 镜像命名 FRU-<SN>
├── gui/VERSION                                   # 1.1.2
└── docs/使用手册-命令版.md                        # 备份命名/校验说明
```

## 5. 脚本侧改动（H3C-FRU.ps1 / H3C-IpmiFru.ps1）

### 5.1 H3C-FRU.ps1 字段备份

- 备份文件内容：现有扁平 API 键 + `host`，新增 `sn` 字段（取当前设备 `product_serial_number`；取不到则 `""`）。
- 恢复校验：`-JsonFile` 中 `sn` 非空且与当前连接设备 SN 不一致 → `throw '备份产品序列号与当前 HDM 不一致，禁止跨主机恢复'`；sn 为空回退 host 校验（兼容旧备份）。
- 纯增量：不带新参数行为不变。

### 5.2 H3C-IpmiFru.ps1 镜像命名

- `Backup-IpmiFruImage` 文件名 `FRU-<SN>-<ts>.bin`（SN 从会话/查询取，清洗同 `Get-IpmiHostPart` 规则；SN 取不到回退 host）。
- 需要确认脚本侧能否在镜像备份点取到 SN（IPMI 会话初始化时/写前查询）。若该函数无 Redfish 上下文，由 H3C-FRU.ps1 传参。

## 6. GUI 侧改动（BackupManager / 页面接线）

- `BackupManager.FileName(string ident, string ts, BackupType)`：ident 为 SN（清洗后）；Image → `FRU-{sn}-{ts}.bin`；Field → `{sn}-{ts}-backup.json`。
- `List()`：新命名解析出 SN 作 `Host` 展示列（兼容字段），旧命名照常解析。
- `IsSameHost(file, sn)`：优先读备份文件内 `sn` 字段比对；旧备份无 sn → 回退读 host 字段/文件名前缀比对。
- 修改页提交：备份文件名用当前连接 SN（从已加载 result 的 serial）；无 SN 回退 host。
- 恢复页：跨主机校验用 SN（GUI 二次校验 + 脚本硬拦双层）。

## 7. 验收

**自动化**：
- `dotnet build` 0 错误；`dotnet test` 全绿（BackupManagerTests：新命名生成/新旧双解析/SN 校验/SN 缺失回退）。
- `test-session-cache-script.ps1`/`test-fru-contract.ps1` 补跑（端口空闲则全绿）。
- pack-gui.ps1 重打：双 zip 内容一致、VERSION 1.1.2。

**实机（如实标注）**：
- 修改生成 `<SN>-<ts>-backup.json`；恢复页列出新旧备份；跨主机恢复被 SN 校验拒绝。
- IPMI 镜像 `FRU-<SN>-<ts>.bin`。

## 8. 依赖与参考

- `scripts/H3C-FRU.ps1`（字段备份/恢复校验，v1.1 已补契约）
- `scripts/H3C-IpmiFru.ps1`（镜像命名 Backup-IpmiFruImage / Get-IpmiHostPart）
- `gui/src/H3CFruGui.Core/BackupManager.cs`（v1.1 已支持脚本实际命名）
- `gui/src/H3CFruGui/MainWindow.xaml(.cs)`（修改页/恢复页接线）
