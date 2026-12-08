using H3CFruGui.Core;

namespace H3CFruGui.Tests;

public class IpmiOptionsStoreTests
{
    private static string NewTempFile()
        => Path.Combine(Path.GetTempPath(), $"ipmi_test_{Guid.NewGuid():N}.json");

    [Fact]
    public void SaveLoad_RoundTrip()
    {
        var file = NewTempFile();
        try
        {
            var store = new IpmiOptionsStore(file);
            store.Save(new IpmiOptions("ipmitool", "admin", "secret", 623, Enabled: true, Preferred: true));
            var loaded = store.Load();
            Assert.Equal("ipmitool", loaded.Tool);
            Assert.Equal("admin", loaded.User);
            Assert.Equal(623, loaded.Port);
            Assert.True(loaded.Enabled);
            Assert.True(loaded.Preferred);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_InvalidJson_PreferredDefaultsFalse()
    {
        var file = NewTempFile();
        File.WriteAllText(file, "{not-json");
        try { Assert.False(new IpmiOptionsStore(file).Load().Preferred); }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_MissingFile_PreferredDefaultsFalse()
    {
        var file = NewTempFile();
        try { Assert.False(new IpmiOptionsStore(file).Load().Preferred); }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Save_DoesNotPersistPassword()
    {
        var file = NewTempFile();
        try
        {
            var store = new IpmiOptionsStore(file);
            store.Save(new IpmiOptions("ipmitool", "admin", "TopSecret123", 623, Enabled: true));
            Assert.DoesNotContain("TopSecret123", File.ReadAllText(file));
            Assert.Null(store.Load().Pass);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_InvalidJson_ReturnsDefault()
    {
        var file = NewTempFile();
        File.WriteAllText(file, "{not-json");
        try
        {
            var loaded = new IpmiOptionsStore(file).Load();
            Assert.True(loaded.Enabled);
            Assert.Equal(623, loaded.Port);
            Assert.Null(loaded.Tool);
            Assert.Null(loaded.User);
            Assert.Null(loaded.Pass);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_MissingOrEmptyFile_ReturnsDefault()
    {
        var file = NewTempFile();
        try
        {
            var loaded = new IpmiOptionsStore(file).Load();
            Assert.True(loaded.Enabled);
            Assert.Equal(623, loaded.Port);
        }
        finally { File.Delete(file); }
    }
}
