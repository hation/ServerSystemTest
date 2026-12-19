using ServerRestore.Core.Brands;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Probe;

/// <summary>
/// 能力探测（M1 只读）：连通性 → 品牌识别 → 资源定位 → 逐域试读一次，产出一份
/// <see cref="ProbeReport"/>，回答"这台机器能做什么、不能做的为什么"。
/// <para>
/// 三条硬约定：
/// 1. <b>只读</b>：全程只用 <see cref="IRedfishClient"/>（只有 GET），不碰任何 Actions 路径；
///    写能力在 M1 一律 <see cref="CapabilityState.Unavailable"/>，理由统一"仅 M2 实现"。
/// 2. <b>探测失败不是异常</b>：连不上、品牌不认识、资源定位失败都折成报告里的不可用 + 原因，
///    只有参数非法与调用方取消才抛出。
/// 3. <b>读能力用采集器判定</b>：某域采集器能采到即 <see cref="CapabilityState.Native"/>，
///    采不到就用采集器给的原因标不可用——与真正采集走同一套语义，不另立判据。
/// </para>
/// <para>
/// 口令只用于构造客户端，不进报告、不进任何原因文本。客户端由本方法创建并释放。
/// </para>
/// </summary>
public sealed class CapabilityProbe
{
    private const string UnknownBrand = "UNKNOWN";
    private const string RedfishVia = "redfish";
    private const string M2Only = "仅 M2 实现";
    private const string InBandOnly = "仅 M2 实现：OS 盘读写需要带内通道";
    private const string NotProbed = "未探测该域";

    // 设计文档 10.4：Redfish 读 30s / 重试 2
    private static readonly TimeSpan ReadTimeout = TimeSpan.FromSeconds(30);
    private const int ReadRetries = 2;

    /// <summary>报告里的能力名与顺序（设计文档能力清单），GUI 与计划器按名字查。</summary>
    private static readonly string[] CapabilityOrder =
    {
        "inventory.read",
        "bios.read",
        "bios.set_default",
        "raid.read",
        "raid.delete_vd",
        "raid.clear_config",
        "bmc.read",
        "bmc.set_default",
        "boot.read",
        "os.disk.read",
        "os.disk.wipe",
    };

    /// <summary>M1 只读：这些能力即便品牌支持也只报不可用（写通道属于 M2）。</summary>
    private static readonly HashSet<string> WriteCapabilities = new(StringComparer.Ordinal)
    {
        "bios.set_default",
        "raid.delete_vd",
        "raid.clear_config",
        "bmc.set_default",
        "os.disk.wipe",
    };

    private readonly Func<Uri, string, string, bool, IRedfishClient> _clientFactory;
    private readonly IReadOnlyList<BrandProfile> _brands;

    /// <summary>生产入口：品牌目录取随程序发布的 <c>brands\</c>，客户端按设计默认超时与重试创建。</summary>
    public CapabilityProbe()
        : this(
            (baseUri, user, password, skipTlsVerify) =>
                new RedfishClient(baseUri, user, password, skipTlsVerify, ReadTimeout, ReadRetries),
            BrandCatalog.LoadFrom(BrandCatalog.DefaultBrandsDirectory))
    {
    }

    /// <summary>测试入口：注入客户端工厂（不真连网）与品牌目录。</summary>
    internal CapabilityProbe(
        Func<Uri, string, string, bool, IRedfishClient> clientFactory,
        IReadOnlyList<BrandProfile> brands)
    {
        ArgumentNullException.ThrowIfNull(clientFactory);
        ArgumentNullException.ThrowIfNull(brands);
        _clientFactory = clientFactory;
        _brands = brands;
    }

    /// <summary>
    /// 探测一台机器。报告总会被返回；只有参数非法与调用方取消抛异常。
    /// </summary>
    /// <param name="host">BMC 地址，如 <c>192.168.1.2</c> 或 <c>https://192.168.1.2</c>；缺省按 https 处理。</param>
    /// <param name="user">BMC 用户名。</param>
    /// <param name="password">BMC 口令；只用于构造客户端，不写报告、不进原因文本。</param>
    /// <param name="skipTls">true 时接受自签证书（BMC 基本都是自签）。</param>
    /// <param name="ct">调用方取消令牌。</param>
    public async Task<ProbeReport> RunAsync(
        string host,
        string user,
        string password,
        bool skipTls,
        CancellationToken ct)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(host);
        ArgumentException.ThrowIfNullOrWhiteSpace(user);
        ArgumentNullException.ThrowIfNull(password);

        using var client = _clientFactory(RedfishSession.BaseUri(host), user, password, skipTls);
        // 同一次探测内 System/Bios 会被身份、定位与多个域重复读：缓存收敛成一次 GET
        var channel = new CachedRedfishClient(client);

