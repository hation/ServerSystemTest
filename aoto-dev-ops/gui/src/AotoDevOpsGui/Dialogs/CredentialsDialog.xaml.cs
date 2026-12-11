using System.Collections.ObjectModel;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Security;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Dialogs;

public partial class CredentialsDialog : Window
{
    private readonly AppState _state;
    private readonly string _os;
    private readonly CredentialsFileService _service = new();
    private readonly ObservableCollection<CredentialHostRow> _rows = new();
    private CredentialsDocument? _document;
    private bool _loadFailed;

    internal CredentialsDialog(AppState state, string os)
    {
        InitializeComponent();
        _state = state;
        _os = os;
        HostsItems.ItemsSource = _rows;
        PathBox.Text = state.ResolveCredentialsPath();
        LoadDocument();
    }

    private void LoadDocument()
    {
        var path = PathBox.Text.Trim();
        try
        {
            _document = File.Exists(path)
                ? _service.Load(path)
                : new CredentialsDocument
                {
                    Share = new CredentialEntry(),
                    System = new SystemCredential(),
                };
            _loadFailed = false;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            _document = new CredentialsDocument
            {
                Share = new CredentialEntry(),
                System = new SystemCredential(),
            };
            _loadFailed = true;
            SetStatus("凭据文件读取失败，已禁用保存以免覆盖；详情见日志。", isError: true);
            AppLogger.Warn($"凭据文件读取失败：{LogRedactor.Redact(ex.Message)}");
        }

        SaveButton.IsEnabled = !_loadFailed;
        RefreshInputs();
    }

    private void RefreshInputs()
    {
        if (_document is null)
        {
            return;
        }

        ShareUserBox.Text = _document.Share?.User ?? string.Empty;
        SharePassBox.Password = string.Empty;

        var system = _document.System;
        SysUserBox.Text = system?.SysUser ?? string.Empty;
        SysPassBox.Password = string.Empty;
        RootPassBox.Password = string.Empty;
        SshKeyBox.Text = system?.SshPublicKey ?? string.Empty;

        RebuildHostRows();
        UpdateHints();
    }

