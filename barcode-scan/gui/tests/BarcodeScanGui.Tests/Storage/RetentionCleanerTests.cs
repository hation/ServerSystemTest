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

            var result = new RetentionCleaner(strategy, root).Execute(plan);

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
            var cleaner = new RetentionCleaner(strategy, root);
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
            var result = new RetentionCleaner(strategy, root).Execute(plan);

            Assert.Equal(0, result.DeletedBatches);
            Assert.Equal(1, result.DeletedImages);
            var failure = Assert.Single(result.Failures);
            Assert.Equal(failingBatch, failure.Path);
            Assert.Equal("模拟回收站删除失败", failure.Reason);
            Assert.Equal(new[] { failingBatch }, result.FailedRecords);
            Assert.True(Directory.Exists(failingBatch));
        });
    }

    [Fact]
    public void Execute_UsesPlanOutputRoot_WhenCleanerHasNone()
    {
        WithTempRoot(root =>
        {
            var batchToDelete = Path.Combine(root, "20260101-090000");
            Directory.CreateDirectory(batchToDelete);

            var strategy = new RecordingDeleteStrategy();
            var plan = new RetentionPlan(Array.Empty<string>(), new[] { batchToDelete }, 0, root);

            var result = new RetentionCleaner(strategy).Execute(plan);

            Assert.Equal(1, result.DeletedBatches);
            Assert.Empty(result.Failures);
            Assert.Equal(new[] { batchToDelete }, strategy.Calls);
        });
    }

    [Fact]
    public void Execute_TargetEqualToOutputRoot_IsRejected()
    {
        WithTempRoot(root =>
        {
            var strategy = new RecordingDeleteStrategy();
            var plan = new RetentionPlan(Array.Empty<string>(), new[] { root }, 0);

            var result = new RetentionCleaner(strategy, root).Execute(plan);

            Assert.Equal(0, result.DeletedBatches);
            Assert.Empty(strategy.Calls);
            var failure = Assert.Single(result.Failures);
            Assert.Equal(root, failure.Path);
            Assert.Equal("目标是输出根目录自身，跳过删除。", failure.Reason);
            Assert.True(Directory.Exists(root));
        });
    }

    [Fact]
    public void Execute_TargetOutsideOutputRoot_IsRejected()
    {
        WithTempRoot(root =>
        {
            var outside = Path.Combine(root, "..", "barcode-cleaner-outside-" + Guid.NewGuid().ToString("N"), "20260101-090000");
            Directory.CreateDirectory(outside);

            try
            {
                var strategy = new RecordingDeleteStrategy();
                var plan = new RetentionPlan(Array.Empty<string>(), new[] { outside }, 0);

                var result = new RetentionCleaner(strategy, root).Execute(plan);

                Assert.Equal(0, result.DeletedBatches);
                Assert.Empty(strategy.Calls);
                var failure = Assert.Single(result.Failures);
                Assert.Equal(outside, failure.Path);
                Assert.Equal("目标不在输出根目录之下，跳过删除。", failure.Reason);
                Assert.True(Directory.Exists(outside));
            }
            finally
            {
                Directory.Delete(Path.GetDirectoryName(outside)!, recursive: true);
            }
        });
    }

    [Fact]
    public void Execute_WithoutAnyOutputRoot_FailsClosed()
    {
        WithTempRoot(root =>
        {
            var batchToDelete = Path.Combine(root, "20260101-090000");
            Directory.CreateDirectory(batchToDelete);

            var strategy = new RecordingDeleteStrategy();
            var plan = new RetentionPlan(Array.Empty<string>(), new[] { batchToDelete }, 0);

            var result = new RetentionCleaner(strategy).Execute(plan);

            Assert.Equal(0, result.DeletedBatches);
            Assert.Empty(strategy.Calls);
            var failure = Assert.Single(result.Failures);
            Assert.Equal("缺少输出根目录，无法校验目标位置，跳过删除。", failure.Reason);
            Assert.True(Directory.Exists(batchToDelete));
        });
    }

    [Fact]
    public void TryResolveTarget_NormalizesTrailingSeparatorAndCase()
    {
        Assert.True(
            RetentionCleaner.TryResolveTarget(@"C:\output\20260101-090000\", @"c:\output\", out var target, out _));
        Assert.Equal(@"C:\output\20260101-090000", target);

        Assert.True(
            RetentionCleaner.TryResolveTarget(@"C:\output\20260101-090000\images", @"C:\output", out target, out _));
        Assert.Equal(@"C:\output\20260101-090000\images", target);
    }

    [Fact]
    public void TryResolveTarget_RejectsRelativePathAndMissingRoot()
    {
        var foreignRoot = Path.Combine(Path.GetTempPath(), "barcode-cleaner-root-" + Guid.NewGuid().ToString("N"));

        // 相对路径按当前目录解析后落在给定根之外：拒删。
        Assert.False(
            RetentionCleaner.TryResolveTarget(@"output\20260101-090000", foreignRoot, out var target, out var reason));
        Assert.Equal(string.Empty, target);
        Assert.Equal("目标不在输出根目录之下，跳过删除。", reason);

        // 完全没有输出根时 fail-closed（宁可不清，也不删位置未校验的目录）。
        Assert.False(
            RetentionCleaner.TryResolveTarget(@"C:\output\20260101-090000", null, out target, out reason));
        Assert.Equal(string.Empty, target);
        Assert.Equal("缺少输出根目录，无法校验目标位置，跳过删除。", reason);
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
