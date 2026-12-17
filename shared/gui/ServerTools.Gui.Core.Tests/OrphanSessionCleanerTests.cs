using System.IO;
using System.Text;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// <see cref="OrphanSessionCleaner"/> 的测试：用 <see cref="OrphanCleanupContext"/> 注入假的「进程存活 / 进程名 /
/// kill / 管道枚举」，<b>绝不真枚举 <c>\\.\pipe\</c>、绝不真 kill 进程</b>；登记表落在临时目录。
/// </summary>
public sealed class OrphanSessionCleanerTests
{
    /// <summary>当前测试自称的「本进程」PID（与真实 PID 无关，避免撞车）。</summary>
    private const int SelfPid = 9000;

    private sealed class TempRegistry : IDisposable
    {
        private readonly Func<string> _original = OrphanWorkerRegistry.PathProvider;
        private readonly string _dir;

        public TempRegistry()
        {
            _dir = Path.Combine(Path.GetTempPath(), "orphan-cleaner-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(_dir);
            FilePath = Path.Combine(_dir, "session-workers.jsonl");
            OrphanWorkerRegistry.PathProvider = () => FilePath;
        }

        public string FilePath { get; }

        public void Dispose()
        {
            OrphanWorkerRegistry.PathProvider = _original;
            try
            {
                Directory.Delete(_dir, recursive: true);
            }
            catch
            {
                // 临时目录删不掉不影响用例结论
            }
        }
    }

    /// <summary>假世界：谁活着、谁叫什么、启动时间、杀了谁、有哪些管道。</summary>
    private sealed class FakeWorld
    {
        public HashSet<int> AlivePids { get; } = new();

        public Dictionary<int, string> ProcessNames { get; } = new();

        /// <summary>进程启动时间（UTC）；没登记 PID 视为「取不到启动时间」。</summary>
        public Dictionary<int, DateTime> ProcessStartTimes { get; } = new();

        public List<int> Killed { get; } = new();

        public List<string> Pipes { get; } = new();

        /// <summary>非 <c>null</c> 时管道枚举抛该异常（模拟 <c>\\.\pipe\</c> 不可枚举）。</summary>
        public Exception? PipeEnumerationError { get; set; }

        public OrphanCleanupContext ToContext(int currentPid = SelfPid) => new()
        {
            CurrentProcessId = currentPid,
            IsProcessAlive = pid => AlivePids.Contains(pid),
            GetProcessName = pid => ProcessNames.TryGetValue(pid, out var name) ? name : null,
            GetProcessStartTimeUtc = pid => ProcessStartTimes.TryGetValue(pid, out var start) ? start : null,
            KillProcessTree = pid => Killed.Add(pid),
            EnumeratePipeNames = () => PipeEnumerationError is null
                ? Pipes
                : throw PipeEnumerationError,
            // 登记表读写走真实实现（路径已被 TempRegistry 指到临时目录），只把进程/管道换成假的
            ReadRegistry = OrphanWorkerRegistry.ReadAll,
            UnregisterWorker = OrphanWorkerRegistry.Unregister,
        };
    }

    /// <summary>
    /// 让「登记表里该 worker 的登记时刻」与假世界的进程启动时间一致，即「这个 PID 确实是当初登记的那个进程」。
    /// 不调用它时假世界默认取不到启动时间（= 无法确认，清理会跳过）。
    /// </summary>
    private static void AlignStartTimeWithRegistry(FakeWorld world, int workerPid)
    {
        var record = OrphanWorkerRegistry.ReadAll().Single(r => r.WorkerPid == workerPid);
        world.ProcessStartTimes[workerPid] = record.StartedUtc;
    }

    private static List<string> NewLog()
        => new();

    [Fact]
    public void Cleanup_worker存活且原GUI已退出_强杀一次并剔除记录()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(5001);              // worker 还活着
        world.ProcessNames[5001] = "powershell";
        AlignStartTimeWithRegistry(world, 5001); // 启动时间与登记时刻一致：确实是当初那个 worker
        var log = NewLog();

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        Assert.Equal(new[] { 5001 }, world.Killed);
        Assert.Empty(OrphanWorkerRegistry.ReadAll());
        Assert.Contains(log, line => line.Contains("已清理孤儿 worker PID=5001"));
    }

    [Fact]
    public void Cleanup_别的GUI实例仍存活_不kill且保留记录()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(5001);              // worker 活着
        world.AlivePids.Add(6001);              // 原 GUI 也活着 → 别的实例正在用
        world.ProcessNames[5001] = "powershell";

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试");

