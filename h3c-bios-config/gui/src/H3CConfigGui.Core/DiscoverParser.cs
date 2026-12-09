using System.Text.Json;

namespace H3CConfigGui.Core;

/// <summary>Discover 候选条目（H3C-Discover.ps1 契约字段：base/ip/port/scheme/user/vendor/product/serial/authRequired/source；绝不含密码键）。</summary>
public sealed record DiscoverCandidate(
    string Base, string Ip, int Port, string Scheme, string User,
    string Vendor, string Product, string Serial, bool AuthRequired, string Source)
{
    /// <summary>候选状态（供扫描弹窗展示）：需登录 / 匿名可读。</summary>
    public string StatusText => AuthRequired ? "需登录" : "匿名可读";

    /// <summary>候选来源（中文）：历史 / 邻近 / 常用 / 网段。</summary>
    public string SourceText => Source switch
    {
        "cache" => "历史",
        "neighbor" => "邻近",
        "common" => "常用",
        "subnet" => "网段",
        _ => Source,
    };
}

/// <summary>扫描明细条目（H3C-Discover.ps1 <c>scanned[]</c>）：每个扫描过的 IP 一条状态（成功/失败都列）。</summary>
public sealed record DiscoverScannedItem(
    string Ip, int Port, string Status, bool Found, bool AuthRequired,
    string Vendor, string Product, string Serial, string Source)
{
    /// <summary>该 IP 的连接地址（443 用 https，其余带端口）。</summary>
    public string LoginBase => Port == 443 ? $"https://{Ip}" : $"http://{Ip}:{Port}";

    /// <summary>来源（中文）：历史 / 邻近 / 常用 / 网段。</summary>
    public string SourceText => Source switch
    {
        "cache" => "历史",
        "neighbor" => "邻近",
        "common" => "常用",
        "subnet" => "网段",
        _ => Source,
    };
}

/// <summary>H3C-Discover.ps1 result.json 解析结果（GUI 结论来源）；缺字段容错，全部字段有默认值。</summary>
public sealed record DiscoverResult
{
    public bool Success { get; init; }
    public int Count { get; init; }
    public IReadOnlyList<DiscoverCandidate> Candidates { get; init; } = Array.Empty<DiscoverCandidate>();
    public IReadOnlyList<DiscoverScannedItem> Scanned { get; init; } = Array.Empty<DiscoverScannedItem>();
    public DiscoverCandidate? Selected { get; init; }
    public string? Error { get; init; }
}

/// <summary>
/// result.json 解析：<c>success/count/candidates[]/selected/error</c>；候选字段
/// <c>base/ip/port/scheme/user/vendor/product/serial/authRequired/source</c>（小写键）。
/// 容错：缺字段给默认（port=0、authRequired=false、字符串=""）；<c>selected</c> 仅 count==1 且候选非空时取第一项；
/// 文件缺失、非法 JSON、非对象根 → 不抛，Success=false。
/// </summary>
public static class DiscoverParser
{
    /// <summary>解析 resultPath；任何异常输入都返回默认 DiscoverResult（Success=false），绝不抛。</summary>
    public static DiscoverResult Parse(string resultPath)
    {
        if (string.IsNullOrEmpty(resultPath) || !File.Exists(resultPath)) { return new DiscoverResult(); }

        string text;
        try { text = File.ReadAllText(resultPath); }
        catch (IOException) { return new DiscoverResult(); }
        if (string.IsNullOrWhiteSpace(text)) { return new DiscoverResult(); }

        try
        {
            // 去 BOM：脚本 WriteAllText 用 UTF8Encoding(true) 写带 \uFEFF 文件
            using var doc = JsonDocument.Parse(text.TrimStart('\uFEFF'));
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) { return new DiscoverResult(); }

            var candidates = Candidates(root, "candidates");
            var scanned = ScannedItems(root, "scanned");
            var count = Int(root, "count", candidates.Count);
            return new DiscoverResult
            {
                Success = root.TryGetProperty("success", out var s) && s.ValueKind == JsonValueKind.True,
                Count = count,
                Candidates = candidates,
                Scanned = scanned,
                Selected = count == 1 && candidates.Count > 0 ? candidates[0] : null,
                Error = root.TryGetProperty("error", out var e) && e.ValueKind == JsonValueKind.String ? e.GetString() : null,
            };
        }
        catch (JsonException) { return new DiscoverResult(); }
    }

    /// <summary>候选数组：非对象项跳过，缺字段给默认；只取契约字段，输入混入的额外键（如密码）一律丢弃。</summary>
    private static IReadOnlyList<DiscoverCandidate> Candidates(JsonElement root, string name)
    {
        var list = new List<DiscoverCandidate>();
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object) { continue; }
                list.Add(new DiscoverCandidate(
                    Str(item, "base"), Str(item, "ip"), Int(item, "port"), Str(item, "scheme"),
                    Str(item, "user"), Str(item, "vendor"), Str(item, "product"), Str(item, "serial"),
                    Bool(item, "authRequired"), Str(item, "source")));
            }
        }
        return list;
    }

    /// <summary>扫描明细数组：非对象项跳过，缺字段给默认。</summary>
    private static IReadOnlyList<DiscoverScannedItem> ScannedItems(JsonElement root, string name)
    {
        var list = new List<DiscoverScannedItem>();
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object) { continue; }
                list.Add(new DiscoverScannedItem(
                    Str(item, "ip"), Int(item, "port"), Str(item, "status"),
                    Bool(item, "found"), Bool(item, "authRequired"),
                    Str(item, "vendor"), Str(item, "product"), Str(item, "serial"), Str(item, "source")));
            }
        }
        return list;
    }

    private static string Str(JsonElement el, string name)
        => el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.String ? p.GetString() ?? "" : "";

    private static int Int(JsonElement el, string name, int fallback = 0)
    {
        if (el.TryGetProperty(name, out var p) && p.ValueKind == JsonValueKind.Number)
        {
            try { return p.GetInt32(); }
            catch (FormatException) { return fallback; }
            catch (OverflowException) { return fallback; }
        }
        return fallback;
    }

    private static bool Bool(JsonElement el, string name)
    {
        if (el.TryGetProperty(name, out var p))
        {
            if (p.ValueKind == JsonValueKind.True) { return true; }
            if (p.ValueKind == JsonValueKind.False) { return false; }
        }
        return false;
    }
}
