# Aoto DevOps GUI 使用手册（批量装系统）

适用版本：`v1.5.0`（窗口标题会显示 `v<版本号>`）
适用对象：第一次打开界面、被一堆配置项劝退的现场实施人员。

先记住一句话：**界面只是 `Batch-OSDeploy.ps1` 的图形外壳，「主机与计划」页默认是精简模式，真正每次都要你填的只有 5 项：主机名、操作系统、ISO、主机 BMC 账号/口令、系统口令。** 其余由工具自动推导或自动准备；展开「高级设置」即高级模式，按老办法手工填全部 8 类信息（见 0.1）。

---

## 0. 先看这张表：哪些必须填，哪些不用管

### 0.1 真正需要你准备的（精简模式必填 5 项，高级模式 8 类）

「主机与计划」页默认进入**精简模式**：只呈现必填项，其余由工具自动推导/自动准备；把「高级设置」展开即**高级模式**，全部字段按老办法由你手工填。

| # | 页面 | 项目 | 精简模式 | 高级模式 | 填什么 / 不填的后果 |
| --- | --- | --- | --- | --- | --- |
| 1 | 连接 | CLI 路径 | 自动探测 | 同左 | `Batch-OSDeploy.ps1` 的完整路径；不填所有按钮都会提示“请先配置 CLI 路径” |
| 2 | 连接 | 输出目录 | **不用管**：每次生成计划自动新建 `outputs\run-<时间戳>` | 需要准备一个**空目录** | 用来放 `plan-*.json`、`journal.jsonl`、`summary.*`；高级模式复用旧目录会报“输出目录必须为空或不存在” |
| 3 | 连接 | BMC 用户名 / 口令 | 仅用“发现”页扫描时需要（不计入 5 项） | 同左 | 只用于“发现”页扫描 BMC，不参与安装；不填只能探测端口，扫不出可登录的候选 |
| 4 | 主机与计划 | 主机清单 | **需要**：`IP` + `主机名` | **需要** | 主机名必填：精简模式在生成计划前阻断并提示；高级模式到安装应答盘阶段报“缺少主机名” |
| 5 | 主机与计划 | 操作系统 | **需要**（默认 `kylin`） | 同左 | `kylin` 或 `windows`；不填无法生成计划 |
| 6 | 主机与计划 | ISO 路径 | **需要**：ISO 可放本机任意位置（同卷 NTFS 会自动硬链接进共享根） | **需要**：必须直接放在 `share.path` 目录里 | 无法生成计划 |
| 7 | 主机与计划 | `share.path` | **自动**：`C:\ProgramData\AotoDevOps\share` | **需要**手工填 | 控制机上准备共享给 BMC 的目录（绝对路径，必须已存在）；高级模式不填安装时报 `SHARE_NOT_CONFIGURED` |
| 8 | 主机与计划 | `share.unc` | **自动**：按与 BMC 同网段的以太网网卡推导 `\\<本机IP>\OSDEPLOY` | **需要**手工填 | BMC 能访问到的控制机地址，如 `\\192.168.1.50\OSDEPLOY`；高级模式多网卡时可能自动选错网卡，导致挂载失败 |

精简模式下必填就是 5 项：主机名（第 4 类）、操作系统（第 5 类）、ISO（第 6 类）、主机 BMC 账号/口令（见下面凭据表第 1 行）、系统口令（见下面凭据表 `system` 行）。连接页的 BMC 用户名/口令（第 3 类）只在用“发现”页扫描时才需要；第 2、7、8 类与 `share` 凭据都由工具自动推导或自动准备。

另外还有一类“凭据”，必须在**生成计划之前**准备好（精简模式下必填的是主机 BMC 账号/口令与系统口令）：

| 凭据段 | 精简模式 | 高级模式 | 用途 |
| --- | --- | --- | --- |
| 每台主机条目（键 = 主机 IP） | 精简区填「BMC 账号」「BMC 口令」，对主机表全部 IP 生效 | 在“编辑凭据…”里逐台填 `user`、`pass` | 登录该主机 BMC/HDM |
| `share` | **自动**：凭据文件已有 `share` 条目则复用；本机没有同名账号时自动创建普通用户 `osdeploy` 并生成随机口令（DPAPI 存入 `credentials.json`） | 在“编辑凭据…”里手工填 `user`、`pass` | 控制机 SMB 共享的 Windows 账号 |
| `system` | 精简区填「新系统用户名」「系统口令」；用户名默认 `kylin`，口令同时写入 `sysPassword` 与 `rootPassword` | 在“编辑凭据…”里手工填 `sysUser`、`sysPassword`；Kylin 还要 `rootPassword`；`sshPublicKey` 可选 | 安装后系统的账号与口令。Kylin 的 `sysUser` 不能为 `root`（root 口令由 `rootPassword` 单独设置，应答生成会报错），请填普通用户（默认 `kylin`） |

> 顺序很重要：**主机清单 → 凭据 → 安装配置 → 生成计划 → 安装**。
> 精简模式下，点“生成计划”时会自动合并保存 `hosts.csv`、`deploy.json` 与 `credentials.json`（含自动准备的 `share` 账号），不需要再手工点“保存主机”“保存安装配置”或“编辑凭据…”。
> 高级模式下，如果生成计划时凭据文件还不存在，计划里就没有凭据文件路径，安装会直接失败；这种情况下补完凭据后必须重新生成计划。（精简模式每次生成计划都会保存并传入凭据文件路径。）

### 0.2 这些保持默认，不要动

| 字段 | 默认值 | 什么时候才需要改 |
| --- | --- | --- |
| PowerShell 路径 | `powershell.exe` | 只有你明确知道要用另一个 PowerShell 时才改 |
| 品牌 | `H3C`（下拉显示 `H3C（HDM）`）；中科可控为 `XorcoreBMC` | 安装链路支持 H3C 与中科可控（`XorcoreBMC`，自动走 NFS 介质后端，见 5.7），其他品牌仅能发现 |
| `share.credentialRef` | `share` | **不要改**。安装时按 `share` 这个条目取共享账号，改成别的名字不会被使用 |
| `raid.mode` | `auto` | 需要手工指定建卷时才改 `manual` |
| `raid.level` | `RAID1` | 按服务器实际盘数、RAID 卡能力调整 |
| `raid.createIfAbsent` | 勾选 | 不希望自动建卷时取消 |
| `firmware.minHdm` | `3.31` | 现场 HDM 固件门槛不同才改 |
| `firmware.onUnsupported` | `gate` | 低固件希望“告警但继续”才改 `fallback` |
| `windows.imageName` | `Windows Server 2022 SERVERSTANDARD` | 换 Windows 版本/版本名时才改 |
| 系统模板 | `kylin-v10sp3-desktop`（Kylin）/ `windows-server2022`（Windows） | 换应答模板时才改；如装无图形 Kylin 可改为 `kylin-v10sp3-minimal` |
| `callback` | 空 | 只有对接外部回调时才填，日常留空 |
| 并发数 / 安装超时 | `4` / `3600` 秒 | 机器多可适当加并发；Windows 安装慢可改 `5400` |

