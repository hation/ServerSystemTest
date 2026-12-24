using System.Globalization;
using System.IO;
using System.Text;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Core.Diagnostics;

/// <summary>
/// 单张图的解码诊断日志条目（<c>%AppData%\BarcodeScanGui\decode.log</c> 一行）。
/// 只放解码事实（尺寸/阶段命中/耗时），不含 token、不含码内容，可直接给现场排查用。
/// </summary>
public sealed record DecodeLogEntry(
    DateTime Timestamp,
    string BatchName,
    string FileName,
    int SourceWidth,
    int SourceHeight,
    int DecodeWidth,
    int DecodeHeight,
    IReadOnlyList<DecodeStage>? Stages,
    int GridTilesScanned,
    long ElapsedMs,
    int HitCount)
{
    /// <summary>是否走了网格兜底（任一网格级实际扫描过块）。</summary>
    public bool GridUsed => GridTilesScanned > 0;
}

/// <summary>
/// 解码诊断日志的纯逻辑：行格式、按天滚动的保留规则、日志路径拼接，以及一个不抛异常的同步追加写入器。
/// 放在 Core（不引用 WPF），由 net8.0 测试工程直接覆盖。
/// </summary>
public static class DecodeLog
{
    /// <summary>日志文件名（与 <c>session.log</c> 同目录）。</summary>
    public const string FileName = "decode.log";

    /// <summary>保留天数：最后一次写入超过该天数的日志在下次写入前删除重开（按天滚动）。</summary>
    public const int RetentionDays = 7;

    /// <summary>一条日志的完整文本（单行、无换行）：时间、批次、文件名、原/解码尺寸、各阶段命中数、是否走网格、耗时、最终命中数。</summary>
    public static string Format(DecodeLogEntry entry)
    {
        ArgumentNullException.ThrowIfNull(entry);

        var stages = entry.Stages is { Count: > 0 }
            ? string.Join(",", entry.Stages.Select(FormatStage))
            : "-";

        return string.Format(
            CultureInfo.InvariantCulture,
            "[{0:yyyy-MM-dd HH:mm:ss}] batch={1} file={2} src={3}x{4} decode={5}x{6} grid={7} tiles={8} stages={9} elapsed={10}ms hits={11}",
            entry.Timestamp,
            entry.BatchName,
            entry.FileName,
            entry.SourceWidth,
            entry.SourceHeight,
            entry.DecodeWidth,
            entry.DecodeHeight,
            entry.GridUsed ? "yes" : "no",
            entry.GridTilesScanned,
            stages,
            entry.ElapsedMs,
            entry.HitCount);
    }

    /// <summary>日志是否该滚动（重开）：以文件名/最后写入日期计龄，达到 <see cref="RetentionDays"/> 天即到期；文件时间在未来的不清理。</summary>
    public static bool ShouldRoll(DateTime now, DateTime fileDate) =>
        now.Date - fileDate.Date >= TimeSpan.FromDays(RetentionDays);

    /// <summary>日志绝对路径：<c>&lt;root&gt;\decode.log</c>（root 为 <c>%AppData%\BarcodeScanGui</c>）。</summary>
    public static string LogPath(string root)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(root);
        return Path.Combine(root, FileName);
    }

    private static string FormatStage(DecodeStage stage) => string.Format(
        CultureInfo.InvariantCulture,
        "{0}({1}x{2}):{3}",
        stage.Name,
        stage.Width,
        stage.Height,
        stage.Hits);
}

/// <summary>
/// 解码日志写入器：单锁 + 常开 <see cref="FileStream"/> 同步追加（不每张图开关文件），写盘失败只计数不抛，
/// 保证日志不影响识别吞吐。首次写入（及跨天后）按 <see cref="DecodeLog.ShouldRoll"/> 滚动清理。
/// </summary>
public sealed class DecodeLogWriter : IDisposable
{
    private static readonly Encoding Utf8NoBom = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);

    private readonly string _directory;
    private readonly object _sync = new();
    private StreamWriter? _writer;
    private DateTime _rolledDate = DateTime.MinValue;
    private int _failures;

    /// <param name="directory">日志目录（不存在会自动创建），如 <c>%AppData%\BarcodeScanGui</c>。</param>
    public DecodeLogWriter(string directory)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(directory);
        _directory = directory;
        Path = DecodeLog.LogPath(directory);
    }

    /// <summary>本写入器对应的日志文件路径。</summary>
    public string Path { get; }

    /// <summary>写盘失败次数（日志写失败不影响识别，只累计供排查）。</summary>
    public int FailureCount => Volatile.Read(ref _failures);

    /// <summary>追加一条日志；任何 IO 异常都被吞掉并计数。</summary>
    public void Write(DecodeLogEntry entry)
    {
        ArgumentNullException.ThrowIfNull(entry);

        var line = DecodeLog.Format(entry);
        lock (_sync)
        {
            try
            {
                RollIfNeeded(entry.Timestamp);
                _writer ??= OpenStream();
                _writer.WriteLine(line);
                _writer.Flush();
            }
            catch (Exception)
            {
                Interlocked.Increment(ref _failures);
                // 句柄可能已损坏（磁盘满/被独占）：关掉，下次写入重开。
                CloseStream();
            }
        }
    }

    public void Dispose()
    {
        lock (_sync)
        {
            CloseStream();
        }
    }

    private StreamWriter OpenStream()
    {
        Directory.CreateDirectory(_directory);
        var stream = new FileStream(Path, FileMode.Append, FileAccess.Write, FileShare.ReadWrite);
        return new StreamWriter(stream, Utf8NoBom);
    }

    private void RollIfNeeded(DateTime now)
    {
        if (_rolledDate == now.Date)
        {
            return;
        }

        _rolledDate = now.Date;
        if (!File.Exists(Path) || !DecodeLog.ShouldRoll(now, File.GetLastWriteTime(Path)))
        {
            return;
        }

        CloseStream();
        File.Delete(Path);
    }

    private void CloseStream()
    {
        var writer = _writer;
        _writer = null;
        if (writer is null)
        {
            return;
        }

        try
        {
            writer.Dispose();
        }
        catch (Exception)
        {
            // 关流失败（句柄已坏）无需上报：文件下次写入会重开。
        }
    }
}
