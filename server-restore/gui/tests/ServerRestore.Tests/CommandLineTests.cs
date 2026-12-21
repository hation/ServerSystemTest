using ServerRestore.Cli;
using ServerRestore.Core.Model;
using ServerRestore.Core.Serialization;
using ServerRestore.Core.Store;

namespace ServerRestore.Tests;

/// <summary>
/// CLI 契约：参数解析、四个子命令的分发与退出码映射。全部用临时目录与本地快照文件，
/// 不建连、不发请求（probe/capture 的连线路径只由 Parse 层用例覆盖）。
/// </summary>
public sealed class CommandLineTests : IDisposable
{
    private readonly string _dir = TestPaths.TempDir();

    public void Dispose()
    {
        try
        {
            Directory.Delete(_dir, true);
        }
        catch (IOException)
        {
        }
    }

    [Fact]
    public void Parses_capture_with_host_and_out()
    {
        var parsed = CommandLine.Parse(["capture", "--host", "10.0.0.9", "--out", @"D:\snaps"]);

        Assert.True(parsed.IsValid);
        Assert.Null(parsed.Error);
        Assert.Equal(CliCommand.Capture, parsed.Command);
        Assert.Equal("10.0.0.9", parsed.Host);
        Assert.Equal(@"D:\snaps", parsed.Out);
        Assert.Equal("P0", parsed.Stage);
        Assert.Null(parsed.Store);
    }

