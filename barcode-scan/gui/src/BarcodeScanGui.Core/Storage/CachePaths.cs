using System.IO;

namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 临时文件专用缓存目录：<c>&lt;程序目录&gt;\cache</c>；程序目录不可写（如装在 Program Files）时回退
/// <c>%TEMP%\BarcodeScan\cache</c>。导出等原子写先落到这里再改名，目标目录不再残留 <c>.tmp-*</c> 半成品，
/// 遗留文件由 <see cref="CacheMaintenance"/> 按 7 天清理。
/// </summary>
public static class CachePaths
{
    public const string FolderName = "cache";

    private const string ProbeFilePrefix = "probe-";

    private static readonly Lazy<string> RootLazy = new(ResolveRoot, LazyThreadSafetyMode.ExecutionAndPublication);

    /// <summary>
    /// 缓存根目录：优先 <c>&lt;程序目录&gt;\cache</c>，探测不可写时回退 <c>%TEMP%\BarcodeScan\cache</c>。
    /// 探测只尝试建目录 + 写一个探针文件，任何异常都视为不可写，不会抛出。
    /// </summary>
    public static string Root => RootLazy.Value;

    /// <summary>建目录并返回实际路径；目录已被删除时重新建出来。</summary>
    public static string EnsureRoot()
    {
        var root = Root;
        Directory.CreateDirectory(root);
        return root;
    }

    /// <summary>
    /// 在缓存目录下生成一个不存在的临时文件路径：<c>cache\tmp-&lt;guid&gt;.&lt;extension&gt;</c>；
    /// <paramref name="extension"/> 带不带前导点都可以，空字符串表示不带扩展名。
    /// </summary>
    public static string CreateTempFilePath(string extension)
    {
        ArgumentNullException.ThrowIfNull(extension);

        var root = EnsureRoot();
        var trimmed = extension.Trim();
        var suffix = trimmed.Length == 0 ? string.Empty : "." + trimmed.TrimStart('.');
        return Path.Combine(root, "tmp-" + Guid.NewGuid().ToString("N") + suffix);
    }

    private static string ResolveRoot()
    {
        var primary = Path.Combine(AppContext.BaseDirectory, FolderName);
        if (TryEnsureWritable(primary))
        {
            return primary;
        }

        return Path.Combine(Path.GetTempPath(), BatchPaths.FallbackRootFolderName, FolderName);
    }

    /// <summary>建目录并试写一个探针文件，判断目录是否可写；任何异常都视为不可写（不抛出）。</summary>
    private static bool TryEnsureWritable(string directory)
    {
        try
        {
            Directory.CreateDirectory(directory);
            var probe = Path.Combine(directory, ProbeFilePrefix + Guid.NewGuid().ToString("N") + ".tmp");
            using (var stream = new FileStream(probe, FileMode.CreateNew, FileAccess.Write, FileShare.None, 1, FileOptions.None))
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
}
