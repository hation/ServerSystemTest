namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 常驻会话的构造参数与开关解析。所有默认值都取自 <see cref="SessionProtocol"/>，
/// 不在这里另抄一份数值——两侧（GUI/ps1）对齐只靠那张表。
/// </summary>
public sealed class SessionHostOptions
{
    /// <summary>宿主管脚本文件名（与其它 ps1 一样放在 exe 旁的 scripts 目录）。</summary>
    public const string DefaultHostScriptName = "Session-Host.ps1";

    /// <summary>冷启动时等待 worker 连入管道的默认上限：10s（够一次 powershell.exe 冷启动 + dot-source）。</summary>
    public const int DefaultStartTimeoutMs = 10_000;

    /// <summary>环境变量名：<c>off</c>/<c>0</c>/<c>false</c> 关闭常驻会话，其余或未设置即开启。</summary>
    public const string SessionSwitchVariable = "H3C_PS_SESSION";

    /// <summary>脚本目录；默认 <c>&lt;exe 目录&gt;\scripts</c>，与 <c>ProcessRunner</c> 的工作目录约定一致。</summary>
    public string ScriptDirectory { get; init; } = Path.Combine(AppContext.BaseDirectory, "scripts");

    /// <summary>宿主管脚本文件名。</summary>
    public string HostScriptName { get; init; } = DefaultHostScriptName;

    /// <summary>空闲多久主动关闭 worker（0 或负数表示不自动关闭）。</summary>
    public int IdleTimeoutMs { get; init; } = SessionProtocol.IdleTimeoutMs;

    /// <summary>等待 worker 连入管道的上限。</summary>
    public int StartTimeoutMs { get; init; } = DefaultStartTimeoutMs;

    /// <summary>调用方未显式给 <c>timeoutMs</c>（或给 0）时使用的动作超时。</summary>
    public int ActionTimeoutMs { get; init; } = SessionProtocol.DefaultTimeoutMs;

    /// <summary>powershell 可执行文件（测试可替换，生产恒为 <c>powershell.exe</c>）。</summary>
    public string PowerShellPath { get; init; } = "powershell.exe";

    /// <summary>管道名里的 GUI PID；默认当前进程。抽出来只为让测试不复用真实 PID。</summary>
    public int GuiProcessId { get; init; } = Environment.ProcessId;

    /// <summary>会话标识；默认每个 options 实例一个新 Guid（同一实例内保持不变）。</summary>
    public Guid SessionId { get; init; } = Guid.NewGuid();

    /// <summary>宿主管脚本绝对路径。</summary>
    public string HostScriptPath => Path.Combine(ScriptDirectory, HostScriptName);

    /// <summary>裸管道名（不含 <c>\\.\pipe\</c> 前缀），见 <see cref="SessionProtocol.BuildPipeName"/>。</summary>
    public string PipeName => SessionProtocol.BuildPipeName(GuiProcessId, SessionId);

    /// <summary>
    /// 组装 worker 启动参数（不含可执行文件名）：
    /// <c>-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File &lt;脚本&gt; -SessionPipe &lt;裸名&gt; [-IdleTimeoutMs N]</c>。
    /// 管道名按单引号包裹（<see cref="SessionProtocol.BuildPipeName"/> 的字符集本就安全，这里只是防御）。
    /// </summary>
    /// <param name="pipeName">裸管道名；<c>null</c> 时用 <see cref="PipeName"/>。</param>
    public string BuildArguments(string? pipeName = null)
    {
        var script = HostScriptPath.Replace("'", "''");
        var name = string.IsNullOrWhiteSpace(pipeName) ? PipeName : pipeName;
        var args =
            $"-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File '{script}' -SessionPipe '{name}'";
        if (IdleTimeoutMs > 0)
        {
            args += $" -IdleTimeoutMs {IdleTimeoutMs}";
        }

        return args;
    }

    /// <summary>
    /// 解析 <c>H3C_PS_SESSION</c> 取值：<c>off</c>/<c>0</c>/<c>false</c>（大小写不敏感、允许首尾空白）= 关闭；
    /// 未设置或其它任何值 = 开启（默认走会话路径）。
    /// </summary>
    public static bool IsSessionSwitchOff(string? raw)
    {
        if (raw is null)
        {
            return false;
        }

        var value = raw.Trim();
        return value.Equals("off", StringComparison.OrdinalIgnoreCase)
               || value.Equals("0", StringComparison.Ordinal)
               || value.Equals("false", StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>
    /// 当前进程是否启用常驻会话：读一次环境变量 <c>H3C_PS_SESSION</c> 并按 <see cref="IsSessionSwitchOff"/> 判定。
    /// 每次调用都重新读环境变量；「只读一次并缓存」由上层工厂（T4.3 Step 2b）负责。
    /// </summary>
    public static bool IsSessionEnabled()
        => !IsSessionSwitchOff(Environment.GetEnvironmentVariable(SessionSwitchVariable));

    /// <summary>把当前 options 换一个会话 id（测试与「重启后仍用同一管道名」的场景用）。</summary>
    public SessionHostOptions WithSessionId(Guid sessionId)
        => new()
        {
            ScriptDirectory = ScriptDirectory,
            HostScriptName = HostScriptName,
            IdleTimeoutMs = IdleTimeoutMs,
            StartTimeoutMs = StartTimeoutMs,
            ActionTimeoutMs = ActionTimeoutMs,
            PowerShellPath = PowerShellPath,
            GuiProcessId = GuiProcessId,
            SessionId = sessionId,
        };
}