---

## 1. 工具在做什么

```
精简模式：连接 → 发现 BMC → 加入 hosts.csv → 补主机名 → 选 ISO、填 BMC 账号/口令与系统口令
         → 生成计划（自动准备共享目录/输出目录/凭据）→ 开始安装 → 看状态/重试失败 → 清理收尾

高级模式：连接 → 发现 BMC → 加入 hosts.csv → 补主机名/磁盘 → 填安装配置 → 编辑凭据
         → 生成计划 → 开始安装 → 看状态/重试失败 → 清理收尾
```

`install` 实际做的事（按台）：

1. 用凭据文件登录该主机 BMC。
2. 预检：固件版本、虚拟介质槽位、存储、电源状态。
3. RAID：已有可用卷则直接用，否则按 `raid.*` 建卷。
4. 在 `share.path` 下生成该主机的应答镜像 `answer-<planId>-<ip>.img`。
5. 在控制机建/复用只读 SMB 共享（H3C）或启动内置只读 NFSv3 服务端（`XorcoreBMC`），把 ISO（CD）和应答盘（HD）挂到 BMC。
6. 设置 UEFI 引导并等待安装完成。
7. 卸载介质、恢复引导项（`XorcoreBMC` 逐槽 Eject）。
8. 成功结果为 `DONE_UNVERIFIED`：BMC 侧证据显示装完了，但控制机访问不到业务网，需要人工登录新系统复核。

---

## 2. 第一次使用：照着点一遍（单台）

### 2.1 解压与启动

1. 解压 `dist/aoto-dev-ops-gui-v1.5.0.zip` 到本地目录，**不要只拷贝 exe**，exe 需要和 `Batch-OSDeploy.ps1`、`scripts/`、`vendor/` 在同一套目录里。
2. 双击 `Aoto-DevOps-Gui.exe`，系统会弹 UAC，选择“是”（必须以管理员身份运行）。
3. 窗口标题显示版本号，说明程序正常。

### 2.2 “连接”页：只做 4 件事

| 操作 | 说明 |
| --- | --- |
| 确认“CLI 路径” | 正常情况下已自动填好；为空就点“自动探测”，仍失败再点“浏览…”选 `Batch-OSDeploy.ps1` |
| 确认“输出目录” | 默认是 `%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-<时间戳>`；精简模式生成计划时会自动新建本次目录，不用手工准备；只有展开“高级设置”走高级模式时，才需要自己保证是新的空目录 |
| 填“BMC 用户名”和“BMC 口令” | 只用于“发现”页扫描；口令只在内存中，不落盘 |
| 选“品牌” | 保持 `H3C（HDM）`；中科可控选 `中科可控（XorcoreBMC）` |

然后点“环境检查”。四项都变绿（CLI 脚本、PowerShell、输出目录、运行环境）再往下走；有红色项按提示修正。最后点“保存设置”。

> 注意：这里填的 BMC 口令**不会**用于安装。安装每台机器时用的是“编辑凭据…”里按 IP 保存的账号口令。

### 2.3 “发现”页：扫出 BMC

1. “范围”默认已填本机物理网段；也可以填 `10.20.30.0/24,192.168.1.12` 这种 CIDR/IP，逗号分隔。
2. “端口”保持 `443,80`，“超时”留空或填 `90`。
3. 点“扫描”。结果表只展示嗅探成功的 BMC 候选（`IP:端口`、品牌、状态、说明）；关闭/未响应/端口开放但非 BMC 的设备不显示，看状态栏汇总（目标/开放/候选）判断扫描情况。
4. 识别为 H3C 或中科可控（`XorcoreBMC`）的候选默认勾选；其他品牌需手动勾选。安装链路支持 H3C 与中科可控（`XorcoreBMC`，自动走 NFS 介质后端，见 5.7），其他品牌仅能发现。
5. 勾选后点“加入 hosts.csv”。这一步会自动创建/更新 CLI 根目录下的 `config/hosts.csv`。

> 旧版本写入的 `hosts.csv` 记录不会被自动改写：如果里面还有 `Huawei` 等旧品牌（例如旧版本把中科可控写成 `Huawei` 的那行），请到“主机与计划”页删除该行后重新扫描加入，或在高级模式（展开“高级设置”）里把品牌改为 `XorcoreBMC`。精简模式下品牌为空或不在清单（`H3C`、`XorcoreBMC`）时会阻断生成计划并提示。

如果扫不到：

- 确认控制机能访问 BMC 管理网；
- 确认“连接”页的 BMC 用户名/口令正确；
- 确认 BMC 管理口已启用、443/80 没被防火墙拦截；
- 跨网段时在“范围”里直接写目标 CIDR，不要依赖本机网段。

### 2.4 “主机与计划”页：补主机信息

本页默认精简模式，左侧主机表只显示 `IP`、`主机名` 两列（品牌、磁盘序号、允许重装、备注收在「高级设置」里，数据仍保留）。

“加入 hosts.csv”会带出 IP、品牌和备注，同时把磁盘序号设为 `0`、允许重装设为否；主机名还需要你补：

| 列 | 怎么填 |
| --- | --- |
| IP | 已自动带出 |
| 品牌 | `H3C` 或 `XorcoreBMC`（由发现结果自动带出） |
| 主机名 | **必填**，例如 `node-012`；会成为新系统的主机名 |
| 磁盘序号 | 默认 `0`，对应第 1 块盘（`sda`）；`1` 对应第 2 块，以此类推（只映射 `sd*`，NVMe 等非 `sd*` 盘无法用 diskIndex 指定；默认优先 `sda`，仅当 `sda` 不在候选盘时才由回退逻辑选最大候选盘）。Kylin 安装时作为**优先盘**提示（由 ks 的 `%pre` 动态确认实际目标盘：应答盘/可移动盘/光驱/只读/`iso9660`/小于 1GiB 设备自动排除；默认 `0` 时 `sda` 不可用会改用最大候选盘；显式指定非 `sda` 盘（序号 >0）不可用时会报错中止，不会改选其他盘）。多盘环境请核对盘符/容量后再执行（会清盘） |
| 允许重装 | 建议先不勾；在 GUI 里它主要是提醒标记，真正点“开始安装”时仍会再确认 |
| 备注 | 随意，例如机房位置 |