    [Fact]
    public async Task Unknown_command_returns_arg_error()
    {
        var parsed = CommandLine.Parse(["restore", "--host", "10.0.0.9"]);
        Assert.False(parsed.IsValid);

        var (code, _, stderr) = await RunAsync("restore", "--host", "10.0.0.9");

        Assert.Equal(1, code);
        Assert.Equal(ExitCodes.ArgError, code);
        Assert.Contains("未知命令", stderr, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_with_fail_verdict_maps_to_exit_2()
    {
        var baseline = WriteSnapshot(TestSnapshots.P0(), "baseline.json");
        var actual = TestSnapshots.P0() with
        {
            Identity = TestSnapshots.P0().Identity with { SerialNumber = "210235A1CHANGED" }
        };
        var actualPath = WriteSnapshot(actual, "actual.json");

        var (code, stdout, _) = await RunAsync(
            "verify", "--actual", actualPath, "--baseline", baseline, "--store", _dir);

        Assert.Equal(ExitCodes.VerifyFailed, code);
        Assert.Equal(2, code);
        Assert.Contains("Fail", stdout, StringComparison.Ordinal);
        Assert.Contains("r1.identity.serial_number", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_with_unverified_maps_to_exit_4()
    {
        var baseline = WriteSnapshot(TestSnapshots.P0(), "baseline.json");
        var actualPath = WriteSnapshot(WithoutCpuKnowledge(), "actual.json");

        var (code, stdout, _) = await RunAsync(
            "verify", "--actual", actualPath, "--baseline", baseline, "--store", _dir);

        Assert.Equal(ExitCodes.Unverified, code);
        Assert.Equal(4, code);
        Assert.Contains("Unverified", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_without_baseline_returns_exit_4()
    {
        var actualPath = WriteSnapshot(TestSnapshots.P0(), "actual.json");

        var (code, stdout, _) = await RunAsync("verify", "--actual", actualPath, "--store", EmptyStore());

        Assert.Equal(ExitCodes.Unverified, code);
        Assert.Contains("无基线", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_without_serial_in_snapshot_treats_baseline_as_missing()
    {
        var actual = TestSnapshots.P0() with
        {
            Identity = TestSnapshots.P0().Identity with { SerialNumber = string.Empty }
        };
        var actualPath = WriteSnapshot(actual, "no-serial.json");

        var (code, stdout, _) = await RunAsync("verify", "--actual", actualPath, "--store", EmptyStore());

        Assert.Equal(ExitCodes.Unverified, code);
        Assert.Contains("无基线", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Cancelled_run_returns_interrupted()
    {
        using var cts = new CancellationTokenSource();
        cts.Cancel();
        var stdout = new StringWriter();
        var stderr = new StringWriter();

        var code = await Program.RunAsync(
            ["verify", "--sn", "210235A1XX", "--store", EmptyStore()],
            stdout,
            stderr,
            TextReader.Null,
            cts.Token);

        Assert.Equal(ExitCodes.Interrupted, code);
        Assert.Equal(5, code);
        Assert.Contains("中断", stderr.ToString(), StringComparison.Ordinal);
    }

    [Fact]
    public async Task Plaintext_password_argument_is_rejected()
    {
        foreach (var args in new[]
                 {
                     new[] { "probe", "--host", "10.0.0.9", "--password", "s3cret" },
                     new[] { "probe", "--host", "10.0.0.9", "--password=s3cret" },
                 })
        {
            var parsed = CommandLine.Parse(args);
            Assert.False(parsed.IsValid);
            Assert.Contains("--password-file", parsed.Error, StringComparison.Ordinal);

            var (code, stdout, stderr) = await RunAsync(args);
            Assert.Equal(ExitCodes.ArgError, code);
            Assert.Contains("--password-file", stderr, StringComparison.Ordinal);
            // 明文口令不得出现在任何输出里
            Assert.DoesNotContain("s3cret", stdout, StringComparison.Ordinal);
            Assert.DoesNotContain("s3cret", stderr, StringComparison.Ordinal);
        }
    }

    [Fact]
    public async Task Report_accepts_only_markdown_format()
    {
        var actualPath = WriteSnapshot(TestSnapshots.P0(), "actual.json");

        var (code, _, stderr) = await RunAsync(
            "report", "--actual", actualPath, "--store", EmptyStore(), "--format", "html");

        Assert.Equal(ExitCodes.ArgError, code);
        Assert.Contains("md", stderr, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Report_writes_markdown_file()
    {
        var baseline = WriteSnapshot(TestSnapshots.P0(), "baseline.json");
        var actualPath = WriteSnapshot(TestSnapshots.P0(), "actual.json");
        var reportPath = Path.Combine(_dir, "out", "report.md");

        var (code, stdout, _) = await RunAsync(
            "report", "--actual", actualPath, "--baseline", baseline, "--format", "md", "--out", reportPath);

        Assert.Equal(ExitCodes.Ok, code);
        Assert.Contains("# 服务器还原验收报告", File.ReadAllText(reportPath), StringComparison.Ordinal);
        Assert.Contains(reportPath, stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_uses_latest_p0_baseline_by_serial_when_baseline_omitted()
    {
        var store = new SnapshotStore(_dir);
        store.Save(WithStage(TestSnapshots.P0(), "P0"));
        store.Save(WithStage(TestSnapshots.P0(), "P3"));

        var (code, stdout, _) = await RunAsync("verify", "--sn", "210235A1XX", "--store", _dir);

        Assert.Equal(ExitCodes.Ok, code);
        Assert.Contains("Pass", stdout, StringComparison.Ordinal);
        Assert.Contains("P0", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_without_any_snapshot_returns_arg_error()
    {
        var (code, _, stderr) = await RunAsync("verify", "--sn", "NOSUCHSN", "--store", EmptyStore());

        Assert.Equal(ExitCodes.ArgError, code);
        Assert.Contains("NOSUCHSN", stderr, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_reports_snapshots_it_could_not_read()
    {
        // 库里有读不了的快照必须报数：否则"少了一份可比对的快照"会被当成没发生
        var store = new SnapshotStore(_dir);
        var p0 = store.Save(WithStage(TestSnapshots.P0(), "P0"));
        store.Save(WithStage(TestSnapshots.P0(), "P3"));
        File.WriteAllText(Path.Combine(Path.GetDirectoryName(p0)!, "P3-9.json"), "{ \"meta\": {");

        var (code, stdout, _) = await RunAsync("verify", "--sn", "210235A1XX", "--store", _dir);

        Assert.Equal(ExitCodes.Ok, code);
        Assert.Contains("另有 1 份快照读取失败（已跳过）", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_says_so_when_the_current_snapshot_is_also_p0()
    {
        // 最新一份也是 P0 时，本次比对只说明采集稳定性；不能说成"还原后状态与基线一致"
        var store = new SnapshotStore(_dir);
        var first = WithStage(TestSnapshots.P0(), "P0");
        store.Save(first);
        store.Save(first with
        {
            Meta = first.Meta with
            {
                SnapshotId = "P0-210235A1XX-second",
                CollectedAt = first.Meta.CollectedAt.AddHours(1),
            },
        });

        var (code, stdout, _) = await RunAsync("verify", "--sn", "210235A1XX", "--store", _dir);

        Assert.Equal(ExitCodes.Ok, code);
        Assert.Contains("当前快照本身也是 P0", stdout, StringComparison.Ordinal);
        Assert.Contains("不代表还原后状态", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Report_without_out_keeps_stdout_pure_markdown()
    {
        // report 不带 --out 时 stdout 就是报告正文：诊断提示必须走 stderr，否则会污染 Markdown
        var store = new SnapshotStore(_dir);
        var p0 = store.Save(WithStage(TestSnapshots.P0(), "P0"));
        store.Save(WithStage(TestSnapshots.P0(), "P3"));
        File.WriteAllText(Path.Combine(Path.GetDirectoryName(p0)!, "P3-9.json"), "{ \"meta\": {");

        var (code, stdout, stderr) = await RunAsync("report", "--sn", "210235A1XX", "--store", _dir);

        Assert.Equal(ExitCodes.Ok, code);
        Assert.StartsWith("# 服务器还原验收报告", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("另有", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("当前快照本身也是 P0", stdout, StringComparison.Ordinal);
        Assert.Contains("另有 1 份快照读取失败（已跳过）", stderr, StringComparison.Ordinal);
    }

    [Fact]
    public void Parses_report_with_mask_switch()
    {
        var parsed = CommandLine.Parse(["report", "--sn", "210235A1XX", "--mask"]);
        Assert.True(parsed.IsValid);
        Assert.True(parsed.Mask);

        // 不给 --mask 时默认关，保证既有输出逐字节不变
        Assert.False(CommandLine.Parse(["report", "--sn", "210235A1XX"]).Mask);
    }

    [Fact]
    public async Task Report_without_mask_keeps_device_identifiers()
    {
        var store = new SnapshotStore(_dir);
        store.Save(TestSnapshots.P0());
        store.Save(MaskableActual());

        var (code, stdout, _) = await RunAsync("report", "--sn", "210235A1XX", "--store", _dir);

        Assert.Equal(ExitCodes.VerifyFailed, code);
        Assert.Contains("210235A1XX", stdout, StringComparison.Ordinal);
        Assert.Contains("192.168.1.99", stdout, StringComparison.Ordinal);
        Assert.Contains("svcacct", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("***", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Report_with_mask_hides_device_identifiers()
    {
        var store = new SnapshotStore(_dir);
        store.Save(TestSnapshots.P0());
        store.Save(MaskableActual());

        var plain = await RunAsync("report", "--sn", "210235A1XX", "--store", _dir);
        var (code, stdout, _) = await RunAsync("report", "--sn", "210235A1XX", "--store", _dir, "--mask");

        // 脱敏只改报告正文，不改校验结论（退出码不变）
        Assert.Equal(plain.Code, code);
        Assert.Equal(ExitCodes.VerifyFailed, code);

        Assert.DoesNotContain("210235A1XX", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("192.168.1.99", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("192.168.1.10", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("svcacct", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("operator", stdout, StringComparison.Ordinal);
        Assert.DoesNotContain("bmc-01.example.com", stdout, StringComparison.Ordinal);
        Assert.Contains("***", stdout, StringComparison.Ordinal);
        // 结构保留
        Assert.StartsWith("# 服务器还原验收报告", stdout, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Verify_out_report_respects_mask_switch()
    {
        var store = new SnapshotStore(_dir);
        store.Save(TestSnapshots.P0());
        store.Save(MaskableActual());
        var plain = Path.Combine(_dir, "plain.md");
        var masked = Path.Combine(_dir, "masked.md");

        await RunAsync("verify", "--sn", "210235A1XX", "--store", _dir, "--out", plain);
        await RunAsync("verify", "--sn", "210235A1XX", "--store", _dir, "--out", masked, "--mask");

        Assert.Contains("210235A1XX", File.ReadAllText(plain), StringComparison.Ordinal);
        Assert.DoesNotContain("210235A1XX", File.ReadAllText(masked), StringComparison.Ordinal);
        Assert.Contains("***", File.ReadAllText(masked), StringComparison.Ordinal);
    }

    private static async Task<(int Code, string Stdout, string Stderr)> RunAsync(params string[] args)
    {
        var stdout = new StringWriter();
        var stderr = new StringWriter();
        var code = await Program.RunAsync(args, stdout, stderr, TextReader.Null, CancellationToken.None);
        return (code, stdout.ToString(), stderr.ToString());
    }

    private string EmptyStore()
    {
        var path = Path.Combine(_dir, "empty-store");
        Directory.CreateDirectory(path);
        return path;
    }

    private string WriteSnapshot(Snapshot snapshot, string name)
    {
        var path = Path.Combine(_dir, name);
        File.WriteAllText(path, SnapshotJson.Serialize(snapshot));
        return path;
    }

    private static Snapshot WithStage(Snapshot snapshot, string stage) => snapshot with
    {
        Meta = snapshot.Meta with { Stage = stage, SnapshotId = $"{stage}-{snapshot.Identity.SerialNumber}" }
    };

    /// <summary>
    /// 一份"带着可脱敏设备标识"的当前快照：改名一个 BMC 账号（差异表出现用户名）、
    /// 换 BMC IP（差异表出现地址），并塞一条含 FQDN 主机名的 unknown，用作 <c>--mask</c> 用例的数据源。
    /// </summary>
    private static Snapshot MaskableActual()
    {
        var p0 = TestSnapshots.P0();
        return p0 with
        {
            Meta = p0.Meta with
            {
                Stage = "P1",
                SnapshotId = "P1-210235A1XX-20260102T080000000",
                CollectedAt = p0.Meta.CollectedAt.AddHours(1),
                Unknowns = ["bmc.network 不可读：无法连接 bmc-01.example.com"],
            },
            Bmc = p0.Bmc with
            {
                Users = [new BmcUser("admin", "Administrator", true), new BmcUser("svcacct", "Operator", false)],
                Network = new BmcNetwork("192.168.1.99", false),
            },
        };
    }

    /// <summary>CPU 没采到（unknowns 提到 identity.cpus）→ 关键 R1 规则只能判 Unverified。</summary>
    private static Snapshot WithoutCpuKnowledge()
    {
        var snapshot = TestSnapshots.P0();
        return snapshot with
        {
            Meta = snapshot.Meta with
            {
                SnapshotId = "snap-p3",
                Stage = "P3",
                Unknowns = ["identity.cpus 为空"]
            },
            Identity = snapshot.Identity with { Cpus = [] }
        };
    }
}
