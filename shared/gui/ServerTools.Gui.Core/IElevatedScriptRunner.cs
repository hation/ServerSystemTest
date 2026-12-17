using System;
using System.Collections.Generic;
using System.Threading;

namespace ServerTools.Gui.Core;

/// <summary>提权脚本执行器抽象（便于服务单测注入假实现）。</summary>
public interface IElevatedScriptRunner
{
    ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
        TimeSpan grace, string? stopFile, CancellationToken ct);
}

/// <summary>默认实现：直接转发 <see cref="ElevatedScriptRunner.Run"/>。</summary>
public sealed class DefaultElevatedScriptRunner : IElevatedScriptRunner
{
    public ElevatedRunResult Run(string scriptPath, IReadOnlyList<string> args, string resultPath,
        TimeSpan grace, string? stopFile, CancellationToken ct)
        => ElevatedScriptRunner.Run(scriptPath, args, resultPath, grace, stopFile, ct);
}