手工添加也可以：点“新增行”，填好后点“保存主机”。保存时会校验 IP 格式、重复 IP、磁盘序号。

> 注意：用“从 CSV 导入…”导入其他目录的 `hosts.csv` 后，`deploy.json` 会跟着改到该目录下。建议始终使用默认的 `config/` 目录，避免配置文件到处跑。

### 2.5 简化流程（装麒麟，精简模式）

装麒麟按下面顺序点一遍即可（「主机与计划」页默认精简模式，只显示必填项；模式速查见 0.1，切换规则见本节末尾）。

**只需要填这些（必填 5 项；新系统用户名默认已填）：**

| 位置 | 填什么 | 说明 |
| --- | --- | --- |
| 主机表 | `IP` + `主机名` | 发现页“加入 hosts.csv”后 IP 已带出，只需补主机名 |
| 操作系统 | 保持 `kylin` | 也保留了 `windows` 选项 |
| 系统模板 | 默认不动 | 保持 `kylin-v10sp3-desktop`（Kylin）或 `windows-server2022`（Windows）；要装无图形版 Kylin 时改为 `kylin-v10sp3-minimal`。下拉按当前操作系统过滤可选项，也可手输；保存到 `deploy.json` 的 `templates.<os>`，生成计划时传 `-Template` |
| ISO 路径 | 点“浏览…”选麒麟 ISO | 例如 `Kylin-Server-V10-SP3-...x86_64.iso`；ISO 不必事先放进共享目录。**中科可控（`XorcoreBMC`）需选择补丁 ISO 副本（`...-ks.iso`）**，见 5.7 与 operation-manual §15.5 |
| BMC 账号 / BMC 口令 | 对主机表全部 IP 生效 | 口令框留空表示沿用 `credentials.json` 里已存口令；新主机必须填 |
| 新系统用户名 | 默认 `kylin`，可改 | 安装后新系统的账号。Kylin 的 `sysUser` 不能为 `root`（root 口令由 `rootPassword` 单独设置，应答生成会报错），请填普通用户（默认 `kylin`） |
| 系统口令 | 一个框 | 同时用于普通用户与 root；需要拆成两个不同口令时，展开“高级设置”用“编辑凭据…” |

**以下由工具自动推导 / 自动准备，精简模式不用管：**

| 项目 | 自动结果 |
| --- | --- |
| 共享目录 `share.path` | `C:\ProgramData\AotoDevOps\share`（不存在会自动创建） |
| ISO 共享 | ISO 与 `C:` 同卷 NTFS 时，用硬链接挂进共享根（零拷贝、不改原文件）；跨卷/非 NTFS 时不复制，直接提示改高级设置手填 |
| 共享地址 `share.unc` | 按与 BMC 同网段的以太网网卡推导 `\\<本机IP>\OSDEPLOY`；找不到同网段网卡时回退：候选中第一个有网关的以太网卡，否则按网卡名序第一块，并给出黄色提示（摘要里标“已回退”）。多台主机不在同一 /24 时黄色提示但不阻断（仅按首台主机推导） |
| 输出目录 | 每次点“生成计划”自动新建 `%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-<yyyyMMdd-HHmmss>`，不用手工清空旧目录 |
| 共享账号 `share` | 凭据文件已有 `share` 条目则复用；本机没有 `osdeploy` 账号时自动创建普通用户（非管理员）并生成随机口令，DPAPI 加密存入 `credentials.json` |
| 品牌 | 用发现结果：`H3C` 或 `XorcoreBMC`；品牌为空或不在清单时会阻断并提示 |

右侧只读摘要框会显示当前推导出的共享目录、共享地址与输出目录说明，点“生成计划”前可据此确认。

**步骤：**

1. “连接”页确认 CLI 路径，点“环境检查”通过（精简模式下输出目录自动新建，不用先准备空目录）。
2. “发现”页扫描，勾选 H3C / 中科可控（`XorcoreBMC`）候选，点“加入 hosts.csv”。
3. 回到“主机与计划”页（默认精简模式）：补主机名 → 确认操作系统 `kylin` → 选 ISO → 填 BMC 账号 / 口令 → 填新系统用户名（默认 `kylin`）/ 系统口令。
4. 点“生成计划”。工具会自动准备共享目录与 ISO 链接、推导 `share.unc`、新建本次输出目录、合并保存 `hosts.csv` / `deploy.json` / `credentials.json`（必要时创建本机 `osdeploy` 账号），然后生成计划并自动切到“执行”页。
5. “执行”页确认主机列表，点“开始安装”。
6. 安装结束后点“清理收尾”；橙色 `DONE_UNVERIFIED` 按第 6 节步骤人工复核。

**精简模式与高级模式：**

- 「高级设置」**收起**（默认）= 精简模式：生成计划时 `share.path`、`share.unc`、输出目录按上面的推导结果写入，系统账号/口令按精简区填写写入（品牌以发现结果为准），会覆盖 `deploy.json` 里旧的手填值。
- 「高级设置」**展开** = 高级模式：完全以手工填写为准，沿用原有校验（包括输出目录必须为空或不存在），不触发自动共享准备/账号创建，也不自动新建输出目录；主机表恢复显示品牌、磁盘序号、允许重装、备注 4 列，品牌异常只警告不阻断。
- 再次收起就回到精简模式。两种模式共用同一份 `hosts.csv` / `deploy.json` / `credentials.json`；每次进入本页默认精简（本次运行内展开高级后切到别的页再回来，也会回到精简）。

### 2.6 高级模式：填安装配置

展开「高级设置」后，右侧会显示完整的安装配置（deploy.json）。日常用精简模式时这些都可以不管；需要手工控制共享目录/共享账号时关注这些：

| 字段 | 示例 | 说明 |
| --- | --- | --- |
| 操作系统 | `kylin` 或 `windows` | 决定用哪套应答文件 |
| 系统模板 | `kylin-v10sp3-desktop`（Kylin）或 `windows-server2022`（Windows） | 按当前操作系统过滤的可选模板 id（如 `kylin-v10sp3-minimal`），也可手输；保存到 `deploy.json` 的 `templates.<os>`，生成计划时传 `-Template` |
| ISO 路径 | `D:\osdeploy\share\Kylin-Server.iso` | **必须直接放在 `share.path` 目录下**，不能放子目录 |
| `share.path` | `D:\osdeploy\share` | 控制机上的共享目录，必须已存在、绝对路径 |
| `share.unc` | `\\192.168.1.50\OSDEPLOY` | 主机部分填 **BMC 能访问到的控制机 IP**（多网卡时尤其要手填） |
| `share.credentialRef` | `share` | 保持默认 |
| `raid.mode` | `auto` | 默认即可 |
| `raid.level` | `RAID1` | 按实际 RAID 卡调整 |
| `raid.createIfAbsent` | 勾选 | 默认即可 |
| `firmware.minHdm` | `3.31` | 默认即可 |
| `firmware.onUnsupported` | `gate` | 默认即可 |
| `windows.imageName` | `Windows Server 2022 SERVERSTANDARD` | 仅 Windows 需要；必须与 ISO 里的索引名完全一致 |
| `callback` | 留空 | 日常不用 |

