using System.Diagnostics;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 残留清理用到的「外部世界」：进程存活判定、进程名、强杀、管道枚举、登记表读写。
/// <para>全部抽成委托的唯一目的是让单测<b>不碰真实进程与 <c>\\.\pipe\</c></b>：
/// 真枚举管道会读到整机所有管道，真 kill 会杀掉开发者机器上别人的 powershell。</para>
/// </summary>
internal sealed class OrphanCleanupContext
{
    /// <summary>进程是否存活（不存在/无权限一律返回 <c>false</c>）。</summary>
    public Func<int, bool> IsProcessAlive { get; init; } = DefaultIsProcessAlive;

    /// <summary>取进程名；取不到返回 <c>null</c>。</summary>
    public Func<int, string?> GetProcessName { get; init; } = DefaultGetProcessName;

    /// <summary>取进程启动时间（UTC）；取不到（进程不存在/无权限）返回 <c>null</c>。</summary>
    public Func<int, DateTime?> GetProcessStartTimeUtc { get; init; } = DefaultGetProcessStartTimeUtc;

    /// <summary>强杀整棵进程树。</summary>
    public Action<int> KillProcessTree { get; init; } = DefaultKillProcessTree;

    /// <summary>枚举本机管道全名（含 <c>\\.\pipe\</c> 前缀）。</summary>
    public Func<IReadOnlyList<string>> EnumeratePipeNames { get; init; } = DefaultEnumeratePipeNames;

    /// <summary>读登记表。</summary>
    public Func<IReadOnlyList<OrphanWorkerRecord>> ReadRegistry { get; init; } = OrphanWorkerRegistry.ReadAll;

    /// <summary>从登记表剔除一条。</summary>
    public Action<int> UnregisterWorker { get; init; } = OrphanWorkerRegistry.Unregister;

    /// <summary>「本进程」PID（测试可替换，避免与真实 PID 撞车）。</summary>
    public int CurrentProcessId { get; init; } = Environment.ProcessId;

    private static bool DefaultIsProcessAlive(int pid)
    {
        try
        {
            using var process = Process.GetProcessById(pid);
            return !process.HasExited;
        }
        catch (Exception)
        {
            // ArgumentException = 进程不存在；无权限等其它异常也按「不可用」处理，绝不误判为存活并去杀
            return false;
        }
    }

    private static string? DefaultGetProcessName(int pid)
    {
        try
        {
            using var process = Process.GetProcessById(pid);
            return process.ProcessName;
        }
        catch (Exception)
        {
            return null;
        }
    }

    private static DateTime? DefaultGetProcessStartTimeUtc(int pid)
    {
        try
        {
            using var process = Process.GetProcessById(pid);
            return process.StartTime.ToUniversalTime();
        }
        catch (Exception)
        {
            // 进程不存在/无权限：按「无法确认」处理，调用方据此放弃 kill
            return null;
        }
    }

    private static void DefaultKillProcessTree(int pid)
    {
        using var process = Process.GetProcessById(pid);
        process.Kill(entireProcessTree: true);
    }

    private static IReadOnlyList<string> DefaultEnumeratePipeNames()
        => Directory.GetFiles(@"\\.\pipe\");
}

/// <summary>
/// 启动时的残留清理（设计稿 §1.4）：① 同名管道扫描（只记日志）；② 按登记表定向清理孤儿 worker。
/// <para><b>判定原则</b>：只杀「确定没人要」的 worker——登记表里记的 GUI 已经不在、目标进程确实叫 <c>powershell</c>，
/// 且它的启动时间不晚于登记时刻（否则说明 PID 被复用，那可能是用户自己刚起的 powershell）。
/// 「别的 GUI 实例还活着」「worker 就是我自己」「属主未知」「启动时间取不到」一律不碰（最多剔除登记）。</para>
/// <para>整个流程<b>绝不抛</b>：清理是启动期的辅助动作，失败最多留下一个 worker，不能让 GUI 起不来。</para>
/// </summary>
public static class OrphanSessionCleaner
{
    private const string WorkerProcessName = "powershell";

    /// <summary>
    /// PID 复用判定的时间容差：进程启动时间比登记时刻晚超过该值，说明「登记的那个进程早就退出、PID 被新进程复用了」。
    /// 容差用于容忍登记与进程起来的先后抖动以及两边时钟的不一致。
    /// </summary>
    private static readonly TimeSpan PidReuseTolerance = TimeSpan.FromSeconds(60);

