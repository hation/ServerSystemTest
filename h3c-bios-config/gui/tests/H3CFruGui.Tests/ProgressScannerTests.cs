using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>
/// ProgressScanner：读 progress.jsonl（每行 {"type":"stage","data":{"stage":"connect"}}）→ 0..1 单调进度。
/// 全阶段表 = connect, query, backup, write, verify, restore, done（7 阶段，0 基序号 / 7）；
/// result.json 出现 → 1.0；乱序不倒退；非 JSON 行静默跳过；空/缺失目录 → 0。
/// </summary>
public class ProgressScannerTests
{
    // ---- 阶段映射（全阶段表，含 restore）----
    [Theory]
    [InlineData("connect", 0.0 / 7.0)]
    [InlineData("query", 1.0 / 7.0)]
    [InlineData("backup", 2.0 / 7.0)]
    [InlineData("write", 3.0 / 7.0)]
    [InlineData("verify", 4.0 / 7.0)]
    [InlineData("restore", 5.0 / 7.0)]
    [InlineData("done", 6.0 / 7.0)]
    public void Stage_MapToFullTableOrdinal(string stage, double expected)
    {
        using var dir = new TempDir();
        AppendStageLine(dir, stage);
        Assert.Equal(expected, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void ModifySequence_EndsAtDoneSixSevenths()
    {
        using var dir = new TempDir();
        AppendStageLine(dir, "connect");
        AppendStageLine(dir, "query");
        AppendStageLine(dir, "backup");
        AppendStageLine(dir, "write");
        AppendStageLine(dir, "verify");
        AppendStageLine(dir, "done");
        Assert.Equal(6.0 / 7.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void RestoreSequence_EndsAtDoneSixSevenths()
    {
        using var dir = new TempDir();
        AppendStageLine(dir, "connect");
        AppendStageLine(dir, "restore");
        AppendStageLine(dir, "done");
        Assert.Equal(6.0 / 7.0, ProgressScanner.Scan(dir.Path), 10);
    }

    // ---- 只增不减（乱序不倒退）----
    [Fact]
    public void OutOfOrderLines_NeverDecrease()
    {
        using var dir = new TempDir();
        // 先 verify(4) 后 query(1)/backup(2)：进度应保持 4/7 不回退
        AppendStageLine(dir, "connect");
        AppendStageLine(dir, "verify");
        AppendStageLine(dir, "query");
        AppendStageLine(dir, "backup");
        Assert.Equal(4.0 / 7.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void OutOfOrderDone_StaysAtMax()
    {
        using var dir = new TempDir();
        AppendStageLine(dir, "done");
        AppendStageLine(dir, "connect");
        AppendStageLine(dir, "backup");
        Assert.Equal(6.0 / 7.0, ProgressScanner.Scan(dir.Path), 10);
    }

    // ---- 非 JSON 行跳过不抛 ----
    [Fact]
    public void NonJsonLines_AreSkippedSilently()
    {
        using var dir = new TempDir();
        File.AppendAllText(Path(dir), "this is not json\n");
        File.AppendAllText(Path(dir), "{'broken':\n");
        File.AppendAllText(Path(dir), "\n");
        AppendStageLine(dir, "query");
        Assert.Equal(1.0 / 7.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void UnknownStage_IsSkipped()
    {
        using var dir = new TempDir();
        AppendStageLine(dir, "foobar");
        AppendStageLine(dir, "connect");
        Assert.Equal(0.0 / 7.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void LineWithoutDataStage_IsSkipped()
    {
        using var dir = new TempDir();
        File.AppendAllText(Path(dir), "{\"type\":\"stage\",\"data\":{}}\n");
        Assert.Equal(0.0, ProgressScanner.Scan(dir.Path), 10);
    }

    // ---- result.json 出现 → 1.0 ----
    [Fact]
    public void ResultJsonPresent_IsOne()
    {
        using var dir = new TempDir();
        AppendStageLine(dir, "connect");
        File.WriteAllText(Path(dir, "result.json"), "{\"success\":true}");
        Assert.Equal(1.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void ResultJsonWithoutProgressFile_IsOne()
    {
        using var dir = new TempDir();
        File.WriteAllText(Path(dir, "result.json"), "{\"success\":false}");
        Assert.Equal(1.0, ProgressScanner.Scan(dir.Path), 10);
    }

    // ---- 空/缺失目录 → 0 ----
    [Fact]
    public void EmptyDir_IsZero()
    {
        using var dir = new TempDir();
        Assert.Equal(0.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void MissingDir_IsZero()
    {
        var missing = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "h3cfrugui-missing-" + Guid.NewGuid().ToString("N"));
        Assert.Equal(0.0, ProgressScanner.Scan(missing), 10);
    }

    // ---- timer 行：只做耗时展示，绝不参与进度比例 ----
    [Fact]
    public void TimerLines_DoNotChangeProgress()
    {
        using var dir = new TempDir();
        AppendStageLine(dir, "connect");
        AppendTimerLine(dir, "login:redfish", 210);
        AppendStageLine(dir, "query");
        AppendTimerLine(dir, "http:GET /redfish/v1/", 117);
        AppendStageLine(dir, "verify");
        Assert.Equal(4.0 / 7.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void TimerLinesOnly_ProgressIsStillZero()
    {
        using var dir = new TempDir();
        AppendTimerLine(dir, "login:redfish", 210);
        AppendTimerLine(dir, "verify:readback", 80);
        Assert.Equal(0.0, ProgressScanner.Scan(dir.Path), 10);
    }

    [Fact]
    public void ReadTimings_ReturnsEntriesInFileOrder()
    {
        using var dir = new TempDir();
        AppendTimerLine(dir, "login:redfish", 210);
        AppendStageLine(dir, "query");
        AppendTimerLine(dir, "http:GET /redfish/v1/", 117);
        AppendTimerLine(dir, "reboot:poll#1", 3000);

        var entries = ProgressScanner.ReadTimings(dir.Path);

        Assert.Equal(3, entries.Count);
        Assert.Equal("login:redfish", entries[0].Step);
        Assert.Equal(210, entries[0].Ms);
        Assert.Equal("http:GET /redfish/v1/", entries[1].Step);
        Assert.Equal(117, entries[1].Ms);
        Assert.Equal("reboot:poll#1", entries[2].Step);
        Assert.Equal(3000, entries[2].Ms);
    }

    [Fact]
    public void ReadTimings_SkipsBadLines()
    {
        using var dir = new TempDir();
        File.AppendAllText(Path(dir), "this is not json\n");
        File.AppendAllText(Path(dir), "{'broken':\n");
        File.AppendAllText(Path(dir), "\n");
        File.AppendAllText(Path(dir), "{\"type\":\"stage\",\"data\":{\"stage\":\"connect\"}}\n");
        File.AppendAllText(Path(dir), "{\"type\":\"timer\",\"data\":{\"step\":\"no-ms\"}}\n");
        File.AppendAllText(Path(dir), "{\"type\":\"timer\",\"data\":{\"ms\":12}}\n");
        File.AppendAllText(Path(dir), "{\"type\":\"timer\",\"data\":{\"step\":\"bad-ms\",\"ms\":\"12\"}}\n");
        File.AppendAllText(Path(dir), "{\"type\":\"other\",\"data\":{\"step\":\"ignored\",\"ms\":5}}\n");
        AppendTimerLine(dir, "verify:readback", 42);

        var entries = ProgressScanner.ReadTimings(dir.Path);

        Assert.Single(entries);
        Assert.Equal("verify:readback", entries[0].Step);
        Assert.Equal(42, entries[0].Ms);
    }

    [Fact]
    public void ReadTimings_MissingProgressFile_IsEmpty()
    {
        using var dir = new TempDir();
        Assert.Empty(ProgressScanner.ReadTimings(dir.Path));
        Assert.Empty(ProgressScanner.ReadTimings(System.IO.Path.Combine(dir.Path, "missing")));
    }

    // ---- helpers ----
    private static string Path(TempDir dir, string name = "progress.jsonl")
        => System.IO.Path.Combine(dir.Path, name);

    private static void AppendStageLine(TempDir dir, string stage)
        => File.AppendAllText(Path(dir), $"{{\"type\":\"stage\",\"data\":{{\"stage\":\"{stage}\"}}}}\n");

    private static void AppendTimerLine(TempDir dir, string step, long ms)
        => File.AppendAllText(Path(dir), $"{{\"type\":\"timer\",\"data\":{{\"step\":\"{step}\",\"ms\":{ms},\"exit\":0}}}}\n");

    private sealed class TempDir : IDisposable
    {
        public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "h3cfrugui-tests-" + Guid.NewGuid().ToString("N"));

        public TempDir() => Directory.CreateDirectory(Path);

        public void Dispose()
        {
            try { Directory.Delete(Path, true); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
}
