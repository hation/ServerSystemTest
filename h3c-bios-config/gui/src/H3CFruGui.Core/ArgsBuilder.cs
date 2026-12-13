namespace H3CFruGui.Core;

/// <summary>
/// ps1 参数装配：把参数列表拼成 PowerShell -Command 内联字符串。
/// 含元字符（空格/引号/逗号/$ @ # 括号等）的参数一律用单引号包裹、单引号内翻倍转义，
/// 防止批次号、多选盘值（如 "3,5"）被 PS 误解析为数组或注入。
/// </summary>
public static class ArgsBuilder
{
    private static readonly char[] PsMetaChars =
    {
        ' ', '\'', ',', ';', '&', '|', '<', '>', '(', ')', '{', '}', '[', ']', '$', '@', '#', '`', '"', '\r', '\n',
    };

    /// <summary>装配参数串：<c>["-Batch","D1","-Yes"]</c> → <c>-Batch 'D1' -Yes</c>（含元字符才加引号）。</summary>
    public static string JoinArgs(IReadOnlyList<string> args)
        => string.Join(" ", args.Select(a => a.IndexOfAny(PsMetaChars) >= 0 ? Quote(a) : a));

    /// <summary>单引号包裹并翻倍内部单引号（PowerShell 字符串字面量）。</summary>
    public static string Quote(string value) => "'" + value.Replace("'", "''") + "'";

    /// <summary>常用基础参数：批量/多选/预览/跳过交互（-Yes 必传，否则 GUI 调脚本会卡在交互提示）。</summary>
    public static IReadOnlyList<string> Base(int? dev, IReadOnlyList<int> devs, string batch, bool dryRun)
    {
        var a = new List<string>();
        if (dev is int d) { a.Add("-Dev"); a.Add(d.ToString()); }
        else if (devs.Count > 0) { a.Add("-DevList"); a.Add(string.Join(",", devs)); }
        if (!string.IsNullOrWhiteSpace(batch)) { a.Add("-Batch"); a.Add(batch); }
        if (dryRun) a.Add("-DryRun");
        a.Add("-Yes");
        return a;
    }
}
