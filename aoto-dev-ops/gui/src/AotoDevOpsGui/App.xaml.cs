using System;
using System.IO;
using System.Windows;
using System.Windows.Threading;

namespace AotoDevOpsGui;

public partial class App : Application
{
    /// <summary>全局未捕获异常日志文件（%AppData%\AotoDevOpsGui\app.log）。</summary>
    private static string LogDir =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "AotoDevOpsGui");

    private static string LogFile => Path.Combine(LogDir, "app.log");

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        // 全局异常兜底：写日志 + 提示，避免默认崩溃框 / 静默退出
        DispatcherUnhandledException += OnDispatcherUnhandledException;
    }

    /// <summary>全局未捕获异常处理：写入日志文件 + MessageBox 提示，阻止默认崩溃框。</summary>
    private void OnDispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        try
        {
            Directory.CreateDirectory(LogDir);
            File.AppendAllText(LogFile,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {e.Exception}{Environment.NewLine}");
        }
        catch { /* 日志写失败不再抛，避免二次异常 */ }

        try
        {
            MessageBox.Show("发生未处理异常，已记录到日志。若界面不稳定请重启程序。",
                "Aoto DevOps GUI", MessageBoxButton.OK, MessageBoxImage.Error);
        }
        catch { /* 界面线程不可用时忽略 */ }

        e.Handled = true;   // 阻止 WPF 默认崩溃框
    }
}
