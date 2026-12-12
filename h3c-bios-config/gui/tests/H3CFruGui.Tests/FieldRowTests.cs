using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>修改页行模型：按写入通道计算剩余可写字节与合法性（问题 2）。</summary>
public class FieldRowTests
{
    // ---------------- 通道上限 ----------------

    [Theory]
    [InlineData("Ipmi")]
    [InlineData("ipmi")]
    [InlineData("IPMI")]
    public void ByteLimit_IpmiChannel_Is63AndAsciiOnly(string mode)
    {
        var row = new FieldRow("asset_tag", "资产标签", "", isEditable: true, mode);
        Assert.Equal(63, row.ByteLimit);
        Assert.True(row.AsciiOnly);
    }

    [Theory]
    [InlineData("RedfishBmc")]
    [InlineData("Web")]
    [InlineData("Legacy")]
    [InlineData("RedfishOem")]
    public void ByteLimit_OtherChannels_Is32AndNotAsciiOnly(string mode)
    {
        var row = new FieldRow("product_name", "产品名称", "", isEditable: true, mode);
        Assert.Equal(32, row.ByteLimit);
        Assert.False(row.AsciiOnly);
    }

    // ---------------- 剩余字节与状态 ----------------

    [Fact]
    public void Ipmi63Bytes_RemainingZero_StateOk()
    {
        var row = new FieldRow("asset_tag", "资产标签", "", isEditable: true, "Ipmi");
        row.NewValue = new string('A', 63);
        Assert.Equal(0, row.RemainingBytes);
        Assert.False(row.IsValueInvalid);
        Assert.Equal("Ok", row.RemainingState);
        Assert.Equal("还可写 0 字节", row.RemainingText);
    }

    [Fact]
    public void Ipmi64Bytes_RemainingNegative_StateError()
    {
        var row = new FieldRow("asset_tag", "资产标签", "", isEditable: true, "Ipmi");
        row.NewValue = new string('A', 64);
        Assert.Equal(-1, row.RemainingBytes);
        Assert.True(row.IsValueInvalid);
        Assert.Equal("Error", row.RemainingState);
        Assert.Equal("已超 1 字节", row.RemainingText);
    }

    [Fact]
    public void Redfish32Bytes_Accepted()
    {
        var row = new FieldRow("product_name", "产品名称", "", isEditable: true, "RedfishBmc");
        row.NewValue = new string('A', 32);
        Assert.Equal(0, row.RemainingBytes);
        Assert.False(row.IsValueInvalid);
        Assert.Equal("Ok", row.RemainingState);
    }

    [Fact]
    public void Redfish33Bytes_Rejected()
    {
        var row = new FieldRow("product_name", "产品名称", "", isEditable: true, "RedfishBmc");
        row.NewValue = new string('A', 33);
        Assert.Equal(-1, row.RemainingBytes);
        Assert.True(row.IsValueInvalid);
        Assert.Equal("Error", row.RemainingState);
        Assert.Equal("已超 1 字节", row.RemainingText);
    }

    // ---------------- ASCII 通道 ----------------

    [Fact]
    public void IpmiChinese10Chars_30Bytes_NonAsciiError()
    {
        var row = new FieldRow("asset_tag", "资产标签", "", isEditable: true, "Ipmi");
        row.NewValue = new string('汉', 10);   // UTF-8 每字 3 字节 = 30 字节，未超限但含非 ASCII
        Assert.Equal(30, 63 - row.RemainingBytes);
        Assert.True(row.HasNonAscii);
        Assert.True(row.IsValueInvalid);
        Assert.Equal("Error", row.RemainingState);
        Assert.Equal("含非 ASCII 字符", row.RemainingText);
    }

    [Fact]
    public void IpmiTab_IsRejectedAsNonAscii()
    {
        var row = new FieldRow("asset_tag", "资产标签", "", isEditable: true, "Ipmi");
        row.NewValue = "ab\tcd";
        Assert.True(row.HasNonAscii);
        Assert.True(row.IsValueInvalid);
        Assert.Equal("含非 ASCII 字符", row.RemainingText);
    }

