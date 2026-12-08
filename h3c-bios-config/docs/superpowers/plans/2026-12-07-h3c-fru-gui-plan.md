# H3C-FRU-Gui 实现计划（FRU 查看/修改/备份恢复 桌面工具）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development（已由用户固定）实现本计划，逐任务进行：每个任务由新 implementer 实现、由新 reviewer 复查，fix loop 最多 5 轮，结尾整支复查。步骤用 `- [ ]` 跟踪。

**Goal:** 把 `h3c-bios-config/scripts/H3C-FRU.ps1` 包装为 Windows 桌面 exe（H3C-FRU-Gui）：查看 FRU 并导出报告、强确认修改（改前自动备份）、从备份恢复，密码走 Windows 凭据管理器。

**Architecture:** 三层工程（App WPF 壳 / Core 纯逻辑 / Tests xunit）+ ps1 子进程。模板复制到项目最外层 `gui-template/` 共享；工具工程在 `h3c-bios-config/gui/`，业务逻辑零重写，只做 ps1 契约补丁（新增 `-Yes/-OutDir/-BackupFile` + progress.jsonl/result.json 落盘）。

**Tech Stack:** .NET 8 (`net8.0-windows`) + WPF + HandyControl 3.5.1 + xunit；自包含单文件发布（~68MB）；ps1 契约测试离线可跑。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-07-h3c-fru-gui-design.md`（计划从规格论证，执行者两文档同读）

## Global Constraints

- 业务逻辑**零重写**：H3C-FRU.ps1 / H3C-Redfish-Lib.ps1 的函数体不删不改，只做纯增量（新增可选 param）。
- 所有交互提示受 `-Yes` 门控；GUI 恒传 `-Yes` 与 `-Pass`（密码缺失时脚本直接报错，不 `Read-Host`）。
- ps1 含中文必须 UTF-8 BOM（首 3 字节 `EF BB FF`），补丁后必须校验。
- 结论一律读 `result.json` 的 `success` 字段；退出码 0 ≠ 通过；不解析 stdout 判断进度。
- 不把密码写进明文文件、命令行回显或日志；三处（命令预览/日志流/cmdlog）统一打码（`-Pass` 与 `-IpmiPass`）。
- 脚本契约已含并发演进的新 FRU 方案（IPMI 通道）：`-IpmiTool/-IpmiUser/-IpmiPass/-IpmiPort(623)/-NoIpmi/-BackupDir/-RestoreImage`；`$script:FruWriteMode='Ipmi'` 时 writable = 13 字段除 `configuration_model`；IPMI 写前自动整块备份 EEPROM 到 `-BackupDir`，result.backupFile 优先取 `$script:IpmiLastBackup`；镜像恢复走 `-RestoreImage`（progress 阶段含 `restore`）。GUI 按磁盘最新脚本构建。
- app.manifest 用 `asInvoker`（无需管理员），保留 PerMonitorV2 + 软件渲染。
- exe 与 `scripts/` 旁挂，脚本不打进 exe；部署形态 = 发布目录 `h3c-fru-gui/`。
- XAML 内禁止硬编码颜色/魔法数字；间距/字号/圆角走 DesignSystem token。
- 打包：`pack-gui.ps1` 产 `dist/h3c-fru-gui.zip` + `dist/h3c-fru-gui-v1.0.0.zip`（内容一致，先删旧包）。
- 所有工程文件用 UTF-8 编码；`.gitignore` 已含 `bin/`、`obj/`。

## Review Focus

- 无 `result.json` 的错误路径（连接失败/密码空/verify 失败）→ 脚本**全退出路径**先写 result.json 再退出，GUI 进度不挂起（Task 1 契约测试 + Task 5 单测）。
- 备份值 == 当前值（恢复空操作）→ 不提交，result.json `verify="noop"`，GUI 提示"已一致"（Task 1 + Task 9）。
- 备份 asset_tag 为空 → 跳过该键不提交，`skippedAssetTag=true`（Task 1 + Task 9）。
- 跨主机恢复（备份 host ≠ 当前连接 HDM）→ 脚本拒绝 + GUI 二次校验警示（Task 1 + Task 9）。
- `-Json` stdout 纯度：progress/result 全落盘，不污染 Show 的 JSON 输出（Task 1 契约测试）。
- IPMI 模式可写字段集（不含 configuration_model）→ GUI 编辑页按 result.writable 渲染，不得硬编码 12/13（Task 9）。
- `-IpmiPass` 打码覆盖（带引号/空格值）→ 与 `-Pass` 同一正则族（Task 4 + Task 8）。

---
### Task 1: ps1 契约补丁 + 契约测试（最优先，后面全部依赖）

**Files:**
- Modify: `h3c-bios-config/scripts/H3C-FRU.ps1`
- Create: `h3c-bios-config/tests/test-fru-contract.ps1`

**Interfaces:**
- Consumes: 现有脚本逻辑（`Get-FruInfo`/`Set-FruInfo`/`Select-FruDevice`/`Read-YesNo`/`$script:FruAuthMode`/`$script:BmcVendor`/`$script:FruFields`）
- Produces:
  - 新参数：`[switch]$Yes`、`[string]$OutDir`、`[string]$BackupFile`
  - `progress.jsonl`（JSON Lines，阶段 `connect/query/backup/write/verify/done`）
  - `result.json`（结构见 spec 第 5 节，含 `success/action/mode/vendor/deviceId/host/fields/writable/written/verify/skippedAssetTag/backupFile`）
  - Show 写 `fru-<ts>.json` + `fru-<ts>.txt` 到 `$OutDir`

- [ ] **Step 1: 读 H3C-FRU.ps1 全文，写契约测试（先红）**
  创建 `tests/test-fru-contract.ps1`，断言：
  - 脚本含 `-Yes` 且密码缺失 + `-Yes` → 输出"密码不能为空"并 exit 1，**不出现挂起**（用 mock：`-Base https://127.0.0.1:1` + 无 `-Pass` + 无 passwords.json）。
  - 脚本文件首 3 字节 `EF BB FF`。
  - `-Pass 'a b c'` 打码正则：`(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+)` → `${1}***`（用 sample 行断言无 `a b c` 泄漏）。
  - `Get-Help`/参数解析后 `$MyInvocation` 含新参数（用 `[CmdletBinding()]` 参数存在性，直接读文件文本断言 `-Yes`、`-OutDir`、`-BackupFile` 出现在 param 块）。
  - Show 模式带 `-OutDir`（用 mock 服务器 tests/Mock-Redfish-Server.ps1）→ `$OutDir` 下出现 `fru-<ts>.json`、`fru-<ts>.txt`、`progress.jsonl`、`result.json` 且 result.success=true。
  - Set 模式带 `-BackupFile`（mock）→ 备份文件出现且为扁平 API 键 JSON。

