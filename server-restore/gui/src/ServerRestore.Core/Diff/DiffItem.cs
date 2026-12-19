namespace ServerRestore.Core.Diff;

/// <summary>一条差异的种类：值变了、只在基线有、只在当前有。</summary>
public enum DiffKind
{
    /// <summary>两侧都有该路径，但值不同。</summary>
    Changed,

    /// <summary>基线有、当前没有：该项消失了（还原遗漏最常藏在这里）。</summary>
    MissingInActual,

    /// <summary>当前有、基线没有：多出来的项。</summary>
    MissingInBaseline
}

/// <summary>
/// 一条差异。<paramref name="Domain"/> 是域（<c>meta</c>/<c>identity</c>/<c>firmware</c>/<c>bios</c>/
/// <c>boot</c>/<c>raid</c>/<c>bmc</c>），<paramref name="Path"/> 是域内路径
/// （<paramref name="Domain"/> + <c>"."</c> + <paramref name="Path"/> 即扁平键，如 <c>raid</c> + <c>controllers[0].vds[0].level</c>）。
/// 缺失一侧的值为 <see langword="null"/>；空集合一侧的值是 <c>&lt;none&gt;</c>。
/// </summary>
public sealed record DiffItem(string Domain, string Path, string? Baseline, string? Actual, DiffKind Kind);
