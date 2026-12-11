using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using ServerTools.Gui.Core;
using JsonResultParser = AotoDevOpsGui.Core.Parsing.JsonResultParser;

namespace AotoDevOpsGui.Tests.Integration;

/// <summary>
/// 真实 Batch-OSDeploy CLI + CLI 自带 Mock 的全流程集成测试：
/// 所有断言都来自真实 PowerShell 进程的退出码、JSON 输出、计划文件与 journal.jsonl，
/// 不替换 CLI 或运行时。非 Windows / CLI 缺失 / PowerShell 不可用时整类显式 Skip。
/// </summary>
[Trait("Category", "Integration")]
public sealed class CliIntegrationTests
{
    private const string HostA = "192.0.2.11";
    private const string HostB = "192.0.2.12";

    [IntegrationFact]
    public async Task Help_ExitsZero_AndPrintsUsage()
    {
        using var ctx = CliTestContext.Create();

        var result = await ctx.RunAsync("help", Array.Empty<string>());

        Assert.Equal(0, result.ExitCode);
        Assert.Contains("Batch-OSDeploy", result.StdOut);
    }

    [IntegrationFact]
    public async Task InvalidArguments_ExitCodeIsTwo()
    {
        using var ctx = CliTestContext.Create();

        // -MockRuntime 只允许 install/retry；discover 上非法。
        var result = await ctx.RunAsync("discover", new[] { "-MockRuntime" });

        Assert.Equal(2, result.ExitCode);
    }

    [IntegrationFact]
    public async Task Discover_MockJson_ReturnsTwoCandidates()
    {
        using var ctx = CliTestContext.Create();

        var result = await ctx.RunAsync(
            "discover",
            new[] { "-User", "admin", "-Brands", "H3C", "-Mock", "-Json" });

        Assert.Equal(0, result.ExitCode);
        var discover = JsonResultParser.Parse<DiscoverResult>(result.StdOut);
        Assert.Equal(2, discover.Candidates.Count);
        Assert.Equal(
            new[] { HostA, HostB },
            discover.Candidates.Select(c => c.Ip).OrderBy(ip => ip, StringComparer.Ordinal).ToArray());
        Assert.All(discover.Candidates, c => Assert.Equal("H3C", c.Brand));
        Assert.Equal(2, discover.Scanned.Count);
        Assert.NotNull(discover.Summary);
        Assert.Equal(2, discover.Summary!.Candidates);
    }

    [IntegrationFact]
    public async Task Prepare_Mock_CreatesPlanWithTwoHosts()
    {
        using var ctx = CliTestContext.Create();

        var prepare = await ctx.PrepareMockAsync();

        Assert.Equal(2, prepare.Hosts);
        Assert.Equal(2, prepare.Allowed);
        Assert.True(File.Exists(prepare.PlanPath));

        var plan = new PlanReader().Read(prepare.PlanPath);
        Assert.Equal(prepare.PlanId, plan.PlanId);
        Assert.Equal(2, plan.Hosts.Count);
        Assert.All(plan.Hosts, h => Assert.True(h.Allowed));
        Assert.Equal(ctx.ShareDir, plan.Share?.Path);
    }

    [IntegrationFact]
    public async Task Install_MockRuntime_StreamsFinalStatesToLiveJournal()
    {
        using var ctx = CliTestContext.Create();
        var prepare = await ctx.PrepareMockAsync();

        // 预先写入一条基线之前的旧记录，验证 JournalTailer 不会重放。
        var journalPath = CliTestContext.JournalPath(prepare.PlanPath);
        var oldLine = "{\"ts\":\"old\",\"ip\":\"192.0.2.99\",\"state\":\"DONE\",\"reason\":\"stale\",\"attempt\":1,\"startedAt\":\"\",\"finishedAt\":\"\",\"evidence\":\"\"}\n";
        File.WriteAllText(journalPath, oldLine, new UTF8Encoding(false));

        var tailer = new JournalTailer(journalPath);
        var observed = new List<JournalEntry>();
        using var pollCts = new CancellationTokenSource();
        var pollTask = Task.Run(async () =>
        {
            while (!pollCts.IsCancellationRequested)
            {
                foreach (var entry in tailer.ReadNew())
                {
                    observed.Add(entry);
                }

                try
                {
                    await Task.Delay(20, pollCts.Token);
                }
                catch (OperationCanceledException)
                {
                    break;
                }
            }
        });

        var result = await ctx.InstallMockRuntimeAsync(prepare.PlanPath);

        pollCts.Cancel();
        await pollTask;
        foreach (var entry in tailer.ReadNew())
        {
            observed.Add(entry);
        }

        Assert.Equal(0, result.ExitCode);
        var install = JsonResultParser.Parse<InstallBatchResult>(result.StdOut);
        Assert.Equal(2, install.Total);
        Assert.Equal(2, install.Done);
        Assert.Equal(0, install.Failed);
        Assert.All(install.Results, r => Assert.Equal("DONE_UNVERIFIED", r.State));

        Assert.Equal(2, observed.Count);
        Assert.DoesNotContain(observed, e => e.Ip == "192.0.2.99");
        Assert.All(observed, e => Assert.Equal("DONE_UNVERIFIED", e.State));
        Assert.Equal(
            new[] { HostA, HostB },
            observed.Select(e => e.Ip).OrderBy(ip => ip, StringComparer.Ordinal).ToArray());
    }

