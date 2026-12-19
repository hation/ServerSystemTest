using System.Text.Json;

namespace ServerRestore.Core.Verify;

/// <summary>规则支持的比较算子。</summary>
public enum RuleOperator
{
    /// <summary>字符串原值相等；<see cref="Rule.Expected"/> 为空时与基线同路径的值（或子树）比。</summary>
    Equals,

    /// <summary>值存在且为空串，或集合为空。</summary>
    IsEmpty,

    /// <summary>集合元素个数为 0（空集合占位 <c>&lt;none&gt;</c> 也算 0）。</summary>
    CountIsZero,

    /// <summary>目标存在。</summary>
    Exists
}

/// <summary>
/// 一条校验规则。<paramref name="Path"/> 是<b>根相对扁平键</b>（如 <c>bios.boot_mode</c>），
/// 直接查 <c>SnapshotFlattener.Flatten</c> 的结果；数组可以写通配下标 <c>[*]</c>
/// （如 <c>raid.controllers[*].vds</c>），不要用差异引擎的域内路径。
/// <para>
/// <paramref name="Expected"/> 为 <see langword="null"/> 表示"与基线同路径比较"（R1/R3 的常态）；
/// <paramref name="OnFail"/> 取 <c>Fail</c>/<c>Note</c>，<paramref name="OnMissing"/> 取 <c>Fail</c>/<c>Note</c>/<c>Na</c>。
/// </para>
/// <para>
/// <paramref name="Exclude"/> 是"不参与本条规则比较"的子键名（末尾 <c>*</c> 表示前缀通配，如 <c>BootOrder*</c>）：
/// H3C 把启动顺序存在 BIOS 属性 <c>BootOrder1..N</c> 里，属性全等规则必须跳过它们，否则
/// <c>boot.order</c> 的"允许重排"（Note）会被吞成 FAIL。
/// </para>
/// </summary>
public sealed record Rule(
    string Id,
    string Class,
    string Path,
    RuleOperator Op,
    string? Expected,
    string OnFail,
    string OnMissing,
    string? Message,
    IReadOnlyList<string>? Exclude = null);

/// <summary>
/// 规则集：只读 `rules/default.rules.json`（随构建复制到输出 `rules\`），不联网、不写设备。
/// 文件里每条规则带 <c>class</c>（R1/R2/R3/R4）、<c>path</c>、<c>op</c>、<c>expected</c>、
/// <c>onFail</c>、<c>onMissing</c>、<c>message</c>，可选 <c>exclude</c>（不参与比较的子键名，支持 <c>前缀*</c>）。
/// </summary>
public sealed class RuleSet
{
    private static readonly string[] Classes = ["R1", "R2", "R3", "R4"];

    public RuleSet(IReadOnlyList<Rule> rules)
    {
        ArgumentNullException.ThrowIfNull(rules);
        Rules = rules;
    }

    public IReadOnlyList<Rule> Rules { get; }

    /// <summary>随程序发布的默认规则（csproj 把 `rules/default.rules.json` 复制到输出 `rules\`）。</summary>
    public static string DefaultRulesPath => Path.Combine(AppContext.BaseDirectory, "rules", "default.rules.json");

    public static RuleSet Load(string path)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        return Parse(File.ReadAllText(path));
    }

    public static RuleSet LoadDefault() => Load(DefaultRulesPath);

    /// <summary>解析规则文件。缺字段或取值非法时直接报错，不静默跳过（规则错会让人误信结论）。</summary>
    internal static RuleSet Parse(string json)
    {
        using var document = JsonDocument.Parse(json);
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object ||
            !root.TryGetProperty("rules", out var rulesElement) ||
            rulesElement.ValueKind != JsonValueKind.Array)
        {
            throw new InvalidDataException("规则文件缺少 rules 数组");
        }

        var rules = new List<Rule>();
        foreach (var element in rulesElement.EnumerateArray())
        {
            rules.Add(Read(element));
        }

        // 空规则表等于"什么都没校验"：必须报错，否则空文件会让校验以 Pass + 退出码 0 收场
        if (rules.Count == 0)
        {
            throw new InvalidDataException("规则文件没有任何规则");
        }

        return new RuleSet(rules);
    }

    private static Rule Read(JsonElement element)
    {
        var id = RequiredText(element, "id");
        var ruleClass = RequiredText(element, "class").ToUpperInvariant();
        if (!Classes.Contains(ruleClass, StringComparer.Ordinal))
        {
            throw new InvalidDataException($"规则 {id} 的 class 非法：{ruleClass}");
        }

        var path = RequiredText(element, "path");
        var opText = RequiredText(element, "op");
        if (!Enum.TryParse<RuleOperator>(opText, ignoreCase: true, out var op) || !Enum.IsDefined(op))
        {
            throw new InvalidDataException($"规则 {id} 的 op 非法：{opText}");
        }

        return new Rule(
            id,
            ruleClass,
            path,
            op,
            OptionalText(element, "expected"),
            Choice(element, "onFail", id, RuleStatus.Fail, RuleStatus.Note),
            Choice(element, "onMissing", id, RuleStatus.Fail, RuleStatus.Note, RuleStatus.Na),
            OptionalText(element, "message"),
            OptionalTexts(element, "exclude", id));
    }

    /// <summary>可选字符串数组：缺省为空，出现非字符串/空串时直接报错（规则写错不能静默忽略）。</summary>
    private static IReadOnlyList<string> OptionalTexts(JsonElement element, string name, string id)
    {
        if (!element.TryGetProperty(name, out var value))
        {
            return [];
        }

        if (value.ValueKind != JsonValueKind.Array)
        {
            throw new InvalidDataException($"规则 {id} 的 {name} 必须是字符串数组");
        }

        var items = new List<string>();
        foreach (var item in value.EnumerateArray())
        {
            if (item.ValueKind != JsonValueKind.String || string.IsNullOrWhiteSpace(item.GetString()))
            {
                throw new InvalidDataException($"规则 {id} 的 {name} 含非法项");
            }

            items.Add(item.GetString()!.Trim());
        }

        return items;
    }

    private static string RequiredText(JsonElement element, string name) =>
        OptionalText(element, name) is { Length: > 0 } text
            ? text
            : throw new InvalidDataException($"规则缺少 {name}");

    private static string? OptionalText(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private static string Choice(JsonElement element, string name, string id, params string[] allowed)
    {
        var text = RequiredText(element, name);
        foreach (var candidate in allowed)
        {
            if (string.Equals(candidate, text, StringComparison.OrdinalIgnoreCase))
            {
                return candidate;
            }
        }

        throw new InvalidDataException($"规则 {id} 的 {name} 非法：{text}");
    }
}
