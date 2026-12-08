# 备份命名改 SN 唯一标识 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 备份文件命名从 IP 改为产品 SN 码（唯一标识），恢复跨主机校验从 host 改为 SN，兼容旧 host 命名备份。

**Architecture:** 脚本侧纯增量：字段备份 JSON 新增 `sn` 字段并恢复校验比对 SN（缺失回退 host）；IPMI 镜像命名 `FRU-<SN>-<ts>.bin`（SN 取不到回退 host）。GUI 侧 `BackupManager.FileName/IsSameHost` 适配 SN（新旧命名双解析），修改页备份命名与恢复页校验接线 `_loadedSn`。双层校验：GUI 尽力校验 + 脚本硬拦。

**Tech Stack:** PowerShell 5.1（H3C-FRU.ps1 / H3C-IpmiFru.ps1）+ C# .NET 8 WPF（BackupManager / MainWindow）+ xUnit 单测 + 契约测试（无 Pester，Assert-* 自制）。

**Spec:** `docs/superpowers/specs/2026-12-08-h3c-fru-gui-backup-sn-design.md`

## Global Constraints

- 脚本业务逻辑核心不重写、纯增量；不带新参数行为不变（GUI 契约参数 `-Yes/-OutDir/-BackupFile` 除外）。
- 备份文件内容新增 `sn` 字段；sn 为空回退 host 校验兼容旧备份；不迁移/重命名旧备份物理文件。
- SN 非法字符清洗规则（GUI 与脚本一致）：`[^A-Za-z0-9._-]` → `-`，保留大小写（SN 大小写敏感），空 → `unknown`。
- 备份文件内 `sn` 字段写**原始** SN（不做清洗）；SN 比较一律**大小写敏感**（PowerShell `-cne`，C# `StringComparison.Ordinal`）。
- 版本 VERSION 1.1.1 → 1.1.2；重打双 zip；部署到 `C:\h3c-fru-gui`。
- 提交纪律：只 `git add` 本任务文件（`H3C-FRU.ps1`、`H3C-IpmiFru.ps1`、`BackupManager.cs`、`MainWindow.xaml.cs`、`BackupManagerTests.cs`、`test-fru-contract.ps1`、`test-fru-ipmi.ps1`、`gui/VERSION`、`docs/使用手册-命令版.md`、计划/设计文档）。注意：工作区有并发会话未提交改动（`tests/` 下多个文件、`H3C-IpmiFru.ps1` 未跟踪、`Mock-Redfish-Server.ps1` 已改），不要卷入其它文件。

## Review Focus

- 旧 host 命名备份（字段/镜像，无 `sn`）必须照常列出、同 host 可恢复、异 host 被拒——host 校验语义不变。
- SN 含文件名非法字符（空格/斜杠/冒号）→ GUI 与脚本清洗结果一致，文件名可解析、可读。
- 当前设备 SN 取不到（空）→ 备份仍创建（`sn=""`），恢复回退 host 校验，不硬拦截、不阻断流程。
- 备份被 `-JsonFile` 恢复时 `sn` 必须被跳过（不当作 FRU 字段提交），否则 round-trip 会抛「不是有效的 FRU 字段」。
- SN 比较大小写敏感：「ABC」≠「abc」。
- 跨主机场景（host 相同但 SN 不同，IP 复用）→ 被 SN 校验拒绝。
- 恢复 round-trip 契约测试：若 Set 改的是 SN 字段本身，恢复前备份会被 SN 校验拒绝——契约测试第 6 段改为改 `asset_tag`（SN 不变），保住 round-trip 语义。

---

### Task 1: 脚本侧——字段备份写 `sn` + 恢复校验改 SN

**Files:**
- Modify: `scripts/H3C-FRU.ps1`（备份块约 L429-439；恢复校验约 L330-345；$fru 加载约 L315-318；新增 Get-FruSn 辅助函数）
- Modify: `tests/test-fru-contract.ps1`（第 6 段改 Set 目标字段 + 新增 sn 断言；第 7 段新增 SN 不匹配用例）

