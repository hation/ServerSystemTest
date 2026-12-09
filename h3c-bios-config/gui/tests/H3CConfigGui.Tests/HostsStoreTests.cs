using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class HostsStoreTests
{
    private static string NewTempFile()
        => Path.Combine(Path.GetTempPath(), $"hosts_test_{Guid.NewGuid():N}.json");

    [Fact]
    public void Add_DeduplicatesAndPreservesOrder()
    {
        var file = NewTempFile();
        try
        {
            var store = new HostsStore(file);
            var list = store.Add("10.1.1.1");
            list = store.Add("server2");
            list = store.Add("10.1.1.1");   // 重复：不新增
            Assert.Equal(new[] { "10.1.1.1", "server2" }, list);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_InvalidJson_ReturnsEmpty()
    {
        var file = NewTempFile();
        File.WriteAllText(file, "{not-json");
        try
        {
            Assert.Empty(new HostsStore(file).Load());
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_EmptyOrMissingFile_ReturnsEmpty()
    {
        var file = NewTempFile();
        try
        {
            Assert.Empty(new HostsStore(file).Load());   // 文件不存在
            File.WriteAllText(file, "");
            Assert.Empty(new HostsStore(file).Load());   // 空文件
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Remove_Existing_RemovesHost()
    {
        var file = NewTempFile();
        try
        {
            var store = new HostsStore(file);
            store.Add("10.1.1.1");
            store.Add("server2");
            Assert.Equal(new[] { "server2" }, store.Remove("10.1.1.1"));
            Assert.Equal(new[] { "server2" }, new HostsStore(file).Load());
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Remove_Missing_NoOp()
    {
        var file = NewTempFile();
        try
        {
            var store = new HostsStore(file);
            store.Add("10.1.1.1");
            Assert.Equal(new[] { "10.1.1.1" }, store.Remove("not-there"));
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Add_ThenLoad_RoundTrip()
    {
        var file = NewTempFile();
        try
        {
            new HostsStore(file).Add("10.1.1.1");
            Assert.Equal(new[] { "10.1.1.1" }, new HostsStore(file).Load());
        }
        finally { File.Delete(file); }
    }
}
