using System;
using System.IO;
using BarcodeScanGui.Core.Presentation;
using BarcodeScanGui.Core.Storage;
using Xunit;

namespace BarcodeScanGui.Tests.Presentation;

/// <summary>概览页「设置 + 清理」的可测逻辑（Task 6 / Task 7）：天数选项、文案、偏好映射与清理计划。</summary>
public class ScanUiLogicCleanupTests
{
    [Fact]
    public void RetentionDaysOptions_Are7And14And30And60And180()
    {
        Assert.Equal(new[] { 7, 14, 30, 60, 180 }, ScanUiLogic.RetentionDaysOptions);
    }

    [Theory]
    [InlineData(3, "将清理 3 份记录（整批目录）")]
    [InlineData(1, "将清理 1 份记录（整批目录）")]
    [InlineData(0, "将清理 0 份记录（整批目录）")]
    [InlineData(-2, "将清理 0 份记录（整批目录）")]
    public void CleanupDescription_UsesRecordCountInChinese(int count, string expected)
    {
        Assert.Equal(expected, ScanUiLogic.CleanupDescription(count));
    }

    [Theory]
    [InlineData("30", 5, 30)]
    [InlineData(" 30 ", 5, 30)]
    [InlineData("0", 5, 0)]
    [InlineData("3650", 5, 3650)]
    [InlineData("9999", 5, 3650)]
    [InlineData("-5", 30, 0)]
    [InlineData("-9999", 30, 0)]
    [InlineData("abc", 30, 30)]
    [InlineData("30天", 30, 30)]
    [InlineData("", 30, 30)]
    [InlineData("   ", 30, 30)]
    [InlineData(null, 30, 30)]
    public void ParseDays_ParsesAndNormalizesWithFallback(string? text, int fallback, int expected)
    {
        Assert.Equal(expected, ScanUiLogic.ParseDays(text, fallback));
    }

    [Fact]
    public void ParseDays_NormalizesFallbackToo()
    {
        Assert.Equal(0, ScanUiLogic.ParseDays("abc", -5));
        Assert.Equal(3650, ScanUiLogic.ParseDays("abc", 9999));
    }

    [Theory]
    [InlineData("", 30, null)]
    [InlineData("   ", 30, null)]
    [InlineData(null, 30, null)]
    [InlineData(" 14 ", 30, "14")]
    [InlineData("abc", 30, "30")]
    [InlineData("-5", 30, "0")]
    [InlineData("9999", 30, "3650")]
    public void NormalizeDaysText_ReturnsNullForBlankAndNormalizesOthers(string? text, int fallback, string? expected)
    {
        // 空输入视为「还在输入」：不回填（null），避免打断键入或把空值保存成 0。
        Assert.Equal(expected, ScanUiLogic.NormalizeDaysText(text, fallback));
    }

    [Theory]
    [InlineData(0, 0)]
    [InlineData(6000, 1)]
    [InlineData(4000, 2)]
    [InlineData(3000, 3)]
    [InlineData(1234, 0)]
    [InlineData(-5, 0)]
    public void QualityIndexOf_MapsEdgeToProfileIndex(int edge, int expected)
    {
        Assert.Equal(expected, ScanUiLogic.QualityIndexOf(edge));
        Assert.Equal(ScanUiLogic.QualityProfiles[expected].MaxEdge, ScanUiLogic.NormalizeMaxEdge(edge));
    }

    [Fact]
    public void ToControls_NormalizesPreferencesBeforeFillingControls()
    {
        var controls = ScanUiLogic.ToControls(new AppPreferences(-1, 9999, false, 6000, false, false));

        Assert.Equal("0", controls.ImageDaysText);
        Assert.Equal("3650", controls.BatchDaysText);
        Assert.False(controls.AutoCleanupEnabled);
        Assert.Equal(6000, controls.MaxEdge);
        Assert.Equal(1, controls.QualityIndex);
        Assert.False(controls.SaveOriginals);
        Assert.False(controls.AutoExport);
    }

    [Fact]
    public void ToControls_DefaultPreferencesFillOriginalQualityAndDefaults()
    {
        var controls = ScanUiLogic.ToControls(AppPreferences.Default);

        Assert.Equal("30", controls.ImageDaysText);
        Assert.Equal("90", controls.BatchDaysText);
        Assert.True(controls.AutoCleanupEnabled);
        Assert.Equal(0, controls.MaxEdge);
        Assert.Equal(0, controls.QualityIndex);
        Assert.True(controls.SaveOriginals);
        Assert.True(controls.AutoExport);
    }

    [Fact]
    public void FromControls_UsesFallbackForInvalidTextAndNormalizesEdge()
    {
        var preferences = ScanUiLogic.FromControls(" abc ", "-5", true, 5000, true, true);

        Assert.Equal(new AppPreferences(30, 0, true, 0, true, true), preferences);
    }

    [Fact]
    public void FromControls_ReadsValidValues()
    {
        var preferences = ScanUiLogic.FromControls(" 14 ", "180", false, 3000, false, false, AppPreferences.Default);

        Assert.Equal(new AppPreferences(14, 180, false, 3000, false, false), preferences);
    }

    [Fact]
    public void FromControls_RoundTripsThroughToControls()
    {
        var original = new AppPreferences(7, 60, false, 4000, false, true);

        var controls = ScanUiLogic.ToControls(original);
        var restored = ScanUiLogic.FromControls(
            controls.ImageDaysText,
            controls.BatchDaysText,
            controls.AutoCleanupEnabled,
            controls.MaxEdge,
            controls.SaveOriginals,
            controls.AutoExport);

        Assert.Equal(original, restored);
    }

