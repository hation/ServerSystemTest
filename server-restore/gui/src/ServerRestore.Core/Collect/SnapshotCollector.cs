using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// 采集编排：六个域并行采集，任一域缺失或异常都不打断其它域，失败原因统一折进
/// <see cref="SnapshotMeta.Unknowns"/>，产出一份完整的 <see cref="Snapshot"/>。
/// <para>
/// 三条硬约定：
/// 1. 各域并行、互不等待，但共用同一个缓存通道（<see cref="CachedRedfishClient"/>），被多域重复读的
///    System/Bios 资源在一次采集内只发一次 GET；
/// 2. 模型无法表达"未知"的 0 值（内存 0 GiB、CPU 核数 0、网卡 MAC 空串）由本层补写成 unknowns，
///    否则下游会把"没采到"当成"真的是 0"；
/// 3. M1 在装机前采集，没有系统可采，因此<b>不采 OS 域</b>，也不为此造字段。
/// </para>
/// <para>
/// 取消语义：<see cref="OperationCanceledException"/> 原样上抛（不能降级成"某个域缺失"）；
/// 其它非预期异常按该域缺失处理并写 unknowns。只发 GET。
/// </para>
/// </summary>
public sealed class SnapshotCollector
{
    /// <summary>采集器版本，与 <c>server-restore/VERSION</c> 对齐（发布前由打包流程递增）。</summary>
    private const string CollectorVersion = "0.1.0";

    private const string RedfishChannel = "redfish";

    private readonly ISectionCollector<IdentitySection> _identity = new IdentityCollector();
    private readonly ISectionCollector<FirmwareSection> _firmware = new FirmwareCollector();
    private readonly ISectionCollector<BiosSection> _bios = new BiosCollector();
    private readonly ISectionCollector<BootSection> _boot = new BootCollector();
    private readonly ISectionCollector<RaidSection> _raid = new RaidCollector();
    private readonly ISectionCollector<BmcSection> _bmc = new BmcCollector();

    /// <summary>
    /// 采集一份完整快照。六个域一次采集，缺失的域给空域结构（不是 null），原因写进
    /// <see cref="SnapshotMeta.Unknowns"/>。
    /// </summary>
    /// <param name="client">只读 Redfish 通道，生命周期由调用方管理。</param>
    /// <param name="resources">资源定位结果。</param>
    /// <param name="stage">采集阶段：<c>P0</c>（装机前基线）/ <c>P1</c> / <c>P2</c> / <c>P3</c>。</param>
    /// <param name="ct">调用方取消令牌。</param>
    public async Task<Snapshot> CollectAsync(
        IRedfishClient client,
        RedfishResources resources,
        string stage,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(resources);
        ArgumentException.ThrowIfNullOrWhiteSpace(stage);

        var channel = new CachedRedfishClient(client);

        var identityTask = RunAsync(_identity, channel, resources, ct);
        var firmwareTask = RunAsync(_firmware, channel, resources, ct);
        var biosTask = RunAsync(_bios, channel, resources, ct);
        var bootTask = RunAsync(_boot, channel, resources, ct);
        var raidTask = RunAsync(_raid, channel, resources, ct);
        var bmcTask = RunAsync(_bmc, channel, resources, ct);

        await Task.WhenAll(identityTask, firmwareTask, biosTask, bootTask, raidTask, bmcTask)
            .ConfigureAwait(false);

        var identity = await identityTask.ConfigureAwait(false);
        var firmware = await firmwareTask.ConfigureAwait(false);
        var bios = await biosTask.ConfigureAwait(false);
        var boot = await bootTask.ConfigureAwait(false);
        var raid = await raidTask.ConfigureAwait(false);
        var bmc = await bmcTask.ConfigureAwait(false);

        var unknowns = new List<string>();
        AddUnknown(identity, unknowns);
        AddUnknown(firmware, unknowns);
        AddUnknown(bios, unknowns);
        AddUnknown(boot, unknowns);
        AddUnknown(raid, unknowns);
        AddUnknown(bmc, unknowns);

        if (identity.IsOk)
        {
            AddZeroValueUnknowns(identity.Value, unknowns);
        }

        var collectedAt = DateTimeOffset.Now;
        var serial = identity.IsOk ? identity.Value.SerialNumber : string.Empty;

        return new Snapshot(
            new SnapshotMeta(
                SnapshotId(stage, serial, collectedAt),
                stage,
                collectedAt,
                CollectorVersion,
                new[] { RedfishChannel },
                Normalize(unknowns),
                Array.Empty<string>()),
            OrEmpty(identity, EmptyIdentity()),
            OrEmpty(firmware, new FirmwareSection(string.Empty, string.Empty, string.Empty)),
            OrEmpty(bios, new BiosSection(null, null, new Dictionary<string, string>())),
            OrEmpty(boot, new BootSection(null, Array.Empty<string>(), Array.Empty<BootEntry>())),
            OrEmpty(raid, new RaidSection(Array.Empty<RaidController>())),
            OrEmpty(bmc, new BmcSection(
                Array.Empty<BmcUser>(),
                new BmcNetwork(string.Empty, false),
                new Dictionary<string, bool>())));
    }

