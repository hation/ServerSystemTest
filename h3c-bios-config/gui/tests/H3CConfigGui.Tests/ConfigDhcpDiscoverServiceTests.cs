using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using H3CConfigGui.Core;
using ServerTools.Gui.Core;
using Xunit;

namespace H3CConfigGui.Tests;

/// <summary>
/// <see cref="ConfigDhcpDiscoverService"/>：拼接提权脚本参数（含 -LibDir/-StopFile/-StatePath，指向 discovery 脚本）、
/// UAC 取消返回 null、结果 JSON 经共享 <see cref="DhcpOutcomeParser"/> 解析为契约候选、真异步不阻塞调用线程。
/// </summary>
public sealed class ConfigDhcpDiscoverServiceTests
{
    private sealed class FakeRunner : IElevatedScriptRunner
    {
        private const string ResultJson =
            "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
            "\"candidates\":[{\"ip\":\"10.0.0.12\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
            "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}";

        public bool Cancelled;
        public string? LastScript;
        public IReadOnlyList<string> LastArgs = Array.Empty<string>();
        public string? LastResultPath;

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
            LastScript = scriptPath;
            LastArgs = args;
            LastResultPath = resultPath;
            if (!Cancelled && !string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, ResultJson);
            }

            return new ElevatedRunResult(!Cancelled, Cancelled, false, Cancelled ? 1 : 0, Cancelled ? null : ResultJson);
        }
    }

    [Fact]
    public async Task DiscoverAsync_UsesDiscoveryScript_AndParsesCandidate()
    {
        var runner = new FakeRunner();
        var svc = new ConfigDhcpDiscoverService(@"C:\scripts", runner);
        Assert.Equal(Path.Combine(@"C:\scripts", "discovery", "Invoke-HdmDhcpDiscovery.ps1"), svc.ScriptPath);

        var req = new DhcpDiscoverRequest(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false,
            "admin", "pw", Array.Empty<string>(), Array.Empty<DhcpReservation>());
        var outcome = await svc.DiscoverAsync(req, null, CancellationToken.None);

        // 运行脚本走 discovery\Invoke-HdmDhcpDiscovery.ps1，参数含 -StatePath
        Assert.EndsWith(Path.Combine("discovery", "Invoke-HdmDhcpDiscovery.ps1"), runner.LastScript);
        Assert.Contains("-StatePath", runner.LastArgs);
        Assert.NotNull(outcome);
        Assert.Equal("10.0.0.12", outcome!.Result.Candidates[0].Ip);
        Assert.False(string.IsNullOrEmpty(runner.LastResultPath));
    }

    [Fact]
    public async Task DiscoverAsync_UacCancelled_ReturnsNull()
    {
        var runner = new FakeRunner { Cancelled = true };
        var svc = new ConfigDhcpDiscoverService(@"C:\scripts", runner);
        var req = new DhcpDiscoverRequest(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false,
            "admin", "pw", Array.Empty<string>(), Array.Empty<DhcpReservation>());

        Assert.Null(await svc.DiscoverAsync(req, null, CancellationToken.None));
    }

    /// <summary>阻塞直到被放行的 runner：用于证明 <c>DiscoverAsync</c> 不阻塞调用线程。</summary>
    private sealed class BlockingRunner : IElevatedScriptRunner
    {
        private const string ResultJson =
            "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
            "\"candidates\":[{\"ip\":\"10.0.0.12\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
            "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}";

        private readonly ManualResetEventSlim _gate;

        public BlockingRunner(ManualResetEventSlim gate) => _gate = gate;

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
            _gate.Wait(ct);
            if (!string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, ResultJson);
            }

            return new ElevatedRunResult(true, false, false, 0, ResultJson);
        }
    }

    [Fact]
    public async Task DiscoverAsync_DoesNotBlockCallingThread()
    {
        using var gate = new ManualResetEventSlim(false);
        var runner = new BlockingRunner(gate);
        var svc = new ConfigDhcpDiscoverService(@"C:\scripts", runner);
        var req = new DhcpDiscoverRequest(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false,
            "admin", "pw", Array.Empty<string>(), Array.Empty<DhcpReservation>());

        var discoverTask = svc.DiscoverAsync(req, null, CancellationToken.None);

        // 放行前：调用线程可继续，discoverTask 尚未完成（delay 先返回）。
        var completed = await Task.WhenAny(discoverTask, Task.Delay(300));
        Assert.NotSame(discoverTask, completed);

        gate.Set();
        Assert.NotNull(await discoverTask);
    }

    /// <summary>同步进度收集器：加锁收集，命中目标 phase 时对 <see cref="Seen"/> 置位。</summary>
    private sealed class CollectingProgress : IProgress<DhcpProgress>
    {
        private readonly object _lock = new();
        private readonly List<DhcpProgress> _items = new();
        private readonly string _signalPhase;

        public CollectingProgress(string signalPhase)
        {
            _signalPhase = signalPhase;
            Seen = new ManualResetEventSlim(false);
        }

        public ManualResetEventSlim Seen { get; }

        public IReadOnlyList<DhcpProgress> Items
        {
            get { lock (_lock) { return _items.ToArray(); } }
        }

        public void Report(DhcpProgress value)
        {
            lock (_lock) { _items.Add(value); }
            if (string.Equals(value.Phase, _signalPhase, StringComparison.Ordinal))
            {
                Seen.Set();
            }
        }
    }

    /// <summary>由 resultPath 推 outDir 写 progress.json，再阻塞在 gate 的假 runner。</summary>
    private sealed class ProgressRunner : IElevatedScriptRunner
    {
        private const string ResultJson =
            "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
            "\"candidates\":[{\"ip\":\"10.0.0.12\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
            "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}";

        private readonly ManualResetEventSlim _gate;

        public ProgressRunner(ManualResetEventSlim gate) => _gate = gate;

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
            var outDir = Path.GetDirectoryName(resultPath);
            if (!string.IsNullOrEmpty(outDir))
            {
                File.WriteAllText(Path.Combine(outDir, "progress.json"),
                    """{"phase":"probe","elapsedSec":2.0,"packets":5,"leases":1,"message":"探测中"}""");
            }

            _gate.Wait(TimeSpan.FromSeconds(5));
            if (!string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, ResultJson);
            }

            return new ElevatedRunResult(true, false, false, 0, ResultJson);
        }
    }

    [Fact]
    public async Task DiscoverAsync_ReportsProgressFromProgressJson()
    {
        using var gate = new ManualResetEventSlim(false);
        var svc = new ConfigDhcpDiscoverService(@"C:\scripts", new ProgressRunner(gate));
        var req = new DhcpDiscoverRequest(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false,
            "admin", "pw", Array.Empty<string>(), Array.Empty<DhcpReservation>());
        var collector = new CollectingProgress("probe");

        var task = svc.DiscoverAsync(req, collector, CancellationToken.None);

        Assert.True(collector.Seen.Wait(TimeSpan.FromSeconds(5)), "未回报 progress.json 中的进度");
        gate.Set();
        Assert.NotNull(await task);
        Assert.Contains(collector.Items, p => p.Phase == "probe");
    }
}
