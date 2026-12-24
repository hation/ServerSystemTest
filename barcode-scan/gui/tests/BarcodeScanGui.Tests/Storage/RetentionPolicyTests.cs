using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Tests.Storage;

public class RetentionPolicyTests
{
    private static readonly DateTime Now = new(2026, 12, 24, 12, 0, 0, DateTimeKind.Local);

    [Fact]
    public void Plan_ImageDaysBoundary_DeletesOnlyBeyondThreshold()
    {
        var batches = new[] { Batch(29), Batch(30), Batch(31) };

        var plan = RetentionPolicy.Plan(batches, Now, 30, 0, null);

        Assert.Equal(new[] { @"C:\output\20261123-120000\images" }, plan.ImagesToClear);
        Assert.Empty(plan.BatchesToDelete);
        Assert.Equal(0, plan.ProtectedCount);
    }

    [Fact]
    public void Plan_BatchDaysBoundary_DeletesOnlyBeyondThreshold()
    {
        var batches = new[] { Batch(89), Batch(90), Batch(91) };

        var plan = RetentionPolicy.Plan(batches, Now, 0, 90, null);

        Assert.Equal(new[] { batches[2].Path }, plan.BatchesToDelete);
        Assert.Empty(plan.ImagesToClear);
        Assert.Equal(0, plan.ProtectedCount);
    }

    [Fact]
    public void Plan_ZeroDays_DisablesBothRules()
    {
        var batches = new[] { Batch(400) };

        var plan = RetentionPolicy.Plan(batches, Now, 0, 0, null);

        Assert.Empty(plan.ImagesToClear);
        Assert.Empty(plan.BatchesToDelete);
        Assert.Equal(0, plan.ProtectedCount);
    }

    [Fact]
    public void Plan_TodayAndCurrentBatch_AreProtected()
    {
        var today = new BatchFolder(@"C:\output\20261224-100000", new DateTime(2026, 12, 24, 10, 0, 0, DateTimeKind.Local));
        var current = new BatchFolder(@"C:\output\20261123-120000", Now.AddDays(-31));
        var other = new BatchFolder(@"C:\output\20261120-120000", Now.AddDays(-34));

        // 当前批次路径大小写不同也应命中保护。
        var plan = RetentionPolicy.Plan(new[] { today, current, other }, Now, 30, 0, @"C:\OUTPUT\20261123-120000");

        Assert.Equal(new[] { @"C:\output\20261120-120000\images" }, plan.ImagesToClear);
        Assert.Empty(plan.BatchesToDelete);
        Assert.Equal(2, plan.ProtectedCount);
    }

    [Fact]
    public void Plan_BatchDeletion_TakesPrecedenceOverImages()
    {
        var batch = Batch(120);

        var plan = RetentionPolicy.Plan(new[] { batch }, Now, 30, 90, null);

        Assert.Equal(new[] { batch.Path }, plan.BatchesToDelete);
        Assert.Empty(plan.ImagesToClear);
    }

    [Fact]
    public void Plan_OrdersNestedPlansByAge_OldestFirst()
    {
        var newer = Batch(40);
        var older = Batch(60);

        var plan = RetentionPolicy.Plan(new[] { newer, older }, Now, 30, 0, null);

        Assert.Equal(
            new[] { Path.Combine(older.Path, "images"), Path.Combine(newer.Path, "images") },
            plan.ImagesToClear);
    }

    [Fact]
    public void FromDirectory_ParsesTimestampName()
    {
        WithTempRoot(root =>
        {
            var stamped = Path.Combine(root, "20261223-140509-2");
            Directory.CreateDirectory(stamped);

            var folder = BatchFolder.FromDirectory(stamped);

            Assert.Equal(stamped, folder.Path);
            Assert.Equal(new DateTime(2026, 12, 23, 14, 5, 9), folder.CreatedAt);
        });
    }

    [Fact]
    public void FromDirectory_UnparsableName_FallsBackToLastWriteTime()
    {
        WithTempRoot(root =>
        {
            var fallback = Path.Combine(root, "manual-batch");
            Directory.CreateDirectory(fallback);
            var stamp = new DateTime(2026, 12, 20, 9, 30, 0, DateTimeKind.Local);
            Directory.SetLastWriteTime(fallback, stamp);

            var folder = BatchFolder.FromDirectory(fallback);

            Assert.True(
                (folder.CreatedAt - stamp).Duration() < TimeSpan.FromSeconds(1),
                "CreatedAt=" + folder.CreatedAt.ToString("O"));
        });
    }