填完点“保存安装配置”。如果只是临时用，也可以不点，生成计划时会自动保存。

> `share.path` 和 ISO 的规则：ISO 的**父目录**必须与 `share.path` 完全一致。例如 `share.path=D:\osdeploy\share`，ISO 就必须是 `D:\osdeploy\share\xxx.iso`，不能是 `D:\osdeploy\share\iso\xxx.iso`。ISO 文件名建议只用英文、数字、点、下划线、短横线，避免空格和中文。

### 2.7 “编辑凭据…”：三段都要填（高级模式）

点“编辑凭据…”，会打开凭据对话框：

1. **主机凭据**：每台主机一行，键是 IP。填 BMC 登录用户和口令。
   - 如果列表为空，说明 `hosts.csv` 还没保存；先回上一页“保存主机”，再重新打开本对话框。
2. **share**：控制机上用于 SMB 共享的 **Windows 账号**和口令，不是 BMC 账号。
   - 建议在控制机建一个专用本地账号（如 `osdeploy`），给它共享目录的读取权限。
3. **system**：安装后系统的账号。
   - `sysUser`、`sysPassword` 必填；
   - Kylin 的 `sysUser` 不能为 `root`（root 口令由 `rootPassword` 单独设置，应答生成会报错），请填普通用户（默认 `kylin`）；
   - Kylin 还要求 `rootPassword`；
   - `sshPublicKey` 可选。

新输入的口令保存时会自动加密成 `dpapi:`。已有的明文口令可以点“加密明文口令”。口令框留空表示“不修改已存口令”。最后点“保存（加密）”。

> 凭据对话框保存时会同时校验 `share` 和 `system`，所以如果共享账号还没准备好，先别保存，等三段都齐了再一起保存。

### 2.8 生成计划

> 精简模式下输出目录会自动新建，直接点“生成计划”即可；下面第 1 步的空目录要求只针对高级模式。

1. 确认“输出目录”是**空目录**。如果不是，点“浏览…”新建一个，例如 `...\outputs\run-20261212-01`。
2. 点“生成计划”。
3. 成功后会提示计划路径，并自动切到“执行”页：
   ```
   计划已生成：...\plan-20261212-101500.json（主机 1，允许 1）
   ```
4. Windows 镜像会额外挂载 ISO 读取 `install.wim` 索引，耗时可能几分钟，属正常现象。

如果提示“输出目录必须为空或不存在”，换一个新目录即可。**每次重新生成计划都要用新目录**，不要复用上一次的计划目录。

### 2.9 执行安装

1. 并发数保持 `4`，安装超时保持 `3600`（Windows 可改 `5400`）。
2. 点“开始安装”，在确认框里确认；如果确认框列出了 `allowReinstall=false` 的主机，说明这些机器也在本次安装范围内。
3. 页面每 0.5 秒读取一次 `journal.jsonl`：
   - 失败行标红；
   - `DONE_UNVERIFIED` 标橙，表示“BMC 侧显示装完，但需要人工复核”。
4. 安装过程中可点“停止”，但停止**不会**自动清理介质，之后要点“清理收尾”。

> 重要：**“开始安装”会对计划里所有主机执行安装/重装，不只是失败的主机。**
> 如果第一批有失败，后续请点“重试失败”，不要重复点“开始安装”，否则已经装好的机器会被再次重装。

### 2.10 收尾

安装结束后点“清理收尾”：

- 卸载 BMC 上的 CD/HD 虚拟介质（`XorcoreBMC` 按实际存在的 CD1/HD1 逐槽 Eject，缺一个槽位不影响另一个）；
- 恢复引导项；
- 删除本次生成的 `answer-<planId>-<ip>.img`；
- **不会**回滚已经写入磁盘的系统。

失败主机的介质默认保留，方便现场排查；确认不再需要后再清理。

---

## 3. 页面逐项说明

### 3.1 连接

| 字段/按钮 | 必填 | 说明 |
| --- | --- | --- |
| CLI 路径 | 是 | `Batch-OSDeploy.ps1` 路径；发布包同目录会自动探测 |
| 浏览… / 自动探测 | - | 自动探测从 exe 所在目录逐级向上找 |
| PowerShell 路径 | 默认 | 默认 `powershell.exe`，建议使用 Windows PowerShell 5.1 |
| 输出目录 | 是（高级模式） | 计划与日志输出位置；高级模式生成计划时要求为空或不存在，精简模式每次自动新建 `outputs\run-<时间戳>` |
| BMC 用户名 | 发现时需要 | 会被记住，方便下次扫描 |
| BMC 口令 | 发现时需要 | 只在内存中，关闭程序即失效，不写入设置/日志/计划 |
| 凭据文件 | 是 | 默认 `config/credentials.json`；也可显式指定其他路径 |
| 品牌 | 默认 | 发布包自带 H3C 与中科可控（XorcoreBMC）两份清单 |
| 环境检查 | - | 检查 CLI 脚本、PowerShell、输出目录可写、Windows/DPAPI 环境 |
| 保存设置 | - | 保存到 `%AppData%\AotoDevOpsGui\settings.json`（不含口令） |

### 3.2 发现

| 字段/按钮 | 说明 |
| --- | --- |
| 范围 | CIDR 或单个 IPv4，逗号分隔；留空 = 本机物理网段 |
| 填入本机网段 | 打开“设置本机 IP”弹窗，选择网卡后回填该网卡 `/24` 网段 |
| 端口 | 默认 `443,80`，逗号分隔；留空也用默认 |
| 超时（秒） | 5–600；留空使用默认 |
| 扫描 | 调用 `discover`，只探测，不修改任何主机 |
| 取消 | 取消本次扫描 |
| 全选 / 全不选 | 只对可勾选行生效 |
| 加入 hosts.csv | 把勾选主机写入白名单；自动跳过已存在 IP |

结果列：`IP`、`端口`、`品牌`、`状态`、`说明`、`来源`。结果表只展示嗅探成功的 BMC 候选；关闭/未响应/端口开放但非 BMC 的设备不显示，看状态栏汇总（目标/开放/候选）判断。

### 3.3 主机与计划

本页默认精简模式，展开「高级设置」为高级模式（模式速查见 0.1，完整流程见 2.5）。

主机表列：

