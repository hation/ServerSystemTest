namespace ServerTools.Gui.Core.Ps;

/// <summary>
/// 一次 ps1 动作的公共描述：进程模式用 <see cref="ScriptPath"/> + <see cref="CommandLine"/>，
/// 会话模式用 <see cref="ArgsJson"/>。同一个动作的两种「目标」放在同一个对象里，是因为
/// <see cref="SessionPsExecutor"/> 在冷启动失败时需要把<b>这一次</b>请求原样交给
/// <see cref="ProcessPsExecutor"/> 降级——降级要靠的正是进程模式那两个字段。
/// <para>字段取值约定：<see cref="ArgsJson"/> 只填会话侧参数，<see cref="CommandLine"/> 只填进程侧参数，
/// 两者都<b>不能</b>从对方推导（会话侧是 JSON 对象，进程侧是已转义的命令行片段）。</para>
/// </summary>
public sealed class PsActionRequest
{
    /// <summary>动作名，取 <see cref="Session.PsVerbs"/> 中的常量（如 <c>fru.Show</c>/<c>bios.Apply</c>）。</summary>
    public required string Action { get; init; }

    /// <summary>ps1 脚本绝对路径（进程模式用）；纯会话请求留空串。</summary>
    public required string ScriptPath { get; init; }

    /// <summary>已转义的 ps1 参数命令行片段（进程模式用，来自 <see cref="PsArgs.ToCommandLine"/>）；纯会话请求留空串。</summary>
    public string CommandLine { get; init; } = string.Empty;

    /// <summary>动作参数对象（会话模式用，由 <c>PowerShellSession.ExecuteAsync</c> 负责序列化）；
    /// <c>null</c> 表示该动作无参数。</summary>
    public object? ArgsJson { get; init; }

    /// <summary>本次动作超时（毫秒）；<c>&lt;=0</c> 表示交给执行器/会话的默认值。</summary>
    public int TimeoutMs { get; init; }

    /// <summary>工作目录（进程模式用）；<c>null</c> 时用 <see cref="AppContext.BaseDirectory"/>。</summary>
    public string? WorkingDirectory { get; init; }

    /// <summary>是否已给出进程模式所需的 ps1 路径。会话请求只有满足它才能在冷启动失败时降级为一次性进程。</summary>
    public bool HasProcessTarget => !string.IsNullOrWhiteSpace(ScriptPath);

    /// <summary>
    /// 构造进程模式请求（一次性 <c>powershell.exe</c>）：<paramref name="args"/> 由 <see cref="PsArgs.ToCommandLine"/>
    /// 展开成命令行片段，调用方不必自己拼参数。
    /// </summary>
    /// <param name="action">动作名（见 <see cref="Session.PsVerbs"/>）。</param>
    /// <param name="scriptPath">ps1 脚本绝对路径。</param>
    /// <param name="args">参数集合（可为空集合，不可为 <c>null</c>）。</param>
    /// <param name="timeoutMs">超时（毫秒）；<c>&lt;=0</c> 表示不限时。</param>
    public static PsActionRequest ForProcess(string action, string scriptPath, PsArgs args, int timeoutMs)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(action);
        ArgumentException.ThrowIfNullOrWhiteSpace(scriptPath);
        ArgumentNullException.ThrowIfNull(args);

        return new PsActionRequest
        {
            Action = action,
            ScriptPath = scriptPath,
            CommandLine = args.ToCommandLine(),
            TimeoutMs = timeoutMs,
        };
    }

    /// <summary>
    /// 构造会话模式请求（常驻 worker）：参数以对象形式交给会话层序列化。
    /// 这样构造出的请求<b>不带</b>进程模式字段（<see cref="ScriptPath"/> 为空串），
    /// 因此不会发生降级；需要降级能力时用 <see cref="WithProcessTarget"/> 补齐。
    /// </summary>
    /// <param name="action">动作名（见 <see cref="Session.PsVerbs"/>）。</param>
    /// <param name="argsJson">动作参数对象；<c>null</c> 表示无参数。</param>
    /// <param name="timeoutMs">超时（毫秒）；<c>&lt;=0</c> 用会话默认超时。</param>
    public static PsActionRequest ForSession(string action, object? argsJson, int timeoutMs)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(action);

        return new PsActionRequest
        {
            Action = action,
            ScriptPath = string.Empty,
            ArgsJson = argsJson,
            TimeoutMs = timeoutMs,
        };
    }

    /// <summary>
    /// 补上进程模式目标（ps1 路径 + 命令行片段），返回新请求：同一份请求既能走会话、也能在冷启动失败时降级。
    /// 只复制不修改，方便调用方在「会话参数」与「进程目标」分别来自不同工具时组合。
    /// </summary>
    /// <param name="scriptPath">ps1 脚本绝对路径。</param>
    /// <param name="args">参数集合（不可为 <c>null</c>）。</param>
    public PsActionRequest WithProcessTarget(string scriptPath, PsArgs args)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(scriptPath);
        ArgumentNullException.ThrowIfNull(args);

        return new PsActionRequest
        {
            Action = Action,
            ScriptPath = scriptPath,
            CommandLine = args.ToCommandLine(),
            ArgsJson = ArgsJson,
            TimeoutMs = TimeoutMs,
            WorkingDirectory = WorkingDirectory,
        };
    }
}
