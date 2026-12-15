# 记住登录信息（IP / 账号 / 密码）设计

日期：2026-12-15
涉及工程：
- `shared/gui/ServerTools.Gui.Core`（共享基类，纯 .NET）
- `shared/gui/ServerTools.Gui.Wpf`（共享连接面板）
- `h3c-bios-config/gui/src/H3CFruGui`（FRU 工具）
- `h3c-bios-config/gui/src/H3CConfigGui`（BIOS 配置工具）
- `aoto-dev-ops/gui/src/AotoDevOpsGui`（批量装机工具）

## 一、现状与问题

三个 GUI 已经做过共享抽象（`ServerTools.Gui.Core` / `ServerTools.Gui.Wpf`），但登录记忆链路是断的：

1. **「保存凭据」复选框是空功能。**
   `shared/gui/ServerTools.Gui.Core/CredentialStore.cs` 只有 `MemoryCredentialStore`（进程内字典），
   注释里写的「真实实现将基于 Windows Credential Manager」从未落地。
   FRU 登录页 `LoginWindow.xaml.cs:36` 用的就是 `new MemoryCredentialStore()`，勾选后重启即丢 —— 这就是用户问的「那个记住凭据是什么功能」。
2. **FRU 启动不预填上次 IP / 账号。** `hosts.json` 只填下拉候选，`HostText` 首次为空（仅主题重建时用 `_state` 回填）。
3. **Config 预填了 IP / 账号**（`config-state.json` 的 `LastHost` / `LastUser`，`LoginWindow.xaml.cs:55-56`），但**密码每次必须手输**；
   且复选框 `RememberCredential` 语义是「是否记住用户名」（`:255-258`），与「保存凭据」文案不符，默认还硬编码为 `true`（`:58`）。
4. **aoto 只有连接页的 BMC 用户名被记住**（`settings.json` 的 `BmcUserName`）；口令 `AppState.Secret` 仅内存
   （`AppState.cs:51`），重启后「发现」页无法使用，必须重输。
5. 共享面板 `ConnectionPanel.xaml:39` 的复选框文案是「保存凭据」，默认勾选 —— 与实际行为不符。

## 二、目标

- **G1** 三个工具启动时自动预填「最近一次成功连接的 IP + 账号」，无需勾选。
- **G2** 新增「记住密码」：勾选后密码用 Windows DPAPI 加密落盘，下次自动预填；
  **勾选状态本身也持久化**（下次保持上次的选择），用户手动取消勾选后立即删除已存密文。
  首次升级默认**不勾选**（不静默把已有口令写盘）。
- **G3** 改共享基类，三工具复用同一实现；禁止各应用私造持久化逻辑。

## 三、非目标

- 不动 `hosts.csv` / `hosts.json` 既有主机列表语义（IP 记忆是「最近一次」而非「列表」）。
- 不引入 Windows 凭据管理器（P/Invoke），不做跨机器漫游。
- 不改任何 PowerShell 脚本、IPMI / Redfish 连接流程。
- 不动 aoto 的 hosts.csv、发现页扫描范围（用户已确认 aoto「只记账号+密码」）。
- 不清理 `ConnectionPanel` 里两个默认隐藏的旧按钮（`SaveCredBtn` / `DeleteCredBtn`），仅把它们的存储换成真实实现。

## 四、设计

### 4.1 共享 Core：`FileCredentialStore`（新文件）

`shared/gui/ServerTools.Gui.Core/FileCredentialStore.cs`，实现既有 `ICredentialStore`：

```csharp
public sealed class FileCredentialStore : ICredentialStore
{
    public FileCredentialStore(string filePath);
    public StoredCredential? Read(string target);
    public void Write(string target, string user, string pass);
    public void Delete(string target);
}
```

- 文件格式：`{ "10.0.0.10": { "user": "admin", "pass": "<DPAPI Base64>" } }`，UTF-8，`WriteIndented = true`。
- 加密：`SecretProtector.Protect(pass, "ServerTools.Gui.credentials.v1")`；磁盘上**不得出现明文口令**。
- 原子写：先写 `<file>.tmp`，再 `File.Move(tmp, file, overwrite: true)`；目录不存在先 `CreateDirectory`。
- 容错：文件缺失 / 空 / 非法 JSON → 视为空表；单条 `pass` 解密失败 → 该条口令为空字符串，不影响其它条。
- `target` 比较**大小写不敏感**（主机名 / 用户名）；`Write` 传空 `pass` 等价于 `Delete`（避免留下空密文）。
- `Delete` 不存在的 target → 无操作；不抛异常。

