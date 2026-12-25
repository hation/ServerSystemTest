using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Tests.Storage;

public class CacheMaintenanceTests
{
    [Fact]
    public void DeleteOlderThan_DeletesOldFilesAndClearsEmptySubdirectories()
    {
        WithTempRoot(root =>
        {
            var now = new DateTime(2026, 12, 25, 10, 0, 0, DateTimeKind.Utc);
            var old = Path.Combine(root, "tmp-old.xlsx");
            var fresh = Path.Combine(root, "tmp-fresh.xlsx");
            var clearedDirectory = Path.Combine(root, "sub-cleared");
            var keptDirectory = Path.Combine(root, "sub-kept");
            var oldInSub = Path.Combine(clearedDirectory, "tmp-old.xlsx");
            var freshInSub = Path.Combine(keptDirectory, "tmp-fresh.xlsx");

            Directory.CreateDirectory(clearedDirectory);
            Directory.CreateDirectory(keptDirectory);
            WriteFile(old, now - TimeSpan.FromDays(10));
            WriteFile(fresh, now - TimeSpan.FromDays(1));
            WriteFile(oldInSub, now - TimeSpan.FromDays(10));
            WriteFile(freshInSub, now - TimeSpan.FromDays(1));

            var result = CacheMaintenance.DeleteOlderThan(root, TimeSpan.FromDays(7), now);

            Assert.Equal(2, result.DeletedFiles);
            Assert.Equal(1, result.DeletedDirectories);
            Assert.Empty(result.Failures);
            Assert.False(File.Exists(old));
            Assert.False(File.Exists(oldInSub));
            Assert.True(File.Exists(fresh));
            Assert.True(File.Exists(freshInSub));
            Assert.False(Directory.Exists(clearedDirectory));
            Assert.True(Directory.Exists(keptDirectory));
            Assert.True(Directory.Exists(root));
        });
    }

    [Fact]
    public void DeleteOlderThan_ExactRetentionBoundary_IsKept()
    {
        WithTempRoot(root =>
        {
            var now = new DateTime(2026, 12, 25, 10, 0, 0, DateTimeKind.Utc);
            var exact = Path.Combine(root, "tmp-exact.xlsx");
            var older = Path.Combine(root, "tmp-older.xlsx");
            WriteFile(exact, now - TimeSpan.FromDays(7));
            WriteFile(older, now - TimeSpan.FromDays(7) - TimeSpan.FromMinutes(1));

            var result = CacheMaintenance.DeleteOlderThan(root, TimeSpan.FromDays(7), now);

            Assert.Equal(1, result.DeletedFiles);
            Assert.True(File.Exists(exact));
            Assert.False(File.Exists(older));
        });
    }

    [Fact]
    public void DeleteOlderThan_MissingRoot_ReturnsZeros()
    {
        var missing = Path.Combine(Path.GetTempPath(), "barcode-cache-missing-" + Guid.NewGuid().ToString("N"), "cache");

        var result = CacheMaintenance.DeleteOlderThan(missing, TimeSpan.FromDays(7), DateTime.UtcNow);

        Assert.Equal(0, result.DeletedFiles);
        Assert.Equal(0, result.DeletedDirectories);
        Assert.Empty(result.Failures);
    }

    [Fact]
    public void DeleteOlderThan_DriveRoot_Throws()
    {
        var driveRoot = Path.GetPathRoot(Path.GetTempPath())!;

        Assert.Throws<ArgumentException>(
            () => CacheMaintenance.DeleteOlderThan(driveRoot, TimeSpan.FromDays(7), DateTime.UtcNow));
    }

    [Fact]
    public void DeleteOlderThan_RelativeRoot_Throws()
    {
        Assert.Throws<ArgumentException>(
            () => CacheMaintenance.DeleteOlderThan("cache", TimeSpan.FromDays(7), DateTime.UtcNow));
    }

    [Fact]
    public void DeleteOlderThan_FileInUse_RecordsFailureAndKeepsCleaning()
    {
        WithTempRoot(root =>
        {
            var now = new DateTime(2026, 12, 25, 10, 0, 0, DateTimeKind.Utc);
            var locked = Path.Combine(root, "tmp-locked.xlsx");
            var stale = Path.Combine(root, "tmp-stale.xlsx");
            WriteFile(locked, now - TimeSpan.FromDays(10));
            WriteFile(stale, now - TimeSpan.FromDays(10));

            using (var handle = new FileStream(locked, FileMode.Open, FileAccess.Read, FileShare.None))
            {
                var result = CacheMaintenance.DeleteOlderThan(root, TimeSpan.FromDays(7), now);

                Assert.Equal(1, result.DeletedFiles);
                Assert.Single(result.Failures);
                Assert.Contains(locked, result.Failures[0]);
            }

            Assert.True(File.Exists(locked));
            Assert.False(File.Exists(stale));
        });
    }