        // 连通性 → 身份 → 品牌归 RedfishSession（与 CLI capture 同一套顺序），探测只负责"读能力"这一层
        var identified = await RedfishSession.TryIdentifyAsync(channel, _brands, ct).ConfigureAwait(false);
        if (!identified.Succeeded)
        {
            // 品牌不识只是"没适配"：已读到的机型/序列号照常上报，报告不能连"是哪台机器"一起丢
            return UnavailableReport(
                host, UnknownBrand, identified.Model, identified.Serial, null, identified.Reason!);
        }

        var machine = identified.Machine!;
        var located = await ResourceLocator.LocateAsync(channel, machine.Profile, ct).ConfigureAwait(false);
        if (!located.IsOk)
        {
            return UnavailableReport(host, machine.Brand, machine.Model, machine.Serial, null, located.Error!);
        }

        var resources = located.Value;
        var inventoryTask = CollectAsync(new IdentityCollector(), channel, resources, ct);
        var biosTask = CollectAsync(new BiosCollector(), channel, resources, ct);
        var raidTask = CollectAsync(new RaidCollector(), channel, resources, ct);
        var bmcTask = CollectAsync(new BmcCollector(), channel, resources, ct);
        var bootTask = CollectAsync(new BootCollector(), channel, resources, ct);
        await Task.WhenAll(inventoryTask, biosTask, raidTask, bmcTask, bootTask).ConfigureAwait(false);

        var statuses = new Dictionary<string, (bool Ok, string? Reason)>(StringComparer.Ordinal)
        {
            ["inventory.read"] = Status(await inventoryTask.ConfigureAwait(false)),
            ["bios.read"] = Status(await biosTask.ConfigureAwait(false)),
            ["raid.read"] = Status(await raidTask.ConfigureAwait(false)),
            ["bmc.read"] = Status(await bmcTask.ConfigureAwait(false)),
            ["boot.read"] = Status(await bootTask.ConfigureAwait(false)),
            ["os.disk.read"] = (false, InBandOnly),
        };

        return new ProbeReport(
            host,
            machine.Brand,
            machine.Model,
            machine.Serial,
            resources,
            CapabilityOrder.Select(name => Capability(name, statuses)).ToList())
        {
            Succeeded = true
        };
    }

    /// <summary>
    /// 一域一次试读：某域采集器能采到即读能力可用；采不到用采集器给的原因。
    /// 采集器只把通道故障折成 Missing，剩下漏出来的非预期异常在这里兜住，不能把整份报告带崩。
    /// </summary>
    private static async Task<Result<T>> CollectAsync<T>(
        ISectionCollector<T> collector,
        IRedfishClient client,
        RedfishResources resources,
        CancellationToken ct)
    {
        try
        {
            return await collector.CollectAsync(client, resources, ct).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            return Result<T>.Missing($"{collector.Domain} 探测异常：{ex.Message}");
        }
    }

    private static (bool Ok, string? Reason) Status<T>(Result<T> result) => (result.IsOk, result.Error);

    /// <summary>
    /// 读能力按试读结论给三态；写能力一律不可用（M1 只读）。
    /// 试读结果里缺该项（能力清单与试读字典靠人工同步，漏一处）时降级成"未探测该域"，
    /// 不能直接索引把整份探测抛成 <see cref="KeyNotFoundException"/>。
    /// </summary>
    internal static CapabilityResult Capability(
        string name,
        IReadOnlyDictionary<string, (bool Ok, string? Reason)> statuses)
    {
        if (WriteCapabilities.Contains(name))
        {
            return new CapabilityResult(name, CapabilityState.Unavailable, null, M2Only);
        }

        if (!statuses.TryGetValue(name, out var status))
        {
            return new CapabilityResult(name, CapabilityState.Unavailable, null, NotProbed);
        }

        return status.Ok
            ? new CapabilityResult(name, CapabilityState.Native, RedfishVia, null)
            : new CapabilityResult(name, CapabilityState.Unavailable, null, status.Reason);
    }

    /// <summary>
    /// 探测没能走到逐域试读（连不上 / 未知品牌 / 定位失败）时的报告：读能力全部不可用并共用同一原因，
    /// 写能力仍按 M1 只读口径标"仅 M2 实现"。Host 与原因必须填，报告本身仍然有效。
    /// </summary>
    private static ProbeReport UnavailableReport(
        string host,
        string brand,
        string? model,
        string? serial,
        RedfishResources? resources,
        string reason)
    {
        var statuses = CapabilityOrder
            .Where(name => !WriteCapabilities.Contains(name))
            .ToDictionary(name => name, _ => (Ok: false, Reason: (string?)reason), StringComparer.Ordinal);

        return new ProbeReport(
            host,
            brand,
            model,
            serial,
            resources,
            CapabilityOrder.Select(name => Capability(name, statuses)).ToList());
    }
}
