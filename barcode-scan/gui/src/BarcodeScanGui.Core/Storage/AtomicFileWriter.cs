using System.IO;

namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 原子写：先把内容写到 <see cref="CachePaths"/> 下的临时文件，成功后再改名到目标路径。
/// 正常流程临时文件不会残留在目标目录，崩在中途也不会在输出目录留下 <c>.tmp-*</c> 半成品；
/// 跨卷时 <see cref="File.Move(string, string, bool)"/> 会失败，退化为「复制到目标同目录的同盘兄弟文件 → 改名替换」，
/// 复制中途失败不会覆盖旧的完整目标；缓存目录本身不可用时回退到目标同目录的临时文件，保证导出仍可用。
/// </summary>
public static class AtomicFileWriter
{
    /// <summary>
    /// 测试注入点：替换「移动并覆盖」的实现（默认 <see langword="null"/> = 真实 <see cref="File.Move(string,string,bool)"/>）。
    /// 注入后 <see cref="Write"/> 与 <see cref="MoveOrCopy"/> 都会走该委托，可用来模拟跨卷失败等场景。
    /// </summary>
    public static Action<string, string, bool>? MoveOverride;

    /// <summary>
    /// 写到 <paramref name="targetPath"/>：<paramref name="write"/> 负责把内容写到传给它的临时路径。
    /// 写入委托抛异常时删除临时文件并原样抛出；目标目录不可写时抛出且不留残留。
    /// </summary>
    public static void Write(string targetPath, Action<string> write)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(targetPath);
        ArgumentNullException.ThrowIfNull(write);

        var target = Path.GetFullPath(targetPath);
        var directory = Path.GetDirectoryName(target);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var temporary = CreateTemporaryPath(target);
        try
        {
            write(temporary);

            try
            {
                MoveFile(temporary, target, overwrite: true);
            }
            catch (IOException)
            {
                // cache 与目标不在同一分区时 Move 会失败：改为同盘复制 + 改名，临时文件由 finally 删掉。
                MoveOrCopy(temporary, target);
            }
        }
        finally
        {
            TryDelete(temporary);
        }
    }

    /// <summary>
    /// 跨卷回退：先 <see cref="File.Copy(string,string,bool)"/> 到目标同目录的同盘兄弟文件（<c>&lt;target&gt;.tmp-&lt;guid&gt;</c>），
    /// 再 <see cref="File.Move(string,string,bool)"/> 原名覆盖。复制中途失败不会触碰旧目标，只会留下被清理的兄弟文件；
    /// 兄弟文件在 finally 里删除，不会在目标目录残留 <c>.tmp-*</c> 半成品。
    /// </summary>
    internal static void MoveOrCopy(string temporary, string target)
    {
        var sibling = target + ".tmp-" + Guid.NewGuid().ToString("N");
        try
        {
            File.Copy(temporary, sibling, overwrite: false);
            MoveFile(sibling, target, overwrite: true);
        }
        finally
        {
            TryDelete(sibling);
        }
    }

    /// <summary>
    /// 优先在缓存目录生成临时文件；缓存目录不可用（如 <c>%TEMP%</c> 配额/权限异常，<see cref="CachePaths.CreateTempFilePath"/>
    /// 抛异常）时回退到目标同目录的 <c>tmp-*</c> 文件，保证导出仍可用（该临时文件随 finally 删除，意外遗留由定期清理兜底）。
    /// </summary>
    private static string CreateTemporaryPath(string target)
    {
        try
        {
            return CachePaths.CreateTempFilePath(Path.GetExtension(target));
        }
        catch (Exception)
        {
            return target + ".tmp-" + Guid.NewGuid().ToString("N");
        }
    }

    private static void MoveFile(string source, string destination, bool overwrite)
    {
        if (MoveOverride is not null)
        {
            MoveOverride(source, destination, overwrite);
            return;
        }

        File.Move(source, destination, overwrite);
    }

    private static void TryDelete(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                File.Delete(path);
            }
        }
        catch (Exception)
        {
            // 临时文件删不掉时留给 CacheMaintenance 的定期清理，不覆盖原始异常。
        }
    }
}