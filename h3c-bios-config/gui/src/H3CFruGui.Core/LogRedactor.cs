namespace H3CFruGui.Core;

/// <summary>
/// 日志流打码：与 <see cref="FruArgsBuilder.Redact"/> 同一正则族，专用于 ps1 stdout 流入行再打码
/// （防脚本回显 -Pass / -IpmiPass 密码）。职责区分：Builder.Redact 用于命令预览 / cmdlog 落盘；
/// RedactLine 用于日志流——行为等价，直接复用 Builder.Redact。
/// </summary>
public static class LogRedactor
{
    /// <summary>打码流入行中的 -Pass / -IpmiPass 及其值 → ***；无密码行原样返回。</summary>
    public static string RedactLine(string line) => FruArgsBuilder.Redact(line);
}
