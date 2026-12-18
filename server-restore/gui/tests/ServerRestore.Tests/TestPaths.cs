namespace ServerRestore.Tests;

/// <summary>测试用路径解析：仓库内的共享资产目录，以及一次性临时目录。</summary>
internal static class TestPaths
{
    private static readonly Lazy<string> RepoRootLazy = new(FindRepoRoot);

    public static string RepoRoot => RepoRootLazy.Value;

    public static string BrandsDir => Path.Combine(RepoRoot, "shared", "powershell", "brands");

    public static string TempDir()
    {
        var dir = Path.Combine(Path.GetTempPath(), "ServerRestore.Tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        return dir;
    }

    private static string FindRepoRoot()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            if (Directory.Exists(Path.Combine(dir.FullName, "shared", "powershell", "brands")))
            {
                return dir.FullName;
            }

            dir = dir.Parent;
        }

        throw new InvalidOperationException("找不到仓库根目录（缺少 shared/powershell/brands）");
    }
}
