using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using ServerTools.Gui.Core;

namespace H3CConfigGui.Core;

/// <summary>
/// BIOS Config 的 DHCP 发现服务：拼参数 → 提权运行共享脚本 <c>discovery\Invoke-HdmDhcpDiscovery.ps1</c> → 解析结果。
/// 仅依赖共享 Core 模型与 <see cref="IElevatedScriptRunner"/> 抽象，不引用 WPF，便于 <c>net8.0</c> 测试工程引用。
/// 口令仅随 <see cref="DhcpDiscoverRequest"/> 内存传递，绝不落盘/写日志。
/// </summary>
public sealed class ConfigDhcpDiscoverService : IDhcpDiscoverService
{
    private readonly string _scriptsDir;
    private readonly IElevatedScriptRunner _runner;

    public ConfigDhcpDiscoverService(string scriptsDir, IElevatedScriptRunner? runner = null)
    {
        _scriptsDir = scriptsDir ?? throw new ArgumentNullException(nameof(scriptsDir));
        _runner = runner ?? new DefaultElevatedScriptRunner();
        ScriptPath = Path.Combine(_scriptsDir, "discovery", "Invoke-HdmDhcpDiscovery.ps1");
    }

    /// <summary>绝对路径：<c>&lt;scriptsDir&gt;\discovery\Invoke-HdmDhcpDiscovery.ps1</c>。</summary>
    public string ScriptPath { get; }

    /// <summary>
    /// 执行一次 DHCP 发现：临时目录拼参数 → 提权运行脚本 → 结果经共享解析器转为契约结果。
    /// 运行期间每 ~200ms 轮询 <c>&lt;outDir&gt;\progress.json</c>，经 <see cref="DhcpProgressReader"/> 回报真实进度（spec §7.5）。
    /// 取消（UAC 取消或调用方取消）返回 <c>null</c>；超时且无 result 时解析自然返回 <c>null</c>。
    /// grace 取「监听窗口 <c>TimeoutSec</c> + 60s 探测/还原预算」，避免截断监听窗口。
    /// </summary>
    public async Task<DhcpDiscoverOutcome?> DiscoverAsync(
        DhcpDiscoverRequest request, IProgress<DhcpProgress>? progress, CancellationToken ct)
    {
        var outDir = Path.Combine(Path.GetTempPath(), "hdm-dhcp-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(outDir);

        var stopFile = Path.Combine(outDir, "stop.flag");
        var statePath = Path.Combine(outDir, "dhcp-state.json");
        var resultPath = Path.Combine(outDir, "result.json");

        var args = DhcpArgsBuilder.Build(request, outDir, stopFile, statePath, reservationsFile: null, libDir: _scriptsDir);

        progress?.Report(new DhcpProgress("listen", 0, 0, 0, "正在监听 DHCP 请求…"));

        var grace = TimeSpan.FromSeconds(request.TimeoutSec + 60);
        var r = await DhcpScriptRun.RunWithProgressAsync(
            _runner, ScriptPath, args, resultPath, Path.Combine(outDir, "progress.json"), grace, stopFile, progress, ct);
        if (r.Cancelled)
        {
            return null;
        }

        return DhcpOutcomeParser.Parse(r.ResultJson, statePath);
    }

    /// <summary>清理指定状态文件（还原网络）；调脚本 <c>-Action Cleanup</c>，返回退出码是否为 0（不抛）。</summary>
    public async Task<bool> CleanupAsync(string statePath, CancellationToken ct)
    {
        var args = new[] { "-Action", "Cleanup", "-StatePath", statePath };
        var r = await Task.Run(() => _runner.Run(ScriptPath, args, "", TimeSpan.FromSeconds(60), null, ct), ct);
        return r.ExitCode == 0;
    }
}
