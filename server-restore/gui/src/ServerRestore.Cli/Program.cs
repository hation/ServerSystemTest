using System.Text;
using System.Text.Json;
using ServerRestore.Core.Brands;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Probe;
using ServerRestore.Core.Report;
using ServerRestore.Core.Store;
using ServerRestore.Core.Transport;
using ServerRestore.Core.Verify;

namespace ServerRestore.Cli;

/// <summary>
/// CLI 入口：<c>probe</c> / <c>capture</c> / <c>verify</c> / <c>report</c> 与退出码。
/// <para>
/// 三条硬约定：
/// 1. <b>只读</b>：只建 <see cref="RedfishClient"/>（仅 GET），不碰任何 Actions 路径；
/// 2. <b>口令不外泄</b>：只从 <c>--password-file</c> 或交互（掩码）读，明文参数在解析阶段即判参数错误；
/// 3. <b>不吞异常、不用 0 兜底</b>：连接/文件错误写 stderr 并退 1，校验 FAIL 退 2、Unverified 退 4。
/// </para>
/// </summary>
public static class Program
{
    private const string BaselineStage = CommandLine.DefaultStage;

    // 与能力探测同一口径（设计文档 10.4）：Redfish 读 30s / 重试 2
    private static readonly TimeSpan ReadTimeout = TimeSpan.FromSeconds(30);
    private const int ReadRetries = 2;

    /// <summary>
    /// 进程入口：Ctrl+C 不交给运行时直接终止，而是先取消再走退出码 5（现场"按了 Ctrl+C"要能被脚本识别成中断）。
    /// </summary>
    public static async Task<int> Main(string[] args)
    {
        using var cts = new CancellationTokenSource();
        ConsoleCancelEventHandler onCancel = (_, e) =>
        {
            e.Cancel = true;
            cts.Cancel();
        };

        Console.CancelKeyPress += onCancel;
        try
        {
            return await RunAsync(args, Console.Out, Console.Error, Console.In, cts.Token).ConfigureAwait(false);
        }
        finally
        {
            Console.CancelKeyPress -= onCancel;
        }
    }

    /// <summary>
    /// 可注入标准输入输出的入口：测试用临时快照文件跑 verify/report，不真连网、不重定向控制台。
    /// </summary>
    public static async Task<int> RunAsync(
        string[] args,
        TextWriter stdout,
        TextWriter stderr,
        TextReader stdin,
        CancellationToken ct)
    {
        var command = CommandLine.Parse(args);
        if (command.IsHelp)
        {
            stdout.Write(CommandLine.Usage);
            return ExitCodes.Ok;
        }

        if (!command.IsValid)
        {
            stderr.WriteLine(command.Error ?? "参数错误");
            stderr.WriteLine();
            stderr.Write(CommandLine.Usage);
            return ExitCodes.ArgError;
        }

        try
        {
            // verify/report 是纯本地计算、不看令牌，这里先统一挡一次，保证已取消时一律退 5
            ct.ThrowIfCancellationRequested();

            return command.Command switch
            {
                CliCommand.Probe => await ProbeAsync(command, stdout, stderr, stdin, ct).ConfigureAwait(false),
                CliCommand.Capture => await CaptureAsync(command, stdout, stderr, stdin, ct).ConfigureAwait(false),
                CliCommand.Verify => Verify(command, stdout, stderr),
                CliCommand.Report => Report(command, stdout, stderr),
                _ => ExitCodes.ArgError,
            };
        }
        catch (OperationCanceledException)
        {
            stderr.WriteLine("已中断（可重跑同一条命令）");
            return ExitCodes.Interrupted;
        }
        catch (RedfishException ex)
        {
            stderr.WriteLine($"连接失败：{ex.Message}");
            return ExitCodes.ArgError;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException or InvalidDataException)
        {
            stderr.WriteLine($"读写失败：{ex.Message}");
            return ExitCodes.ArgError;
        }
        catch (Exception ex)
        {
            // 白名单之外的意外：照样写 stderr 并退 1，但不打堆栈（口令/环境信息可能夹在堆栈里）
            stderr.WriteLine($"内部错误：{ex.GetType().Name}：{ex.Message}");
            return ExitCodes.ArgError;
        }
    }