| 列 | 说明 |
| --- | --- |
| IP | 唯一操作白名单；不能为空、不能重复 |
| 品牌 | `H3C` 或 `XorcoreBMC`；安装链路支持 H3C 与中科可控（`XorcoreBMC`，自动走 NFS 介质后端，见 5.7），其他品牌仅能发现 |
| 主机名 | 安装应答文件必需 |
| 磁盘序号 | 0 基序号，`0=sda`、`1=sdb`…（仅映射 `sd*`）；RAID 选盘按它；Kylin 安装时作为 `%pre` 选盘的**优先盘**提示（应答盘/可移动盘/光驱/只读/`iso9660`/小于 1GiB 设备自动排除；默认 `0` 时 `sda` 不可用改用最大候选盘；显式非 `sda` 优先盘不可用时报错中止，不改选其他盘；NVMe 等非 `sd*` 盘无法用 `diskIndex` 指定，默认优先 `sda`，仅当 `sda` 不在候选盘时才由回退逻辑选最大候选盘） |
| 允许重装 | 命令行里不带 `-Yes` 时会阻止重装；GUI 安装固定带 `-Yes`，只在确认框里提示 |
| 备注 | 自由文本 |
| 模板 | 高级模式才显示（精简模式隐藏但保留已填值）；留空跟随计划级模板；填模板 id（如 `kylin-v10sp3-minimal`）让该主机单独使用，保存到 `hosts.csv` 的 `template` 列 |

按钮：

| 按钮 | 说明 |
| --- | --- |
| 新增行 / 删除选中 | 编辑当前内存中的清单 |
| 从 CSV 导入… | 导入后会把清单路径切到该文件，`deploy.json` 也会跟着该目录 |
| 导出 CSV… | 导出当前清单 |
| 保存主机 | 全表校验后写入 `hosts.csv` |
| 导出模板… | 生成只含表头的空白模板 |
| 保存安装配置 | 校验并写回 `deploy.json` |
| 编辑凭据… | 维护 `credentials.json` |
| 生成计划 | 精简模式：自动推导共享目录/共享地址/输出目录并合并保存主机、配置与凭据，再调用 `prepare`；高级模式：先保存主机与配置，再调用 `prepare` |

右侧安装配置字段见 0.2 与 2.6 两节；精简模式流程见 2.5。

> 生成计划后，如果你又改了主机或安装配置，执行页会出现黄色横幅“计划可能已过期”。此时按钮仍可用，但**必须先回本页重新生成计划**，否则执行的是旧配置。

### 3.4 执行

| 字段/按钮 | 说明 |
| --- | --- |
| 并发数 | 默认 `4`；机器多可调大，但不要超过 BMC/网络承受能力 |
| 安装超时（秒） | 默认 `3600`；Windows 可改 `5400` |
| 遇错停止 | 勾选后任一主机失败即停止后续主机 |
| 开始安装 | 对计划中**所有** allowed 主机执行安装/重装 |
| 重试失败 | 只跑 `FAILED*` 主机 |
| 刷新状态 | 只读计划和 `journal.jsonl`，不连 BMC |
| 清理收尾 | 卸载介质、恢复引导、删除应答镜像 |
| 停止 | 取消任务并终止 CLI 进程树；**不会**自动 cleanup |

结果表列：`IP`、`主机名`、`状态`、`尝试`、`开始`、`结束`、`证据`、`原因`。

颜色：

- 红色行：`FAILED*`，看“原因”列；
- 橙色行：`DONE_UNVERIFIED`，装完了但需要人工复核。

### 3.5 账号

| 字段 | 说明 |
| --- | --- |
| 动作 | 当前仅 `EnsureOps`：账号存在则更新口令/权限，不存在则创建 |
| 用户名 | 默认取“连接”页的 BMC 用户名，可改 |
| 角色 | 默认 `Administrator`；不确定就保持默认 |
| 新口令 | 只在内存中，执行后立即清除，不写入设置/日志/界面 |
| 执行 EnsureOps | 需要对计划内主机逐个执行；不支持并发 |

前提：计划已生成、计划内主机凭据齐全。账号操作**不会**删除或禁用原有管理员账号。

### 3.6 日志

- 级别筛选、关键字搜索、复制、打开日志目录。
- 应用日志：`%AppData%\AotoDevOpsGui\app.log`（5 MB 滚动，保留 3 份，写入前脱敏）。
- 计划级日志：计划输出目录下的 `journal.jsonl`、`summary.csv`、`summary.md`。

---

## 4. 三个文件长什么样

GUI 会自动读写，通常不需要手工编辑；出问题时可以用来核对。

### 4.1 hosts.csv

默认位置：CLI 根目录 `config/hosts.csv`。

```csv
ip,brand,hostname,diskIndex,allowReinstall,note,template
192.168.1.12,H3C,node-012,0,true,机房A-01,kylin-v10sp3-minimal
192.168.1.13,H3C,node-013,0,true,机房A-02,
```

- `ip` 必填、唯一；
- `hostname` 安装时必填；
- `diskIndex` 留空按 `0`；只映射 `sd*`（`0=sda`、`1=sdb`…，NVMe 等非 `sd*` 盘无法用 `diskIndex` 指定；默认优先 `sda`，仅当 `sda` 不在候选盘时才由回退逻辑选最大候选盘）；Kylin 安装时作为**优先盘**提示：默认/`0` 时 `sda` 不可用（如 OEMDRV 应答盘）自动选最大候选盘，显式指定非 `sda` 盘（`diskIndex>0`）不可用时报错中止、不会改选其他盘（见 5.7）；
- `allowReinstall` 支持 `true/1/yes`；
- `template` 可选：填模板 id（如 `kylin-v10sp3-minimal`）让该主机覆盖计划级模板，留空跟随计划级模板；旧 CSV 没有该列照样读取（视为空）。

### 4.2 deploy.json

默认位置：与 `hosts.csv` 同目录。

```json
{
  "share": {
    "path": "D:\\osdeploy\\share",
    "unc": "\\\\192.168.1.50\\OSDEPLOY",
    "credentialRef": "share"
  },
  "raid": {
    "mode": "auto",
    "level": "RAID1",
    "createIfAbsent": true
  },
  "firmware": {
    "minHdm": "3.31",
    "onUnsupported": "gate"
  },
  "windows": {
    "imageName": "Windows Server 2022 SERVERSTANDARD"
  },
  "templates": {
    "kylin": "kylin-v10sp3-desktop",
    "windows": "windows-server2022"
  }
}
```

- `templates` 可选：保存各 OS 上次选择的模板 id（界面「系统模板」下拉的保存位置），缺失/为空时生成计划使用该 OS 默认模板（kylin=`kylin-v10sp3-desktop`、windows=`windows-server2022`）；`templates` 内其他未知键与根级未知字段原样保留。