**Interfaces:**
- Consumes: `$script:FruFields['product_serial_number'].Path`（lib 提供）、`Get-FruFieldValue`（lib 提供）、`$original`（`New-FruPayload` 输出，Set 分支 L316）。
- Produces: 辅助函数 `Get-FruSn -Fru $fru` → `[string]`（当前设备 product_serial_number 原始值；取不到返回 `''`）。脚本状态 `$script:IpmiSn`（= 当前 SN，供 Task 2 镜像命名）。

- [ ] **Step 1: 更新契约测试（先红）**

`tests/test-fru-contract.ps1` 第 6 段（约 L145-178）：
- Set 目标字段从 `product_serial_number=SUB-SN-C` 改为 `asset_tag=MOCK-ASSET-2`（避免改 SN 导致恢复被 SN 校验拒绝，保住 round-trip）。
- 备份断言新增：`Assert-Equal ([string]$backup.sn) 'MOCK-SN-0' -Msg '备份应含 sn 字段（当前设备 SN）'`。
- `written[0]` 断言同步改 `asset_tag` / `MOCK-ASSET` / `MOCK-ASSET-2`；恢复断言 `written[0].new 'MOCK-ASSET'`。

第 7 段后新增用例（SN 不匹配硬拦）：
```powershell
Start-Mock -AuthMode Basic
$outDirSn = Join-Path $env:TEMP ('fru-sn-out-' + [guid]::NewGuid().ToString('N'))
$snBackup = Join-Path $env:TEMP ('fru-sn-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    # host 一致但 sn 指向另一台设备（IP 复用场景）→ SN 校验拒绝
    [IO.File]::WriteAllText($snBackup, '{"sn":"SN-OTHER","asset_tag_string":"ASSET-X"}', (New-Object System.Text.UTF8Encoding($true)))
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-JsonFile', $snBackup, '-Force', '-Yes', '-OutDir', $outDirSn)
    Assert-Equal $r.ExitCode 1 -Msg "SN 不匹配恢复应 exit 1（输出：$($r.Output)）"
    Assert-Equal ($r.Output -match '禁止跨主机恢复') $true -Msg "SN 不匹配恢复输出应含'禁止跨主机恢复'（输出：$($r.Output)）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirSn -ErrorAction SilentlyContinue
    Remove-Item -Force -LiteralPath $snBackup -ErrorAction SilentlyContinue
}
```
（注意：该用例在修复前 exit 0 → 断言红。）

