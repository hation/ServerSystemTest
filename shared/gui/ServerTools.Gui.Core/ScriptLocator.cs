namespace ServerTools.Gui.Core;

/// <summary>
/// 脚本/资源路径定位器：融合 h3c ScriptPaths（exe 同级直接拼接）与 aoto ScriptLocator（向上遍历父目录）。
/// 构造入参 <c>searchUpwards</c> 选择策略：
///   false =&gt; 直接以 <see cref="AppContext.BaseDirectory"/> 拼接；
///   true  =&gt; 自起始目录向上逐级查找。
/// </summary>
public sealed class ScriptLocator
{
    private readonly bool _searchUpwards;

    public ScriptLocator(bool searchUpwards) => _searchUpwards = searchUpwards;

    /// <summary>当前定位策略是否向上遍历父目录。</summary>
    public bool SearchUpwards => _searchUpwards;

    /// <summary>解析相对路径；<paramref name="baseDirectory"/> 为空时取 <see cref="AppContext.BaseDirectory"/>。
    /// <c>searchUpwards=false</c> 时直接拼接并返回全路径（不校验存在性，与 h3c ScriptPaths 一致）；
    /// <c>searchUpwards=true</c> 时自起始目录向上逐级查找，命中返回全路径，未命中返回 <c>null</c>。</summary>
    public string? Locate(string relativePath, string? baseDirectory = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(relativePath);
        var start = string.IsNullOrWhiteSpace(baseDirectory) ? AppContext.BaseDirectory : baseDirectory;

        if (!_searchUpwards)
        {
            return Path.GetFullPath(Path.Combine(start, relativePath));
        }

        var current = TryCreateDirectoryInfo(start);
        while (current is not null)
        {
            var candidate = Path.Combine(current.FullName, relativePath);
            if (File.Exists(candidate))
            {
                return candidate;
            }

            current = current.Parent;
        }

        return null;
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
