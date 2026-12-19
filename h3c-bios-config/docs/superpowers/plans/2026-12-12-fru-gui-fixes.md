# 2026-12-12 FRU GUI 七项问题修复 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 修复 H3C-FRU-Gui 的 6 个已确认问题（问题 1/2/3/4/5/7），保持脚本 CLI 契约与既有行为不变，发布 1.14.0 双 zip。

**Architecture:** 可单测的逻辑下沉到 `H3CFruGui.Core`（host 列表归一化、字段行剩余字节模型），WPF 层只做绑定与流程编排；问题 4/5 为对话框与入口流程的局部重构；问题 3 的脚本侧改动已在工作树中，随本批次验证发布。

**Tech Stack:** .NET 8 WPF（HandyControl）、xUnit、PowerShell 5.1、Pester 风格自建断言脚本（`tests/*.ps1`）。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-12-fru-gui-fixes-design.md`

## Global Constraints

- 版本：`gui/VERSION` 本次发布 `1.14.0`（工作树现有未提交的 `1.13.4` 不单独提交，由 Task 6 直接改为 `1.14.0`）。
- XAML **禁止硬编码颜色**，只用 `{DynamicResource ...}`（`gui/.trae/rules/handycontrol-design-system.md`）。
- 不改脚本对外 CLI 契约：`-Base/-IpmiTool/-Yes/-JsonFile` 等参数名、类型、顺序、默认值一律不动。
- 问题 6（备份 tab 切换后消失）本次不修、不改相关代码。
- 不引入新 NuGet 依赖；不触碰真实 BMC 写入；所有写入验证走 mock/离线。
- PowerShell 保持 5.1 兼容（不用 `??`、三元、`-Parallel`）。
- 只暂存 `h3c-bios-config/` 内本任务涉及的文件；仓库其他工程的未提交改动不得进入提交。
- 工作树既有未提交改动按归属随任务提交：`MainWindow.xaml.cs` 的「设置本机IP 回填」随 Task 1；`scripts/H3C-FRU.ps1`、`tests/test-fru-ipmi.ps1`、`tests/test-multibrand-fru.ps1` 随 Task 3。
- 任务自建临时产物（`%TEMP%` 解压目录、UIA 截图）收尾列清单，经确认后删除；不得删除 `gui/.trae/tmp-uia/` 内既有用户文件。

## Review Focus

- `NormalizeHost` 只去 scheme/尾斜杠/小写：包含空格、路径、端口的输入不得被截断或改写（`https://10.0.0.10/` → `10.0.0.10`；`10.0.0.10:8443` 原样保留）。
- IPMI 通道 63 字节边界：63 个 ASCII 可提交、64 个被拦截；含中文即使字节数 ≤63 也必须拦截并显示「含非 ASCII 字符」。
- 只读行的剩余字节列显示「—」，且不得因该行 `NewValue` 与旧值不同而参与提交门禁。
- 恢复入口：从修改页「从备份恢复」直接确认时，跨主机硬拦截必须先于确认对话框执行，任何路径都不得绕过。
- 简化后的确认对话框：点「取消」绝不执行动作；确认按钮文本来自调用点（确认修改/确认恢复/确认清除）。
- 窗口居中：`dpi==0`（GetDpiForWindow 失败）时仍由 `CenterScreen` 居中，窗口不得回到 (0,0)。

---

### Task 1: 扫描回填去 scheme + 窗口启动居中（问题 1、7）

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui.Core/FruArgsBuilder.cs`（`NormalizeHost` 之后新增方法）
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`（`LoadHostsAndIpmi` L126-137、`RememberHost` L210-216、`ScanBmc_Click` L479-512）
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml`（根 `hc:Window` 属性区 L1-10）
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs`

**Interfaces:**
- Produces: `public static IReadOnlyList<string> FruArgsBuilder.NormalizeHosts(IEnumerable<string> hosts)` — 逐项 `Trim()` + `NormalizeHost`，丢弃空串，按 `OrdinalIgnoreCase` 去重并保持首次出现顺序。

- [ ] **Step 1: 写失败测试**

在 `FruArgsBuilderTests` 末尾添加：