- [ ] **Step 2: 运行契约测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-contract.ps1`
Expected: FAIL（备份缺 `sn` 字段断言 / SN 不匹配用例未拒绝）。

- [ ] **Step 3: 实现脚本改动**

`scripts/H3C-FRU.ps1`：
1. 在 GUI 契约辅助区新增：
```powershell
# 当前连接设备的 SN（result.fields 的 product_serial_number 同源；取不到返回空串）
function Get-FruSn {
    param($Fru)
    $v = Get-FruFieldValue -Fru $Fru -Path $script:FruFields['product_serial_number'].Path
    if ($null -eq $v) { return '' }
    return ([string]$v).Trim()
}
```
2. Set 分支 `$original` 加载后（约 L316-318 后）设 `$script:IpmiSn = Get-FruSn -Fru $fru`（供 IPMI 镜像命名；无新参数行为不变）。
3. 备份块（约 L436 `$backup['host'] = ...` 前）新增 `$backup['sn'] = Get-FruSn -Fru $fru`。
4. 恢复校验循环（约 L330-345）在 `host` 分支**前**新增 `sn` 分支：
```powershell
if ($p.Name -ieq 'sn') {
    $backupSn = ([string]$p.Value).Trim()
    $curSn = Get-FruSn -Fru $fru
    if (-not [string]::IsNullOrEmpty($backupSn) -and -not [string]::IsNullOrEmpty($curSn) -and ($backupSn -cne $curSn)) {
        throw '备份产品序列号与当前 HDM 不一致，禁止跨主机恢复'
    }
    continue   # sn 不参与字段提交
}
```

- [ ] **Step 4: 运行契约测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-contract.ps1`
Expected: PASS（含新增 sn 断言与 SN 不匹配用例）。

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/scripts/H3C-FRU.ps1 h3c-bios-config/tests/test-fru-contract.ps1
git commit -m "feat(fru): 备份写入 sn 字段，恢复跨主机校验改 SN"
```

---

### Task 2: 脚本侧——IPMI 镜像命名 `FRU-<SN>-<ts>.bin`

**Files:**
- Modify: `scripts/H3C-IpmiFru.ps1`（状态声明约 L18-22；`Reset-IpmiFruSession` 约 L61-63；新增 `Get-IpmiSnPart`；`Backup-IpmiFruImage` 命名约 L250）
- Modify: `tests/test-fru-ipmi.ps1`（第 3-6 段新增命名断言）

**Interfaces:**
- Consumes: `$script:IpmiSn`（Task 1 在 H3C-FRU.ps1 中设置，dot-source 链共享脚本作用域）、`$script:IpmiAddress`。
- Produces: `Get-IpmiSnPart`（无参 → `[string]`：SN 清洗 `[^A-Za-z0-9\.\-_]`→`-`、保留大小写、空回退 `Get-IpmiHostPart`）。

- [ ] **Step 1: 更新 test-fru-ipmi.ps1 命名断言（先红）**

第 3-6 段（`Start-Mock -FruGen Bmc`，约 L107-115 后、首次 `Set-FruInfo` 前）：
```powershell
# ==== 4f. 备份镜像按 SN 命名（非法字符清洗 / 空回退 host）====
$script:IpmiSn = 'MOCK-BMC-SN'
$null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SN-NAME' }
$imgName = [IO.Path]::GetFileName([string]$script:IpmiLastBackup)
Assert-Equal ($imgName -match '^FRU-MOCK-BMC-SN-\d{14}\.bin$') $true -Msg "备份镜像应按 SN 命名（实际：$imgName）"
$script:IpmiSn = 'SN:AB /1'
$null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SN-SANITIZE' }
$imgName2 = [IO.Path]::GetFileName([string]$script:IpmiLastBackup)
Assert-Equal ($imgName2 -match '^FRU-SN-AB--1-\d{14}\.bin$') $true -Msg "SN 非法字符应清洗为 -（实际：$imgName2）"
$script:IpmiSn = ''
$null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SN-FALLBACK' }
$imgName3 = [IO.Path]::GetFileName([string]$script:IpmiLastBackup)
Assert-Equal ($imgName3 -match '^FRU-127\.0\.0\.1-\d{14}\.bin$') $true -Msg "SN 为空应回退 host 命名（实际：$imgName3）"
$script:IpmiSn = $null
```
（修复前 `Get-IpmiSnPart` 不存在 / 命名恒为 host → 断言红。注意 `Set-FruInfo` 值变化才触发备份，三个 product_name 值互不相同。）

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1`
Expected: FAIL（命名断言）。

- [ ] **Step 3: 实现脚本改动**

`scripts/H3C-IpmiFru.ps1`：
1. 状态区新增 `$script:IpmiSn = $null`。
2. `Reset-IpmiFruSession` 内新增 `$script:IpmiSn = $null`。
3. `Get-IpmiHostPart` 后新增（**判空必须在清洗之前**：空格本身会被 `-replace` 替换，若先清洗再判空，`'   '` 会变成 `'---'` 而不回退）：
```powershell
# 备份文件名用的 SN 部分：非法字符清洗同 Get-IpmiHostPart（保留大小写）；SN 取不到或全空白回退主机部分
function Get-IpmiSnPart {
    if ([string]::IsNullOrWhiteSpace([string]$script:IpmiSn)) { return (Get-IpmiHostPart) }
    $sn = ([string]$script:IpmiSn) -replace '[^A-Za-z0-9\.\-_]', '-'
    return $sn
}
```
4. `Backup-IpmiFruImage` L250：`$name = 'FRU-{0}-{1}.bin' -f (Get-IpmiSnPart), (Get-Date -Format 'yyyyMMddHHmmss')`。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/scripts/H3C-IpmiFru.ps1 h3c-bios-config/tests/test-fru-ipmi.ps1
git commit -m "feat(fru): IPMI 镜像备份命名改 FRU-<SN>-<ts>.bin，空回退 host"
```

---

### Task 3: GUI——BackupManager 适配 SN + 页面接线

**Files:**
- Modify: `gui/src/H3CFruGui.Core/BackupManager.cs`（`FileName` / `IsSameHost` / 新增 `TryReadSnField` / 新增 SN 清洗）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs`（新增 `_loadedSn`；`ParseLoadResult` 提取；`Submit_Click` 命名；`RestoreExec_Click` 校验 + 文案）
- Modify: `gui/tests/H3CFruGui.Tests/BackupManagerTests.cs`

