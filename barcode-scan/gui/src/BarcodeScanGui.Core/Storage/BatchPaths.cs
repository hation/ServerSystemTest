using System.Globalization;
using System.IO;

namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 批次输出目录的解析与命名：<c>&lt;程序目录&gt;\output\&lt;yyyyMMdd-HHmmss&gt;\</c>，不可写时回退
/// 「我的文档\BarcodeScan」（跟随系统文档目录，兼容 OneDrive 重定向与本地化目录名）。目录内含 <c>images\</c> 与 Excel。
/// </summary>
public static class BatchPaths
{
    public const string OutputFolderName = "output";
    public const string ImagesFolderName = "images";
    public const string BatchTimestampFormat = "yyyyMMdd-HHmmss";
    public const string ExcelFilePrefix = "扫码结果";
    public const string FallbackRootFolderName = "BarcodeScan";
    public const int MaxDirectoryAttempts = 100;

    private const string WriteProbeFileName = ".write-test";

    // 同一进程内连续开批次（毫秒级）也可能撞名，需要串行化「判重 + 建目录」。
    private static readonly object CreateLock = new();

    /// <summary>默认候选根目录：程序目录下 <c>output</c> 优先，其次「我的文档\BarcodeScan」。</summary>
    public static IReadOnlyList<string> DefaultCandidates() => new[]
    {
        Path.Combine(AppContext.BaseDirectory, OutputFolderName),
        Path.Combine(FallbackDocuments(), FallbackRootFolderName),
    };

    /// <summary>系统「文档」目录：优先外壳解析（能跟随 OneDrive 重定向与本地化名称），取不到时退回用户目录下 Documents。</summary>
    private static string FallbackDocuments()
    {
        var documents = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        if (!string.IsNullOrWhiteSpace(documents))
        {
            return documents;
        }

        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Documents");
    }

    /// <summary>实际输出根目录：逐级试探候选目录的写权限，全部不可写时返回最后一个候选（由上层报错）。</summary>
    public static string ResolveOutputRoot() => ResolveOutputRoot(DefaultCandidates());

    /// <inheritdoc cref="ResolveOutputRoot()"/>
    public static string ResolveOutputRoot(IReadOnlyList<string> candidates)
    {
        ArgumentNullException.ThrowIfNull(candidates);

        string? last = null;
        foreach (var candidate in candidates)
        {
            if (string.IsNullOrWhiteSpace(candidate))
            {
                continue;
            }

            last = candidate;
            if (IsWritableDirectory(candidate))
            {
                return candidate;
            }
        }

        return last ?? throw new ArgumentException("没有可用的输出目录候选。", nameof(candidates));
    }

    /// <summary>建目录并试写一个探针文件，判断目录是否可写；任何异常都视为不可写。</summary>
    public static bool IsWritableDirectory(string directory)
    {
        if (string.IsNullOrWhiteSpace(directory))
        {
            return false;
        }

        try
        {
            Directory.CreateDirectory(directory);
            var probe = Path.Combine(directory, WriteProbeFileName);
            using (var stream = new FileStream(probe, FileMode.Create, FileAccess.Write, FileShare.None, 1, FileOptions.None))
            {
                stream.Write(new byte[] { 1 }, 0, 1);
            }

            File.Delete(probe);
            return true;
        }
        catch (Exception)
        {
            return false;
        }
    }

    /// <summary>在 <paramref name="root"/> 下建批次目录（含 <c>images\</c>），重名自动追加 <c>-2</c>、<c>-3</c>…</summary>
    public static string CreateBatchDirectory(string root, DateTime now)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(root);
        Directory.CreateDirectory(root);

        lock (CreateLock)
        {
            for (var attempt = 1; attempt <= MaxDirectoryAttempts; attempt++)
            {
                var name = BatchDirectoryName(now, attempt);
                var directory = Path.Combine(root, name);
                if (Directory.Exists(directory))
                {
                    continue;
                }

                Directory.CreateDirectory(directory);
                Directory.CreateDirectory(Path.Combine(directory, ImagesFolderName));
                return directory;
            }
        }

        throw new IOException("无法创建批次目录，请检查输出目录是否可写：" + root);
    }

    /// <summary>TEMP 下本工具的批次临时根目录：<c>%TEMP%\BarcodeScan</c>。</summary>
    public static string TempRoot() => Path.Combine(Path.GetTempPath(), FallbackRootFolderName);

    /// <summary>
    /// 进程启动时清理 <c>%TEMP%\BarcodeScan</c> 下旧进程遗留的批次临时目录：
    /// 只删最后写入时间早于 <paramref name="minimumAge"/> 的目录（避免误删同时运行的另一个实例），删不掉的忽略。
    /// </summary>
    /// <returns>成功删除的目录个数。</returns>
    public static int CleanupStaleTempDirectories(TimeSpan? minimumAge = null, string? root = null)
    {
        var directory = root ?? TempRoot();
        if (!Directory.Exists(directory))
        {
            return 0;
        }

        var age = minimumAge ?? TimeSpan.FromDays(1);
        var deleted = 0;
        foreach (var child in Directory.EnumerateDirectories(directory))
        {
            try
            {
                if (DateTime.Now - Directory.GetLastWriteTime(child) < age)
                {
                    continue;
                }

                Directory.Delete(child, recursive: true);
                deleted++;
            }
            catch (Exception)
            {
                // 被占用/无权限的目录留给下次启动或系统清理。
            }
        }

        return deleted;
    }

    /// <summary>批次目录名（纯函数）：首次 <c>yyyyMMdd-HHmmss</c>，重名 <c>yyyyMMdd-HHmmss-2</c>…</summary>
    public static string BatchDirectoryName(DateTime now, int attempt)
    {
        var stamp = now.ToString(BatchTimestampFormat, CultureInfo.InvariantCulture);
        if (attempt <= 1)
        {
            return stamp;
        }

        return string.Format(CultureInfo.InvariantCulture, "{0}-{1}", stamp, attempt);
    }

    /// <summary>Excel 文件名（纯函数）：<c>扫码结果-&lt;yyyyMMdd-HHmmss&gt;.xlsx</c>。</summary>
    public static string ExcelFileName(DateTime now) => string.Format(
        CultureInfo.InvariantCulture,
        "{0}-{1}.xlsx",
        ExcelFilePrefix,
        now.ToString(BatchTimestampFormat, CultureInfo.InvariantCulture));

    /// <inheritdoc cref="ExcelFileName(DateTime)"/>
    public static string ExcelPath(string batchDirectory, DateTime now)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(batchDirectory);
        return Path.Combine(batchDirectory, ExcelFileName(now));
    }
}
