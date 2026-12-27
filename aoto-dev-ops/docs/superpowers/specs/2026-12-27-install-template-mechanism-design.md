# 安装模板机制设计文档（Kylin 桌面/无图形 + 全系统模板化选择）

- 日期：2026-12-27
- 状态：待评审
- 范围：`aoto-dev-ops`（`templates/`、`scripts/`、`Batch-OSDeploy.ps1`、`gui/`、`tests/`、打包脚本、样例配置、文档）
- 不涉及：`shared/**`、`vendor/**`、`.worktrees/**`、`aoto-dev-ops` 以外工具

## 1. 背景与现状

- 当前 Kylin 只有一份 `templates/kylin-ks.template`，内容为真机验证通过的 **UKUI 图形版**
  （`%packages`：`@^kylin-desktop-environment` + `openssh-server`；末尾 `%post --log=/root/ks-post.log` 执行 `systemctl set-default graphical.target`；
  `%pre` 动态选盘 + `%include /tmp/bat-disk.ks`、rootpw/user/selinux/firewall/services/reboot）。
- 此前验证过的 **无图形版** 配置（`@^minimal-environment` + `openssh-server`，无 `%post`）已被图形版覆盖，没有单独保存。
- Windows 也只有一份 `templates/windows-autounattend.template`。
- 代码写死模板文件名：
  - `scripts/Bat-AnswerMedia.ps1` 的 `New-BatKylinKs` 读 `templates/kylin-ks.template`，`New-BatWindowsUnattend` 读 `templates/windows-autounattend.template`；
  - `New-BatAnswerImage` 只按 `-Os` 分派，没有模板入参。
- 配置与计划里没有模板字段：`deploy.json` 只有 `share/raid/firmware/windows/callback`；`hosts.csv` 列固定为
  `ip,brand,hostname,diskIndex,allowReinstall,note`（GUI 另有未知列原样保留机制）；`plan-*.json` 不记录模板；
  `prepare` 无 `-Template` 参数；GUI 计划页只有「操作系统」「ISO 路径」。
- 结果：换模板只能改 `templates/kylin-ks.template` 本体；已生成的计划在 `install` 时现读模板文件，prepare 后改模板会让计划结果漂移。

## 2. 用户需求与已确认决策

用户原话诉求：把已验证的图形版做成麒麟专属模板，同时保留无图形版作为可选模板，做成「可以自由选择」的模板机制。

已通过问答确认的决策（实现时不得改动）：

1. **选择粒度**：计划级默认 + 逐台可覆盖。
   - 生成计划时选一个模板作为整批默认；
   - `hosts.csv` 增加可选 `template` 列，只有填了的主机才覆盖（留空跟随计划级）。
2. **选择入口**（四处全部要）：
   - CLI `prepare -Template <模板ID|模板文件路径>`；
   - `deploy.json` 保存各 OS 默认模板（`templates` 对象）；
   - GUI 计划页「系统模板」下拉；
   - `hosts.csv` 每行 `template` 列。
3. **模板范围**：所有系统统一模板化。
   - Kylin 内置两套：`kylin-v10sp3-desktop`（默认，当前已验证图形版）、`kylin-v10sp3-minimal`（无图形版）；
   - Windows 纳入同一机制，内置 `windows-server2022`（默认，原 `windows-autounattend.template` 内容）；
   - 支持自定义模板文件（放进 `templates/` 按命名约定自动发现，或 `-Template` 传外部路径）。
4. **兼容策略**：默认图形版 + 直接改名。
   - 不保留旧文件名 `kylin-ks.template` / `windows-autounattend.template`；引用它们的脚本/测试/打包清单同步改名；
   - 旧计划/旧配置可重新 `prepare`（见 4.6 对缺模板字段计划的兜底）。

## 3. 目标 / 非目标 / 反目标

### 目标
- 两套 Kylin 模板并存且可自由选择，不改脚本/模板本体即可切换。
- 模板机制对所有 OS 统一：`<os>-<name>.template` 命名、目录自动发现、按 OS 过滤。
- 计划自包含：`plan-*.json` 记录生效模板（id + 绝对路径），`install` 严格按计划渲染，不受 prepare 后模板目录变化影响。
- 模板选择优先级清晰、错误可读、prepare 阶段 fail-fast。
- 零新增依赖、离线可运行、PowerShell 5.1 兼容（无 `??`/`?:`/`&&`/`||`）、GUI 与 CLI 行为一致。