### 4.3 credentials.json

默认位置：与 `hosts.csv` 同目录。**建议全部通过“编辑凭据…”维护，不要手工拼 `dpapi:` 字符串。**

```json
{
  "192.168.1.12": { "user": "admin", "pass": "dpapi:……" },
  "share": { "user": "osdeploy", "pass": "dpapi:……" },
  "system": {
    "sysUser": "kylin",
    "sysPassword": "dpapi:……",
    "rootPassword": "dpapi:……",
    "sshPublicKey": ""
  }
}
```

- 主机条目的键必须等于主机 IP（计划里 `bmcCredRef` 默认就是 IP）；
- `share`、`system` 是两个保留键，不要改名；
- `dpapi:` 密文绑定**当前 Windows 用户 + 当前机器**，复制到别的机器/账号会解密失败，表现为 `CREDENTIAL_MISSING`。

---

## 5. 常见场景

### 5.1 只装一台 Kylin

精简模式（推荐，详见 2.5）：

1. 连接页确认 CLI 路径，点“环境检查”通过（输出目录自动新建，不用准备）。
2. 发现页扫描并加入 1 台；或主机页“新增行”手填 IP，补主机名。
3. 操作系统选 `kylin`，选 ISO，填 BMC 账号 / 口令、新系统用户名（默认 `kylin`）/ 系统口令。
4. 点“生成计划” → 执行页“开始安装” → “清理收尾”。

高级模式（需要自己控制共享目录/共享账号时）：展开“高级设置”，按 2.6–2.8 手工填 `share.path`、`share.unc`、空输出目录与凭据（主机条目、`share`、`system` 含 `rootPassword`），再生成计划。

### 5.2 批量装 Windows

1. 主机清单准备多行，每行填主机名。
2. 操作系统选 `windows`，`windows.imageName` 必须与 ISO 里的索引名完全一致。
3. 超时建议改 `5400`，并发按网络和 BMC 能力调整。
4. 生成计划时会在控制机挂载 ISO 校验索引，需要管理员权限和 `dism.exe`。
5. 安装完成后，橙色 `DONE_UNVERIFIED` 需要逐台登录复核。

### 5.3 只批量创建 BMC 运维账号

1. 生成计划（账号操作也需要计划）。
2. 凭据里至少填好每台主机的 BMC 账号/口令。
3. 账号页：动作 `EnsureOps`、用户名、角色 `Administrator`、新口令 → 执行。
4. 仅做账号操作时（高级模式）不需要安装系统，也不需要 `share`/`system` 完整；但凭据对话框保存时仍会校验它们，建议一次性填齐。精简模式下生成计划会要求 BMC 账号/口令与系统口令齐全，并自动准备共享目录与 `share` 账号。

### 5.4 第一次批量有失败

1. 看执行页红色行的“原因”，或打开 `summary.md`。
2. 修正网络/凭据/固件/共享等问题。
3. 点“重试失败”，只跑 `FAILED*` 主机。
4. **不要**点“开始安装”，否则已完成的主机也会重装。

### 5.5 要重装已完成的机器

1. 确认目标盘数据已备份。
2. 执行页点“开始安装”；确认框若列出 `allowReinstall=false` 的主机，说明它们也会被重装。
3. `allowReinstall=false` 的主机在 GUI 里也会被列出提醒，但确认后仍会安装；不想装就先把该行删掉或取消勾选计划。

### 5.6 只想发现，不动主机

- 只点“扫描”，不要点“加入 hosts.csv”，更不要生成计划和安装。
- `discover` 只探测，不修改任何主机。

### 5.7 中科可控（XorcoreBMC）安装

中科可控 BMC 与 H3C 的差异由工具自动适配，界面操作流程不变，注意以下前提与行为：

