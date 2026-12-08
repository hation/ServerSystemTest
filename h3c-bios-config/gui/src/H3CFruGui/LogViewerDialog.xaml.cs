using System;
using System.Windows;
using System.Windows.Threading;
using System.Windows.Media;

namespace H3CFruGui;

/// <summary>
/// 运行日志查看弹窗：实时同步主窗口 LogBox 内容，展示日志文件路径，支持一键复制。
/// 用法：LogViewerDialog.Show(getLogText, logFilePath) —— getLogText 为读取当前会话日志的委托。
/// 打开期间用 DispatcherTimer 周期同步，运行中也能看到最新日志。
/// </summary>
public partial class LogViewerDialog : HandyControl.Controls.Window
{
    private readonly Func<string> _getLogText;
    private readonly string _logFilePath;
    private readonly DispatcherTimer _syncTimer;

    private LogViewerDialog(Func<string> getLogText, string logFilePath)
    {
        InitializeComponent();
        _getLogText = getLogText;
        _logFilePath = logFilePath;
        LogPathText.Text = logFilePath;

        // 实时同步：500ms 轮询主窗口日志，仅内容变化时更新（避免无谓 UI 刷新）
        _syncTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _syncTimer.Tick += (_, _) =>
        {
            var text = _getLogText();
            if (LogView.Text != text)
            {
                LogView.Text = text;
                LogView.ScrollToEnd();
            }
        };
        _syncTimer.Start();

        // 初始同步一次
        LogView.Text = _getLogText();
        LogView.ScrollToEnd();
    }

    public static void Show(Func<string> getLogText, string logFilePath)
    {
        var dlg = new LogViewerDialog(getLogText, logFilePath) { Owner = Application.Current.MainWindow };
        dlg.ShowDialog();
    }

    /// <summary>复制日志内容（当前展示的完整会话日志）到剪贴板；失败时 Growl 提示。</summary>
    private void Copy_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            Clipboard.SetText(LogView.Text, TextDataFormat.UnicodeText);
            HandyControl.Controls.Growl.Success("日志已复制到剪贴板。");
        }
        catch
        {
            HandyControl.Controls.Growl.Error("复制失败，请手动选择文本复制。");
        }
    }

    private void Close_Click(object sender, RoutedEventArgs e) => Close();

    protected override void OnClosed(EventArgs e)
    {
        _syncTimer?.Stop();
        base.OnClosed(e);
    }
}
