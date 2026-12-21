namespace ServerRestore.Cli;

/// <summary>子命令。<see cref="None"/> 表示没给或不认识（配合 <see cref="ParsedCommand.Error"/> 走参数错误）。</summary>
public enum CliCommand
{
    None,
    Probe,
    Capture,
    Verify,
    Report,
}

/// <summary>
/// 解析后的命令行。<see cref="Error"/> 非空即参数错误（退出码 1）；<see cref="IsHelp"/> 只请求用法。
/// <para>
/// 口令只有两条入口：<see cref="PasswordFile"/> 或交互输入。明文 <c>--password</c> 在解析阶段就被拒绝，
/// 口令不会进入参数表，也就不会进日志/命令历史/异常消息。
/// </para>
/// </summary>
public sealed record ParsedCommand
{
    public CliCommand Command { get; init; }

    public string? Error { get; init; }

    public bool IsHelp { get; init; }

    public string Host { get; init; } = string.Empty;

    public string User { get; init; } = CommandLine.DefaultUser;

    public string? PasswordFile { get; init; }

    public bool SkipTls { get; init; }

    /// <summary>报告脱敏：Markdown 报告里掩掉 SN / IP / 主机名 / BMC 用户名（report，及 verify 的 <c>--out</c>）。</summary>
    public bool Mask { get; init; }

    public string Stage { get; init; } = CommandLine.DefaultStage;

    public string Serial { get; init; } = string.Empty;

    /// <summary>capture：快照库根目录（与 <see cref="Store"/> 同义）；verify/report：报告文件路径。</summary>
    public string? Out { get; init; }

    public string? Store { get; init; }

    public string? Baseline { get; init; }

    public string? Actual { get; init; }

    public string Format { get; init; } = CommandLine.DefaultFormat;

    public bool IsValid => !IsHelp && Command != CliCommand.None && Error is null;

    /// <summary>
    /// 快照库根目录：<c>--store</c> 优先；capture 的 <c>--out</c> 按契约也当根目录；都没有用默认目录。
    /// verify/report 的 <c>--out</c> 是报告文件，不能当根目录用。
    /// </summary>
    public string StoreRoot =>
        Store ?? (Command == CliCommand.Capture ? Out : null) ?? CommandLine.DefaultStoreRoot;
}

/// <summary>
/// 命令行解析：只做"字符串 → <see cref="ParsedCommand"/>"，不读文件、不建连接、不写输出，
/// 因此全部用例都能离线跑。取值缺失、未知参数、未知子命令、明文口令都折成 <see cref="ParsedCommand.Error"/>。
/// </summary>
public static class CommandLine
{
    public const string DefaultUser = "admin";
    public const string DefaultStage = "P0";
    public const string DefaultFormat = "md";