    [IntegrationFact]
    public async Task Status_AfterInstall_CountsMatchPlan()
    {
        using var ctx = CliTestContext.Create();
        var prepare = await ctx.PrepareMockAsync();
        var install = await ctx.InstallMockRuntimeAsync(prepare.PlanPath);
        Assert.Equal(0, install.ExitCode);

        var result = await ctx.Client.StatusAsync(prepare.PlanPath, ctx.CreateOptions());

        Assert.Equal(0, result.ExitCode);
        var status = JsonResultParser.Parse<StatusResult>(result.StdOut);
        Assert.Equal(prepare.PlanId, status.PlanId);
        Assert.Equal(2, status.Total);
        Assert.Equal(2, status.Done);
        Assert.Equal(0, status.Failed);
        Assert.Equal(0, status.Skipped);
        Assert.True(status.JournalCount >= 2, $"journalCount 应至少为 2，实际 {status.JournalCount}");
        Assert.Equal(2, status.Hosts.Count);
        Assert.All(status.Hosts, h => Assert.Equal("DONE_UNVERIFIED", h.State));
    }

    [IntegrationFact]
    public async Task Retry_MockRuntime_RerunsOnlyFailedHost()
    {
        using var ctx = CliTestContext.Create();
        var prepare = await ctx.PrepareMockAsync();
        var install = await ctx.InstallMockRuntimeAsync(prepare.PlanPath);
        Assert.Equal(0, install.ExitCode);

        // 人为把 HostB 标记为 FAILED，模拟单机失败后的重试。
        var planJson = JsonNode.Parse(File.ReadAllText(prepare.PlanPath))!.AsObject();
        var hosts = planJson["hosts"]!.AsArray();
        foreach (var host in hosts)
        {
            if ((string?)host!["ip"] == HostB)
            {
                host.AsObject()["state"] = "FAILED(TEST)";
            }
        }

        File.WriteAllText(
            prepare.PlanPath,
            planJson.ToJsonString(new JsonSerializerOptions { WriteIndented = true }),
            new UTF8Encoding(false));

        var journalPath = CliTestContext.JournalPath(prepare.PlanPath);
        var tailer = new JournalTailer(journalPath);

        var retry = await ctx.RetryMockRuntimeAsync(prepare.PlanPath);

        Assert.Equal(0, retry.ExitCode);
        var result = JsonResultParser.Parse<InstallBatchResult>(retry.StdOut);
        Assert.Equal(2, result.Total);
        Assert.Equal(2, result.Done);
        Assert.Equal(0, result.Failed);
        Assert.Equal(1, result.Resumed);
        Assert.Single(result.Results);
        Assert.Equal(HostB, result.Results[0].Ip);
        Assert.Equal("DONE_UNVERIFIED", result.Results[0].State);

        var newEntries = tailer.ReadNew();
        Assert.Single(newEntries);
        Assert.Equal(HostB, newEntries[0].Ip);
        Assert.Equal("DONE_UNVERIFIED", newEntries[0].State);
        Assert.Equal(2, newEntries[0].Attempt);

        var plan = new PlanReader().Read(prepare.PlanPath);
        Assert.Equal(1, plan.Hosts.Single(h => h.Ip == HostA).Attempts);
        Assert.Equal(2, plan.Hosts.Single(h => h.Ip == HostB).Attempts);
    }

    [IntegrationFact]
    public async Task Cleanup_MockYes_RemovesAnswerDisks()
    {
        using var ctx = CliTestContext.Create();
        var prepare = await ctx.PrepareMockAsync();

        var answerA = Path.Combine(ctx.ShareDir, $"answer-{prepare.PlanId}-{HostA}.img");
        var answerB = Path.Combine(ctx.ShareDir, $"answer-{prepare.PlanId}-{HostB}.img");
        File.WriteAllBytes(answerA, new byte[] { 1 });
        File.WriteAllBytes(answerB, new byte[] { 1 });

        var result = await ctx.RunAsync(
            "cleanup",
            new[] { "-Plan", prepare.PlanPath, "-Mock", "-Yes", "-Json" });

        Assert.Equal(0, result.ExitCode);
        var cleanup = JsonResultParser.Parse<CleanupResult>(result.StdOut);
        Assert.Equal(2, cleanup.Cleaned);
        Assert.Equal(0, cleanup.Failed);
        Assert.Equal(2, cleanup.Results.Count);
        Assert.All(cleanup.Results, r => Assert.Equal("CLEANED", r.State));
        Assert.False(File.Exists(answerA), "HostA 应答盘应被 cleanup 删除");
        Assert.False(File.Exists(answerB), "HostB 应答盘应被 cleanup 删除");
    }

