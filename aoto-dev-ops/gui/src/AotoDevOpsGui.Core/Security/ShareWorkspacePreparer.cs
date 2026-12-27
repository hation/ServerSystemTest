using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace AotoDevOpsGui.Core.Security;

/// <summary>共享工作区准备结果：成功时给出共享根与生效的 ISO 路径，失败时给出可展示的提示。</summary>
public sealed class ShareWorkspaceResult
{
    public bool Success { get; init; }

    public string ShareRoot { get; init; } = string.Empty;

    public string EffectiveIsoPath { get; init; } = string.Empty;

    public string Message { get; init; } = string.Empty;

    public static ShareWorkspaceResult Ok(string shareRoot, string effectiveIsoPath) =>
        new()
        {
            Success = true,
            ShareRoot = shareRoot,
            EffectiveIsoPath = effectiveIsoPath,
            Message = string.Empty,
        };

    public static ShareWorkspaceResult Fail(string message) =>
        new()
        {
            Success = false,
            Message = message,
        };
}

/// <summary>
/// 精简模式共享工作区准备：确保共享根存在，并在同卷时用硬链接把 ISO 挂到共享根下（零拷贝、不改原文件）。
/// 跨卷/非 NTFS/权限不足时不复制大文件，直接返回失败并指引改用高级设置手填 <c>share.path</c>。
/// </summary>
public sealed class ShareWorkspacePreparer
{
    public const string DefaultShareRoot = @"C:\ProgramData\AotoDevOps\share";

    private readonly string _shareRoot;
    private readonly Func<string, string, bool> _createHardLink;

    /// <param name="shareRoot">共享根目录（默认 <see cref="DefaultShareRoot"/>）。</param>
    /// <param name="createHardLink">硬链接实现：参数顺序为（新链接路径, 已存在文件路径），返回是否成功；测试可注入。</param>
    public ShareWorkspacePreparer(string shareRoot = DefaultShareRoot, Func<string, string, bool>? createHardLink = null)
    {
        if (string.IsNullOrWhiteSpace(shareRoot))
        {
            throw new ArgumentException("共享根目录不能为空。", nameof(shareRoot));
        }

        _shareRoot = shareRoot;
        _createHardLink = createHardLink ?? DefaultCreateHardLink;
    }

    /// <summary>准备共享工作区；除参数错误外不抛异常，异常统一转为失败结果。</summary>
    public ShareWorkspaceResult Prepare(string isoPath)
    {
        if (string.IsNullOrWhiteSpace(isoPath))
        {
            return ShareWorkspaceResult.Fail($"ISO 不存在：{isoPath}");
        }

        string isoFull;
        try
        {
            isoFull = Path.GetFullPath(isoPath);
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException)
        {
            return ShareWorkspaceResult.Fail($"ISO 不存在：{isoPath}");
        }

        if (!File.Exists(isoFull))
        {
            return ShareWorkspaceResult.Fail($"ISO 不存在：{isoPath}");
        }

        try
        {
            var shareRootFull = Path.GetFullPath(_shareRoot).TrimEnd('\\', '/');
            Directory.CreateDirectory(shareRootFull);

            // ISO 已在共享根内：无需再建链接，直接使用原路径。
            var isoDir = Path.GetDirectoryName(isoFull)?.TrimEnd('\\', '/') ?? string.Empty;
            if (string.Equals(isoDir, shareRootFull, StringComparison.OrdinalIgnoreCase))
            {
                return ShareWorkspaceResult.Ok(shareRootFull, isoFull);
            }

            var linkPath = Path.Combine(shareRootFull, Path.GetFileName(isoFull));
            if (Directory.Exists(linkPath))
            {
                return ShareWorkspaceResult.Fail($"共享目录存在同名目录，无法创建 ISO 链接：{linkPath}");
            }

            if (File.Exists(linkPath))
            {
                try
                {
                    File.Delete(linkPath);
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
                {
                    return ShareWorkspaceResult.Fail($"共享目录存在同名文件且无法替换：{linkPath}");
                }
            }

            if (!_createHardLink(linkPath, isoFull))
            {
                return ShareWorkspaceResult.Fail(
                    "无法在共享根建立 ISO 链接（通常因 ISO 与共享目录不在同一 NTFS 卷或权限不足）；请改用高级设置手填 share.path 与 share 账号");
            }

            return ShareWorkspaceResult.Ok(shareRootFull, linkPath);
        }
        catch (Exception ex)
        {
            return ShareWorkspaceResult.Fail($"准备共享目录失败：{ex.Message}");
        }
    }

    private static bool DefaultCreateHardLink(string linkPath, string existingPath)
    {
        if (!OperatingSystem.IsWindows())
        {
            return false;
        }

        return CreateHardLinkWindows(linkPath, existingPath);
    }

    [SupportedOSPlatform("windows")]
    private static bool CreateHardLinkWindows(string linkPath, string existingPath)
    {
        try
        {
            return CreateHardLinkW(linkPath, existingPath, IntPtr.Zero);
        }
        catch (Exception ex) when (ex is DllNotFoundException or EntryPointNotFoundException)
        {
            return false;
        }
    }

    [DllImport("kernel32.dll", EntryPoint = "CreateHardLinkW", CharSet = CharSet.Unicode, SetLastError = true, ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    [SupportedOSPlatform("windows")]
    private static extern bool CreateHardLinkW(string lpFileName, string lpExistingFileName, IntPtr lpSecurityAttributes);
}
