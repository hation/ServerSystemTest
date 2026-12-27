using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;

namespace AotoDevOpsGui.Core.Nfs;

/// <summary>解析后的 <c>--nfs-server</c> 命令行参数。</summary>
internal sealed class NfsServerHostArguments
{
    public string? RootPath { get; set; }

    public string? ExportName { get; set; }

    public List<string> AllowedIps { get; } = new();

    public string? ReadyFile { get; set; }

    public string? LogFile { get; set; }

    public string? BindAddress { get; set; }

    public int NfsPort { get; set; } = 2049;

    public int MountPort { get; set; } = 20048;

    public int RpcbindPort { get; set; } = 111;
}

/// <summary>
/// GUI exe 的 NFS 宿主入口（<c>AotoDevOpsGui.exe --nfs-server ...</c>）：
/// 解析参数 → 启动 <see cref="NfsServer"/> → 写 ready 文件并阻塞，直到进程被终止。
/// </summary>
public static class NfsServerHost
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    public static int Run(string[] args, Action<string>? log = null)
        => RunCore(args, log, CancellationToken.None);

    internal static int RunCore(string[] args, Action<string>? log, CancellationToken ct)
    {
        var logFile = FindOptionValue(args, "--log-file");
        var readyFile = FindOptionValue(args, "--ready-file");
        var logLock = new object();
        StreamWriter? logWriter = null;
        var logWriterFailed = false;
        NfsServer? server = null;

        void WriteLog(string line)
        {
            lock (logLock)
            {
                try
                {
                    log?.Invoke(line);
                }
                catch
                {
                    // 日志回调异常不影响服务
                }

                if (string.IsNullOrWhiteSpace(logFile) || logWriterFailed)
                {
                    return;
                }

                try
                {
                    if (logWriter is null)
                    {
                        var dir = Path.GetDirectoryName(logFile);
                        if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                        {
                            Directory.CreateDirectory(dir);
                        }

                        var stream = new FileStream(
                            logFile,
                            FileMode.Append,
                            FileAccess.Write,
                            FileShare.ReadWrite | FileShare.Delete);
                        logWriter = new StreamWriter(stream, new UTF8Encoding(false))
                        {
                            AutoFlush = true,
                        };
                    }

                    logWriter.WriteLine(line);
                }
                catch
                {
                    // 日志文件写入失败不影响服务（例如路径不可写/被占用/磁盘满）
                    logWriterFailed = true;
                    try
                    {
                        logWriter?.Dispose();
                    }
                    catch
                    {
                        // 忽略关闭异常
                    }

                    logWriter = null;
                }
            }
        }

        void HostLog(string message)
            => WriteLog($"{DateTime.Now.ToString("HH:mm:ss.fff", CultureInfo.InvariantCulture)} host {message}");

        try
        {
            if (!TryParseArguments(args, out var parsed, out var parseError) || parsed is null)
            {
                throw new ArgumentException(parseError ?? "参数解析失败。");
            }

            readyFile = parsed.ReadyFile;
            logFile = parsed.LogFile;
            ValidateArguments(parsed);

            var options = new NfsServerOptions
            {
                RootPath = parsed.RootPath!,
                ExportName = parsed.ExportName!,
                BindAddress = string.IsNullOrWhiteSpace(parsed.BindAddress) ? "0.0.0.0" : parsed.BindAddress!,
                AllowedIps = parsed.AllowedIps.ToArray(),
                NfsPort = parsed.NfsPort,
                MountPort = parsed.MountPort,
                RpcbindPort = parsed.RpcbindPort,
                Log = WriteLog,
            };

            server = new NfsServer(options);
            server.StartAsync(ct).GetAwaiter().GetResult();

            WriteReadyFile(readyFile!, new
            {
                status = "ready",
                port = options.NfsPort,
                mountPort = options.MountPort,
                rpcbindPort = options.RpcbindPort,
                export = options.ExportName,
                root = Path.GetFullPath(options.RootPath),
            });

            HostLog(
                $"NFS 服务端已就绪：root={Path.GetFullPath(options.RootPath)} export={options.ExportName} " +
                $"bind={options.BindAddress} nfs={options.NfsPort} mount={options.MountPort} rpcbind={options.RpcbindPort}");

            try
            {
                using var mre = new ManualResetEventSlim(false);
                mre.Wait(ct);
            }
            catch (OperationCanceledException)
            {
                // 宿主收到停止信号
            }

            HostLog("NFS 服务端已停止。");
            return 0;
        }
        catch (Exception ex)
        {
            var message = ex.Message;
            HostLog("启动失败：" + message);
            if (!string.IsNullOrWhiteSpace(readyFile))
            {
                TryWriteReadyFile(readyFile!, new { status = "error", message });
            }

            return 1;
        }
        finally
        {
            if (server is not null)
            {
                try
                {
                    server.DisposeAsync().AsTask().GetAwaiter().GetResult();
                }
                catch
                {
                    // 释放异常不影响退出码
                }
            }

            lock (logLock)
            {
                if (logWriter is not null)
                {
                    try
                    {
                        logWriter.Flush();
                    }
                    catch
                    {
                        // 忽略刷新异常
                    }

                    try
                    {
                        logWriter.Dispose();
                    }
                    catch
                    {
                        // 忽略关闭异常
                    }

                    logWriter = null;
                }
            }
        }
    }

    internal static bool TryParseArguments(string[]? args, out NfsServerHostArguments? parsed, out string? error)
    {
        parsed = null;
        error = null;
        if (args is null)
        {
            error = "参数为空。";
            return false;
        }

        var result = new NfsServerHostArguments();
        for (var i = 0; i < args.Length; i++)
        {
            var arg = args[i];
            if (string.IsNullOrEmpty(arg) || !arg.StartsWith("--", StringComparison.Ordinal))
            {
                continue;
            }

            var name = arg;
            string? value = null;
            var hasValue = false;
            var eq = arg.IndexOf('=');
            if (eq >= 0)
            {
                name = arg[..eq];
                value = StripQuotes(arg[(eq + 1)..]);
                hasValue = true;
            }

            name = name.ToLowerInvariant();
            if (name == "--nfs-server")
            {
                continue;
            }

            if (!IsKnownOption(name))
            {
                continue;
            }

            if (!hasValue)
            {
                if (i + 1 >= args.Length || args[i + 1].StartsWith("--", StringComparison.Ordinal))
                {
                    error = $"参数 {name} 缺少值。";
                    return false;
                }

                value = StripQuotes(args[++i]);
            }

            switch (name)
            {
                case "--root":
                    result.RootPath = value;
                    break;
                case "--export":
                    result.ExportName = value;
                    break;
                case "--allow":
                    if (!string.IsNullOrWhiteSpace(value))
                    {
                        foreach (var item in value.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
                        {
                            result.AllowedIps.Add(item);
                        }
                    }

                    break;
                case "--ready-file":
                    result.ReadyFile = value;
                    break;
                case "--log-file":
                    result.LogFile = value;
                    break;
                case "--bind":
                    result.BindAddress = value;
                    break;
                case "--port":
                    if (!TryParsePort(value, name, out var nfsPort, out error))
                    {
                        return false;
                    }

                    result.NfsPort = nfsPort;
                    break;
                case "--mount-port":
                    if (!TryParsePort(value, name, out var mountPort, out error))
                    {
                        return false;
                    }

                    result.MountPort = mountPort;
                    break;
                case "--rpcbind-port":
                    if (!TryParsePort(value, name, out var rpcbindPort, out error))
                    {
                        return false;
                    }

                    result.RpcbindPort = rpcbindPort;
                    break;
            }
        }

        parsed = result;
        return true;
    }

    private static void ValidateArguments(NfsServerHostArguments parsed)
    {
        if (string.IsNullOrWhiteSpace(parsed.RootPath))
        {
            throw new ArgumentException("缺少参数 --root（导出根目录）。");
        }

        if (!Directory.Exists(parsed.RootPath))
        {
            throw new ArgumentException($"导出根目录不存在：{parsed.RootPath}");
        }

        if (string.IsNullOrWhiteSpace(parsed.ExportName))
        {
            throw new ArgumentException("缺少参数 --export（导出名）。");
        }

        if (!IsValidExportName(parsed.ExportName!))
        {
            throw new ArgumentException($"导出名不合法：{parsed.ExportName}");
        }

        if (string.IsNullOrWhiteSpace(parsed.ReadyFile))
        {
            throw new ArgumentException("缺少参数 --ready-file（就绪文件）。");
        }

        if (parsed.NfsPort <= 0 || parsed.NfsPort > 65535)
        {
            throw new ArgumentException($"参数 --port 端口非法：{parsed.NfsPort}（范围 1–65535）。");
        }

        if (parsed.MountPort <= 0 || parsed.MountPort > 65535)
        {
            throw new ArgumentException($"参数 --mount-port 端口非法：{parsed.MountPort}（范围 1–65535）。");
        }

        if (parsed.RpcbindPort > 65535)
        {
            throw new ArgumentException($"参数 --rpcbind-port 端口非法：{parsed.RpcbindPort}（范围 0–65535，0 表示不监听）。");
        }
    }

    private static bool IsKnownOption(string name)
    {
        return name is "--root" or "--export" or "--allow" or "--ready-file" or "--log-file"
            or "--bind" or "--port" or "--mount-port" or "--rpcbind-port";
    }

    private static bool TryParsePort(string? value, string name, out int port, out string? error)
    {
        port = 0;
        error = null;
        if (string.IsNullOrWhiteSpace(value)
            || !int.TryParse(value.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out port))
        {
            error = $"参数 {name} 端口非法：{value}";
            return false;
        }

        return true;
    }

    private static string? FindOptionValue(string[]? args, string name)
    {
        if (args is null)
        {
            return null;
        }

        for (var i = 0; i < args.Length; i++)
        {
            var arg = args[i];
            if (string.IsNullOrEmpty(arg))
            {
                continue;
            }

            if (string.Equals(arg, name, StringComparison.OrdinalIgnoreCase))
            {
                if (i + 1 >= args.Length || args[i + 1].StartsWith("--", StringComparison.Ordinal))
                {
                    return null;
                }

                return StripQuotes(args[i + 1]);
            }

            if (arg.StartsWith(name + "=", StringComparison.OrdinalIgnoreCase))
            {
                return StripQuotes(arg[(name.Length + 1)..]);
            }
        }

        return null;
    }

    private static string StripQuotes(string value)
    {
        if (value.Length >= 2 && value[0] == '"' && value[^1] == '"')
        {
            return value[1..^1];
        }

        return value;
    }

    private static bool IsValidExportName(string value)
    {
        foreach (var ch in value)
        {
            var ok = (ch >= 'A' && ch <= 'Z')
                || (ch >= 'a' && ch <= 'z')
                || (ch >= '0' && ch <= '9')
                || ch is '.' or '_' or '-';
            if (!ok)
            {
                return false;
            }
        }

        return value.Length > 0;
    }

    private static void WriteReadyFile(string path, object payload)
    {
        var json = JsonSerializer.Serialize(payload, JsonOptions);
        var fullPath = Path.GetFullPath(path);
        var dir = Path.GetDirectoryName(fullPath);
        if (!string.IsNullOrEmpty(dir))
        {
            Directory.CreateDirectory(dir);
        }

        var tempPath = fullPath + ".tmp-" + Guid.NewGuid().ToString("N");
        try
        {
            File.WriteAllText(tempPath, json, new UTF8Encoding(false));
            File.Move(tempPath, fullPath, overwrite: true);
        }
        finally
        {
            try
            {
                if (File.Exists(tempPath))
                {
                    File.Delete(tempPath);
                }
            }
            catch
            {
                // 忽略临时文件清理异常
            }
        }
    }

    private static void TryWriteReadyFile(string path, object payload)
    {
        try
        {
            WriteReadyFile(path, payload);
        }
        catch
        {
            // 错误状态写入失败不抛
        }
    }
}
