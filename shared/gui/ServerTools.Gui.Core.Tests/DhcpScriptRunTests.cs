using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// <see cref="DhcpScriptRun.RunWithProgressAsync"/>：运行脚本的同时后台轮询 progress.json 回报进度，
/// 且 progress 为 null 时仍正常运行脚本。
/// </summary>
public sealed class DhcpScriptRunTests
{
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

    /// <summary>先写 progress.json（含可辨识 phase）再阻塞在 gate 的假 runner。</summary>
    private sealed class ProgressWritingRunner : IElevatedScriptRunner
    {
        private const string ResultJson = "{\"command\":\"discover\",\"mode\":\"dhcp\"}";

        private readonly string _progressPath;
        private readonly ManualResetEventSlim _gate;

        public ProgressWritingRunner(string progressPath, ManualResetEventSlim gate)
        {
            _progressPath = progressPath;
            _gate = gate;
        }

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
            File.WriteAllText(_progressPath,
                """{"phase":"probe","elapsedSec":2.0,"packets":5,"leases":1,"message":"探测中"}""");
            _gate.Wait(TimeSpan.FromSeconds(5));
            if (!string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, ResultJson);
            }

            return new ElevatedRunResult(true, false, false, 0, ResultJson);
        }
    }

    /// <summary>立即写结果并返回的假 runner。</summary>
    private sealed class ImmediateRunner : IElevatedScriptRunner
    {
        private const string ResultJson = "{\"command\":\"discover\",\"mode\":\"dhcp\"}";

        public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
            TimeSpan grace, string? stopFile, CancellationToken ct)
        {
            if (!string.IsNullOrEmpty(resultPath))
            {
                File.WriteAllText(resultPath, ResultJson);
            }

            return new ElevatedRunResult(true, false, false, 0, ResultJson);
        }
    }

    [Fact]
    public async Task RunWithProgressAsync_ReportsProgressFromFile_AndReturnsResult()
    {
        var dir = Directory.CreateTempSubdirectory().FullName;
        var resultPath = Path.Combine(dir, "result.json");
        var progressPath = Path.Combine(dir, "progress.json");

        using var gate = new ManualResetEventSlim(false);
        var runner = new ProgressWritingRunner(progressPath, gate);
        var collector = new CollectingProgress("probe");

        var task = DhcpScriptRun.RunWithProgressAsync(
            runner, @"C:\scripts\x.ps1", Array.Empty<string>(), resultPath, progressPath,
            TimeSpan.FromSeconds(1), null, collector, CancellationToken.None);

        Assert.True(collector.Seen.Wait(TimeSpan.FromSeconds(5)), "未回报 progress.json 中的进度");
        gate.Set();

        var result = await task;
        Assert.NotNull(result);
        Assert.Equal(0, result.ExitCode);
        Assert.False(result.Cancelled);
        Assert.Contains(collector.Items, p => p.Phase == "probe");
    }

    [Fact]
    public async Task RunWithProgressAsync_NullProgress_StillRuns()
    {
        var dir = Directory.CreateTempSubdirectory().FullName;
        var resultPath = Path.Combine(dir, "result.json");
        var progressPath = Path.Combine(dir, "progress.json");
        var runner = new ImmediateRunner();

        var result = await DhcpScriptRun.RunWithProgressAsync(
            runner, @"C:\scripts\x.ps1", Array.Empty<string>(), resultPath, progressPath,
            TimeSpan.FromSeconds(1), null, progress: null, CancellationToken.None);

        Assert.NotNull(result);
        Assert.Equal(0, result.ExitCode);
        Assert.Equal("{\"command\":\"discover\",\"mode\":\"dhcp\"}", result.ResultJson);
    }
}
