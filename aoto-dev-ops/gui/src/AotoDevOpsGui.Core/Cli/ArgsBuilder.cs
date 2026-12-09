using System.Text;

namespace AotoDevOpsGui.Core.Cli;

/// <summary>
/// 把已拆分的命令参数拼装成 PowerShell 单行参数串。
/// 值一律用单引号包裹并把内部单引号翻倍；以 <c>-</c> 开头的开关名保持原样，
/// 因为 PowerShell 只把未加引号的 <c>-Name</c> 识别为参数名（<c>'-Name'</c> 会被当成位置参数）。
/// </summary>
public static class ArgsBuilder
{
    /// <summary>拼装参数；空集合返回空串。</summary>
    public static string Join(IEnumerable<string> args)
    {
        ArgumentNullException.ThrowIfNull(args);

        var builder = new StringBuilder();
        foreach (var arg in args)
        {
            if (builder.Length > 0)
            {
                builder.Append(' ');
            }

            builder.Append(IsSwitch(arg) ? arg : Quote(arg));
        }

        return builder.ToString();
    }

    /// <summary>单引号包裹并翻倍内部单引号；<c>null</c> 视为空串。</summary>
    public static string Quote(string? value)
        => $"'{value?.Replace("'", "''") ?? string.Empty}'";

    private static bool IsSwitch(string value)
        => value.Length > 1 && value[0] == '-';
}
