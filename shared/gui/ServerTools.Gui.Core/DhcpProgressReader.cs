using System.Text;
using System.Text.Json;

namespace ServerTools.Gui.Core;

/// <summary>
/// 读取脚本写出的进度文件（<c>&lt;OutDir&gt;\progress.json</c>，camelCase：<c>phase/elapsedSec/packets/leases/message</c>）。
/// 文件缺失/为空/JSON 损坏/关键字段缺失一律返回 <c>null</c>，绝不抛出。
/// </summary>
public static class DhcpProgressReader
{
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNameCaseInsensitive = true,
    };

    /// <summary>读取并解析进度文件；任何异常或缺失都返回 <c>null</c>。</summary>
    public static DhcpProgress? Read(string progressPath)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(progressPath) || !File.Exists(progressPath)) { return null; }

            var json = File.ReadAllText(progressPath, Encoding.UTF8);
            if (string.IsNullOrWhiteSpace(json)) { return null; }

            var progress = JsonSerializer.Deserialize<DhcpProgress>(json, Options);
            return string.IsNullOrWhiteSpace(progress?.Phase) ? null : progress;
        }
        catch
        {
            return null;
        }
    }
}
