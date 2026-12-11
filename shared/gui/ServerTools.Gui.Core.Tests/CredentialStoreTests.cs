using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>MemoryCredentialStore：契约照抄 h3c（读写删、缺失返回 null、删除幂等）。</summary>
public sealed class CredentialStoreTests
{
    [Fact]
    public void Read_Missing_ReturnsNull()
    {
        ICredentialStore store = new MemoryCredentialStore();
        Assert.Null(store.Read("10.0.0.1"));
    }

    [Fact]
    public void Write_Read_RoundTrips()
    {
        ICredentialStore store = new MemoryCredentialStore();
        store.Write("10.0.0.1", "admin", "secret");

        var cred = store.Read("10.0.0.1");

        Assert.NotNull(cred);
        Assert.Equal("admin", cred!.User);
        Assert.Equal("secret", cred.Pass);
    }

    [Fact]
    public void Write_Overwrites_And_Delete_IsIdempotent()
    {
        ICredentialStore store = new MemoryCredentialStore();
        store.Write("t", "u1", "p1");
        store.Write("t", "u2", "p2");
        Assert.Equal("u2", store.Read("t")!.User);

        store.Delete("t");
        Assert.Null(store.Read("t"));
        store.Delete("t");
        Assert.Null(store.Read("t"));
    }
}
