using System;
using System.Collections.Generic;
using System.Linq;

namespace H3CConfigGui.Core;

/// <summary>
/// 扫描网段输入规范化：支持用户只填前三位（如 <c>192.168.1</c>）自动补成 /24，
/// 完整 IP（如 <c>192.168.1.10</c>）补成 /32，已带 CIDR 的原样保留；多个用逗号/分号分隔。
/// 非 IP 文本原样返回，交由脚本侧校验并报错。
/// </summary>
public static class ScanRangeParser
{
    /// <summary>解析输入为规范化 CIDR 列表（去空、去重、忽略大小写）。</summary>
    public static IReadOnlyList<string> Parse(string? text)
    {
        var list = new List<string>();
        foreach (var value in SplitRaw(text))
        {
            var normalized = Normalize(value);
            if (!list.Any(x => string.Equals(x, normalized, StringComparison.OrdinalIgnoreCase)))
            {
                list.Add(normalized);
            }
        }
        return list;
    }

    /// <summary>按分隔符拆分为用户原始输入片段（去空/去重，不做补全），用于记住用户填写的字面值。</summary>
    public static IReadOnlyList<string> SplitRaw(string? text)
    {
        var list = new List<string>();
        foreach (var part in (text ?? "").Split(new[] { ',', '，', ';', '；' }, StringSplitOptions.RemoveEmptyEntries))
        {
            var value = part.Trim();
            if (value.Length == 0) { continue; }
            if (!list.Any(x => string.Equals(x, value, StringComparison.OrdinalIgnoreCase)))
            {
                list.Add(value);
            }
        }
        return list;
    }

    /// <summary>是否为可扫描的 IPv4 输入（前三位/完整 IP/CIDR），用于把登录页地址框带入扫描范围。</summary>
    public static bool LooksLikeRange(string? text)
    {
        var value = (text ?? "").Trim();
        if (value.Length == 0 || value.Contains("://")) { return false; }
        var parts = value.Split('/');
        if (parts.Length > 2) { return false; }
        if (parts.Length == 2)
        {
            if (!int.TryParse(parts[1], out var prefix) || prefix < 0 || prefix > 32) { return false; }
        }
        var octets = parts[0].TrimEnd('.').Split('.');
        return (octets.Length == 3 || octets.Length == 4) && octets.All(IsOctet);
    }

    /// <summary>
    /// 单个输入规范化：
    /// 3 段（可带尾点）→ <c>a.b.c.0/24</c>；4 段 → <c>a.b.c.d/32</c>；含 "/" 原样返回；其它原样返回。
    /// </summary>
    public static string Normalize(string token)
    {
        var value = (token ?? "").Trim();
        if (value.Contains('/')) { return value; }

        var trimmed = value.TrimEnd('.');
        var parts = trimmed.Split('.');
        if (parts.Length == 3 && parts.All(IsOctet))
        {
            return $"{trimmed}.0/24";
        }
        if (parts.Length == 4 && parts.All(IsOctet))
        {
            return $"{trimmed}/32";
        }
        return value;
    }

    private static bool IsOctet(string text) => byte.TryParse(text, out _);
}
