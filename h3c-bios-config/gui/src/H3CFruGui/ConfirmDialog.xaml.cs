using System.Windows;

namespace H3CFruGui;

/// <summary>
/// 危险操作两键确认对话框：「取消」+ 确认按钮（文本由调用点给出，如"确认清除"）。
/// 用法：if (ConfirmDialog.Show("提示", "确认清除")) { ... }
/// </summary>
public partial class ConfirmDialog : HandyControl.Controls.Window
{
    public bool Confirmed { get; private set; }

    private ConfirmDialog(string prompt, string confirmText)
    {
        InitializeComponent();
        PromptText.Text = prompt;
        OkBtn.Content = confirmText;
    }

    public static bool Show(string prompt, string confirmText)
    {
        var dlg = new ConfirmDialog(prompt, confirmText) { Owner = Application.Current.MainWindow };
        dlg.ShowDialog();
        return dlg.Confirmed;
    }

    private void Ok_Click(object sender, RoutedEventArgs e) { Confirmed = true; Close(); }

    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();
}