```csharp
[Fact]
public void NormalizeHosts_TrimsStripsSchemeAndDropsEmpty()
{
    var r = FruArgsBuilder.NormalizeHosts(new[] { " https://10.0.0.10/ ", "HTTP://Server2/", "   ", "" });
    Assert.Equal(new[] { "10.0.0.10", "server2" }, r);
}

[Fact]
public void NormalizeHosts_DedupesCaseInsensitivePreservingOrder()
{
    var r = FruArgsBuilder.NormalizeHosts(new[] { "10.0.0.10", "https://SERVER2", "10.0.0.10", "server2/" });
    Assert.Equal(new[] { "10.0.0.10", "server2" }, r);
}
```

- [ ] **Step 2: 运行确认失败**

Run: `dotnet test gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj --filter "FullyQualifiedName~NormalizeHosts"`
Expected: 编译失败（`NormalizeHosts` 不存在）。

- [ ] **Step 3: 实现 `NormalizeHosts`**

在 `NormalizeHost` 后加入（`HashSet<string>` + `List<string>`，见 Interfaces 语义）；不得修改 `NormalizeHost` 本身。

- [ ] **Step 4: 运行确认通过**

Run: 同 Step 2
Expected: 2 passed。

- [ ] **Step 5: GUI 三处收口**

- `LoadHostsAndIpmi`：`HostBox.ItemsSource = FruArgsBuilder.NormalizeHosts(_hostsStore.Load());`
- `RememberHost`：方法体首行改为 `host = FruArgsBuilder.NormalizeHost(host ?? "");`，随后 `if (string.IsNullOrEmpty(host)) return;`（原判空逻辑合并，后续不变）。
- `ScanBmc_Click` 选中分支改为：

```csharp
var picked = FruArgsBuilder.NormalizeHost(dlg.SelectedBase);
RememberHost(picked);
HostBox.Text = picked;
UserBox.Text = dlg.SelectedUser;
if (!string.IsNullOrEmpty(dlg.ScanPassword)) { PassBox.Password = dlg.ScanPassword; }
else if (_credentials.Read(CredTarget(picked)) == null)
{
    PassBox.Password = "";
    Growl.Warning("已填充地址与账号；该主机未保存密码，请手动输入。");
}
```

- [ ] **Step 6: 窗口启动居中**

`MainWindow.xaml` 根 `hc:Window` 增加 `WindowStartupLocation="CenterScreen"`（与 `Width`/`Height` 同区）。`FitToScreen` 不改。

- [ ] **Step 7: 构建**

Run: `dotnet build gui\src\H3CFruGui\H3CFruGui.csproj -c Release`
Expected: 0 警告 0 错误。

- [ ] **Step 8: GUI 冒烟（窗口居中 + 记忆列表归一化）**

1. 启动 `gui\src\H3CFruGui\bin\Release\net8.0-windows\win-x64\H3C-FRU-Gui.exe`，用 `user32!GetWindowRect`（PowerShell `Add-Type`）读取窗口矩形与 `System.Windows.Forms.Screen.PrimaryScreen.WorkingArea`。
2. Expected：`Left != 0` 且 `Top != 0`，窗口中心与工作区中心偏差 ≤ 40px（DPI 换算误差内）；截图保存 `gui\.trae\tmp-uia\20261212-T1-center.png` 并人工查看确认。
3. 关闭程序；向 `%AppData%\H3CFruGui\hosts.json` 写入 `["https://10.0.0.10/","HTTP://Server2/"]` 后重启，展开地址下拉框截图，Expected：两项显示为 `10.0.0.10`、`server2`（无 scheme/尾斜杠）。
4. 关闭程序并恢复 `hosts.json` 原内容（若原本不存在则删除该文件）。

- [ ] **Step 9: 提交**

```powershell
git add gui/src/H3CFruGui.Core/FruArgsBuilder.cs gui/src/H3CFruGui/MainWindow.xaml.cs gui/src/H3CFruGui/MainWindow.xaml gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs
git commit -m "fix(fru-gui): 扫描回填与记忆地址统一去 scheme，窗口启动居中"
```

（提交说明 body 按项目规范补原因/改动/影响。）

---

