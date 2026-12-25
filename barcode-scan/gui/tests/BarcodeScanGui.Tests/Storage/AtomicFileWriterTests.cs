using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Tests.Storage;

public class AtomicFileWriterTests
{
    [Fact]
    public void Write_OverwritesExistingFileAndLeavesNoCacheTemporary()
    {
        WithTempDirectory(root =>
        {
            var target = Path.Combine(root, "扫码结果-20261225-100000.xlsx");
            File.WriteAllText(target, "old");
            string? temporary = null;

            AtomicFileWriter.Write(target, path =>
            {
                temporary = path;
                File.WriteAllText(path, "new");
            });

            Assert.Equal("new", File.ReadAllText(target));
            Assert.NotNull(temporary);
            Assert.StartsWith(CachePaths.EnsureRoot(), temporary!);
            Assert.EndsWith(".xlsx", temporary!);
            Assert.False(File.Exists(temporary));
            Assert.Empty(Directory.GetFiles(CachePaths.EnsureRoot(), "*.tmp-*"));
        });
    }

    [Fact]
    public void Write_MoveThrowsIOException_FallsBackToSameVolumeSiblingKeepingTargetIntact()
    {
        WithTempDirectory(root =>
        {
            var target = Path.Combine(root, "扫码结果-20261225-100000.xlsx");
            File.WriteAllText(target, "old");
            string? temporary = null;
            var moveCalls = 0;

            // 注入「第一次 Move 抛 IOException」模拟跨卷失败：随后回退到同盘复制 + 改名。
            AtomicFileWriter.MoveOverride = (source, destination, overwrite) =>
            {
                if (moveCalls++ == 0)
                {
                    throw new IOException("模拟跨卷：缓存与目标不在同一分区");
                }

                File.Move(source, destination, overwrite);
            };

            try
            {
                AtomicFileWriter.Write(target, path =>
                {
                    temporary = path;
                    File.WriteAllText(path, "new");
                });

                Assert.Equal("new", File.ReadAllText(target));
                Assert.Equal(2, moveCalls); // 第一次 Move 抛异常走回退，第二次（sibling → target）成功替换
                Assert.Empty(Directory.GetFiles(root, "*.tmp-*")); // 同盘回退的 sibling 已清理，目标目录无残留
            }
            finally
            {
                AtomicFileWriter.MoveOverride = null;
            }
        });
    }

    [Fact]
    public void Write_WriterThrows_DeletesTemporaryAndRethrows()
    {
        WithTempDirectory(root =>
        {
            var target = Path.Combine(root, "对比结果-20261225-100000.xlsx");
            string? temporary = null;

            var error = Record.Exception(() => AtomicFileWriter.Write(target, path =>
            {
                temporary = path;
                File.WriteAllText(path, "half");
                throw new InvalidOperationException("模拟写入失败");
            }));

            Assert.IsType<InvalidOperationException>(error);
            Assert.Equal("模拟写入失败", error!.Message);
            Assert.NotNull(temporary);
            Assert.False(File.Exists(temporary));
            Assert.False(File.Exists(target));
            Assert.Empty(Directory.GetFiles(CachePaths.EnsureRoot(), "*.tmp-*"));
        });
    }

    [Fact]
    public void Write_TargetNotWritable_ThrowsAndLeavesNoTemporary()
    {
        WithTempDirectory(root =>
        {
            var target = Path.Combine(root, "扫码结果-20261225-100000.xlsx");
            File.WriteAllText(target, "old");
            File.SetAttributes(target, FileAttributes.ReadOnly);
            string? temporary = null;

            try
            {
                var error = Record.Exception(() => AtomicFileWriter.Write(target, path =>
                {
                    temporary = path;
                    File.WriteAllText(path, "new");
                }));

                Assert.True(
                    error is IOException or UnauthorizedAccessException,
                    error?.GetType().Name ?? "没有抛出异常");
                Assert.NotNull(temporary);
                Assert.False(File.Exists(temporary));
                Assert.Equal("old", File.ReadAllText(target));
                Assert.Empty(Directory.GetFiles(CachePaths.EnsureRoot(), "*.tmp-*"));
            }
            finally
            {
                File.SetAttributes(target, FileAttributes.Normal);
            }
        });
    }

    [Fact]
    public void CreateTempFilePath_AcceptsExtensionWithOrWithoutDot()
    {
        var withDot = CachePaths.CreateTempFilePath(".xlsx");
        var withoutDot = CachePaths.CreateTempFilePath("xlsx");
        var withoutExtension = CachePaths.CreateTempFilePath(string.Empty);

        Assert.StartsWith(CachePaths.EnsureRoot(), withDot);
        Assert.Matches(@"tmp-[0-9a-f]{32}\.xlsx$", withDot);
        Assert.Matches(@"tmp-[0-9a-f]{32}\.xlsx$", withoutDot);
        Assert.Matches(@"tmp-[0-9a-f]{32}$", withoutExtension);
        Assert.False(File.Exists(withDot));
        Assert.False(File.Exists(withoutDot));
        Assert.False(File.Exists(withoutExtension));
    }

    private static void WithTempDirectory(Action<string> action)
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-atomic-" + Guid.NewGuid().ToString("N"));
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