        Assert.Empty(world.Killed);
        Assert.Single(OrphanWorkerRegistry.ReadAll());
    }

    [Fact]
    public void Cleanup_worker已死_不kill且剔除记录()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();            // 没有人活着
        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试");

        Assert.Empty(world.Killed);
        Assert.Empty(OrphanWorkerRegistry.ReadAll());
    }

    [Fact]
    public void Cleanup_workerPid等于本进程PID_跳过不kill()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(SelfPid, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(SelfPid);
        world.ProcessNames[SelfPid] = "powershell";

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试");

        Assert.Empty(world.Killed);
        Assert.Single(OrphanWorkerRegistry.ReadAll());
    }

    [Fact]
    public void Cleanup_PID复用_原GUI_PID等于本进程PID时按孤儿清理()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, SelfPid, "server-tools-ps-9000-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(5001);
        world.ProcessNames[5001] = "powershell";
        AlignStartTimeWithRegistry(world, 5001); // 启动时间与登记时刻一致 → 不是 PID 复用，仍按孤儿清理
        var log = NewLog();

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        Assert.Equal(new[] { 5001 }, world.Killed);
        Assert.Empty(OrphanWorkerRegistry.ReadAll());
        Assert.Contains(log, line => line.Contains("PID 复用"));
    }

    [Fact]
    public void Cleanup_进程启动时间明显晚于登记时间_判PID复用不kill且剔除记录()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(5001);
        world.ProcessNames[5001] = "powershell";                        // 名字也对得上，只能靠启动时间识破
        world.ProcessStartTimes[5001] = DateTime.UtcNow.AddMinutes(5);  // 明显晚于登记时刻（远超 60 秒容差）
        var log = NewLog();

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        Assert.Empty(world.Killed);
        Assert.Empty(OrphanWorkerRegistry.ReadAll());
        Assert.Contains(log, line => line.Contains("PID 复用，跳过"));
    }

    [Fact]
    public void Cleanup_启动时间晚于登记时间但在容差内_仍按孤儿kill()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(5001);
        world.ProcessNames[5001] = "powershell";
        // 30 秒 < 60 秒容差：登记与进程起来的先后抖动不应导致漏清理
        world.ProcessStartTimes[5001] =
            OrphanWorkerRegistry.ReadAll().Single(r => r.WorkerPid == 5001).StartedUtc.AddSeconds(30);

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试");

        Assert.Equal(new[] { 5001 }, world.Killed);
    }

    [Fact]
    public void Cleanup_登记缺少启动时间_不kill且剔除记录()
    {
        using var registry = new TempRegistry();
        // 反序列化缺字段 → StartedUtc 为默认值（旧版登记表或被手改的记录）
        File.WriteAllText(
            registry.FilePath,
            "{\"workerPid\":5001,\"guiPid\":6001,\"pipe\":\"server-tools-ps-6001-aaaa\"}\n",
            new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));

        var world = new FakeWorld();
        world.AlivePids.Add(5001);
        world.ProcessNames[5001] = "powershell";
        world.ProcessStartTimes[5001] = DateTime.UtcNow;  // 即便能取到启动时间，缺登记时间也不足以下结论
        var log = NewLog();

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        Assert.Empty(world.Killed);
        Assert.Empty(OrphanWorkerRegistry.ReadAll());
        Assert.Contains(log, line => line.Contains("登记缺少启动时间"));
    }

    [Fact]
    public void Cleanup_取不到进程启动时间_不kill且剔除记录()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(5001);
        world.ProcessNames[5001] = "powershell";
        // 不填 ProcessStartTimes：模拟无权限 / 取不到启动时间
        var log = NewLog();

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        Assert.Empty(world.Killed);
        Assert.Empty(OrphanWorkerRegistry.ReadAll());
        Assert.Contains(log, line => line.Contains("无法确认进程启动时间"));
    }

    [Fact]
    public void Cleanup_属主GUI_PID未知_不kill且剔除记录()
    {
        using var registry = new TempRegistry();
        // guiPid=0：记录损坏/属主丢失，不能因为「guiPid == 本进程」不成立就当成孤儿
        File.WriteAllText(
            registry.FilePath,
            "{\"workerPid\":5001,\"guiPid\":0,\"pipe\":\"server-tools-ps-6001-aaaa\","
            + "\"startedUtc\":\"" + DateTime.UtcNow.ToString("O") + "\"}\n",
            new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));

        var world = new FakeWorld();
        world.AlivePids.Add(5001);
        world.ProcessNames[5001] = "powershell";
        world.ProcessStartTimes[5001] = DateTime.UtcNow;  // 启动时间对得上也不能杀：归属不明
        var log = NewLog();

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        Assert.Empty(world.Killed);
        Assert.Empty(OrphanWorkerRegistry.ReadAll());
        Assert.Contains(log, line => line.Contains("属主未知"));
    }

    [Fact]
    public void Cleanup_目标进程名不是powershell_不kill且保留记录()
    {
        using var registry = new TempRegistry();
        OrphanWorkerRegistry.Register(5001, 6001, "server-tools-ps-6001-aaaa");

        var world = new FakeWorld();
        world.AlivePids.Add(5001);
        world.ProcessNames[5001] = "notepad";   // PID 复用后被别的程序占用的情形
        AlignStartTimeWithRegistry(world, 5001); // 先过了启动时间闸，才能单独验证「进程名」这道闸

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试");

        Assert.Empty(world.Killed);
        Assert.Single(OrphanWorkerRegistry.ReadAll());
    }

    [Fact]
    public void Cleanup_登记表不存在且管道枚举抛异常_不抛异常并正常返回()
    {
        using var registry = new TempRegistry(); // 文件不存在：ReadAll 返回空

        var world = new FakeWorld { PipeEnumerationError = new IOException("管道枚举被拒") };
        var log = NewLog();

        // 不抛即通过；再确认日志里留了软失败说明
        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        Assert.Empty(world.Killed);
        Assert.Contains(log, line => line.Contains("管道名扫描跳过"));
    }

    [Fact]
    public void Cleanup_同PID管道名只记日志()
    {
        using var registry = new TempRegistry();

        var world = new FakeWorld();
        world.Pipes.Add(@"\\.\pipe\server-tools-ps-9000-aaaaaaaa");
        world.Pipes.Add(@"\\.\pipe\server-tools-ps-1234-bbbbbbbb");
        world.Pipes.Add(@"\\.\pipe\other-pipe");
        var log = NewLog();

        OrphanSessionCleaner.Cleanup(world.ToContext(), "测试", log.Add);

        // 管道对象随进程消失，没有可删的东西：既不能 kill，也不该多记别的管道
        Assert.Empty(world.Killed);
        var hits = log.Where(line => line.Contains("同 PID（9000）")).ToArray();
        Assert.Single(hits);
        Assert.Contains("server-tools-ps-9000-aaaaaaaa", hits[0]);
    }
}