### Task 2: 剩余字节逐行显示（问题 2）

**Files:**
- Create: `h3c-bios-config/gui/src/H3CFruGui.Core/FieldRow.cs`
- Test: `h3c-bios-config/gui/tests/H3CFruGui.Tests/FieldRowTests.cs`
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`（删除 L1060-1096 私有 `FieldRow`；`RenderFields` L882-902；`RefreshEditState` L910-929；`Submit_Click` L584-593；删除 L93-94 `MaxFieldBytes`）
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml`（`EditGrid` 列 L202-237；字段编辑卡头 L187）

**Interfaces:**
- Produces: `H3CFruGui.Core.FieldRow : INotifyPropertyChanged`
  - 构造：`FieldRow(string key, string label, string value, bool isEditable, string mode)`
  - 只读属性：`Key/Label/OldValue`，`IsEditable`，`IsReadOnly => !IsEditable`，`ByteLimit`（`mode == "Ipmi"` 大小写不敏感 → 63，否则 32），`AsciiOnly`（同条件）
  - `NewValue`（setter 变更时通知 `NewValue/HasChange/RemainingBytes/HasNonAscii/IsValueInvalid/RemainingText/RemainingState`）
  - `HasChange`，`RemainingBytes => ByteLimit - Encoding.UTF8.GetByteCount(NewValue ?? "")`，`HasNonAscii`（`AsciiOnly` 且存在 `<0x20` 或 `>0x7E` 的字符），`IsValueInvalid => IsEditable && (HasNonAscii || RemainingBytes < 0)`
  - `RemainingText`：只读 → `—`；`HasNonAscii` → `含非 ASCII 字符`；`RemainingBytes < 0` → `已超 {-RemainingBytes} 字节`；否则 `还可写 {RemainingBytes} 字节`
  - `RemainingState`：只读 → `None`；非法 → `Error`；否则 `Ok`

- [ ] **Step 1: 写失败测试**

新建 `FieldRowTests.cs`，覆盖：Ipmi 模式 `ByteLimit=63/AsciiOnly=true`；`RedfishBmc/Web/RedfishOem` `ByteLimit=32/AsciiOnly=false`；63 个 `A` → `RemainingBytes=0`/`Ok`/`还可写 0 字节`；64 个 → `-1`/`Error`/`已超 1 字节`；32 个 `A` 通过、33 个被拒；10 个汉字（30 字节）Ipmi 下 `HasNonAscii=true`/`Error`/`含非 ASCII 字符`；Ipmi 下制表符判定非法；只读行 `RemainingText="—"`/`RemainingState="None"`；`NewValue` 变更触发 `RemainingBytes` 与 `RemainingText` 的 `PropertyChanged`。

- [ ] **Step 2: 运行确认失败**

Run: `dotnet test gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj --filter "FullyQualifiedName~FieldRowTests"`
Expected: 编译失败（`H3CFruGui.Core.FieldRow` 不存在）。

- [ ] **Step 3: 创建 `FieldRow.cs`**

按 Interfaces 实现（`using System.ComponentModel; using System.Text;`；集合/字符串比较用 `StringComparison.Ordinal`）。

- [ ] **Step 4: 运行确认通过**

Run: 同 Step 2
Expected: 全部 passed。

- [ ] **Step 5: MainWindow 接线**

- 删除私有 `FieldRow` 类（`// ---------------- 修改页行模型 ----------------` 段内仅保留 `ChangeItem`），保留 `using H3CFruGui.Core;` 解析到 Core 类型。
- `RenderFields`：`new FieldRow(f.Key, f.Label, f.Value, writable.Contains(f.Key), result.Mode)`。
- `RefreshEditState`：`_overlong = _editRows.Where(r => r.HasChange && r.IsValueInvalid).Select(...).ToList();`
  - 提示文案：`"以下字段值超出写入通道限制（IPMI 仅 ASCII 且 ≤63 字节，其余 ≤32 字节），提交将被拒绝：" + string.Join("、", _overlong.Select(d => d.Label))`
- `Submit_Click`：超限提示改为 `"存在超出写入通道限制的字段值，无法提交（详见字段编辑区提示）。"`
- 删除 `MaxFieldBytes` 常量（确认无其他引用）。

