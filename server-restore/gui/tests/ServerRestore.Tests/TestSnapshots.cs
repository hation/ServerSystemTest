using ServerRestore.Core.Model;

namespace ServerRestore.Tests;

/// <summary>测试用快照工厂：P0 是"装机前"状态（无 RAID 卡）。</summary>
internal static class TestSnapshots
{
    public static Snapshot P0() => new(
        new SnapshotMeta(
            "snap-p0",
            "P0",
            new DateTimeOffset(2026, 1, 1, 8, 0, 0, TimeSpan.FromHours(8)),
            "0.1.0",
            ["redfish"],
            [],
            ["bios.attributes 中有 2 个键为只读"]),
        new IdentitySection(
            "H3C",
            "UniServer R4970 G7",
            "210235A1XX",
            [new CpuInfo("Intel(R) Xeon(R) Gold 6338", 2)],
            1024,
            [new NicInfo("NIC.Integrated.1", "AA:BB:CC:DD:EE:FF")]),
        new FirmwareSection("5.30", "1.20.26", "2.10"),
        new BiosSection(
            "UEFI",
            "Disabled",
            new Dictionary<string, string> { ["BootMode"] = "UEFI", ["SecureBoot"] = "Disabled" }),
        new BootSection(
            "UEFI",
            ["nic.1", "hdd.1"],
            [new BootEntry("PXE IPv4", true), new BootEntry("Windows Boot Manager", false)]),
        new RaidSection([]),
        new BmcSection(
            [new BmcUser("admin", "Administrator", true), new BmcUser("operator", "Operator", false)],
            new BmcNetwork("192.168.1.10", false),
            new Dictionary<string, bool> { ["ssh"] = true, ["ipmi"] = true, ["web"] = false }));

    public static RaidSection RaidWithOneVd() => new(
    [
        new RaidController(
            0,
            "H3C RAID PM8204",
            [new VirtualDrive("vd0", "RAID1", [0, 1])],
            [new PhysicalDrive(0, "Online"), new PhysicalDrive(1, "Online")],
            HasForeign: true)
    ]);
}
