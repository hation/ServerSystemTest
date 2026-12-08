using System.Windows;
using System.Windows.Input;
using H3CFruGui.Core;
using HandyControl.Controls;

namespace H3CFruGui;

/// <summary>
/// 扫描 BMC 候选列表弹窗：只读 DataGrid 展示候选（厂商/产品/序列号/IP/端口/需认证），
/// 双击行或选中后点「选中并填充」回填地址+账号。用法：
/// <c>var selected = DiscoverDialog.Show(candidates);</c> → 选中候选，取消返回 null。
/// </summary>
public partial class DiscoverDialog : HandyControl.Controls.Window
{
    public DiscoverCandidate? Picked { get; private set; }

    private DiscoverDialog(IReadOnlyList<DiscoverCandidate> candidates)
    {
        InitializeComponent();
        CandidateGrid.ItemsSource = candidates.Count > 0 ? candidates : null;
        EmptyHint.Visibility = candidates.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
        PickBtn.IsEnabled = candidates.Count > 0;
    }

    public static DiscoverCandidate? Show(IReadOnlyList<DiscoverCandidate> candidates)
    {
        var dlg = new DiscoverDialog(candidates) { Owner = Application.Current.MainWindow };
        dlg.ShowDialog();
        return dlg.Picked;
    }

    private void CandidateGrid_MouseDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (CandidateGrid.SelectedItem is DiscoverCandidate c) { Picked = c; Close(); }
    }

    private void Pick_Click(object sender, RoutedEventArgs e)
    {
        if (CandidateGrid.SelectedItem is DiscoverCandidate c) { Picked = c; Close(); }
        else { Growl.Warning("请先选择一行候选设备。"); }
    }

    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();
}
