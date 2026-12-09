using System.Windows;
using H3CConfigGui.Core;

namespace H3CConfigGui;

/// <summary>
/// 预演结果弹窗：只读展示 <c>H3C-Config.ps1 -Action Preview</c> 的 rows
/// （类型/配置项/当前值/目标值/判定/备注），不写机器。
/// </summary>
public partial class PreviewDialog : HandyControl.Controls.Window
{
    public PreviewDialog(ConfigResult result)
    {
        InitializeComponent();

        var server = result.Server;
        var serverText = string.IsNullOrEmpty(server.SerialNumber)
            ? "未知"
            : $"{server.Model} / SN {server.SerialNumber} / BIOS {server.BiosVersion}";
        SummaryText.Text = $"动作：{result.Action}　服务器：{serverText}　共 {result.Rows.Count} 行" +
                           "（预演只读，不会写入设备）";
        RowGrid.ItemsSource = result.Rows;
    }

    /// <summary>模态展示预演结果。</summary>
    public static void Show(Window owner, ConfigResult result)
        => new PreviewDialog(result) { Owner = owner }.ShowDialog();

    private void Close_Click(object sender, RoutedEventArgs e) => Close();
}
