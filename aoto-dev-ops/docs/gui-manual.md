# Aoto DevOps GUI 使用手册（批量装系统）

适用版本：`v1.2.8`（窗口标题会显示 `v<版本号>`）
适用对象：第一次打开界面、被一堆配置项劝退的现场实施人员。

先记住一句话：**界面只是 `Batch-OSDeploy.ps1` 的图形外壳，大部分配置项都有默认值，真正每次都要你确认的只有 8 类信息。** 其余保持默认即可。

---

## 0. 先看这张表：哪些必须填，哪些不用管

### 0.1 真正需要你准备的（8 类）

| # | 页面 | 项目 | 填什么 | 不填的后果 |
| --- | --- | --- | --- | --- |
| 1 | 连接 | CLI 路径 | `Batch-OSDeploy.ps1` 的完整路径；同目录启动时会自动探测 | 所有按钮都会提示“请先配置 CLI 路径” |
| 2 | 连接 | 输出目录 | 一个**空目录**，用来放 `plan-*.json`、`journal.jsonl`、`summary.*` | 无法生成计划 |
| 3 | 连接 | BMC 用户名 / 口令 | 只用于“发现”页扫描 BMC，不参与安装 | 发现只能探测端口，扫不出可登录的候选 |
| 4 | 主机与计划 | 主机清单 | 每台 BMC 的 `IP` + `主机名` | 安装到应答盘阶段会报“缺少主机名” |
| 5 | 主机与计划 | 操作系统 | `kylin` 或 `windows` | 无法生成计划 |
| 6 | 主机与计划 | ISO 路径 | 放在共享目录里的 ISO 文件 | 无法生成计划 |
| 7 | 主机与计划 | `share.path` | 控制机上准备共享给 BMC 的目录（绝对路径，必须已存在） | 安装时报 `SHARE_NOT_CONFIGURED` |
| 8 | 主机与计划 | `share.unc` | BMC 能访问到的控制机地址，如 `\\192.168.1.50\OSDEPLOY` | 多网卡时可能自动选错网卡，导致挂载失败 |

另外还有一类“凭据”，必须在**生成计划之前**准备好：

| 凭据段 | 必填内容 | 用途 |
| --- | --- | --- |
| 每台主机条目（键 = 主机 IP） | `user`、`pass` | 登录该主机 BMC/HDM |
| `share` | `user`、`pass` | 控制机 SMB 共享的 Windows 账号 |
| `system` | `sysUser`、`sysPassword`；Kylin 还要 `rootPassword` | 安装后系统的账号与口令；`sshPublicKey` 可选 |

> 顺序很重要：**主机清单 → 凭据 → 安装配置 → 生成计划 → 安装**。
> 如果生成计划时凭据文件还不存在，计划里就没有凭据文件路径，安装会直接失败；这种情况下补完凭据后必须重新生成计划。

### 0.2 这些保持默认，不要动

| 字段 | 默认值 | 什么时候才需要改 |
| --- | --- | --- |
| PowerShell 路径 | `powershell.exe` | 只有你明确知道要用另一个 PowerShell 时才改 |
| 品牌 | H3C | 当前安装链路仅支持 H3C；其他品牌只能发现，不能安装 |
| `share.credentialRef` | `share` | **不要改**。安装时按 `share` 这个条目取共享账号，改成别的名字不会被使用 |
| `raid.mode` | `auto` | 需要手工指定建卷时才改 `manual` |
| `raid.level` | `RAID1` | 按服务器实际盘数、RAID 卡能力调整 |
| `raid.createIfAbsent` | 勾选 | 不希望自动建卷时取消 |
| `firmware.minHdm` | `3.31` | 现场 HDM 固件门槛不同才改 |
| `firmware.onUnsupported` | `gate` | 低固件希望“告警但继续”才改 `fallback` |
| `windows.imageName` | `Windows Server 2022 SERVERSTANDARD` | 换 Windows 版本/版本名时才改 |
| `callback` | 空 | 只有对接外部回调时才填，日常留空 |
| 并发数 / 安装超时 | `4` / `3600` 秒 | 机器多可适当加并发；Windows 安装慢可改 `5400` |