- [ ] **Step 6: XAML 新增列与文案**

在「新值」列与「状态」列之间新增：

```xml
<DataGridTemplateColumn Width="1*">
  <DataGridTemplateColumn.Header>
    <TextBlock Text="剩余字节" ToolTip="一个汉字按 3 字节计；IPMI 通道仅支持 ASCII、上限 63 字节"/>
  </DataGridTemplateColumn.Header>
  <DataGridTemplateColumn.CellTemplate>
    <DataTemplate>
      <TextBlock Text="{Binding RemainingText}" VerticalAlignment="Center" Margin="{StaticResource Spacing.XS}">
        <TextBlock.Style>
          <Style TargetType="TextBlock">
            <Setter Property="Foreground" Value="{DynamicResource ThirdlyTextBrush}"/>
            <Style.Triggers>
              <DataTrigger Binding="{Binding RemainingState}" Value="Ok">
                <Setter Property="Foreground" Value="{DynamicResource PrimaryTextBrush}"/>
              </DataTrigger>
              <DataTrigger Binding="{Binding RemainingState}" Value="Error">
                <Setter Property="Foreground" Value="{DynamicResource DangerBrush}"/>
              </DataTrigger>
            </Style.Triggers>
          </Style>
        </TextBlock.Style>
      </TextBlock>
    </DataTemplate>
  </DataGridTemplateColumn.CellTemplate>
</DataGridTemplateColumn>
```

字段编辑卡头改为：`字段编辑（剩余容量逐行显示：普通通道每字段最多 32 字节；IPMI 通道最多 63 字节且仅支持 ASCII）`。

- [ ] **Step 7: 构建**

Run: `dotnet build gui\src\H3CFruGui\H3CFruGui.csproj -c Release`
Expected: 0 警告 0 错误。

- [ ] **Step 8: GUI 冒烟**

启动 Release exe → 切到「修改」页（UIA `SelectionItemPattern` 或截图前手动），截图 `gui\.trae\tmp-uia\20261212-T2-grid.png`，Expected：表头出现「剩余字节」、卡头为新文案；无硬编码颜色（`Grep` XAML 新增段无 `#`/`Red`/`Green` 等字面量）。逐行数值行为由 Step 1 单测覆盖。

- [ ] **Step 9: 提交**

```powershell
git add gui/src/H3CFruGui.Core/FieldRow.cs gui/tests/H3CFruGui.Tests/FieldRowTests.cs gui/src/H3CFruGui/MainWindow.xaml.cs gui/src/H3CFruGui/MainWindow.xaml
git commit -m "feat(fru-gui): 修改页逐行显示剩余可写字节并按通道校验"
```

---

### Task 3: 字段状态「可改」+ 脚本自动启用 IPMI 用例（问题 3）

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml`（状态列 DataTrigger L226）
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`（`RenderFields` 仅资产标签提示 L893-896）
- Modify: `h3c-bios-config/tests/test-fru-ipmi.ps1`（末尾新增 OEM 可写键断言与覆盖说明第 10 项）
- 随包验证（工作树既有改动，不新增实现）：`scripts/H3C-FRU.ps1`、`tests/test-multibrand-fru.ps1`

**Interfaces:**
- Consumes: `Get-FruWritableKeys`（`scripts/H3C-Redfish-Lib.ps1` L2822）在 `FruWriteMode='Ipmi'` 时返回 12 键（不含 `configuration_model`）。
- Produces: 无新增代码接口；GUI 状态列文案 `可改`。

- [ ] **Step 1: 补脚本用例（先写断言）**

在 `tests/test-fru-ipmi.ps1` 的 `Write-Output 'ALL TESTS PASSED: test-fru-ipmi.ps1'` 之前加入，并把文件头覆盖清单补到第 10 项：

