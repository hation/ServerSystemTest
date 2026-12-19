using ServerRestore.Core.Diff;

namespace ServerRestore.Core.Verify;

/// <summary>
/// 四档结论。设计底线：采不到只能用 <see cref="Unverified"/>，<b>禁止用 PASS 兜底</b>。
/// </summary>
public enum Verdict
{
    /// <summary>R1/R2/R3 全中，无未采到的项。</summary>
    Pass,

    /// <summary>没有失败项，但有可归因的差异或缺项（记备注）。</summary>
    PassWithNotes,

    /// <summary>R2 不中、R1 变了、R3 出现不可归因差异，或 R4 规则判失败。</summary>
    Fail,

    /// <summary>没有基线，或关键域没采到，无法判定。</summary>
    Unverified
}

/// <summary>单条规则的结论状态。后两个是"没判成"：<see cref="Na"/> 不适用、<see cref="Unverified"/> 采不到。</summary>
public static class RuleStatus
{
    public const string Pass = "Pass";
    public const string Fail = "Fail";
    public const string Note = "Note";
    public const string Na = "Na";
    public const string Unverified = "Unverified";
}

/// <summary>一条规则的判定结果：规则 id、结论状态与给人看的说明。</summary>
public sealed record RuleVerdict(string RuleId, string Status, string? Message);

/// <summary>
/// 一次校验的结果：四档结论、逐条规则的判定，以及与基线比对出的差异（无基线时为空）。
/// </summary>
public sealed record VerifyReport(
    Verdict Overall,
    IReadOnlyList<RuleVerdict> Results,
    IReadOnlyList<DiffItem> Diffs);