---

## 1. 工具在做什么

```
连接 → 发现 BMC → 加入 hosts.csv → 补主机名/磁盘 → 填安装配置 → 编辑凭据
     → 生成计划 → 开始安装 → 看状态/重试失败 → 清理收尾
```

`install` 实际做的事（按台）：

1. 用凭据文件登录该主机 BMC。
2. 预检：固件版本、虚拟介质槽位、存储、电源状态。
3. RAID：已有可用卷则直接用，否则按 `raid.*` 建卷。
4. 在 `share.path` 下生成该主机的应答镜像 `answer-<planId>-<ip>.img`。
5. 在控制机建/复用只读 SMB 共享，把 ISO（CD）和应答盘（HD）挂到 BMC。
6. 设置 UEFI 引导并等待安装完成。
7. 卸载介质、恢复引导项。
8. 成功结果为 `DONE_UNVERIFIED`：BMC 侧证据显示装完了，但控制机访问不到业务网，需要人工登录新系统复核。

---

## 2. 第一次使用：照着点一遍（单台）

### 2.1 解压与启动

1. 解压 `dist/aoto-dev-ops-gui-v1.2.8.zip` 到本地目录，**不要只拷贝 exe**，exe 需要和 `Batch-OSDeploy.ps1`、`scripts/`、`vendor/` 在同一套目录里。
2. 双击 `Aoto-DevOps-Gui.exe`，系统会弹 UAC，选择“是”（必须以管理员身份运行）。
3. 窗口标题显示版本号，说明程序正常。

### 2.2 “连接”页：只做 4 件事

| 操作 | 说明 |
| --- | --- |
| 确认“CLI 路径” | 正常情况下已自动填好；为空就点“自动探测”，仍失败再点“浏览…”选 `Batch-OSDeploy.ps1` |
| 确认“输出目录” | 默认是 `%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-<时间戳>`；**每次生成计划都要用新的空目录** |
| 填“BMC 用户名”和“BMC 口令” | 只用于“发现”页扫描；口令只在内存中，不落盘 |
| 选“品牌” | 保持 `H3C` |

然后点“环境检查”。四项都变绿（CLI 脚本、PowerShell、输出目录、运行环境）再往下走；有红色项按提示修正。最后点“保存设置”。

> 注意：这里填的 BMC 口令**不会**用于安装。安装每台机器时用的是“编辑凭据…”里按 IP 保存的账号口令。

### 2.3 “发现”页：扫出 BMC

1. “范围”默认已填本机物理网段；也可以填 `10.20.30.0/24,192.168.1.12` 这种 CIDR/IP，逗号分隔。
2. “端口”保持 `443,80`，“超时”留空或填 `90`。
3. 点“扫描”。结果表会显示 `IP:端口`、品牌、状态、说明。
4. 只有识别为 H3C 的候选默认勾选；其他品牌即使勾选，当前安装链路也不支持。
5. 勾选后点“加入 hosts.csv”。这一步会自动创建/更新 CLI 根目录下的 `config/hosts.csv`。

如果扫不到：

- 确认控制机能访问 BMC 管理网；
- 确认“连接”页的 BMC 用户名/口令正确；
- 确认 BMC 管理口已启用、443/80 没被防火墙拦截；
- 跨网段时在“范围”里直接写目标 CIDR，不要依赖本机网段。

### 2.4 “主机与计划”页：补主机信息

“加入 hosts.csv”会带出 IP、品牌和备注，同时把磁盘序号设为 `0`、允许重装设为否；主机名还需要你补：

| 列 | 怎么填 |
| --- | --- |
| IP | 已自动带出 |
| 品牌 | `H3C` |
| 主机名 | **必填**，例如 `node-012`；会成为新系统的主机名 |
| 磁盘序号 | 默认 `0`，表示装到第 1 块盘（`sda`）；`1` 表示第 2 块，以此类推 |
| 允许重装 | 建议先不勾；在 GUI 里它主要是提醒标记，真正点“开始安装”时仍会再确认 |
| 备注 | 随意，例如机房位置 |

