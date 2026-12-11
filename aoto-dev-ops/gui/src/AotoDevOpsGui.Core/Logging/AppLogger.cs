using System.Diagnostics;
using System.Text;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Core.Logging;

/// <summary>
/// 应用日志：写入 <c>%AppData%\AotoDevOpsGui\app.log</c>，单文件 5MB，滚动保留 3 份。
/// 写入前统一经 <see cref="LogRedactor.Redact"/>，避免口令落盘。
/// </summary>
public static class AppLogger
{
    private const long MaxFileBytes = 5L * 1024 * 1024;
    private const int MaxBackupCount = 3;

    private static readonly object WriteLock = new();

    /// <summary>日志目录。</summary>
    public static string DirectoryPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "AotoDevOpsGui");

    /// <summary>当前日志文件路径。</summary>
    public static string FilePath => Path.Combine(DirectoryPath, "app.log");

    public static void Info(string message) => Write("INFO", message);

    public static void Warn(string message) => Write("WARN", message);

    public static void Error(string message, Exception? exception = null) =>
        Write("ERROR", exception is null ? message : $"{message}{Environment.NewLine}{exception}");

    private static void Write(string level, string message)
    {
        var line = $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] [{level}] {LogRedactor.Redact(message)}{Environment.NewLine}";
        var bytes = Encoding.UTF8.GetByteCount(line);

        lock (WriteLock)
        {
            try
            {
                System.IO.Directory.CreateDirectory(DirectoryPath);
                RotateIfNeeded(bytes);
                File.AppendAllText(FilePath, line, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
            }
            catch (Exception ex)
            {
                // 日志失败不能影响主流程（磁盘满/无权限等），仅写调试输出
                Debug.WriteLine($"AppLogger 写入失败: {ex.Message}");
            }
        }
    }

    private static void RotateIfNeeded(long incomingBytes)
    {
        var file = new FileInfo(FilePath);
        if (!file.Exists || file.Length + incomingBytes <= MaxFileBytes)
        {
            return;
        }

        var oldest = $"{FilePath}.{MaxBackupCount}";
        if (File.Exists(oldest))
        {
            File.Delete(oldest);
        }

        for (var i = MaxBackupCount - 1; i >= 1; i--)
        {
            var source = $"{FilePath}.{i}";
            if (File.Exists(source))
            {
                File.Move(source, $"{FilePath}.{i + 1}", overwrite: true);
            }
        }

        File.Move(FilePath, $"{FilePath}.1", overwrite: true);
    }
}
