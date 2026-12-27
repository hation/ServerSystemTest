using System.ComponentModel;
using System.Runtime.CompilerServices;

namespace AotoDevOpsGui.Core.Models;

/// <summary>发现页结果表的一行：<c>scanned</c> 与 <c>candidates</c> 关联后仅保留候选行，<c>candidates</c> 补齐品牌与来源。</summary>
public sealed class DiscoverRow : INotifyPropertyChanged
{
    private bool _isSelected;

    public string Target { get; init; } = string.Empty;

    public string Ip { get; init; } = string.Empty;

    public int Port { get; init; }

    public string Brand { get; init; } = string.Empty;

    public string Base { get; init; } = string.Empty;

    public string Source { get; init; } = string.Empty;

    public string State { get; init; } = string.Empty;

    public string Reason { get; init; } = string.Empty;

    public string StatusText { get; init; } = string.Empty;

    public bool IsCandidate { get; init; }

    public bool CanSelect { get; init; }

    public bool IsSelected
    {
        get => _isSelected;
        set
        {
            if (_isSelected == value)
            {
                return;
            }

            _isSelected = value;
            OnPropertyChanged();
        }
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    private void OnPropertyChanged([CallerMemberName] string? propertyName = null)
        => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));
}
