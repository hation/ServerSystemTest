using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Tests.Storage;

public class AppPreferencesTests
{
    [Fact]
    public void Default_MatchesConfirmedSettings()
    {
        Assert.Equal(30, AppPreferences.Default.ImageRetentionDays);
        Assert.Equal(90, AppPreferences.Default.BatchRetentionDays);
        Assert.True(AppPreferences.Default.AutoCleanupEnabled);
        Assert.Equal(0, AppPreferences.Default.MaxEdge);
        Assert.True(AppPreferences.Default.SaveOriginals);
        Assert.True(AppPreferences.Default.AutoExport);
    }

    [Fact]
    public void Normalize_ClampsDaysAndRejectsUnknownMaxEdge()
    {
        var normalized = new AppPreferences(-5, 5000, false, 3999, false, false).Normalize();

        Assert.Equal(new AppPreferences(0, 3650, false, 0, false, false), normalized);
        Assert.Equal(3650, new AppPreferences(3651, 0, true, 0, true, true).Normalize().ImageRetentionDays);
        Assert.Equal(3650, new AppPreferences(0, 3650, true, 0, true, true).Normalize().BatchRetentionDays);
        Assert.Equal(0, new AppPreferences(-1, -1, true, -3000, true, true).Normalize().MaxEdge);

        foreach (var edge in new[] { 0, 3000, 4000, 6000 })
        {
            Assert.Equal(edge, new AppPreferences(30, 90, true, edge, true, true).Normalize().MaxEdge);
        }
    }

    [Fact]
    public void Store_MissingFile_ReturnsDefault()
    {
        WithTempRoot(root =>
        {
            var store = new AppPreferencesStore(Path.Combine(root, "prefs", "preferences.json"));

            Assert.Equal(AppPreferences.Default, store.Load());
        });
    }

    [Fact]
    public void Store_BrokenJson_ReturnsDefault()
    {
        WithTempRoot(root =>
        {
            var path = Path.Combine(root, "preferences.json");
            File.WriteAllText(path, "{ this is not json ");

            Assert.Equal(AppPreferences.Default, new AppPreferencesStore(path).Load());
        });
    }

    [Fact]
    public void Store_SaveThenLoad_RoundTripsWithCamelCaseKeys()
    {
        WithTempRoot(root =>
        {
            var path = Path.Combine(root, "preferences.json");
            var store = new AppPreferencesStore(path);
            var saved = new AppPreferences(7, 14, false, 6000, false, false);

            store.Save(saved);

            Assert.True(File.Exists(path));
            Assert.Empty(Directory.GetFiles(root, "*.tmp"));
            Assert.Contains("\"imageRetentionDays\"", File.ReadAllText(path));
            Assert.Equal(saved, store.Load());
        });
    }

    [Fact]
    public void Store_LoadNormalizesInvalidValues()
    {
        WithTempRoot(root =>
        {
            var path = Path.Combine(root, "preferences.json");
            File.WriteAllText(path, """
                {
                  "imageRetentionDays": -3,
                  "batchRetentionDays": 9999,
                  "autoCleanupEnabled": true,
                  "maxEdge": 5000,
                  "saveOriginals": true,
                  "autoExport": true
                }
                """);

            Assert.Equal(
                new AppPreferences(0, 3650, true, 0, true, true),
                new AppPreferencesStore(path).Load());
        });
    }

    [Fact]
    public void Store_SaveCreatesParentDirectory()
    {
        WithTempRoot(root =>
        {
            var path = Path.Combine(root, AppPreferencesStore.FolderName, AppPreferencesStore.FileName);

            new AppPreferencesStore(path).Save(AppPreferences.Default);

            Assert.True(File.Exists(path));
        });
    }

    [Fact]
    public void Store_MissingFields_FallBackToDefaultPerField()
    {
        WithTempRoot(root =>
        {
            var path = Path.Combine(root, "preferences.json");
            File.WriteAllText(path, """
                {
                  "imageRetentionDays": 7
                }
                """);

            var loaded = new AppPreferencesStore(path).Load();

            // 只有 imageRetentionDays 时：其它字段取默认值，而不是 0 / false。
            Assert.Equal(7, loaded.ImageRetentionDays);
            Assert.Equal(AppPreferences.DefaultBatchRetentionDays, loaded.BatchRetentionDays);
            Assert.True(loaded.AutoCleanupEnabled);
            Assert.Equal(AppPreferences.DefaultMaxEdge, loaded.MaxEdge);
            Assert.True(loaded.SaveOriginals);
            Assert.True(loaded.AutoExport);
            Assert.Equal(new AppPreferences(7, 90, true, 0, true, true), loaded);
        });
    }

    [Fact]
    public void Store_EmptyObject_ReturnsDefault()
    {
        WithTempRoot(root =>
        {
            var path = Path.Combine(root, "preferences.json");
            File.WriteAllText(path, "{}");

            Assert.Equal(AppPreferences.Default, new AppPreferencesStore(path).Load());
        });
    }

    private static void WithTempRoot(Action<string> action)
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-prefs-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            action(root);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }
}