**Interfaces:**
- Consumes: `ResultParser` → `FruResult.Fields`（`IReadOnlyList<FruResultField>`，`Key` 为友好键，含 `product_serial_number`）；`FruArgsBuilder.NormalizeHost`。
- Produces: `BackupManager.FileName(string ident, string ts, BackupType)`（ident 为 SN 或规范化 host，内部清洗）；`BackupManager.IsSameHost(string file, string host, string sn)`（sn 可空）。

- [ ] **Step 1: 更新单元测试（先红）**

`BackupManagerTests.cs`：
- `FileName_ContainsHostTimestampAndTypeSuffix` 改为 SN 命名断言：`FileName("SN12345","20261207120000",Field)=="SN12345-20261207120000-backup.json"`；`FileName("SN12345",...,Image)=="FRU-SN12345-20261207120000.bin"`；SN 含非法字符 `"SN:AB 1"` → Field `"SN-AB-1-..."` / Image `"FRU-SN-AB-1-..."`；空 → `"unknown-..."` / `"FRU-unknown-..."`。
- 新增 `List_ParsesSnNamedBackups`：写 `FRU-SN12345-20261207120000.bin` 与 `SN12345-20261207120000-backup.json`（内容含 `sn` 字段），断言 `Host=="SN12345"`、Type 正确。
- 新增 `IsSameHost_FieldBackup_UsesSnField`：备份内容 `{"sn":"SN12345","host":"10.1.1.1"}`，`IsSameHost(file,"10.1.1.1","SN12345")` true；sn 不同 → false。
- 新增 `IsSameHost_FieldBackup_NoSn_FallsBackToHost`：备份 `{"host":"10.1.1.1"}`，sn 传空 → 按 host 判定。
- 新增 `IsSameHost_Image_SnOrHostPrefix`：`FRU-SN12345-...bin` 对 sn=SN12345 true、对 sn 其它 false 但 host 匹配时（旧命名）也 true。
- 保留旧用例的 List / 损坏 JSON 跳过行为不变（旧命名继续可解析）。

- [ ] **Step 2: 运行确认失败**

Run: `dotnet test`（cwd `gui/`）
Expected: FAIL（`FileName`/`IsSameHost` 签名与行为不符）。

- [ ] **Step 3: 实现 BackupManager 改动**

`BackupManager.cs`：
1. 新增 SN 清洗（复用 `InvalidHostCharsRegex`，保留大小写）：
```csharp
private static string SnPart(string ident)
{
    var s = InvalidHostCharsRegex.Replace(ident ?? "", "-");
    return string.IsNullOrEmpty(s) ? "unknown" : s;
}
```
2. `FileName`：`Field → $"{SnPart(ident)}-{ts}-backup.json"`；`Image → $"FRU-{SnPart(ident)}-{ts}.bin"`（不再走 `ImageHostPart`）。
3. 新增 `TryReadSnField`（镜像 `TryReadHostField` 实现，读 `sn` 属性）。
4. `IsSameHost(string file, string host, string sn)`：
   - Field：读文件 `sn` 字段；备份 sn 非空**且**当前 sn 非空 → `string.Equals(backupSn, sn, StringComparison.Ordinal)`；否则回退现有 host 字段比对。
   - Image：`parsed.Host` 与 `SnPart(sn)`（sn 非空时）Ordinal 比对 **或** 与 `ImageHostPart(host)` 比对（旧 host 命名兼容）。

- [ ] **Step 4: 接线 MainWindow.xaml.cs**