    /// <summary>能力探测：报告总能产出，但连不上/品牌不认识意味着"这台机器做不了"，按连接错误退 1。</summary>
    private static async Task<int> ProbeAsync(
        ParsedCommand command,
        TextWriter stdout,
        TextWriter stderr,
        TextReader stdin,
        CancellationToken ct)
    {
        if (ReadPassword(command, stderr, stdin) is not { } password)
        {
            return ExitCodes.ArgError;
        }

        var report = await new CapabilityProbe()
            .RunAsync(command.Host, command.User, password, command.SkipTls, ct)
            .ConfigureAwait(false);

        stdout.WriteLine($"主机：{report.Host}");
        stdout.WriteLine($"品牌：{report.Brand}  机型：{OrDash(report.Model)}  SN：{OrDash(report.Serial)}");
        if (report.Resources is { } resources)
        {
            stdout.WriteLine(
                $"资源：System {resources.SystemPath} / Manager {resources.ManagerPath} / " +
                $"Storage {OrDash(resources.StoragePath)} / Bios {OrDash(resources.BiosPath)}");
        }

        stdout.WriteLine("能力：");
        foreach (var capability in report.Capabilities)
        {
            stdout.WriteLine($"  {capability.Name}：{CapabilityText(capability)}");
        }

        if (!report.Succeeded)
        {
            stderr.WriteLine($"探测失败：{FirstReason(report)}");
            return ExitCodes.ArgError;
        }

        return ExitCodes.Ok;
    }

    /// <summary>采集快照并入库；采到一半（unknowns 非空）退 4——不完整快照不能当干净基线用。</summary>
    private static async Task<int> CaptureAsync(
        ParsedCommand command,
        TextWriter stdout,
        TextWriter stderr,
        TextReader stdin,
        CancellationToken ct)
    {
        if (ReadPassword(command, stderr, stdin) is not { } password)
        {
            return ExitCodes.ArgError;
        }

        using var client = new RedfishClient(
            RedfishSession.BaseUri(command.Host), command.User, password, command.SkipTls, ReadTimeout, ReadRetries);

        // 与 probe 同一套入口：连通性 → 身份 → 品牌 → 定位，失败原因/退出码口径一致
        var opened = await RedfishSession
            .OpenAsync(client, BrandCatalog.LoadFrom(BrandCatalog.DefaultBrandsDirectory), ct)
            .ConfigureAwait(false);
        if (!opened.IsOk)
        {
            stderr.WriteLine($"连接/定位失败：{opened.Error}");
            return ExitCodes.ArgError;
        }

        var snapshot = await new SnapshotCollector()
            .CollectAsync(client, opened.Value.Resources, command.Stage, ct)
            .ConfigureAwait(false);

        var path = new SnapshotStore(command.StoreRoot).Save(snapshot);

        stdout.WriteLine($"快照已保存：{path}");
        stdout.WriteLine(
            $"机型：{OrDash(snapshot.Identity.Model)}  SN：{OrDash(snapshot.Identity.SerialNumber)}  " +
            $"阶段：{snapshot.Meta.Stage}  采集器版本：{snapshot.Meta.CollectorVersion}");
        stdout.WriteLine($"未采到的项：{snapshot.Meta.Unknowns.Count} 条");
        foreach (var unknown in snapshot.Meta.Unknowns)
        {
            stdout.WriteLine($"  - {unknown}");
        }

        if (snapshot.Meta.Unknowns.Count > 0)
        {
            stderr.WriteLine("采集完成但存在未采到的项：快照不完整，不能当作干净基线（退出码 4）");
            return ExitCodes.Unverified;
        }

        return ExitCodes.Ok;
    }

    /// <summary>校验：当前快照 vs 基线，退出码按四档结论映射；给了 <c>--out</c> 时同时落一份 Markdown。</summary>
    private static int Verify(ParsedCommand command, TextWriter stdout, TextWriter stderr)
    {
        if (Evaluate(command, stderr) is not { } verification)
        {
            return ExitCodes.ArgError;
        }

        WriteVerifySummary(stdout, verification);
        WriteNotices(stdout, verification);

        if (command.Out is { } reportPath)
        {
            WriteMarkdown(reportPath, verification, command.Mask, stdout);
        }

        return ExitCodes.From(verification.Report.Overall);
    }

    /// <summary>
    /// Markdown 报告：只写文件（或 stdout），不额外打摘要；退出码与校验同口径。
    /// 不带 <c>--out</c> 时 stdout 就是报告正文，因此诊断提示一律走 stderr，保证 stdout 是纯 Markdown。
    /// </summary>
    private static int Report(ParsedCommand command, TextWriter stdout, TextWriter stderr)
    {
        if (Evaluate(command, stderr) is not { } verification)
        {
            return ExitCodes.ArgError;
        }

        if (command.Out is { } reportPath)
        {
            WriteMarkdown(reportPath, verification, command.Mask, stdout);
        }
        else
        {
            stdout.Write(RenderMarkdown(verification, command.Mask));
        }

        WriteNotices(stderr, verification);
        return ExitCodes.From(verification.Report.Overall);
    }

