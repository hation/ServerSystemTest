using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using AotoDevOpsGui.Core.Dhcp;
using ServerTools.Gui.Core;
using Xunit;

namespace AotoDevOpsGui.Tests.Dhcp;

/// <summary>
/// <see cref="AotoDhcpDiscoverService"/>：拼接提权脚本参数（aoto 材料化脚本 + <c>-LibDir &lt;root&gt;\vendor</c> +
/// <c>-StopFile</c>/<c>-StatePath</c>）、UAC 取消返回 <c>null</c>、结果 JSON 经共享 <see cref="DhcpOutcomeParser"/>
/// 解析为契约候选，且 <c>DiscoverAsync</c> 不阻塞调用线程。
/// </summary>
public sealed class AotoDhcpDiscoverServiceTests
{
    private const string CandidateIp = "10.0.0.12";

    private sealed class FakeRunner : IElevatedScriptRunner
    {
        /// <summary>UAC 被取消的错误码（与 <see cref="ElevatedScriptRunner"/> 一致）。</summary>
        public const int UacCancelled = 1223;

        private readonly string? _candidateIp;
        private readonly int _exitCode;

        public FakeRunner(string? candidateIp, int exitCode)
        {
            _candidateIp = candidateIp;
            _exitCode = exitCode;
        }

        public string? ScriptPath { get; private set; }

        public IReadOnlyList<string> Args { get; private set; } = Array.Empty<string>();

        public string? ResultPath { get; private set; }

        /// <summary>取开关后紧跟的取值（如 <c>-LibDir</c>）；未命中返回 <c>null</c>。</summary>
        public string? ArgValue(string name)
        {
            for (var i = 0; i + 1 < Args.Count; i++)
            {
                if (string.Equals(Args[i], name, StringComparison.Ordinal))
                {
                    return Args[i + 1];
                }
            }

            return null;
        }

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
            ScriptPath = scriptPath;
            Args = args;
            ResultPath = resultPath;

            var cancelled = _exitCode == UacCancelled;
            var json = cancelled ? null : ResultJson(_candidateIp);
            if (!cancelled && json is not null && !string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, json);
            }

            return new ElevatedRunResult(!cancelled, cancelled, false, cancelled ? UacCancelled : _exitCode, json);
        }

        private static string ResultJson(string? ip) =>
            "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
            "\"candidates\":[{\"ip\":\"" + ip + "\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
            "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}";
    }

    /// <summary>建一个仅含占位脚本的假 aoto 根目录（脚本无需可执行，仅用于路径拼接）。</summary>
    private static string CreateFakeAotoRoot()
    {
        var root = Path.Combine(Path.GetTempPath(), "aoto-dhcp-test-" + Guid.NewGuid().ToString("N"));
        var scriptDir = Path.Combine(root, "components", "HdmDiscovery");
        Directory.CreateDirectory(scriptDir);
        File.WriteAllText(Path.Combine(scriptDir, "Invoke-HdmDhcpDiscovery.ps1"), "# placeholder");
        return root;
    }

    private static DhcpDiscoverRequest Request() =>
        new(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false,
            "admin", "pwd", Array.Empty<string>(), Array.Empty<DhcpReservation>());

    [Fact]
    public async Task DiscoverAsync_UsesComponentAndVendorLibDir_And_ParsesCandidate()
    {
        var root = CreateFakeAotoRoot();
        var fake = new FakeRunner(candidateIp: CandidateIp, exitCode: 0);
        var svc = new AotoDhcpDiscoverService(root, fake);

        var outcome = await svc.DiscoverAsync(Request(), progress: null, CancellationToken.None);

        Assert.EndsWith(Path.Combine("components", "HdmDiscovery", "Invoke-HdmDhcpDiscovery.ps1"), fake.ScriptPath);
        Assert.Contains("-LibDir", fake.Args);
        Assert.Equal(Path.Combine(root, "vendor"), fake.ArgValue("-LibDir"));
        Assert.Contains("-StopFile", fake.Args);
        Assert.Contains("-StatePath", fake.Args);
        Assert.Equal(CandidateIp, outcome!.Result.Candidates[0].Ip);
    }

    [Fact]
    public async Task DiscoverAsync_UacCancelled_ReturnsNull()
    {
        var svc = new AotoDhcpDiscoverService(
            CreateFakeAotoRoot(), new FakeRunner(candidateIp: null, exitCode: FakeRunner.UacCancelled));

        Assert.Null(await svc.DiscoverAsync(Request(), progress: null, CancellationToken.None));
    }

    /// <summary>阻塞直到被放行的 runner：用于证明 <c>DiscoverAsync</c> 不阻塞调用线程（真异步）。</summary>
    private sealed class BlockingRunner : IElevatedScriptRunner
    {
        private readonly ManualResetEventSlim _gate;

        public BlockingRunner(ManualResetEventSlim gate) => _gate = gate;

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
            _gate.Wait(ct);
            var json =
                "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
                "\"candidates\":[{\"ip\":\"" + CandidateIp + "\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
                "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}";
            if (!string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, json);
            }

            return new ElevatedRunResult(true, false, false, 0, json);
        }
    }

    [Fact]
    public async Task DiscoverAsync_DoesNotBlockCallingThread()
    {
        using var gate = new ManualResetEventSlim(false);
        var svc = new AotoDhcpDiscoverService(CreateFakeAotoRoot(), new BlockingRunner(gate));

        var discoverTask = svc.DiscoverAsync(Request(), progress: null, CancellationToken.None);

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
            var json =
                "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
                "\"candidates\":[{\"ip\":\"" + CandidateIp + "\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
                "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}";
            if (!string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, json);
            }

            return new ElevatedRunResult(true, false, false, 0, json);
        }
    }

    [Fact]
    public async Task DiscoverAsync_ReportsProgressFromProgressJson()
    {
        using var gate = new ManualResetEventSlim(false);
        var svc = new AotoDhcpDiscoverService(CreateFakeAotoRoot(), new ProgressRunner(gate));
        var collector = new CollectingProgress("probe");

        var task = svc.DiscoverAsync(Request(), collector, CancellationToken.None);

        Assert.True(collector.Seen.Wait(TimeSpan.FromSeconds(5)), "未回报 progress.json 中的进度");
        gate.Set();
        Assert.NotNull(await task);
        Assert.Contains(collector.Items, p => p.Phase == "probe");
    }
}