- **品牌自动识别**：预检按 BMC 品牌自动选择能力；`XorcoreBMC` 自动走 NFS 介质后端、不套用 H3C 固件门槛（仅记录实际固件版本）。
- **虚拟介质动态槽位**：按 `MediaTypes` 匹配，真机命中 `CD1`（CD）与 `HD1`（USBStick），动作路径取槽位资源内的 Insert/Eject 动作，无需手工配置。
- **内置只读 NFSv3 服务端**：复用 `Aoto-DevOps-Gui.exe --nfs-server` 子进程，无需在控制机安装 NFS 服务；控制机防火墙需放行 **TCP/UDP 111、2049、20048**。
- **`share.unc` 与控制机 IP**：`share.unc` 主机段必须是**控制机 IP**（如 `\\10.0.0.110\OSDEPLOY`）；导出名取 `share.unc` 末段（缺省 `OSDEPLOY`）；文件名与导出名仅允许 `[A-Za-z0-9._-]`，空格/中文会返回 `MEDIA_MOUNT_FAILED`。
- **RAID 需先在 BIOS 预配**：工具不远程建 RAID；已有可用卷时 RAID 阶段识别为 `UseExisting`，未预配会以 `RAID_*` 明确失败。
- **Kylin 补丁 ISO（真机必需）**：`XorcoreBMC` 3.30 真机上安装器不会自动加载 `OEMDRV` 上的 `ks.cfg`（停在语言选择页），需在 ISO 路径选择补丁 ISO 副本（`...-ks.iso`，原 ISO 不改）；补丁说明、路径与验证方式见 [operation-manual.md](operation-manual.md) §15.5。
- **Kylin 目标盘动态选择**：应答盘（卷标 `OEMDRV` 的虚拟 USB，真机在安装器中占 `/dev/sda`）不再被 ks 写死为目标盘；ks 的 `%pre`（bash，`--erroronfail`）在解析主 ks 前排除应答盘、可移动盘、光驱、只读设备（`RO=1`）、`iso9660` 设备与小于 1GiB 的设备（`OEMDRV` 卷标匹配大小写不敏感），分区命令写入 `/tmp/bat-disk.ks` 后由 `%include` 引入。`diskIndex` 是**优先盘**提示（`0`→`sda`、`1`→`sdb`…，只映射 `sd*`）：默认/`0` 时若 `sda` 不可用（例如就是 OEMDRV 应答盘）自动选最大候选盘（如真机 `/dev/sdb` 1.1T RAID 逻辑盘）；显式指定非 `sda` 的盘（`diskIndex>0`）不可用时会输出中文错误并中止安装，**不会改选其他盘**；NVMe 等非 `sd*` 盘无法用 `diskIndex` 指定；默认优先 `sda`，仅当 `sda` 不在候选盘时才由回退逻辑选最大候选盘。多盘环境请先核对盘符/容量再执行（安装会清盘，属破坏性操作）；找不到目标盘时安装器中止并输出中文错误（检测日志 `/tmp/bat-disk-detect.log`）。
- **Kylin 图形界面**：应答模板 `%packages` 安装 `@^kylin-desktop-environment`（Server with UKUI GUI）并保留 `openssh-server`，`%post` 执行 `systemctl set-default graphical.target`；安装完成后默认进入 UKUI 图形登录界面（需要文本控制台时按 `Ctrl+Alt+F2` 切换）。
- **挂载成功判据**：`Connected=true`，或 `Inserted=true` 且槽位 `Image` 为空/与请求 URI 匹配（真机 `Connected` 可能持续为 `false`）；命中时日志记 INFO 说明判据。
- **完成判定回退（无 `BootProgress`）**：`XorcoreBMC` 的 `Systems/1` 不返回 `BootProgress`，自动回退到 AuditLog 判据：`XorcoreBMC` 在 `Start-BatInstall` 启动主机**之前**预读最新 20 条建立基线（流水线采集并通过 `-AuditBaseline` 传入等待函数），其它品牌在首次发现 `BootProgress` 缺失时建立基线；之后按 `EventTimestamp` 去重统计新增的 `BIOS POST complete`（`Message` Trim 后精确匹配），新增 >= 2 且 `PowerState=On`、`BootSourceOverrideEnabled=Disabled`（字段缺失/为空视为满足）判完成；只使用稳定的 `EventTimestamp`（`Created` 每次读取都会变，严禁使用），不与本地时间直接比较。证据/日志说明“XorcoreBMC 无 BootProgress，按 AuditLog BIOS POST complete 新增 2 次判定”。已知限制：依赖 AuditLog `Members` 最新在前且只读前 20 条；BMC 时钟回拨导致新事件 `EventTimestamp` 不晚于基线最大值时可能漏计；该判据是 BMC 侧启发式证据，`DONE_UNVERIFIED` 仍需人工核对。H3C 等返回 `BootProgress` 的品牌保持原判据不变。
- **超时语义**：等待超时会保留槽位与引导设置便于排查，但 NFS 宿主进程已停止；重试挂载会无条件先 Eject 复位，清理收尾按槽位状态（Connected 或 Inserted）决定是否 Eject。`XorcoreBMC` 超时证据/日志含 `PowerState`、`BootOverrideEnabled`、`BootProgressLastState`（空）、新增 `BIOS POST complete` 次数、最新 `EventTimestamp`、`BootProgress` 是否返回。
- **多台串行**：NFS 固定端口通过命名互斥串行化，多台 `XorcoreBMC` 并发安装时后一台会等待前一台完成。
- **清理收尾**：支持 `XorcoreBMC` 按实际存在的槽位逐槽 Eject；单槽失败不阻断其他槽位与引导回落。
- **GET 重试**：共享层 `Invoke-Rf` 仅对 GET 且连接失败/超时重试，共 3 次尝试（间隔 500ms）；最坏时延约 3 次请求超时 + 1s 间隔（按 30s 超时约 91s）。

---

## 6. 状态与结果判定

| 状态 | 含义 | 处理 |
| --- | --- | --- |
| `DISCOVERED` | 已进入计划，尚未执行 | 正常 |
| `PRECHECK` / `RAID` / `ANSWER` / `MEDIA` / `START` / `WAIT` | 安装过程中的中间阶段 | 正常推进 |
| `CLEANUP` | 安装完成后的收尾阶段 | 正常 |
| `DONE_UNVERIFIED` | BMC 侧证据显示安装完成，但控制机无法访问业务网 | **必须人工复核** |
| `FAILED(...)` | 失败，括号里是错误码 | 看“原因”列并对照第 7 节 |
| `CLEANED` | cleanup 成功 | 正常 |
| `FAILED(CLEANUP_FAILED)` | 清理失败 | 检查 BMC 连通性和凭据 |

### DONE_UNVERIFIED 复核步骤

1. 到 DHCP 服务器或交换机查新系统的 IP，**不要沿用 BMC 地址**。
2. 登录系统核对：版本、主机名、磁盘布局；Kylin 默认应看到 UKUI 图形登录界面（需要文本控制台时按 `Ctrl+Alt+F2` 切换）。
3. 检查网卡、驱动、RAID/存储、业务配置。
4. 抽查通过后在台账标注；需要重装时再执行安装。

---

## 7. 常见报错对照表

