using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using ServerTools.Gui.Core;
using Xunit;

namespace H3CFruGui.Tests;

/// <summary>
/// <see cref="H3CFruGui.Core.FruBatchMutationService"/>：逐台以 <c>-Action Set -JsonFile &lt;fields.json&gt;</c> 下发字段，
/// 成败以子进程退出码为准（0 → 通过）；非 FRU 类型一律失败；每台写出 UTF-8 无 BOM 的 <c>fields.json</c>。
/// </summary>
public sealed class FruBatchMutationServiceTests
{
    [Fact]
    public async Task ApplyAsync_Serial_WritesJsonPerHost_AndMapsExitCode()
    {
        var captured = new List<(string Script, string Args)>();
        var outRoot = Path.Combine(Path.GetTempPath(), "fru-batch-test-" + Guid.NewGuid().ToString("N"));
        var svc = new H3CFruGui.Core.FruBatchMutationService(@"C:\fru\H3C-FRU.ps1", outRoot,
            (script, args, outDir, ct) => { captured.Add((script, args)); return Task.FromResult(args.Contains("10.0.0.13") ? 1 : 0); });

        var outcome = await svc.ApplyAsync(
            new BatchMutationRequest(new[] { "10.0.0.12", "10.0.0.13" }, "fru", "admin", "p", null,
                "ProductName=R4900,SerialNumber=9", 1),
            null, CancellationToken.None);

        Assert.Equal(2, outcome.Results.Count);
        Assert.True(outcome.Results[0].Ok);
        Assert.False(outcome.Results[1].Ok);
        Assert.False(string.IsNullOrEmpty(outcome.Results[1].Reason)); // 失败台须给出非空原因

        Assert.Equal(2, captured.Count); // 恰各 host 各一次子进程调用（captured 与 host 顺序对应）
        Assert.All(captured, c => Assert.Contains("-JsonFile", c.Args));
        Assert.All(captured, c => Assert.DoesNotContain("-Set ", c.Args)); // 字段走 JsonFile，不携带内联 -Set

        // 每台的 -JsonFile 指向该 host 自己的 <outRoot>\<host>\fields.json
        var jsonFile12 = H3CFruGui.Core.ArgsBuilder.JoinArgs(new[] { Path.Combine(outRoot, "10.0.0.12", "fields.json") });
        var jsonFile13 = H3CFruGui.Core.ArgsBuilder.JoinArgs(new[] { Path.Combine(outRoot, "10.0.0.13", "fields.json") });
        Assert.Contains(jsonFile12, captured[0].Args);
        Assert.Contains(jsonFile13, captured[1].Args);
    }

    [Fact]
    public async Task ApplyAsync_NonFruKind_AllFail()
    {
        var svc = new H3CFruGui.Core.FruBatchMutationService(@"C:\fru\H3C-FRU.ps1", Path.GetTempPath(),
            (s, a, o, ct) => Task.FromResult(0));
        var outcome = await svc.ApplyAsync(
            new BatchMutationRequest(new[] { "10.0.0.12" }, "bios", "admin", null, @"C:\x.json", null, null),
            null, CancellationToken.None);
        Assert.Equal(0, outcome.Ok);
    }

    [Fact]
    public async Task ApplyAsync_WritesFieldsJson_PerHost_Utf8NoBom()
    {
        var outRoot = Path.Combine(Path.GetTempPath(), "fru-batch-test-" + Guid.NewGuid().ToString("N"));
        var svc = new H3CFruGui.Core.FruBatchMutationService(@"C:\fru\H3C-FRU.ps1", outRoot,
            (s, a, o, ct) => Task.FromResult(0));

        await svc.ApplyAsync(
            new BatchMutationRequest(new[] { "10.0.0.12" }, "fru", "admin", "p", null,
                "ProductName=R4900,SerialNumber=9", 1),
            null, CancellationToken.None);

        var fieldsPath = Path.Combine(outRoot, "10.0.0.12", "fields.json");
        Assert.True(File.Exists(fieldsPath));

        var bytes = File.ReadAllBytes(fieldsPath);
        var hasBom = bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
        Assert.False(hasBom); // UTF-8 无 BOM 才与 Invoke-HdmBatchApply.ps1 的 fields.json 一致

        Assert.Equal("{\"ProductName\":\"R4900\",\"SerialNumber\":\"9\"}",
            File.ReadAllText(fieldsPath, new UTF8Encoding(false)));
    }
}
