# 实施计划：记住登录信息（IP / 账号 / 密码）

依据规格：`docs/superpowers/specs/2026-12-15-remember-login-credentials-design.md`

执行方式：**subagent-driven development** —— 每个任务由一个实现 subagent 完成，再由一个独立 reviewer subagent 复查后进入下一个任务；最后一轮整支复查。

工作目录：`C:\Users\ganxin01\Documents\trae-work\ServerSystemTest`

## 任务总览

| # | 任务 | 主要文件 |
| --- | --- | --- |
| T1 | 共享 Core：`FileCredentialStore` + `LoginPreferencesStore` + `SecretProtector` 熵参数 + 单测 | `shared/gui/ServerTools.Gui.Core/*`、`ServerTools.Gui.Core.Tests/*` |
| T2 | 共享 WPF：`ConnectionPanel` 文案 / 默认值 / 属性改名 + 两处调用点跟随 | `shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml(.cs)` |
| T3 | FRU 登录页接线 | `h3c-bios-config/gui/src/H3CFruGui/LoginWindow.xaml.cs` |
| T4 | Config 登录页接线 | `h3c-bios-config/gui/src/H3CConfigGui/LoginWindow.xaml.cs` |
| T5 | aoto 连接页接线 | `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/ConnectionView.xaml(.cs)` |
| T6 | 全量构建 + 整支复查 | — |

## T1 共享 Core

1. `SecretProtector.cs`：改为
   `Protect(string plaintext, string entropyTag = DefaultEntropy)` 与
   `Unprotect(string cipherText, string entropyTag = DefaultEntropy)`；
   新增 `public const string DefaultEntropy = "H3CConfigGui.v1";`（值必须与现有 `Entropy` 字节串完全一致，
   保证已有 `config-state.json` 密文仍可解）。其余语义不变（空输入 → 空、失败 → 空、非 Windows → 空/抛）。
2. 新增 `FileCredentialStore.cs`（实现 `ICredentialStore`）：
   - 构造入参 `filePath`；内部 `File.ReadAllText(...).TrimStart('\uFEFF')` 解析 `Dictionary<string, CredentialEntry>`。
   - `Read(target)`：大小写不敏感查找；`pass` 经 `SecretProtector.Unprotect(pass, CredentialsEntropy)` 还原。
   - `Write(target, user, pass)`：空 `pass` → 走 `Delete`；否则 upsert（已存在的不同大小写键要合并到同一个键）。
   - `Delete(target)`：不存在 → 无操作。
   - 私有 `Save`：`Directory.CreateDirectory` → 写 `<file>.tmp` → `File.Move(tmp, file, overwrite: true)`。
   - 常量 `CredentialsEntropy = "ServerTools.Gui.credentials.v1"`。
   - 容错：`JsonException` / `IOException` → 空表；单条解密失败 → 空口令（`SecretProtector.Unprotect` 已返回空）。
3. 新增 `LoginPreferencesStore.cs`：`LoginPreferences { LastHost, LastUser, RememberPassword }` + `Load()/Save()`，
   容错同 `HostsStore`，原子写。
4. `ServerTools.Gui.Core.Tests` 新增单测（xunit，`[Fact]`，临时目录 + `try/finally` 清理）：
   - `FileCredentialStore`：写入后 `Read` 往返；覆盖同 target；Delete 后 Read 为 null；
     target 大小写不敏感；坏 JSON 文件 → Read null 且 Write 可覆盖修复；
     **磁盘原文不含明文口令**；空 pass 写入 == 删除。
   - `LoginPreferencesStore`：Save→Load 往返；文件缺失 → 默认值；坏 JSON → 默认值。
   - `SecretProtector`：自定义 entropy 往返；默认 entropy 往返（不破坏旧行为）。
5. 验证：`dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj` 全绿。

## T2 共享 WPF 面板

1. `ConnectionPanel.xaml:39`：`Content="保存凭据"` → `Content="记住密码"`；`IsChecked="True"` → `IsChecked="False"`；
   加 `ToolTip="勾选后密码用 Windows DPAPI 加密保存在本机，仅当前 Windows 账号可解密"`；
   同段第 31 行注释同步改成「记住密码」。
2. `ConnectionPanel.xaml.cs`：属性 `RememberCredential` → `RememberPassword`（含 XML 注释）。
3. 调用点跟随改名（否则编译失败）：
   - `H3CFruGui/LoginWindow.xaml.cs`：`:70`、`:328`
   - `H3CConfigGui/LoginWindow.xaml.cs`：`:58`、`:255`
   仅改名，不改逻辑（逻辑改动在 T3 / T4）。
4. 验证：`dotnet build h3c-bios-config\gui\src\H3CFruGui\H3CFruGui.csproj` 与 H3CConfigGui 对应 csproj 编译通过。

## T3 FRU 登录页

按规格 4.5 落地：
1. `_credentials` 换成 `FileCredentialStore(ScriptPaths.AppDataDir\login-secret.json)`；新增 `_loginPrefs`。
2. `OnLoaded`：常规启动（`_state == null`）用 `login.json` 预填 HostText / UserName / RememberPassword，
   勾选且有凭据时填密码；`_state != null` 时保持 `_state` 优先。
3. `Connect()` 成功后：保存 prefs；勾选写凭据、未勾选删凭据；全部 `try/catch` 不阻断连接（写日志）。
4. `SaveCredential()` / `DeleteCredential()` 改走真实存储（按钮仍隐藏）。
5. 验证：`dotnet build h3c-bios-config\gui\src\H3CFruGui\H3CFruGui.csproj`。

## T4 Config 登录页

按规格 4.6 落地：
1. 新增 `_credentials` / `_loginPrefs`。
2. `OnLoaded`：`Conn.RememberPassword = prefs.RememberPassword`（去掉硬编码 `true`）；勾选且有凭据 → 填密码。
3. 连接成功：`state.LastUser = user` 恒存；保存 prefs；勾选写凭据、未勾选删凭据；异常不阻断登录。
4. 「清除登录状态」：清空密码 + 删凭据 + prefs.RememberPassword=false 落盘。
5. 验证：`dotnet build` Config GUI csproj。

## T5 aoto 连接页

按规格 4.7 落地：
1. `ConnectionView.xaml` 口令行加 `CheckBox x:Name="RememberPasswordCheck" Content="记住密码"` + ToolTip。
2. `ConnectionView.xaml.cs`：`_credentials` / `_loginPrefs`；加载时恢复勾选与密码（同时写 `_state.Secret`）；
   勾选变化 / 保存设置时写或删凭据并保存 prefs；异常吞掉记日志。
3. 用户名变化 → 以新用户名为 key 重新读写（旧 key 不删除，避免误删他人凭据）。
4. 验证：`dotnet build aoto-dev-ops\gui\src\AotoDevOpsGui\AotoDevOpsGui.csproj`。

## T6 全量验收

1. `dotnet test shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj`
2. 三个 GUI 各 `dotnet build`（Release 可选）。
3. 独立 reviewer 整支复查：重点看「取消勾选是否真删密文」「磁盘无明文」「FRU `_state` 与 prefs 的优先级」「aoto 空用户名不写盘」「Config LastUser 语义变更是否与 UI 文案一致」。
4. 输出：向用户说明「记住凭据」原本是空功能（`MemoryCredentialStore`），现已替换为 DPAPI 加密文件；并列出需要重新部署的运行目录（`C:\h3c-fru-gui` 等），部署前先确认。
