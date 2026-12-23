using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Tests.Storage;

public class BatchPathsTests
{
    private static readonly DateTime SampleTime = new(2026, 12, 23, 14, 5, 9, DateTimeKind.Local);

    [Fact]
    public void BatchDirectoryName_FirstAttempt_IsTimestamp()
    {
        Assert.Equal("20261223-140509", BatchPaths.BatchDirectoryName(SampleTime, 1));
    }

    [Fact]
    public void BatchDirectoryName_RepeatedAttempts_AppendSequence()
    {
        Assert.Equal("20261223-140509-2", BatchPaths.BatchDirectoryName(SampleTime, 2));
        Assert.Equal("20261223-140509-3", BatchPaths.BatchDirectoryName(SampleTime, 3));
    }

    [Fact]
    public void ExcelFileName_UsesResultPrefixAndTimestamp()
    {
        Assert.Equal("扫码结果-20261223-140509.xlsx", BatchPaths.ExcelFileName(SampleTime));
        Assert.Equal(
            Path.Combine("D:\\out\\20261223-140509", "扫码结果-20261223-140509.xlsx"),
            BatchPaths.ExcelPath("D:\\out\\20261223-140509", SampleTime));
    }

    [Fact]
    public void CreateBatchDirectory_CreatesBatchAndImagesFolder()
    {
        WithTempRoot(root =>
        {
            var batch = BatchPaths.CreateBatchDirectory(root, SampleTime);

            Assert.Equal(Path.Combine(root, "20261223-140509"), batch);
            Assert.True(Directory.Exists(batch));
            Assert.True(Directory.Exists(Path.Combine(batch, BatchPaths.ImagesFolderName)));
        });
    }

    [Fact]
    public void CreateBatchDirectory_SameTimestamp_DoesNotOverwriteExistingBatch()
    {
        WithTempRoot(root =>
        {
            var first = BatchPaths.CreateBatchDirectory(root, SampleTime);
            var marker = Path.Combine(first, BatchPaths.ImagesFolderName, "keep.jpg");
            File.WriteAllText(marker, "origin");

            var second = BatchPaths.CreateBatchDirectory(root, SampleTime);

            Assert.NotEqual(first, second);
            Assert.Equal(Path.Combine(root, "20261223-140509-2"), second);
            Assert.True(File.Exists(marker));
        });
    }

    [Fact]
    public void ResolveOutputRoot_PicksFirstWritableCandidate()
    {
        WithTempRoot(root =>
        {
            var primary = Path.Combine(root, "program-output");
            var fallback = Path.Combine(root, "documents");

            Assert.Equal(primary, BatchPaths.ResolveOutputRoot(new[] { primary, fallback }));
            Assert.True(Directory.Exists(primary));
            Assert.False(Directory.Exists(fallback));
        });
    }

    [Fact]
    public void ResolveOutputRoot_SkipsUnwritableCandidateAndFallsBack()
    {
        WithTempRoot(root =>
        {
            // 用一个“文件”占住候选路径名，使 Directory.CreateDirectory 必然失败。
            var blocked = Path.Combine(root, "blocked-output");
            File.WriteAllText(blocked, "not-a-directory");
            var fallback = Path.Combine(root, "documents");

            Assert.Equal(fallback, BatchPaths.ResolveOutputRoot(new[] { blocked, fallback }));
        });
    }

    [Fact]
    public void ResolveOutputRoot_AllCandidatesUnwritable_ReturnsLastCandidate()
    {
        WithTempRoot(root =>
        {
            var first = Path.Combine(root, "blocked-1");
            var second = Path.Combine(root, "blocked-2");
            File.WriteAllText(first, "x");
            File.WriteAllText(second, "x");

            Assert.Equal(second, BatchPaths.ResolveOutputRoot(new[] { first, second }));
        });
    }

    [Fact]
    public void IsWritableDirectory_CreatesDirectoryAndRemovesProbe()
    {
        WithTempRoot(root =>
        {
            var target = Path.Combine(root, "writable");

            Assert.True(BatchPaths.IsWritableDirectory(target));
            Assert.True(Directory.Exists(target));
            Assert.Empty(Directory.GetFiles(target));
        });
    }

    [Fact]
    public void CleanupStaleTempDirectories_DeletesOnlyOldLeftovers()
    {
        WithTempRoot(root =>
        {
            var tempRoot = Path.Combine(root, "BarcodeScan");
            Directory.CreateDirectory(tempRoot);
            var stale = Path.Combine(tempRoot, "20260101-090000");
            var fresh = Path.Combine(tempRoot, "20261223-140509");
            Directory.CreateDirectory(stale);
            Directory.CreateDirectory(Path.Combine(stale, "images"));
            File.WriteAllText(Path.Combine(stale, "images", "left.jpg"), "x");
            Directory.CreateDirectory(fresh);
            Directory.SetLastWriteTime(stale, DateTime.Now.AddDays(-7));

            var deleted = BatchPaths.CleanupStaleTempDirectories(TimeSpan.FromHours(1), tempRoot);

            Assert.Equal(1, deleted);
            Assert.False(Directory.Exists(stale));
            Assert.True(Directory.Exists(fresh));
        });
    }

    [Fact]
    public void CleanupStaleTempDirectories_MissingRoot_ReturnsZero()
    {
        WithTempRoot(root =>
        {
            var missing = Path.Combine(root, "no-barcode-scan");

            Assert.Equal(0, BatchPaths.CleanupStaleTempDirectories(TimeSpan.FromHours(1), missing));
        });
    }

    private static void WithTempRoot(Action<string> action)
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-scan-paths-" + Guid.NewGuid().ToString("N"));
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
