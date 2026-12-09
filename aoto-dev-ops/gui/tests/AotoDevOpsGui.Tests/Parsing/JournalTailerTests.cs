using System.Text;
using AotoDevOpsGui.Core.Parsing;

namespace AotoDevOpsGui.Tests.Parsing;

public sealed class JournalTailerTests : IDisposable
{
    private const string OldFinalLine =
        "{\"ts\":\"t0\",\"ip\":\"192.168.1.12\",\"state\":\"DONE\",\"reason\":\"old\",\"attempt\":1,\"startedAt\":\"\",\"finishedAt\":\"\",\"evidence\":\"\"}\n";

    private const string NewStageLine =
        "{\"ts\":\"t1\",\"ip\":\"192.168.1.12\",\"state\":\"PRECHECK\",\"reason\":\"\",\"attempt\":1,\"startedAt\":\"\",\"finishedAt\":\"\",\"evidence\":\"\"}\n";

    private readonly List<string> _tempFiles = new();

    [Fact]
    public void IgnoresLinesBeforeBaseline()
    {
        var path = TempFile();
        File.WriteAllText(path, OldFinalLine);
        var tailer = new JournalTailer(path);

        File.AppendAllText(path, NewStageLine);
        var entries = tailer.ReadNew();

        Assert.Single(entries);
        Assert.Equal("PRECHECK", entries[0].State);
    }

    [Fact]
    public void KeepsPartialLineForNextRead()
    {
        var path = TempFile();
        File.WriteAllText(path, "{\"ts\":\"t\",\"ip\":\"1.1.1.1\"");
        var tailer = new JournalTailer(path);

        Assert.Empty(tailer.ReadNew());

        File.AppendAllText(path, ",\"state\":\"START\"}\n");
        var entries = tailer.ReadNew();

        Assert.Single(entries);
        Assert.Equal("START", entries[0].State);
        Assert.Equal("1.1.1.1", entries[0].Ip);
    }

    [Fact]
    public void ReadsOnlyNewlyAppendedCompleteLines()
    {
        var path = TempFile();
        File.WriteAllText(path, OldFinalLine);
        var tailer = new JournalTailer(path);

        File.AppendAllText(path, NewStageLine + NewStageLine);
        Assert.Equal(2, tailer.ReadNew().Count);
        Assert.Empty(tailer.ReadNew());
    }

    [Fact]
    public void StreamsEntriesInFileOrder()
    {
        var path = TempFile();
        File.WriteAllText(path, string.Empty);
        var tailer = new JournalTailer(path);

        File.AppendAllText(path, NewStageLine);
        File.AppendAllText(
            path,
            "{\"ts\":\"t2\",\"ip\":\"192.168.1.13\",\"state\":\"DONE_UNVERIFIED\",\"reason\":\"\",\"attempt\":1,\"startedAt\":\"\",\"finishedAt\":\"\",\"evidence\":\"MOCK\"}\n");

        var entries = tailer.ReadNew();

        Assert.Equal(2, entries.Count);
        Assert.Equal("PRECHECK", entries[0].State);
        Assert.Equal("DONE_UNVERIFIED", entries[1].State);
        Assert.Equal("MOCK", entries[1].Evidence);
    }

    [Fact]
    public void TruncatedFileRereadsFromStart()
    {
        var path = TempFile();
        File.WriteAllText(path, string.Empty);
        var tailer = new JournalTailer(path);
        File.AppendAllText(path, OldFinalLine);
        Assert.Single(tailer.ReadNew());

        File.WriteAllText(path, "{\"state\":\"PRECHECK\"}\n");
        var entries = tailer.ReadNew();

        Assert.Single(entries);
        Assert.Equal("PRECHECK", entries[0].State);
    }

    [Fact]
    public void SkipsBadLinesWithoutThrowing()
    {
        var path = TempFile();
        File.WriteAllText(path, string.Empty);
        var tailer = new JournalTailer(path);
        File.AppendAllText(path, "this is not json\n" + NewStageLine);

        var entries = tailer.ReadNew();

        Assert.Single(entries);
        Assert.Equal("PRECHECK", entries[0].State);
    }

    [Fact]
    public void ToleratesBomOnFirstLine()
    {
        var path = TempFile();
        File.WriteAllText(path, string.Empty);
        var tailer = new JournalTailer(path);
        File.AppendAllText(path, "\uFEFF" + NewStageLine, new UTF8Encoding(false));

        var entries = tailer.ReadNew();

        Assert.Single(entries);
        Assert.Equal("PRECHECK", entries[0].State);
    }

    [Fact]
    public void ResetMovesBaselineToCurrentEnd()
    {
        var path = TempFile();
        File.WriteAllText(path, OldFinalLine);
        var tailer = new JournalTailer(path);

        tailer.Reset();
        File.AppendAllText(path, NewStageLine);

        var entries = tailer.ReadNew();

        Assert.Single(entries);
        Assert.Equal("PRECHECK", entries[0].State);
    }

    [Fact]
    public void MissingFileReturnsEmpty()
    {
        var tailer = new JournalTailer(Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString("N"), "journal.jsonl"));

        Assert.Empty(tailer.ReadNew());
    }

    private string TempFile()
    {
        var path = Path.Combine(Path.GetTempPath(), "aoto-journal-" + Guid.NewGuid().ToString("N") + ".jsonl");
        _tempFiles.Add(path);
        return path;
    }

    public void Dispose()
    {
        foreach (var path in _tempFiles)
        {
            try
            {
                File.Delete(path);
            }
            catch (IOException)
            {
            }
        }
    }
}