```powershell
# ==== 9. RedfishOem + Ipmi 写入通道 → writable 12 字段（不含 configuration_model）====
$savedWriteMode = $script:FruWriteMode
$savedAuthMode = $script:FruAuthMode
try {
    $script:FruWriteMode = 'Ipmi'
    $script:FruAuthMode = 'RedfishOem'
    $keys = @(Get-FruWritableKeys)
    Assert-Equal $keys.Count 12 -Msg "RedfishOem + Ipmi writable 应为 12 键（实际：$($keys.Count)）"
    Assert-Equal ($keys -contains 'configuration_model') $false -Msg 'Ipmi 通道 writable 不应含 configuration_model'
} finally {
    $script:FruWriteMode = $savedWriteMode
    $script:FruAuthMode = $savedAuthMode
}
```

- [ ] **Step 2: 运行脚本用例**

Run:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-fru-ipmi.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-multibrand-fru.ps1
```
Expected: 两个脚本均以 `ALL TESTS PASSED` 结束、退出码 0（含 7g Standard 自动 IPMI 用例与本次新增 OEM 断言）。

- [ ] **Step 3: GUI 文案**

- `MainWindow.xaml` L226：`Value="可编辑"` → `Value="可改"`。
- `RenderFields` 提示改为：`"当前仅资产标签可改：请确认设备已开启 IPMI over LAN、账号具备 IPMI 权限，并已指定 ipmitool（脚本会按能力自动启用 IPMI 写入通道）。"`

- [ ] **Step 4: 构建**

Run: `dotnet build gui\src\H3CFruGui\H3CFruGui.csproj -c Release`
Expected: 0 警告 0 错误。

- [ ] **Step 5: GUI 冒烟**

启动 exe → 「修改」页用 mock 数据或既有截图方式确认状态列文本为「可改」；截图 `gui\.trae\tmp-uia\20261212-T3-status.png`。若无法在无设备环境加载字段，则在交付记录标注「文案由 XAML 静态检查 + 现场验收覆盖」。

- [ ] **Step 6: 提交**

```powershell
git add gui/src/H3CFruGui/MainWindow.xaml gui/src/H3CFruGui/MainWindow.xaml.cs tests/test-fru-ipmi.ps1 scripts/H3C-FRU.ps1 tests/test-multibrand-fru.ps1
git commit -m "fix(fru-gui): 状态列改为「可改」，标准/OEM 品牌自动启用 IPMI 写入"
```

---

### Task 4: 简化二次确认（问题 4）

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/ConfirmDialog.xaml`
- Modify: `h3c-bios-config/gui/src/H3CFruGui/ConfirmDialog.xaml.cs`
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`（仅注释：`ClearSession_Click` L521、`Submit_Click` L584、`RestoreExec_Click` L760 中「输入确认词」描述）

**Interfaces:**
- `public static bool ConfirmDialog.Show(string prompt, string confirmText)` 签名不变；返回 `true` 表示用户点了确认按钮。
- 对话框只含：提示文本 + 取消按钮 + 确认按钮（按钮文本 = `confirmText`）。

- [ ] **Step 1: 改 XAML**

删除 `RequiredText`、`InputBox`；按钮区保留「取消」，确认按钮命名 `x:Name="OkBtn"`、`Content="确认"`（运行时由代码改成 `confirmText`）、样式 `ButtonDanger` 不变；窗口 `Title` 改为 `操作确认`。

- [ ] **Step 2: 改代码隐藏**

```csharp
public partial class ConfirmDialog : HandyControl.Controls.Window
{
    public bool Confirmed { get; private set; }

    private ConfirmDialog(string prompt, string confirmText)
    {
        InitializeComponent();
        PromptText.Text = prompt;
        OkBtn.Content = confirmText;
    }

    public static bool Show(string prompt, string confirmText)
    {
        var dlg = new ConfirmDialog(prompt, confirmText) { Owner = Application.Current.MainWindow };
        dlg.ShowDialog();
        return dlg.Confirmed;
    }

