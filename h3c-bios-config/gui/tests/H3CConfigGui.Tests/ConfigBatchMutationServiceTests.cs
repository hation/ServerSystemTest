using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using H3CConfigGui.Core;
using ServerTools.Gui.Core;
using Xunit;

namespace H3CConfigGui.Tests;

/// <summary>
/// <see cref="ConfigBatchMutationService"/>：逐台「先快照、后应用」——
/// ①<c>H3C-Bios-Snapshot.ps1</c> 生成快照并追加 <c>-SnapshotPath</c> 落到 <c>&lt;outRoot&gt;\&lt;host&gt;\backup.json</c>；
/// ②<c>H3C-Config.ps1 -Action Apply -ConfigPath &lt;选中配置&gt; -BackupPath &lt;backup.json&gt;</c>。
/// 两阶段均以子进程退出码为准（0 → 通过）；快照失败即短路，不再调用应用脚本。
/// </summary>
public sealed class ConfigBatchMutationServiceTests
{
    private const string SnapshotScript = @"C:\cfg\scripts\H3C-Bios-Snapshot.ps1";
    private const string ConfigScript = @"C:\cfg\scripts\H3C-Config.ps1";

    [Fact]
    public async Task ApplyAsync_SnapshotThenApply_CarriesBackupPathAndConfigPath()
    {
        var outRoot = Path.Combine(Path.GetTempPath(), "h3c-bios-batch-test-a-" + Guid.NewGuid().ToString("N"));
        var calls = new List<(string Script, string Args)>();
        var svc = new ConfigBatchMutationService(ConfigScript, SnapshotScript, outRoot,
            (script, args, outDir, ct) =>
            {
                calls.Add((script, args));
                return Task.FromResult(0);
            });

        var outcome = await svc.ApplyAsync(
            new BatchMutationRequest(new[] { "10.0.0.12" }, BatchRequestFactory.Bios, "admin", "p",
                @"C:\data\bios.json", null, null),
            null, CancellationToken.None);

        // 顺序：先 Snapshot 脚本，后 Config 脚本
        Assert.Equal(2, calls.Count);
        Assert.Contains("Bios-Snapshot", calls[0].Script);
        Assert.Contains("Config", calls[1].Script);

        // Config 调用携带 -BackupPath，且值为 <outRoot>\<host>\backup.json（经单引号转义后拼接）
        var backupPath = Path.Combine(outRoot, "10.0.0.12", "backup.json");
        Assert.Contains("-BackupPath", calls[1].Args);
        Assert.Contains(ArgsBuilder.JoinArgs(new[] { backupPath }), calls[1].Args);

        // Config 调用携带 -ConfigPath
        Assert.Contains("-ConfigPath", calls[1].Args);
        Assert.Contains(ArgsBuilder.JoinArgs(new[] { @"C:\data\bios.json" }), calls[1].Args);

        Assert.Equal(1, outcome.Ok);
        Assert.True(outcome.Results[0].Ok);
    }

    [Fact]
    public async Task ApplyAsync_SnapshotFails_ShortCircuitsWithoutApply()
    {
        var outRoot = Path.Combine(Path.GetTempPath(), "h3c-bios-batch-test-b-" + Guid.NewGuid().ToString("N"));
        var calls = new List<(string Script, string Args)>();
        var svc = new ConfigBatchMutationService(ConfigScript, SnapshotScript, outRoot,
            (script, args, outDir, ct) =>
            {
                calls.Add((script, args));
                return Task.FromResult(script.Contains("Bios-Snapshot") ? 1 : 0);
            });

        var outcome = await svc.ApplyAsync(
            new BatchMutationRequest(new[] { "10.0.0.12" }, BatchRequestFactory.Bios, "admin", "p",
                @"C:\data\bios.json", null, null),
            null, CancellationToken.None);

        // 快照失败即短路：只调用了 Snapshot，未调用 Config
        Assert.Single(calls);
        Assert.Contains("Bios-Snapshot", calls[0].Script);
        Assert.False(outcome.Results[0].Ok);
        Assert.Equal(0, outcome.Ok);
    }

    [Fact]
    public async Task ApplyAsync_ConfigHasNonEmptyNetwork_RejectsWithoutRunning()
    {
        var cfgDir = Path.Combine(Path.GetTempPath(), "h3c-bios-batch-test-c-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(cfgDir);
        var cfgPath = Path.Combine(cfgDir, "bios.json");
        File.WriteAllText(cfgPath,
            "{\"bios\":[{\"name\":\"BootMode\",\"value\":\"Uefi\"}],\"network\":[{\"AddressOrigin\":\"Static\"}]}");

        var outRoot = Path.Combine(Path.GetTempPath(), "h3c-bios-batch-test-c-out-" + Guid.NewGuid().ToString("N"));
        var calls = new List<(string Script, string Args)>();
        var svc = new ConfigBatchMutationService(ConfigScript, SnapshotScript, outRoot,
            (script, args, outDir, ct) =>
            {
                calls.Add((script, args));
                return Task.FromResult(0);
            });

        var outcome = await svc.ApplyAsync(
            new BatchMutationRequest(new[] { "10.0.0.12" }, BatchRequestFactory.Bios, "admin", "p",
                cfgPath, null, null),
            null, CancellationToken.None);

        // 守卫拦截：未调用任何子进程（快照/应用均未启动）
        Assert.Empty(calls);
        Assert.Equal(0, outcome.Ok);
        Assert.False(outcome.Results[0].Ok);
        Assert.Contains("network", outcome.Results[0].Reason);
    }

    [Fact]
    public async Task ApplyAsync_BiosOnlyConfig_PassesAndRunsSnapshotThenApply()
    {
        var cfgDir = Path.Combine(Path.GetTempPath(), "h3c-bios-batch-test-d-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(cfgDir);
        var cfgPath = Path.Combine(cfgDir, "bios.json");
        File.WriteAllText(cfgPath,
            "{\"bios\":[{\"name\":\"BootMode\",\"value\":\"Uefi\"}],\"accounts\":[]}");

        var outRoot = Path.Combine(Path.GetTempPath(), "h3c-bios-batch-test-d-out-" + Guid.NewGuid().ToString("N"));
        var calls = new List<(string Script, string Args)>();
        var svc = new ConfigBatchMutationService(ConfigScript, SnapshotScript, outRoot,
            (script, args, outDir, ct) =>
            {
                calls.Add((script, args));
                return Task.FromResult(0);
            });

        var outcome = await svc.ApplyAsync(
            new BatchMutationRequest(new[] { "10.0.0.12" }, BatchRequestFactory.Bios, "admin", "p",
                cfgPath, null, null),
            null, CancellationToken.None);

        // BIOS-only 配置放行：正常先快照、后应用
        Assert.Equal(2, calls.Count);
        Assert.Equal(1, outcome.Ok);
        Assert.True(outcome.Results[0].Ok);
    }
}
