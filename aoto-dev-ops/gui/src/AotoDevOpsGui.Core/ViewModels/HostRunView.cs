using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.ViewModels;

/// <summary>
/// 执行页结果表的单行视图：合并计划、status 与 journal 三个来源。
/// 所有展示文本都已脱敏；缺失的开始/结束时间与证据统一显示为 <c>-</c>。
/// </summary>
public sealed class HostRunView
{
    private const string Placeholder = "-";

    public string Ip { get; init; } = Placeholder;

    public string Hostname { get; init; } = Placeholder;

    /// <summary>原始状态值，例如 <c>DONE_UNVERIFIED</c>。</summary>
    public string State { get; init; } = string.Empty;

    /// <summary>状态的中文展示文本。</summary>
    public string StateText { get; init; } = Placeholder;

    public string Attempts { get; init; } = Placeholder;

    public string StartedAt { get; init; } = Placeholder;

    public string FinishedAt { get; init; } = Placeholder;

    public string Evidence { get; init; } = Placeholder;

    public string Reason { get; init; } = Placeholder;

    public bool IsFailed { get; init; }

    public bool IsUnverified { get; init; }

    /// <summary>
    /// 合并顺序：状态/尝试次数/主机名/原因优先取 <paramref name="status"/>，
    /// 时间与证据优先取 <paramref name="journal"/>（status 不返回这些字段），最后回落到计划。
    /// </summary>
    public static HostRunView From(PlanHost? planHost, StatusHostResult? status, JournalEntry? journal)
    {
        var state = FirstNonEmpty(status?.State, journal?.State, planHost?.State);
        var attempts = status is not null && status.Attempts > 0
            ? status.Attempts
            : journal is not null && journal.Attempt > 0
                ? journal.Attempt
                : planHost?.Attempts ?? 0;
        var reason = LogRedactor.Redact(
            FirstNonEmpty(status?.Reason, journal?.Reason, planHost?.Reason));
        var evidence = LogRedactor.Redact(
            FirstNonEmpty(journal?.Evidence, planHost?.Evidence));

        return new HostRunView
        {
            Ip = FirstNonEmpty(planHost?.Ip, status?.Ip, journal?.Ip, Placeholder),
            Hostname = FirstNonEmpty(status?.Hostname, planHost?.Hostname, Placeholder),
            State = state,
            StateText = MapState(state),
            Attempts = attempts > 0 ? attempts.ToString() : Placeholder,
            StartedAt = FirstNonEmpty(journal?.StartedAt, planHost?.StartedAt, Placeholder),
            FinishedAt = FirstNonEmpty(journal?.FinishedAt, planHost?.FinishedAt, Placeholder),
            Evidence = evidence.Length == 0 ? Placeholder : evidence,
            Reason = reason.Length == 0 ? Placeholder : reason,
            IsFailed = state.StartsWith("FAILED", StringComparison.OrdinalIgnoreCase),
            IsUnverified = state.StartsWith("DONE_UNVERIFIED", StringComparison.OrdinalIgnoreCase),
        };
    }

    private static string MapState(string state)
    {
        if (string.IsNullOrWhiteSpace(state))
        {
            return Placeholder;
        }

        return state.Trim().ToUpperInvariant() switch
        {
            "DONE_UNVERIFIED" => "完成（未验证）",
            "DONE" => "完成",
            "FAILED" => "失败",
            "INSTALLING" => "安装中",
            "PENDING" => "待安装",
            "SKIPPED" => "跳过",
            "CLEANED" => "已清理",
            _ => state,
        };
    }

    private static string FirstNonEmpty(params string?[] values)
    {
        foreach (var value in values)
        {
            if (!string.IsNullOrWhiteSpace(value))
            {
                return value.Trim();
            }
        }

        return string.Empty;
    }
}
