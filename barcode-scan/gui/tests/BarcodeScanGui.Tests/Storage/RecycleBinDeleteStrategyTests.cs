using System.Runtime.Versioning;
using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Tests.Storage;

/// <summary>
/// 回收站删除策略契约：回收优先（ALLOWUNDO）、只能永久删除时弹确认（WANTNUKEWARNING 且不带 NOCONFIRMATION）、
/// 非固定盘与 shell 失败都转失败记录，绝不静默直删。
/// </summary>
[SupportedOSPlatform("windows")]
public class RecycleBinDeleteStrategyTests
{
    [Fact]
    public void DeleteFlags_AreRecycleFirstAndKeepNukeWarning()
    {
        // FOF_SILENT 0x0004 | FOF_ALLOWUNDO 0x0040 | FOF_NOERRORUI 0x0400 | FOF_WANTNUKEWARNING 0x4000
        Assert.Equal((ushort)0x4444, RecycleBinDeleteStrategy.DeleteFlags);
        Assert.True((RecycleBinDeleteStrategy.DeleteFlags & 0x0004) == 0x0004, "缺 FOF_SILENT");
        Assert.True((RecycleBinDeleteStrategy.DeleteFlags & 0x0040) == 0x0040, "缺 FOF_ALLOWUNDO");
        Assert.True((RecycleBinDeleteStrategy.DeleteFlags & 0x0400) == 0x0400, "缺 FOF_NOERRORUI");
        Assert.True((RecycleBinDeleteStrategy.DeleteFlags & 0x4000) == 0x4000, "缺 FOF_WANTNUKEWARNING");

        // 必须不带 FOF_NOCONFIRMATION（0x0010），否则无法回收时会静默永久删除。
        Assert.Equal(0, RecycleBinDeleteStrategy.DeleteFlags & 0x0010);
    }