    /// <summary>
    /// 执行一次残留清理。
    /// </summary>
    /// <param name="reason">触发原因（中文，进日志，如「首次创建执行器」）。</param>
    /// <param name="log">日志回调（GUI 侧传日志面板入口）；回调异常被吞掉。</param>
    public static void Cleanup(string reason, Action<string>? log = null)
        => Cleanup(new OrphanCleanupContext(), reason, log);

    /// <summary>测试入口：注入假进程/假管道，不触碰真实系统资源。</summary>
    internal static void Cleanup(OrphanCleanupContext context, string reason, Action<string>? log = null)
    {
        ArgumentNullException.ThrowIfNull(context);

        try
        {
            CleanupCore(context, reason, log);
        }
        catch (Exception ex)
        {
            TryLog(log, $"[session] 残留清理异常（已忽略，不影响启动）：{ex.Message}");
        }
    }

    private static void CleanupCore(OrphanCleanupContext context, string reason, Action<string>? log)
    {
        var currentPid = context.CurrentProcessId;
        var cleaned = 0;
        var skipped = 0;

        ScanStalePipes(context, currentPid, reason, log);

        IReadOnlyList<OrphanWorkerRecord> records;
        try
        {
            records = context.ReadRegistry();
        }
        catch (Exception ex)
        {
            TryLog(log, $"[session] 读 worker 登记表失败（忽略）：{ex.Message}");
            records = Array.Empty<OrphanWorkerRecord>();
        }

        foreach (var record in records)
        {
            // ① 我自己的 worker：不可能被我当孤儿清掉
            if (record.WorkerPid == currentPid || record.WorkerPid <= 0)
            {
                skipped++;
                continue;
            }

            // ② worker 已经不在了：只把登记表擦干净，不需要（也不能）kill
            if (!SafeIsAlive(context, record.WorkerPid))
            {
                SafeUnregister(context, record.WorkerPid, log);
                cleaned++;
                continue;
            }

            // ③ 属主未知（guiPid 丢失/记录损坏）：无法判断归属就不能动手，只把登记擦掉；
            //    必须排在下面「guiPid == 本进程 → 按孤儿处理」之前，否则 <=0 会被误当成本进程。
            if (record.GuiPid <= 0)
            {
                SafeUnregister(context, record.WorkerPid, log);
                skipped++;
                TryLog(
                    log,
                    $"[session] 跳过 worker PID={record.WorkerPid}（管道 {record.Pipe}）：属主未知（登记里的 GUI PID 无效），跳过。");
                continue;
            }

            // ④ 另一个 GUI 实例还活着：它的 worker 由它自己收尾，这里绝不能动
            var isPidReuse = record.GuiPid == currentPid;
            if (!isPidReuse && record.GuiPid > 0 && SafeIsAlive(context, record.GuiPid))
            {
                skipped++;
                continue;
            }

            // ⑤ PID 复用闸：登记表是磁盘文件、跨重启存活，重启后旧 workerPid 可能正好命中「用户自己的 powershell」。
            //    因此只有「进程启动时间不晚于登记时刻（含容差）」才认定它确实是当初登记的那个 worker。
            //    比较依赖 DateTime 的 Ticks 直比（两侧都是 UTC）：不要对 record.StartedUtc 调 ToUniversalTime()，
            //    也不要改成 DateTimeOffset，任何一侧的偏移都会整体改变判定结果。
            if (record.StartedUtc == default)
            {
                SafeUnregister(context, record.WorkerPid, log);
                skipped++;
                TryLog(
                    log,
                    $"[session] 跳过 worker PID={record.WorkerPid}（管道 {record.Pipe}）：登记缺少启动时间，无法确认进程启动时间，跳过。");
                continue;
            }

            DateTime? startTimeUtc;
            try
            {
                startTimeUtc = context.GetProcessStartTimeUtc(record.WorkerPid);
            }
            catch (Exception)
            {
                startTimeUtc = null;
            }

            if (startTimeUtc is null)
            {
                SafeUnregister(context, record.WorkerPid, log);
                skipped++;
                TryLog(
                    log,
                    $"[session] 跳过 worker PID={record.WorkerPid}（管道 {record.Pipe}）：无法确认进程启动时间，跳过。");
                continue;
            }

            if (startTimeUtc.Value > record.StartedUtc.Add(PidReuseTolerance))
            {
                SafeUnregister(context, record.WorkerPid, log);
                skipped++;
                TryLog(
                    log,
                    $"[session] 跳过 worker PID={record.WorkerPid}（管道 {record.Pipe}）：进程启动时间 {startTimeUtc.Value:O} "
                    + $"晚于登记时间 {record.StartedUtc:O}，判为 PID 复用，跳过。");
                continue;
            }

            // ⑥ 到这里视为孤儿；杀之前再确认「它确实是个 powershell」，避免 PID 复用后误杀别的进程
            string? processName;
            try
            {
                processName = context.GetProcessName(record.WorkerPid);
            }
            catch (Exception)
            {
                processName = null;
            }

            if (processName is null || !processName.Equals(WorkerProcessName, StringComparison.OrdinalIgnoreCase))
            {
                skipped++;
                continue;
            }

            try
            {
                context.KillProcessTree(record.WorkerPid);
            }
            catch (Exception ex)
            {
                // 权限不足/刚好自己退出：登记保留，下次启动再试
                TryLog(log, $"[session] 清理孤儿 worker PID={record.WorkerPid} 失败（忽略）：{ex.Message}");
                skipped++;
                continue;
            }

            SafeUnregister(context, record.WorkerPid, log);
            cleaned++;
            TryLog(
                log,
                $"已清理孤儿 worker PID={record.WorkerPid}（原 GUI PID={record.GuiPid} 已退出，管道 {record.Pipe}）"
                + (isPidReuse ? "（PID 复用：上一实例遗留）" : string.Empty));
        }

        TryLog(log, $"[session] 残留清理完成（{reason}）：清理 {cleaned} 个，跳过 {skipped} 个。");
    }

