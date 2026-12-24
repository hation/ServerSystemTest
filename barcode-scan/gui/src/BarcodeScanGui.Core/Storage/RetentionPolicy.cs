using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;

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
/// <see cref="BatchesToDelete"/> 为待整批删除的批次目录，<see cref="ProtectedCount"/> 为被保护的批次数，
/// <see cref="OutputRoot"/> 为本次清理的输出根目录（删除前据此复核目标位置，为空则拒绝删除）。
/// </summary>
public sealed record RetentionPlan(
    IReadOnlyList<string> ImagesToClear,
    IReadOnlyList<string> BatchesToDelete,
    int ProtectedCount,
    string? OutputRoot = null);

/// <summary>
/// 保留期纯逻辑：按批次创建时间判定「只清图片」与「整批删除」。
/// 规则：天数 <c>&lt;= 0</c> 表示关闭该规则；「今天」创建的批次与当前批次永不清；
/// 整批删除优先于图片清理（同一条目不会同时出现在两份清单里）；「超过 N 天」才清理（正好 N 天保留）。
/// 只有目录名是 <c>yyyyMMdd-HHmmss</c>（或重名追加的 <c>-N</c>）且绝对路径的目录才会进入计划，
/// 其它目录（手工建的 <c>临时资料</c>、<c>20261223-140509xyz</c>、相对路径）一律跳过。
/// </summary>
public static class RetentionPolicy
{
    private static readonly Regex BatchDirectoryNamePattern = new(
        @"^[0-9]{8}-[0-9]{6}(-[0-9]+)?$",
        RegexOptions.CultureInvariant);

    /// <summary>输出清理计划；结果按创建时间从旧到新排列，便于逐条处理与日志阅读。</summary>
    /// <param name="outputRoot">
    /// 本次清理的输出根目录，随计划携带给 <see cref="RetentionCleaner"/> 做删除前复核。
    /// 未显式给出时，若全部候选批次同属一个父目录就用该父目录；跨多个根时留空（删除端会拒绝删除）。
    /// </param>
    public static RetentionPlan Plan(
        IReadOnlyList<BatchFolder> batches,
        DateTime now,
        int imageDays,
        int batchDays,
        string? currentBatchPath,
        string? outputRoot = null)
    {
        ArgumentNullException.ThrowIfNull(batches);

        var imagesToClear = new List<string>();
        var batchesToDelete = new List<string>();
        var candidates = new List<string>();
        var protectedCount = 0;

        foreach (var batch in batches.OrderBy(b => b.CreatedAt).ThenBy(b => b.Path, StringComparer.OrdinalIgnoreCase))
        {
            if (!IsPlanCandidate(batch.Path))
            {
                // 非批次目录（名字不是时间戳、或是相对路径）不进任何清单，免得误删手工目录。
                continue;
            }

            candidates.Add(batch.Path);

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

        return new RetentionPlan(
            imagesToClear,
            batchesToDelete,
            protectedCount,
            NormalizeRoot(outputRoot) ?? SingleParentRoot(candidates));
    }

    /// <summary>候选批次同属一个父目录时返回该父目录，否则 <c>null</c>（不猜根，交给删除端 fail-closed）。</summary>
    private static string? SingleParentRoot(IReadOnlyList<string> candidates)
    {
        string? root = null;
        foreach (var candidate in candidates)
        {
            var parent = System.IO.Path.GetDirectoryName(System.IO.Path.TrimEndingDirectorySeparator(candidate));
            if (string.IsNullOrEmpty(parent))
            {
                return null;
            }

            root ??= parent;
            if (!string.Equals(root, parent, StringComparison.OrdinalIgnoreCase))
            {
                return null;
            }
        }

        return root;
    }

    private static string? NormalizeRoot(string? outputRoot) =>
        string.IsNullOrWhiteSpace(outputRoot)
            ? null
            : System.IO.Path.TrimEndingDirectorySeparator(outputRoot.Trim());

    /// <summary>是否是可清理的批次目录：绝对路径 + 目录名是批次时间戳（可带 <c>-N</c> 后缀）。</summary>
    public static bool IsPlanCandidate(string? path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            return false;
        }

        if (!System.IO.Path.IsPathFullyQualified(path.Trim()))
        {
            return false;
        }

        var name = System.IO.Path.GetFileName(System.IO.Path.TrimEndingDirectorySeparator(path.Trim()));
        return IsBatchDirectoryName(name);
    }

    /// <summary>目录名是否匹配 <c>yyyyMMdd-HHmmss</c> 或 <c>yyyyMMdd-HHmmss-N</c>，且时间戳本身合法。</summary>
    public static bool IsBatchDirectoryName(string? name)
    {
        if (string.IsNullOrEmpty(name) || !BatchDirectoryNamePattern.IsMatch(name))
        {
            return false;
        }

        var stem = name[..BatchPaths.BatchTimestampFormat.Length];
        return DateTime.TryParseExact(
            stem,
            BatchPaths.BatchTimestampFormat,
            CultureInfo.InvariantCulture,
            DateTimeStyles.None,
            out _);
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
        string.Equals(NormalizePath(left), NormalizePath(right), StringComparison.OrdinalIgnoreCase);

    /// <summary>两侧都先取绝对路径（失败回退原文），再去掉所有尾部 <c>\</c> / <c>/</c> 后比较。</summary>
    private static string NormalizePath(string path)
    {
        var text = path.Trim();

        string full;
        try
        {
            full = System.IO.Path.GetFullPath(text);
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException)
        {
            full = text;
        }

        return full.TrimEnd('\\', '/');
    }
}
