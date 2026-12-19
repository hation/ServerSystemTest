using ServerRestore.Core.Probe;

namespace ServerRestoreGui;

/// <summary>探测报告的人话摘要：连不上/品牌不识/定位失败时给用户看的第一条原因。</summary>
internal static class ProbeText
{
    public static string FirstReason(ProbeReport report) =>
        report.Capabilities
            .Select(capability => capability.Reason)
            .FirstOrDefault(reason => !string.IsNullOrWhiteSpace(reason))
        ?? "未能识别该机器的品牌（检查 brands 目录是否随程序发布）";
}
