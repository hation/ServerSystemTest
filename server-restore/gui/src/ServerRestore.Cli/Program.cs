using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using ServerRestore.Core;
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
    private const string UnknownBrand = "UNKNOWN";
    private const string BaselineStage = "P0";

    // 与能力探测同一口径（设计文档 10.4）：Redfish 读 30s / 重试 2
    private static readonly TimeSpan ReadTimeout = TimeSpan.FromSeconds(30);
    private const int ReadRetries = 2;

    public static Task<int> Main(string[] args) =>
        RunAsync(args, Console.Out, Console.Error, Console.In, CancellationToken.None);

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

        if (string.Equals(report.Brand, UnknownBrand, StringComparison.Ordinal))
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
            BaseUri(command.Host), command.User, password, command.SkipTls, ReadTimeout, ReadRetries);

        var located = await LocateAsync(client, ct).ConfigureAwait(false);
        if (!located.IsOk)
        {
            stderr.WriteLine($"连接/定位失败：{located.Error}");
            return ExitCodes.ArgError;
        }

        var snapshot = await new SnapshotCollector()
            .CollectAsync(client, located.Value, command.Stage, ct)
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

        if (command.Out is { } reportPath)
        {
            WriteMarkdown(reportPath, verification, stdout);
        }

        return ExitCodes.From(verification.Report.Overall);
    }

    /// <summary>Markdown 报告：只写文件（或 stdout），不额外打摘要；退出码与校验同口径。</summary>
    private static int Report(ParsedCommand command, TextWriter stdout, TextWriter stderr)
    {
        if (Evaluate(command, stderr) is not { } verification)
        {
            return ExitCodes.ArgError;
        }

        if (command.Out is { } reportPath)
        {
            WriteMarkdown(reportPath, verification, stdout);
        }
        else
        {
            stdout.Write(MarkdownReportWriter.Write(
                verification.Report, verification.Actual, verification.Baseline));
        }

        return ExitCodes.From(verification.Report.Overall);
    }

    /// <summary>一次校验的输入与结果：当前快照、基线（可能没有）与规则求值。</summary>
    private sealed record Verification(Snapshot Actual, Snapshot? Baseline, VerifyReport Report);

    /// <summary>
    /// 载入快照并求值。当前快照取 <c>--actual</c> 或库里同 SN 最新一份；基线取 <c>--baseline</c>
    /// 或同 SN 最新 P0。找不到当前快照写 stderr 返回 null（退 1）；没有基线不是错误，退 4 由结论决定。
    /// </summary>
    private static Verification? Evaluate(ParsedCommand command, TextWriter stderr)
    {
        var store = new SnapshotStore(command.StoreRoot);

        Snapshot actual;
        if (command.Actual is { } actualPath)
        {
            actual = store.Load(actualPath);
        }
        else
        {
            var snapshots = store.ListBySerial(command.Serial);
            if (snapshots.Count == 0)
            {
                stderr.WriteLine($"快照库里没有 SN {command.Serial} 的采集记录：{command.StoreRoot}");
                return null;
            }

            actual = snapshots[^1];
        }

        // 采集时身份没读到（SN 为空）就没有"同 SN"可查：按无基线处理（结论 Unverified），不抛参数异常
        var baseline = command.Baseline is { } baselinePath
            ? store.Load(baselinePath)
            : string.IsNullOrWhiteSpace(actual.Identity.SerialNumber)
                ? null
                : LatestP0(store.ListBySerial(actual.Identity.SerialNumber), actual);

        return new Verification(actual, baseline, RuleEvaluator.Evaluate(actual, baseline, RuleSet.LoadDefault()));
    }

    /// <summary>缺省基线：同 SN 最新一份 P0（按采集时间升序取最后一份），排除当前快照自身。</summary>
    private static Snapshot? LatestP0(IReadOnlyList<Snapshot> snapshots, Snapshot actual) =>
        snapshots.LastOrDefault(snapshot =>
            string.Equals(snapshot.Meta.Stage, BaselineStage, StringComparison.OrdinalIgnoreCase) &&
            !string.Equals(snapshot.Meta.SnapshotId, actual.Meta.SnapshotId, StringComparison.Ordinal));

    private static void WriteVerifySummary(TextWriter stdout, Verification verification)
    {
        var (actual, baseline, report) = verification;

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

    private static void WriteMarkdown(string path, Verification verification, TextWriter stdout)
    {
        var full = Path.GetFullPath(path);
        var directory = Path.GetDirectoryName(full);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var markdown = MarkdownReportWriter.Write(verification.Report, verification.Actual, verification.Baseline);
        File.WriteAllText(full, markdown, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        stdout.WriteLine($"报告已写入：{full}");
    }

    /// <summary>
    /// 建连后定位资源：品牌识别要先读 System 资源（Manufacturer/Model），Core 把这段放在能力探测内部，
    /// CLI 按同一顺序重放；连不上/品牌不认识/定位失败都折成失败原因，只有取消才抛。
    /// </summary>
    private static async Task<Result<RedfishResources>> LocateAsync(IRedfishClient client, CancellationToken ct)
    {
        try
        {
            var systems = await client.GetAsync("/redfish/v1/Systems", ct).ConfigureAwait(false);
            if (FirstMemberPath(systems) is not { } systemPath)
            {
                return Result<RedfishResources>.Missing("GET /redfish/v1/Systems 未返回任何成员");
            }

            if (await client.GetAsync(systemPath, ct).ConfigureAwait(false) is not JsonObject system)
            {
                return Result<RedfishResources>.Missing($"GET {systemPath} 不可读");
            }

            var manufacturer = Text(system, "Manufacturer");
            var model = Text(system, "Model");
            if (manufacturer is null || model is null)
            {
                return Result<RedfishResources>.Missing("System 资源缺少 Manufacturer/Model，无法识别品牌");
            }

            var brand = BrandCatalog.Match(
                manufacturer, model, BrandCatalog.LoadFrom(BrandCatalog.DefaultBrandsDirectory));
            if (brand is null)
            {
                return Result<RedfishResources>.Missing($"未知品牌：{manufacturer}/{model}，M1 未适配");
            }

            return await ResourceLocator.LocateAsync(client, brand, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Result<RedfishResources>.Missing($"身份读取失败：{ex.Message}");
        }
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

    /// <summary>与能力探测同口径：集合取首个成员的 <c>@odata.id</c>；字符串字段空/空白视为没采到。</summary>
    private static string? FirstMemberPath(JsonNode? collection) =>
        collection is JsonObject obj && obj["Members"] is JsonArray members
            ? members.OfType<JsonObject>()
                .Select(entry => Text(entry, "@odata.id"))
                .FirstOrDefault(path => path is not null)
            : null;

    private static string? Text(JsonObject obj, string name) =>
        obj[name] is JsonValue value &&
        value.TryGetValue<string>(out var text) &&
        !string.IsNullOrWhiteSpace(text)
            ? text.Trim()
            : null;

    /// <summary>已带 scheme 的地址原样用；只给主机名/端口时按 https 处理（BMC 普遍是 https）。</summary>
    private static Uri BaseUri(string host)
    {
        var text = host.Trim();
        return Uri.TryCreate(text, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https"
            ? uri
            : new Uri("https://" + text);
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
