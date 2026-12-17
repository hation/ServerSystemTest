using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using H3CFruGui.Core;
using ServerTools.Gui.Core;
using Xunit;

namespace H3CFruGui.Tests;

/// <summary>
/// <see cref="FruDhcpDiscoverService"/>：拼接提权脚本参数（含 -LibDir/-StopFile/-StatePath）、
/// UAC 取消返回 null、结果 JSON 经共享 <see cref="DhcpOutcomeParser"/> 解析为契约候选。
/// </summary>
public sealed class FruDhcpDiscoverServiceTests
{
    private sealed class FakeRunner : IElevatedScriptRunner
    {
        private const string ResultJson =
            "{\"command\":\"discover\",\"mode\":\"dhcp\",\"ranges\":[\"10.0.0.12/32\"]," +
            "\"candidates\":[{\"ip\":\"10.0.0.12\",\"port\":443,\"brand\":\"H3C\",\"source\":\"dhcp\"}]," +
            "\"scanned\":[],\"leases\":[],\"network\":{\"restored\":true,\"reservations\":0}}";

        public bool Cancelled;
        public IReadOnlyList<string> LastArgs = Array.Empty<string>();
        public string? LastResultPath;

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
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
    public async Task DiscoverAsync_BuildsArgs_And_ParsesOutcome()
    {
        var runner = new FakeRunner();
        var svc = new FruDhcpDiscoverService(@"C:\scripts", runner);
        Assert.Equal(Path.Combine(@"C:\scripts", "discovery", "Invoke-HdmDhcpDiscovery.ps1"), svc.ScriptPath);

        var req = new DhcpDiscoverRequest(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false,
            "admin", "pw", Array.Empty<string>(), Array.Empty<DhcpReservation>());
        var outcome = await svc.DiscoverAsync(req, null, CancellationToken.None);

        Assert.NotNull(outcome);
        Assert.Equal("10.0.0.12", outcome!.Result.Candidates[0].Ip);
        // args 含 -InterfaceIndex 3 与 -PoolStart 10.0.0.10
        Assert.Contains("10.0.0.10", runner.LastArgs);
        Assert.Contains("3", runner.LastArgs);
        Assert.False(string.IsNullOrEmpty(runner.LastResultPath));
    }

    [Fact]
    public async Task DiscoverAsync_UacCancelled_ReturnsNull()
    {
        var runner = new FakeRunner { Cancelled = true };
        var svc = new FruDhcpDiscoverService(@"C:\scripts", runner);
        var req = new DhcpDiscoverRequest(3, "eth0", "", "10.0.0.10", "10.0.0.250", 24, 60, false,
            "admin", "pw", Array.Empty<string>(), Array.Empty<DhcpReservation>());

        Assert.Null(await svc.DiscoverAsync(req, null, CancellationToken.None));
    }
}