    /// <summary>
    /// 两条最容易被误读的说明：
    /// 1. 库里有读不了（已跳过）的快照——少了一份可比对的快照不能被当成没发生；
    /// 2. 当前快照本身也是 P0——此时的比对只说明采集稳定性，不代表还原后状态。
    /// <para>
    /// 写哪一路由调用方决定：<c>verify</c> 的 stdout 是人读摘要，可以写 stdout；
    /// <c>report</c> 不带 <c>--out</c> 时 stdout 就是 Markdown 正文，只能写 stderr。
    /// </para>
    /// </summary>
    private static void WriteNotices(TextWriter writer, Verification verification)
    {
        if (verification.Skipped > 0)
        {
            writer.WriteLine($"另有 {verification.Skipped} 份快照读取失败（已跳过）");
        }

        if (string.Equals(verification.Actual.Meta.Stage, BaselineStage, StringComparison.OrdinalIgnoreCase))
        {
            writer.WriteLine("当前快照本身也是 P0：本次比对只说明采集稳定性，不代表还原后状态");
        }
    }

    /// <summary>一次校验的输入与结果：当前快照、基线（可能没有）、规则求值，以及读不了被跳过的快照份数。</summary>
    private sealed record Verification(Snapshot Actual, Snapshot? Baseline, VerifyReport Report, int Skipped);

    /// <summary>
    /// 载入快照并求值。当前快照取 <c>--actual</c> 或库里同 SN 最新一份；基线取 <c>--baseline</c>
    /// 或同 SN 最新 P0。找不到当前快照写 stderr 返回 null（退 1）；没有基线不是错误，退 4 由结论决定。
    /// 库里读不了（已跳过）的快照份数一并带出去，由调用方报给用户。
    /// </summary>
    private static Verification? Evaluate(ParsedCommand command, TextWriter stderr)
    {
        var store = new SnapshotStore(command.StoreRoot);

        Snapshot actual;
        var skipped = 0;
        if (command.Actual is { } actualPath)
        {
            actual = store.Load(actualPath);
        }
        else
        {
            var snapshots = store.ListBySerial(command.Serial, out skipped);
            if (snapshots.Count == 0)
            {
                stderr.WriteLine($"快照库里没有 SN {command.Serial} 的采集记录：{command.StoreRoot}");
                return null;
            }

            actual = snapshots[^1];
        }

        // 采集时身份没读到（SN 为空）就没有"同 SN"可查：按无基线处理（结论 Unverified），不抛参数异常
        var baselineSkipped = 0;
        var baseline = command.Baseline is { } baselinePath
            ? store.Load(baselinePath)
            : string.IsNullOrWhiteSpace(actual.Identity.SerialNumber)
                ? null
                : LatestP0(store.ListBySerial(actual.Identity.SerialNumber, out baselineSkipped), actual);

        // 两次列举查的是同一个 SN（同一批文件）：取较大值而不是相加，避免把同一份读不了的文件报两遍
        return new Verification(
            actual,
            baseline,
            RuleEvaluator.Evaluate(actual, baseline, RuleSet.LoadDefault()),
            Math.Max(skipped, baselineSkipped));
    }

    /// <summary>缺省基线：同 SN 最新一份 P0（按采集时间升序取最后一份），排除当前快照自身。</summary>
    private static Snapshot? LatestP0(IReadOnlyList<Snapshot> snapshots, Snapshot actual) =>
        snapshots.LastOrDefault(snapshot =>
            string.Equals(snapshot.Meta.Stage, BaselineStage, StringComparison.OrdinalIgnoreCase) &&
            !string.Equals(snapshot.Meta.SnapshotId, actual.Meta.SnapshotId, StringComparison.Ordinal));

    private static void WriteVerifySummary(TextWriter stdout, Verification verification)
    {
        var (actual, baseline, report, _) = verification;

        stdout.WriteLine(
            $"机型：{OrDash(actual.Identity.Model)}  SN：{OrDash(actual.Identity.SerialNumber)}  " +
            $"当前阶段：{actual.Meta.Stage}（{actual.Meta.SnapshotId}）");
        stdout.WriteLine(baseline is null
            ? "基线：无基线（未找到同 SN 的 P0 快照）——不能据此判定还原成功"
            : $"基线：{baseline.Meta.Stage} / {baseline.Meta.SnapshotId}" +
              $"（采集于 {baseline.Meta.CollectedAt:yyyy-MM-dd HH:mm:ss}）");
        stdout.WriteLine($"结论：{VerdictText(report.Overall)}");

        if (report.Results.Count == 0)
        {
            stdout.WriteLine("规则：没有可判定的规则");
        }
        else
        {
            var counts = report.Results
                .GroupBy(result => result.Status, StringComparer.Ordinal)
                .OrderBy(group => group.Key, StringComparer.Ordinal)
                .Select(group => $"{group.Key} {group.Count()}");
            stdout.WriteLine($"规则：{string.Join(" / ", counts)}");
        }

        stdout.WriteLine($"差异：{report.Diffs.Count} 项");

        var problems = report.Results
            .Where(result => result.Status is RuleStatus.Fail or RuleStatus.Unverified)
            .ToList();
        if (problems.Count > 0)
        {
            stdout.WriteLine("需要关注的规则：");
            foreach (var problem in problems)
            {
                stdout.WriteLine($"  {problem.RuleId}  {problem.Status}  {OrDash(problem.Message)}");
            }
        }

        if (actual.Meta.Unknowns.Count > 0)
        {
            stdout.WriteLine($"未采到的项：{actual.Meta.Unknowns.Count} 条（详见报告「未验证项」）");
        }
    }

