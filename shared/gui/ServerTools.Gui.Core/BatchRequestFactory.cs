using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace ServerTools.Gui.Core;

/// <summary>
/// 批量变更「参数校验 + 请求组装」纯逻辑（无 WPF/壳依赖，便于单测）。
/// 把弹窗勾选的主机、口令、BIOS 配置路径 / FRU 键值集合组装为 <see cref="BatchMutationRequest"/>；
/// 校验不通过一律抛 <see cref="ArgumentException"/>（消息为可读中文，可由弹窗直接提示）。
/// </summary>
public static class BatchRequestFactory
{
    /// <summary>BIOS 批量变更类型标识。</summary>
    public const string Bios = "bios";

    /// <summary>FRU 批量变更类型标识。</summary>
    public const string Fru = "fru";

    /// <summary>
    /// 校验并组装批量变更请求。任一项不满足时抛 <see cref="ArgumentException"/>。
    /// <paramref name="kind"/> 大小写不敏感，返回的 <see cref="BatchMutationRequest.Kind"/> 规范化为小写常量。
    /// <paramref name="hosts"/> 会去空白、去空项、按 <see cref="StringComparer.OrdinalIgnoreCase"/> 去重且保持首次出现顺序。
    /// </summary>
    public static BatchMutationRequest Build(
        string kind,
        IReadOnlyList<string> hosts,
        string user,
        string? password,
        string? configPath,
        int? deviceId,
        string? fruSet)
    {
        var normalizedKind = NormalizeKind(kind);

        var cleanedHosts = CleanHosts(hosts);
        if (cleanedHosts.Count == 0)
        {
            throw new ArgumentException("请至少勾选一台有效主机。", nameof(hosts));
        }

        if (string.IsNullOrWhiteSpace(user))
        {
            throw new ArgumentException("用户名不能为空。", nameof(user));
        }
        user = user.Trim();

        if (normalizedKind == Bios)
        {
            if (string.IsNullOrWhiteSpace(configPath) || !Path.IsPathRooted(configPath) || !File.Exists(configPath))
            {
                throw new ArgumentException("BIOS 批量下发需要提供存在的配置文件路径（绝对路径）。", nameof(configPath));
            }
        }
        else // Fru
        {
            if (string.IsNullOrWhiteSpace(fruSet) || !HasAllKeyValuePairs(fruSet))
            {
                throw new ArgumentException("FRU 批量下发需要形如 k=v,... 的键值集合（每项须含 =）。", nameof(fruSet));
            }
        }

        return new BatchMutationRequest(cleanedHosts, normalizedKind, user, password, configPath, fruSet, deviceId);
    }

    /// <summary>规范化 <paramref name="kind"/>：仅接受 bios / fru（大小写不敏感），否则抛异常。</summary>
    private static string NormalizeKind(string kind)
    {
        if (string.Equals(kind, Bios, StringComparison.OrdinalIgnoreCase)) { return Bios; }
        if (string.Equals(kind, Fru, StringComparison.OrdinalIgnoreCase)) { return Fru; }
        throw new ArgumentException($"未知的批量类型：{kind}。仅支持 {Bios} / {Fru}。", nameof(kind));
    }

    /// <summary>清洗主机列表：去空白、去空项、去重且保持首次出现顺序。</summary>
    private static IReadOnlyList<string> CleanHosts(IReadOnlyList<string> hosts)
    {
        var result = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (hosts is null) { return result; }

        foreach (var host in hosts)
        {
            var trimmed = host?.Trim();
            if (string.IsNullOrEmpty(trimmed)) { continue; }
            if (seen.Add(trimmed)) { result.Add(trimmed); }
        }
        return result;
    }

    /// <summary>FRU 键值集合：去空项后须非空，且每一项都含 '='。</summary>
    private static bool HasAllKeyValuePairs(string fruSet)
    {
        var items = fruSet.Split(new[] { ',' }, StringSplitOptions.RemoveEmptyEntries)
            .Select(s => s.Trim())
            .Where(s => s.Length > 0)
            .ToList();
        return items.Count > 0 && items.All(s => s.Contains('='));
    }
}
