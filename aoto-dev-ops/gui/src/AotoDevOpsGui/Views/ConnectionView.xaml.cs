using System.Windows;
using System.Windows.Controls;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Runtime;
using HandyControl.Controls;
using Microsoft.Win32;
using Window = System.Windows.Window;

namespace AotoDevOpsGui.Views;

public partial class ConnectionView : UserControl
{
    private AppState? _state;
    private EnvironmentReport? _report;
    private bool _loading;

    public ConnectionView()
    {
        InitializeComponent();
    }

    internal void Initialize(AppState state)
    {
        _state = state;
        _loading = true;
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

        _loading = false;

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

    private void OnSettingTextChanged(object sender, TextChangedEventArgs e) => SyncSettingsFromInputs();

    private void OnSecretChanged(object sender, RoutedEventArgs e)
    {
        if (_loading || _state is null)
        {
            return;
        }

        _state.Secret = SecretBox.Password;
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
