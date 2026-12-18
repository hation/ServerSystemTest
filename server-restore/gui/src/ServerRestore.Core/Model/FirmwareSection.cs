namespace ServerRestore.Core.Model;

/// <summary>固件域：BIOS / BMC / RAID 卡固件版本，用于基线匹配。</summary>
public sealed record FirmwareSection(string Bios, string Bmc, string RaidController);
