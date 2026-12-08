using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>FruResult：mode → 修改工具友好标签（GUI 查看页/修改页展示）。</summary>
public class FruResultTests
{
    [Theory]
    [InlineData("Ipmi", "ipmitool")]
    [InlineData("Web", "HDM Web 接口")]
    [InlineData("Redfish", "Redfish")]
    [InlineData("RedfishBmc", "Redfish（仅资产标签）")]
    [InlineData(null, "未知")]
    [InlineData("", "未知")]
    [InlineData("SomethingElse", "未知")]
    public void ToolLabel_MapsMode(string? mode, string expected)
    {
        Assert.Equal(expected, FruResult.ToolLabel(mode));
    }
}