### 非目标
- 不做 GUI 模板编辑器 / 在线编辑模板内容。
- 不改变 ks / autounattend 的安装逻辑（除恢复 minimal 版模板文件本身）。
- 不产品化「补丁 ISO 生成脚本」（仍为既有待办，另行处理）。
- 不改变凭据存储格式与 DPAPI 规则；不改 `shared/**`、`vendor/**`；不改安装流水线其他阶段。
- 不引入第三方依赖或新语言运行时。

### 反目标（做了就算失败）
- 模板切换需要手工改 `templates/` 里某个固定文件名。
- prepare 后修改 `deploy.json` 默认模板或增删 `templates/` 其他模板，导致已生成计划的模板选择变化
  （计划按 prepare 时解析结果执行；被选中模板文件本体被替换时，下次渲染使用新内容，语义与 `plan.iso` 路径一致）。
- 任意 `templates/*.template` 都能被误用于错误 OS（如 Windows 模板用于 Kylin）。
- 模板缺占位符时不报错、静默留下 `@@XXX@@` 到 ks/autounattend。

## 4. 设计

### 4.1 模板文件与命名

目录：`<aoto-dev-ops 根>/templates/`（运行时即 `C:\aoto-dev-ops-gui\templates\`；`pack.ps1` / `pack-gui.ps1` 已整目录复制）。

命名约定：`<os>-<name>.template`
- `<os>` 仅允许 `kylin` / `windows`（匹配时忽略大小写，规范 id 使用文件名原样的小写形式）；
- 模板 id = 文件名去掉 `.template` 后缀，例如 `kylin-v10sp3-desktop`；
- 文件名不满足 `^(kylin|windows)-.+\.template$` 的文件在发现时忽略；
- **历史文件名排除**：`kylin-ks.template`、`windows-autounattend.template` 在自动发现（`Get-BatTemplates` / GUI `TemplateCatalog`）时显式忽略，
  避免 robocopy `/E` 升级后运行目录残留的旧文件被当作可选模板（旧文件本身仍可从包外显式路径传入）。

内置模板（改动后 `templates/` 内容）：

| 文件 | id | 内容 | 默认 |
| --- | --- | --- | --- |
| `kylin-v10sp3-desktop.template` | `kylin-v10sp3-desktop` | 现 `kylin-ks.template` 内容原样（UKUI 图形版 + `%post graphical.target`） | Kylin 默认 |
| `kylin-v10sp3-minimal.template` | `kylin-v10sp3-minimal` | 同桌面版，但 `%packages` 为 `@^minimal-environment` + `openssh-server`，**无 `%post` 段**（恢复此前验证过的无图形配置） | 可选 |
| `windows-server2022.template` | `windows-server2022` | 现 `windows-autounattend.template` 内容原样 | Windows 默认 |

- 删除旧文件 `templates/kylin-ks.template`、`templates/windows-autounattend.template`。
- 新模板文件编码与现有模板一致：UTF-8 无 BOM、LF。
- 自定义模板：用户把 `kylin-<自定义名>.template` / `windows-<自定义名>.template` 放进 `templates/` 即被发现；
  部署为 robocopy `/E` 覆盖（不删除多余文件），自定义文件跨升级保留；同名文件会被新包覆盖。

### 4.2 模板发现、解析与校验（`scripts/Bat-AnswerMedia.ps1`）

模板发现/解析函数放在 `Bat-AnswerMedia.ps1`（与 `$script:BatAnswerTemplateDir`、渲染函数同文件，测试可单文件 dot-source）。
新增模块级常量：

- 模板目录：沿用 `$script:BatAnswerTemplateDir`（`Join-Path (Split-Path -Parent $PSScriptRoot) 'templates'`）。
- OS 默认模板：`kylin` → `kylin-v10sp3-desktop`；`windows` → `windows-server2022`。
- 必需占位符（同时也是该 OS 的已知占位符集合）：
  - `kylin`：`@@HOSTNAME@@`、`@@DISK@@`、`@@ROOT_PASSWORD_HASH@@`、`@@SYS_USER@@`、`@@SYS_PASSWORD_HASH@@`、`@@SSHKEY_OPTION@@`
  - `windows`：`@@HOSTNAME@@`、`@@DISK_INDEX@@`、`@@IMAGE_NAME@@`、`@@SYS_USER@@`、`@@SYS_PASSWORD@@`

新增函数：

1. `Get-BatTemplates [-Os <os>] [-TemplateDir <dir>]`
   - 扫描 `<TemplateDir>/*.template`（默认 `$script:BatAnswerTemplateDir`，非递归），按文件名正则 `^(kylin|windows)-(.+)\.template$`（忽略大小写）解析出 `Os` 与 `Id`；
   - 返回 `[pscustomobject]@{ Id; Os; FileName; Path }` 数组，按 `Id` 排序；`-Os` 非空时只返回该 OS；目录不存在返回空数组。
2. `Resolve-BatTemplate -Os <os> -Name <模板ID或路径> [-TemplateDir <dir>]`
   - `-Os` 归一化为小写；不是 `kylin`/`windows` → 抛错「不支持的系统：<Os>（支持 kylin / windows）」。
   - `-Name` 为空 → 取该 OS 默认模板 id。
   - 若 `-Name` 含路径分隔符（`\` 或 `/`）或本身是存在的文件：
     - 按文件路径解析（不存在 → 抛错「模板文件不存在：<Name>」）；
     - 文件名必须匹配 `^(kylin|windows)-(.+)\.template$`，且 OS 前缀必须等于 `-Os`，否则抛错「模板与操作系统不匹配：<文件名> 属于 <实际os>，当前 -Os <os>」；
     - `Id` = 文件名去 `.template`。
   - 否则按 id 在 `Get-BatTemplates -Os <os> -TemplateDir <dir>` 中忽略大小写查找（允许带 `.template` 后缀输入，自动去掉）；找不到 → 抛错「未找到模板：<Name>（操作系统 <os>；可用模板：<可用 id 以 、连接>）」。
   - 读取模板文本（UTF-8）并做占位符校验：
     - 提取所有 `@@[A-Z0-9_]+@@`；
     - 缺少必需占位符 → 抛错「模板 <Id> 缺少必需占位符：<缺失列表>」；
     - 出现不属于该 OS 已知集合的 `@@...@@` → 抛错「模板 <Id> 包含未知占位符：<列表>」。
   - 返回 `[pscustomobject]@{ Id; Os; FileName; Path }`，`Path` 为绝对路径。

说明：
- 显式路径模板同样要求文件名以 `<os>-` 开头，防止跨 OS 误用；文档写明自定义模板命名要求。
- 校验失败统一 `throw`；CLI 入口已有 `try/catch` → 退出码 2，错误信息原样展示。

### 4.3 配置与数据模型

#### 4.3.1 `hosts.csv` 新增可选列 `template`

- 列顺序：`ip,brand,hostname,diskIndex,allowReinstall,note,template`（`template` 在最后；旧 CSV 无此列照常读取，视为空）。
- 值：模板 id（如 `kylin-v10sp3-minimal`）或模板文件路径；留空 = 跟随计划级模板。
- CLI：`Import-BatHostsCsv` 增加读取 `template`（`([string]$row.template).Trim()`）到返回对象 `template` 字段。
- GUI：`HostEntry.Template` 属性；`HostsCsvService.KnownColumns` 末尾加 `"template"`；读写/校验同步（合法性留给 prepare 校验，GUI 不做存在性校验）。

#### 4.3.2 `deploy.json` 新增可选 `templates` 对象

```json
{
  "templates": {
    "kylin": "kylin-v10sp3-desktop",
    "windows": "windows-server2022"
  }
}
```

- 保存各 OS 上一次选择的模板 id；字段缺失/为空 → 使用该 OS 默认模板。
- CLI：`New-BatPlan` 读取 `profile.templates.<os>`（大小写不敏感，缺失为空）。
- GUI：`DeployProfile` 增加 `KylinTemplate`、`WindowsTemplate`（默认值分别为 `kylin-v10sp3-desktop`、`windows-server2022`）；
  `DeployProfileService` 读改写 `templates.kylin` / `templates.windows`，保留 `templates` 内其他未知键与根级未知字段。
- `config/deploy.sample.json` 增加上述 `templates` 示例。

#### 4.3.3 `plan-*.json` 记录生效模板

- 顶层新增：
  - `template`：计划级模板 id；
  - `templateFile`：计划级模板绝对路径（prepare 时解析结果）。
- `hosts[]` 仅当 `hosts.csv` 该行 `template` 非空时新增：
  - `template`：该主机生效模板 id；
  - `templateFile`：该主机生效模板绝对路径。
  - 留空的主机不写这两个字段，跟随计划级。
- 计划仍不写入任何口令；模板路径/id 不含敏感信息。

#### 4.3.4 优先级

- 计划级模板：CLI `-Template` > `deploy.json` 的 `templates.<os>` > OS 默认模板。
- 单台主机生效模板：`hosts.csv` 行 `template`（非空）> 计划级模板。
- `install` 单台渲染：`host.templateFile` > `plan.templateFile` > 按 `plan.os` 解析 OS 默认模板（仅兼容缺字段旧计划）。

### 4.4 CLI（`Batch-OSDeploy.ps1` / `Bat-Common.ps1`）

- `ConvertFrom-BatCliArgs` 的 `stringNames` 增加 `'Template'`（大小写不敏感沿用现有机制）。
- `Invoke-PrepareCommand`：
  - 读取 `-Template`（可选），传给 `New-BatPlan -Template <值>`；
  - `-Template` 指向文件路径时，`-Mock` 模式同样按真实路径校验（与默认模板解析同路径）；失败统一退出码 2。
- `Show-BatHelp` 更新 prepare 行并补充模板说明：
  - `prepare ... [-Template <模板ID|模板文件路径>] ...`
  - 说明默认模板与命名规则：`templates/<os>-<名称>.template`；默认 `kylin=kylin-v10sp3-desktop`、`windows=windows-server2022`。
- `New-BatPlan` 签名末尾增加可选 `[string]$Template = ''`：
  - 解析计划级模板（按 4.3.4 优先级）；
  - 逐台解析 `hosts.csv` 的 `template`（错误信息带行号/IP 上下文，例如「hosts.csv 第 N 行（<ip>）模板无效：<原因>」）；
  - 写入 plan 字段（4.3.3）。
- 依赖：`New-BatPlan` 调用 `Resolve-BatTemplate`（`Bat-AnswerMedia.ps1`）；`test-plan.ps1` 需同时 dot-source `Bat-AnswerMedia.ps1`。

### 4.5 应答渲染（`Bat-AnswerMedia.ps1`）

- `New-BatKylinKs` 增加可选参数 `[string]$TemplatePath = ''`：
  - 用 `Resolve-BatTemplate -Os kylin -Name $TemplatePath` 得到模板（空则默认 `kylin-v10sp3-desktop`），从返回的 `Path` 读取；
  - 其余校验（`sysUser != root`、SSH key 校验、占位符替换）与签名保持兼容。
- `New-BatWindowsUnattend` 增加可选参数 `[string]$TemplatePath = ''`：
  - 用 `Resolve-BatTemplate -Os windows -Name $TemplatePath` 得到模板（空则默认 `windows-server2022`）。
- `New-BatAnswerImage` 增加可选参数 `[string]$TemplatePath = ''`，透传给上述两个渲染函数。
- 旧行为兼容：不传 `-TemplatePath` 时结果与「默认模板」一致（Kylin=桌面版，Windows=server2022）。

### 4.6 install 流程（`Bat-Deploy-Lib.ps1`）

- `Invoke-BatHostPipeline` 第 5 步「应答镜像」：
  - 计算单台生效模板文件：
    1. `$HostEntry.templateFile` 非空 → 用它；
    2. 否则 `$Plan.templateFile` 非空 → 用它；
    3. 否则 `(Resolve-BatTemplate -Os ([string]$Plan.os) -Name '').Path`（兼容缺模板字段的旧计划）。
  - 调 `New-BatAnswerImage -Os ... -Path ... -HostConfig $HostEntry -Secrets $secrets -TemplatePath $hostTemplateFile`。
  - 模板文件缺失/校验失败抛出的异常由现有流水线外层 `try/catch` 转为该主机 FAILED（Reason 脱敏后保留错误信息），不影响其他主机。
- 不再在 install 阶段读取 `$Plan.template` id 去重新解析目录（`templateFile` 已自包含）；仅旧计划无 `templateFile` 时走默认解析。

### 4.7 GUI（`aoto-dev-ops/gui`）

#### Core
- `Models/DeployProfile.cs`：新增 `KylinTemplate`（默认 `kylin-v10sp3-desktop`）、`WindowsTemplate`（默认 `windows-server2022`）。
- `Config/DeployProfileService.cs`：
  - `Parse` 读取 `templates.kylin` / `templates.windows`（缺失/空白回退默认值）；
  - `Save` 在克隆的 `Raw` 上 `EnsureObject(root, "templates")` 写入 `kylin` / `windows`，保留其他未知键；
  - `Validate` 不新增阻断（模板存在性由 CLI prepare 校验）。
- `Models/HostEntry.cs`：新增 `Template` 属性（默认空串）。
- `Config/HostsCsvService.cs`：`KnownColumns` 末尾加 `"template"`；`Parse` / `BuildRowValues` 读写该列（列数、顺序同步调整）。
- 新增 `Config/TemplateCatalog.cs`（或 `Templates/TemplateCatalog.cs`）：
  - `DefaultFor(string os)`：`kylin` → `kylin-v10sp3-desktop`，`windows` → `windows-server2022`；
  - `List(string templatesDir, string os)`：扫描 `*.template`，规则同 4.2（`^(kylin|windows)-.+\.template$`、按 os 过滤），返回排序后的 id 列表；目录不存在/为空返回空集合。
- `Cli/CliArgBuilder.cs`：`BuildPrepare(..., string? template = null)` 末尾可选参数；`template` 非空时追加 `-Template <trim 后的值>`（不强制 `GetFullPath`，支持 id 或路径）。
- `Cli/BatchCliClient.cs`：`PrepareAsync` 增加可选 `string? template = null` 并透传（保持现有调用兼容）。

#### WPF（`Views/PlanView.xaml(.cs)`）
- 「操作系统」下方新增「系统模板」：
  - `ComboBox x:Name="TemplateCombo"`（`IsEditable=True`），位于 `ConfigFields` 内，精简/高级模式都可见；
  - 选项来源：`TemplateCatalog.List(<CLI 根>/templates, 当前 OS)`；目录不可用/为空时回退该 OS 默认值作为选项；可手输 id；
  - 回显：`deploy.json` 中该 OS 的 `templates.<os>`，缺失/为空用 OS 默认；
  - 切换 OS（`OnOsSelectionChanged`）时刷新选项并回显该 OS 记住的模板：页面维护内存字典 `_templateByOs`（初始化自 `deploy.json`），
    模板下拉编辑时写入当前 OS 条目，切 OS 时按目标 OS 回填（本次会话内未保存的选择在切回后保留，不覆盖另一 OS 的记忆值）；
  - 选择/编辑触发 `MarkEdited()`（现有计划过期提示逻辑）。
- `CollectProfile()`：读取 `TemplateCombo.Text` 写入当前 OS 对应的 `KylinTemplate` / `WindowsTemplate`。
- `ApplyProfileToForm()`：回填模板下拉（按当前 OS）。
- `RunPrepareAsync(...)`：增加 `template` 参数并传给 `client.PrepareAsync(..., template: template)`；高级/精简两条生成计划路径都传当前 `TemplateCombo.Text.Trim()`。
- 主机表：新增 `TemplateColumn`（`DataGridTextColumn`，Header「模板」，Binding `Template`），仅在高级设置展开时显示（与品牌/磁盘序号/允许重装/备注列一起由 `ApplyModeLayout()` 控制；精简模式隐藏但保留已加载值）。
- `RefreshDerivedSummary()` 可保持现状（不改摘要文案）。

### 4.8 打包、样例与文档

- `gui/pack-gui.ps1` 必需条目：删除旧两个模板路径，改为
  `templates/kylin-v10sp3-desktop.template`、`templates/kylin-v10sp3-minimal.template`、`templates/windows-server2022.template`。
- `pack.ps1`：必需条目校验增加上述 3 个模板文件（整目录复制逻辑不变）。
- `config/deploy.sample.json`：增加 `templates` 示例（4.3.2）。
- 文档：
  - `docs/operation-manual.md`：新增/更新模板章节（内置模板列表、默认值、`prepare -Template`、`deploy.json templates`、`hosts.csv template` 列、自定义模板命名与放置位置、错误提示含义、优先级）。
  - `docs/gui-manual.md`：计划页「系统模板」下拉说明、`deploy.json templates`、高级模式 `hosts.csv` 的「模板」列。
  - `README.md`：`templates/` 说明更新为新模板命名。
- `VERSION`：开发期不动；如需发布打包再按发布流程处理。

### 4.9 测试计划

脚本测试（`aoto-dev-ops/tests`，`run-tests.ps1` 自动发现）：
- `test-answer.ps1`：
  - 模板路径改为新文件名；桌面模板断言保留（含 `@^kylin-desktop-environment`、`%post graphical.target`、动态选盘契约）；
  - 新增 minimal 模板断言：`@^minimal-environment`、`openssh-server`、无 `%post`、无 `@^kylin-desktop-environment`，其余 `%pre`/`%include`/分区/`/boot/efi`/OEMDRV 契约一致；
  - `New-BatKylinKs` 不传 `-TemplatePath` → 渲染桌面版；传 minimal 路径 → 渲染 minimal；
  - `New-BatWindowsUnattend` 默认与显式 `-TemplatePath`；
  - `Get-BatTemplates`（3 个内置、按 OS 过滤、忽略不合规文件名、忽略历史文件名 `kylin-ks.template` / `windows-autounattend.template`）；
    `Resolve-BatTemplate`（空名默认、id 大小写不敏感、带 `.template` 后缀、未知 id 报错列出可用、OS 不匹配报错、显式路径（临时目录复制 `kylin-custom.template`）、缺占位符报错、未知占位符报错）。
- `test-plan.ps1`（dot-source `Bat-AnswerMedia.ps1`）：
  - 默认计划 `template=kylin-v10sp3-desktop`、`templateFile` 指向对应文件；
  - `-Template kylin-v10sp3-minimal` 生效；`-Template` 优先于 profile `templates.kylin`；仅 profile 时生效；
  - `hosts.csv` 某行 `template=kylin-v10sp3-minimal` → 该 host 带 `template/templateFile`，未填行不带；
  - 非法模板 id / OS 不匹配 → 抛错且信息可读；
  - Windows 计划默认 `windows-server2022`。
- `test-e2e-mock.ps1`：zip 条目断言改为新模板文件名；可补充 `prepare -Template kylin-v10sp3-minimal` 的 CLI 用例。
- `test-pack.ps1`：模板条目断言更新/补充。

GUI 测试（`aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests`）：
- `CliArgBuilderTests`：`BuildPrepare` 带/不带 `template`。
- `HostsCsvServiceTests`：`template` 列读写、旧 CSV 无该列兼容（如涉及既有表头断言同步更新）。
- `DeployProfileServiceTests`：`templates` 读写、默认值、未知字段保留。
- 新增 `TemplateCatalogTests`：按 OS 过滤、忽略非法文件名、目录缺失返回空。

验证命令：
- `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test`
- `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\run-tests.ps1`（或由 build.ps1 覆盖，按实际 build 脚本行为）

## 5. 验收标准

1. 脚本测试与 GUI 测试全过（`build.ps1 -Target aoto -Test`）。
2. `Batch-OSDeploy.ps1 prepare` 不传 `-Template` → `plan.template=kylin-v10sp3-desktop`；传 `-Template kylin-v10sp3-minimal` → minimal；
   `hosts.csv` 行 `template` 覆盖生效；`deploy.json templates` 生效；非法/跨 OS 模板报错退出码 2 并列出可用模板。
3. `New-BatKylinKs` 默认渲染桌面版；minimal 模板渲染无图形版（`@^minimal-environment`、无 `%post`）；`New-BatAnswerImage` 按 `-TemplatePath` 渲染。
4. `install` 按 `host.templateFile` > `plan.templateFile` > 默认模板 渲染；旧计划（无模板字段）仍可 install。
5. GUI：计划页出现「系统模板」下拉（按 OS 过滤、回显 `deploy.json` 记忆值、可手输），生成计划传 `-Template` 并写回 `deploy.json.templates`；
   高级模式主机表出现「模板」列并可保存/回读，精简模式隐藏。
6. 打包：`pack-gui.ps1` 与 `pack.ps1` 产物包含 3 个新模板、不含旧文件名，必需条目校验通过。
7. 文档（operation-manual / gui-manual / README）与样例配置更新。
8. 不提交 git；开发期不递增 `VERSION`。

## 6. 风险与设计决策（实现方需遵守）

- **旧计划兜底**：用户接受旧计划重新 prepare，但 install 对缺 `templateFile` 的计划回退 OS 默认模板，成本低且避免误伤（决策：实现兜底）。
- **占位符严格校验**：自定义模板必须包含该 OS 的全部必需占位符（Kylin 含 `@@SSHKEY_OPTION@@`），且不得含未知 `@@...@@`；在 `Resolve-BatTemplate` 统一校验，prepare 阶段即报错。
- **OS 由模板文件名前缀决定**：显式路径模板同样要求 `<os>-` 前缀并与 `-Os` 一致，避免跨系统误用。
- **计划记录解析结果（不内嵌模板内容）**：计划存模板 id + 绝对路径 `templateFile`，prepare 时完成解析/校验；
  prepare 后修改 `deploy.json` 默认值或增删其他模板不影响计划；被选中模板文件本体被替换时下次渲染生效（与 ISO 路径语义一致）。
- **历史文件名排除**：`kylin-ks.template` / `windows-autounattend.template` 不参与自动发现（防运行目录残留），
  打包产物本就不含它们；`deploy.ps1` 不在本次改动范围。
- **GUI 未保存模板记忆**：按 OS 在页面内存中暂存（`_templateByOs`），保存/生成计划时写入 `deploy.json.templates`。
- **GUI 与 CLI 模板发现规则重复实现**（C# `TemplateCatalog` 与 PowerShell `Get-BatTemplates`）：规则简单、测试各自覆盖；不做跨语言共享。
- **编码与兼容**：PowerShell 5.1 语法；`.ps1` 保持 UTF-8 BOM + LF；模板保持 UTF-8 无 BOM + LF；不改 `shared/**`、`vendor/**`、`.worktrees/**`。

## 7. 任务拆分（供后续计划）

1. 模板文件拆分/改名：新增 `kylin-v10sp3-desktop.template`、`kylin-v10sp3-minimal.template`、`windows-server2022.template`，删除旧两个模板文件。
2. `Bat-AnswerMedia.ps1`：模板发现/解析/校验函数；`New-BatKylinKs` / `New-BatWindowsUnattend` / `New-BatAnswerImage` 支持 `-TemplatePath`。
3. `Bat-Plan.ps1` + `Bat-Common.ps1` + `Batch-OSDeploy.ps1`：`hosts.csv template` 列、`profile.templates`、`prepare -Template`、帮助文本、plan 模板字段与逐台覆盖。
4. `Bat-Deploy-Lib.ps1`：install 阶段按 host/plan 模板文件渲染（旧计划兜底）。
5. GUI Core：`DeployProfile`/`DeployProfileService`、`HostEntry`/`HostsCsvService`、`TemplateCatalog`、`CliArgBuilder`/`BatchCliClient`。
6. GUI WPF：`PlanView` 模板下拉、高级模式模板列、生成计划传 `-Template`、deploy.json 写回。
7. 打包与样例：`gui/pack-gui.ps1`、`pack.ps1`、`config/deploy.sample.json`。
8. 测试：`test-answer.ps1`、`test-plan.ps1`、`test-e2e-mock.ps1`、`test-pack.ps1`、GUI 单测。
9. 文档：`docs/operation-manual.md`、`docs/gui-manual.md`、`README.md`。
10. 独立复查（跨层接口 + 脚本底层改动，按项目规则单独独立复审）。
