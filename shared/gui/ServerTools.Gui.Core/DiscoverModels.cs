namespace ServerTools.Gui.Core;

/// <summary>
/// 统一发现契约（<c>shared/powershell/discovery/HdmDiscovery.contract.md</c>）解析结果。
/// 顶层 <c>{command,ranges[],candidates[],scanned[],summary{}}</c>；候选为 h3c+aoto 超集字段。
/// 缺字段容错：字符串默认空串、数字默认 0、列表默认空数组、summary 缺失时为 <c>null</c>。
/// </summary>
public sealed class DiscoverResult
{
    /// <summary>命令名（契约固定 <c>discover</c>；缺失时为空串）。</summary>
    public string Command { get; init; } = string.Empty;

    /// <summary>规范化后的扫描范围数组（裸 IP 已补 <c>/32</c>）。</summary>
    public IReadOnlyList<string> Ranges { get; init; } = Array.Empty<string>();

    /// <summary>发现候选（超集字段）。</summary>
    public IReadOnlyList<DiscoverCandidate> Candidates { get; init; } = Array.Empty<DiscoverCandidate>();

    /// <summary>扫描明细（每个 <c>ip:port</c> 一行）。</summary>
    public IReadOnlyList<DiscoverScan> Scanned { get; init; } = Array.Empty<DiscoverScan>();

    /// <summary>汇总统计；缺失时为 <c>null</c>。</summary>
    public DiscoverSummary? Summary { get; init; }
}

/// <summary>
/// 发现候选（超集：h3c 字段名 vendor/product/serial 与 aoto 字段名 brand 并存）。
/// <c>brand</c> 与 <c>vendor</c> 同源（候选 Vendor），分别独立解析、缺失时为空串，不互相回填。
/// </summary>
public sealed class DiscoverCandidate
{
    public string Ip { get; init; } = string.Empty;

    public int Port { get; init; }

    /// <summary>品牌（aoto 字段名；契约中与 <c>vendor</c> 同源）。</summary>
    public string Brand { get; init; } = string.Empty;

    public string Base { get; init; } = string.Empty;

    public string Source { get; init; } = string.Empty;

    public bool AuthRequired { get; init; }

    /// <summary>连接协议（<c>https</c>/<c>http</c>）；缺失时为空串。</summary>
    public string Scheme { get; init; } = string.Empty;

    /// <summary>登录用户名；缺失时为空串。</summary>
    public string User { get; init; } = string.Empty;

    /// <summary>Redfish 身份：产品名；缺失时为空串。</summary>
    public string Product { get; init; } = string.Empty;

    /// <summary>Redfish 身份：序列号；缺失时为空串。</summary>
    public string Serial { get; init; } = string.Empty;

    /// <summary>厂商（h3c 字段名；契约中与 <c>brand</c> 同源）；缺失时为空串。</summary>
    public string Vendor { get; init; } = string.Empty;
}

/// <summary>单个 <c>ip:port</c> 目标的探测结果；<see cref="State"/> 取值 <c>open/closed/filtered/error</c>。</summary>
public sealed class DiscoverScan
{
    /// <summary><c>ip:port</c> 形式的探测目标。</summary>
    public string Target { get; init; } = string.Empty;

    public string Ip { get; init; } = string.Empty;

    public int Port { get; init; }

    /// <summary>探测状态：<c>open/closed/filtered/error</c>；缺失时为空串。</summary>
    public string State { get; init; } = string.Empty;

    public string Brand { get; init; } = string.Empty;

    /// <summary>失败原因（已脱敏，不含口令）。</summary>
    public string Reason { get; init; } = string.Empty;
}

/// <summary>发现汇总统计。</summary>
public sealed class DiscoverSummary
{
    /// <summary><c>scanned</c> 去重 IP 数（空时用候选去重 IP 数）。</summary>
    public int Hosts { get; init; }

    /// <summary>实际探测的 <c>ip:port</c> 数。</summary>
    public int Targets { get; init; }

    /// <summary><c>state=open</c> 的行数。</summary>
    public int Open { get; init; }

    /// <summary>品牌过滤后的候选数。</summary>
    public int Candidates { get; init; }

    /// <summary>入口内秒表耗时（秒，保留 1 位小数）。</summary>
    public double ElapsedSec { get; init; }
}