    private void Ok_Click(object sender, RoutedEventArgs e) { Confirmed = true; Close(); }
    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();
}
```

删除 `_required`、`RequiredText`、`InfoElement` 占位等残留；类注释改为「两键确认」。

- [ ] **Step 3: 更新调用点注释**

三处 XML 注释去掉「输入「确认XX」」表述，改为「两键确认（确认按钮文本：确认XX）」。调用代码（`ConfirmDialog.Show(prompt, "确认修改/恢复/清除")`）不改。

- [ ] **Step 4: 构建 + 静态检查**

Run: `dotnet build gui\src\H3CFruGui\H3CFruGui.csproj -c Release`
Expected: 0 警告 0 错误。
Run: `Grep Confirmed|_required|RequiredText|InputBox gui\src\H3CFruGui\ConfirmDialog.xaml*`
Expected: 无 `_required`/`RequiredText`/`InputBox` 残留。

- [ ] **Step 5: GUI 冒烟**

启动 exe → 点「清除登录状态」→ 截图 `gui\.trae\tmp-uia\20261212-T4-confirm.png`，Expected：对话框无输入框，仅「取消」与「确认清除」两键；点「取消」后无任务启动（状态栏仍为「待命」、日志无新增 `H3C-SessionCache.ps1` 行）。

- [ ] **Step 6: 提交**

```powershell
git add gui/src/H3CFruGui/ConfirmDialog.xaml gui/src/H3CFruGui/ConfirmDialog.xaml.cs gui/src/H3CFruGui/MainWindow.xaml.cs
git commit -m "refactor(fru-gui): 二次确认简化为取消/确认两键"
```

---

### Task 5: 「从备份恢复」直接弹确认（问题 5）

**Files:**
- Modify: `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`（`RestoreEntry_Click` L693-712、`RestoreExec_Click` L759-813）

**Interfaces:**
- Produces: `private void ExecuteRestore(BackupEntry entry)` — 从 `RestoreExec_Click` 抽出的恢复执行核心（连接收集 → 跨主机硬校验 → 镜像需 IPMI → `ConfirmDialog.Show` → 组参 → 重置恢复区 → `RunTask`）。
- `RestoreExec_Click` 与 `RestoreEntry_Click` 均只调用该核心，不得复制其内部逻辑。

- [ ] **Step 1: 抽出 `ExecuteRestore`**

把 `RestoreExec_Click` 中「`TryCollectConnection` 之后到 `RunTask`」的整段搬入 `private void ExecuteRestore(BackupEntry entry)`，参数 `host/user/pass/ipmi/deviceId` 在方法内获取；其余逻辑逐字保留（含跨主机 `MessageBox` 硬拦截、镜像 IPMI 校验、确认框、`RestoreStatus` 重置、milestones 选择）。

- [ ] **Step 2: 改两个入口**

```csharp
private void RestoreExec_Click(object sender, RoutedEventArgs e)
{
    if (_selectedBackup is not { } entry) { Growl.Warning("请先在列表中选择一个备份。"); return; }
    ExecuteRestore(entry);
}

