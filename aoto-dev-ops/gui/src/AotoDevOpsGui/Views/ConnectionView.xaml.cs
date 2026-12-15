using System.IO;
using System.Windows;
using System.Windows.Controls;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Runtime;
using HandyControl.Controls;
using Microsoft.Win32;
using ServerTools.Gui.Core;
using ScriptLocator = AotoDevOpsGui.Core.Runtime.ScriptLocator;
using Window = System.Windows.Window;

namespace AotoDevOpsGui.Views;

public partial class ConnectionView : UserControl
{
    private AppState? _state;
    private EnvironmentReport? _report;
    private bool _loading;

    /// <summary>记住的密码：口令以 DPAPI 密文单独落盘，绝不写进 settings.json（AppSettings 不含口令字段）。</summary>
    // 文件名与 aoto 的主机凭据文件 credentials.json 分开，避免互相覆盖。
    private readonly ICredentialStore _credentials = new FileCredentialStore(Path.Combine(AppLogger.DirectoryPath, "login-secret.json"));

    /// <summary>界面记忆（含「记住密码」勾选状态），只存用户名与布尔值，不含口令。</summary>
    private readonly LoginPreferencesStore _loginPrefs = new(Path.Combine(AppLogger.DirectoryPath, "login.json"));

    /// <summary>加载已存口令期间为 true：此时不执行「保存/删除凭据」，避免赋值回填触发循环写盘。</summary>
    private bool _loadingCredentials;

    /// <summary>已存密文当前挂在哪个账号下（凭据 target 就是用户名）：换账号时据此删除旧 key，避免密文变孤儿。</summary>
    private string _rememberedUserKey = "";

    public ConnectionView()
    {
        InitializeComponent();
    }

    internal void Initialize(AppState state)
    {
        _state = state;
        _loading = true;
        try
        {
            CliPathBox.Text = state.Settings.CliPath;
            PowerShellBox.Text = state.Settings.PowerShellPath;
            OutputDirBox.Text = state.Settings.OutputDirectory;
            UserNameBox.Text = state.Settings.BmcUserName;
            CredentialsBox.Text = state.Settings.CredentialsFile;

            BrandCombo.ItemsSource = state.Brands.All;
            var selectedBrand = state.Brands.Find(state.Settings.LastSelectedBrand) ?? state.Brands.All.FirstOrDefault();
            BrandCombo.SelectedItem = selectedBrand;
            if (selectedBrand is not null)
            {
                state.Settings.LastSelectedBrand = selectedBrand.Id;
            }
        }
        finally
        {
            // 中途异常也必须解锁，否则 _loading 永久 true，之后所有同步静默失效
            _loading = false;
        }

        RestoreRememberedSecret();

        if (string.IsNullOrWhiteSpace(state.Settings.CliPath))
        {
            var detected = ScriptLocator.FindCli(AppContext.BaseDirectory);
            if (detected is not null)
            {
                CliPathBox.Text = detected;
                state.Settings.CliPath = detected;
            }
        }

        RunCheck();
    }

    private void OnSettingTextChanged(object sender, TextChangedEventArgs e)
    {
        // 只同步内存中的设置；口令落盘延后到失焦或显式保存，避免逐字符写盘留下「a」/「ad」/「adm」等历史前缀键
        SyncSettingsFromInputs();
    }

    private void OnSecretChanged(object sender, RoutedEventArgs e)
    {
        if (_loading || _state is null)
        {
            return;
        }

        _state.Secret = SecretBox.Password;
    }

    /// <summary>用户名/口令输入框失焦时才把「记住的密码」落盘或删除（避免逐字符写盘）。</summary>
    private void OnCredentialLostFocus(object sender, RoutedEventArgs e) => SyncRememberedSecret();

    private void OnRememberPasswordChanged(object sender, RoutedEventArgs e) => SyncRememberedSecret();