手工添加也可以：点“新增行”，填好后点“保存主机”。保存时会校验 IP 格式、重复 IP、磁盘序号。

> 注意：用“从 CSV 导入…”导入其他目录的 `hosts.csv` 后，`deploy.json` 会跟着改到该目录下。建议始终使用默认的 `config/` 目录，避免配置文件到处跑。

### 2.5 还是“主机与计划”页：填安装配置

右侧“安装配置（deploy.json）”只需要关注这些：

| 字段 | 示例 | 说明 |
| --- | --- | --- |
| 操作系统 | `kylin` 或 `windows` | 决定用哪套应答文件 |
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

### 2.6 “编辑凭据…”：三段都要填

点“编辑凭据…”，会打开凭据对话框：

1. **主机凭据**：每台主机一行，键是 IP。填 BMC 登录用户和口令。
   - 如果列表为空，说明 `hosts.csv` 还没保存；先回上一页“保存主机”，再重新打开本对话框。
2. **share**：控制机上用于 SMB 共享的 **Windows 账号**和口令，不是 BMC 账号。
   - 建议在控制机建一个专用本地账号（如 `osdeploy`），给它共享目录的读取权限。
3. **system**：安装后系统的账号。
   - `sysUser`、`sysPassword` 必填；
   - Kylin 还要求 `rootPassword`；
   - `sshPublicKey` 可选。

新输入的口令保存时会自动加密成 `dpapi:`。已有的明文口令可以点“加密明文口令”。口令框留空表示“不修改已存口令”。最后点“保存（加密）”。

> 凭据对话框保存时会同时校验 `share` 和 `system`，所以如果共享账号还没准备好，先别保存，等三段都齐了再一起保存。

### 2.7 生成计划

1. 确认“输出目录”是**空目录**。如果不是，点“浏览…”新建一个，例如 `...\outputs\run-20261212-01`。
2. 点“生成计划”。
3. 成功后会提示计划路径，并自动切到“执行”页：
   ```
   计划已生成：...\plan-20261212-101500.json（主机 1，允许 1）
   ```
4. Windows 镜像会额外挂载 ISO 读取 `install.wim` 索引，耗时可能几分钟，属正常现象。

如果提示“输出目录必须为空或不存在”，换一个新目录即可。**每次重新生成计划都要用新目录**，不要复用上一次的计划目录。

### 2.8 执行安装

1. 并发数保持 `4`，安装超时保持 `3600`（Windows 可改 `5400`）。
2. 点“开始安装”，在确认框里确认；如果确认框列出了 `allowReinstall=false` 的主机，说明这些机器也在本次安装范围内。
3. 页面每 0.5 秒读取一次 `journal.jsonl`：
   - 失败行标红；
   - `DONE_UNVERIFIED` 标橙，表示“BMC 侧显示装完，但需要人工复核”。
4. 安装过程中可点“停止”，但停止**不会**自动清理介质，之后要点“清理收尾”。

> 重要：**“开始安装”会对计划里所有主机执行安装/重装，不只是失败的主机。**
> 如果第一批有失败，后续请点“重试失败”，不要重复点“开始安装”，否则已经装好的机器会被再次重装。

### 2.9 收尾

安装结束后点“清理收尾”：

- 卸载 BMC 上的 CD/HD 虚拟介质；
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
| 输出目录 | 是 | 计划与日志输出位置；生成计划时要求为空或不存在 |
| BMC 用户名 | 发现时需要 | 会被记住，方便下次扫描 |
| BMC 口令 | 发现时需要 | 只在内存中，关闭程序即失效，不写入设置/日志/计划 |
| 凭据文件 | 是 | 默认 `config/credentials.json`；也可显式指定其他路径 |
| 品牌 | 默认 | 发布包默认只有 H3C |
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

结果列：`IP`、`端口`、`品牌`、`状态`、`说明`、`来源`。

### 3.3 主机与计划

主机表列：

