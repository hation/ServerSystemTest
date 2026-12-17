using System.Text.Json;
using System.Text.Json.Serialization;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 常驻 PowerShell 会话协议（T4.1）的线格式常量：管道名前缀、超时上限、单行长度上限与保留动作名。
/// 集中在一处，是因为 T4.3（GUI 侧命名管道）直接用这里的常量；T4.2（ps1 侧 <c>Session-Host.ps1</c>）调不到 C#，
/// 只能靠「同一张表 + 回放测试」对齐数值。两侧各自硬编码会出现「都能编译、但握手谈不到一起」的漂移
/// （计划 §5 风险 4 的同源问题）。
/// </summary>
public static class SessionProtocol
{
    /// <summary>管道名前缀；完整名为 <c>server-tools-ps-&lt;pid&gt;-&lt;guid&gt;</c>（Windows 侧再加 <c>\\.\pipe\</c>）。</summary>
    public const string PipeNamePrefix = "server-tools-ps-";

    /// <summary>请求未显式给出 <c>timeoutMs</c>（或给 0）时使用的默认动作超时：2 分钟。</summary>
    public const int DefaultTimeoutMs = 120_000;

    /// <summary>动作超时上限：30 分钟。必须大于重启轮询上限 900s，否则「一键设置（重启）」必被误杀。</summary>
    public const int MaxTimeoutMs = 1_800_000;

    /// <summary>发出 <c>cancel</c> 后等待应答的宽限期：5s。逾期即 <c>Kill</c> 整进程树并标记会话失效。</summary>
    public const int CancelGraceMs = 5_000;

    /// <summary>发出 <c>close</c> 后等待 worker 自行退出的时间：3s。逾期即 <c>Kill(entireProcessTree: true)</c>。
    /// 与 <see cref="CancelGraceMs"/> 分开，是因为关会话不需要等动作收尾，只等进程退出。</summary>
    public const int CloseWaitMs = 3_000;

    /// <summary>
    /// 单行上限：<b>65536 个 UTF-16 字符</b>（<see cref="string.Length"/> 的单位，不是字节）。
    /// 纯 ASCII 时约 64 KiB；全中文时最多约 192 KB 字节。T4.2 的 ps1 侧也必须按<b>字符数</b>判，
    /// 按字节判会让同一条消息在两侧得到不同结论。
    /// 超限行不解码、直接判失败，避免异常大行拖死读循环。
    /// </summary>
    public const int MaxLineChars = 65_536;

    /// <summary>会话空闲超时：10 分钟。超时即按 <c>close</c> 主动关闭，避免长期占着登录态与凭据。
    /// 阈值取 10 分钟是因为一次动作 + 人工思考的间隔通常不到这个量级，而冷启动成本已被摊薄。</summary>
    public const int IdleTimeoutMs = 600_000;

    /// <summary>保留动作名：取消正在执行的动作。<c>id</c> 必须与被取消动作的 <c>id</c> 相同。</summary>
    public const string ActionCancel = "cancel";

    /// <summary>保留动作名：关闭会话。应答后 worker 以退出码 0 结束，管道读到 EOF。</summary>
    public const string ActionClose = "close";

    /// <summary>
    /// 生成管道名。注意 <paramref name="guiProcessId"/> 取的是 <b>GUI 进程</b>的 PID，不是 worker 的：
    /// 管道名必须在启动 worker 之前就确定（GUI 是服务端、worker 是客户端），
    /// 且用 GUI PID 才能让「本进程上次崩溃遗留的 worker」在启动扫描时被准确识别（见设计稿 §1.4 残留清理）。
    /// <para>返回值是<b>不含 <c>\\.\pipe\</c> 前缀的裸名</b>（<c>server-tools-ps-&lt;pid&gt;-&lt;guid&gt;</c>）：
    /// GUI 侧交给 <c>NamedPipeServerStream</c> 时由构造函数补前缀；worker 侧把 <c>-SessionPipe</c> 收到的裸名
    /// 原样交给 <c>NamedPipeClientStream</c>。两侧都不得自行拼接前缀。</para>
    /// </summary>
    public static string BuildPipeName(int guiProcessId, Guid sessionId)
        => $"{PipeNamePrefix}{guiProcessId}-{sessionId:N}";
}

/// <summary>
/// 协议层错误码。分两组用途：
/// ① <b>响应码</b>（<see cref="SessionResponse.Code"/>）：表达「这条动作怎么了」，会真正出现在管道上；
/// ② <b>解码失败码</b>（<see cref="EmptyLine"/> 起始的一组）：只由 <see cref="SessionJsonLines.TryDecode"/> 返回给本地调用方，
///    不上线——因为非法行本身无法可靠回给对方（<c>id</c> 可能都读不出来）。
/// </summary>
public static class SessionErrorCodes
{
    /// <summary>动作成功完成。注意：只代表协议层成功，业务结论仍以 <c>result.json</c> 为准。</summary>
    public const string Ok = "OK";

