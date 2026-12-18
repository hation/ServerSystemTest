namespace ServerRestore.Core.Model;

/// <summary>
/// 一次只读采集的完整快照：七域 + 元数据。采集失败写 <see cref="SnapshotMeta.Unknowns"/>，不写空值。
/// </summary>
public sealed record Snapshot(
    SnapshotMeta Meta,
    IdentitySection Identity,
    FirmwareSection Firmware,
    BiosSection Bios,
    BootSection Boot,
    RaidSection Raid,
    BmcSection Bmc);

/// <summary>快照元数据：阶段（P0/PRE/POST）、采集时间、采集器版本，以及失败/告警清单。</summary>
public sealed record SnapshotMeta(
    string SnapshotId,
    string Stage,
    DateTimeOffset CollectedAt,
    string CollectorVersion,
    IReadOnlyList<string> ChannelsUsed,
    IReadOnlyList<string> Unknowns,
    IReadOnlyList<string> Warnings);
