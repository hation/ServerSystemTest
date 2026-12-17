using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Core.Dhcp;

/// <summary>
/// 批量装机的 DHCP 发现服务：拼参数 → 提权运行材料化的共享脚本
/// <c>components\HdmDiscovery\Invoke-HdmDhcpDiscovery.ps1</c> → 解析结果。
/// 仅依赖共享 Core 模型与 <see cref="IElevatedScriptRunner"/> 抽象，不引用 WPF，便于 <c>net8.0-windows</c> 测试工程引用。
/// 口令仅随 <see cref="DhcpDiscoverRequest"/> 内存传递，绝不落盘/写日志。
/// </summary>
public sealed class AotoDhcpDiscoverService : IDhcpDiscoverService
{
    private readonly IElevatedScriptRunner _runner;

    public AotoDhcpDiscoverService(string aotoRoot, IElevatedScriptRunner? runner = null)
    {
        var root = aotoRoot ?? throw new ArgumentNullException(nameof(aotoRoot));
        ScriptPath = Path.Combine(root, "components", "HdmDiscovery", "Invoke-HdmDhcpDiscovery.ps1");
        LibDir = Path.Combine(root, "vendor");
        _runner = runner ?? new DefaultElevatedScriptRunner();
    }

    /// <summary>绝对路径：<c>&lt;aotoRoot&gt;\components\HdmDiscovery\Invoke-HdmDhcpDiscovery.ps1</c>。</summary>
    public string ScriptPath { get; }

    /// <summary>绝对路径：<c>&lt;aotoRoot&gt;\vendor</c>（<c>H3C-Redfish-Lib.ps1</c> 的 aoto 落点）。</summary>
    public string LibDir { get; }

    /// <summary>状态文件：<c>%TEMP%\aoto-hdm-dhcp-discover.state.json</c>（供还原失败后的「清理残留」使用）。</summary>
    public string StatePath { get; } = Path.Combine(Path.GetTempPath(), "aoto-hdm-dhcp-discover.state.json");

    /// <summary>输出目录：<c>%TEMP%\aoto-hdm-dhcp-discover</c>。</summary>
    public string OutDir { get; } = Path.Combine(Path.GetTempPath(), "aoto-hdm-dhcp-discover");

    /// <summary>停止文件：<c>%TEMP%\aoto-hdm-dhcp-discover.stop</c>。</summary>
    public string StopFile { get; } = Path.Combine(Path.GetTempPath(), "aoto-hdm-dhcp-discover.stop");

    /// <summary>
    /// 执行一次 DHCP 发现：临时目录拼参数 → 提权运行脚本 → 结果经共享解析器转为契约结果。
    /// 运行期间每 ~200ms 轮询 <c>&lt;OutDir&gt;\progress.json</c>，经 <see cref="DhcpProgressReader"/> 回报真实进度（spec §7.5）。
    /// 取消（UAC 取消或调用方取消）返回 <c>null</c>；超时且无 result 时解析自然返回 <c>null</c>。
    /// grace 取「监听窗口 <c>TimeoutSec</c> + 60s 探测/还原预算」，避免截断监听窗口。
    /// </summary>
    public async Task<DhcpDiscoverOutcome?> DiscoverAsync(
        DhcpDiscoverRequest request, IProgress<DhcpProgress>? progress, CancellationToken ct)
    {
        Directory.CreateDirectory(OutDir);
        var resultPath = Path.Combine(OutDir, "result.json");
        var args = DhcpArgsBuilder.Build(request, OutDir, StopFile, StatePath, reservationsFile: null, libDir: LibDir);

        progress?.Report(new DhcpProgress("listen", 0, 0, 0, "正在监听 DHCP 请求…"));

        var grace = TimeSpan.FromSeconds(request.TimeoutSec + 60);
        var r = await DhcpScriptRun.RunWithProgressAsync(
            _runner, ScriptPath, args, resultPath, Path.Combine(OutDir, "progress.json"), grace, StopFile, progress, ct);
        if (r.Cancelled)
        {
            return null;
        }

        return DhcpOutcomeParser.Parse(r.ResultJson, StatePath);
    }

    /// <summary>清理指定状态文件（还原网络）；调脚本 <c>-Action Cleanup</c>，返回退出码是否为 0（不抛）。</summary>
    public async Task<bool> CleanupAsync(string statePath, CancellationToken ct)
    {
        var args = new[] { "-Action", "Cleanup", "-StatePath", statePath };
        var r = await Task.Run(() => _runner.Run(ScriptPath, args, "", TimeSpan.FromSeconds(60), null, ct), ct);
        return r.ExitCode == 0;
    }
}
