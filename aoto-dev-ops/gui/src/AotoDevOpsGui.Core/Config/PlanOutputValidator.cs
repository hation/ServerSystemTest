namespace AotoDevOpsGui.Core.Config;

/// <summary>prepare 的输出目录可用性：不存在或已存在的空目录才可写。</summary>
public static class PlanOutputValidator
{
    public static bool IsUsable(string? outputDir)
    {
        if (string.IsNullOrWhiteSpace(outputDir))
        {
            return false;
        }

        string fullPath;
        try
        {
            fullPath = Path.GetFullPath(outputDir);
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException)
        {
            return false;
        }

        if (File.Exists(fullPath))
        {
            return false;
        }

        if (!Directory.Exists(fullPath))
        {
            return true;
        }

        try
        {
            using var entries = Directory.EnumerateFileSystemEntries(fullPath).GetEnumerator();
            return !entries.MoveNext();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return false;
        }
    }
}
