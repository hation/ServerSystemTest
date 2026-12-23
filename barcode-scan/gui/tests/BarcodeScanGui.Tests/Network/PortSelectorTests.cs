using BarcodeScanGui.Core.Network;

namespace BarcodeScanGui.Tests.Network;

public class PortSelectorTests
{
    [Fact]
    public void Pick_SkipsOccupiedPorts_ReturnsFirstFree()
    {
        // brief 期望 8765、8766 被占用时返回 8767；原写法 p => p < 8767 与 isFree 语义相反，按语义更正为 p >= 8767。
        Assert.Equal(8767, PortSelector.Pick(8765, 11, port => port >= 8767));
    }

    [Fact]
    public void Pick_AllAttemptsOccupied_ReturnsZero()
    {
        Assert.Equal(0, PortSelector.Pick(8765, 3, _ => false));
    }

    [Fact]
    public void Pick_StartPortFree_ReturnsStart()
    {
        Assert.Equal(8765, PortSelector.Pick(8765, 11, _ => true));
    }

    [Fact]
    public void Pick_ZeroAttempts_ReturnsZero()
    {
        Assert.Equal(0, PortSelector.Pick(8765, 0, _ => true));
    }

    [Fact]
    public void Pick_NullPredicate_Throws()
    {
        Assert.Throws<ArgumentNullException>(() =>
        {
            PortSelector.Pick(8765, 3, null!);
        });
    }
}
