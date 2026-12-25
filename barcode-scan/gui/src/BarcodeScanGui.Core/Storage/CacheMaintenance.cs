using System.Globalization;
using System.IO;

namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 缓存目录的定期清理：删除超过保留期（默认 7 天）的临时文件，并自底向上清掉因此变空的子目录（根目录本身保留）。
/// 只作用于传入的根目录之下；单条失败记录后继续，不中断整体清理。
/// </summary>
public static class CacheMaintenance
{
    /// <summary>失败明细最多保留的条数（超出部分只计入 <see cref="CacheCleanupResult.TotalFailureCount"/>，不展开明细）。</summary>
    public const int MaxFailures = 20;

    /// <summary>
    /// 清理结果。<see cref="DeletedFiles"/> 为已删除文件数，<see cref="DeletedDirectories"/> 为因此被清空的子目录数
    /// （根目录不计），<see cref="Failures"/> 为失败明细（最多 <see cref="MaxFailures"/> 条，不含计数说明），
    /// <see cref="TotalFailureCount"/> 为失败总数（含未列入明细的）。
    /// </summary>
    public sealed record CacheCleanupResult
    {
        public int DeletedFiles { get; }

        public int DeletedDirectories { get; }

        public IReadOnlyList<string> Failures { get; }

        public int TotalFailureCount { get; }

        /// <summary>
        /// 构造清理结果；<paramref name="totalFailureCount"/> 未给出时默认取 <paramref name="failures"/> 的条数
        /// （明细未截断时即真实失败总数）。
        /// </summary>
        public CacheCleanupResult(
            int deletedFiles,
            int deletedDirectories,
            IReadOnlyList<string> failures,
            int totalFailureCount = -1)
        {
            DeletedFiles = deletedFiles;
            DeletedDirectories = deletedDirectories;
            Failures = failures;
            TotalFailureCount = totalFailureCount >= 0 ? totalFailureCount : failures.Count;
        }
    }

    /// <summary>
    /// 删除 <paramref name="root"/> 下（含子目录内）最后写入时间早于 <paramref name="now"/> - <paramref name="age"/>
    /// 的文件，再自底向上删除空子目录（root 本身保留）。
    /// 严格早于才删，恰好等于保留期边界的不删；root 不存在返回全 0。
    /// </summary>
    /// <exception cref="ArgumentException">
    /// <paramref name="root"/> 为空、不是绝对路径、或规范化后是驱动器/路径根（拒绝在根目录上批量删除）。
    /// </exception>
    public static CacheCleanupResult DeleteOlderThan(string root, TimeSpan age, DateTime now)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(root);

        var trimmed = root.Trim();
        if (!Path.IsPathFullyQualified(trimmed))
        {
            throw new ArgumentException("缓存清理根目录必须是绝对路径：" + root, nameof(root));
        }

        var full = Path.TrimEndingDirectorySeparator(Path.GetFullPath(trimmed));
        var pathRoot = Path.GetPathRoot(full);
        if (!string.IsNullOrEmpty(pathRoot) && string.Equals(pathRoot, full, StringComparison.OrdinalIgnoreCase))
        {
            throw new ArgumentException("缓存清理根目录不能是驱动器/路径根：" + root, nameof(root));
        }

        if (!Directory.Exists(full))
        {
            return new CacheCleanupResult(0, 0, Array.Empty<string>());
        }

        var threshold = now.ToUniversalTime() - age;
        var deletedFiles = 0;
        var deletedDirectories = 0;
        var failures = new List<string>();
        var failureCount = 0;

        void RecordFailure(string path, Exception ex)
        {
            failureCount++;
            if (failures.Count < MaxFailures)
            {
                var reason = string.IsNullOrWhiteSpace(ex.Message) ? ex.GetType().Name : ex.Message;
                failures.Add(path + "：" + reason);
            }
        }

        var directories = new List<string> { full };
        var pending = new Stack<string>();
        pending.Push(full);

        while (pending.Count > 0)
        {
            var current = pending.Pop();

            string[] entries;
            try
            {
                entries = Directory.GetFileSystemEntries(current);
            }
            catch (Exception ex)
            {
                RecordFailure(current, ex);
                continue;
            }

            foreach (var entry in entries)
            {
                // 符号链接 / 联接点一律跳过：不进入、不删除，避免顺着链接删到 root 之外的内容。
                if (IsReparsePoint(entry))
                {
                    continue;
                }

                if (IsDirectory(entry))
                {
                    directories.Add(entry);
                    pending.Push(entry);
                    continue;
                }

                try
                {
                    if (File.GetLastWriteTimeUtc(entry) < threshold)
                    {
                        File.Delete(entry);
                        deletedFiles++;
                    }
                }
                catch (Exception ex)
                {
                    RecordFailure(entry, ex);
                }
            }
        }

        // 自底向上：路径越长目录越深，先删深层子目录，父目录随后才可能变空。
        foreach (var directory in directories.OrderByDescending(path => path.Length))
        {
            if (string.Equals(directory, full, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            try
            {
                if (!Directory.Exists(directory) || Directory.GetFileSystemEntries(directory).Length > 0)
                {
                    continue;
                }

                Directory.Delete(directory, recursive: false);
                deletedDirectories++;
            }
            catch (Exception ex)
            {
                RecordFailure(directory, ex);
            }
        }

        return new CacheCleanupResult(deletedFiles, deletedDirectories, failures, failureCount);
    }

    /// <summary>清理结果的中文一句话摘要，例如「删除 12 个文件（0 个失败）」；前缀「缓存清理：」由调用方在展示时拼。</summary>
    public static string Describe(CacheCleanupResult result)
    {
        ArgumentNullException.ThrowIfNull(result);

        return string.Format(
            CultureInfo.InvariantCulture,
            "删除 {0} 个文件（{1} 个失败）",
            result.DeletedFiles,
            result.TotalFailureCount);
    }

    private static bool IsDirectory(string path)
    {
        try
        {
            return (File.GetAttributes(path) & FileAttributes.Directory) != 0;
        }
        catch (Exception)
        {
            return false;
        }
    }

    private static bool IsReparsePoint(string path)
    {
        try
        {
            return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0;
        }
        catch (Exception)
        {
            return false;
        }
    }
}
