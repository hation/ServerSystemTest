using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace BarcodeScanGui.Core.Storage;

/// <summary>删除动作的可注入抽象：默认实现「移入回收站」，测试注入假实现记录调用。</summary>
public interface IDeleteStrategy
{
    /// <summary>把整个目录移入回收站；正常情况下可从回收站恢复。</summary>
    void DeleteDirectoryToRecycleBin(string path);
}

/// <summary>单条删除失败：<see cref="Path"/> 为被删目录，<see cref="Reason"/> 为失败原因。</summary>
public sealed record RetentionFailure(string Path, string Reason);

/// <summary>
/// 清理执行结果。<see cref="DeletedImages"/> 为已清空的 images 目录数（一个批次算一条记录），
/// <see cref="DeletedBatches"/> 为已整批删除的目录数；失败逐条记录且不中断。
/// </summary>
public sealed record RetentionResult(
    int DeletedImages,
    int DeletedBatches,
    IReadOnlyList<RetentionFailure> Failures,
    IReadOnlyList<string> FailedRecords);

/// <summary>
/// 清理执行器：按计划逐条删除，单条失败只记录不中断；目录不存在视为已清理（幂等）。
/// 删除前再校验目标位于输出根目录之下（防止计划被篡改后删到别处），不满足则记失败并跳过。
/// </summary>
public sealed class RetentionCleaner
{
    private readonly IDeleteStrategy _delete;
    private readonly string? _outputRoot;

    public RetentionCleaner(IDeleteStrategy delete)
        : this(delete, null)
    {
    }

    /// <param name="delete">删除动作。</param>
    /// <param name="outputRoot">输出根目录；为空时回退 <see cref="RetentionPlan.OutputRoot"/>，两者都没有则拒绝删除。</param>
    public RetentionCleaner(IDeleteStrategy delete, string? outputRoot)
    {
        _delete = delete ?? throw new ArgumentNullException(nameof(delete));
        _outputRoot = NormalizeRoot(outputRoot);
    }

    /// <summary>执行清理计划；整批删除先于图片清理，返回成功数量与失败明细。</summary>
    public RetentionResult Execute(RetentionPlan plan)
    {
        ArgumentNullException.ThrowIfNull(plan);

        var root = _outputRoot ?? NormalizeRoot(plan.OutputRoot);
        var deletedImages = 0;
        var deletedBatches = 0;
        var failures = new List<RetentionFailure>();
        var failedRecords = new List<string>();

        foreach (var path in plan.BatchesToDelete)
        {
            if (TryDelete(path, root, failures, failedRecords))
            {
                deletedBatches++;
            }
        }

        foreach (var path in plan.ImagesToClear)
        {
            if (TryDelete(path, root, failures, failedRecords))
            {
                deletedImages++;
            }
        }

        return new RetentionResult(deletedImages, deletedBatches, failures, failedRecords);
    }

