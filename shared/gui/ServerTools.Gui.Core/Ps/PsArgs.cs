namespace ServerTools.Gui.Core;

/// <summary>
/// ps1 参数的双形态载体：同一份参数既能产出旧路径的 <c>-Command</c> 内联参数字符串
/// （<see cref="ToCommandLine"/>，与历史 <c>ArgsBuilder.JoinArgs</c> 逐字一致），
/// 也能产出常驻会话协议需要的 JSON 对象（<see cref="ToJsonArgs"/>，键为不含 <c>-</c> 的 ps1 参数名）。
/// <para>
/// 约定：
/// <list type="bullet">
/// <item>参数名对外一律<b>不带前导 <c>-</c></b>（拼命令行时才补），大小写保持 ps1 <c>param()</c> 原样；</item>
/// <item>开关型（<see cref="AddSwitch"/>）与带值型（<see cref="Add"/>/<see cref="AddMany"/>）必须可区分：
/// 协议侧开关是布尔 <c>true</c>，带值型是字符串/字符串数组；</item>
/// <item>空值省略参数对（<c>null</c>/空串不输出），与各工具既有「空值省略、脚本回退默认/报错不挂起」的约定一致；</item>
/// <item>参数顺序即添加顺序，多段拼接（如 <c>-Set</c> 数组字面量段）在输出中仍是段间单空格。</item>
/// </list>
/// </para>
/// </summary>
public sealed class PsArgs
{
    private const string Mask = "***";

    /// <summary><see cref="ToDisplayLine"/> 要打码的参数名（大小写不敏感；名不含前导 <c>-</c>）。</summary>
    private static readonly HashSet<string> SensitiveNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "Pass", "Password", "IpmiPass", "NewPassword",
    };

    private readonly List<Item> _items = new();

    /// <summary>追加开关型参数（<c>-Yes</c> / <c>-Json</c> 等无取值参数）。</summary>
    public PsArgs AddSwitch(string name)
    {
        ValidateName(name);
        _items.Add(new SwitchItem(name));
        return this;
    }

    /// <summary>追加带值参数；<paramref name="value"/> 为 <c>null</c> 或空串时整条省略（与旧实现「空值整段不加」一致）。</summary>
    public PsArgs Add(string name, string? value)
    {
        ValidateName(name);
        if (!string.IsNullOrEmpty(value)) { _items.Add(new ValueItem(name, value)); }
        return this;
    }

    /// <summary>
    /// 追加多值参数：拼命令行时产出<b>单个</b>参数名 + 各值单引号包裹、逗号连接
    /// （<c>-Set 'a=1','b=2'</c>，对应脚本的 <c>[string[]]</c> 参数，重复传参会绑定失败）；
    /// 空白条目跳过，全部为空时整条省略。
    /// </summary>
    public PsArgs AddMany(string name, IEnumerable<string>? values)
    {
        ValidateName(name);
        if (values is null) { return this; }
        var kept = new List<string>();
        foreach (var value in values)
        {
            if (!string.IsNullOrWhiteSpace(value)) { kept.Add(value); }
        }
        if (kept.Count > 0) { _items.Add(new ManyItem(name, kept)); }
        return this;
    }

    /// <summary>旧路径用：拼成 PowerShell <c>-Command</c> 内联参数字符串（转义规则见 <see cref="PsQuoting.Join"/>）。</summary>
    public string ToCommandLine()
    {
        var segments = new List<string>(_items.Count);
        foreach (var item in _items)
        {
            segments.Add(item switch
            {
                SwitchItem s => "-" + s.Name,
                ValueItem v => PsQuoting.Join(new[] { "-" + v.Name, v.Value }),
                ManyItem m => "-" + m.Name + " " + string.Join(",", m.Values.Select(PsQuoting.Quote)),
                _ => throw new InvalidOperationException("未知参数条目类型：" + item.GetType().Name),
            });
        }
        return string.Join(" ", segments);
    }

    /// <summary>
    /// 会话协议用：键为不含前导 <c>-</c> 的 ps1 参数名；开关为 <c>true</c>，
    /// 带值型为字符串，多值型为字符串数组（已剔除空白项）。
    /// 顺序即插入顺序（<see cref="Dictionary{TKey,TValue}"/> 不删除键时保持插入顺序）；
    /// 同名参数以<b>最后一次</b>为准（assigned 而非 Add，重复传入不会抛错）。
    /// </summary>
    public Dictionary<string, object> ToJsonArgs()
    {
        var args = new Dictionary<string, object>(StringComparer.Ordinal);
        foreach (var item in _items)
        {
            args[item.Name] = item switch
            {
                SwitchItem _ => true,
                ValueItem v => v.Value,
                ManyItem m => m.Values.ToArray(),
                _ => throw new InvalidOperationException("未知参数条目类型：" + item.GetType().Name),
            };
        }
        return args;
    }

    /// <summary>
    /// 日志/脱敏用可读串：取值<b>一律</b>单引号包裹（不像 <see cref="ToCommandLine"/> 只在含元字符时才加）；
    /// 敏感参数（<see cref="SensitiveNames"/>，含 <c>-Pass</c>/<c>-Password</c>/<c>-IpmiPass</c>/<c>-NewPassword</c>，
    /// 大小写不敏感）的取值替换为 <c>***</c>。token 数量与顺序保持不变，日志仍可与命令行逐段对照。
    /// </summary>
    public string ToDisplayLine()
    {
        var segments = new List<string>(_items.Count);
        foreach (var item in _items)
        {
            segments.Add(item switch
            {
                SwitchItem s => "-" + s.Name,
                ValueItem v => "-" + v.Name + " " + DisplayValue(v.Name, v.Value),
                ManyItem m => "-" + m.Name + " " + string.Join(",", m.Values.Select(val => DisplayValue(m.Name, val))),
                _ => throw new InvalidOperationException("未知参数条目类型：" + item.GetType().Name),
            });
        }
        return string.Join(" ", segments);
    }

    /// <summary>日志取值：敏感参数一律打码，其它参数单引号包裹（含空格的口令也能整体看清边界）。</summary>
    private static string DisplayValue(string name, string value)
        => SensitiveNames.Contains(name) ? Mask : PsQuoting.Quote(value);

    private static void ValidateName(string name)
    {
        if (string.IsNullOrWhiteSpace(name) || name.StartsWith('-'))
        {
            throw new ArgumentException($"参数名不得为空、不得带前导 '-'：'{name}'", nameof(name));
        }
    }

    private abstract record Item(string Name);

    private sealed record SwitchItem(string Name) : Item(Name);

    private sealed record ValueItem(string Name, string Value) : Item(Name);

    private sealed record ManyItem(string Name, IReadOnlyList<string> Values) : Item(Name);
}
