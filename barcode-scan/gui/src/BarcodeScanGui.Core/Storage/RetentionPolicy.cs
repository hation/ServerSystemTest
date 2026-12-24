using System.Globalization;

namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 输出目录下的一个批次目录。<see cref="CreatedAt"/> 优先取目录名的 <c>yyyyMMdd-HHmmss</c>
/// （兼容重名追加的 <c>-2</c> 后缀），取不到时退回目录最后写入时间。
/// </summary>
public sealed record BatchFolder(string Path, DateTime CreatedAt)
{
    /// <summary>按目录名（失败时按最后写入时间）构造批次条目。</summary>
    public static BatchFolder FromDirectory(string directory)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(directory);
        return new BatchFolder(directory, ResolveCreatedAt(directory));
    }

    private static DateTime ResolveCreatedAt(string directory)
    {
        var name = System.IO.Path.GetFileName(System.IO.Path.TrimEndingDirectorySeparator(directory));
        if (TryParseStamp(name, out var created))
        {
            return created;
        }

        return Directory.GetLastWriteTime(directory);
    }

    private static bool TryParseStamp(string name, out DateTime created)
    {
        created = default;
        if (string.IsNullOrEmpty(name))
        {
            return false;
        }

        if (DateTime.TryParseExact(
            name,
            BatchPaths.BatchTimestampFormat,
            CultureInfo.InvariantCulture,
            DateTimeStyles.None,
            out created))
        {
            return true;
        }

        // 「20261224-102657-2」这类重名目录只解析时间戳前缀。
        var stem = name.Length > BatchPaths.BatchTimestampFormat.Length
            ? name[..BatchPaths.BatchTimestampFormat.Length]
            : null;
        return stem is not null
            && DateTime.TryParseExact(
                stem,
                BatchPaths.BatchTimestampFormat,
                CultureInfo.InvariantCulture,
                DateTimeStyles.None,
                out created);
    }
}

/// <summary>
/// 清理计划：<see cref="ImagesToClear"/> 为待清空的 <c>images</c> 目录（保留 Excel），
/// <see cref="BatchesToDelete"/> 为待整批删除的批次目录，<see cref="ProtectedCount"/> 为被保护的批次数。
/// </summary>
public sealed record RetentionPlan(
    IReadOnlyList<string> ImagesToClear,
    IReadOnlyList<string> BatchesToDelete,
    int ProtectedCount);

/// <summary>
/// 保留期纯逻辑：按批次创建时间判定「只清图片」与「整批删除」。
/// 规则：天数 <c>&lt;= 0</c> 表示关闭该规则；「今天」创建的批次与当前批次永不清；
/// 整批删除优先于图片清理（同一条目不会同时出现在两份清单里）；「超过 N 天」才清理（正好 N 天保留）。
/// </summary>
public static class RetentionPolicy
{
    /// <summary>输出清理计划；结果按创建时间从旧到新排列，便于逐条处理与日志阅读。</summary>
    public static RetentionPlan Plan(
        IReadOnlyList<BatchFolder> batches,
        DateTime now,
        int imageDays,
        int batchDays,
        string? currentBatchPath)
    {
        ArgumentNullException.ThrowIfNull(batches);

        var imagesToClear = new List<string>();
        var batchesToDelete = new List<string>();
        var protectedCount = 0;

        foreach (var batch in batches.OrderBy(b => b.CreatedAt).ThenBy(b => b.Path, StringComparer.OrdinalIgnoreCase))
        {
            if (IsProtected(batch, now, currentBatchPath))
            {
                protectedCount++;
                continue;
            }

            var ageDays = (now - batch.CreatedAt).TotalDays;
            if (batchDays > 0 && ageDays > batchDays)
            {
                // 整批删除覆盖图片清理，不再单列 images 目录。
                batchesToDelete.Add(batch.Path);
            }
            else if (imageDays > 0 && ageDays > imageDays)
            {
                imagesToClear.Add(System.IO.Path.Combine(batch.Path, BatchPaths.ImagesFolderName));
            }
        }

        return new RetentionPlan(imagesToClear, batchesToDelete, protectedCount);
    }

    private static bool IsProtected(BatchFolder batch, DateTime now, string? currentBatchPath)
    {
        // 当天创建的批次一律保留，避免边采集边清理。
        if (batch.CreatedAt.Date == now.Date)
        {
            return true;
        }

        return !string.IsNullOrWhiteSpace(currentBatchPath) && SamePath(batch.Path, currentBatchPath);
    }

    private static bool SamePath(string left, string right) =>
        string.Equals(TrimPath(left), TrimPath(right), StringComparison.OrdinalIgnoreCase);

    private static string TrimPath(string path) =>
        System.IO.Path.TrimEndingDirectorySeparator(path.Trim());
}
