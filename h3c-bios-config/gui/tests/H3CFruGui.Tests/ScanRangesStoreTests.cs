using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>ScanRangesStore：扫描范围持久化（JSON 字符串数组），缺文件/损坏时返回空且不抛。</summary>
public class ScanRangesStoreTests
{
    [Fact]
    public void SaveThenLoad_RoundTrips()
    {
        var path = Path.Combine(Path.GetTempPath(), $"ranges-{Guid.NewGuid():N}.json");
        try
        {
            ScanRangesStore.Save(path, new[] { "192.168.1", "10.0.0.0/24" });
            Assert.Equal(new[] { "192.168.1", "10.0.0.0/24" }, ScanRangesStore.Load(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void Load_MissingOrCorrupt_ReturnsEmpty()
    {
        var path = Path.Combine(Path.GetTempPath(), $"ranges-{Guid.NewGuid():N}.json");
        Assert.Empty(ScanRangesStore.Load(path));
        File.WriteAllText(path, "{not json");
        try { Assert.Empty(ScanRangesStore.Load(path)); }
        finally { File.Delete(path); }
    }
}