### 4.2 共享 Core：`LoginPreferencesStore`（新文件）

`shared/gui/ServerTools.Gui.Core/LoginPreferencesStore.cs`：

```csharp
public sealed class LoginPreferences
{
    public string LastHost { get; set; } = "";
    public string LastUser { get; set; } = "";
    public bool RememberPassword { get; set; }
}

public sealed class LoginPreferencesStore
{
    public LoginPreferencesStore(string filePath);
    public LoginPreferences Load();          // 缺失/空/非法 JSON → 默认值
    public void Save(LoginPreferences prefs); // 原子写
}
```

- 文件 `login.json`，**只存界面记忆，绝不存密码**。
- 容错与 `HostsStore` 一致（`JsonException` / `IOException` → 默认值）。

### 4.3 共享 Core：`SecretProtector` 向后兼容扩展

现有熵固定为 `"H3CConfigGui.v1"`（`SecretProtector.cs:17`），三工具共用需要区分用途，但**不能破坏已落盘的 `config-state.json` 密文**：

```csharp
public static string Protect(string plaintext, string entropyTag = DefaultEntropy);
public static string Unprotect(string cipherText, string entropyTag = DefaultEntropy);
```

- `DefaultEntropy = "H3CConfigGui.v1"`（保持现有行为不变）。
- `FileCredentialStore` 调用时传 `"ServerTools.Gui.credentials.v1"`。
- 其余语义（空输入 → 空、解密失败 → 空）保持不变。

### 4.4 共享 WPF：`ConnectionPanel`

`shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml` 第 39 行：

- 文案「保存凭据」→「记住密码」；`IsChecked="True"` → `False`。
- ToolTip：「勾选后密码用 Windows DPAPI 加密保存在本机，仅当前 Windows 账号可解密」。

`ConnectionPanel.xaml.cs`：

- 属性 `RememberCredential`（`:113`）改名为 `RememberPassword`（`SaveCredCheck.IsChecked`）。
- 同步 4 处调用点：`H3CFruGui/LoginWindow.xaml.cs:70,328`、`H3CConfigGui/LoginWindow.xaml.cs:58,255`。
- 两个隐藏的凭据按钮保持原样（见非目标）。

### 4.5 FRU 登录页（`H3CFruGui/LoginWindow.xaml.cs`）

- 存储切换：
  - `_credentials = new FileCredentialStore(Path.Combine(ScriptPaths.AppDataDir, "login-secret.json"))`
  - 新增 `_loginPrefs = new LoginPreferencesStore(Path.Combine(ScriptPaths.AppDataDir, "login.json"))`
- `OnLoaded`（`_state == null` 的常规启动分支）：
  - `prefs = _loginPrefs.Load()`；`Conn.HostText = prefs.LastHost`、`Conn.UserName = prefs.LastUser`、`Conn.RememberPassword = prefs.RememberPassword`
  - 若 `prefs.RememberPassword` 且 `_credentials.Read(host)` 命中 → `Conn.Password = cred.Pass`
  - 主题重建分支（`_state != null`）保持现有优先级：`_state` 值覆盖 prefs。
- 连接成功（`Connect()` 内 `RememberHost(host)` 之后，`:328` 附近）：
  - `_loginPrefs.Save(new LoginPreferences { LastHost = host, LastUser = user, RememberPassword = Conn.RememberPassword })`
  - 勾选 → `_credentials.Write(host, user, pass)`；未勾选 → `_credentials.Delete(host)`（清掉旧密文）
  - 持久化异常 `try/catch` 吞掉并写日志，**不阻断连接**
- `SaveCredential()` / `DeleteCredential()`（`:268,281`）改为写入 / 删除真实存储（按钮仍隐藏）。

### 4.6 Config 登录页（`H3CConfigGui/LoginWindow.xaml.cs`）

- 新增 `_credentials = new FileCredentialStore(Path.Combine(ScriptPaths.AppDataDir, "login-secret.json"))`
- 新增 `_loginPrefs = new LoginPreferencesStore(Path.Combine(ScriptPaths.AppDataDir, "login.json"))`
- `OnLoaded`：`Conn.RememberPassword = _loginPrefs.Load().RememberPassword`（替换硬编码 `= true`，`:58`）；
  若勾选且 `_credentials.Read(state.LastHost)` 命中 → `Conn.Password = cred.Pass`。
