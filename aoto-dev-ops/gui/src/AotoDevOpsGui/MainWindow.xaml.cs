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

        PlanTab.PlanGenerated += OnPlanGenerated;
    }

    private void OnPlanGenerated(object? sender, EventArgs e)
    {
        ExecuteTab.Refresh();
        MainTabs.SelectedIndex = 3;
    }

    private void OnTabSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ReferenceEquals(e.Source, MainTabs))
        {
            ExecuteTab.Refresh();
        }
    }
}