    [Fact]
    public void BuildRequest_ProducesAbsolutePathWithDoubleNulSourceList()
    {
        var request = RecycleBinDeleteStrategy.BuildRequest(@"C:\output\20260101-090000\");

        Assert.Equal(@"C:\output\20260101-090000", request.TargetPath);
        Assert.Equal(@"C:\output\20260101-090000" + "\0\0", request.SourceList);
        Assert.EndsWith("\0\0", request.SourceList, StringComparison.Ordinal);
        Assert.Equal((ushort)0x4444, request.Flags);
    }

    [Fact]
    public void BuildRequest_DoesNotUseLongPathPrefix()
    {
        // SHFileOperation 不接受 \\?\ 前缀：超长路径宁可失败，也不加前缀换取「回收失败→直删」。
        var longRelative = string.Join(@"\", new[] { @"C:\output" }.Concat(Enumerable.Repeat("123456789012345678901234567890", 10)));

        var request = RecycleBinDeleteStrategy.BuildRequest(longRelative);

        Assert.False(request.SourceList.StartsWith(@"\\?\", StringComparison.Ordinal));
        Assert.StartsWith(@"C:\output\", request.SourceList, StringComparison.Ordinal);
        Assert.True(request.SourceList.Length > 260, "示例路径应超过 MAX_PATH");
    }

    [Fact]
    public void ThrowIfOperationFailed_ZeroPassesAndNonZeroThrows()
    {
        RecycleBinDeleteStrategy.ThrowIfOperationFailed(0, @"C:\output\20260101-090000");

        var ex = Assert.Throws<IOException>(
            () => RecycleBinDeleteStrategy.ThrowIfOperationFailed(0x71, @"C:\output\20260101-090000"));
        Assert.Equal(@"移入回收站失败（HRESULT=0x00000071）：C:\output\20260101-090000", ex.Message);
    }

    [Fact]
    public void ThrowIfAborted_TrueThrows()
    {
        RecycleBinDeleteStrategy.ThrowIfAborted(false, @"C:\output\20260101-090000");

        var ex = Assert.Throws<IOException>(
            () => RecycleBinDeleteStrategy.ThrowIfAborted(true, @"C:\output\20260101-090000"));
        Assert.Equal(@"移入回收站被中止：C:\output\20260101-090000", ex.Message);
    }

    [Fact]
    public void ThrowIfVolumeNotFixed_RejectsRemovableAndNetwork()
    {
        RecycleBinDeleteStrategy.ThrowIfVolumeNotFixed(DriveType.Fixed, @"C:\output\20260101-090000");

        foreach (var driveType in new[] { DriveType.Removable, DriveType.Network, DriveType.Unknown })
        {
            var ex = Assert.Throws<IOException>(
                () => RecycleBinDeleteStrategy.ThrowIfVolumeNotFixed(driveType, @"C:\output\20260101-090000"));
            Assert.Equal(
                @"目标不在本地固定盘（" + driveType.ToString() + @"），跳过删除以保留数据：C:\output\20260101-090000",
                ex.Message);
        }
    }

    [Fact]
    public void DeleteDirectoryToRecycleBin_NonFixedVolume_SkipsShellCall()
    {
        WithTempDirectory(directory =>
        {
            var shellCalls = 0;
            var strategy = new RecycleBinDeleteStrategy(
                _ => DriveType.Removable,
                _ =>
                {
                    shellCalls++;
                    return 0;
                });

            var ex = Assert.Throws<IOException>(() => strategy.DeleteDirectoryToRecycleBin(directory));

            Assert.Contains("本地固定盘（Removable）", ex.Message, StringComparison.Ordinal);
            Assert.Equal(0, shellCalls);
            Assert.True(Directory.Exists(directory));
        });
    }

    [Fact]
    public void Cleaner_NonFixedVolume_IsRecordedAsFailureAndKept()
    {
        WithTempDirectory(directory =>
        {
            var root = Path.GetDirectoryName(directory)!;
            var strategy = new RecycleBinDeleteStrategy(_ => DriveType.Removable, _ => 0);
            var plan = new RetentionPlan(Array.Empty<string>(), new[] { directory }, 0, root);

            var result = new RetentionCleaner(strategy).Execute(plan);

            Assert.Equal(0, result.DeletedBatches);
            var failure = Assert.Single(result.Failures);
            Assert.Equal(directory, failure.Path);
            Assert.Contains("本地固定盘", failure.Reason, StringComparison.Ordinal);
            Assert.Equal(new[] { directory }, result.FailedRecords);
            Assert.True(Directory.Exists(directory));
        });
    }

    [Fact]
    public void Cleaner_ShellFailure_IsRecordedAsFailureAndKept()
    {
        WithTempDirectory(directory =>
        {
            var root = Path.GetDirectoryName(directory)!;
            var strategy = new RecycleBinDeleteStrategy(_ => DriveType.Fixed, _ => 0x71);
            var plan = new RetentionPlan(Array.Empty<string>(), new[] { directory }, 0, root);

            var result = new RetentionCleaner(strategy).Execute(plan);

            Assert.Equal(0, result.DeletedBatches);
            var failure = Assert.Single(result.Failures);
            Assert.Equal(directory, failure.Path);
            Assert.Contains("HRESULT=0x00000071", failure.Reason, StringComparison.Ordinal);
            Assert.True(Directory.Exists(directory));
        });
    }

    [Fact]
    public void Cleaner_ShellSuccess_DeletesThroughRequest()
    {
        WithTempDirectory(directory =>
        {
            var root = Path.GetDirectoryName(directory)!;
            var requests = new List<ShellDeleteRequest>();
            var strategy = new RecycleBinDeleteStrategy(
                _ => DriveType.Fixed,
                request =>
                {
                    requests.Add(request);
                    Directory.Delete(request.TargetPath, recursive: true);
                    return 0;
                });

            var result = new RetentionCleaner(strategy, root)
                .Execute(new RetentionPlan(Array.Empty<string>(), new[] { directory }, 0));

            Assert.Equal(1, result.DeletedBatches);
            Assert.Empty(result.Failures);
            var request = Assert.Single(requests);
            Assert.Equal(directory, request.TargetPath);
            Assert.Equal(directory + "\0\0", request.SourceList);
            Assert.Equal((ushort)0x4444, request.Flags);
            Assert.False(Directory.Exists(directory));
        });
    }

    private static void WithTempDirectory(Action<string> action)
    {
        var parent = Path.Combine(Path.GetTempPath(), "barcode-recycle-" + Guid.NewGuid().ToString("N"));
        var directory = Path.Combine(parent, "20260101-090000");
        Directory.CreateDirectory(directory);
        try
        {
            action(directory);
        }
        finally
        {
            if (Directory.Exists(parent))
            {
                Directory.Delete(parent, recursive: true);
            }
        }
    }
}