    /// <summary>
    /// 删除前的路径护栏：解析为绝对路径，并要求其位于 <paramref name="outputRoot"/> 之下且不等于根自身。
    /// 不满足时返回 <c>false</c> 并给出中文原因，由调用方记入失败清单后跳过。
    /// </summary>
    public static bool TryResolveTarget(string path, string? outputRoot, out string target, out string reason)
    {
        target = string.Empty;
        reason = string.Empty;

        if (string.IsNullOrWhiteSpace(path))
        {
            reason = "路径为空，跳过删除。";
            return false;
        }

        string full;
        try
        {
            full = Path.TrimEndingDirectorySeparator(Path.GetFullPath(path.Trim()));
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException)
        {
            reason = "路径无法解析（" + ex.Message + "），跳过删除。";
            return false;
        }

        if (!Path.IsPathFullyQualified(full))
        {
            reason = "路径不是绝对路径，跳过删除。";
            return false;
        }

        var root = NormalizeRoot(outputRoot);
        if (root is null)
        {
            reason = "缺少输出根目录，无法校验目标位置，跳过删除。";
            return false;
        }

        if (string.Equals(root, full, StringComparison.OrdinalIgnoreCase))
        {
            reason = "目标是输出根目录自身，跳过删除。";
            return false;
        }

        var prefix = root + Path.DirectorySeparatorChar;
        if (!full.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
        {
            reason = "目标不在输出根目录之下，跳过删除。";
            return false;
        }

        target = full;
        return true;
    }

    /// <summary>把根目录规范成绝对路径并去掉尾部斜杠；空值或非绝对路径返回 <c>null</c>。</summary>
    private static string? NormalizeRoot(string? outputRoot)
    {
        if (string.IsNullOrWhiteSpace(outputRoot))
        {
            return null;
        }

        string full;
        try
        {
            full = Path.GetFullPath(outputRoot.Trim());
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException)
        {
            return null;
        }

        full = full.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (full.Length == 0 || !Path.IsPathFullyQualified(full))
        {
            return null;
        }

        return full;
    }

    private bool TryDelete(
        string path,
        string? outputRoot,
        List<RetentionFailure> failures,
        List<string> failedRecords)
    {
        if (string.IsNullOrWhiteSpace(path) || !Directory.Exists(path))
        {
            // 幂等：已被删除或本来就不存在的目录直接跳过，不计入成功数。
            return false;
        }

        if (!TryResolveTarget(path, outputRoot, out var target, out var reason))
        {
            failures.Add(new RetentionFailure(path, reason));
            failedRecords.Add(path);
            return false;
        }

        try
        {
            _delete.DeleteDirectoryToRecycleBin(target);
            return true;
        }
        catch (Exception ex)
        {
            failures.Add(new RetentionFailure(path, ex.Message));
            failedRecords.Add(path);
            return false;
        }
    }
}

/// <summary>一次 shell 删除请求（抽出便于测试断言 flags 与 pFrom 契约）。</summary>
/// <param name="Flags">SHFileOperation 的 <c>fFlags</c>。</param>
/// <param name="SourceList"><c>pFrom</c> 取值（绝对路径 + 双 NUL 结尾）。</param>
/// <param name="TargetPath">删除目标绝对路径，仅用于报错文案。</param>
public readonly record struct ShellDeleteRequest(ushort Flags, string SourceList, string TargetPath);

/// <summary>
/// 默认删除动作：<c>SHFileOperationW</c> + <c>FOF_ALLOWUNDO</c> 把目录移入回收站，正常情况下可从回收站恢复。
/// 无法回收时用 <c>FOF_WANTNUKEWARNING</c> 让系统弹确认，用户可取消；卷类型不是本地固定盘、或 shell 返回非 0
/// 一律抛 <see cref="IOException"/> 由执行器记失败（不会退化成静默直删）。
/// 刻意不加 <c>\\?\</c> 长路径前缀：SHFileOperation 不接受该前缀，超长路径宁可失败。
/// </summary>
[SupportedOSPlatform("windows")]
public sealed class RecycleBinDeleteStrategy : IDeleteStrategy
{
    /// <summary>wFunc：删除。</summary>
    private const uint FileOperationDelete = 3;

    private const ushort FofSilent = 0x0004;
    private const ushort FofAllowUndo = 0x0040;
    private const ushort FofNoErrorUi = 0x0400;
    private const ushort FofWantNukeWarning = 0x4000;

    /// <summary>
    /// 删除标志：<c>FOF_ALLOWUNDO</c>（优先移入回收站）+ <c>FOF_WANTNUKEWARNING</c>（只能永久删除时弹确认，用户可取消）
    /// + <c>FOF_NOERRORUI</c> + <c>FOF_SILENT</c>；刻意不带 <c>FOF_NOCONFIRMATION</c>。
    /// </summary>
    public const ushort DeleteFlags = FofAllowUndo | FofWantNukeWarning | FofNoErrorUi | FofSilent;

    private readonly Func<string, DriveType> _resolveDriveType;
    private readonly Func<ShellDeleteRequest, int> _shellDelete;

