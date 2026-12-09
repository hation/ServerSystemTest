using System.Text.Json.Nodes;

namespace AotoDevOpsGui.Core.Models;

/// <summary>计划文件 <c>plan-&lt;id&gt;.json</c>；未知字段通过 <see cref="Raw"/> 原样保留。</summary>
public sealed class PlanFile
{
    public string PlanId { get; init; } = string.Empty;

    public string Os { get; init; } = string.Empty;

    public string Iso { get; init; } = string.Empty;

    public PlanShare? Share { get; init; }

    public string CredentialsFile { get; init; } = string.Empty;

    public PlanRaid? Raid { get; init; }

    public PlanFirmware? Firmware { get; init; }

    public PlanWindows? Windows { get; init; }

    public IReadOnlyList<PlanHost> Hosts { get; init; } = Array.Empty<PlanHost>();

    /// <summary>计划文件原始 JSON 节点，保留 CLI 新增的未知字段。</summary>
    public JsonNode? Raw { get; init; }
}

public sealed class PlanShare
{
    public string Path { get; init; } = string.Empty;

    public string Unc { get; init; } = string.Empty;

    public string CredentialRef { get; init; } = string.Empty;
}

public sealed class PlanRaid
{
    public string Mode { get; init; } = string.Empty;

    public string Level { get; init; } = string.Empty;

    public bool CreateIfAbsent { get; init; }
}

public sealed class PlanFirmware
{
    public string MinHdm { get; init; } = string.Empty;

    public string OnUnsupported { get; init; } = string.Empty;
}

public sealed class PlanWindows
{
    public string ImageName { get; init; } = string.Empty;
}
