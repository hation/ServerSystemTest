using System.Windows;
using H3CFruGui.Core;

namespace H3CFruGui;

/// <summary>
/// 「关联旧备份」第一步：从未认领的旧 SN 分组里选一个（<see cref="UnclaimedSerial"/>）。
/// 用法：<c>var picked = LinkSerialDialog.Show(items, hint);</c>；取消 → null。
/// </summary>
public partial class LinkSerialDialog : HandyControl.Controls.Window
{
    /// <summary>列表项（显示文本拼好，避免在 XAML 里堆绑定）。</summary>
    private sealed record Choice(UnclaimedSerial Item, string Display);

    /// <summary>用户选中的分组；取消/未选 → null。</summary>
    public UnclaimedSerial? Selected { get; private set; }

    private LinkSerialDialog(IReadOnlyList<UnclaimedSerial> items, string hint)
    {
        InitializeComponent();
        HintText.Text = hint;
        SerialList.ItemsSource = items
            .Select(i => new Choice(i, $"{i.Serial} · {i.Count} 个备份 · 最近 {i.LastTime:yyyy-MM-dd HH:mm:ss}"))
            .ToArray();
        if (items.Count > 0) { SerialList.SelectedIndex = 0; }
    }

    public static UnclaimedSerial? Show(IReadOnlyList<UnclaimedSerial> items, string hint)
    {
        var dlg = new LinkSerialDialog(items, hint) { Owner = Application.Current.MainWindow };
        dlg.ShowDialog();
        return dlg.Selected;
    }

    private void Ok_Click(object sender, RoutedEventArgs e)
    {
        if (SerialList.SelectedItem is not Choice choice) { return; }
        Selected = choice.Item;
        Close();
    }

    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();
}
