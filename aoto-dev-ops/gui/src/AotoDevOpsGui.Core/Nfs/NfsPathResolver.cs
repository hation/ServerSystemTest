namespace AotoDevOpsGui.Core.Nfs;

/// <summary>
/// NFS 导出路径解析：只允许访问导出根以内的路径，拒绝 <c>..</c>、反斜杠、绝对路径、符号链接/联接点与空名。
/// 相对路径统一使用 <c>/</c> 分隔，导出根为 <c>""</c>。
/// </summary>
public sealed class NfsPathResolver
{
    private readonly string _rootPath;
    private readonly string _exportName;

    public NfsPathResolver(string rootPath, string exportName)
    {
        if (string.IsNullOrWhiteSpace(rootPath))
        {
            throw new ArgumentException("导出根目录不能为空。", nameof(rootPath));
        }

        _rootPath = NormalizeRoot(Path.GetFullPath(rootPath));
        _exportName = (exportName ?? string.Empty).Trim().Trim('/');
    }

    public string RootPath => _rootPath;

    public string ExportName => _exportName;

    /// <summary>
    /// 解析 MOUNT MNT 的 dirpath：接受 <c>/</c>、<c>/export</c>、<c>/export/...</c>；
    /// 空路径与 <c>/</c> 按导出根处理；越界、<c>..</c>、反斜杠、非导出前缀返回 false。
    /// </summary>
    public bool TryResolveMount(string dirPath, out string relativePath)
    {
        relativePath = string.Empty;
        var path = dirPath ?? string.Empty;
        if (path.Length == 0 || path == "/")
        {
            return true;
        }

        if (path[0] != '/')
        {
            return false;
        }

        if (path.Contains('\\') || path.Contains('\0'))
        {
            return false;
        }

        var segments = new List<string>();
        foreach (var segment in path.Split('/'))
        {
            if (segment.Length == 0)
            {
                continue;
            }

            if (!IsValidName(segment))
            {
                return false;
            }

            segments.Add(segment);
        }

        if (segments.Count == 0)
        {
            return true;
        }

        if (_exportName.Length > 0)
        {
            if (!string.Equals(segments[0], _exportName, StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }

            segments.RemoveAt(0);
        }

        var candidate = string.Join('/', segments);
        if (!TryGetFullPath(candidate, out _))
        {
            return false;
        }

        relativePath = candidate;
        return true;
    }

    /// <summary>
    /// 解析 LOOKUP 的子项名：名字含 <c>/</c>、<c>\</c>、<c>..</c>、<c>:</c> 或为空时返回 false；
    /// 仅当子项在文件系统中存在（且不是符号链接/联接点）时返回 true。
    /// </summary>
    public bool TryResolveChild(string dirRelative, string name, out string childRelative, out bool isDirectory)
    {
        childRelative = string.Empty;
        isDirectory = false;
        if (!IsValidName(name))
        {
            return false;
        }

        if (!IsValidRelativePath(dirRelative))
        {
            return false;
        }

        var candidate = string.IsNullOrEmpty(dirRelative) ? name : dirRelative + "/" + name;
        if (!TryGetFullPath(candidate, out var fullPath))
        {
            return false;
        }

        if (Directory.Exists(fullPath))
        {
            childRelative = candidate;
            isDirectory = true;
            return true;
        }

        if (File.Exists(fullPath))
        {
            childRelative = candidate;
            isDirectory = false;
            return true;
        }

        return false;
    }

    /// <summary>把相对路径拼到导出根并做前缀校验；越界或非法时抛出 <see cref="ArgumentException"/>。</summary>
    public string GetFullPath(string relativePath)
    {
        if (!TryGetFullPath(relativePath, out var fullPath))
        {
            throw new ArgumentException($"路径越界或非法：{relativePath}", nameof(relativePath));
        }

        return fullPath;
    }

    private bool TryGetFullPath(string relativePath, out string fullPath)
    {
        fullPath = _rootPath;
        var rel = relativePath ?? string.Empty;
        if (!IsValidRelativePath(rel))
        {
            return false;
        }

        if (rel.Length == 0)
        {
            return true;
        }

        var combined = Path.Combine(_rootPath, rel.Replace('/', Path.DirectorySeparatorChar));
        string candidate;
        try
        {
            candidate = Path.GetFullPath(combined);
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException)
        {
            return false;
        }

        if (!IsUnderRoot(candidate))
        {
            return false;
        }

        // 逐级检查符号链接/联接点，防止通过重解析点逃逸导出根
        var current = _rootPath;
        foreach (var segment in rel.Split('/'))
        {
            current = Path.Combine(current, segment);
            if (IsReparsePoint(current))
            {
                return false;
            }
        }

        fullPath = candidate;
        return true;
    }

    private bool IsUnderRoot(string fullPath)
    {
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        if (string.Equals(fullPath, _rootPath, comparison))
        {
            return true;
        }

        var prefix = _rootPath.EndsWith(Path.DirectorySeparatorChar)
            ? _rootPath
            : _rootPath + Path.DirectorySeparatorChar;
        return fullPath.StartsWith(prefix, comparison);
    }

    private static bool IsValidRelativePath(string relativePath)
    {
        if (string.IsNullOrEmpty(relativePath))
        {
            return true;
        }

        if (relativePath[0] == '/' || relativePath.Contains('\\') || relativePath.Contains(':'))
        {
            return false;
        }

        foreach (var segment in relativePath.Split('/'))
        {
            if (segment.Length == 0 || !IsValidName(segment))
            {
                return false;
            }
        }

        return true;
    }

    /// <summary>
    /// 单个路径段 / 文件名的统一合法性规则（MNT 路径段、LOOKUP 名称共用）：
    /// 拒绝空名、<c>.</c>、<c>..</c>、含 <c>..</c>、结尾点/空格、控制字符及 <c>\ / : * ? " &lt; &gt; |</c>。
    /// </summary>
    public static bool IsValidName(string? name)
    {
        if (string.IsNullOrEmpty(name) || name == "." || name == "..")
        {
            return false;
        }

        if (name.Contains("..", StringComparison.Ordinal))
        {
            return false;
        }

        if (name.EndsWith('.') || name.EndsWith(' '))
        {
            return false;
        }

        foreach (var ch in name)
        {
            if (ch < 0x20 || ch == 0x7F)
            {
                return false;
            }

            if (ch is '\\' or '/' or ':' or '*' or '?' or '"' or '<' or '>' or '|')
            {
                return false;
            }
        }

        return true;
    }

    private static bool IsReparsePoint(string fullPath)
    {
        try
        {
            var attributes = File.GetAttributes(fullPath);
            return (attributes & FileAttributes.ReparsePoint) != 0;
        }
        catch (FileNotFoundException)
        {
            return false;
        }
        catch (DirectoryNotFoundException)
        {
            return false;
        }
        catch (IOException)
        {
            return false;
        }
        catch (UnauthorizedAccessException)
        {
            return false;
        }
    }

    private static string NormalizeRoot(string fullPath)
    {
        var trimmed = fullPath.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (trimmed.Length == 0 || trimmed.EndsWith(':'))
        {
            return fullPath;
        }

        return trimmed;
    }
}
