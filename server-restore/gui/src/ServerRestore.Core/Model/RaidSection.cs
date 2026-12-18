namespace ServerRestore.Core.Model;

/// <summary>RAID 域：只记录"有无 VD / 级别 / 成员盘"这类可还原的事实。</summary>
public sealed record RaidSection(IReadOnlyList<RaidController> Controllers);

public sealed record RaidController(
    int Index,
    string Model,
    IReadOnlyList<VirtualDrive> Vds,
    IReadOnlyList<PhysicalDrive> Pds,
    bool HasForeign);

/// <summary>虚拟盘：仅 Id / 级别 / 成员盘槽位，不采容量、条带、缓存（产品决策）。</summary>
public sealed record VirtualDrive(string Id, string Level, IReadOnlyList<int> DriveSlots);

public sealed record PhysicalDrive(int Slot, string State);