- [ ] **Step 2: 运行契约测试确认失败**
  Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-contract.ps1`
  Expected: FAIL（脚本尚未补丁）

- [ ] **Step 3: 补丁 H3C-FRU.ps1（纯增量）**
  1. param 块追加 `[switch]$Yes`、`[string]$OutDir`、`[string]$BackupFile`。
  2. 首行后立即：若 `-OutDir` 提供则 `New-Item -Force -Directory`，写首行 progress `{"type":"stage","data":{"stage":"connect"}}`。
  3. 密码补全段：`if (-not $Pass -and -not $Yes) { Read-Host }`；`if (-not $Pass) { throw 'HDM 密码不能为空' }`。
  4. 写前确认段：`if (-not $Force -and -not $Yes) { Read-YesNo }`。
  5. Interactive 逐字段：`-Yes` 时跳过提示（保留当前值）。
  6. 每阶段写 progress 行：query 在 Get-FruInfo 前、backup 在写备份前、write 在 Set-FruInfo 前、verify 在回读前、done 在成功 return 前。
  7. Show：`-OutDir` 提供时把 `-Json` 输出写 `fru-<ts>.json`；把可读文本写 `fru-<ts>.txt`（复用非 `-Json` 打印循环，改为落盘）。
  8. Show 的 result.json 含 fields/writable/mode/vendor/host/deviceId。
  9. Set/Interactive：`-BackupFile` 提供时写当前可写字段现值（扁平 API 键 + `host` 字段）；no-diff 分支写 `result.json {success:true, verify:"noop"}` 再 return；asset_tag 空跳过（`skippedAssetTag=true`）；verify 失败/异常路径先写 result.json 再 exit 1。
  10. 跨主机恢复校验：`-JsonFile` 内含 `host` 且与 `-Base` 规范化后不一致 → `throw '备份主机与当前 HDM 不一致，禁止跨主机恢复'`。
  11. 保存为 UTF-8 BOM；`[Console]::OutputEncoding=UTF8` 保持。

- [ ] **Step 4: 运行契约测试确认通过**
  Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-contract.ps1`
  Expected: PASS 全绿
  同时 Run: 既有 `tests/run-all.ps1`，确认既有行为未破坏（无 `-Yes/-OutDir/-BackupFile` 时输出与改动前一致）。
  **注（并发环境）**：磁盘上并行演进的新 FRU 方案（IPMI）回归测试占用 mock 端口 19080，Task 1 完成后该契约测试可能无法复跑；本任务验收以提交 195483b 时 implementer 实测结果为准，端口释放后在 Task 14 整体验证补跑。