    [Fact]
    public void NonAsciiChannel_AllowsChinese()
    {
        var row = new FieldRow("product_name", "产品名称", "", isEditable: true, "RedfishBmc");
        row.NewValue = new string('汉', 10);   // 30 字节 ≤ 32
        Assert.False(row.HasNonAscii);
        Assert.False(row.IsValueInvalid);
        Assert.Equal(2, row.RemainingBytes);
        Assert.Equal("还可写 2 字节", row.RemainingText);
    }

    // ---------------- 只读行 ----------------

    [Fact]
    public void ReadOnlyRow_ShowsDashAndNone()
    {
        var row = new FieldRow("product_name", "产品名称", "H3C", isEditable: false, "Ipmi");
        row.NewValue = new string('A', 100);
        Assert.True(row.IsReadOnly);
        Assert.Equal("—", row.RemainingText);
        Assert.Equal("None", row.RemainingState);
        Assert.False(row.IsValueInvalid);
    }

    // ---------------- 清空校验 ----------------

    [Fact]
    public void ClearedToEmpty_IsBlankAndInvalid()
    {
        var row = new FieldRow("asset_tag", "资产标签", "OLD", isEditable: true, "Ipmi");
        row.NewValue = "";
        Assert.True(row.IsBlank);
        Assert.True(row.IsValueInvalid);
        Assert.Equal("不能为空", row.RemainingText);
        Assert.Equal("Error", row.RemainingState);
    }

    [Fact]
    public void ClearedToWhitespace_IsBlankAndInvalid()
    {
        var row = new FieldRow("asset_tag", "资产标签", "OLD", isEditable: true, "Ipmi");
        row.NewValue = "   ";
        Assert.True(row.IsBlank);
        Assert.True(row.IsValueInvalid);
        Assert.Equal("不能为空", row.RemainingText);
        Assert.Equal("Error", row.RemainingState);
    }

    [Fact]
    public void UntouchedEmptyField_IsNotBlank()
    {
        var row = new FieldRow("asset_tag", "资产标签", "", isEditable: true, "Ipmi");
        Assert.False(row.HasChange);
        Assert.False(row.IsBlank);
        Assert.False(row.IsValueInvalid);
        Assert.Equal("Ok", row.RemainingState);
    }

    // ---------------- 变更通知 ----------------

    [Fact]
    public void NewValueChange_RaisesRemainingNotifications()
    {
        var row = new FieldRow("asset_tag", "资产标签", "", isEditable: true, "Ipmi");
        var changed = new List<string>();
        row.PropertyChanged += (_, e) => changed.Add(e.PropertyName ?? "");

        row.NewValue = "abc";

        Assert.Contains(nameof(FieldRow.NewValue), changed);
        Assert.Contains(nameof(FieldRow.HasChange), changed);
        Assert.Contains(nameof(FieldRow.RemainingBytes), changed);
        Assert.Contains(nameof(FieldRow.IsBlank), changed);
        Assert.Contains(nameof(FieldRow.RemainingText), changed);
        Assert.Contains(nameof(FieldRow.RemainingState), changed);
    }

    [Fact]
    public void SameValue_DoesNotRaiseNotifications()
    {
        var row = new FieldRow("asset_tag", "资产标签", "abc", isEditable: true, "Ipmi");
        var changed = new List<string>();
        row.PropertyChanged += (_, e) => changed.Add(e.PropertyName ?? "");

        row.NewValue = "abc";

        Assert.Empty(changed);
    }

    // ---------------- 构造与旧值 ----------------

    [Fact]
    public void Constructor_InitializesNewValueFromOldValue()
    {
        var row = new FieldRow("asset_tag", "资产标签", "OLD", isEditable: true, "Ipmi");
        Assert.Equal("asset_tag", row.Key);
        Assert.Equal("资产标签", row.Label);
        Assert.Equal("OLD", row.OldValue);
        Assert.Equal("OLD", row.NewValue);
        Assert.False(row.HasChange);
    }
}
