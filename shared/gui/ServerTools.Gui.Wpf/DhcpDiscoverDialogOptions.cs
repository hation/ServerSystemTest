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
}
