using System.Text.Json;
using ServerRestore.Core.Model;
using ServerRestore.Core.Store;

namespace ServerRestore.Tests;

/// <summary>
/// 快照落盘：路径 <c>&lt;root&gt;/&lt;机型&gt;/&lt;SN&gt;/&lt;stage&gt;.json</c>，同名不覆盖（自动加序号），
/// 机型/SN 做文件名净化（中文保留、非法字符替换）；读取复用 <c>SnapshotJson</c> 的缺域校验。
/// </summary>
public class SnapshotStoreTests
{
    private const string Model = "UniServer R4970 G7";
    private const string Serial = "210235A1XX";
    private const string OtherSerial = "210235A1YY";

    [Fact]
    public void Save_uses_model_and_serial_and_never_overwrites()
    {
        var root = TestPaths.TempDir();
        var store = new SnapshotStore(root);
        var t0 = new DateTimeOffset(2026, 1, 1, 8, 0, 0, TimeSpan.FromHours(8));
        var firstSnapshot = Snapshot("id-first", t0);
        var secondSnapshot = Snapshot("id-second", t0.AddMinutes(1));

        var first = store.Save(firstSnapshot);
        var second = store.Save(secondSnapshot);

        Assert.Equal(Path.Combine(root, Model, Serial, "P0.json"), first);
        Assert.Equal(Path.Combine(root, Model, Serial, "P0-2.json"), second);

        // 两份内容不同：各自读回自己的快照，证明第二份没有覆盖第一份
        Assert.Equal("id-first", store.Load(first).Meta.SnapshotId);
        Assert.Equal("id-second", store.Load(second).Meta.SnapshotId);
        Assert.Equal(t0, store.Load(first).Meta.CollectedAt);

        // 临时文件不得残留（落盘走"写临时文件 + rename"）
        Assert.Empty(Directory.GetFiles(Path.GetDirectoryName(first)!, "*.tmp"));
    }

    [Fact]
    public void Save_survives_reserved_and_over_long_names()
    {
        // 机型/SN 由设备上报，属不可信输入：保留名与超长名都不能把落盘拖成"采完才失败"
        var root = TestPaths.TempDir();
        var store = new SnapshotStore(root);
        var snapshot = TestSnapshots.P0() with
        {
            Identity = TestSnapshots.P0().Identity with { Model = new string('M', 300), SerialNumber = "CON" },
        };

        var path = store.Save(snapshot);

        var segments = Path.GetRelativePath(root, path).Split(Path.DirectorySeparatorChar);
        Assert.Equal(3, segments.Length);
        Assert.Equal(64, segments[0].Length);   // 单段上限：超长名截断 + 短哈希
        Assert.Equal("_CON", segments[1]);
        Assert.True(File.Exists(path));
    }

    [Fact]
    public void Chinese_model_directory_is_kept_but_free_of_invalid_characters()
    {
        var root = TestPaths.TempDir();
        var store = new SnapshotStore(root);
        var snapshot = TestSnapshots.P0() with
        {
            Identity = TestSnapshots.P0().Identity with { Model = "浪潮 英信 NF5180M6" },
        };

        var path = store.Save(snapshot);

        var modelDir = Path.GetFileName(Path.GetDirectoryName(Path.GetDirectoryName(path))!);
        Assert.Equal("浪潮 英信 NF5180M6", modelDir);
        Assert.Equal(-1, modelDir.IndexOfAny(Path.GetInvalidFileNameChars()));
        Assert.True(File.Exists(path));
    }

    [Theory]
    [InlineData("浪潮 英信 NF5180M6", "浪潮 英信 NF5180M6")]
    [InlineData("PowerEdge R750/2", "PowerEdge R750_2")]
    [InlineData("HP:DL380*Gen10?", "HP_DL380_Gen10_")]
    [InlineData("  ", PathSafe.Unknown)]
    [InlineData("", PathSafe.Unknown)]
    [InlineData(null, PathSafe.Unknown)]
    // Windows 保留设备名（含带扩展名/大小写变体）不能直接当目录名
    [InlineData("CON", "_CON")]
    [InlineData("con.txt", "_con.txt")]
    [InlineData("Nul", "_Nul")]
    [InlineData("COM1", "_COM1")]
    [InlineData("LPT9", "_LPT9")]
    public void Sanitize_keeps_chinese_and_replaces_invalid_characters(string? input, string expected) =>
        Assert.Equal(expected, PathSafe.Sanitize(input));

    [Fact]
    public void Sanitize_truncates_over_long_names_with_a_stable_suffix()
    {
        var longName = new string('机', 300);

        var sanitized = PathSafe.Sanitize(longName);

        Assert.Equal(64, sanitized.Length);
        Assert.Matches("^机{55}-[0-9a-f]{8}$", sanitized);
        // 稳定（跨进程可重复）且不同长名不会截断成同一个目录
        Assert.Equal(sanitized, PathSafe.Sanitize(longName));
        Assert.NotEqual(sanitized, PathSafe.Sanitize(new string('机', 299) + "器"));
    }