    /// <summary>
    /// 会话已失效：ps1 侧检测到 401/登录页后内部重登一次仍失败，或凭据已被主机拒绝。
    /// 触发 GUI 冷启动（丢弃会话、重建进程）；<b>不得</b>原地重试同一会话。
    /// </summary>
    public const string BadSession = "EBADSESSION";

    /// <summary>
    /// 动作超时。两种来源：①GUI 侧 <c>timeoutMs</c> 到期未收到响应，由客户端合成该码；
    /// ②ps1 侧收到 <c>cancel</c> 后收尾，回该码告知「确实没跑完」。两种都要求丢弃当前结果。
    /// </summary>
    public const string Timeout = "ETIMEOUT";

    /// <summary>动作被 <c>cancel</c> 显式取消并已干净收尾（worker 仍健康，可直接复用）。</summary>
    public const string Canceled = "ECANCELED";

    /// <summary>
    /// 请求非法：未知 <c>action</c>、缺必需参数、<c>args</c> 类型不符、
    /// 或在同一 <c>id</c> 的动作仍在执行时重复投递。<b>不</b>影响会话健康度。
    /// </summary>
    public const string BadRequest = "EBADREQ";

    /// <summary>
    /// 主机不可达：TCP 连接被拒/超时、DNS 失败、网段不通。与 <see cref="BadSession"/> 的区别是
    /// 「根本不是凭据/会话问题」，GUI 不应因此重建会话（重建也连不上）。
    /// </summary>
    public const string HostDown = "EHOSTDOWN";

    /// <summary>worker 内部未捕获异常兜底：必须回该码后继续服务，绝不允许 host 进程退出。</summary>
    public const string Internal = "EINTERNAL";

    /// <summary>解码失败：空白行（含仅 BOM）。</summary>
    public const string EmptyLine = "EEMPTY";

    /// <summary>解码失败：行内出现物理换行（JSON Lines 要求一条消息恰好一行）。</summary>
    public const string MultiLine = "EMULTILINE";

    /// <summary>解码失败：行长度超过 <see cref="SessionProtocol.MaxLineChars"/>。</summary>
    public const string LineTooLong = "ELINETOOLONG";

    /// <summary>解码失败：不是合法 JSON，或根节点不是对象，或字段类型与协议不符
    /// （如 <c>"action":123</c>、<c>"ok":"true"</c>——模型里是 <c>required string</c>/<c>required bool</c>，
    /// 反序列化阶段就抛，还没走到「按 kind 校验取值」那一步，所以归到这里而不是 <see cref="BadRequest"/>）。</summary>
    public const string BadJson = "EBADJSON";

    /// <summary>解码失败：缺 <c>id</c>、<c>id</c> 非字符串，或 <c>id</c> 不满足 1..64 个 <c>[A-Za-z0-9_-]</c>。</summary>
    public const string MissingId = "EMISSINGID";

    /// <summary>解码失败：无法判别消息类型（既无 <c>action</c>，也无 <c>ok</c> 或 <c>type</c>）。</summary>
    public const string BadKind = "EBADKIND";
}

/// <summary>
/// 请求消息：GUI → worker。字段顺序即序列化顺序（record 位置参数顺序），便于断言线格式时逐字比较。
/// </summary>
public sealed record SessionRequest
{
    /// <summary>请求标识，1..64 个 <c>[A-Za-z0-9_-]</c>（GUI 侧用 <c>Guid.NewGuid().ToString("N")</c>）。
    /// 进度事件与响应都靠它关联；<c>cancel</c> 复用它来指向被取消的动作。</summary>
    [JsonPropertyName("id")]
    public required string Id { get; init; }

    /// <summary>动作名，形如 <c>&lt;工具&gt;.&lt;动词&gt;</c>（如 <c>fru.Show</c>/<c>fru.Set</c>/<c>bios.Preview</c>/<c>bios.Apply</c>），
    /// 动词与既有 ps1 的 <c>-Action</c> 取值逐字一致（映射见设计稿 §2.1）；
    /// 另有两个保留值 <see cref="SessionProtocol.ActionCancel"/> 与 <see cref="SessionProtocol.ActionClose"/>。</summary>
    [JsonPropertyName("action")]
    public required string Action { get; init; }

    /// <summary>动作参数（任意 JSON 对象）；缺省表示「无参数」。用 <see cref="JsonElement"/> 保持形状不丢字段，
    /// 避免协议层成为各工具 args 的第二个定义处（参数契约仍由 ps1 侧拥有）。</summary>
    [JsonPropertyName("args")]
    public JsonElement? Args { get; init; }

    /// <summary>本次动作超时（毫秒）。0 或缺省 = 用 <see cref="SessionProtocol.DefaultTimeoutMs"/>；
    /// 超过 <see cref="SessionProtocol.MaxTimeoutMs"/> 视为非法请求。</summary>
    [JsonPropertyName("timeoutMs")]
    public int TimeoutMs { get; init; }
}

/// <summary>
/// 响应消息：worker → GUI，一条请求恰好一条响应（不允许多条，也不允许先响应后进度）。
/// </summary>
public sealed record SessionResponse
{
    /// <summary>对应请求的 <c>id</c>。</summary>
    [JsonPropertyName("id")]
    public required string Id { get; init; }

