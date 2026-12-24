using System;
using System.Collections.Generic;
using System.IO;
using BarcodeScanGui.Core.Diagnostics;
using BarcodeScanGui.Core.Scanning;
using Xunit;

namespace BarcodeScanGui.Tests.Diagnostics;

/// <summary>解码诊断日志：行格式、7 天滚动规则、路径拼接与「写盘失败不抛只计数」。</summary>
public class DecodeLogTests
{
    [Fact]
    public void Format_ContainsEveryFieldInOneLine()
    {
        var entry = Entry(
            timestamp: new DateTime(2026, 12, 24, 10, 26, 57),
            stages: new[]
            {
                new DecodeStage("half", 2016, 1512, 2, 210),
                new DecodeStage("full", 4032, 3024, 0, 480),
            },
            tiles: 0,
            elapsedMs: 812,
            hits: 2);

        var line = DecodeLog.Format(entry);

        Assert.Equal(
            "[2026-12-24 10:26:57] batch=20261224-102657 file=IMG_0001.jpg src=4032x3024 decode=4032x3024 grid=no tiles=0 stages=half(2016x1512):2,full(4032x3024):0 elapsed=812ms hits=2",
            line);
        Assert.DoesNotContain(Environment.NewLine, line);
    }

    [Fact]
    public void Format_GridStage_FlagsGridUsedAndTileCount()
    {
        var entry = Entry(
            stages: new[]
            {
                new DecodeStage("half", 2016, 1512, 0, 300),
                new DecodeStage("grid2x2", 4032, 3024, 1, 900),
            },
            tiles: 4,
            elapsedMs: 1500,
            hits: 1);

        var line = DecodeLog.Format(entry);

        Assert.Contains("grid=yes tiles=4", line, StringComparison.Ordinal);
        Assert.Contains("stages=half(2016x1512):0,grid2x2(4032x3024):1", line, StringComparison.Ordinal);
        Assert.Contains("elapsed=1500ms hits=1", line, StringComparison.Ordinal);
    }

    [Fact]
    public void Format_NoStagesOrDiagnostics_UsesDashesAndZeros()
    {
        var entry = Entry(stages: null, tiles: 0, elapsedMs: 0, hits: 0,
            source: (0, 0), decode: (0, 0), fileName: "broken.jpg", batch: "");

        Assert.Equal(
            "[2026-12-24 10:26:57] batch= file=broken.jpg src=0x0 decode=0x0 grid=no tiles=0 stages=- elapsed=0ms hits=0",
            DecodeLog.Format(entry));
    }

    [Fact]
    public void Format_NullEntry_Throws() =>
        Assert.Throws<ArgumentNullException>(() => DecodeLog.Format(null!));

    [Theory]
    [InlineData(2026, 12, 24, 2026, 12, 24, false)] // 当天：保留
    [InlineData(2026, 12, 24, 2026, 12, 18, false)] // 6 天：保留
    [InlineData(2026, 12, 24, 2026, 12, 17, true)]  // 7 天整：到期滚动
    [InlineData(2026, 12, 24, 2026, 11, 1, true)]   // 远超 7 天：滚动
    [InlineData(2026, 12, 24, 2026, 12, 25, false)] // 未来时间：不清理
    public void ShouldRoll_KeepsOnlyLastSevenDays(int nowYear, int nowMonth, int nowDay, int fileYear, int fileMonth, int fileDay, bool expected)
    {
        var now = new DateTime(nowYear, nowMonth, nowDay, 23, 59, 59);
        var fileDate = new DateTime(fileYear, fileMonth, fileDay, 0, 0, 1);

        Assert.Equal(expected, DecodeLog.ShouldRoll(now, fileDate));
    }

    [Fact]
    public void LogPath_JoinsRootWithDecodeLogName()
    {
        var root = Path.Combine(Path.GetTempPath(), "BarcodeScanGui");

        Assert.Equal(Path.Combine(root, "decode.log"), DecodeLog.LogPath(root));
        Assert.Equal(DecodeLog.FileName, Path.GetFileName(DecodeLog.LogPath(root)));
    }

