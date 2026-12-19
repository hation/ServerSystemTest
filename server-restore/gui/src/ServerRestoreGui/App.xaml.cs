using System.IO;
using System.Windows;
using System.Windows.Threading;
using ServerRestore.Core.Connect;

namespace ServerRestoreGui;

/// <summary>
/// 启动决策（2026-12-18 决策：登录一次后脱机可用）：
/// <list type="number">
/// <item>有记忆主机且凭据可解 → 直接进主窗口，<b>不联网</b>；</item>
/// <item>没有记忆 → 登录页，成功并记住主机/凭据后再进主窗口；登录页取消即退出。</item>
/// </list>
/// 主窗口关闭即退出（<see cref="ShutdownMode.OnMainWindowClose"/>）；登录阶段用显式退出，
/// 避免"取消登录"时窗口一关进程状态不确定。
/// </summary>
public partial class App : Application
{
    private static string LogDir => AppPaths.AppDataDir;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        // 全局异常兜底：写日志 + 提示，阻止 WPF 默认崩溃框
        DispatcherUnhandledException += OnDispatcherUnhandledException;

        var memory = new ConnectionMemory(AppPaths.AppDataDir);
        ConnectionProfile? profile = memory.TryRestore(out var restored) ? restored : null;

        if (profile is null)
        {
            var login = new LoginWindow(memory);
            if (login.ShowDialog() != true || login.Profile is not { } entered)
            {
                Shutdown();
                return;
            }

            profile = entered;
        }

        var main = new MainWindow(memory, profile);
        MainWindow = main;
        ShutdownMode = ShutdownMode.OnMainWindowClose;
        main.Show();
    }

    /// <summary>未捕获异常：落 <c>error.log</c> 后提示用户重启，不让进程带病继续。</summary>
    private void OnDispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        try
        {
            Directory.CreateDirectory(LogDir);
            File.AppendAllText(Path.Combine(LogDir, "error.log"),
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {e.Exception}{Environment.NewLine}");
        }
        catch
        {
            // 日志写失败不再抛，避免二次异常
        }

        try
        {
            MessageBox.Show("发生未处理异常，已记录到日志。若界面不稳定请重启程序。",
                "Server Restore", MessageBoxButton.OK, MessageBoxImage.Error);
        }
        catch
        {
            // 界面线程不可用时忽略
        }

        e.Handled = true;
    }
}