    /// <summary>
    /// 管道名扫描：只关心「名字里的 PID 段 == 本进程 PID」的条目。管道对象随进程句柄消失而消失，
    /// 所以这里没有可删的东西，只写一行日志——它的价值是解释「为什么 PID 复用后看到了一条同名管道」。
    /// </summary>
    private static void ScanStalePipes(OrphanCleanupContext context, int currentPid, string reason, Action<string>? log)
    {
        IReadOnlyList<string> pipes;
        try
        {
            pipes = context.EnumeratePipeNames();
        }
        catch (Exception ex)
        {
            // 软失败：枚举不了管道不影响登记表清理
            TryLog(log, $"[session] 管道名扫描跳过（\\\\.\\pipe\\ 不可枚举）：{ex.Message}");
            return;
        }

        foreach (var fullName in pipes)
        {
            try
            {
                var name = Path.GetFileName(fullName);
                if (string.IsNullOrEmpty(name)
                    || !name.StartsWith(SessionProtocol.PipeNamePrefix, StringComparison.Ordinal))
                {
                    continue;
                }

                if (TryParsePipeOwnerPid(name) != currentPid)
                {
                    continue;
                }

                TryLog(
                    log,
                    $"[session] 残留清理（{reason}）：上次以同 PID（{currentPid}）异常退出遗留的管道名 {name}" +
                    "（PID 复用，管道对象随进程消失，无需删除）。");
            }
            catch (Exception)
            {
                // 单个名字解析失败不打断扫描
            }
        }
    }

    /// <summary>从 <c>server-tools-ps-&lt;pid&gt;-&lt;guid&gt;</c> 里取 PID 段；不匹配返回 <c>null</c>。</summary>
    private static int? TryParsePipeOwnerPid(string pipeName)
    {
        if (!pipeName.StartsWith(SessionProtocol.PipeNamePrefix, StringComparison.Ordinal))
        {
            return null;
        }

        var rest = pipeName.Substring(SessionProtocol.PipeNamePrefix.Length);
        var dash = rest.IndexOf('-');
        if (dash <= 0)
        {
            return null;
        }

        return int.TryParse(rest.AsSpan(0, dash), out var pid) ? pid : null;
    }

    private static bool SafeIsAlive(OrphanCleanupContext context, int pid)
    {
        try
        {
            return context.IsProcessAlive(pid);
        }
        catch (Exception)
        {
            return false;
        }
    }

    private static void SafeUnregister(OrphanCleanupContext context, int pid, Action<string>? log)
    {
        try
        {
            context.UnregisterWorker(pid);
        }
        catch (Exception ex)
        {
            TryLog(log, $"[session] 剔除 worker 登记失败（PID={pid}，忽略）：{ex.Message}");
        }
    }

    private static void TryLog(Action<string>? log, string line)
    {
        if (log is null)
        {
            return;
        }

        try
        {
            log(line);
        }
        catch
        {
            // 日志面板可能已关闭：丢弃该行
        }
    }
}
