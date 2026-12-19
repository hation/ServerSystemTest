using System.Text.Json.Nodes;
using ServerRestore.Core.Brands;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Discovery;

/// <summary>
/// 识别出的机器：品牌描述 + System 资源上报的身份字段。连通性与身份读取都已通过。
/// </summary>
/// <param name="Profile">匹配到的品牌描述（供 <see cref="ResourceLocator"/> 按厂商形态探测）。</param>
/// <param name="Manufacturer">System 资源里的 <c>Manufacturer</c>（原值，已去首尾空白）。</param>
/// <param name="Model">System 资源里的 <c>Model</c>。</param>
/// <param name="Serial">System 资源里的 <c>SerialNumber</c>；读不到为 <see langword="null"/>。</param>
public sealed record IdentifiedMachine(BrandProfile Profile, string Manufacturer, string Model, string? Serial)
{
    /// <summary>品牌名（来自 brand json），如 <c>H3C</c>。</summary>
    public string Brand => Profile.Brand;
}

/// <summary>
/// 识别 + 资源定位后的会话：采集与后续写操作都从这里取资源路径，不再各自拼 URI。
/// </summary>
/// <param name="Machine">品牌与身份。</param>
/// <param name="Resources">定位到的资源路径集合（System/Manager 必有，Storage/Bios 可空）。</param>
public sealed record LocatedSession(IdentifiedMachine Machine, RedfishResources Resources)
{
    public string Brand => Machine.Brand;

    public string Manufacturer => Machine.Manufacturer;

    public string Model => Machine.Model;

    public string? Serial => Machine.Serial;
}

/// <summary>
/// 建连 + 身份 + 品牌 + 资源定位的唯一入口（CLI 的 <c>capture</c> 与能力探测共用，GUI 后续也走这里）。
/// <para>
/// 顺序固定：<c>GET /redfish/v1</c> 连通性探测 → Systems 集合 → 首个 System 资源（Manufacturer/Model/Serial）
/// → <see cref="BrandCatalog.Match"/> → <see cref="ResourceLocator.LocateAsync"/>。
/// 连通性排在第一步，否则 <c>capture</c> 会跳过 <c>probe</c> 会做的服务根探测，同一台机器在不同子命令上
/// 给出不同失败原因。
/// </para>
/// <para>
/// 失败一律折成 <see cref="Result{T}.Missing"/>：连不上、System 资源读不到、品牌不认识、定位失败都不是异常，
/// 只有调用方取消才抛 <see cref="OperationCanceledException"/>。只发 GET。
/// </para>
/// </summary>
public static class RedfishSession
{
    private const string ServiceRoot = "/redfish/v1";
    private const string SystemsCollection = "/redfish/v1/Systems";

    /// <summary>已带 scheme 的地址原样用；只给主机名/端口时按 https 处理（BMC 普遍是 https）。</summary>
    public static Uri BaseUri(string host)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(host);

        var text = host.Trim();
        return Uri.TryCreate(text, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https"
            ? uri
            : new Uri("https://" + text);
    }

    /// <summary>
    /// 连通性 + 身份 + 品牌识别。定位失败也想给出"是哪台机器"的调用方（能力探测的报告）用这一层。
    /// </summary>
    public static async Task<Result<IdentifiedMachine>> IdentifyAsync(
        IRedfishClient client,
        IReadOnlyList<BrandProfile> brands,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(brands);

        try
        {
            if (await client.GetAsync(ServiceRoot, ct).ConfigureAwait(false) is null)
            {
                return Result<IdentifiedMachine>.Missing($"GET {ServiceRoot} 不可读：BMC 未返回服务根");
            }

            var systems = await client.GetAsync(SystemsCollection, ct).ConfigureAwait(false);
            if (ResourceLocator.FirstMemberPath(systems) is not { } systemPath)
            {
                return Result<IdentifiedMachine>.Missing($"GET {SystemsCollection} 未返回任何成员");
            }

            if (await client.GetAsync(systemPath, ct).ConfigureAwait(false) is not JsonObject system)
            {
                return Result<IdentifiedMachine>.Missing($"GET {systemPath} 不可读");
            }

            var manufacturer = Text(system, "Manufacturer");
            if (manufacturer is null)
            {
                return Result<IdentifiedMachine>.Missing("System 未给出 Manufacturer，无法识别品牌");
            }

            var model = Text(system, "Model");
            if (model is null)
            {
                return Result<IdentifiedMachine>.Missing("System 未给出 Model，无法识别品牌");
            }

            var profile = BrandCatalog.Match(manufacturer, model, brands);
            if (profile is null)
            {
                return Result<IdentifiedMachine>.Missing($"未知品牌：{manufacturer}/{model}，M1 未适配");
            }

            return Result<IdentifiedMachine>.Ok(
                new IdentifiedMachine(profile, manufacturer, model, Text(system, "SerialNumber")));
        }
        catch (RedfishException ex)
        {
            return Result<IdentifiedMachine>.Missing($"身份读取失败：{ex.Message}");
        }
    }

    /// <summary>连通性 + 身份 + 品牌 + 资源定位。走通即可直接交给 <c>SnapshotCollector</c> 采集。</summary>
    public static async Task<Result<LocatedSession>> OpenAsync(
        IRedfishClient client,
        IReadOnlyList<BrandProfile> brands,
        CancellationToken ct)
    {
        var identified = await IdentifyAsync(client, brands, ct).ConfigureAwait(false);
        if (!identified.IsOk)
        {
            return Result<LocatedSession>.Missing(identified.Error!);
        }

        var machine = identified.Value;
        var located = await ResourceLocator.LocateAsync(client, machine.Profile, ct).ConfigureAwait(false);
        return located.IsOk
            ? Result<LocatedSession>.Ok(new LocatedSession(machine, located.Value))
            : Result<LocatedSession>.Missing(located.Error!);
    }

    /// <summary>读字符串字段：非字符串、空串与纯空白都算"没采到"，返回 null（去掉首尾空白）。</summary>
    private static string? Text(JsonObject obj, string name) =>
        obj[name] is JsonValue value &&
        value.TryGetValue<string>(out var text) &&
        !string.IsNullOrWhiteSpace(text)
            ? text.Trim()
            : null;
}
