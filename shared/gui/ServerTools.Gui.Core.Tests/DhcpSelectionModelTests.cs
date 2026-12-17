using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// DhcpSelectionModel：从候选行中挑出「勾选且可选（<c>CanSelect</c>）」的 IP，
/// 去重且保持首次出现顺序（有失败测试锁定该语义）。
/// </summary>
public sealed class DhcpSelectionModelTests
{
    [Fact]
    public void SelectedHosts_ReturnsCheckedSelectableDistinct()
    {
        var rows = new[]
        {
            new SelectableCandidateRow { Ip = "10.0.0.12", CanSelect = true,  IsSelected = true  },
            new SelectableCandidateRow { Ip = "10.0.0.12", CanSelect = true,  IsSelected = true  },
            new SelectableCandidateRow { Ip = "10.0.0.13", CanSelect = false, IsSelected = true  },
            new SelectableCandidateRow { Ip = "10.0.0.14", CanSelect = true,  IsSelected = false },
        };

        Assert.Equal(new[] { "10.0.0.12" }, DhcpSelectionModel.SelectedHosts(rows));
    }

    [Fact]
    public void SelectedHosts_EmptyOrNoneChecked_ReturnsEmpty()
    {
        Assert.Empty(DhcpSelectionModel.SelectedHosts(Array.Empty<SelectableCandidateRow>()));

        Assert.Empty(DhcpSelectionModel.SelectedHosts(new[]
        {
            new SelectableCandidateRow { Ip = "10.0.0.12", CanSelect = true,  IsSelected = false },
            new SelectableCandidateRow { Ip = "10.0.0.13", CanSelect = false, IsSelected = true  },
        }));
    }

    [Fact]
    public void SelectedHosts_PreservesFirstSeenOrder()
    {
        var rows = new[]
        {
            new SelectableCandidateRow { Ip = "10.0.0.30", CanSelect = true, IsSelected = true },
            new SelectableCandidateRow { Ip = "10.0.0.10", CanSelect = true, IsSelected = true },
            new SelectableCandidateRow { Ip = "10.0.0.30", CanSelect = true, IsSelected = true },
            new SelectableCandidateRow { Ip = "10.0.0.20", CanSelect = true, IsSelected = true },
        };

        Assert.Equal(new[] { "10.0.0.30", "10.0.0.10", "10.0.0.20" }, DhcpSelectionModel.SelectedHosts(rows));
    }
}