    [Fact]
    public void Load_rejects_files_missing_a_domain()
    {
        // 截断/手改坏的快照不能被当成"采集成功但全空"，必须按文件损坏抛出
        var root = TestPaths.TempDir();
        var dir = Path.Combine(root, Model, Serial);
        Directory.CreateDirectory(dir);
        var path = Path.Combine(dir, "P0.json");
        File.WriteAllText(path, """
            {
              "meta": {
                "snapshot_id": "id1",
                "stage": "P0",
                "collected_at": "2026-01-01T00:00:00+00:00",
                "collector_version": "0.1.0",
                "channels_used": ["redfish"],
                "unknowns": [],
                "warnings": []
              }
            }
            """);

        var ex = Assert.Throws<JsonException>(() => new SnapshotStore(root).Load(path));
        Assert.Contains("identity", ex.Message);
    }

    [Fact]
    public void List_by_serial_returns_only_that_serial_ordered_by_time()
    {
        var store = new SnapshotStore(TestPaths.TempDir());
        var t0 = new DateTimeOffset(2026, 1, 1, 8, 0, 0, TimeSpan.FromHours(8));
        var early = Snapshot("id-early", t0);
        var late = Snapshot("id-late", t0.AddHours(2));
        var other = Snapshot("id-other", t0.AddHours(1)) with
        {
            Identity = TestSnapshots.P0().Identity with { SerialNumber = OtherSerial },
        };

        // 乱序落盘，读取时要按采集时间排好
        store.Save(late);
        store.Save(other);
        store.Save(early);

        var listed = store.ListBySerial(Serial);

        Assert.Equal(new[] { "id-early", "id-late" }, listed.Select(snapshot => snapshot.Meta.SnapshotId));
    }

    [Fact]
    public void List_by_serial_is_stable_when_timestamps_tie()
    {
        // 同一秒内连采两份：时间戳相同，按 SnapshotId 定序，两次列举必须给出同一个顺序
        var store = new SnapshotStore(TestPaths.TempDir());
        var collectedAt = new DateTimeOffset(2026, 1, 1, 8, 0, 0, TimeSpan.FromHours(8));
        store.Save(Snapshot("id-a", collectedAt));   // P0.json
        store.Save(Snapshot("id-b", collectedAt));   // P0-2.json（文件名序与 id 序相反，能检出顺序翻转）

        var first = store.ListBySerial(Serial).Select(s => s.Meta.SnapshotId).ToArray();
        var second = store.ListBySerial(Serial).Select(s => s.Meta.SnapshotId).ToArray();

        Assert.Equal(new[] { "id-a", "id-b" }, first);
        Assert.Equal(first, second);
    }

    [Fact]
    public void List_by_serial_skips_corrupt_files()
    {
        // 半截/手改坏的快照不能拖垮整台机器的列举（GUI 机器列表要能继续用）
        var store = new SnapshotStore(TestPaths.TempDir());
        var good = store.Save(TestSnapshots.P0());
        var directory = Path.GetDirectoryName(good)!;
        File.WriteAllText(Path.Combine(directory, "P0-9.json"), "{ \"meta\": {");

        var listed = store.ListBySerial(Serial);

        Assert.Equal(new[] { "snap-p0" }, listed.Select(s => s.Meta.SnapshotId));
    }

    [Fact]
    public void List_by_serial_skips_files_that_are_still_being_written()
    {
        // 另一进程正在写（独占句柄）时，列举跳过该文件而不是抛 IOException
        var store = new SnapshotStore(TestPaths.TempDir());
        var written = store.Save(TestSnapshots.P0());
        var secondPath = store.Save(Snapshot("id-busy", TestSnapshots.P0().Meta.CollectedAt));

        using var writer = new FileStream(secondPath, FileMode.Open, FileAccess.Read, FileShare.None);

        var listed = store.ListBySerial(Serial);

        Assert.Equal(new[] { "snap-p0" }, listed.Select(s => s.Meta.SnapshotId));
        Assert.True(File.Exists(written));
    }

    [Fact]
    public void List_by_serial_counts_the_files_it_had_to_skip()
    {
        // 读不了的文件不能静默丢弃：调用方（CLI/GUI）必须能把"N 份读不了"报给用户
        var store = new SnapshotStore(TestPaths.TempDir());
        var good = store.Save(TestSnapshots.P0());
        var directory = Path.GetDirectoryName(good)!;
        File.WriteAllText(Path.Combine(directory, "P0-8.json"), "{ \"meta\": {");
        File.WriteAllText(Path.Combine(directory, "P0-9.json"), "not json at all");

        var listed = store.ListBySerial(Serial, out var skipped);

        Assert.Equal(new[] { "snap-p0" }, listed.Select(s => s.Meta.SnapshotId));
        Assert.Equal(2, skipped);
        // 不报数的旧入口保留，行为不变
        Assert.Single(store.ListBySerial(Serial));
    }

    [Fact]
    public void List_by_serial_on_missing_root_is_empty()
    {
        var root = Path.Combine(TestPaths.TempDir(), "not-created");

        Assert.Empty(new SnapshotStore(root).ListBySerial(Serial));
    }

    private static Snapshot Snapshot(string id, DateTimeOffset collectedAt) => TestSnapshots.P0() with
    {
        Meta = TestSnapshots.P0().Meta with { SnapshotId = id, CollectedAt = collectedAt },
    };
}
