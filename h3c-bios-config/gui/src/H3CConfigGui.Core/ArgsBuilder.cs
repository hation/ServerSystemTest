using ServerTools.Gui.Core;

namespace H3CConfigGui.Core;

/// <summary>
/// ps1 参数装配：把参数列表拼成 PowerShell -Command 内联字符串。
/// 含元字符（空格/引号/逗号/$ @ # 括号等）的参数一律用单引号包裹、单引号内翻倍转义，
/// 防止批次号、多选盘值（如 "3,5"）被 PS 误解析为数组或注入。
/// </summary>
public static class ArgsBuilder
{
    /// <summary>装配参数串：<c>["-Batch","D1","-Yes"]</c> → <c>-Batch 'D1' -Yes</c>（含元字符才加引号）。
    /// 实现已收敛到共享层 <see cref="PsQuoting.Join"/>（全仓库唯一一份转义），本方法保留为转发薄壳。</summary>
    public static string JoinArgs(IReadOnlyList<string> args) => PsQuoting.Join(args);
}
