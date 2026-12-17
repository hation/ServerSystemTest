using ServerTools.Gui.Core;

namespace ServerTools.Gui.Wpf;

/// <summary>DHCP 发现弹窗选项（Task 16 会在其后追加 BatchService 等接缝字段）。</summary>
public sealed record DhcpDiscoverDialogOptions
{
    public required IDhcpDiscoverService Service { get; init; }
    public required string User { get; init; }
    public string? Password { get; init; }
    public bool ShowPasswordBox { get; init; }
    public IReadOnlyList<DhcpReservation> Reservations { get; init; } = Array.Empty<DhcpReservation>();
    public string ReservationsPath { get; init; } = "";
    public bool EnableBatchButtons { get; init; }
    public bool EnableAddToHostsCsv { get; init; }
    public Action<IReadOnlyList<DiscoverCandidate>, IReadOnlyList<DhcpLease>>? OnAddToHostsCsv { get; init; }

    /// <summary>壳提供的批量变更服务（空则不启用「批量执行」）。</summary>
    public IBatchMutationService? BatchService { get; init; }

    /// <summary>BIOS 批量下发的默认配置文件路径（弹窗内「浏览…」可覆盖）。</summary>
    public string? DefaultBiosConfigPath { get; init; }

    /// <summary>FRU 批量下发的默认 DeviceId（空则按 1 处理）。</summary>
    public int? DefaultDeviceId { get; init; }

    /// <summary>覆写 ToString 以脱敏，避免口令经 record 自动 ToString 泄露（Password 恒以 *** 呈现）。</summary>
    public override string ToString()
        => $"{nameof(DhcpDiscoverDialogOptions)} {{ " +
           $"{nameof(Service)} = {Service}, {nameof(User)} = {User}, {nameof(Password)} = ***, " +
           $"{nameof(ShowPasswordBox)} = {ShowPasswordBox}, {nameof(Reservations)} = {Reservations}, " +
           $"{nameof(ReservationsPath)} = {ReservationsPath}, {nameof(EnableBatchButtons)} = {EnableBatchButtons}, " +
           $"{nameof(EnableAddToHostsCsv)} = {EnableAddToHostsCsv}, {nameof(OnAddToHostsCsv)} = {OnAddToHostsCsv}, " +
           $"{nameof(BatchService)} = {BatchService}, {nameof(DefaultBiosConfigPath)} = {DefaultBiosConfigPath}, " +
           $"{nameof(DefaultDeviceId)} = {DefaultDeviceId} }}";
}
