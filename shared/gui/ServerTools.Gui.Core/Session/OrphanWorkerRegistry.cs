using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 登记表的一行：<b>本进程启动过哪个 worker</b>。
/// 存在的意义只有一个：GUI 崩溃后「谁是我上次留下的孤儿」无从推断（GUI 进程没了，记录也跟着没了），
/// 所以要在启动 worker 时先把它落盘，下次启动才能定向清理。
/// </summary>
internal sealed record OrphanWorkerRecord
{
    /// <summary>worker（<c>powershell.exe</c>）的 PID。</summary>
    [JsonPropertyName("workerPid")]
    public int WorkerPid { get; init; }

    /// <summary>启动它的 GUI 进程 PID（管道名里的 PID 段也是这个值）。</summary>
    [JsonPropertyName("guiPid")]
    public int GuiPid { get; init; }

    /// <summary>裸管道名（<c>server-tools-ps-&lt;guiPid&gt;-&lt;guid&gt;</c>），只用于日志与排障。</summary>
    [JsonPropertyName("pipe")]
    public string Pipe { get; init; } = string.Empty;

    /// <summary>
    /// 登记时刻（UTC）：既是排障信息，也是 <see cref="OrphanSessionCleaner"/> 判定 PID 复用的基准
    /// （与该 PID 现在的进程启动时间比对）。<b>不要对它做时区换算</b>：比较是两侧 UTC Ticks 直比。
    /// </summary>
    [JsonPropertyName("startedUtc")]
    public DateTime StartedUtc { get; init; }
}

/// <summary>
/// 本机 worker 登记表：<c>&lt;exe 目录&gt;\logs\session-workers.jsonl</c>，每行一条 <see cref="OrphanWorkerRecord"/>。
/// <para><b>为什么不用「扫进程命令行」</b>：过滤 <c>Session-Host.ps1</c> 需要读命令行（WMI/<c>Get-CimInstance</c> 或第三方包），
/// 在 .NET 侧成本高且权限敏感；登记表是个纯文本追加，代价可忽略，且能精确区分「我启动的」与「别的实例启动的」。</para>
/// <para>三个方法<b>一律不抛</b>：登记是排障辅助，磁盘满/权限不足都不该阻断会话启动。</para>
/// </summary>
internal static class OrphanWorkerRegistry
{
    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = false,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    /// <summary>登记表路径；测试可替换（默认与 <see cref="OrphanSessionLog.DefaultLogPath"/> 同目录）。</summary>
    internal static Func<string> PathProvider { get; set; } = () => DefaultPath;

    /// <summary>默认登记表路径：<c>&lt;exe 目录&gt;\logs\session-workers.jsonl</c>。</summary>
    internal static string DefaultPath
        => Path.Combine(AppContext.BaseDirectory, "logs", "session-workers.jsonl");

    /// <summary>追加一行登记（worker 启动成功后调用）。失败静默返回。</summary>
    internal static void Register(int workerPid, int guiPid, string pipeName)
    {
        try
        {
            var path = PathProvider();
            var dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }

            var record = new OrphanWorkerRecord
            {
                WorkerPid = workerPid,
                GuiPid = guiPid,
                Pipe = pipeName ?? string.Empty,
                StartedUtc = DateTime.UtcNow,
            };

            File.AppendAllText(path, JsonSerializer.Serialize(record, Options) + "\n", SessionJsonLines.Utf8NoBom);
        }
        catch
        {
            // 登记失败不影响会话：最坏后果是崩溃后这次留下的 worker 需要人工清理
        }
    }

    /// <summary>剔除某个 worker 的登记（worker 已被主动关闭，或清理时确认已死）。失败静默返回。</summary>
    internal static void Unregister(int workerPid)
    {
        try
        {
            var path = PathProvider();
            if (!File.Exists(path))
            {
                return;
            }

            var builder = new StringBuilder();
            foreach (var line in File.ReadAllLines(path))
            {
                if (string.IsNullOrWhiteSpace(line))
                {
                    continue;
                }

                var record = TryParse(line);
                if (record is null || record.WorkerPid == workerPid)
                {
                    // 坏行随手清掉：重写后文件里只剩可解析的记录
                    continue;
                }

                builder.Append(JsonSerializer.Serialize(record, Options)).Append('\n');
            }

            WriteAtomically(path, builder.ToString());
        }
        catch
        {
            // 同 Register：登记表坏了也不该影响会话收尾
        }
    }

    /// <summary>读出全部登记；文件不存在或不可读时返回空集合，坏行跳过。</summary>
    internal static IReadOnlyList<OrphanWorkerRecord> ReadAll()
    {
        try
        {
            var path = PathProvider();
            if (!File.Exists(path))
            {
                return Array.Empty<OrphanWorkerRecord>();
            }

            var result = new List<OrphanWorkerRecord>();
            foreach (var line in File.ReadAllLines(path))
            {
                if (string.IsNullOrWhiteSpace(line))
                {
                    continue;
                }

                var record = TryParse(line);
                if (record is not null)
                {
                    result.Add(record);
                }
            }

            return result;
        }
        catch
        {
            return Array.Empty<OrphanWorkerRecord>();
        }
    }

    private static OrphanWorkerRecord? TryParse(string line)
    {
        try
        {
            return JsonSerializer.Deserialize<OrphanWorkerRecord>(line, Options);
        }
        catch
        {
            return null;
        }
    }

    /// <summary>先写同目录临时文件再替换，避免「写到一半崩溃」把登记表截断；替换失败退回直接覆盖。</summary>
    private static void WriteAtomically(string path, string content)
    {
        var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            var dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }

            File.WriteAllText(temp, content, SessionJsonLines.Utf8NoBom);
            if (File.Exists(path))
            {
                File.Replace(temp, path, destinationBackupFileName: null);
            }
            else
            {
                File.Move(temp, path);
            }
        }
        catch
        {
            try
            {
                if (File.Exists(temp))
                {
                    File.Delete(temp);
                }
            }
            catch
            {
                // 临时文件删不掉也没别的办法
            }

            File.WriteAllText(path, content, SessionJsonLines.Utf8NoBom);
        }
    }
}
