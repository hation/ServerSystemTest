using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class CredentialStoreTests
{
    private static MemoryCredentialStore NewStore() => new();

    [Fact]
    public void Write_ThenRead_RoundTrip()
    {
        var store = NewStore();
        store.Write("10.1.1.1", "admin", "s3cret");
        var cred = store.Read("10.1.1.1");
        Assert.NotNull(cred);
        Assert.Equal("admin", cred.User);
        Assert.Equal("s3cret", cred.Pass);
    }

    [Fact]
    public void Write_OverwritesExisting()
    {
        var store = NewStore();
        store.Write("10.1.1.1", "admin", "old-pass");
        store.Write("10.1.1.1", "root", "new-pass");
        var cred = store.Read("10.1.1.1");
        Assert.NotNull(cred);
        Assert.Equal("root", cred.User);
        Assert.Equal("new-pass", cred.Pass);
    }

    [Fact]
    public void Read_Missing_ReturnsNull()
    {
        var store = NewStore();
        Assert.Null(store.Read("not-there"));
    }

    [Fact]
    public void Delete_Existing_ThenReadNull()
    {
        var store = NewStore();
        store.Write("10.1.1.1", "admin", "s3cret");
        store.Delete("10.1.1.1");
        Assert.Null(store.Read("10.1.1.1"));
    }

    [Fact]
    public void Delete_Missing_DoesNotThrow()
    {
        var store = NewStore();
        store.Delete("not-there");
        Assert.Null(store.Read("not-there"));
    }
}
