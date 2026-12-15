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

    /// <summary>启动时恢复「记住密码」勾选状态与已存口令；用户名为空时不读凭据。</summary>
    private void RestoreRememberedSecret()
    {
        _loadingCredentials = true;
        try
        {
            var prefs = _loginPrefs.Load();
            RememberPasswordCheck.IsChecked = prefs.RememberPassword;

            var user = UserNameBox.Text.Trim();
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
    /// 用户名为空时不读不写凭据；「最终要记住的口令」为空时一律删除密文（不落空密文）。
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
            // 用户名为空时不动任何凭据（只保留勾选状态），避免写入无意义的键
            if (!string.IsNullOrEmpty(user))
            {
                if (remember && !string.IsNullOrEmpty(SecretBox.Password))
                {
                    _credentials.Write(user, user, SecretBox.Password);
                }
                else
                {
                    // 未勾选，或勾选但口令已被清空：都要删掉旧密文，
                    // 否则下次启动会把用户已经删除的口令又填回来
                    _credentials.Delete(user);
                }
            }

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
