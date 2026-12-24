using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace BarcodeScanGui.Core.Storage;

/// <summary>删除动作的可注入抽象：默认实现「移入回收站」，测试注入假实现记录调用。</summary>
public interface IDeleteStrategy
{
    /// <summary>把整个目录移入回收站（不永久删除）。</summary>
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
/// </summary>
public sealed class RetentionCleaner
{
    private readonly IDeleteStrategy _delete;

    public RetentionCleaner(IDeleteStrategy delete)
    {
        _delete = delete ?? throw new ArgumentNullException(nameof(delete));
    }

    /// <summary>执行清理计划；整批删除先于图片清理，返回成功数量与失败明细。</summary>
    public RetentionResult Execute(RetentionPlan plan)
    {
        ArgumentNullException.ThrowIfNull(plan);

        var deletedImages = 0;
        var deletedBatches = 0;
        var failures = new List<RetentionFailure>();
        var failedRecords = new List<string>();

        foreach (var path in plan.BatchesToDelete)
        {
            if (TryDelete(path, failures, failedRecords))
            {
                deletedBatches++;
            }
        }

        foreach (var path in plan.ImagesToClear)
        {
            if (TryDelete(path, failures, failedRecords))
            {
                deletedImages++;
            }
        }

        return new RetentionResult(deletedImages, deletedBatches, failures, failedRecords);
    }

    private bool TryDelete(string path, List<RetentionFailure> failures, List<string> failedRecords)
    {
        if (string.IsNullOrWhiteSpace(path) || !Directory.Exists(path))
        {
            // 幂等：已被删除或本来就不存在的目录直接跳过，不计入成功数。
            return false;
        }

        try
        {
            _delete.DeleteDirectoryToRecycleBin(path);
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

/// <summary>
/// 默认删除动作：<c>SHFileOperationW</c> + <c>FOF_ALLOWUNDO</c> 把目录移入回收站（可找回，绝不永久删除）。
/// 零依赖 P/Invoke；路径不加引号，超长路径加 <c>\\?\</c> 前缀；HRESULT 非 0 时抛 <see cref="IOException"/> 由执行器记录。
/// </summary>
[SupportedOSPlatform("windows")]
public sealed class RecycleBinDeleteStrategy : IDeleteStrategy
{
    private const uint FileOperationDelete = 3;
    private const ushort FofAllowUndo = 0x0040;
    private const ushort FofNoConfirmation = 0x0010;
    private const ushort FofNoErrorUi = 0x0400;
    private const ushort FofSilent = 0x0004;
    private const int MaxNormalPathLength = 260;
    private const string LongPathPrefix = @"\\?\";

    public void DeleteDirectoryToRecycleBin(string path)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);

        var full = Path.TrimEndingDirectorySeparator(Path.GetFullPath(path));
        var target = full.Length >= MaxNormalPathLength && !full.StartsWith(LongPathPrefix, StringComparison.Ordinal)
            ? LongPathPrefix + full
            : full;

        var operation = new ShellFileOperation
        {
            wFunc = FileOperationDelete,
            pFrom = target + '\0', // 双 NUL 结尾（LPWStr 封送再补一个）
            fFlags = (ushort)(FofAllowUndo | FofNoConfirmation | FofNoErrorUi | FofSilent),
        };

        var result = SHFileOperation(ref operation);
        if (result != 0)
        {
            throw new IOException("移入回收站失败（HRESULT=0x" + result.ToString("X8") + "）：" + full);
        }

        if (operation.fAnyOperationsAborted)
        {
            throw new IOException("移入回收站被中止：" + full);
        }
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
