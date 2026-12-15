using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>LoginPreferencesStore：camelCase JSON，缺失/损坏回退默认值。</summary>
public sealed class LoginPreferencesStoreTests
{
    private static string NewTempDir()
        => Path.Combine(Path.GetTempPath(), "stg-" + Guid.NewGuid().ToString("N"));

    [Fact]
    public void Save_Load_RoundTrips()
    {
        var dir = NewTempDir();
        try
        {
            var store = new LoginPreferencesStore(Path.Combine(dir, "login.json"));
            store.Save(new LoginPreferences
            {
                LastHost = "10.0.0.10",
                LastUser = "admin",
                RememberPassword = true,
            });

            var prefs = store.Load();

            Assert.Equal("10.0.0.10", prefs.LastHost);
            Assert.Equal("admin", prefs.LastUser);
            Assert.True(prefs.RememberPassword);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Load_MissingFile_ReturnsDefaults()
    {
        var dir = NewTempDir();
        try
        {
            Directory.CreateDirectory(dir);
            var store = new LoginPreferencesStore(Path.Combine(dir, "login.json"));

            var prefs = store.Load();

            Assert.Equal("", prefs.LastHost);
            Assert.Equal("", prefs.LastUser);
            Assert.False(prefs.RememberPassword);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void Load_InvalidJson_ReturnsDefaults()
    {
        var dir = NewTempDir();
        try
        {
            Directory.CreateDirectory(dir);
            var filePath = Path.Combine(dir, "login.json");
            File.WriteAllText(filePath, "{bad");

            var store = new LoginPreferencesStore(filePath);

            var prefs = store.Load();

            Assert.Equal("", prefs.LastHost);
            Assert.Equal("", prefs.LastUser);
            Assert.False(prefs.RememberPassword);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }
}
