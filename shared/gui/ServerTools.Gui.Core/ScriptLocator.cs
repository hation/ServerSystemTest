namespace ServerTools.Gui.Core;

/// <summary>
/// 脚本/资源路径定位器：融合 h3c ScriptPaths（exe 同级直接拼接）与 aoto ScriptLocator（向上遍历父目录）。
/// 构造入参 <c>searchUpwards</c> 选择策略：
///   false =&gt; 直接以 <see cref="AppContext.BaseDirectory"/> 拼接（不校验存在性）；
///   true  =&gt; 自起始目录向上逐级查找，命中返回，未命中返回 <c>null</c>。
/// 同时支持定位<b>文件</b>（<see cref="Locate"/>）与<b>目录</b>（<see cref="LocateDirectory(string,string?)"/>、
/// 支持多候选相对路径的重载，对应 aoto FindBrandsDir 的 brands / gui/brands 逐层探测）。
/// </summary>
public sealed class ScriptLocator
{
    private readonly bool _searchUpwards;

    public ScriptLocator(bool searchUpwards) => _searchUpwards = searchUpwards;

    /// <summary>当前定位策略是否向上遍历父目录。</summary>
    public bool SearchUpwards => _searchUpwards;

    /// <summary>定位<b>文件</b>；<paramref name="baseDirectory"/> 为空时取 <see cref="AppContext.BaseDirectory"/>。
    /// <c>searchUpwards=false</c> 时直接拼接并返回全路径（不校验存在性，与 h3c ScriptPaths 一致）；
    /// <c>searchUpwards=true</c> 时自起始目录向上逐级查找，命中返回全路径，未命中返回 <c>null</c>。</summary>
    public string? Locate(string relativePath, string? baseDirectory = null)
        => LocateCore(new[] { RequirePath(relativePath) }, baseDirectory, isDirectory: false);

    /// <summary>定位<b>目录</b>；语义与 <see cref="Locate"/> 一致，仅把存在性判定换为目录：
    /// <c>searchUpwards=false</c> 直接拼接并返回全路径（不校验存在性，与 h3c ScriptPaths 的 out/backups 一致）；
    /// <c>searchUpwards=true</c> 自起始目录向上逐级查找已存在目录，未命中返回 <c>null</c>。</summary>
    public string? LocateDirectory(string relativePath, string? baseDirectory = null)
        => LocateCore(new[] { RequirePath(relativePath) }, baseDirectory, isDirectory: true);

    /// <summary>定位<b>目录</b>，支持多候选相对路径：<c>searchUpwards=true</c> 时在每一层按
    /// <paramref name="candidateRelativePaths"/> 顺序探测首个已存在目录（对应 aoto FindBrandsDir 的
    /// <c>brands</c> / <c>gui/brands</c>）；<c>searchUpwards=false</c> 时直接拼接并返回首个候选全路径（不校验存在性）。</summary>
    public string? LocateDirectory(IReadOnlyList<string> candidateRelativePaths, string? baseDirectory = null)
    {
        ArgumentNullException.ThrowIfNull(candidateRelativePaths);
        if (candidateRelativePaths.Count == 0)
        {
            throw new ArgumentException("至少需要一个候选相对路径。", nameof(candidateRelativePaths));
        }

        var candidates = new string[candidateRelativePaths.Count];
        for (var i = 0; i < candidateRelativePaths.Count; i++)
        {
            candidates[i] = RequirePath(candidateRelativePaths[i]);
        }

        return LocateCore(candidates, baseDirectory, isDirectory: true);
    }

    /// <summary>定位<b>目录</b>，支持多候选相对路径与谓词过滤：<c>searchUpwards=true</c> 时在每一层按
    /// <paramref name="candidateRelativePaths"/> 顺序探测首个<b>满足</b> <paramref name="predicate"/> 的目录
    /// （对应 aoto FindBrandsDir 的 <c>brands</c> / <c>gui/brands</c> 需含 <c>*.brand.json</c>）；
    /// <c>searchUpwards=false</c> 时直接拼接并返回首个候选全路径（不校验存在性，忽略谓词）。</summary>
    public string? LocateDirectory(IReadOnlyList<string> candidateRelativePaths, string? baseDirectory, Func<string, bool> predicate)
    {
        ArgumentNullException.ThrowIfNull(candidateRelativePaths);
        ArgumentNullException.ThrowIfNull(predicate);
        if (candidateRelativePaths.Count == 0)
        {
            throw new ArgumentException("至少需要一个候选相对路径。", nameof(candidateRelativePaths));
        }

        var candidates = new string[candidateRelativePaths.Count];
        for (var i = 0; i < candidateRelativePaths.Count; i++)
        {
            candidates[i] = RequirePath(candidateRelativePaths[i]);
        }

        return LocateCore(candidates, baseDirectory, isDirectory: true, directoryPredicate: predicate);
    }

    private string? LocateCore(IReadOnlyList<string> candidates, string? baseDirectory, bool isDirectory, Func<string, bool>? directoryPredicate = null)
    {
        var start = string.IsNullOrWhiteSpace(baseDirectory) ? AppContext.BaseDirectory : baseDirectory;

        if (!_searchUpwards)
        {
            return Path.GetFullPath(Path.Combine(start, candidates[0]));
        }

        var current = TryCreateDirectoryInfo(start);
        while (current is not null)
        {
            foreach (var candidate in candidates)
            {
                var path = Path.Combine(current.FullName, candidate);
                // 目录分支先做存在性短路，再交由可选谓词过滤（保持 aoto「存在且满足谓词」语义）。
                var hit = isDirectory
                    ? Directory.Exists(path) && (directoryPredicate is null || directoryPredicate(path))
                    : File.Exists(path);
                if (hit)
                {
                    // 归一化分隔符（与 searchUpwards=false 用 GetFullPath 的返回保持一致）。
                    return Path.GetFullPath(path);
                }
            }

            current = current.Parent;
        }

        return null;
    }

    private static string RequirePath(string relativePath)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(relativePath);
        return relativePath;
    }

    private static DirectoryInfo? TryCreateDirectoryInfo(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            return null;
        }

        try
        {
            return new DirectoryInfo(Path.GetFullPath(path));
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException or System.Security.SecurityException)
        {
            return null;
        }
    }
}
