using System.Text;
using ServerRestore.Core.Model;
using ServerRestore.Core.Serialization;

namespace ServerRestore.Core.Store;

/// <summary>
/// 快照文件存储：路径固定为 <c>&lt;root&gt;/&lt;机型&gt;/&lt;SN&gt;/&lt;stage&gt;.json</c>。
/// <para>
/// 硬规则：快照只读，重采写新文件——同名（同机型/同 SN/同阶段）时自动加序号
/// （<c>P0.json</c> → <c>P0-2.json</c>），绝不覆盖上一份，否则基线会被后续采集悄悄抹掉。
/// 机型与 SN 直接来自设备上报，落盘前统一走 <see cref="PathSafe.Sanitize"/>。
/// </para>
/// </summary>
public sealed class SnapshotStore
{
    /// <summary>同名文件的序号上限（1 为无后缀），防止目录里堆积到枚举失控。</summary>
    private const int MaxAttempts = 1000;

    private readonly string _rootDir;

    /// <param name="rootDir">快照根目录，如 <c>%ProgramData%\ServerRestore\machines</c>。</param>
    public SnapshotStore(string rootDir)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(rootDir);
        _rootDir = Path.GetFullPath(rootDir);
    }

    /// <summary>
    /// 落盘一份快照，返回写出的文件全路径。同机型/同 SN/同阶段已存在时写 <c>&lt;stage&gt;-N.json</c>，
    /// 不覆盖已有文件。
    /// </summary>
    public string Save(Snapshot snapshot)
    {
        ArgumentNullException.ThrowIfNull(snapshot);

        var directory = Path.Combine(
            _rootDir,
            PathSafe.Sanitize(snapshot.Identity.Model),
            PathSafe.Sanitize(snapshot.Identity.SerialNumber));
        Directory.CreateDirectory(directory);

        var json = SnapshotJson.Serialize(snapshot);
        var stage = PathSafe.Sanitize(snapshot.Meta.Stage);

        for (var index = 1; index < MaxAttempts; index++)
        {
            var path = Path.Combine(directory, index == 1 ? $"{stage}.json" : $"{stage}-{index}.json");
            try
            {
                WriteNew(path, json);
                return path;
            }
            catch (IOException) when (File.Exists(path))
            {
                // 同名已存在：换下一个序号，绝不覆盖上一份
            }
        }

        throw new IOException($"快照保存失败：{Path.Combine(directory, stage)}.json 已存在 {MaxAttempts - 1} 份");
    }

    /// <summary>
    /// 读一份快照文件。缺域/截断的文件按损坏抛出 <see cref="System.Text.Json.JsonException"/>
    /// （校验复用 <see cref="SnapshotJson"/>），不返回"看着成功、实际什么都没采到"的空快照。
    /// </summary>
    public Snapshot Load(string path)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        return SnapshotJson.Deserialize(File.ReadAllText(path));
    }

    /// <summary>
    /// 按序列号列举快照（跨机型目录），按采集时间升序；时间戳相同的按文件路径定序，保证两次列举顺序一致。
    /// 根目录不存在时返回空列表。
    /// </summary>
    public IReadOnlyList<Snapshot> ListBySerial(string serialNumber)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(serialNumber);

        if (!Directory.Exists(_rootDir))
        {
            return Array.Empty<Snapshot>();
        }

        var serialDirName = PathSafe.Sanitize(serialNumber);
        var files = new List<string>();
        foreach (var modelDir in Directory.EnumerateDirectories(_rootDir))
        {
            var serialDir = Path.Combine(modelDir, serialDirName);
            if (Directory.Exists(serialDir))
            {
                files.AddRange(Directory.EnumerateFiles(serialDir, "*.json"));
            }
        }

        return files
            .OrderBy(path => path, StringComparer.Ordinal)
            .Select(Load)
            .OrderBy(snapshot => snapshot.Meta.CollectedAt)
            .ToList();
    }

    /// <summary>以"只在不存在时创建"的方式写文件（UTF-8 无 BOM），同名并发保存也不会互相覆盖。</summary>
    private static void WriteNew(string path, string json)
    {
        using var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        using var writer = new StreamWriter(stream, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        writer.Write(json);
    }
}
