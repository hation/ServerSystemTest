using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// BatchMutationRunner：串行编排 + 继续错误归一化 + 进度上报（Index 从 1 起）。
/// 断言覆盖：调用顺序串行、单台异常归一为 Ok=false 并继续、Ok/Failed 聚合、进度 Index/Total/Host。
/// </summary>
public sealed class BatchMutationRunnerTests
{
    private sealed class CollectingProgress : IProgress<BatchHostProgress>
    {
        public List<BatchHostProgress> Items { get; } = new();
        public void Report(BatchHostProgress value) => Items.Add(value);
    }

    [Fact]
    public async Task RunAsync_Serial_ContinuesOnError_AndAggregates()
    {
        var calls = new List<string>();
        var prog = new CollectingProgress();
        var runner = new BatchMutationRunner();

        var outcome = await runner.RunAsync(
            new[] { "10.0.0.12", "10.0.0.13", "10.0.0.14" },
            (h, ct) =>
            {
                calls.Add(h);
                return Task.FromResult(new BatchHostResult(h, h != "10.0.0.13", h == "10.0.0.13" ? "exit 1" : ""));
            },
            prog, CancellationToken.None);

        Assert.Equal(new[] { "10.0.0.12", "10.0.0.13", "10.0.0.14" }, calls); // 串行且继续
        Assert.Equal(2, outcome.Ok);
        Assert.Equal(1, outcome.Failed);
        Assert.Equal(3, outcome.Results.Count);
        Assert.Equal("10.0.0.13", outcome.Results[1].Host);
        Assert.False(outcome.Results[1].Ok);
        // 每台至少一条进度，Index 从 1 起且单调
        Assert.Contains(prog.Items, p => p.Index == 1 && p.Total == 3 && p.Host == "10.0.0.12");
        Assert.Contains(prog.Items, p => p.Index == 3 && p.Total == 3 && p.Host == "10.0.0.14");
    }

    [Fact]
    public async Task RunAsync_PerHostThrows_NormalizedToFailed()
    {
        var runner = new BatchMutationRunner();
        var outcome = await runner.RunAsync(
            new[] { "10.0.0.12" },
            (h, ct) => throw new InvalidOperationException("boom"),
            null, CancellationToken.None);

        Assert.Equal(0, outcome.Ok);
        Assert.Equal(1, outcome.Failed);
        Assert.Contains("boom", outcome.Results[0].Reason);
    }
}