    /// <summary>协议层是否成功。<c>true</c> 时业务结论仍要读 <see cref="ResultPath"/> 指向的 <c>result.json</c>。</summary>
    [JsonPropertyName("ok")]
    public required bool Ok { get; init; }

    /// <summary>结果码；成功为 <see cref="SessionErrorCodes.Ok"/>。失败时必为 <see cref="SessionErrorCodes"/> 中的响应码。</summary>
    [JsonPropertyName("code")]
    public string Code { get; init; } = SessionErrorCodes.Ok;

    /// <summary>本次动作的 <c>result.json</c> 绝对路径；无文件产物（如 <c>cancel</c>/<c>close</c>）时为 <c>null</c>。
    /// 只是「指向」，不是结论：解析失败按既有「结果缺失」路径处理，不在协议层重试。</summary>
    [JsonPropertyName("resultPath")]
    public string? ResultPath { get; init; }

    /// <summary>人类可读的中文错误说明（直接进日志面板）；成功时为 <c>null</c>。</summary>
    [JsonPropertyName("error")]
    public string? Error { get; init; }
}

/// <summary>
/// 进度事件：worker → GUI，一条响应之前可有任意多条，按产生顺序发送，不保证与 <c>progress.jsonl</c> 逐行等量
/// （文件仍是权威记录，事件只是让 UI 不必轮询文件）。
/// </summary>
public sealed record SessionProgressEvent
{
    /// <summary>所属请求的 <c>id</c>。</summary>
    [JsonPropertyName("id")]
    public required string Id { get; init; }

    /// <summary>事件类型：<c>stage</c>（阶段推进）或 <c>timer</c>（分步耗时）。</summary>
    [JsonPropertyName("type")]
    public required string Type { get; init; }

    /// <summary><c>stage</c> 时为阶段名（与 <c>progress.jsonl</c> 的 stage 同名同序）；<c>timer</c> 时为 step 名。</summary>
    [JsonPropertyName("stage")]
    public required string Stage { get; init; }

    /// <summary>附加数据（<c>timer</c> 的 <c>ms</c>/<c>status</c>/<c>exit</c> 等）；可为 <c>null</c>。</summary>
    [JsonPropertyName("data")]
    public JsonElement? Data { get; init; }
}

/// <summary>解码后判定的消息种类。三类由字段<b>存在性</b>唯一确定（判定顺序见设计稿 §2.4）。</summary>
public enum SessionMessageKind
{
    /// <summary>未能判定（仅在解码失败时出现）。</summary>
    Unknown = 0,

    /// <summary>请求：含 <c>action</c> 字段。</summary>
    Request = 1,

    /// <summary>响应：含 <c>ok</c> 字段。</summary>
    Response = 2,

    /// <summary>进度事件：含 <c>type</c> 字段。</summary>
    Progress = 3,
}

/// <summary>
/// 解码信封：一条线格式消息只能落到三者之一。用「种类 + 单一载荷」而不是多态反序列化，
/// 是为了让 ps1 侧（无公共基类）也能用同一套判定规则，且非法消息永远不会反序列化成半成品对象。
/// </summary>
public sealed record SessionMessage
{
    /// <summary>消息种类。</summary>
    public required SessionMessageKind Kind { get; init; }

    /// <summary><see cref="Kind"/> 为 <see cref="SessionMessageKind.Request"/> 时的请求体。</summary>
    public SessionRequest? Request { get; init; }

    /// <summary><see cref="Kind"/> 为 <see cref="SessionMessageKind.Response"/> 时的响应体。</summary>
    public SessionResponse? Response { get; init; }

    /// <summary><see cref="Kind"/> 为 <see cref="SessionMessageKind.Progress"/> 时的进度事件体。</summary>
    public SessionProgressEvent? Progress { get; init; }
}

/// <summary>
/// 解码结果。用值类型 + 失败码而不是抛异常：读循环每秒可能吃掉几十行，
/// 对手方（ps1）写出的任何一行都不值得让 GUI 崩掉——非法行只丢这一行，会话继续。
/// </summary>
public readonly struct SessionDecodeResult
{
    private SessionDecodeResult(bool ok, SessionMessage? message, string errorCode, string error)
    {
        Ok = ok;
        Message = message;
        ErrorCode = errorCode;
        Error = error;
    }

    /// <summary>是否解码成功。</summary>
    public bool Ok { get; }

    /// <summary>解码成功时的消息；失败时为 <c>null</c>。</summary>
    public SessionMessage? Message { get; }

    /// <summary>失败码（见 <see cref="SessionErrorCodes"/>，<c>EEMPTY</c> 等解码失败码）；成功时为空串。</summary>
    public string ErrorCode { get; }

    /// <summary>中文失败说明；成功时为空串。</summary>
    public string Error { get; }

    /// <summary>构造成功结果。</summary>
    public static SessionDecodeResult Success(SessionMessage message)
        => new(true, message, string.Empty, string.Empty);

    /// <summary>构造失败结果。</summary>
    public static SessionDecodeResult Failure(string errorCode, string error)
        => new(false, null, errorCode, error);
}