| 列 | 说明 |
| --- | --- |
| IP | 唯一操作白名单；不能为空、不能重复 |
| 品牌 | 当前安装链路仅 H3C |
| 主机名 | 安装应答文件必需 |
| 磁盘序号 | 0 基序号，`0=sda`、`1=sdb`…；RAID 选盘和应答盘都按它 |
| 允许重装 | 命令行里不带 `-Yes` 时会阻止重装；GUI 安装固定带 `-Yes`，只在确认框里提示 |
| 备注 | 自由文本 |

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
| 生成计划 | 先保存主机与配置，再调用 `prepare` |

右侧安装配置字段见 0.2 与 2.5 两节。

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
ip,brand,hostname,diskIndex,allowReinstall,note
192.168.1.12,H3C,node-012,0,true,机房A-01
192.168.1.13,H3C,node-013,0,true,机房A-02
```

- `ip` 必填、唯一；
- `hostname` 安装时必填；
- `diskIndex` 留空按 `0`；
- `allowReinstall` 支持 `true/1/yes`。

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
  }
}
```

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

1. 连接页填输出目录、BMC 用户名/口令，环境检查通过。
2. 发现页扫描并加入 1 台；或主机页“新增行”手填 IP。
3. 补主机名，`diskIndex=0`。
4. 操作系统选 `kylin`，填 ISO、`share.path`、`share.unc`。
5. 凭据：主机条目、`share`、`system`（含 `rootPassword`）。
6. 新建空输出目录 → 生成计划 → 开始安装 → 清理收尾。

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
4. 不需要安装系统，也不需要 `share`/`system` 完整；但凭据对话框保存时仍会校验它们，建议一次性填齐。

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
2. 登录系统核对：版本、主机名、磁盘布局。
3. 检查网卡、驱动、RAID/存储、业务配置。
4. 抽查通过后在台账标注；需要重装时再执行安装。

---

## 7. 常见报错对照表

| 界面提示/状态 | 原因 | 处理 |
| --- | --- | --- |
| “请先在连接页配置可用的 CLI 路径” | CLI 路径为空或文件不存在 | 点“自动探测”或手动选择 `Batch-OSDeploy.ps1` |
| “输出目录必须为空或不存在” | 复用了上次的计划目录 | 新建一个空目录再生成计划 |
| “ISO 的父目录必须与 share.path 完全一致” | ISO 放进了子目录，或 `share.path` 写错 | 把 ISO 直接放到 `share.path` 下 |
| “Windows 镜像索引不存在：…；可用索引：…” | `windows.imageName` 与 ISO 不一致 | 从提示的可用索引里复制完全一致的名称 |
| “安装前凭据校验未通过：share 凭据缺少 user 或 pass” | `share` 段没填 | 在“编辑凭据…”里填控制机 SMB 账号 |
| “system.sysUser 不能为空 / sysPassword 不能为空” | `system` 段没填 | 补系统账号与口令 |
| “Kylin 系统要求 system.rootPassword 不能为空” | Kylin 缺少 root 口令 | 补 `rootPassword` |
| “以下主机缺少凭据：…” | 主机条目没按 IP 建 | 在“编辑凭据…”里逐台补 |
| `CREDENTIAL_MISSING` | 凭据缺失、条目名不对、`dpapi:` 跨机器/跨账号解密失败 | 核对条目名；换机/换账号后重新录入口令 |
| `NEEDS_CONFIRMATION` | 命令行未带 `-Yes`（GUI 固定带 `-Yes`，一般不会出现） | 确认后重跑；GUI 里直接确认 |
| `FIRMWARE_TOO_OLD` | HDM 固件低于 `minHdm` | 升级固件，或把 `firmware.onUnsupported` 改为 `fallback` |
| `MEDIA_MOUNT_FAILED` | SMB 共享不可达、445 被拦、共享账号/口令错、UNC 地址错 | 检查 `share.unc`、防火墙 445、`share` 账号权限 |
| `SHARE_NOT_CONFIGURED` | `share.path` 为空、目录不存在、无法确定共享主机地址 | 填绝对路径并确保目录存在；多网卡时手填 `share.unc` |
| “缺少主机名” | `hosts.csv` 的 `hostname` 为空 | 补主机名后重新生成计划 |
| `TIMEOUT` | 等待安装完成超时 | 检查电源、引导项、ISO/应答盘；介质默认保留，排查后再 cleanup |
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