    [IntegrationFact]
    public async Task BmcAccount_MockYes_CreatesAccounts()
    {
        using var ctx = CliTestContext.Create();
        var prepare = await ctx.PrepareMockAsync();

        var result = await ctx.RunAsync(
            "bmc-account",
            new[] { "-Plan", prepare.PlanPath, "-Action", "EnsureOps", "-User", "ops", "-Role", "Administrator", "-Yes", "-Mock", "-Json" },
            newSecret: "Gui-New-Pass-1");

        Assert.Equal(0, result.ExitCode);
        var bmc = JsonResultParser.Parse<BmcAccountResult>(result.StdOut);
        Assert.Equal(2, bmc.Total);
        Assert.Equal(2, bmc.Ok);
        Assert.Equal(0, bmc.Failed);
        Assert.All(bmc.Results, r =>
        {
            Assert.True(r.Ok);
            Assert.Equal("created", r.Action);
        });
    }

    [IntegrationFact]
    public async Task Secrets_NeverLeakToCommandLogOutputOrException()
    {
        using var ctx = CliTestContext.Create();
        var sentinel = "GUI_SENTINEL_" + Guid.NewGuid().ToString("N");
        var newSentinel = "GUI_SENTINEL_" + Guid.NewGuid().ToString("N");

        // 1) 成功路径：secret 经环境变量注入，stdout/stderr 不得出现明文。
        var ok = await ctx.RunAsync(
            "discover",
            new[] { "-User", "admin", "-Brands", "H3C", "-Mock", "-Json" },
            secret: sentinel);
        Assert.Equal(0, ok.ExitCode);
        Assert.DoesNotContain(sentinel, ok.StdOut);
        Assert.DoesNotContain(sentinel, ok.StdErr);

        // 2) 失败路径：newSecret 经环境变量注入，CliCommandException 必须脱敏。
        var missingPlan = Path.Combine(ctx.OutputDir, "missing-plan.json");
        var ex = await Assert.ThrowsAsync<CliCommandException>(() => ctx.Client.BmcAccountAsync(
            missingPlan,
            "EnsureOps",
            "ops",
            newSentinel,
            "Administrator",
            yes: true,
            options: ctx.CreateOptions()));
        Assert.Equal("bmc-account", ex.Command);
        Assert.Equal(2, ex.ExitCode);
        Assert.DoesNotContain(newSentinel, ex.Message);
        Assert.DoesNotContain(newSentinel, ex.StdErr);
        Assert.DoesNotContain(newSentinel, ex.ToString());

        // 3) cmdlog 只保留环境变量名与掩码。
        Assert.True(File.Exists(ctx.CmdLogPath), "cmdlog 应已写入");
        var cmdLog = File.ReadAllText(ctx.CmdLogPath);
        Assert.DoesNotContain(sentinel, cmdLog);
        Assert.DoesNotContain(newSentinel, cmdLog);
        Assert.Contains("AOTO_GUI_SECRET=***", cmdLog);
        Assert.Contains("AOTO_GUI_NEW_SECRET=***", cmdLog);

        // 4) 应用日志同样不应出现哨兵（日志文件可能尚未创建，存在才校验）。
        if (File.Exists(AppLogger.FilePath))
        {
            Assert.DoesNotContain(sentinel, File.ReadAllText(AppLogger.FilePath));
            Assert.DoesNotContain(newSentinel, File.ReadAllText(AppLogger.FilePath));
        }

        // 5) 脱敏器覆盖命令行实际使用的带引号口令形态与 key=value 形态。
        var redacted = LogRedactor.Redact($"-Pass '{sentinel}' password={sentinel} -NewPass '{newSentinel}'");
        Assert.DoesNotContain(sentinel, redacted);
        Assert.DoesNotContain(newSentinel, redacted);
    }

    [IntegrationFact]
    public async Task Install_CancelDuringMockRun_KillsProcessTree()
    {
        using var ctx = CliTestContext.Create();
        var prepare = await ctx.PrepareMockAsync();

        Assert.Empty(await ctx.FindLeftoverPowerShellAsync());

        // CLI 冷启动实测约 1s（PowerShell 5.1 启动 + 脚本导入），
        // 在 250ms 取消可稳定落在进程启动与 mock 安装完成之间。
        using var cts = new CancellationTokenSource();
        cts.CancelAfter(TimeSpan.FromMilliseconds(250));

        var result = await ctx.InstallMockRuntimeAsync(prepare.PlanPath, cts.Token);

        Assert.True(result.Canceled, "取消应体现在 ProcessResult.Canceled");
        Assert.False(result.TimedOut);
        Assert.True(result.Duration < TimeSpan.FromSeconds(10), $"取消耗时过长：{result.Duration}");

        IReadOnlyList<int> leftover = Array.Empty<int>();
        var stopwatch = Stopwatch.StartNew();
        while (stopwatch.Elapsed < TimeSpan.FromSeconds(10))
        {
            leftover = await ctx.FindLeftoverPowerShellAsync();
            if (leftover.Count == 0)
            {
                break;
            }

            await Task.Delay(100);
        }

        Assert.Empty(leftover);
    }
}