    /// <summary>缺省快照库根目录（与 GUI 共用同一份约定）。</summary>
    public static string DefaultStoreRoot => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
        "ServerRestore",
        "machines");

    public const string Usage = """
        ServerRestore CLI（M1 只读：只发 GET，不写设备）

        用法：
          probe   --host <ip> [--user <name>] [--password-file <path>] [--skip-tls]
          capture --host <ip> [--stage P0] [--store <dir>] [--out <dir>]
                  [--user <name>] [--password-file <path>] [--skip-tls]
          verify  (--sn <SN> | --actual <file>) [--baseline <file>] [--store <dir>] [--out <report.md>] [--mask]
          report  (--sn <SN> | --actual <file>) [--baseline <file>] [--store <dir>]
                  [--format md] [--out <report.md>] [--mask]

        参数：
          --host          BMC 地址，如 192.168.1.2 或 https://192.168.1.2（缺省按 https）
          --user          BMC 用户名，缺省 admin
          --password-file 口令文件；不给则交互输入（不回显）。不接受明文 --password 参数
          --skip-tls      接受 BMC 自签证书
          --stage         采集阶段标签，缺省 P0
          --store         快照库根目录，缺省 %ProgramData%\ServerRestore\machines
          --out           capture：快照库根目录（同 --store）；verify/report：报告文件路径
          --sn            序列号：当前快照取库里最新一份，基线取同 SN 最新 P0
          --actual        当前快照文件（优先于 --sn）
          --baseline      基线快照文件（缺省为同 SN 最新 P0；找不到就是"未验证"）
          --format        仅 report 使用，只接受 md
          --mask          报告脱敏：Markdown 报告里掩掉 SN / IP / MAC / 主机名 / BMC 用户名
                          （report，以及 verify 的 --out；默认关闭，不改动既有报告内容）

        退出码：
          0 成功 / 校验一致        1 参数或连接错误      2 校验 FAIL
          3 被安全护栏拦截          4 完成但存在 UNVERIFIED / 采集缺项
          5 中断（可重跑）
        """;

    /// <summary>支持的取值型参数。单条校验只查这张表，未知参数一律判参数错误而不是静默忽略。</summary>
    private static readonly HashSet<string> KnownOptions = new(StringComparer.OrdinalIgnoreCase)
    {
        "--host",
        "--user",
        "-u",
        "--password-file",
        "--stage",
        "--out",
        "--store",
        "--sn",
        "--baseline",
        "--actual",
        "--format",
    };

    /// <summary>解析命令行。永不抛异常：所有问题都折成 <see cref="ParsedCommand.Error"/>。</summary>
    public static ParsedCommand Parse(string[] args)
    {
        ArgumentNullException.ThrowIfNull(args);

        if (args.Length == 0)
        {
            return new ParsedCommand { Error = $"缺少子命令（可用：{Commands}）" };
        }

        if (IsHelp(args[0]))
        {
            return new ParsedCommand { IsHelp = true };
        }

        if (Command(args[0]) is not { } command)
        {
            return new ParsedCommand { Error = $"未知命令：{args[0]}（可用：{Commands}）" };
        }

        var options = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var skipTls = false;
        var mask = false;
        for (var index = 1; index < args.Length; index++)
        {
            var arg = args[index];
            if (IsHelp(arg))
            {
                return new ParsedCommand { Command = command, IsHelp = true };
            }

            if (IsPlaintextPassword(arg))
            {
                return new ParsedCommand
                {
                    Command = command,
                    Error = "拒绝明文口令参数：请改用 --password-file <path>，或省略该参数后交互输入" +
                            "（明文口令会留在命令历史与日志里）",
                };
            }

            if (string.Equals(arg, "--skip-tls", StringComparison.OrdinalIgnoreCase))
            {
                skipTls = true;
                continue;
            }

            if (string.Equals(arg, "--mask", StringComparison.OrdinalIgnoreCase))
            {
                mask = true;
                continue;
            }

            var (name, inline) = SplitOption(arg);
            if (!KnownOptions.Contains(name))
            {
                return new ParsedCommand { Command = command, Error = $"未知参数：{name}" };
            }

            string value;
            if (inline is not null)
            {
                value = inline;
            }
            else if (index + 1 < args.Length)
            {
                value = args[++index];
            }
            else
            {
                return new ParsedCommand { Command = command, Error = $"{name} 缺少取值" };
            }

            if (string.IsNullOrWhiteSpace(value))
            {
                return new ParsedCommand { Command = command, Error = $"{name} 的取值不能为空" };
            }

            options[name] = value.Trim();
        }

        var parsed = new ParsedCommand
        {
            Command = command,
            Host = Value(options, "--host") ?? string.Empty,
            User = Value(options, "--user") ?? Value(options, "-u") ?? DefaultUser,
            PasswordFile = Value(options, "--password-file"),
            SkipTls = skipTls,
            Mask = mask,
            Stage = (Value(options, "--stage") ?? DefaultStage).ToUpperInvariant(),
            Serial = Value(options, "--sn") ?? string.Empty,
            Out = Value(options, "--out"),
            Store = Value(options, "--store"),
            Baseline = Value(options, "--baseline"),
            Actual = Value(options, "--actual"),
            Format = (Value(options, "--format") ?? DefaultFormat).ToLowerInvariant(),
        };

        return Validate(parsed);
    }

    /// <summary>按子命令校验必需参数：缺 host / 缺 --sn 与 --actual / report 的非 md 格式都在这里挡掉。</summary>
    private static ParsedCommand Validate(ParsedCommand command) => command.Command switch
    {
        CliCommand.Probe when command.Host.Length == 0 =>
            command with { Error = "probe 需要 --host <ip>" },
        CliCommand.Capture when command.Host.Length == 0 =>
            command with { Error = "capture 需要 --host <ip>" },
        CliCommand.Verify or CliCommand.Report when command.Serial.Length == 0 && command.Actual is null =>
            command with { Error = $"{Name(command.Command)} 需要 --sn <SN> 或 --actual <快照文件>" },
        CliCommand.Report when !string.Equals(command.Format, DefaultFormat, StringComparison.Ordinal) =>
            command with { Error = $"report 只支持 --format md（当前：{command.Format}）" },
        _ => command,
    };

    private const string Commands = "probe/capture/verify/report";

    private static bool IsHelp(string arg) =>
        arg is "-h" or "--help" or "/?" or "-?";

    /// <summary>
    /// 明文口令参数：<c>--password x</c>、<c>--password=x</c>、<c>-p</c> 形态一律拒绝。
    /// 先拒绝再解析取值，口令不会进 <see cref="ParsedCommand"/>，也就不会出现在错误文本里。
    /// </summary>
    private static bool IsPlaintextPassword(string arg) =>
        arg.StartsWith("--password=", StringComparison.OrdinalIgnoreCase) ||
        arg.StartsWith("-p=", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(arg, "--password", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(arg, "-p", StringComparison.OrdinalIgnoreCase);

    private static (string Name, string? Inline) SplitOption(string arg)
    {
        var equals = arg.IndexOf('=');
        return equals < 0 ? (arg, null) : (arg[..equals], arg[(equals + 1)..]);
    }

    private static string? Value(IReadOnlyDictionary<string, string> options, string name) =>
        options.TryGetValue(name, out var value) ? value : null;

    private static CliCommand? Command(string arg) => arg.ToLowerInvariant() switch
    {
        "probe" => CliCommand.Probe,
        "capture" => CliCommand.Capture,
        "verify" => CliCommand.Verify,
        "report" => CliCommand.Report,
        _ => null,
    };

    private static string Name(CliCommand command) => command switch
    {
        CliCommand.Probe => "probe",
        CliCommand.Capture => "capture",
        CliCommand.Verify => "verify",
        CliCommand.Report => "report",
        _ => "命令",
    };
}