1. 新增字段 `private string _loadedSn = "";`（注释：加载当前值时的设备 SN，提交/恢复校验用）。
2. `ParseLoadResult`：`_loadedSn = result.Fields.FirstOrDefault(f => f.Key == "product_serial_number")?.Value ?? "";`
3. `Submit_Click`（约 L490-492）：`var ident = string.IsNullOrEmpty(_loadedSn) ? FruArgsBuilder.NormalizeHost(host) : _loadedSn;` 备份文件名用 `_backupManager.FileName(ident, ts, BackupType.Field)`。
4. `RestoreExec_Click`（约 L633-642）：`var sn = FruArgsBuilder.NormalizeHost(host) == _loadedHost ? _loadedSn : "";`（防 _loadedSn 张冠李戴）；`IsSameHost(entry.Path, host, sn)`；拒绝文案改为中性：「备份归属标识 {entry.Host} 与当前连接的 HDM {host} 不一致。跨主机恢复会把 A 机的 FRU 身份字段写入 B 机，已禁止执行。」

- [ ] **Step 5: 运行确认通过**

Run: `dotnet build`（0 错误）→ `dotnet test`（全绿）——cwd `gui/`

- [ ] **Step 6: Commit**

```bash
git add h3c-bios-config/gui/src/H3CFruGui.Core/BackupManager.cs h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs h3c-bios-config/gui/tests/H3CFruGui.Tests/BackupManagerTests.cs
git commit -m "feat(fru-gui): 备份命名与跨主机校验改 SN，兼容旧 host 命名"
```

---

### Task 4: 版本 / 文档 / 打包 / 部署 / 整体验证

**Files:**
- Modify: `gui/VERSION`（1.1.1 → 1.1.2）
- Modify: `docs/使用手册-命令版.md`（备份命名 / 恢复校验说明）
- 产物：`dist/h3c-fru-gui.zip`、`dist/h3c-fru-gui-v1.1.2.zip`；部署 `C:\h3c-fru-gui`

**Interfaces:**
- Consumes: Task 1-3 全部改动；`gui/pack-gui.ps1`。

- [ ] **Step 1: 版本与文档**

`gui/VERSION` → `1.1.2`。`docs/使用手册-命令版.md`：
- ⑤ `-BackupFile` 行（约 L304）：「含 `host` 字段」→「含 `host` 与 `sn` 字段（`sn` 为产品序列号，恢复跨主机校验基于它）」。
- 中科可控备份/镜像恢复示例（约 L213-214）：`FRU-10.0.0.12-...` → `FRU-<SN>-<时间戳>.bin`，附注「备份以产品 SN 命名（唯一标识），非法字符清洗为 `-`；旧 IP 命名备份仍可恢复」。
- GUI 章节备份/恢复行（约 L280-281）：备份命名改为 SN；跨主机校验基于 SN（旧备份回退 host）。

- [ ] **Step 2: 全量自动化验证**

Run（cwd `h3c-bios-config`）：
- `dotnet build`（gui/）→ 0 错误
- `dotnet test`（gui/）→ 全绿
- `tests/test-fru-contract.ps1` → PASS
- `tests/test-fru-ipmi.ps1` → PASS
- 回归：`tests/test-session-cache-script.ps1` → PASS（端口空闲则全绿）
Expected: 全部通过。

- [ ] **Step 3: 打包**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File gui/pack-gui.ps1`（读 VERSION=1.1.2；先确认 H3C-FRU-Gui.exe 未占用）
Expected: 双 zip 内容一致、必备文件齐全、VERSION 1.1.2。

- [ ] **Step 4: 部署到 C:\h3c-fru-gui**

解压 `dist/h3c-fru-gui.zip` 覆盖部署目录（先备份旧目录为 `C:\h3c-fru-gui.bak-<ts>`）。验证 `H3C-FRU-Gui.exe` 与 `scripts\` 5 个 ps1 就位。实机项（连接真机修改/恢复、跨主机被拒、IPMI 镜像命名）如实标注为「待实机验证」。

- [ ] **Step 5: Commit**

```bash
git add h3c-bios-config/gui/VERSION h3c-bios-config/docs/使用手册-命令版.md
git commit -m "chore: v1.1.2 备份命名改 SN，文档同步"
```

- [ ] **Step 6: 整体复查 + 交付记录**

整支复查（新 reviewer）：脚本/GUI 改动与设计一致、契约测试覆盖 Review Focus 六条、无回归。交付记录写 `docs/superpowers/notes/2026-12-08-h3c-fru-gui-backup-sn.md`（含：SN 命名规则、兼容旧备份说明、行为边界——若用户改了 SN 后再恢复备份会被拒、实机验证项待办）。
