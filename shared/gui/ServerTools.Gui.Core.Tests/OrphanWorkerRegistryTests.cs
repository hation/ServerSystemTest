using System.IO;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// <see cref="OrphanWorkerRegistry"/> 的测试：全部落在临时目录里的登记表副本上，
/// 不碰真实 <c>&lt;exe&gt;\logs</c>（那条路径属于运行目录，测试不该往里写）。
/// </summary>
public sealed class OrphanWorkerRegistryTests
{
    /// <summary>临时登记表：构造时把路径指向临时文件，<see cref="Dispose"/> 时还原并删目录。</summary>
    private sealed class TempRegistry : IDisposable
    {
        private readonly Func<string> _original = OrphanWorkerRegistry.PathProvider;
        private readonly string _dir;

        public TempRegistry()
        {
            _dir = Path.Combine(Path.GetTempPath(), "session-workers-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(_dir);
            FilePath = Path.Combine(_dir, "session-workers.jsonl");
            OrphanWorkerRegistry.PathProvider = () => FilePath;
        }

        public string FilePath { get; }

        public void Dispose()
        {
            OrphanWorkerRegistry.PathProvider = _original;
            try
            {
                Directory.Delete(_dir, recursive: true);
            }
            catch
            {
                // 临时目录删不掉不影响用例结论
            }
        }
    }

    [Fact]
    public void Register_追加两条后_ReadAll返回两条_Unregister后剩一条()
    {
        using var registry = new TempRegistry();

        OrphanWorkerRegistry.Register(1001, 2001, "server-tools-ps-2001-aaaa");
        OrphanWorkerRegistry.Register(1002, 2001, "server-tools-ps-2001-bbbb");

        var all = OrphanWorkerRegistry.ReadAll();
        Assert.Equal(2, all.Count);
        Assert.Equal(new[] { 1001, 1002 }, all.Select(r => r.WorkerPid).ToArray());
        Assert.All(all, r => Assert.Equal(2001, r.GuiPid));
        Assert.All(all, r => Assert.NotEqual(default, r.StartedUtc));

        OrphanWorkerRegistry.Unregister(1001);

        var remaining = OrphanWorkerRegistry.ReadAll();
        Assert.Single(remaining);
        Assert.Equal(1002, remaining[0].WorkerPid);
        Assert.Equal("server-tools-ps-2001-bbbb", remaining[0].Pipe);
    }

    [Fact]
    public void Register_同pid重复登记_Unregister一次即全部剔除()
    {
        using var registry = new TempRegistry();

        OrphanWorkerRegistry.Register(1001, 2001, "server-tools-ps-2001-aaaa");
        OrphanWorkerRegistry.Register(1001, 2001, "server-tools-ps-2001-aaaa");

        OrphanWorkerRegistry.Unregister(1001);

        Assert.Empty(OrphanWorkerRegistry.ReadAll());
    }

    [Fact]
    public void ReadAll_坏行跳过且不抛异常()
    {
        using var registry = new TempRegistry();
        File.WriteAllText(
            registry.FilePath,
            "这不是 JSON\n" +
            "{\"workerPid\":1001,\"guiPid\":2001,\"pipe\":\"server-tools-ps-2001-aaaa\",\"startedUtc\":\"2026-12-17T10:00:00Z\"}\n" +
            "{\"workerPid\":\n" +
            "\n");

        var all = OrphanWorkerRegistry.ReadAll();

        Assert.Single(all);
        Assert.Equal(1001, all[0].WorkerPid);
    }

    [Fact]
    public void ReadAll_文件不存在_返回空集合()
    {
        using var registry = new TempRegistry();

        Assert.Empty(OrphanWorkerRegistry.ReadAll());
        // 文件不存在时 Unregister 也不应抛（会话收尾会走到这里）
        OrphanWorkerRegistry.Unregister(4242);
    }
}