    [Fact]
    public void Plan_SkipsDirectoriesWhoseNamesAreNotBatchStamps()
    {
        var old = Now.AddDays(-400);
        var manual = new BatchFolder(@"C:\output\临时资料", old);
        var nearMiss = new BatchFolder(@"C:\output\20261223-140509xyz", old);
        var noStamp = new BatchFolder(@"C:\output\manual-batch", old);
        var valid = new BatchFolder(@"C:\output\20261223-140509-2", old);

        var plan = RetentionPolicy.Plan(new[] { manual, nearMiss, noStamp, valid }, Now, 30, 90, null, @"C:\output");

        // 只有名字是批次时间戳（可带 -N 后缀）的目录才进清单。
        Assert.Equal(new[] { valid.Path }, plan.BatchesToDelete);
        Assert.Empty(plan.ImagesToClear);
        Assert.Equal(0, plan.ProtectedCount);
        Assert.Equal(@"C:\output", plan.OutputRoot);
    }

    [Fact]
    public void Plan_SkipsPathsThatAreNotFullyQualified()
    {
        var relative = new BatchFolder(@"20261223-140509", Now.AddDays(-400));
        var absolute = new BatchFolder(@"C:\output\20261223-140509", Now.AddDays(-400));

        var plan = RetentionPolicy.Plan(new[] { relative, absolute }, Now, 0, 90, null);

        Assert.Equal(new[] { absolute.Path }, plan.BatchesToDelete);
    }

    [Fact]
    public void IsBatchDirectoryName_AcceptsStampAndRejectsOthers()
    {
        Assert.True(RetentionPolicy.IsBatchDirectoryName("20261224-102657"));
        Assert.True(RetentionPolicy.IsBatchDirectoryName("20261224-102657-2"));
        Assert.False(RetentionPolicy.IsBatchDirectoryName("20261224-102657xyz"));
        Assert.False(RetentionPolicy.IsBatchDirectoryName("20261224-102657-"));
        Assert.False(RetentionPolicy.IsBatchDirectoryName("20261324-102657"));
        Assert.False(RetentionPolicy.IsBatchDirectoryName("临时资料"));
        Assert.False(RetentionPolicy.IsBatchDirectoryName(null));
    }

    [Fact]
    public void Plan_CurrentBatchPathWithRelativeForm_IsStillProtected()
    {
        WithTempRoot(root =>
        {
            var name = "20261123-120000";
            var batch = Path.Combine(root, name);
            Directory.CreateDirectory(batch);
            var relative = Path.GetRelativePath(Directory.GetCurrentDirectory(), batch);

            var plan = RetentionPolicy.Plan(
                new[] { new BatchFolder(batch, Now.AddDays(-31)) },
                Now,
                30,
                0,
                relative);

            Assert.Empty(plan.ImagesToClear);
            Assert.Empty(plan.BatchesToDelete);
            Assert.Equal(1, plan.ProtectedCount);
        });
    }

    [Fact]
    public void Plan_CurrentBatchPathWithSingleTrailingSlash_IsStillProtected()
    {
        var batch = new BatchFolder(@"C:\output\20261123-120000", Now.AddDays(-31));

        var plan = RetentionPolicy.Plan(new[] { batch }, Now, 30, 30, @"C:\output\20261123-120000\");

        Assert.Empty(plan.ImagesToClear);
        Assert.Empty(plan.BatchesToDelete);
        Assert.Equal(1, plan.ProtectedCount);
    }

    [Fact]
    public void Plan_DerivesSingleParentRoot_WhenOutputRootNotProvided()
    {
        var plan = RetentionPolicy.Plan(new[] { Batch(120), Batch(400) }, Now, 30, 90, null);

        Assert.Equal(@"C:\output", plan.OutputRoot);
    }

    [Fact]
    public void Plan_LeavesRootEmpty_WhenBatchesSpanMultipleRoots()
    {
        var first = new BatchFolder(@"C:\output\20260101-090000", Now.AddDays(-400));
        var second = new BatchFolder(@"D:\other\20260101-090000", Now.AddDays(-400));

        var plan = RetentionPolicy.Plan(new[] { first, second }, Now, 0, 0, null);

        Assert.Null(plan.OutputRoot);
    }

    private static BatchFolder Batch(int daysAgo)
    {
        var created = Now.AddDays(-daysAgo);
        return new BatchFolder(
            Path.Combine(@"C:\output", BatchPaths.BatchDirectoryName(created, 1)),
            created);
    }

    private static void WithTempRoot(Action<string> action)
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-scan-retention-" + Guid.NewGuid().ToString("N"));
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
