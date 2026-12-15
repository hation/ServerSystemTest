using System.Text.Json;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>FileCredentialStore：JSON 文件 + DPAPI 密文，读写删、大小写不敏感、损坏文件自愈、磁盘无明文。</summary>
public sealed class FileCredentialStoreTests
{
    private static string NewTempDir()
        => Path.Combine(Path.GetTempPath(), "stg-" + Guid.NewGuid().ToString("N"));

    [Fact]
    public void Write_Read_RoundTrips()
    {
        var dir = NewTempDir();
        try
        {
            var store = new FileCredentialStore(Path.Combine(dir, "credentials.json"));
            store.Write("10.0.0.10", "admin", "secret");

            var cred = store.Read("10.0.0.10");

            Assert.NotNull(cred);
            Assert.Equal("admin", cred!.User);
            Assert.Equal("secret", cred.Pass);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Write_SameTarget_Overwrites()
    {
        var dir = NewTempDir();
        try
        {
            var store = new FileCredentialStore(Path.Combine(dir, "credentials.json"));
            store.Write("10.0.0.10", "u1", "p1");
            store.Write("10.0.0.10", "u2", "p2");

            var cred = store.Read("10.0.0.10");

            Assert.Equal("u2", cred!.User);
            Assert.Equal("p2", cred.Pass);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Delete_ThenRead_ReturnsNull()
    {
        var dir = NewTempDir();
        try
        {
            var store = new FileCredentialStore(Path.Combine(dir, "credentials.json"));
            store.Write("10.0.0.10", "admin", "secret");

            store.Delete("10.0.0.10");

            Assert.Null(store.Read("10.0.0.10"));
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Read_Target_IsCaseInsensitive_And_Write_MergesCaseVariantKeys()
    {
        var dir = NewTempDir();
        try
        {
            var filePath = Path.Combine(dir, "credentials.json");
            var store = new FileCredentialStore(filePath);
            store.Write("Host1", "admin", "secret");

            var cred = store.Read("host1");

            Assert.NotNull(cred);
            Assert.Equal("admin", cred!.User);
            Assert.Equal("secret", cred.Pass);

            // 大小写不同但相等的键必须合并为同一个键
            store.Write("host1", "admin2", "secret2");

            using var doc = JsonDocument.Parse(File.ReadAllText(filePath));
            Assert.Single(doc.RootElement.EnumerateObject());
            Assert.Equal("admin2", store.Read("HOST1")!.User);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Read_InvalidJson_ReturnsNull_And_WriteRecovers()
    {
        var dir = NewTempDir();
        try
        {
            Directory.CreateDirectory(dir);
            var filePath = Path.Combine(dir, "credentials.json");
            File.WriteAllText(filePath, "not-json");

            var store = new FileCredentialStore(filePath);
            Assert.Null(store.Read("10.0.0.10"));

            store.Write("10.0.0.10", "admin", "secret");

            var cred = store.Read("10.0.0.10");
            Assert.Equal("admin", cred!.User);
            Assert.Equal("secret", cred.Pass);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Delete_InvalidJson_RepairsFileToEmptyJson()
    {
        var dir = NewTempDir();
        try
        {
            Directory.CreateDirectory(dir);
            var filePath = Path.Combine(dir, "credentials.json");
            File.WriteAllText(filePath, "not-json");

            var store = new FileCredentialStore(filePath);
            store.Delete("anything");

            // 坏文件必须被一次落盘修复成合法空表，否则会一直留在磁盘上
            using var doc = JsonDocument.Parse(File.ReadAllText(filePath));
            Assert.Empty(doc.RootElement.EnumerateObject());
            Assert.Null(store.Read("anything"));
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Write_DoesNotStorePlainPasswordOnDisk()
    {
        var dir = NewTempDir();
        try
        {
            const string plain = "P@ssw0rd-ShouldNotAppear";
            var filePath = Path.Combine(dir, "credentials.json");
            var store = new FileCredentialStore(filePath);

            store.Write("10.0.0.10", "admin", plain);

            var text = File.ReadAllText(filePath);
            Assert.DoesNotContain(plain, text);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Write_EmptyPass_DeletesEntry()
    {
        var dir = NewTempDir();
        try
        {
            var store = new FileCredentialStore(Path.Combine(dir, "credentials.json"));
            store.Write("10.0.0.10", "admin", "secret");

            store.Write("10.0.0.10", "admin", "");

            Assert.Null(store.Read("10.0.0.10"));
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Write_EmptyUser_RoundTrips()
    {
        var dir = NewTempDir();
        try
        {
            var store = new FileCredentialStore(Path.Combine(dir, "credentials.json"));
            store.Write("10.0.0.10", "", "secret");

            var cred = store.Read("10.0.0.10");

            Assert.NotNull(cred);
            Assert.Equal("", cred!.User);
            Assert.Equal("secret", cred.Pass);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }
}