private void RestoreEntry_Click(object sender, RoutedEventArgs e)
{
    if (string.IsNullOrEmpty(_lastBackupFile))
    {
        Growl.Warning("当前没有可用的备份文件（提交成功或未产生备份时无恢复入口）。");
        return;
    }
    TabMain.SelectedIndex = 2;
    var entry = _backupManager.List()
        .FirstOrDefault(b => string.Equals(b.Path, _lastBackupFile, StringComparison.OrdinalIgnoreCase));
    if (entry is null)
    {
        Growl.Info($"备份文件 {Path.GetFileName(_lastBackupFile)} 不在当前列表（可能已被移动 / 删除），可点「刷新列表」。");
        return;
    }
    BackupGrid.SelectedItem = entry;
    BackupGrid.ScrollIntoView(entry);
    ExecuteRestore(entry);   // 确认框只在 ExecuteRestore 内弹一次
}
```

删除原 `RestoreEntry_Click` 的 `Growl.Info("…确认无误后点「恢复」")` 提示。

- [ ] **Step 3: 构建**

Run: `dotnet build gui\src\H3CFruGui\H3CFruGui.csproj -c Release`
Expected: 0 警告 0 错误。

- [ ] **Step 4: 静态检查**

Run: `Grep -n "ExecuteRestore|ConfirmDialog.Show" gui\src\H3CFruGui\MainWindow.xaml.cs`
Expected：`ExecuteRestore` 定义 1 处、调用 2 处；`ConfirmDialog.Show` 在恢复路径仅 `ExecuteRestore` 内 1 处。

- [ ] **Step 5: GUI 冒烟**

若本机存在可用备份（`backups\` 非空且与当前地址一致）：修改页点「从备份恢复」→ 截图，Expected：立即切到备份/恢复页并弹出恢复确认框（无「请点恢复」提示）；点「取消」后无任务启动。
无可用备份时：按钮为禁用态属预期，交付记录标注现场验收项。

- [ ] **Step 6: 提交**

```powershell
git add gui/src/H3CFruGui/MainWindow.xaml.cs
git commit -m "fix(fru-gui): 从备份恢复入口直接弹出恢复确认"
```

---

### Task 6: 整支复查 + 文档 + 打包 1.14.0

**Files:**
- Modify: `h3c-bios-config/gui/VERSION`（`1.13.4` → `1.14.0`，无行尾换行）
- Modify: `h3c-bios-config/docs/使用手册-命令版.md`（第八节 GUI 行为与版本）
- Create: `h3c-bios-config/docs/superpowers/notes/2026-12-12-fru-gui-fixes.md`
- Create: `h3c-bios-config/dist/h3c-fru-gui.zip`、`dist/h3c-fru-gui-v1.14.0.zip`

**Interfaces:**
- Consumes: Task 1-5 的全部提交。
- Produces: 发布包（含最新 `scripts/`），交付记录。

- [ ] **Step 1: 整支复查**

新 reviewer 对照 spec 检查全部 diff：6 项修复齐备、问题 6 未动、CLI 契约未变、XAML 无硬编码颜色、无用户文件删除；复查意见修复后重跑 Task 1/2 的定向测试与 Release 构建。

- [ ] **Step 2: 更新文档**

`docs/使用手册-命令版.md` 第八节按实际行为更新：
- ②「修改」页：状态列显示「可改/只读」；新增「剩余字节」列（普通通道 ≤32 字节、IPMI ≤63 字节且仅 ASCII，逐行提示）。
- ②「备份/恢复」：修改页「从备份恢复」直接切页并弹恢复确认。
- ④ 打包：把「当前 1.7.0」改为「当前 1.14.0」。
- ⑥ 清除登录状态：去掉「输入确认词」，改为「取消/确认清除」两键确认。
- 确认相关措辞统一为「两键确认」，不描述手输确认词。

- [ ] **Step 3: 版本与打包**

```powershell
Set-Content -LiteralPath gui\VERSION -Value '1.14.0' -NoNewline -Encoding ASCII
powershell -NoProfile -ExecutionPolicy Bypass -File gui\pack-gui.ps1
```
Expected：`dist\h3c-fru-gui.zip` 与 `dist\h3c-fru-gui-v1.14.0.zip` 均生成，脚本内断言（两包条目一致、必备文件齐全）通过。

- [ ] **Step 4: 包内校验**

解压到 `%TEMP%\fru-gui-1.14.0-verify`：
- `VERSION` 内容为 `1.14.0`；
- `scripts\H3C-FRU.ps1` 含 `$assetOnlyFru` 与 `RedfishStandard`；
- `scripts\H3C-Redfish-Lib.ps1` 含 `Get-NormalizedHost`（scheme 归一）；
- `H3C-FRU-Gui.exe` 的 LastWriteTime 为本次构建时间。
完成后删除该临时目录。

- [ ] **Step 5: 交付记录**

写 `docs/superpowers/notes/2026-12-12-fru-gui-fixes.md`：6 项修复、问题 6 未修原因、验证结果（单测/脚本用例/打包校验）、GUI 冒烟已覆盖项与待现场确认项、包与版本信息、临时产物清单。

- [ ] **Step 6: 清理临时产物**

列出本任务新建的 `gui\.trae\tmp-uia\20261212-*.png` 与 `%TEMP%` 临时目录，向用户确认后删除；`gui\.trae\tmp-uia\01-initial.png`、`02-after-modify.png` 为既有文件，不删除。

- [ ] **Step 7: 提交**

```powershell
git add gui/VERSION docs/使用手册-命令版.md docs/superpowers/notes/2026-12-12-fru-gui-fixes.md
git commit -m "chore(fru-gui): 发布 1.14.0 并更新手册"
```
