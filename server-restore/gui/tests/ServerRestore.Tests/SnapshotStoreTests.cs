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
        var snapshot = TestSnapshots.P0();

        var first = store.Save(snapshot);
        var second = store.Save(snapshot);

        Assert.Equal(Path.Combine(root, Model, Serial, "P0.json"), first);
        Assert.Equal(Path.Combine(root, Model, Serial, "P0-2.json"), second);

        // 第二份是新文件，第一份内容原样保留
        Assert.Equal(snapshot.Meta.SnapshotId, store.Load(first).Meta.SnapshotId);
        Assert.Equal(snapshot.Meta.SnapshotId, store.Load(second).Meta.SnapshotId);
        Assert.Equal(Serial, store.Load(second).Identity.SerialNumber);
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
    public void Sanitize_keeps_chinese_and_replaces_invalid_characters(string? input, string expected) =>
        Assert.Equal(expected, PathSafe.Sanitize(input));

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
        // 同一秒内连采两份：时间戳相同，两次列举必须给出同一个顺序
        var store = new SnapshotStore(TestPaths.TempDir());
        var snapshot = TestSnapshots.P0();
        store.Save(snapshot);
        store.Save(snapshot);

        var first = store.ListBySerial(Serial).Select(s => s.Meta.SnapshotId).ToArray();
        var second = store.ListBySerial(Serial).Select(s => s.Meta.SnapshotId).ToArray();

        Assert.Equal(2, first.Length);
        Assert.Equal(first, second);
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
