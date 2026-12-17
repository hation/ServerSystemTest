using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// DhcpProgressReader：读取脚本写出的 progress.json（camelCase）。缺失/空/损坏/字段不全都返回 null。
/// </summary>
public sealed class DhcpProgressReaderTests
{
    [Fact]
    public void ReadProgress_ParsesSample()
    {
        var dir = Directory.CreateTempSubdirectory().FullName;
        var path = Path.Combine(dir, "progress.json");
        File.WriteAllText(path,
            """{"phase":"listen","elapsedSec":12.4,"packets":7,"leases":2,"message":"等待…"}""");

        var progress = DhcpProgressReader.Read(path)!;

        Assert.Equal("listen", progress.Phase);
        Assert.Equal(12.4, progress.ElapsedSec, 3);
        Assert.Equal(7, progress.Packets);
        Assert.Equal(2, progress.Leases);
        Assert.Equal("等待…", progress.Message);

        Assert.Null(DhcpProgressReader.Read(Path.Combine(dir, "missing.json")));
    }

    [Fact]
    public void Read_ReturnsNull_ForMissingFields()
    {
        var dir = Directory.CreateTempSubdirectory().FullName;
        var path = Path.Combine(dir, "progress.json");
        File.WriteAllText(path, """{"elapsedSec":3}""");

        Assert.Null(DhcpProgressReader.Read(path));
    }

    [Fact]
    public void Read_ReturnsNull_ForInvalidJson()
    {
        var dir = Directory.CreateTempSubdirectory().FullName;
        var path = Path.Combine(dir, "progress.json");
        File.WriteAllText(path, "{ not json ");

        Assert.Null(DhcpProgressReader.Read(path));
    }

    [Fact]
    public void Read_ReturnsNull_ForEmptyFile()
    {
        var dir = Directory.CreateTempSubdirectory().FullName;
        var path = Path.Combine(dir, "progress.json");
        File.WriteAllText(path, string.Empty);

        Assert.Null(DhcpProgressReader.Read(path));
    }
}
