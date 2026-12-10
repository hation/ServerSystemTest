using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using AotoDevOpsGui.Core.Brands;
using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Runtime;

namespace AotoDevOpsGui;

public partial class MainWindow : Window
{
    private readonly AppState _state;

    public MainWindow()
    {
        InitializeComponent();

        var settingsStore = new AppSettingsStore();
        var settings = settingsStore.Load();
        var exeDir = AppContext.BaseDirectory;

        var version = ReadVersion(exeDir);
        if (version is not null)
        {
            Title = $"Aoto DevOps 批量装系统 v{version}";
        }

        if (string.IsNullOrWhiteSpace(settings.CliPath))
        {
            var detectedCli = ScriptLocator.FindCli(exeDir);
            if (detectedCli is not null)
            {
                settings.CliPath = detectedCli;
            }
        }

        if (string.IsNullOrWhiteSpace(settings.BrandsDirectory))
        {
            var detectedBrands = ScriptLocator.FindBrandsDir(exeDir);
            if (detectedBrands is not null)
            {
                settings.BrandsDirectory = detectedBrands;
            }
        }

        var brands = new BrandRegistry(settings.BrandsDirectory);
        _state = new AppState(settingsStore, settings, brands);

        ConnectionTab.Initialize(_state);
        DiscoverTab.Initialize(_state);
        PlanTab.Initialize(_state);
        ExecuteTab.Initialize(_state);
        BmcAccountTab.Initialize(_state);
        LogTab.Initialize(_state);

        PlanTab.PlanGenerated += OnPlanGenerated;
    }

    private static string? ReadVersion(string exeDir)
    {
        var directory = new DirectoryInfo(Path.GetFullPath(exeDir));
        while (directory is not null)
        {
            var candidate = Path.Combine(directory.FullName, "VERSION");
            if (File.Exists(candidate))
            {
                var text = File.ReadAllText(candidate).Trim();
                return text.Length == 0 ? null : text;
            }

            directory = directory.Parent;
        }

        return null;
    }

    private void OnPlanGenerated(object? sender, EventArgs e)
    {
        ExecuteTab.Refresh();
        MainTabs.SelectedIndex = 3;
    }

    private void OnTabSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!ReferenceEquals(e.Source, MainTabs) || MainTabs is null)
        {
            return;
        }

        switch (MainTabs.SelectedIndex)
        {
            case 2:
                PlanTab?.Refresh();
                break;
            case 3:
                ExecuteTab?.Refresh();
                break;
            case 4:
                BmcAccountTab?.Refresh();
                break;
            case 5:
                LogTab?.Refresh();
                break;
        }
    }

    private bool _closeConfirmed;
    private bool _closing;

    private async void OnWindowClosing(object? sender, CancelEventArgs e)
    {
        if (_closeConfirmed)
        {
            return;
        }

        if (_closing)
        {
            e.Cancel = true;
            return;
        }

        var discoverRunning = DiscoverTab.HasRunningTask;
        var planRunning = PlanTab.HasRunningTask;
        var executeRunning = ExecuteTab.HasRunningTask;
        var bmcRunning = BmcAccountTab.HasRunningTask;
        if (!discoverRunning && !planRunning && !executeRunning && !bmcRunning)
        {
            return;
        }

        _closing = true;
        try
        {
            var result = HandyControl.Controls.MessageBox.Show(
                "发现 / 计划生成 / 执行或 BMC 账号操作仍在进行中。关闭窗口将取消当前任务并终止进程树，是否继续？",
                "确认退出",
                MessageBoxButton.YesNo,
                MessageBoxImage.Warning);

            if (result != MessageBoxResult.Yes)
            {
                e.Cancel = true;
                return;
            }

            // 先阻止关闭，等取消后的进程树真正退出，再自动关闭。
            e.Cancel = true;
            DiscoverTab.CancelRunning();
            PlanTab.CancelRunning();
            ExecuteTab.CancelRunning();
            BmcAccountTab.CancelRunning();

            var deadline = Environment.TickCount64 + 15_000;
            while ((DiscoverTab.HasRunningTask || PlanTab.HasRunningTask
                    || ExecuteTab.HasRunningTask || BmcAccountTab.HasRunningTask)
                   && Environment.TickCount64 < deadline)
            {
                await Task.Delay(200);
            }

            if (DiscoverTab.HasRunningTask || PlanTab.HasRunningTask
                || ExecuteTab.HasRunningTask || BmcAccountTab.HasRunningTask)
            {
                HandyControl.Controls.MessageBox.Show(
                    "仍有任务未退出，已取消关闭。请稍后重试。",
                    "无法退出",
                    MessageBoxButton.OK,
                    MessageBoxImage.Warning);
                return;
            }

            _closeConfirmed = true;
            Close();
        }
        finally
        {
            _closing = false;
        }
    }
}
