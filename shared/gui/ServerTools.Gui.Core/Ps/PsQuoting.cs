namespace ServerTools.Gui.Core;

/// <summary>
/// ps1 参数串转义：全仓库唯一一份实现。各工具 Core 的 <c>ArgsBuilder.JoinArgs</c> 与
/// <see cref="PsArgs.ToCommandLine"/> 都转发到这里，避免出现第二套转义规则。
/// 含元字符（空格/引号/逗号/$ @ # 括号等）的参数一律用单引号包裹、单引号内翻倍转义，
/// 防止批次号、多选盘值（如 "3,5"）被 PS 误解析为数组或注入。
/// </summary>
public static class PsQuoting
{
    private static readonly char[] PsMetaChars =
    {
        ' ', '\'', ',', ';', '&', '|', '<', '>', '(', ')', '{', '}', '[', ']', '$', '@', '#', '`', '"', '\r', '\n',
    };

    /// <summary>装配参数串：<c>["-Batch","D1","-Yes"]</c> → <c>-Batch 'D1' -Yes</c>（含元字符才加引号）。</summary>
    public static string Join(IEnumerable<string> parts)
        => string.Join(" ", parts.Select(part => part.IndexOfAny(PsMetaChars) >= 0 ? Quote(part) : part));

    /// <summary>单引号包裹并翻倍内部单引号（PowerShell 字符串字面量）。</summary>
    public static string Quote(string value) => "'" + value.Replace("'", "''") + "'";
}