| 界面提示/状态 | 原因 | 处理 |
| --- | --- | --- |
| “请先在连接页配置可用的 CLI 路径” | CLI 路径为空或文件不存在 | 点“自动探测”或手动选择 `Batch-OSDeploy.ps1` |
| “输出目录必须为空或不存在” | 高级模式下复用了上次的计划目录（精简模式会自动新建） | 新建一个空目录再生成计划 |
| “ISO 的父目录必须与 share.path 完全一致” | ISO 放进了子目录，或 `share.path` 写错 | 把 ISO 直接放到 `share.path` 下 |
| “Windows 镜像索引不存在：…；可用索引：…” | `windows.imageName` 与 ISO 不一致 | 从提示的可用索引里复制完全一致的名称 |
| “安装前凭据校验未通过：share 凭据缺少 user 或 pass” | `share` 段没填 | 在“编辑凭据…”里填控制机 SMB 账号 |
| “system.sysUser 不能为空 / sysPassword 不能为空” | `system` 段没填 | 补系统账号与口令 |
| “Kylin 系统要求 system.rootPassword 不能为空” | Kylin 缺少 root 口令 | 补 `rootPassword` |
| “系统用户名 sysUser 不能为 root（root 口令由 rootPassword 设置）…” | Kylin 的 `system.sysUser` 填了 `root`（root 口令只由 `rootPassword` 设置） | 改用普通用户（默认 `kylin`） |
| “以下主机缺少凭据：…” | 主机条目没按 IP 建 | 在“编辑凭据…”里逐台补 |
| “请填写 BMC 账号和口令” | 精简模式下 BMC 账号为空，或新主机既没填口令也没有已存口令 | 填 BMC 账号与口令后重新生成计划 |
| “请填写系统口令” | 精简模式下系统口令为空且凭据文件里没有已存系统口令 | 填系统口令后重新生成计划 |
| “ISO 不存在：…” | ISO 路径为空或文件不存在 | 重新选择存在的 ISO |
| “无法在共享根建立 ISO 链接（通常因 ISO 与共享目录不在同一 NTFS 卷或权限不足）；请改用高级设置手填 share.path 与 share 账号” | ISO 不在 C 盘或非 NTFS，无法建硬链接（不会复制大文件） | 把 ISO 放到 C 盘后重试，或展开“高级设置”手填 `share.path`（= ISO 所在目录）与 share 账号 |
| “检测到本机已存在 osdeploy 账号，但凭据文件没有它的口令；请在高级设置→编辑凭据…里填写 share 段，或改用其他账号” | 本机已有同名账号但 `credentials.json` 无 `share` 凭据（工具不会重置该账号口令） | 展开“高级设置”→“编辑凭据…”填 `share` 段，或改用其他账号 |
| “创建本机共享账号 osdeploy 失败（需要管理员权限或系统策略限制）…” | 非管理员运行或系统策略禁止创建本地账号 | 以管理员身份重新运行，或展开“高级设置”→“编辑凭据…”手填 share 账号 |
| “请先到发现页重新扫描并加入主机，或在高级设置中补品牌：…” | 主机品牌为空或不在 GUI 品牌清单（如旧 `hosts.csv` 里的 `Huawei`） | 删除该行后重新扫描加入，或展开“高级设置”把品牌改为 `XorcoreBMC` |
| `CREDENTIAL_MISSING` | 凭据缺失、条目名不对、`dpapi:` 跨机器/跨账号解密失败 | 核对条目名；换机/换账号后重新录入口令 |
| `NEEDS_CONFIRMATION` | 命令行未带 `-Yes`（GUI 固定带 `-Yes`，一般不会出现） | 确认后重跑；GUI 里直接确认 |
| `FIRMWARE_TOO_OLD` | HDM 固件低于 `minHdm` | 升级固件，或把 `firmware.onUnsupported` 改为 `fallback` |
| `MEDIA_MOUNT_FAILED` | H3C：SMB 共享不可达、445 被拦、共享账号/口令错、UNC 地址错；XorcoreBMC：控制机未放行 TCP/UDP 111/2049/20048、导出名/绑定 IP 不对、`share.unc` 不是控制机 IP、文件名含空格/中文 | H3C 检查 `share.unc`、防火墙 445、`share` 账号权限；XorcoreBMC 检查防火墙 111/2049/20048、`share.unc` 主机段为控制机 IP、导出名取 `share.unc` 末段（缺省 `OSDEPLOY`）、文件名仅用 `[A-Za-z0-9._-]` |
| `NFS_HOST_MISSING` | 未找到 NFS 宿主程序（`Aoto-DevOps-Gui.exe`） | 确认 exe 与 `Batch-OSDeploy.ps1` 同目录，或命令行传 `-NfsHostExe` |
| `NFS_HOST_START_FAILED` | NFS 宿主启动失败：端口 111/2049/20048 被占用或被防火墙拦截、导出根/导出名不合法 | 检查端口占用与防火墙，查看计划目录 `nfs-<ip>.log`、`nfs-ready-<ip>.json`，确认 `share.path` 存在 |
| `SHARE_NOT_CONFIGURED` | `share.path` 为空、目录不存在、无法确定共享主机地址 | 填绝对路径并确保目录存在；多网卡时手填 `share.unc` |
| “缺少主机名” | `hosts.csv` 的 `hostname` 为空 | 补主机名后重新生成计划 |
| `TIMEOUT` | 等待安装完成超时 | 检查电源、引导项、ISO/应答盘；XorcoreBMC 查看日志/证据中的新增 `BIOS POST complete` 次数、最新 `EventTimestamp`、`PowerState` 与 `BootOverrideEnabled`（判定回退见 5.7）；介质默认保留（XorcoreBMC 的 NFS 宿主已停止；重试挂载会无条件先 Eject 复位，cleanup 按槽位状态 Connected 或 Inserted 决定是否 Eject），排查后再 cleanup |
| `RAID_*` | 建卷参数、槽位、RAID 卡异常 | 检查磁盘槽位、RAID 卡和 `raid.*` 配置 |
| “已存在同名共享…路径不一致” | 控制机已有同名 SMB 共享指向别处 | 改 `share.unc` 的共享名，或处理旧共享 |
| “未发现候选 BMC” | 网段/端口/防火墙/凭据问题 | 按 2.3 节排查 |
| 环境检查红色 | CLI/PowerShell/输出目录不可写/非 Windows | 按红色项提示修正 |

---

## 8. 安全与回滚

- `hosts.csv` 是唯一操作白名单，白名单外的主机在任何阶段都不会被触碰。
- 安装会清空目标磁盘；RAID 建卷也可能重建卷。**点“开始安装”前确认数据已备份。**
- GUI 的安装/重试固定带 `-Yes`，所以 `allowReinstall=false` 不会阻止执行，只在确认框里提醒。确认框里的主机列表一定要看。
- 停止任务只会终止进程树，不会自动清理 BMC 上的虚拟介质；之后要点“清理收尾”。
- “清理收尾”只卸载介质、恢复引导、删除应答镜像，**不回滚已安装的系统**。
- `dpapi:` 口令不能跨 Windows 账号、跨机器复制；换人/换机后重新录入。
- 不要复用被污染的计划：改了主机、配置或凭据后，重新生成计划。
- 生产环境不要使用任何 `-Mock` / `-MockRuntime` 测试开关。

### 出问题时的回滚顺序

1. 立即停止后续批次，不要再点“开始安装”或“重试失败”。
2. 需要保留现场时先不要 cleanup；需要恢复环境时再点“清理收尾”。
3. 确认 BMC 引导顺序、电源策略、账号没有被锁。
4. 需要恢复旧系统时，用原有备份/镜像重装；RAID 重建会清空磁盘。
5. 修正 `hosts.csv`、`credentials.json`、`deploy.json`、ISO 后，用新的空输出目录重新生成计划。

---

## 9. 命令行速查（可选）

GUI 的所有动作最终都调用 `Batch-OSDeploy.ps1`。需要写脚本或批处理时可直接用：

```powershell
# 发现
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command discover -User admin -Pass '<BMC口令>' -Subnets '10.20.30.0/24'

# 生成计划
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 `
  -Command prepare -Os kylin -Iso D:\osdeploy\share\Kylin-Server.iso `
  -Hosts .\config\hosts.csv -Profile .\config\deploy.json `
  -CredentialsFile .\config\credentials.json -OutputDir .\outputs\run-001

# 安装 / 只重试失败 / 看状态 / 收尾
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 -Command install -Plan .\outputs\run-001\plan-<planId>.json
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 -Command retry   -Plan .\outputs\run-001\plan-<planId>.json -Yes
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 -Command status  -Plan .\outputs\run-001\plan-<planId>.json
powershell -NoProfile -ExecutionPolicy Bypass -File .\Batch-OSDeploy.ps1 -Command cleanup -Plan .\outputs\run-001\plan-<planId>.json -Yes
```

更完整的 CLI 说明、P0 真机验证清单和回滚细节见 [operation-manual.md](operation-manual.md)。