- 连接成功持久化（`:255-261`）：
  - `state.LastUser = user`（**恒存**，不再受复选框控制；勾选框现在只管密码）
  - `_loginPrefs.Save(new LoginPreferences { LastHost = host, LastUser = user, RememberPassword = Conn.RememberPassword })`
  - 勾选 → `_credentials.Write(host, user, pass)`；未勾选 → `_credentials.Delete(host)`
- 「清除登录状态」（`:227` 附近）：`Conn.Password = ""` 的同时 `_credentials.Delete(host)`，
  并把 prefs 的 `RememberPassword` 置 false 后保存（下次不会自动填回）。

### 4.7 aoto 连接页（`AotoDevOpsGui/Views/ConnectionView.xaml(.cs)`）

- XAML：口令行（`ConnectionView.xaml:60` 附近）末尾加
  `<CheckBox x:Name="RememberPasswordCheck" Content="记住密码" />`，ToolTip 同 4.4。
- 存储：`%AppData%\AotoDevOpsGui\login-secret.json` + `login.json`（`AppLogger.DirectoryPath`）：
  - `_credentials = new FileCredentialStore(Path.Combine(AppLogger.DirectoryPath, "login-secret.json"))`
  - `_loginPrefs = new LoginPreferencesStore(Path.Combine(AppLogger.DirectoryPath, "login.json"))`
  - target 用 BMC **用户名**（`BmcUserName`）；用户名为空时不读不写。
- 加载（`:22-53`）：`RememberPasswordCheck.IsChecked = prefs.RememberPassword`；
  勾选且 `Read(user)` 命中 → `SecretBox.Password = cred.Pass` 且 `_state.Secret = cred.Pass`（发现页立即可用）。
- 保存（勾选变化 / 「保存设置」/ `PersistSettings()` 路径）：
  - 勾选 → `_credentials.Write(user, user, SecretBox.Password)`；取消 → `_credentials.Delete(user)`
  - `_loginPrefs.Save(new LoginPreferences { LastUser = user, RememberPassword = checked })`
  - 异常吞掉并记日志（沿用现有 `PersistSettings()` 的错误处理风格）。
- `AppSettings` 保持「不含任何口令字段」的既有约束（`AppSettings.cs:4`）。

## 五、安全约束（可测）

1. 磁盘任何文件都不含明文口令（单测读 `login-secret.json` 原文断言不含明文子串）。
2. 取消勾选必须真正删除密文（单测 + 手工）。
3. 空口令不写盘（`Write` 空 pass == `Delete`）。
4. `login.json` 只含主机 / 用户名 / 布尔，不含任何口令字段。

## 六、验收标准

1. 共享单测通过（`dotnet test shared/gui/ServerTools.Gui.Core.Tests`）：
   - `FileCredentialStore`：往返、覆盖、删除、大小写不敏感 target、坏 JSON 容错、磁盘无明文、空 pass 等价删除。
   - `LoginPreferencesStore`：往返、缺失文件容错、坏 JSON 容错。
   - `SecretProtector`：带自定义 `entropyTag` 的往返；默认 tag 与旧密文兼容（同一 tag 加解密一致）。
2. 三个 GUI `dotnet build` 通过（`H3CFruGui`、`H3CConfigGui`、`AotoDevOpsGui`）。
3. 手工验收（用户实机）：
   - 不勾选连接一次 → 重启：IP + 账号已填、密码空、复选框未勾。
   - 勾选后连接 → 重启：IP + 账号 + 密码都填好、复选框已勾。
   - 取消勾选再连接 → 重启：密码为空，`login-secret.json` 中对应条目已删除。
4. 磁盘检查：`login-secret.json` 的 `pass` 为 Base64 密文（以 `AQAAANCMnd8B` 一类 DPAPI 前缀开头）。

## 七、影响面

| 位置 | 改动 |
| --- | --- |
| `shared/gui/ServerTools.Gui.Core` | 新增 `FileCredentialStore.cs`、`LoginPreferencesStore.cs`；`SecretProtector` 加可选 entropy 参数 |
| `shared/gui/ServerTools.Gui.Core.Tests` | 新增 3 组单测 |
| `shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml(.cs)` | 文案 + 默认值 + 属性改名 |
| `H3CFruGui/LoginWindow.xaml.cs` | 存储切换 + 预填 + 持久化（约 40 行） |
| `H3CConfigGui/LoginWindow.xaml.cs` | 存储新增 + 预填 + 持久化（约 35 行） |
| `AotoDevOpsGui/Views/ConnectionView.xaml(.cs)` | 新增复选框 + 存储接线（约 40 行） |

无脚本侧改动；`AppSettings` / `ConfigState` 结构不变。
