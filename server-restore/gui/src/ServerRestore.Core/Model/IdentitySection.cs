namespace ServerRestore.Core.Model;

/// <summary>身份域：厂商/机型/序列号/CPU/内存/网卡，服务于"同机"判定。</summary>
public sealed record IdentitySection(
    string Vendor,
    string Model,
    string SerialNumber,
    IReadOnlyList<CpuInfo> Cpus,
    int MemoryTotalGb,
    IReadOnlyList<NicInfo> Nics);

public sealed record CpuInfo(string Model, int Count);

public sealed record NicInfo(string Name, string Mac);
