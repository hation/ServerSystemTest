# 安装模板机制 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 `aoto-dev-ops` 的 Kylin/Windows 应答模板从写死单文件改为可自由选择的模板机制：内置 Kylin 桌面版（默认）/无图形 minimal 版与 Windows server2022，支持计划级与逐台覆盖，CLI/GUI/deploy.json/hosts.csv 四处可选。

**Architecture:** `templates/` 按 `<os>-<name>.template` 自动发现（排除历史文件名）；`Bat-AnswerMedia.ps1` 提供发现/解析/占位符校验与带 `-TemplatePath` 的渲染；`prepare` 解析计划级（`-Template` > `deploy.json templates.<os>` > OS 默认）与 `hosts.csv template` 列覆盖并写入 `plan-*.json`（`template` + `templateFile`）；`install` 按 `host.templateFile > plan.templateFile > OS 默认` 渲染；GUI 计划页新增「系统模板」下拉并在高级模式主机表显示「模板」列。

**Tech Stack:** PowerShell 5.1、.NET 8（`net8.0` Core / `net8.0-windows` WPF，xUnit）。

**Spec:** `aoto-dev-ops/docs/superpowers/specs/2026-12-27-install-template-mechanism-design.md`（实现前先读 Spec 全文，本计划与 Spec 冲突时以 Spec 为准并在任务报告中指出）

## 交接状态（2026-12-27，模型切换用）

- **已完成**：需求澄清（Spec §2 的 4 条用户确认决策）、设计文档定稿、本实施计划。
- **尚未开始**：任何代码/模板/测试/文档改动（本计划 0 个任务完成）。
- **下一步**：按「并行执行方案」分波次执行：Wave 1（Task 1 / Task 4 / Task 6 并行）→ Wave 2（Task 2 / Task 3 / Task 5 并行）→ Wave 3（Task 7 整体验证与复查）。每个 Task 由独立 subagent 实现，完成后由新 reviewer 独立复查；波次门禁见下文。
- **执行方式（用户已固定，不要再询问）**：Subagent-driven development。
- **禁止**：`git commit` / `git push`；修改 `shared/**`、`vendor/**`、`.worktrees/**`；递增 `VERSION`（开发期不动）；新增任何依赖；打印/落盘口令凭据。
- **完成判据**：Spec §5 验收标准 + Task 7 全部测试通过。

## Global Constraints

- Windows + PowerShell 5.1：脚本禁止 `??`、`?:`、`&&`、`||`；`.ps1` 保持 UTF-8 BOM + LF；模板保持 UTF-8 无 BOM + LF；文档保持现有编码。
- 零新增依赖；离线可运行；不引入新语言运行时。
- 不改 `shared/**`、`vendor/**`、`.worktrees/**`；不改 `tools\dev\deploy.ps1`。
- 不提交 git；开发期不递增 `aoto-dev-ops\VERSION`。
- 口令/凭据只经现有 DPAPI `credentials.json`；模板与计划只含占位符/路径/id，不含明文口令。
- 脚本测试逐个跑：`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\<test>.ps1`；全量 `aoto-dev-ops\tests\run-tests.ps1`。
- C# 构建/测试：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test [-Filter "FullyQualifiedName~<关键字>"]`。
- 每个 Task 结束报告：改动文件、测试命令与输出；不提交。

## Review Focus

