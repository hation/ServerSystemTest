using System.Windows;
using System.Windows.Controls;

namespace AotoDevOpsGui.Views;

public partial class ExecuteView : UserControl
{
    private AppState? _state;

    public ExecuteView()
    {
        InitializeComponent();
    }

    internal void Initialize(AppState state)
    {
        _state = state;
        Refresh();
    }

    internal void Refresh()
    {
        StaleBanner.Visibility = _state?.IsPlanStale == true ? Visibility.Visible : Visibility.Collapsed;
    }
}