    [Fact]
    public void DeleteOlderThan_ManyFailures_KeepsTwentyDetailsAndCountsAll()
    {
        WithTempRoot(root =>
        {
            var now = new DateTime(2026, 12, 25, 10, 0, 0, DateTimeKind.Utc);
            var handles = new List<FileStream>();
            try
            {
                for (var index = 0; index < 22; index++)
                {
                    var path = Path.Combine(root, "tmp-locked-" + index + ".xlsx");
                    WriteFile(path, now - TimeSpan.FromDays(10));
                    handles.Add(new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.None));
                }

                var result = CacheMaintenance.DeleteOlderThan(root, TimeSpan.FromDays(7), now);

                Assert.Equal(0, result.DeletedFiles);
                Assert.Equal(CacheMaintenance.MaxFailures, result.Failures.Count); // 明细封顶，不含计数说明
                Assert.Equal(22, result.TotalFailureCount); // 真实失败总数不再被明细上限截断
            }
            finally
            {
                foreach (var handle in handles)
                {
                    handle.Dispose();
                }
            }
        });
    }

    [Fact]
    public void Describe_ReportsFileAndFailureCounts()
    {
        var result = new CacheMaintenance.CacheCleanupResult(
            12,
            3,
            new[] { "a：拒绝访问", "b：拒绝访问", "c：拒绝访问" });

        // 未显式给出失败总数时按明细条数。
        Assert.Equal("删除 12 个文件（3 个失败）", CacheMaintenance.Describe(result));
    }

    [Fact]
    public void Describe_UsesTotalFailureCountWhenDetailsWereTruncated()
    {
        var result = new CacheMaintenance.CacheCleanupResult(
            12,
            3,
            new[] { "a：拒绝访问" },
            totalFailureCount: 22);

        Assert.Equal("删除 12 个文件（22 个失败）", CacheMaintenance.Describe(result));
    }

    [Fact]
    public void DeleteOlderThan_TrailingSlashAndDotDotRoot_NormalizesAndOnlyDeletesInsideRoot()
    {
        var parent = Path.Combine(Path.GetTempPath(), "barcode-cache-norm-" + Guid.NewGuid().ToString("N"));
        try
        {
            var cache = Path.Combine(parent, "cache");
            var alias = Path.Combine(parent, "alias");
            Directory.CreateDirectory(cache);
            Directory.CreateDirectory(alias);
            var now = new DateTime(2026, 12, 25, 10, 0, 0, DateTimeKind.Utc);
            var inside = Path.Combine(cache, "tmp-old.xlsx");
            var nearRoot = Path.Combine(parent, "tmp-sibling.xlsx"); // 根目录上一层，不应被删
            WriteFile(inside, now - TimeSpan.FromDays(10));
            WriteFile(nearRoot, now - TimeSpan.FromDays(10));

            // 带尾斜杠 + 「..」的根：规范化后仍是 cache 目录。
            var messyRoot = Path.Combine(alias, "..", "cache") + Path.DirectorySeparatorChar;
            var result = CacheMaintenance.DeleteOlderThan(messyRoot, TimeSpan.FromDays(7), now);

            Assert.Equal(1, result.DeletedFiles);
            Assert.False(File.Exists(inside));
            Assert.True(File.Exists(nearRoot), "根目录之外的文件不能被清理顺着删掉");
        }
        finally
        {
            Directory.Delete(parent, recursive: true);
        }
    }

    [Fact]
    public void DeleteOlderThan_SymbolicLinkDirectory_IsSkipped()
    {
        WithTempRoot(root =>
        {
            var outside = Path.Combine(Path.GetTempPath(), "barcode-link-target-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(outside);
            try
            {
                var link = Path.Combine(root, "linked");
                try
                {
                    Directory.CreateSymbolicLink(link, outside);
                }
                catch (Exception)
                {
                    // 无创建符号链接权限（未开开发者模式/非管理员）时跳过本用例。
                    return;
                }

                var now = new DateTime(2026, 12, 25, 10, 0, 0, DateTimeKind.Utc);
                var insideOld = Path.Combine(root, "tmp-inside.xlsx");
                var viaLink = Path.Combine(outside, "tmp-via-link.xlsx");
                WriteFile(insideOld, now - TimeSpan.FromDays(10));
                WriteFile(viaLink, now - TimeSpan.FromDays(10));

                var result = CacheMaintenance.DeleteOlderThan(root, TimeSpan.FromDays(7), now);

                Assert.Equal(1, result.DeletedFiles);
                Assert.False(File.Exists(insideOld));
                Assert.True(File.Exists(viaLink), "顺着符号链接指向目录的文件不应被删除");
            }
            finally
            {
                Directory.Delete(outside, recursive: true);
            }
        });
    }

    private static void WriteFile(string path, DateTime lastWriteUtc)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, "x");
        File.SetLastWriteTimeUtc(path, lastWriteUtc);
    }

    private static void WithTempRoot(Action<string> action)
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-cache-" + Guid.NewGuid().ToString("N"));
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
