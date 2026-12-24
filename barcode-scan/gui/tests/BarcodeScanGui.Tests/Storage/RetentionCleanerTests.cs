using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Tests.Storage;

public class RetentionCleanerTests
{
    [Fact]
    public void Execute_DeletesPlannedPathsThroughStrategy_InOrder()
    {
        WithTempRoot(root =>
        {
            var batchToDelete = Path.Combine(root, "20260101-090000");
            var imagesToClear = Path.Combine(root, "20261101-090000", BatchPaths.ImagesFolderName);
            var missing = Path.Combine(root, "20250101-090000");
            Directory.CreateDirectory(batchToDelete);
            Directory.CreateDirectory(imagesToClear);

            var strategy = new RecordingDeleteStrategy();
            var plan = new RetentionPlan(
                new[] { imagesToClear, Path.Combine(missing, BatchPaths.ImagesFolderName) },
                new[] { batchToDelete, missing },
                0);

            var result = new RetentionCleaner(strategy).Execute(plan);

            Assert.Equal(1, result.DeletedImages);
            Assert.Equal(1, result.DeletedBatches);
            Assert.Empty(result.Failures);
            Assert.Empty(result.FailedRecords);
            Assert.Equal(new[] { batchToDelete, imagesToClear }, strategy.Calls);
            Assert.False(Directory.Exists(batchToDelete));
            Assert.False(Directory.Exists(imagesToClear));
        });
    }

    [Fact]
    public void Execute_SecondRun_IsIdempotent()
    {
        WithTempRoot(root =>
        {
            var batchToDelete = Path.Combine(root, "20260101-090000");
            var imagesToClear = Path.Combine(root, "20261101-090000", BatchPaths.ImagesFolderName);
            Directory.CreateDirectory(batchToDelete);
            Directory.CreateDirectory(imagesToClear);

            var strategy = new RecordingDeleteStrategy();
            var cleaner = new RetentionCleaner(strategy);
            var plan = new RetentionPlan(new[] { imagesToClear }, new[] { batchToDelete }, 0);

            var first = cleaner.Execute(plan);
            var second = cleaner.Execute(plan);

            Assert.Equal(1, first.DeletedImages);
            Assert.Equal(1, first.DeletedBatches);
            Assert.Equal(0, second.DeletedImages);
            Assert.Equal(0, second.DeletedBatches);
            Assert.Empty(second.Failures);
            Assert.Equal(2, strategy.Calls.Count);
        });
    }

    [Fact]
    public void Execute_SingleFailure_IsRecordedWithoutInterruptingOthers()
    {
        WithTempRoot(root =>
        {
            var failingBatch = Path.Combine(root, "20260101-000000");
            var okImages = Path.Combine(root, "20261101-000000", BatchPaths.ImagesFolderName);
            Directory.CreateDirectory(failingBatch);
            Directory.CreateDirectory(okImages);

            var strategy = new RecordingDeleteStrategy();
            strategy.FailPaths.Add(failingBatch);

            var plan = new RetentionPlan(new[] { okImages }, new[] { failingBatch }, 0);
            var result = new RetentionCleaner(strategy).Execute(plan);

            Assert.Equal(0, result.DeletedBatches);
            Assert.Equal(1, result.DeletedImages);
            var failure = Assert.Single(result.Failures);
            Assert.Equal(failingBatch, failure.Path);
            Assert.Equal("模拟回收站删除失败", failure.Reason);
            Assert.Equal(new[] { failingBatch }, result.FailedRecords);
            Assert.True(Directory.Exists(failingBatch));
        });
    }

    private sealed class RecordingDeleteStrategy : IDeleteStrategy
    {
        public List<string> Calls { get; } = new();

        public HashSet<string> FailPaths { get; } = new(StringComparer.OrdinalIgnoreCase);

        public void DeleteDirectoryToRecycleBin(string path)
        {
            Calls.Add(path);
            if (FailPaths.Contains(path))
            {
                throw new IOException("模拟回收站删除失败");
            }

            // 模拟「移入回收站」：真实删掉目录，用于验证第二次执行为空。
            Directory.Delete(path, recursive: true);
        }
    }

    private static void WithTempRoot(Action<string> action)
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-cleaner-" + Guid.NewGuid().ToString("N"));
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