    [Fact]
    public void DescribeLastCleanup_ShowsTimeCountAndFailures()
    {
        var at = new DateTime(2026, 12, 24, 10, 32, 0);

        Assert.Equal(
            "上次清理：2026-12-24 10:32 · 移入回收站 3 份记录",
            ScanUiLogic.DescribeLastCleanup(at, 3, 0));
        Assert.Equal(
            "上次清理：2026-12-24 10:32 · 移入回收站 3 份记录（2 份失败）",
            ScanUiLogic.DescribeLastCleanup(at, 3, 2));
        Assert.Equal(
            "上次清理：2026-12-24 10:32 · 移入回收站 0 份记录",
            ScanUiLogic.DescribeLastCleanup(at, -1, -1));
    }

    [Fact]
    public void PlanCleanup_ProtectsTodayAndCurrentBatchAndCountsWholeBatchDirectories()
    {
        var now = new DateTime(2026, 12, 24, 10, 0, 0);
        var today = Batch(@"C:\output\20261224-090000", new DateTime(2026, 12, 24, 9, 0, 0));
        var recent = Batch(@"C:\output\20261220-090000", new DateTime(2026, 12, 20, 9, 0, 0));
        var older = Batch(@"C:\output\20261210-090000", new DateTime(2026, 12, 10, 9, 0, 0));
        var current = Batch(@"C:\output\20261001-090000", new DateTime(2026, 10, 1, 9, 0, 0));

        var plan = ScanUiLogic.PlanCleanup(new[] { today, recent, older, current }, now, 7, current.Path);

        // 一个批次目录算一份记录：整批删除覆盖图片清理，所以只在整批清单里出现。
        Assert.Equal(1, ScanUiLogic.CountCleanupRecords(plan));
        Assert.Equal(new[] { older.Path }, plan.BatchesToDelete);
        Assert.Empty(plan.ImagesToClear);
        Assert.Equal(2, plan.ProtectedCount);
        Assert.DoesNotContain(today.Path, plan.BatchesToDelete);
        Assert.DoesNotContain(current.Path, plan.BatchesToDelete);
    }

    [Fact]
    public void PlanCleanup_DaysLargerThanAllAgesKeepsNothing()
    {
        var now = new DateTime(2026, 12, 24, 10, 0, 0);
        var batches = new[]
        {
            Batch(@"C:\output\20261223-090000", new DateTime(2026, 12, 23, 9, 0, 0)),
            Batch(@"C:\output\20261220-090000", new DateTime(2026, 12, 20, 9, 0, 0)),
        };

        var plan = ScanUiLogic.PlanCleanup(batches, now, 180, currentBatchPath: null);

        Assert.Equal(0, ScanUiLogic.CountCleanupRecords(plan));
    }

    [Fact]
    public void PlanCleanup_NegativeDaysCleansNothing()
    {
        var now = new DateTime(2026, 12, 24, 10, 0, 0);
        var old = Batch(@"C:\output\20260101-090000", new DateTime(2026, 1, 1, 9, 0, 0));

        var plan = ScanUiLogic.PlanCleanup(new[] { old }, now, -5, currentBatchPath: null);

        Assert.Equal(0, ScanUiLogic.CountCleanupRecords(plan));
    }

    [Theory]
    [InlineData(3, 3, 0, "计划 3 份记录，实际清理 3 份")]
    [InlineData(3, 2, 1, "计划 3 份记录，实际清理 2 份（1 份失败）")]
    [InlineData(3, 1, 0, "计划 3 份记录，实际清理 1 份（2 份已不存在）")]
    [InlineData(-1, -1, -1, "计划 0 份记录，实际清理 0 份")]
    public void DescribeCleanupOutcome_ShowsPlannedAndActual(int planned, int deleted, int failed, string expected)
    {
        // 计划与实际不一致时必须写明，避免「提示清理成功但其实没删干净」。
        Assert.Equal(expected, ScanUiLogic.DescribeCleanupOutcome(planned, deleted, failed));
    }

    [Fact]
    public void CountExistingCleanupRecords_SkipsDirectoriesThatNoLongerExist()
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-cleanup-" + Guid.NewGuid().ToString("N"));
        var existingBatch = Path.Combine(root, "20261210-090000");
        var existingImages = Path.Combine(root, "20261211-090000", BatchPaths.ImagesFolderName);
        var missingImages = Path.Combine(root, "20261212-090000", BatchPaths.ImagesFolderName);
        var missingBatch = Path.Combine(root, "20261213-090000");

        try
        {
            Directory.CreateDirectory(existingBatch);
            Directory.CreateDirectory(existingImages);

            var plan = new RetentionPlan(
                new[] { existingImages, missingImages },
                new[] { existingBatch, missingBatch },
                1);

            Assert.Equal(4, ScanUiLogic.CountCleanupRecords(plan));
            Assert.Equal(2, ScanUiLogic.CountExistingCleanupRecords(plan));
        }
        finally
        {
            if (Directory.Exists(root))
            {
                Directory.Delete(root, recursive: true);
            }
        }
    }

    private static BatchFolder Batch(string path, DateTime createdAt) => new(path, createdAt);
}