    public RecycleBinDeleteStrategy()
        : this(null, null)
    {
    }

    /// <param name="resolveDriveType">目标卷类型判定；默认走 <see cref="DriveInfo.DriveType"/>。</param>
    /// <param name="shellDelete">实际删除调用（返回 SHFileOperation 结果码）；默认走 P/Invoke。</param>
    public RecycleBinDeleteStrategy(
        Func<string, DriveType>? resolveDriveType,
        Func<ShellDeleteRequest, int>? shellDelete)
    {
        _resolveDriveType = resolveDriveType ?? ResolveDriveType;
        _shellDelete = shellDelete ?? ShellDelete;
    }

    /// <summary>构造一次删除请求：绝对路径（去尾部斜杠、不加 <c>\\?\</c> 前缀）+ 双 NUL 结尾的 <c>pFrom</c>。</summary>
    public static ShellDeleteRequest BuildRequest(string path)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);

        var target = Path.TrimEndingDirectorySeparator(Path.GetFullPath(path.Trim()));
        return new ShellDeleteRequest(DeleteFlags, target + "\0\0", target);
    }

    /// <summary>shell 结果码非 0 转 <see cref="IOException"/>（含 HRESULT 与目标路径）。</summary>
    public static void ThrowIfOperationFailed(int result, string path)
    {
        if (result == 0)
        {
            return;
        }

        throw new IOException(
            "移入回收站失败（HRESULT=0x" + result.ToString("X8", CultureInfo.InvariantCulture) + "）：" + path);
    }

    /// <summary>用户取消 / 操作被中止转 <see cref="IOException"/>。</summary>
    public static void ThrowIfAborted(bool aborted, string path)
    {
        if (aborted)
        {
            throw new IOException("移入回收站被中止：" + path);
        }
    }

    /// <summary>卷类型不是本地固定盘（U 盘、网络盘、光驱、未知）一律拒绝删除。</summary>
    public static void ThrowIfVolumeNotFixed(DriveType driveType, string path)
    {
        if (driveType != DriveType.Fixed)
        {
            throw new IOException(
                "目标不在本地固定盘（" + driveType.ToString() + "），跳过删除以保留数据：" + path);
        }
    }

    /// <inheritdoc />
    public void DeleteDirectoryToRecycleBin(string path)
    {
        var request = BuildRequest(path);
        ThrowIfVolumeNotFixed(_resolveDriveType(request.TargetPath), request.TargetPath);
        ThrowIfOperationFailed(_shellDelete(request), request.TargetPath);
    }

    private static DriveType ResolveDriveType(string path)
    {
        try
        {
            var root = Path.GetPathRoot(path);
            return string.IsNullOrEmpty(root) ? DriveType.Unknown : new DriveInfo(root).DriveType;
        }
        catch (Exception ex) when (ex is ArgumentException or IOException or UnauthorizedAccessException)
        {
            return DriveType.Unknown;
        }
    }

    private static int ShellDelete(ShellDeleteRequest request)
    {
        var operation = new ShellFileOperation
        {
            wFunc = FileOperationDelete,
            pFrom = request.SourceList,
            fFlags = request.Flags,
        };

        var result = SHFileOperation(ref operation);
        if (result == 0)
        {
            ThrowIfAborted(operation.fAnyOperationsAborted, request.TargetPath);
        }

        return result;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct ShellFileOperation
    {
        public IntPtr hwnd;
        public uint wFunc;
        [MarshalAs(UnmanagedType.LPWStr)] public string pFrom;
        [MarshalAs(UnmanagedType.LPWStr)] public string? pTo;
        public ushort fFlags;
        [MarshalAs(UnmanagedType.Bool)] public bool fAnyOperationsAborted;
        public IntPtr hNameMappings;
        [MarshalAs(UnmanagedType.LPWStr)] public string? lpszProgressTitle;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHFileOperationW", SetLastError = false)]
    private static extern int SHFileOperation(ref ShellFileOperation fileOperation);
}
