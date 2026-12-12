using System.ComponentModel;
using System.Text;

namespace H3CFruGui.Core;

/// <summary>
/// 修改页字段行：可写字段（result.writable，GUI 不硬编码）可编辑，其余只读。
/// 剩余可写字节按写入通道计算：IPMI 仅 ASCII 且 ≤63 字节，其余通道 ≤32 字节。
/// </summary>
public sealed class FieldRow : INotifyPropertyChanged
{
    private const int IpmiByteLimit = 63;
    private const int DefaultByteLimit = 32;

    public FieldRow(string key, string label, string value, bool isEditable, string mode)
    {
        Key = key;
        Label = label;
        IsEditable = isEditable;
        OldValue = value;
        _newValue = value;
        AsciiOnly = string.Equals(mode, "Ipmi", StringComparison.OrdinalIgnoreCase);
        ByteLimit = AsciiOnly ? IpmiByteLimit : DefaultByteLimit;
    }

    public string Key { get; }
    public string Label { get; }
    public bool IsEditable { get; }
    public bool IsReadOnly => !IsEditable;
    public string OldValue { get; }

    /// <summary>写入通道允许的最大字节数（UTF-8）：IPMI 63，其余 32。</summary>
    public int ByteLimit { get; }

    /// <summary>写入通道是否仅接受 ASCII 可见字符（0x20-0x7E）：IPMI 为 true。</summary>
    public bool AsciiOnly { get; }

    private string _newValue;
    public string NewValue
    {
        get => _newValue;
        set
        {
            var normalized = value ?? "";
            if (string.Equals(_newValue, normalized, StringComparison.Ordinal)) { return; }
            _newValue = normalized;
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(NewValue)));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(HasChange)));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(RemainingBytes)));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(HasNonAscii)));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(IsBlank)));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(IsValueInvalid)));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(RemainingText)));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(RemainingState)));
        }
    }

    public bool HasChange => !string.Equals(NewValue, OldValue, StringComparison.Ordinal);

    /// <summary>剩余可写字节（UTF-8 计），负数表示已超出。</summary>
    public int RemainingBytes => ByteLimit - Encoding.UTF8.GetByteCount(NewValue ?? "");

    /// <summary>ASCII 通道下是否出现非可见字符（&lt;0x20 或 &gt;0x7E）；非 ASCII 通道恒为 false。</summary>
    public bool HasNonAscii
    {
        get
        {
            if (!AsciiOnly) { return false; }
            foreach (var c in NewValue ?? "")
            {
                if (c < 0x20 || c > 0x7E) { return true; }
            }
            return false;
        }
    }

    /// <summary>已改动且新值为空（空串或纯空白）；未改动的空字段不算。</summary>
    public bool IsBlank => HasChange && string.IsNullOrWhiteSpace(NewValue);

    /// <summary>当前值是否不可提交（仅对可编辑行判定）。</summary>
    public bool IsValueInvalid => IsEditable && (HasNonAscii || RemainingBytes < 0 || IsBlank);

    /// <summary>行内剩余容量提示文案。</summary>
    public string RemainingText
    {
        get
        {
            if (IsReadOnly) { return "—"; }
            if (IsBlank) { return "不能为空"; }
            if (HasNonAscii) { return "含非 ASCII 字符"; }
            if (RemainingBytes < 0) { return $"已超 {-RemainingBytes} 字节"; }
            return $"还可写 {RemainingBytes} 字节";
        }
    }

    /// <summary>行内状态（语义色 DataTrigger 用）：None / Error / Ok。</summary>
    public string RemainingState
    {
        get
        {
            if (IsReadOnly) { return "None"; }
            return IsValueInvalid ? "Error" : "Ok";
        }
    }

    public event PropertyChangedEventHandler? PropertyChanged;
}