    /// <summary>启动时恢复「记住密码」勾选状态与已存口令；账号优先取 settings.json，
    /// 为空时回退 login.json 的 lastUser；仍为空则不读凭据。</summary>
    private void RestoreRememberedSecret()
    {
        _loadingCredentials = true;
        try
        {
            var prefs = _loginPrefs.Load();
            RememberPasswordCheck.IsChecked = prefs.RememberPassword;

            var user = UserNameBox.Text.Trim();
            // settings.json 里没有账号时用 login.json 的上次账号回填（否则 LastUser 写了没人读）；
            // 此处 _loadingCredentials 为 true，TextChanged 触发的同步不会写盘
            if (string.IsNullOrEmpty(user) && !string.IsNullOrEmpty(prefs.LastUser))
            {
                user = prefs.LastUser.Trim();
                UserNameBox.Text = user;
            }

            // 密文按用户名分键，归属即当前账号；此处用解析后的账号而不是 LastUser，
            // 避免两者不一致时（settings 账号 ≠ login 的 lastUser）首次失焦被误判成换账号
            _rememberedUserKey = user;

            if (!prefs.RememberPassword || string.IsNullOrEmpty(user))
            {
                return;
            }

            var credential = _credentials.Read(user);
            if (credential is null || string.IsNullOrEmpty(credential.Pass))
            {
                return;
            }

            // 赋值会触发 OnSecretChanged，但 _loadingCredentials 守卫使其不再写盘；这里显式同步内存口令
            SecretBox.Password = credential.Pass;
            if (_state is not null)
            {
                _state.Secret = credential.Pass;
            }
        }
        catch (Exception ex)
        {
            AppLogger.Warn($"读取记住的密码失败：{ex.Message}");
        }
        finally
        {
            _loadingCredentials = false;
        }
    }

    /// <summary>
    /// 按当前勾选状态写/删已存口令并保存勾选状态。target 为 BMC 用户名：
    /// 用户名为空时删除此前归属账号的密文并保留 lastUser；账号被改动时先删旧账号 key 的密文，避免孤儿密文与旧口令串到新账号。
    /// 但「换账号 ≠ 要删除新账号的记录」：新账号此前保存的密文必须原样保留。
    /// </summary>
    private void SyncRememberedSecret()
    {
        // 初始化阶段（Initialize 赋值回填输入框）一律不写盘、不删盘；
        // 否则此时「记住密码」还是 XAML 默认的未勾选，会把用户的已存密文误删。
        if (_loading || _loadingCredentials)
        {
            return;
        }

        var user = UserNameBox.Text.Trim();
        var remember = RememberPasswordCheck.IsChecked == true;

        try
        {
            if (string.IsNullOrEmpty(user))
            {
                // 账号被清空：无从定位键，把此前归属账号的密文删掉，避免留下再也清不掉的孤儿密文
                if (!string.IsNullOrEmpty(_rememberedUserKey))
                {
                    _credentials.Delete(_rememberedUserKey);
                    _rememberedUserKey = "";
                }
                // 账号清空不覆盖 lastUser：否则重启后既没有账号可回退，也再也定位不到旧密文
                var previous = _loginPrefs.Load();
                _loginPrefs.Save(new LoginPreferences { LastUser = previous.LastUser, RememberPassword = remember });
                return;
            }

            var switchedAccount = !string.IsNullOrEmpty(_rememberedUserKey)
                && !string.Equals(_rememberedUserKey, user, StringComparison.OrdinalIgnoreCase);

            // 换了账号：旧 key 的密文会变孤儿（再也删不掉），且旧口令属于旧账号，
            // 绝不能写到新 key 下——故先删旧 key 并清空输入框/内存里的旧口令
            if (switchedAccount)
            {
                _credentials.Delete(_rememberedUserKey);
                SecretBox.Password = "";
                if (_state is not null) { _state.Secret = ""; }
            }

            if (remember && !string.IsNullOrEmpty(SecretBox.Password))
            {
                _credentials.Write(user, user, SecretBox.Password);
            }
            else if (!(remember && switchedAccount))
            {
                // 未勾选，或勾选但用户主动清空口令：都要删掉旧密文，
                // 否则下次启动会把用户已经删除的口令又填回来。
                // 例外：换账号且口令框为空（上面刚被清空，并非用户主动删除）→ 什么都不做，
                // 保留新账号此前保存的密文，等用户输入口令后再覆盖。
                _credentials.Delete(user);
            }

            // 密文（可能已删除）的归属账号统一记为当前输入
            _rememberedUserKey = user;

            _loginPrefs.Save(new LoginPreferences { LastUser = user, RememberPassword = remember });
        }
        catch (Exception ex)
        {
            // 持久化失败不阻断界面操作
            AppLogger.Warn($"保存记住的密码失败：{ex.Message}");
        }
    }