    private static void WriteMarkdown(string path, Verification verification, bool mask, TextWriter stdout)
    {
        var full = Path.GetFullPath(path);
        var directory = Path.GetDirectoryName(full);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var markdown = RenderMarkdown(verification, mask);
        File.WriteAllText(full, markdown, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        stdout.WriteLine($"报告已写入：{full}");
    }

    /// <summary>
    /// 报告正文：<paramref name="mask"/> 为真时对 Markdown 做一层脱敏（<see cref="ReportMasker"/>），
    /// 默认（不给 <c>--mask</c>）与既有输出<b>逐字节一致</b>——脱敏只发生在报告正文，不改渲染逻辑。
    /// </summary>
    private static string RenderMarkdown(Verification verification, bool mask)
    {
        var markdown = MarkdownReportWriter.Write(
            verification.Report, verification.Actual, verification.Baseline);
        return mask ? ReportMasker.Mask(markdown) : markdown;
    }

    /// <summary>口令来源：<c>--password-file</c>（去掉行尾换行）或交互掩码输入；两者都失败返回 null（退 1）。</summary>
    private static string? ReadPassword(ParsedCommand command, TextWriter stderr, TextReader stdin)
    {
        string? password;
        if (command.PasswordFile is { } file)
        {
            if (!File.Exists(file))
            {
                stderr.WriteLine($"口令文件不存在：{file}");
                return null;
            }

            password = File.ReadAllText(file).TrimEnd('\r', '\n');
        }
        else
        {
            password = ReadInteractivePassword(stderr, stdin);
        }

        if (password is null)
        {
            return null;
        }

        if (password.Length == 0)
        {
            stderr.WriteLine("口令为空：请检查 --password-file 内容后重试");
            return null;
        }

        return password;
    }

    /// <summary>
    /// 交互输入：只有真接在控制台上才可用（输入重定向时提示改用文件，避免把管道内容当口令）。
    /// 逐字符读并掩码，口令不回显、也不进任何日志。
    /// </summary>
    private static string? ReadInteractivePassword(TextWriter stderr, TextReader stdin)
    {
        if (!ReferenceEquals(stdin, Console.In) || Console.IsInputRedirected)
        {
            stderr.WriteLine("当前输入不可交互：请用 --password-file <path> 指定口令文件");
            return null;
        }

        stderr.Write("BMC 口令（输入不回显）：");
        var builder = new StringBuilder();
        while (true)
        {
            var key = Console.ReadKey(intercept: true);
            if (key.Key == ConsoleKey.Enter)
            {
                break;
            }

            if (key.Key == ConsoleKey.Backspace)
            {
                if (builder.Length > 0)
                {
                    builder.Length--;
                }

                continue;
            }

            if (!char.IsControl(key.KeyChar))
            {
                builder.Append(key.KeyChar);
            }
        }

        stderr.WriteLine();
        return builder.ToString();
    }

    private static string CapabilityText(CapabilityResult capability) => capability.State switch
    {
        CapabilityState.Native => $"可用（{OrDash(capability.Via)}）",
        CapabilityState.Degraded => $"降级（{OrDash(capability.Reason)}）",
        _ => $"不可用：{OrDash(capability.Reason)}",
    };

    private static string FirstReason(ProbeReport report) =>
        report.Capabilities
            .Select(capability => capability.Reason)
            .FirstOrDefault(reason => !string.IsNullOrWhiteSpace(reason))
        ?? "未识别出品牌，且没有给出原因";

    private static string VerdictText(Verdict verdict) => verdict switch
    {
        Verdict.Pass => "Pass（通过）",
        Verdict.PassWithNotes => "PassWithNotes（通过但带备注）",
        Verdict.Fail => "Fail（未通过）",
        Verdict.Unverified => "Unverified（未验证）",
        _ => verdict.ToString(),
    };

    private static string OrDash(string? value) => string.IsNullOrWhiteSpace(value) ? "-" : value;
}