1. 运行目录残留历史模板（升级后 `C:\aoto-dev-ops-gui\templates\` 仍有 `kylin-ks.template` / `windows-autounattend.template`）不得出现在模板列表/下拉/「可用模板」提示里；`Get-BatTemplates` 与 `TemplateCatalog.List` 都要排除。
2. `hosts.csv` 某行 `template` 指向不存在 id、跨 OS id、缺占位符或未知占位符模板时：`prepare` 退出码 2，错误信息带行号与 IP，不生成计划文件。
3. 旧计划（无 `template`/`templateFile` 字段）`install` 仍按 `plan.os` 默认模板渲染成功，不报错。
4. `-Os kylin -Template windows-server2022` 被拒；显式模板路径文件名不以 `<os>-` 开头或前缀 OS 不匹配被拒。
5. GUI 切换操作系统后模板下拉按新 OS 刷新并回显该 OS 记忆值（含本次会话未保存的选择）；精简模式隐藏「模板」列但保存不丢已填值。
6. 模板缺少必需占位符或含未知 `@@...@@` 时 `Resolve-BatTemplate` 抛错，渲染不会静默留下未替换占位符。

---

## 并行执行方案

本方案支持并行，但受依赖与共享文件约束，按 3 个波次推进（同一波次内的任务文件互不重叠，可同时派 subagent 实现；每个任务完成后立即派独立 reviewer，review 可并行）。

| 波次 | 并行任务 | 依赖（进入本波次前必须已完成并复查通过） |
| --- | --- | --- |
| Wave 1 | Task 1（脚本模板层）、Task 4（GUI Core）、Task 6（样例与文档） | 无 |
| Wave 2 | Task 2（计划/CLI）、Task 3（install 渲染）、Task 5（GUI WPF） | Task 1（Task 2/3 依赖 `Resolve-BatTemplate` 与 `New-BatAnswerImage -TemplatePath`）；Task 4（Task 5 依赖 `TemplateCatalog` / `DeployProfile` / `CliArgBuilder` 新签名） |
| Wave 3 | Task 7（全量验证 + 整体独立复查） | Task 2/3/5/6 全部完成并复查通过 |

**依赖说明（为什么不能全部同时跑）：**
- Task 2、Task 3 的运行/测试依赖 Task 1 落地的 `Resolve-BatTemplate`、`Get-BatTemplates`、`New-BatAnswerImage -TemplatePath`。
- Task 5 编译依赖 Task 4 落地的 `TemplateCatalog`、`DeployProfile.KylinTemplate/WindowsTemplate`、`HostsCsvService`、`CliArgBuilder`/`BatchCliClient` 新参数。
- Task 6 只改样例与文档，无代码依赖，放 Wave 1 并行。

**文件所有权（同一波次内互不重叠）：**

| 任务 | 独占文件（只允许改这些） |
| --- | --- |
| Task 1 | `templates/**`、`scripts/Bat-AnswerMedia.ps1`、`tests/test-answer.ps1`、`tests/test-e2e-mock.ps1`（仅第 239 行模板条目断言）、`gui/pack-gui.ps1`、`pack.ps1` |
| Task 4 | `gui/src/AotoDevOpsGui.Core/**`（仅本任务列出的 7 个文件）、`gui/tests/AotoDevOpsGui.Tests/Cli/CliArgBuilderTests.cs`、`.../Config/HostsCsvServiceTests.cs`、`.../Config/DeployProfileServiceTests.cs`、`.../Config/TemplateCatalogTests.cs` |
| Task 6 | `config/deploy.sample.json`、`docs/operation-manual.md`、`docs/gui-manual.md`、`README.md` |
| Task 2 | `scripts/Bat-Plan.ps1`、`scripts/Bat-Common.ps1`、`Batch-OSDeploy.ps1`、`tests/test-plan.ps1`、`tests/test-e2e-mock.ps1`（在 Task 1 改动基础上追加 `prepare -Template` 用例；与 Task 1 不同波次，串行无冲突） |
| Task 3 | `scripts/Bat-Deploy-Lib.ps1`、`tests/test-orchestrator.ps1` |
| Task 5 | `gui/src/AotoDevOpsGui/Views/PlanView.xaml`、`gui/src/AotoDevOpsGui/Views/PlanView.xaml.cs` |
| Task 7 | 无（修复问题时改对应文件，需在报告中列明） |

**并行安全规则（所有并行 subagent 必须遵守）：**
1. 只改自己任务的「独占文件」；需要改他人文件时停止并在报告中说明，不要越界修改。
2. 接口以本计划各任务 `Interfaces` 为准，不得擅自改名/改签名/改 JSON 字段；发现契约冲突立即在报告中指出。
3. 并行期间只跑本任务相关的测试命令（Task 1/2/3 跑单个 `tests\test-*.ps1`；Task 4 跑 `build.ps1 -Target aoto -Test -Filter ...`；Task 6 只跑 `test-pack.ps1` / `test-e2e-mock.ps1`），**不要并行跑全量 `tests\run-tests.ps1`**，避免看到其他在途任务的中间状态。
4. 同一时间只允许一个 C# 构建任务在跑（Task 4 在 Wave 1、Task 5 在 Wave 2，天然不重叠）；不要在并行期间再启动 `dotnet build`/`build.ps1` 于其他任务。
5. 每个 Task 完成后独立 reviewer 复查；reviewer 只读不改，修复由对应实现 subagent 完成；波次门禁：Wave 2 开始前 Task 1、Task 4 必须复查通过；Wave 3 前全部任务复查通过。
6. 不提交 git；不改 `VERSION`；不动 `shared/**`、`vendor/**`、`.worktrees/**`、`tools\dev\deploy.ps1`。

---

## 文件结构

- `aoto-dev-ops/templates/`：`kylin-v10sp3-desktop.template`（新建，移自 `kylin-ks.template`）、`kylin-v10sp3-minimal.template`（新建）、`windows-server2022.template`（新建，移自 `windows-autounattend.template`）；删除两个旧文件。
- `aoto-dev-ops/scripts/Bat-AnswerMedia.ps1`：模板发现/解析/校验（`Get-BatTemplates`、`Resolve-BatTemplate`）+ 渲染 `-TemplatePath`。
- `aoto-dev-ops/scripts/Bat-Plan.ps1`：`hosts.csv template` 列、`profile.templates`、计划模板字段与逐台覆盖。
- `aoto-dev-ops/scripts/Bat-Common.ps1`、`aoto-dev-ops/Batch-OSDeploy.ps1`：CLI `-Template` 解析、帮助、prepare 透传。
- `aoto-dev-ops/scripts/Bat-Deploy-Lib.ps1`：install 按 host/plan 模板文件渲染（旧计划兜底）。
- `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/`：`Models/DeployProfile.cs`、`Config/DeployProfileService.cs`、`Models/HostEntry.cs`、`Config/HostsCsvService.cs`、`Config/TemplateCatalog.cs`（新建）、`Cli/CliArgBuilder.cs`、`Cli/BatchCliClient.cs`。
- `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml(.cs)`：模板下拉、模板列、prepare 传参。
- 打包/样例/文档：`gui/pack-gui.ps1`、`pack.ps1`、`config/deploy.sample.json`、`docs/operation-manual.md`、`docs/gui-manual.md`、`README.md`。
- 测试：`tests/test-answer.ps1`、`tests/test-plan.ps1`、`tests/test-orchestrator.ps1`、`tests/test-e2e-mock.ps1`、`tests/test-pack.ps1`、GUI 测试 `Cli/CliArgBuilderTests.cs`、`Config/HostsCsvServiceTests.cs`、`Config/DeployProfileServiceTests.cs`、`Config/TemplateCatalogTests.cs`（新建）。

---

### Task 1: 模板文件与模板发现/解析/渲染（脚本层，Wave 1）

**Files:**
- Create: `aoto-dev-ops/templates/kylin-v10sp3-desktop.template`（= 现 `kylin-ks.template` 内容原样）
- Create: `aoto-dev-ops/templates/kylin-v10sp3-minimal.template`
- Create: `aoto-dev-ops/templates/windows-server2022.template`（= 现 `windows-autounattend.template` 内容原样）
- Delete: `aoto-dev-ops/templates/kylin-ks.template`、`aoto-dev-ops/templates/windows-autounattend.template`
- Modify: `aoto-dev-ops/scripts/Bat-AnswerMedia.ps1`
- Modify: `aoto-dev-ops/tests/test-answer.ps1`
- Modify: `aoto-dev-ops/tests/test-e2e-mock.ps1`（仅第 239 行模板条目断言）
- Modify: `aoto-dev-ops/gui/pack-gui.ps1`（required 列表，约 255-256 行）
- Modify: `aoto-dev-ops/pack.ps1`（required 列表，约 166 行）

**Interfaces:**
- `$script:BatTemplateDefaults = @{ kylin = 'kylin-v10sp3-desktop'; windows = 'windows-server2022' }`
- `$script:BatTemplateLegacyFileNames = @('kylin-ks.template', 'windows-autounattend.template')`
- `$script:BatTemplateRequiredPlaceholders = @{ kylin = @('@@HOSTNAME@@','@@DISK@@','@@ROOT_PASSWORD_HASH@@','@@SYS_USER@@','@@SYS_PASSWORD_HASH@@','@@SSHKEY_OPTION@@'); windows = @('@@HOSTNAME@@','@@DISK_INDEX@@','@@IMAGE_NAME@@','@@SYS_USER@@','@@SYS_PASSWORD@@') }`
- `Get-BatTemplates -Os <''|'kylin'|'windows'> -TemplateDir <dir 可空>` → 返回数组（可能为空）`[pscustomobject]@{ Id; Os; FileName; Path }`，按 `Id` 排序（忽略大小写）。
- `Resolve-BatTemplate -Os <os 必填> -Name <id 或路径，可空> -TemplateDir <dir 可空>` → 返回 `[pscustomobject]@{ Id; Os; FileName; Path }`（`Path` 绝对路径）；失败 `throw`。
- `New-BatKylinKs` 增加可选参数 `[string]$TemplatePath = ''`；`New-BatWindowsUnattend` 增加可选参数 `[string]$TemplatePath = ''`；`New-BatAnswerImage` 增加可选参数 `[string]$TemplatePath = ''` 并透传。

**实现要点（不可偏离）：**
- `Get-BatTemplates`：
  - 目录默认 `$script:BatAnswerTemplateDir`；目录不存在返回 `@()`；
  - 只扫 `*.template` 顶层文件；文件名匹配 `^(kylin|windows)-(.+)\.template$`（忽略大小写），且文件名不在 `$script:BatTemplateLegacyFileNames`（忽略大小写）；
  - `Os` = 前缀小写；`Id` = 文件名去 `.template`；`-Os` 非空时只返回该 OS（忽略大小写）。
- `Resolve-BatTemplate`：
  - `$Os` 小写后不是 `kylin`/`windows` → `throw "不支持的系统：$Os（支持 kylin / windows）"`；
  - `$Name` 去空白；为空 → 取 `$script:BatTemplateDefaults[$os]`；
  - 若 `$Name` 含 `\` 或 `/`（或 `Test-Path -LiteralPath $Name -PathType Leaf` 为真）→ 按文件路径：
    - 不存在 → `throw "模板文件不存在：$Name"`；
    - 取文件名：不匹配 `^(kylin|windows)-(.+)\.template$` → `throw "模板文件名不符合 <os>-<名称>.template 命名规则：$fileName"`；
    - 前缀 OS 与 `-Os` 不一致 → `throw "模板与操作系统不匹配：$fileName 属于 $actualOs，当前 -Os $os"`；
    - `Path = [System.IO.Path]::GetFullPath($Name)`，`Id = 文件名去 .template`。
  - 否则按 id 查 `Get-BatTemplates -Os $os -TemplateDir $TemplateDir`（忽略大小写；`$Name` 若以 `.template` 结尾先去掉后缀）；未命中 → `throw "未找到模板：$Name（操作系统 $os；可用模板：<可用 Id 以 、连接；无则写（无）>）"`。
  - 读取模板文本（`[System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)`）；用 `[regex]::Matches($text, '@@[A-Z0-9_]+@@')` 提取占位符集合：
    - 缺少必需占位符 → `throw "模板 $($resolved.Id) 缺少必需占位符：<缺失项以 、连接>"`；
    - 出现不在必需集合内的 `@@...@@` → `throw "模板 $($resolved.Id) 包含未知占位符：<未知项去重以 、连接>"`。
- `New-BatKylinKs` / `New-BatWindowsUnattend`：用 `Resolve-BatTemplate -Os kylin|windows -Name $TemplatePath` 得到模板并读 `$resolved.Path`（不再拼 `$script:BatAnswerTemplateDir + 固定文件名`）；其余逻辑与参数不变。
- `New-BatAnswerImage`：kylin 分支传 `-TemplatePath $TemplatePath` 给 `New-BatKylinKs`，windows 分支传给 `New-BatWindowsUnattend`。
- 模板文件：
  - `kylin-v10sp3-desktop.template`：复制现 `kylin-ks.template` 全部内容（含 `@^kylin-desktop-environment` 与末尾 `%post --log=/root/ks-post.log` + `systemctl set-default graphical.target` + `%end`），无 BOM + LF。
  - `kylin-v10sp3-minimal.template`：复制桌面版，仅两处差异：`%packages` 中 `@^kylin-desktop-environment` 改为 `@^minimal-environment`（保留 `openssh-server`）；删除末尾整个 `%post ... %end` 段及其前导空行。无 BOM + LF。
  - `windows-server2022.template`：复制现 `windows-autounattend.template` 全部内容，无 BOM + LF。
- `pack-gui.ps1` 的 `$required`：删 `'templates/kylin-ks.template'`、`'templates/windows-autounattend.template'`，加 `'templates/kylin-v10sp3-desktop.template'`、`'templates/kylin-v10sp3-minimal.template'`、`'templates/windows-server2022.template'`。
- `pack.ps1` 的 `foreach ($required in @(...))`：追加上述 3 个模板路径（含 `templates/` 前缀）。

- [ ] **Step 1: 更新 `tests/test-answer.ps1` 写失败测试**
  - 模板路径断言改为 `../templates/kylin-v10sp3-desktop.template`；桌面模板断言保持（`@^kylin-desktop-environment`、`%post` 含 `systemctl set-default graphical.target`、`%pre`/`%include`/`/boot/efi`/OEMDRV 等现有断言）。
  - 新增 minimal 模板断言：`@^minimal-environment`、`openssh-server`、无 `@^kylin-desktop-environment`、无 `%post`、仍含 `%pre --interpreter=/bin/bash`、`%include /tmp/bat-disk.ks`、`/boot/efi`、`OEMDRV`、`ignoredisk --only-use=$target`。
  - 默认渲染：`New-BatKylinKs` 不传 `-TemplatePath` 的结果含 `@^kylin-desktop-environment` 且含 `systemctl set-default graphical.target`。
  - 显式 minimal 渲染：`New-BatKylinKs ... -TemplatePath (Join-Path $PSScriptRoot '../templates/kylin-v10sp3-minimal.template')` 结果含 `@^minimal-environment`、不含 `@^kylin-desktop-environment`、不含 `%post`。
  - `Get-BatTemplates`：内置返回 3 个 id（`kylin-v10sp3-desktop`、`kylin-v10sp3-minimal`、`windows-server2022`）；`-Os kylin` 返回 2 个；临时目录放 `kylin-ks.template`（复制桌面版）、`kylin-custom.template`、`note.txt` → `Get-BatTemplates -TemplateDir <tmp>` 只返回 `kylin-custom`。
  - `Resolve-BatTemplate`：
    - `-Os kylin -Name ''` → `Id='kylin-v10sp3-desktop'` 且 `Path` 指向该文件；`-Os windows -Name ''` → `windows-server2022`；
    - `-Name 'KYLIN-V10SP3-MINIMAL'` 与 `-Name 'kylin-v10sp3-minimal.template'` 均命中 `kylin-v10sp3-minimal`；
    - `-Name 'no-such'` 抛错含 `未找到模板` 且含 `kylin-v10sp3-desktop`；`-Os kylin -Name 'windows-server2022'` 抛错含 `未找到模板`（可用模板列表不含 windows id）；
    - 显式路径：临时目录复制 `kylin-custom.template` → `-Name <abs path>` 命中 `Id='kylin-custom'`；文件名 `custom.template` → 抛错含 `命名规则`；`-Os kylin -Name <windows-server2022.template 路径>` → 抛错含 `模板与操作系统不匹配`；
    - 缺占位符：临时 `kylin-bad.template`（复制桌面版后删掉 `@@DISK@@` 行/替换为 `x`）→ 抛错含 `缺少必需占位符` 且含 `@@DISK@@`；
    - 未知占位符：临时 `kylin-unknown.template`（复制桌面版后在文件末尾加一行 `# @@FOO@@`）→ 抛错含 `未知占位符` 且含 `@@FOO@@`。
  - `New-BatWindowsUnattend` 默认与显式 `-TemplatePath (Join-Path $PSScriptRoot '../templates/windows-server2022.template')` 均可渲染并通过现有 `[xml]` 断言。
- [ ] **Step 2: 运行 `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-answer.ps1` 确认失败**（旧模板路径不存在/新函数未定义）。
- [ ] **Step 3: 创建/删除模板文件，修改 `Bat-AnswerMedia.ps1`、`pack-gui.ps1`、`pack.ps1`、`test-e2e-mock.ps1`（第 239 行改为 `templates/kylin-v10sp3-desktop.template`，并可加 `kylin-v10sp3-minimal.template`/`windows-server2022.template` 条目断言）**。
- [ ] **Step 4: 验证**：`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-answer.ps1` 全过；`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-pack.ps1` 全过。
- [ ] **Step 5: 报告改动文件与测试输出**（不提交）。

---

### Task 2: 计划模型与 CLI `-Template`（`hosts.csv` 列、`deploy.json templates`、plan 字段，Wave 2）

**Files:**
- Modify: `aoto-dev-ops/scripts/Bat-Plan.ps1`（`Import-BatHostsCsv` 读 `template`；`New-BatPlan` 新增 `-Template` 参数与模板解析）
- Modify: `aoto-dev-ops/scripts/Bat-Common.ps1`（`ConvertFrom-BatCliArgs` 的 `$stringNames` 加 `'Template'`；`Show-BatHelp`）
- Modify: `aoto-dev-ops/Batch-OSDeploy.ps1`（`Invoke-PrepareCommand` 读取并透传 `-Template`）
- Modify: `aoto-dev-ops/tests/test-plan.ps1`
- Modify: `aoto-dev-ops/tests/test-e2e-mock.ps1`（补充 `prepare -Template` 用例）

**Interfaces:**
- `Import-BatHostsCsv` 返回对象增加 `template = ([string]$row.template).Trim()`（列缺失为 `''`）。
- `New-BatPlan` 签名追加末尾可选参数 `[string]$Template = ''`：
  `New-BatPlan -Os <os> -Iso <iso> -HostsCsv <csv> [-Profile <profile>] [-CredentialsFile <file>] -OutputDir <dir> [-Template <id|path>]`
- `plan` 顶层新增字段：`template`（id）、`templateFile`（绝对路径），插在 `iso` 之后。
- `plan.hosts[]`：仅当该行 `hosts.csv template` 非空时新增 `template`（id）、`templateFile`（绝对路径），插在 `allowReinstall` 之后。
- CLI 新增字符串参数 `-Template`（大小写不敏感）。

**实现要点：**
- `New-BatPlan` 解析顺序：
  1. `$planTemplateName` = `-Template` 非空取它；否则 profile 的 `templates.<os>`（`$p.PSObject.Properties.Name -contains 'templates'` 且非 null，属性名与 `$Os.ToLowerInvariant()` 忽略大小写匹配，值 trim 非空取它）；否则 `''`。
  2. `$planTemplate = Resolve-BatTemplate -Os $Os -Name $planTemplateName`（`Os` 不支持/模板非法直接抛错，`prepare` 统一退出码 2）。
  3. 遍历主机（`for ($i = 0; $i -lt $hosts.Count; $i++)`，行号 = `$i + 2`）：`$h.template` 非空 → `try { $hostTemplate = Resolve-BatTemplate -Os $Os -Name $h.template } catch { throw "hosts.csv 第 $($i + 2) 行（$($h.ip)）模板无效：$($_.Exception.Message)" }`，host 条目写入 `template`/`templateFile`；为空不写。
- `Invoke-PrepareCommand`：`$template = Get-CliValue -Map $Map -Name 'Template'`；`New-BatPlan ... -Template $template`。
- `Show-BatHelp` prepare 段：
  - 增加 `[-Template <模板ID|模板文件路径>]`；
  - 增加一行说明：`模板：templates/<os>-<名称>.template；默认 kylin=kylin-v10sp3-desktop、windows=windows-server2022`。
- `tests/test-plan.ps1` 顶部增加 `. "$PSScriptRoot/../scripts/Bat-AnswerMedia.ps1"`。
- `tests/test-plan.ps1` 断言：
  - 默认 Kylin 计划：`template='kylin-v10sp3-desktop'`、`templateFile` 以 `kylin-v10sp3-desktop.template` 结尾且 `Test-Path` 为真；
  - `-Template kylin-v10sp3-minimal` → `template='kylin-v10sp3-minimal'`；
  - profile `{"templates":{"kylin":"kylin-v10sp3-minimal"}}` 生效；同时传 `-Template kylin-v10sp3-desktop` 时 `-Template` 优先；
  - hosts.csv 带 `template` 列：填 `kylin-v10sp3-minimal` 的行 host 带 `template`/`templateFile`，未填行无 `template` 属性；
  - 非法 id `-Template no-such` 抛错含 `未找到模板`；`-Os kylin -Template windows-server2022` 抛错含 `未找到模板`；hosts.csv 行非法模板抛错含 `第` 与 IP；
  - Windows 计划默认 `template='windows-server2022'`、`templateFile` 指向 `windows-server2022.template`。
- `tests/test-e2e-mock.ps1`：在既有 `prepare` 用例附近增加 `-Template kylin-v10sp3-minimal` 用例（复用现有 hosts/output 写法），断言生成的 plan 文件 `template` 为 `kylin-v10sp3-minimal`；确保现有断言全过。

- [ ] **Step 1: 更新 `tests/test-plan.ps1`（dot-source + 上述断言）与 `tests/test-e2e-mock.ps1` 用例，运行 `test-plan.ps1` 确认失败**。
- [ ] **Step 2: 实现 `Bat-Plan.ps1`、`Bat-Common.ps1`、`Batch-OSDeploy.ps1` 改动**。
- [ ] **Step 3: 验证**：`test-plan.ps1` 全过；`test-e2e-mock.ps1` 全过；`test-entry.ps1` 全过（确认 help/参数解析未回归）。
- [ ] **Step 4: 报告改动文件与测试输出**（不提交）。

---

### Task 3: install 按计划模板渲染（含旧计划兜底，Wave 2）

**Files:**
- Modify: `aoto-dev-ops/scripts/Bat-Deploy-Lib.ps1`（`Invoke-BatHostPipeline` 第 5 步「应答镜像」，约 449-459 行）
- Modify: `aoto-dev-ops/tests/test-orchestrator.ps1`（第 13 组 mock 与新断言）

**Interfaces:**
- 渲染调用：`New-BatAnswerImage -Os ([string]$Plan.os) -Path $answerPath -HostConfig $HostEntry -Secrets $secrets -TemplatePath $hostTemplateFile`。
- 单台生效模板解析顺序：`$HostEntry.templateFile` 非空 → 用；否则 `$Plan.templateFile` 非空 → 用；否则 `(Resolve-BatTemplate -Os ([string]$Plan.os) -Name '').Path`。
- `New-BatAnswerImage` 的 `-TemplatePath` 在 Task 1 已实现。

**实现要点：**
- 用 `Get-BatDeployProperty` 读取可选属性，空串/缺失都回退下一级。
- 模板解析/渲染异常由现有流水线外层 `try/catch` 转该主机 FAILED，不改错误处理结构。
- `tests/test-orchestrator.ps1`：
  - 若文件头未 dot-source `../scripts/Bat-AnswerMedia.ps1`，补上（`Resolve-BatTemplate` 需要）；
  - 第 13 组的 mock 改为 `function New-BatAnswerImage { param($Os, $Path, $HostConfig, $Secrets, [string]$TemplatePath = '') $script:answerTemplatePath = $TemplatePath; return $null }`；
  - 新增断言：计划带 `templateFile='<tmp>/plan-template.template'`、host 无 `templateFile` → mock 收到 plan 的 `templateFile`；host 带 `templateFile='<tmp>/host-template.template'` → mock 收到 host 的 `templateFile`；计划与 host 都无 `templateFile`（旧计划）→ mock 收到以 `kylin-v10sp3-desktop.template` 结尾的默认模板路径。

- [ ] **Step 1: 更新 `tests/test-orchestrator.ps1`（dot-source + mock + 新断言），运行 `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\test-orchestrator.ps1` 确认新断言失败**。
- [ ] **Step 2: 实现 `Bat-Deploy-Lib.ps1` 改动**。
- [ ] **Step 3: 验证**：`test-orchestrator.ps1` 全过；`test-xorcore-adapt.ps1` 全过（其 `New-BatAnswerImage` mock 为简单函数，需确认不因新命名参数报错）。
- [ ] **Step 4: 报告改动文件与测试输出**（不提交）。

---

### Task 4: GUI Core（配置模型、模板目录、CLI 参数，Wave 1）

**Files:**
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Models/DeployProfile.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/DeployProfileService.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Models/HostEntry.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/HostsCsvService.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/TemplateCatalog.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/CliArgBuilder.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/BatchCliClient.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Cli/CliArgBuilderTests.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Config/HostsCsvServiceTests.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Config/DeployProfileServiceTests.cs`
- Test: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Config/TemplateCatalogTests.cs`（新建）

**Interfaces:**
- `DeployProfile`：`public string KylinTemplate { get; set; } = "kylin-v10sp3-desktop";`、`public string WindowsTemplate { get; set; } = "windows-server2022";`
- `DeployProfileService`：`Parse` 读 `templates.kylin`/`templates.windows`（缺失/空白回退默认）；`Save` 在克隆的 `Raw` 上 `EnsureObject(root, "templates")` 写 `kylin`/`windows`（保留 `templates` 内其他键与根级未知字段）。
- `HostEntry`：`public string Template { get; set; } = string.Empty;`
- `HostsCsvService.KnownColumns`：在 `"note"` 后追加 `"template"`；`Parse`/`BuildRowValues` 同步（写空串）。
- `TemplateCatalog`（`namespace AotoDevOpsGui.Core.Config`，`public static class`）：
  - `public const string DefaultKylinTemplate = "kylin-v10sp3-desktop";`
  - `public const string DefaultWindowsTemplate = "windows-server2022";`
  - `public static string DefaultFor(string os)`（忽略大小写；kylin/windows 返回默认，其他返回 `string.Empty`）
  - `public static IReadOnlyList<string> List(string? templatesDir, string os)`：目录空/不存在返回 `Array.Empty<string>()`；枚举 `*.template`，正则 `^(kylin|windows)-(.+)\.template$`（IgnoreCase），排除 `kylin-ks.template`/`windows-autounattend.template`（IgnoreCase），按前缀过滤 `os`，返回去 `.template` 的 id，`StringComparer.OrdinalIgnoreCase` 排序。
- `CliArgBuilder.BuildPrepare(..., string? credentialsFile, string? template = null)`：`template` 非空白时在 `-Json` 前追加 `"-Template", template.Trim()`。
- `BatchCliClient.PrepareAsync(..., ProcessRunnerOptions? options = null, CancellationToken ct = default, string? template = null)`：把 `template` 传给 `BuildPrepare`。

**测试要点：**
- `CliArgBuilderTests`：`PrepareWithTemplateAddsFlag`（传 `"kylin-v10sp3-minimal"` → 含 `-Template` 与值，且位于 `-Json` 前）；`PrepareOmitsTemplateWhenBlank`（`null`/空白 → 不含 `-Template`）。
- `HostsCsvServiceTests`：所有既有表头期望改为 7 列（`...,note,template`）；新增 template 值往返；旧 CSV 无 `template` 列加载后 `Template` 为空、保存输出含 `template` 列。
- `DeployProfileServiceTests`：默认值；加载 `templates`；保存写 `templates.kylin`/`windows`；保留 `templates` 内未知键与根级未知字段。
- `TemplateCatalogTests`：临时目录含 `kylin-a.template`、`kylin-b.template`、`windows-x.template`、`kylin-ks.template`、`note.txt` → `List(dir,"kylin")` 仅 `kylin-a`、`kylin-b`（排除 `kylin-ks`）；`List(dir,"windows")` 仅 `windows-x`；目录不存在 → 空；`DefaultFor`。

- [ ] **Step 1: 先改/新增 GUI 测试，运行 `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test -Filter "FullyQualifiedName~CliArgBuilder|FullyQualifiedName~HostsCsvService|FullyQualifiedName~DeployProfileService|FullyQualifiedName~TemplateCatalog"` 确认失败**（Filter 语法按 build.ps1 实际支持写法调整；失败应为编译错误/断言失败）。
- [ ] **Step 2: 实现 Core 改动**。
- [ ] **Step 3: 验证同一测试命令全过**。
- [ ] **Step 4: 报告改动文件与测试输出**（不提交）。

---

### Task 5: GUI WPF 计划页（模板下拉 + 高级模式模板列 + prepare 传参，Wave 2）

**Files:**
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml.cs`

**Interfaces:**
- XAML：`ConfigFields` 内 `OsCombo` 之后新增「系统模板」标签与 `<ComboBox x:Name="TemplateCombo" IsEditable="True" VerticalContentAlignment="Center"/>`；`HostsGrid.Columns` 新增 `<DataGridTextColumn x:Name="TemplateColumn" Header="模板" Width="160" Visibility="Collapsed" Binding="{Binding Template, UpdateSourceTrigger=PropertyChanged}"/>`。
- 代码隐藏：
  - 字段：`private readonly Dictionary<string, string> _templateByOs = new(StringComparer.OrdinalIgnoreCase);`、`private string _currentTemplateOs = string.Empty;`
  - `ResolveTemplatesDir()`：`Settings.CliPath` 为空返回 `null`，否则 `Path.Combine(Path.GetDirectoryName(Settings.CliPath) ?? string.Empty, "templates")`。
  - `RefreshTemplateOptions()`：按 `OsCombo.Text.Trim().ToLowerInvariant()` 取 `TemplateCatalog.List(ResolveTemplatesDir(), os)`；为空时回退 `[TemplateCatalog.DefaultFor(os)]`（空则空数组）；设置 `TemplateCombo.ItemsSource` 与 `TemplateCombo.Text`（优先 `_templateByOs[os]`，否则 `TemplateCatalog.DefaultFor(os)`）。
  - `ApplyProfileToForm`：写入 `_templateByOs["kylin"] = profile.KylinTemplate`、`_templateByOs["windows"] = profile.WindowsTemplate`（空白回退默认），`_currentTemplateOs = OsCombo.Text.Trim().ToLowerInvariant()`，调用 `RefreshTemplateOptions()`。
  - `OnOsSelectionChanged`：非加载态时先把当前 `TemplateCombo.Text.Trim()` 存入 `_templateByOs[_currentTemplateOs]`（`_currentTemplateOs` 非空时），再更新 `_currentTemplateOs` 为新 OS，调用 `RefreshTemplateOptions()` 与 `MarkEdited()`。
  - 模板编辑/选择：`TemplateCombo.SelectionChanged += (_, _) => { ... }` 更新 `_templateByOs[_currentTemplateOs]` 并 `MarkEdited()`；并用 `TemplateCombo.AddHandler(System.Windows.Controls.Primitives.TextBoxBase.TextChangedEvent, new TextChangedEventHandler(OnConfigTextChanged))` 覆盖手输文本。
  - `CollectProfile()`：先按 `_templateByOs` 写回 `KylinTemplate`/`WindowsTemplate`（非空白才覆盖），再按当前 OS 用 `TemplateCombo.Text.Trim()` 覆盖当前 OS 对应属性。
  - `ApplyModeLayout()`：`TemplateColumn.Visibility = visibility;`。
  - `RunPrepareAsync(...)` 增加参数 `string template`，调用 `client.PrepareAsync(os, iso, hostsPath, outputDir, profilePath, credentialsArg, options: null, ct: _cts.Token, template: template)`；高级与精简两条生成计划调用处都传 `TemplateCombo.Text.Trim()`。
- 验收（无 WPF 单测）：`build.ps1 -Target aoto` 构建通过；手动启动 GUI 检查下拉/切 OS/高级模式模板列/生成计划传参（在任务报告中说明已做的验证）。

- [ ] **Step 1: 修改 `PlanView.xaml` 与 `PlanView.xaml.cs`**。
- [ ] **Step 2: 验证构建**：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test` 全过（或先 `-Target aoto` 构建再跑相关 GUI 测试）。
- [ ] **Step 3: 报告改动文件与构建/测试输出**（不提交）。

---

### Task 6: 样例配置与文档（Wave 1）

**Files:**
- Modify: `aoto-dev-ops/config/deploy.sample.json`（增加 `templates` 对象示例）
- Modify: `aoto-dev-ops/docs/operation-manual.md`
- Modify: `aoto-dev-ops/docs/gui-manual.md`
- Modify: `aoto-dev-ops/README.md`

**内容要求：**
- `deploy.sample.json`：增加 `"templates": { "kylin": "kylin-v10sp3-desktop", "windows": "windows-server2022" }`（保留现有字段）。
- `operation-manual.md`：模板章节/段落说明：内置模板（`kylin-v10sp3-desktop` 默认、`kylin-v10sp3-minimal`、`windows-server2022`）、命名规则 `<os>-<名称>.template` 与历史名排除、`prepare -Template <id|路径>`、`deploy.json templates`、`hosts.csv template` 列（留空跟随计划级）、优先级（CLI > profile > 默认；host 行 > 计划级）、自定义模板放置 `templates/` 或传路径、prepare 校验错误与退出码 2。
- `gui-manual.md`：计划页「系统模板」下拉（按 OS 过滤、可手输、保存到 `deploy.json.templates`、生成计划传 `-Template`）；高级模式主机表「模板」列；精简模式隐藏但保留值。
- `README.md`：`templates/` 说明更新为新模板命名（三套内置模板 + 自定义约定）。

- [ ] **Step 1: 更新样例与三份文档**。
- [ ] **Step 2: 验证**：`tests/test-pack.ps1`、`tests/test-e2e-mock.ps1` 全过（确认样例/文档改动未破坏打包与用例）。
- [ ] **Step 3: 报告改动文件**（不提交）。

---

### Task 7: 整体验证与独立复查（Wave 3：全部完成后）

**Files:** 无新增（修复复查发现的问题时改对应文件）。

- [ ] **Step 1: 跑全量测试**：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test`；`powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops\tests\run-tests.ps1`（或逐个脚本测试）；全部通过并记录输出。
- [ ] **Step 2: 逐条核对 Spec §5 验收标准**（1-8），特别核对 Review Focus 6 项；核对未提交 git、未改 VERSION、未动 shared/vendor/.worktrees、无新增依赖。
- [ ] **Step 3: 派独立 reviewer 按 Spec + 本计划复查**（跨层接口 + 脚本底层改动必须单独独立复审）；修复问题并复跑受影响测试。
- [ ] **Step 4: 汇总改动文件、测试结果与偏差**（不提交）。