    private void OnBrandSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_loading || _state is null)
        {
            return;
        }

        SyncSettingsFromInputs();
        PersistSettings();
    }

    private void SyncSettingsFromInputs()
    {
        if (_loading || _state is null)
        {
            return;
        }

        _state.Settings.CliPath = CliPathBox.Text.Trim();
        _state.Settings.PowerShellPath = PowerShellBox.Text.Trim();
        _state.Settings.OutputDirectory = OutputDirBox.Text.Trim();
        _state.Settings.BmcUserName = UserNameBox.Text.Trim();
        _state.Settings.CredentialsFile = CredentialsBox.Text.Trim();
        _state.Settings.LastSelectedBrand = BrandCombo.SelectedValue as string ?? string.Empty;
    }

    private void OnBrowseCliClick(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Title = "选择 Batch-OSDeploy.ps1",
            Filter = "PowerShell 脚本 (*.ps1)|*.ps1|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };

        if (dialog.ShowDialog(Window.GetWindow(this)) != true)
        {
            return;
        }

        CliPathBox.Text = dialog.FileName;
        SyncSettingsFromInputs();
        PersistSettings();
        RunCheck();
    }

    private void OnDetectCliClick(object sender, RoutedEventArgs e)
    {
        var detected = ScriptLocator.FindCli(AppContext.BaseDirectory);
        if (detected is null)
        {
            Growl.Warning("未找到 Batch-OSDeploy.ps1，请手动选择。");
            AppLogger.Warn("自动探测 CLI 失败：未找到 Batch-OSDeploy.ps1。");
            return;
        }

        CliPathBox.Text = detected;
        SyncSettingsFromInputs();
        PersistSettings();
        RunCheck();
    }

    private void OnBrowsePowerShellClick(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Title = "选择 powershell.exe",
            Filter = "可执行文件 (*.exe)|*.exe|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };

        if (dialog.ShowDialog(Window.GetWindow(this)) != true)
        {
            return;
        }

        PowerShellBox.Text = dialog.FileName;
        SyncSettingsFromInputs();
        PersistSettings();
        RunCheck();
    }

    private void OnBrowseOutputClick(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog
        {
            Title = "选择输出目录",
        };

        if (!string.IsNullOrWhiteSpace(OutputDirBox.Text))
        {
            dialog.InitialDirectory = OutputDirBox.Text;
        }

        if (dialog.ShowDialog(Window.GetWindow(this)) != true)
        {
            return;
        }

        OutputDirBox.Text = dialog.FolderName;
        SyncSettingsFromInputs();
        PersistSettings();
        RunCheck();
    }

    private void OnBrowseCredentialsClick(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Title = "选择凭据文件",
            Filter = "凭据文件 (*.json)|*.json|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };

        if (dialog.ShowDialog(Window.GetWindow(this)) != true)
        {
            return;
        }

        CredentialsBox.Text = dialog.FileName;
        SyncSettingsFromInputs();
        PersistSettings();
    }

    private void OnCheckClick(object sender, RoutedEventArgs e)
    {
        SyncSettingsFromInputs();
        PersistSettings();
        RunCheck();

        if (_report is { AllOk: true })
        {
            Growl.Success("环境检查通过。");
        }
        else
        {
            Growl.Warning("环境检查未通过，请查看红色项。");
        }
    }

    private void OnSaveClick(object sender, RoutedEventArgs e)
    {
        SyncSettingsFromInputs();
        if (PersistSettings())
        {
            Growl.Success("设置已保存。");
            AppLogger.Info("连接设置已保存。");
        }
    }

    private void RunCheck()
    {
        if (_state is null)
        {
            return;
        }

        try
        {
            _report = new EnvironmentChecker().Check(_state.Settings);
            EnvironmentItems.ItemsSource = _report.Items;

            if (_report.AllOk)
            {
                AppLogger.Info("环境检查通过。");
            }
            else
            {
                var failed = string.Join(
                    "；",
                    _report.Items.Where(item => !item.Ok).Select(item => item.Name));
                AppLogger.Warn($"环境检查存在未通过项：{failed}");
            }
        }
        catch (Exception ex)
        {
            AppLogger.Error("环境检查失败", ex);
            Growl.Error("环境检查失败，详情见日志。");
        }
    }

    private bool PersistSettings()
    {
        if (_state is null)
        {
            return false;
        }

        try
        {
            _state.SaveSettings();
            // 口令与勾选状态单独落盘（settings.json 不含口令字段）
            SyncRememberedSecret();
            return true;
        }
        catch (Exception ex)
        {
            AppLogger.Error("保存设置失败", ex);
            Growl.Error("保存设置失败，详情见日志。");
            return false;
        }
    }
}