    private void RebuildHostRows()
    {
        _rows.Clear();
        if (_document is null)
        {
            HostsEmptyHint.Visibility = Visibility.Visible;
            return;
        }

        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        void AddHost(string? ip)
        {
            var value = ip?.Trim() ?? string.Empty;
            if (value.Length == 0 || !seen.Add(value))
            {
                return;
            }

            var user = _document.Hosts.TryGetValue(value, out var entry) ? entry.User : string.Empty;
            _rows.Add(new CredentialHostRow { Ip = value, User = user });
        }

        var hostsPath = _state.ResolveHostsCsvPath();
        if (File.Exists(hostsPath))
        {
            try
            {
                foreach (var host in _state.HostsCsv.Load(hostsPath))
                {
                    AddHost(host.Ip);
                }
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException)
            {
                AppLogger.Warn($"凭据页读取 hosts.csv 失败：{LogRedactor.Redact(ex.Message)}");
            }
        }

        foreach (var key in _document.Hosts.Keys)
        {
            AddHost(key);
        }

        HostsEmptyHint.Visibility = _rows.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void UpdateHints()
    {
        if (_document is null)
        {
            return;
        }

        var share = _document.Share;
        SharePassHint.Text = "share 口令：" + DescribePass(share?.HasPass == true, share?.PassIsEncrypted == true);

        var system = _document.System;
        SystemPassHint.Text =
            "sysPassword：" + DescribePass(system?.HasSysPassword == true, system?.SysPasswordIsEncrypted == true)
            + "；rootPassword：" + DescribePass(system?.HasRootPassword == true, system?.RootPasswordIsEncrypted == true);

        PlaintextWarning.Visibility = HasPlaintext() ? Visibility.Visible : Visibility.Collapsed;
    }

    private static string DescribePass(bool hasPass, bool encrypted)
    {
        if (!hasPass)
        {
            return "未设置";
        }

        return encrypted ? "已设置（已加密），留空不修改" : "已设置（明文），建议加密";
    }

    private bool HasPlaintext()
    {
        if (_document is null)
        {
            return false;
        }

        return (_document.Share is { HasPass: true, PassIsEncrypted: false })
            || (_document.System is { HasSysPassword: true, SysPasswordIsEncrypted: false })
            || (_document.System is { HasRootPassword: true, RootPasswordIsEncrypted: false })
            || _document.Hosts.Values.Any(entry => entry.HasPass && !entry.PassIsEncrypted);
    }

    private void OnHostPasswordChanged(object sender, RoutedEventArgs e)
    {
        if (sender is PasswordBox box && box.DataContext is CredentialHostRow row)
        {
            row.Pass = box.Password;
        }
    }

    private void OnSaveClick(object sender, RoutedEventArgs e)
    {
        if (_document is null || _loadFailed)
        {
            return;
        }

        ApplyInputsToDocument();
        if (!ValidateDocument())
        {
            return;
        }

        PersistDocument("已加密保存。", "凭据已加密保存。");
    }

    /// <summary>把当前表单输入合并进文档；口令框留空表示不修改。</summary>
    private void ApplyInputsToDocument()
    {
        if (_document is null)
        {
            return;
        }

        foreach (var row in _rows)
        {
            var ip = row.Ip.Trim();
            if (ip.Length == 0)
            {
                continue;
            }

            var user = row.User.Trim();
            var pass = row.Pass;
            if (_document.Hosts.TryGetValue(ip, out var existing))
            {
                existing.User = user;
                if (pass.Length > 0)
                {
                    existing.Pass = pass;
                }
            }
            else if (user.Length > 0 || pass.Length > 0)
            {
                _document.Hosts[ip] = new CredentialEntry { User = user, Pass = pass };
            }
        }

        _document.Share ??= new CredentialEntry();
        _document.Share.User = ShareUserBox.Text.Trim();
        if (SharePassBox.Password.Length > 0)
        {
            _document.Share.Pass = SharePassBox.Password;
        }

        _document.System ??= new SystemCredential();
        var system = _document.System;
        system.SysUser = SysUserBox.Text.Trim();
        if (SysPassBox.Password.Length > 0)
        {
            system.SysPassword = SysPassBox.Password;
        }

        if (RootPassBox.Password.Length > 0)
        {
            system.RootPassword = RootPassBox.Password;
        }

        system.SshPublicKey = SshKeyBox.Text.Trim();
    }

    private bool ValidateDocument()
    {
        if (_document is null)
        {
            return false;
        }

        var errors = _service.ValidateForPrepare(_document, _os);
        if (errors.Count == 0)
        {
            return true;
        }

        SetStatus("凭据校验未通过：" + string.Join("；", errors), isError: true);
        AppLogger.Warn("凭据校验未通过：" + string.Join("；", errors));
        return false;
    }

    /// <summary>保存并回读；成功后清空口令框并提示“已加密保存”。</summary>
    private void PersistDocument(string status, string logMessage)
    {
        if (_document is null)
        {
            return;
        }

        var path = PathBox.Text.Trim();
        try
        {
            _service.Save(path, _document);
            PersistCredentialPath(path);
            _document = _service.Load(path);
            RefreshInputs();
            SetStatus(status, isError: false);
            AppLogger.Info(logMessage);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            SetStatus("凭据保存失败，详情见日志。", isError: true);
            AppLogger.Warn($"凭据保存失败：{LogRedactor.Redact(ex.Message)}");
        }
    }

    private void OnEncryptClick(object sender, RoutedEventArgs e)
    {
        if (_document is null || _loadFailed)
        {
            return;
        }

        // 先合并表单输入（含新口令），再统一加密落盘，避免用户刚输入的口令被静默丢弃。
        ApplyInputsToDocument();
        if (!ValidateDocument())
        {
            return;
        }

        if (!HasPlaintext() && !HasPendingSecrets())
        {
            SetStatus("没有需要加密的明文口令。", isError: false);
            return;
        }

        try
        {
            _service.EncryptAllPlaintext(_document);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            SetStatus("加密保存失败，详情见日志。", isError: true);
            AppLogger.Warn($"加密已存口令失败：{LogRedactor.Redact(ex.Message)}");
            return;
        }

        PersistDocument("已加密保存。", "凭据明文口令已加密保存。");
    }

    private bool HasPendingSecrets()
    {
        if (_document is null)
        {
            return false;
        }

        return !string.IsNullOrEmpty(_document.Share?.Pass)
            || !string.IsNullOrEmpty(_document.System?.SysPassword)
            || !string.IsNullOrEmpty(_document.System?.RootPassword)
            || _document.Hosts.Values.Any(entry => !string.IsNullOrEmpty(entry.Pass));
    }

    private void PersistCredentialPath(string path)
    {
        try
        {
            _state.Settings.CredentialsFile = path;
            _state.SaveSettings();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            AppLogger.Warn($"保存 settings.json 失败：{LogRedactor.Redact(ex.Message)}");
        }
    }

    private void OnCancelClick(object sender, RoutedEventArgs e) => Close();

    private void SetStatus(string message, bool isError)
    {
        StatusText.Text = message;
        StatusText.Foreground = new SolidColorBrush(
            isError ? Color.FromRgb(0xCF, 0x13, 0x2C) : Color.FromRgb(0x18, 0xA0, 0x58));
    }
}

internal sealed class CredentialHostRow
{
    public string Ip { get; init; } = string.Empty;

    public string User { get; set; } = string.Empty;

    public string Pass { get; set; } = string.Empty;
}
