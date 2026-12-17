using System.Text;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// worker 异常退出（非 0 退出码且不是主动关闭）时的证据落盘：
/// 把退出码与最后若干行 stderr 追加进一份文本日志，供事后排查「会话为什么没了」。
/// <para>刻意做成「只追加、永不抛」：日志是排障辅助，不能因为磁盘占用/权限问题把会话收尾流程打断。</para>
/// </summary>
public static class OrphanSessionLog
{
    /// <summary>保留的 stderr 行数上限。</summary>
    public const int StderrTailLines = 20;

    /// <summary>默认日志路径：<c>&lt;exe 目录&gt;\logs\session-host.log</c>（与 exe 旁的其它运行目录同级）。</summary>
    public static string DefaultLogPath
        => Path.Combine(AppContext.BaseDirectory, "logs", "session-host.log");

    /// <summary>
    /// 追加一条异常退出记录。所有 I/O 异常都被吞掉（返回 <c>false</c> 表示没写成），
    /// 调用方不需要也无法补救。
    /// </summary>
    /// <param name="logPath">目标文件；为 <c>null</c> 时用 <see cref="DefaultLogPath"/>。</param>
    /// <param name="exitCode">worker 退出码。</param>
    /// <param name="stderrTail">stderr 末尾若干行（可为空集合）。</param>
    /// <param name="note">附加说明（例如「空闲超时关闭」）。</param>
    public static bool Append(string? logPath, int exitCode, IEnumerable<string>? stderrTail, string? note = null)
    {
        try
        {
            var path = string.IsNullOrWhiteSpace(logPath) ? DefaultLogPath : logPath;
            var dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }

            var builder = new StringBuilder();
            builder.Append('[').Append(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")).Append("] ");
            builder.Append("session-host 异常退出：exitCode=").Append(exitCode);
            if (!string.IsNullOrWhiteSpace(note))
            {
                builder.Append("；").Append(note);
            }

            builder.AppendLine();
            if (stderrTail is not null)
            {
                foreach (var line in stderrTail)
                {
                    if (line is null)
                    {
                        continue;
                    }

                    builder.Append("    ").AppendLine(line);
                }
            }

            File.AppendAllText(path, builder.ToString(), new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
            return true;
        }
        catch
        {
            return false;
        }
    }
}