- [ ] **Step 5: Commit**
  ```bash
  git add h3c-bios-config/scripts/H3C-FRU.ps1 h3c-bios-config/tests/test-fru-contract.ps1
  git commit -m "feat(fru-gui): add GUI contract params -Yes/-OutDir/-BackupFile with progress/result files"
  ```

---
### Task 2: 复制共享模板到最外层 gui-template/

**Files:**
- Create: `ServerSystemTest/gui-template/`（整体复制自 `c:\Users\ganxin01\.trae-cn\skills\tool-gui-builder\assets\gui-template\`）
- Verify: `ServerSystemTest/gui-template/GuiTemplate.sln`

**Interfaces:**
- Consumes: tool-gui-builder assets 模板（三层：src/GuiTemplate、src/GuiTemplate.Core、tests/GuiTemplate.Tests + demo_task.ps1）
- Produces: 共享模板目录（保持通用命名，供本项目其他工具复用；本工具 Task 3 从它复制）

- [ ] **Step 1: 复制模板到最外层**
  `Copy-Item -Recurse` assets/gui-template → `ServerSystemTest/gui-template/`；确认 `.gitignore` 含 `bin/`、`obj/`。

- [ ] **Step 2: 构建验证模板未被破坏**
  Run: `dotnet build gui-template/GuiTemplate.sln -c Release`（cwd=ServerSystemTest）
  Expected: 0 错误

- [ ] **Step 3: Commit**
  ```bash
  git add gui-template/
  git commit -m "chore(gui-template): add shared WPF+ps1 gui template at project root"
  ```

---
### Task 3: 复制模板到工具目录并全局改名 H3CFruGui

**Files:**
- Create: `h3c-bios-config/gui/`（自 `gui-template/` 复制，全部改名 `GuiTemplate` → `H3CFruGui`）
- Modify: `h3c-bios-config/gui/H3CFruGui.sln`（工程名/路径）、`src/H3CFruGui/*.csproj`（`AssemblyName=H3C-FRU-Gui`、`RootNamespace=H3CFruGui`）
- Modify: `h3c-bios-config/gui/src/H3CFruGui/app.manifest`（`requireAdministrator` → `asInvoker`）

**Interfaces:**
- Consumes: Task 2 模板
- Produces: 工具工程骨架（Task 4-10 在其上实现）；`App.xaml.cs` 中 `%AppData%\H3CFruGui`；`Themes/DesignSystem.xaml` 保留

- [ ] **Step 1: 复制 + 全局改名**
  复制 gui-template → h3c-bios-config/gui/；文件内容 + 文件名 + 目录名 + sln 内工程名/路径全部 `GuiTemplate`→`H3CFruGui`；`AssemblyName=H3C-FRU-Gui`；`app.manifest` 改 `asInvoker`。

- [ ] **Step 2: 构建验证改名无遗漏**
  Run: `dotnet build h3c-bios-config/gui/H3CFruGui.sln -c Release`
  Expected: 0 错误；无残留 `GuiTemplate` 引用报错

- [ ] **Step 3: 复制设计系统规则**
  `Copy-Item references/handycontrol-design-system.md` → `h3c-bios-config/gui/.trae/rules/handycontrol-design-system.md`（或项目既有 rules 目录）。

- [ ] **Step 4: Commit**
  ```bash
  git add h3c-bios-config/gui/
  git commit -m "feat(fru-gui): scaffold H3CFruGui solution from shared template (asInvoker)"
  ```

---
### Task 4: Core —— FruArgsBuilder（参数装配 + 打码）

**Files:**
- Create: `h3c-bios-config/gui/src/H3CFruGui.Core/FruArgsBuilder.cs`
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs`

**Interfaces:**
- Consumes: Task 3 工程；模板 `ArgsBuilder.JoinArgs`（单引号翻倍转义）
- Produces:
  - `FruArgsBuilder.Show(baseUrl, user, pass, deviceId, outDir, ipmi?) -> string`
  - `FruArgsBuilder.Set(baseUrl, user, pass, deviceId, setItems[], jsonFile, force, yes, outDir, backupFile, ipmi?) -> string`
  - `FruArgsBuilder.RestoreImage(baseUrl, user, pass, deviceId, imagePath, yes, outDir, ipmi?) -> string`（镜像恢复：`-Action Show` 不适用，恢复走 `Set -JsonFile` 或 `-RestoreImage`；镜像走 `-RestoreImage`）
  - `FruArgsBuilder.Redact(string) -> string`（打码 `-Pass` 与 `-IpmiPass`）
  - `FruArgsBuilder.NormalizeHost(string) -> string`（去协议/尾斜杠/小写，用于 host 一致性）
  - `FruArgsBuilder.IpmiArgs(IpmiOptions?) -> IReadOnlyList<string>`（仅启用时追加 `-IpmiTool/-IpmiUser/-IpmiPass/-IpmiPort`；`-NoIpmi` 时传 `-NoIpmi`）
  - `record IpmiOptions(string? Tool, string? User, string? Pass, int Port = 623, bool Enabled = true)`

- [ ] **Step 1: 写失败测试**
  断言：Show 含 `-Action Show -Json -Yes -Pass 'pwd'`；Set 含 `-Action Set -Force -Yes`、`-Set 'asset_tag=A''B'` 转义、`-JsonFile '<path>'`、`-BackupFile`；IpmiArgs 启用时含 `-IpmiTool/-IpmiPort 623`、禁用时含 `-NoIpmi`；`Redact` 把 `-Pass 'a b c'`、`-Pass abc`、`-IpmiPass 'x y'` 均变 `***`；`NormalizeHost('https://10.0.0.10/') == '10.0.0.10'`；RestoreImage 含 `-RestoreImage '<path>' -Yes`。

- [ ] **Step 2: 运行测试确认失败**
  Run: `dotnet test h3c-bios-config/gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj -c Release`
  Expected: FAIL（类不存在）

- [ ] **Step 3: 实现 `FruArgsBuilder`（纯静态，调 ArgsBuilder.JoinArgs）**
  拼参顺序固定 `-Base -User -Pass -Action -DeviceId [-Set|-JsonFile|-RestoreImage] [-Force] -Yes -OutDir [-BackupFile] [IpmiArgs]`；`-Pass` 恒传；打码正则覆盖 `-Pass` 与 `-IpmiPass` 两种参数名。

- [ ] **Step 4: 运行测试确认通过**
  Run: 同上，Expected: PASS

- [ ] **Step 5: Commit**
  ```bash
  git add h3c-bios-config/gui/src/H3CFruGui.Core/FruArgsBuilder.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs
  git commit -m "feat(fru-gui): FruArgsBuilder with ps1 arg assembly, pass/ipmi-pass redaction"
  ```

---
### Task 5: Core —— ProgressScanner + ResultParser

**Files:**
- Create: `h3c-bios-config/gui/src/H3CFruGui.Core/ProgressScanner.cs`、`ResultParser.cs`
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/ProgressScannerTests.cs`、`ResultParserTests.cs`

**Interfaces:**
- Consumes: Task 3 工程
- Produces:
  - `ProgressScanner.Scan(outDir) -> double`（0..1：progress.jsonl 阶段序号/总数 + result.json 出现即 1.0；只增不减）
  - `ResultParser.Parse(resultPath) -> FruResult`，`FruResult` 含 `Success/Action/Mode/Vendor/Verify/Written[]/SkippedAssetTag/BackupFile`；`FruResultField { Key, Label, Value }`

- [ ] **Step 1: 写失败测试**
  ProgressScanner：乱序事件不倒退；非 JSON 行跳过不抛；result.json 出现 → 1.0；空目录 → 0。
  ResultParser：合法 result → 字段正确；缺 `verify`/`written` → 容错默认；`success=false` → Success=false。

- [ ] **Step 2: 运行测试确认失败**
  Run: `dotnet test .../H3CFruGui.Tests.csproj -c Release`
  Expected: FAIL

- [ ] **Step 3: 实现两个类**
  Scanner 读 `progress.jsonl` 每行 `ConvertFrom-Json`，stage→序号；result.json 存在即 1.0。Parser 用 `JsonSerializer`/`JsonDocument`，缺字段容错。

- [ ] **Step 4: 运行测试确认通过**（同上 Expected: PASS）

- [ ] **Step 5: Commit**
  ```bash
  git add h3c-bios-config/gui/src/H3CFruGui.Core/ProgressScanner.cs h3c-bios-config/gui/src/H3CFruGui.Core/ResultParser.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/ProgressScannerTests.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/ResultParserTests.cs
  git commit -m "feat(fru-gui): progress scanner and result parser (progress.jsonl + result.json)"
  ```

---
### Task 6: Core —— BackupManager + HostsStore

**Files:**
- Create: `h3c-bios-config/gui/src/H3CFruGui.Core/BackupManager.cs`、`HostsStore.cs`
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/BackupManagerTests.cs`、`HostsStoreTests.cs`

**Interfaces:**
- Consumes: Task 3 工程；`FruArgsBuilder.NormalizeHost`
- Produces:
  - `BackupManager(backupRoot: string)`：`List() -> IReadOnlyList<BackupEntry>`（BackupEntry: Path/FileName/Host/Time/Type，Type = Field|Image）；`FileName(host, ts, type) -> "<host>-<ts>-backup.json|.bin"`；`IsSameHost(file, host) -> bool`
  - `HostsStore(filePath: string)`：`Load()/Add(host)/Remove(host) -> IReadOnlyList<string>`（去重、非法 JSON 容错返回空）
  - `IpmiOptionsStore(filePath: string)`：`Load()/Save(IpmiOptions)`（不含密码；密码走凭据管理器；非法 JSON 容错返回默认）

- [ ] **Step 1: 写失败测试**
  BackupManager：命名规则含主机+时间戳+类型后缀（.json 字段备份 / .bin 镜像）；空目录 → 空列表；损坏 JSON 文件跳过；`IsSameHost` 用 NormalizeHost 比对；镜像（.bin）与字段备份（.json）分开识别 Type。
  HostsStore：Add 去重；Load 非法 JSON → 空；Remove 存在/不存在。
  IpmiOptionsStore：Save/Load 往返；非法 JSON → 默认（Enabled=true, Port=623）；不存密码字段。

- [ ] **Step 2: 运行确认失败** → **Step 3: 实现**（`Directory.GetFiles("*.json|*.bin")` + `JsonDocument`）→ **Step 4: 通过** → **Step 5: Commit**
  ```bash
  git add ... Core/BackupManager.cs Core/HostsStore.cs Core/IpmiOptionsStore.cs tests/BackupManagerTests.cs tests/HostsStoreTests.cs tests/IpmiOptionsStoreTests.cs
  git commit -m "feat(fru-gui): backup listing/validation, remembered hosts, ipmi options store"
  ```

---
### Task 7: Core —— CredentialStore 接口 + 内存实现

**Files:**
- Create: `h3c-bios-config/gui/src/H3CFruGui.Core/CredentialStore.cs`（`ICredentialStore` + `MemoryCredentialStore`）
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/CredentialStoreTests.cs`

**Interfaces:**
- Consumes: Task 3 工程
- Produces: `interface ICredentialStore { StoredCredential? Read(string target); void Write(string target, string user, string pass); void Delete(string target); }`；`record StoredCredential(string User, string Pass)`；`MemoryCredentialStore` 单测用（真实 Windows P/Invoke 留实机，Task 10 用接口注入）

- [ ] **Step 1: 写失败测试**（MemoryCredentialStore：Write/Read/覆盖写/Delete/不存在返回 null）→ **Step 2: 确认失败** → **Step 3: 实现**（`Dictionary<string, StoredCredential>`）→ **Step 4: 通过** → **Step 5: Commit**
  ```bash
  git add ... Core/CredentialStore.cs tests/CredentialStoreTests.cs
  git commit -m "feat(fru-gui): credential store interface with in-memory impl for tests"
  ```

---
### Task 8: App 接线 —— ProcessRunner UTF8 + ScriptPaths + 运行态共享 + 日志打码

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui.Core/ProcessRunner.cs`（模板已有，加 UTF8 双侧）
- Create: `h3c-bios-config/gui/src/H3CFruGui/ScriptPaths.cs`、`h3c-bios-config/gui/src/H3CFruGui/LogRedactor.cs`
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml(.cs)`（运行态 `_proc` 提升到共享层、AppData 名、日志批量追加、打码）

**Interfaces:**
- Consumes: Task 3-7（`FruArgsBuilder.Redact`、`ProgressScanner`、`ResultParser`）
- Produces: `ScriptPaths.FruScript => AppContext.BaseDirectory/scripts/H3C-FRU.ps1`；`ScriptPaths.OutRoot`、`ScriptPaths.BackupRoot`、`ScriptPaths.AppDataDir`；`LogRedactor.RedactLine(string) -> string`（对流入行再打码）；ProcessRunner 支持 UTF8

- [ ] **Step 1: 写失败测试（LogRedactor + ProcessRunner 编码常量）**
  `LogRedactorTests`：含 `-Pass 'a b c'`、`-Pass x`、`-IpmiPass 'x y'` 的行 → 打码；`ProcessRunner` 设置 `StandardOutputEncoding/StandardErrorEncoding=Encoding.UTF8`（反射断言）。

- [ ] **Step 2: 确认失败** → **Step 3: 实现**（ProcessRunner 加编码；新建 ScriptPaths/LogRedactor；MainWindow 运行态共享）→ **Step 4: 通过 + `dotnet build` 0 错误** → **Step 5: Commit**
  ```bash
  git add ... 
  git commit -m "feat(fru-gui): process runner utf8, script paths, shared running state, log redaction"
  ```

---
### Task 9: 页面 —— 查看页（连接 + 字段表 + 导出报告）

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml(.cs)`（TabControl 首页"查看"）
- Create: `h3c-bios-config/gui/src/H3CFruGui/Views/ViewPage.xaml(.cs)`（若拆独立用户控件；否则并入 MainWindow——**实现者自选，MainWindow 内嵌亦可，不拆页面文件不违约**）

**Interfaces:**
- Consumes: Task 4-8（FruArgsBuilder.Show / ProcessRunner / ProgressScanner / ResultParser / ScriptPaths / LogRedactor / HostsStore / ICredentialStore / IpmiOptionsStore）
- Produces: 查看流程 UI 行为：地址下拉（HostsStore 记忆）、用户名、密码（凭据读取/保存/删除）、设备号、连接查看、字段表（label/value）、导出报告、打开目录、空状态引导（无地址记忆时提示输入）；IPMI 配置区（ipmitool 路径/用户/密码/端口/启用开关，IpmiOptionsStore 持久化 + 凭据管理器，-NoIpmi 禁用时仅 Redfish 只读）

- [ ] **Step 1: 实现查看页 XAML + code-behind**
  参数卡（地址 ComboBox+记忆、用户、密码 PasswordBox、设备号 NumericUpDown、开始/停止按钮）+ 字段表（hc:DataGrid 只读，DataTrigger 状态色）+ 日志卡 + 状态栏进度。运行态锁参数、停止杀进程树。
  验收命令：`dotnet build` 0 错误；`dotnet test` 全绿。
- [ ] **Step 2: 手动冒烟（无 HDM 也可启动）**
  Run: `dotnet run --project h3c-bios-config/gui/src/H3CFruGui/H3CFruGui.csproj`（或发布后启动 exe）
  Expected: 窗口启动，地址空时显示空状态引导；输入非法地址点"连接"→ 日志显示错误且 progress 到 1.0 不挂起。
- [ ] **Step 3: Commit**
  ```bash
  git add ...
  git commit -m "feat(fru-gui): view page - connect, field table, export report"
  ```

---
### Task 10: 页面 —— 修改页（强确认 + 自动备份 + 提交 + 恢复入口）

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml(.cs)`（TabControl"修改"页）
- Create: `h3c-bios-config/gui/src/H3CFruGui/Views/EditPage.xaml(.cs)`（或并入 MainWindow）

**Interfaces:**
- Consumes: Task 4-9（`FruArgsBuilder.Set`、ResultParser.Written/Writable、ConfirmDialog、ICredentialStore、BackupManager、IpmiOptionsStore）
- Produces: 修改页行为：加载当前值（按 result.writable 渲染可编辑字段，IPMI 模式 12 字段不含 configuration_model / Redfish 仅 asset_tag）、改动明细列表、强确认（输入「确认修改」+ 列出 旧→新）、自动备份（backupFile 传 BackupRoot；IPMI 模式同时传 -BackupDir 镜像）、提交并显示 verify 结果、失败时"从备份恢复"入口（走 Task 11 恢复流程）

- [ ] **Step 1: 实现修改页**
  只读字段绑定（不遍历视觉树，INPC + RelativeSource）；可写字段 32 字节提示；ConfirmDialog 复用模板；运行中锁编辑区；备份文件由 BackupManager 命名；IPMI 模式提交传 `-BackupDir`。
  验收：`dotnet build` 0 错误；`dotnet test` 全绿。
- [ ] **Step 2: 手动冒烟**
  无 HDM 场景：加载失败时日志显示 result.json 错误信息；恢复入口仅在 backupFile 非空时可用。
- [ ] **Step 3: Commit**
  ```bash
  git add ...
  git commit -m "feat(fru-gui): edit page - strong confirm, auto backup, submit, restore entry"
  ```

---
### Task 11: 页面 —— 备份/恢复页 + 凭据管理入口

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml(.cs)`（TabControl"备份/恢复"页）
- Create: `h3c-bios-config/gui/src/H3CFruGui/Views/BackupPage.xaml(.cs)`（或并入 MainWindow）

**Interfaces:**
- Consumes: Task 4-10（BackupManager、FruArgsBuilder.Set（jsonFile=备份路径）、FruArgsBuilder.RestoreImage（镜像）、ICredentialStore、ConfirmDialog）
- Produces: 备份列表（时间/主机/类型，只读 DataGrid，字段 .json / 镜像 .bin）、选择→恢复（字段走 `Set -JsonFile <backup> -Force -Yes`；镜像走 `RestoreImage`，均强确认「确认恢复」+ 跨主机二次校验警示）、无备份空状态引导；凭据管理（保存/删除当前 HDM 密码）

- [ ] **Step 1: 实现备份/恢复页 + 凭据保存/删除**
  恢复：字段备份 = `Set -JsonFile <backup> -Force -Yes`；镜像 = `FruArgsBuilder.RestoreImage(...)`；跨主机校验用 BackupManager.IsSameHost + 弹窗警示；凭据 Write/Delete 调 ICredentialStore。
  验收：`dotnet build` 0 错误；`dotnet test` 全绿。
- [ ] **Step 2: 手动冒烟**：无备份 → 空状态引导；选择备份点恢复 → 强确认弹窗出现。
- [ ] **Step 3: Commit**
  ```bash
  git add ...
  git commit -m "feat(fru-gui): backup/restore page and credential save/delete"
  ```

---
### Task 12: 打磨清单落地

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/Themes/DesignSystem.xaml`、`App.xaml(.cs)`、`MainWindow.xaml(.cs)`

**Interfaces:**
- Consumes: Task 3-11
- Produces: 主题切换（换皮肤+重载 Theme.xaml+重建窗口三步 + 深色颜色键覆盖）、主/危险按钮 `ButtonTextBrush`、内容容器 `BackgroundBrush`、三级语义刷、空状态引导补全、cmdlog 落盘打码

- [ ] **Step 1: 逐项落实 spec 第 10 节打磨清单**（验证：`dotnet build` 0 错误；深色切换 XAML 检查无硬编码颜色）
- [ ] **Step 2: Commit**
  ```bash
  git add ...
  git commit -m "feat(fru-gui): polish - theme switching, semantic brushes, empty states, cmdlog redaction"
  ```

---
### Task 13: 发布打包 pack-gui.ps1 + VERSION + 双 zip

**Files:**
- Create: `h3c-bios-config/gui/pack-gui.ps1`、`h3c-bios-config/gui/VERSION`（内容 `1.0.0`）
- Create: `h3c-bios-config/dist/h3c-fru-gui.zip`、`h3c-bios-config/dist/h3c-fru-gui-v1.0.0.zip`

**Interfaces:**
- Consumes: Task 3-12 工程 + scripts/H3C-FRU.ps1 + H3C-Redfish-Lib.ps1
- Produces: 部署包 `h3c-fru-gui/{H3C-FRU-Gui.exe, scripts/, backups/(运行时建), out/(运行时建)}`；zip 内容一致

- [ ] **Step 1: 写 pack-gui.ps1**
  `dotnet publish src/H3CFruGui/H3CFruGui.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true` → 组包目录（exe + scripts 拷贝）→ `Compress-Archive` 两个 zip（先删旧包）。
- [ ] **Step 2: 运行打包并校验**
  Run: `powershell -NoProfile -ExecutionPolicy Bypass -File pack-gui.ps1`（cwd=h3c-bios-config/gui）
  Expected: 两个 zip 生成、内容一致（`Compare-Object` 包内文件列表）、exe 存在、scripts 两个 ps1 存在。
- [ ] **Step 3: Commit**
  ```bash
  git add h3c-bios-config/gui/pack-gui.ps1 h3c-bios-config/gui/VERSION
  git commit -m "feat(fru-gui): publish script and versioned deploy zips"
  ```

---
### Task 14: 文档同步 + 整体验证 + 交付记录

**Files:**
- Modify: `h3c-bios-config/README.md`（或既有说明文档）、`h3c-bios-config/docs/使用手册-命令版.md`（新增 GUI 章节）
- Create: `h3c-bios-config/docs/superpowers/notes/2026-12-07-h3c-fru-gui.md`（交付记录：关键实现、自动化验证结果、待实机清单）

**Interfaces:**
- Consumes: 全部任务产物
- Produces: 手册、README、交付记录

- [ ] **Step 1: 更新文档**（GUI 用法、契约参数说明、打包方法、部署形态）
- [ ] **Step 2: 整体验证一条命令**
  Run: `dotnet build h3c-bios-config/gui/H3CFruGui.sln -c Release` + `dotnet test ... -c Release` + `powershell -File tests/test-fru-contract.ps1`
  Expected: 全部通过
- [ ] **Step 3: Commit**
  ```bash
  git add ...
  git commit -m "docs(fru-gui): manual, readme, delivery notes"
  ```

---
## 执行说明（Subagent-driven development）

- 每个任务：派新 implementer（general-purpose）实现 → 派新 reviewer（general-purpose）复查，fix loop ≤5 轮 → 通过后进入下一任务。
- 结尾整支复查：派新 reviewer 审查全部改动（重点：契约补丁不破坏既有 CLI、result.json 全路径、打码三处、无硬编码颜色）。
- 实机清单（查看导出/修改/备份/恢复、凭据 P/Invoke、无 UAC、深色对比度、XorcoreBMC 模式）**无法自动化验证**，交付记录如实标注，不得宣称已验证。