    [Fact]
    public void Writer_AppendsOneLinePerEntry()
    {
        WithTempRoot(root =>
        {
            using (var writer = new DecodeLogWriter(root))
            {
                writer.Write(Entry(fileName: "a.jpg"));
                writer.Write(Entry(fileName: "b.jpg"));

                Assert.Equal(0, writer.FailureCount);
            }

            var lines = File.ReadAllLines(DecodeLog.LogPath(root));
            Assert.Equal(2, lines.Length);
            Assert.Contains("file=a.jpg", lines[0], StringComparison.Ordinal);
            Assert.Contains("file=b.jpg", lines[1], StringComparison.Ordinal);
        });
    }

    [Fact]
    public void Writer_FileWithinSevenDays_Appends()
    {
        WithTempRoot(root =>
        {
            var path = DecodeLog.LogPath(root);
            File.WriteAllText(path, "[2026-12-20 08:00:00] keep-me" + Environment.NewLine);
            File.SetLastWriteTime(path, new DateTime(2026, 12, 20, 8, 0, 0));

            using (var writer = new DecodeLogWriter(root))
            {
                writer.Write(Entry(timestamp: new DateTime(2026, 12, 24, 10, 0, 0)));
            }

            var lines = File.ReadAllLines(path);
            Assert.Equal(2, lines.Length);
            Assert.Equal("[2026-12-20 08:00:00] keep-me", lines[0]);
        });
    }

    [Fact]
    public void Writer_FileOlderThanSevenDays_StartsFresh()
    {
        WithTempRoot(root =>
        {
            var path = DecodeLog.LogPath(root);
            File.WriteAllText(path, "[2026-12-16 08:00:00] too-old" + Environment.NewLine);
            File.SetLastWriteTime(path, new DateTime(2026, 12, 16, 8, 0, 0));

            using (var writer = new DecodeLogWriter(root))
            {
                writer.Write(Entry(timestamp: new DateTime(2026, 12, 24, 10, 0, 0)));
            }

            var lines = File.ReadAllLines(path);
            Assert.Single(lines);
            Assert.Contains("[2026-12-24 10:00:00]", lines[0], StringComparison.Ordinal);
            Assert.DoesNotContain("too-old", lines[0], StringComparison.Ordinal);
        });
    }

    [Fact]
    public void Writer_UnwritablePath_SwallowsAndCountsFailures()
    {
        var file = Path.Combine(Path.GetTempPath(), "barcode-decode-log-" + Guid.NewGuid().ToString("N"));
        File.WriteAllText(file, "not a directory");
        try
        {
            using var writer = new DecodeLogWriter(file);

            writer.Write(Entry());
            writer.Write(Entry());

            Assert.Equal(2, writer.FailureCount);
        }
        finally
        {
            File.Delete(file);
        }
    }

    [Fact]
    public void Writer_DisposeTwice_IsSafe()
    {
        WithTempRoot(root =>
        {
            var writer = new DecodeLogWriter(root);
            writer.Write(Entry());
            writer.Dispose();
            writer.Dispose();

            Assert.Single(File.ReadAllLines(DecodeLog.LogPath(root)));
        });
    }

    private static DecodeLogEntry Entry(
        DateTime? timestamp = null,
        string batch = "20261224-102657",
        string fileName = "IMG_0001.jpg",
        (int Width, int Height)? source = null,
        (int Width, int Height)? decode = null,
        IReadOnlyList<DecodeStage>? stages = null,
        int tiles = 0,
        long elapsedMs = 0,
        int hits = 0)
    {
        var sourceSize = source ?? (4032, 3024);
        var decodeSize = decode ?? (4032, 3024);
        return new DecodeLogEntry(
            timestamp ?? new DateTime(2026, 12, 24, 10, 26, 57),
            batch,
            fileName,
            sourceSize.Item1,
            sourceSize.Item2,
            decodeSize.Item1,
            decodeSize.Item2,
            stages,
            tiles,
            elapsedMs,
            hits);
    }

    private static void WithTempRoot(Action<string> action)
    {
        var root = Path.Combine(Path.GetTempPath(), "barcode-decode-log-" + Guid.NewGuid().ToString("N"));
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