    /// <summary>
    /// 跑单个域：采集器本该把通道故障折成 Missing，剩下漏出来的非预期异常在这里兜住，
    /// 折成该域缺失；取消必须原样上抛。
    /// </summary>
    private static async Task<Result<T>> RunAsync<T>(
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
            return Result<T>.Missing($"{collector.Domain} 采集异常：{ex.Message}");
        }
    }

    /// <summary>缺失/失败的域把采集器给的原因（<c>域名.字段 原因</c>）原样记入 unknowns。</summary>
    private static void AddUnknown<T>(Result<T> result, List<string> unknowns)
    {
        if (!result.IsOk && result.Error is { } error)
        {
            unknowns.Add(error);
        }
    }

    /// <summary>
    /// 0 值即未知：模型里的 int / 空串无法区分"真的是 0"与"没采到"（<see cref="Result{T}"/> 只有单原因通道），
    /// 由编排层补写 unknowns，供下游把这几项判为"未验证"而不是"一致"。
    /// </summary>
    private static void AddZeroValueUnknowns(IdentitySection identity, List<string> unknowns)
    {
        if (identity.MemoryTotalGb == 0)
        {
            unknowns.Add("identity.memory_total_gb 为空");
        }

        if (identity.Cpus.Count == 0)
        {
            unknowns.Add("identity.cpus 为空");
        }
        else if (identity.Cpus.Any(cpu => cpu.Count == 0))
        {
            unknowns.Add("identity.cpu_count 为空");
        }

        if (identity.Nics.Count == 0)
        {
            // 一张网卡都没采到：空的网卡列表不能当成"这台机器没有网卡"，R1 会据此假一致
            unknowns.Add("identity.nics 为空");
        }
        else if (identity.Nics.Any(nic => string.IsNullOrWhiteSpace(nic.Mac)))
        {
            unknowns.Add("identity.nics 的 MAC 为空");
        }
    }

    /// <summary>去重 + 按序号稳定排序：同一份设备状态重采时 unknowns 顺序不变，方便 diff。</summary>
    private static IReadOnlyList<string> Normalize(IEnumerable<string> unknowns) => unknowns
        .Distinct(StringComparer.Ordinal)
        .OrderBy(text => text, StringComparer.Ordinal)
        .ToList();

    private static string SnapshotId(string stage, string serial, DateTimeOffset collectedAt) =>
        $"{stage}-{(serial.Length == 0 ? "UNKNOWN" : serial)}-{collectedAt:yyyyMMddTHHmmssfff}";

    private static T OrEmpty<T>(Result<T> result, T empty) where T : class => result.IsOk ? result.Value : empty;

    private static IdentitySection EmptyIdentity() => new(
        string.Empty,
        string.Empty,
        string.Empty,
        Array.Empty<CpuInfo>(),
        0,
        Array.Empty<NicInfo>());
}
