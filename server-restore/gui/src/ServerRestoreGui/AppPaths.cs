using System.IO;

namespace ServerRestoreGui;

/// <summary>
/// 运行期路径：登录记忆放 <c>%AppData%\ServerRestoreGui</c>（与三件套各自独立），
/// 快照库与报告放 <c>%ProgramData%\ServerRestore</c>——与 CLI 的
/// <c>CommandLine.DefaultStoreRoot</c> 同一份约定，两边看同一批快照。
/// </summary>
internal static class AppPaths
{
    /// <summary>登录记忆（login.json / login-secret.json）所在目录。</summary>
    public static string AppDataDir => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "ServerRestoreGui");

    /// <summary>快照库根目录：<c>&lt;根&gt;/&lt;机型&gt;/&lt;SN&gt;/&lt;stage&gt;.json</c>。</summary>
    public static string SnapshotRoot => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
        "ServerRestore",
        "machines");

    /// <summary>验收报告输出目录（离线校验/查看报告写这里）。</summary>
    public static string ReportsDir => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
        "ServerRestore",
        "reports");
}
