using System.Globalization;
using ServerRestore.Core.Diff;
using ServerRestore.Core.Model;

namespace ServerRestore.Core.Verify;

/// <summary>
/// 规则求值：把"当前快照 vs P0 基线"按 <see cref="RuleSet"/> 判成 <see cref="Verdict"/>。
/// <para>
/// 四条硬约定：
/// 1. 取值一律用根相对扁平键（<see cref="SnapshotFlattener.Flatten"/>），不用差异引擎的域内路径；
/// 2. 判定顺序固定 R2（清空类）→ R1（身份类）→ R3（基线类）→ R4（只记录），同类内保持规则文件顺序；
/// 3. 没采到的项不许当成"相等"：整域为空且 unknowns 提到该域、或 unknowns 覆盖到规则路径时，
///    该规则判 <see cref="RuleStatus.Unverified"/>（例如 BMC 域 users 403 导致整域缺失）；
///    <b>基线侧同样要查</b>——基线没采到这项时"当前有值"不是差异，而是无法比较；
///    两侧都是空串时降级为 <see cref="RuleStatus.Note"/>；
/// 4. 任何一条规则判失败就是 <see cref="Verdict.Fail"/>；没有基线、一条规则都没判、或有未验证的
///    R1/R2/R3 规则时是 <see cref="Verdict.Unverified"/>；只有备注是 <see cref="Verdict.PassWithNotes"/>；
///    当前快照 unknowns 非空时最多也只能到 <see cref="Verdict.PassWithNotes"/>。
/// </para>
/// </summary>
public static class RuleEvaluator
{
    private const string Wildcard = "[*]";

    public static VerifyReport Evaluate(Snapshot actual, Snapshot? baseline, RuleSet rules)
    {
        ArgumentNullException.ThrowIfNull(actual);
        ArgumentNullException.ThrowIfNull(rules);

        var actualFlat = SnapshotFlattener.Flatten(actual);
        var baselineFlat = baseline is null ? null : SnapshotFlattener.Flatten(baseline);
        var diffs = baseline is null
            ? Array.Empty<DiffItem>()
            : DiffEngine.Compare(baseline, actual);

        var evaluated = rules.Rules
            .Select((rule, index) => (Rule: rule, Index: index))
            .OrderBy(item => Rank(item.Rule.Class))
            .ThenBy(item => item.Index)
            .Select(item => (item.Rule, Verdict: EvaluateRule(item.Rule, actual, baseline, actualFlat, baselineFlat)))
            .ToList();

        return new VerifyReport(
            Overall(evaluated, actual, baseline),
            evaluated.Select(item => item.Verdict).ToList(),
            diffs);
    }

    /// <summary>R2 → R1 → R3 → R4 的判定顺序；未知类别排最后（规则文件已校验，不会出现）。</summary>
    private static int Rank(string ruleClass) => ruleClass switch
    {
        "R2" => 0,
        "R1" => 1,
        "R3" => 2,
        "R4" => 3,
        _ => 4,
    };

    /// <summary>R4 只记录：它的备注不改结论（失败仍然会让整体 FAIL）。</summary>
    private static bool Gating(string ruleClass) => ruleClass is "R1" or "R2" or "R3";

    private static Verdict Overall(
        IReadOnlyList<(Rule Rule, RuleVerdict Verdict)> results,
        Snapshot actual,
        Snapshot? baseline)
    {
        // 一条规则都没判（规则文件被清空/解析出空表）：不能落成 PASS
        if (results.Count == 0)
        {
            return Verdict.Unverified;
        }

        if (results.Any(item => item.Verdict.Status == RuleStatus.Fail))
        {
            return Verdict.Fail;
        }

        if (baseline is null)
        {
            return Verdict.Unverified;
        }

        if (results.Any(item => item.Verdict.Status == RuleStatus.Unverified && Gating(item.Rule.Class)))
        {
            return Verdict.Unverified;
        }

        if (results.Any(item => item.Verdict.Status == RuleStatus.Note && Gating(item.Rule.Class)))
        {
            return Verdict.PassWithNotes;
        }

        // unknowns 非空说明有项没采到：最多只能"通过但带备注"，不能给 PASS
        return actual.Meta.Unknowns.Count > 0 ? Verdict.PassWithNotes : Verdict.Pass;
    }

    private static RuleVerdict EvaluateRule(
        Rule rule,
        Snapshot actual,
        Snapshot? baseline,
        IReadOnlyDictionary<string, string> actualFlat,
        IReadOnlyDictionary<string, string>? baselineFlat)
    {
        if (BlindReason(rule, actual, baseline) is { } blind)
        {
            return Status(rule, RuleStatus.Unverified, blind);
        }

        if (rule.Op == RuleOperator.Equals && rule.Expected is null && baselineFlat is null)
        {
            return Status(rule, RuleStatus.Unverified, "没有基线快照，无法比较");
        }

        var paths = Expand(rule.Path, actualFlat, baselineFlat);
        if (paths.Count == 0)
        {
            // 通配路径两侧一个实例都没有（例如机器上根本没有 RAID 卡）：计数类规则天然为 0，其余是"不适用"
            return rule.Op == RuleOperator.CountIsZero
                ? Status(rule, RuleStatus.Pass, null)
                : Status(rule, RuleStatus.Na, $"{rule.Path} 在基线与当前都不存在");
        }

        return Combine(rule, paths.Select(path => EvaluateAt(rule, path, actualFlat, baselineFlat)).ToList());
    }

    private static RuleVerdict EvaluateAt(
        Rule rule,
        string path,
        IReadOnlyDictionary<string, string> actualFlat,
        IReadOnlyDictionary<string, string>? baselineFlat)
    {
        var actual = Read(actualFlat, path, rule.Exclude);
        if (actual.Kind == TargetKind.Missing)
        {
            // 基线也没有这一项 = "不适用"；基线有而当前没有才按 onMissing 处理（如网卡全丢 → FAIL）
            return baselineFlat is not null && Read(baselineFlat, path, rule.Exclude).Kind == TargetKind.Missing
                ? Status(rule, RuleStatus.Na, $"{path} 在基线与当前都不存在")
                : Missing(rule, $"当前快照没有 {path}");
        }

        return rule.Op switch
        {
            RuleOperator.Equals => CompareEquals(rule, path, actual, baselineFlat),
            RuleOperator.IsEmpty => actual.IsEmpty
                ? Status(rule, RuleStatus.Pass, null)
                : Failed(rule, $"{path} 应为空，实际 {Describe(actual)}"),
            RuleOperator.CountIsZero => CountIsZero(rule, path, actual, baselineFlat),
            RuleOperator.Exists => Status(rule, RuleStatus.Pass, null),
            _ => throw new ArgumentOutOfRangeException(nameof(rule), rule.Op, "未知的规则算子"),
        };
    }

    /// <summary>
    /// "必须归零"类：先看基线同路径的计数。P0 基线本身就不为 0 时，这条清空判据不适用，
    /// 只能判 <see cref="RuleStatus.Unverified"/>——否则"恢复成功"会被自己判成 FAIL。
    /// </summary>
    private static RuleVerdict CountIsZero(
        Rule rule,
        string path,
        Target actual,
        IReadOnlyDictionary<string, string>? baselineFlat)
    {
        if (baselineFlat is not null && Read(baselineFlat, path, rule.Exclude).Count > 0)
        {
            return Status(
                rule,
                RuleStatus.Unverified,
                $"{path} 的 P0 基线本身不为 0（{Read(baselineFlat, path, rule.Exclude).Count} 项），" +
                "R2 清空判定不适用；请重建干净的 P0 基线，或改走 R3 基线比对");
        }

        return actual.Count == 0
            ? Status(rule, RuleStatus.Pass, null)
            : Failed(rule, $"{path} 应为 0 项，实际 {actual.Count} 项");
    }

    /// <summary>
    /// 相等判定：<see cref="Rule.Expected"/> 是字面量就与字面量比，是 null 就与基线同路径的值/子树比。
    /// 基线没有这一项、当前却有值（版本新增/多出的实例）只能记备注，不能判失败也不能当成"不适用"；
    /// 两侧都没有时走 <see cref="EvaluateAt"/> 的"不适用"分支。两侧都空串说明都没采到，也不能算相等。
    /// </summary>
    private static RuleVerdict CompareEquals(
        Rule rule,
        string path,
        Target actual,
        IReadOnlyDictionary<string, string>? baselineFlat)
    {
        var expected = rule.Expected is null
            ? Read(baselineFlat!, path, rule.Exclude)
            : Target.ScalarValue(rule.Expected);

        if (expected.Kind == TargetKind.Missing)
        {
            return Status(rule, RuleStatus.Note, $"{path} 基线无此项（当前多出/版本新增）");
        }

        if (actual.Kind == TargetKind.Scalar && expected.Kind == TargetKind.Scalar &&
            actual.Scalar!.Length == 0 && expected.Scalar!.Length == 0)
        {
            return Status(rule, RuleStatus.Note, $"{path} 两侧均为空串（未采到），无法判定");
        }

        return Same(actual, expected)
            ? Status(rule, RuleStatus.Pass, null)
            : Failed(rule, $"{path} 期望 {Describe(expected)}，实际 {Describe(actual)}");
    }

    /// <summary>
    /// 未验证判定：整域没有数据且 unknowns 提到该域（BMC 域 users 403 会让整域为空，不可拆），
    /// 或 unknowns 的首个 token 正好覆盖该规则路径（如 <c>identity.cpus 为空</c> 覆盖 CPU 核数规则）。
    /// <para>
    /// 基线侧同样要查：基线没采到这项时，"当前有值"不是差异，而是无从比较——必须判
    /// <see cref="RuleStatus.Unverified"/>，不能引成 FAIL。
    /// </para>
    /// </summary>
    private static string? BlindReason(Rule rule, Snapshot actual, Snapshot? baseline)
    {
        if (BlindOn(rule, actual) is { } actualBlind)
        {
            return actualBlind;
        }

        return baseline is not null && BlindOn(rule, baseline) is { } baselineBlind
            ? $"基线没有采到这项，无法比较：{baselineBlind}"
            : null;
    }

    /// <summary>某一侧（当前快照或基线）在某条规则上是否"没采到"。</summary>
    private static string? BlindOn(Rule rule, Snapshot snapshot)
    {
        var domain = Domain(rule.Path);
        if (!DomainHasData(snapshot, domain) &&
            FirstUnknown(snapshot, unknown => IsUnder(Token(unknown), domain)) is { } domainUnknown)
        {
            return $"{domain} 域没有采到数据（{domainUnknown}）";
        }

        return FirstUnknown(snapshot, unknown => Covers(Token(unknown), rule.Path)) is { } fieldUnknown
            ? $"{rule.Path} 没有采到数据（{fieldUnknown}）"
            : null;
    }

    private static string? FirstUnknown(Snapshot snapshot, Func<string, bool> predicate) =>
        snapshot.Meta.Unknowns.FirstOrDefault(predicate);

    private static string Domain(string path)
    {
        var dot = path.IndexOf('.', StringComparison.Ordinal);
        return dot < 0 ? path : path[..dot];
    }

    /// <summary>unknowns 每条形如 <c>bmc.users 不可读：…</c>，首个空白前的 token 就是取值位置。</summary>
    private static string Token(string unknown)
    {
        var space = unknown.IndexOf(' ', StringComparison.Ordinal);
        return space < 0 ? unknown : unknown[..space];
    }

    private static bool IsUnder(string token, string domain) =>
        token.Equals(domain, StringComparison.Ordinal) ||
        token.StartsWith(domain + ".", StringComparison.Ordinal);

    private static bool Covers(string token, string path) => Tokens(token).Any(candidate =>
        candidate.Equals(path, StringComparison.Ordinal) ||
        path.StartsWith(candidate + ".", StringComparison.Ordinal) ||
        path.StartsWith(candidate + "[", StringComparison.Ordinal));

    /// <summary>
    /// 采集器写的 unknowns 用的是域内字段名（<c>identity.cpu_count</c>、<c>raid.controller</c>），
    /// 规则路径用的是扁平键（<c>identity.cpus[0].count</c>、<c>raid.controllers[0].model</c>）；
    /// 这里把 token 归一成规则侧的前缀，否则"没采到"会被判成值变了。
    /// </summary>
    private static IReadOnlyList<string> Tokens(string token) => token switch
    {
        "identity.cpu_count" => [token, "identity.cpus"],
        "raid.controller" => [token, "raid.controllers"],
        "raid.volumes" => [token, "raid.controllers"],
        "raid.storage" => [token, "raid.controllers"],
        _ => [token],
    };

    /// <summary>该域是否采到了任何数据；空 + unknowns 提到它，才说明是"整域没采到"而不是"真的是空"。</summary>
    private static bool DomainHasData(Snapshot actual, string domain) => domain switch
    {
        "identity" => actual.Identity.Vendor.Length > 0 ||
                      actual.Identity.Model.Length > 0 ||
                      actual.Identity.SerialNumber.Length > 0 ||
                      actual.Identity.Cpus.Count > 0 ||
                      actual.Identity.Nics.Count > 0,
        "firmware" => actual.Firmware.Bios.Length > 0 || actual.Firmware.Bmc.Length > 0,
        "bios" => actual.Bios.BootMode is not null ||
                  actual.Bios.SecureBoot is not null ||
                  actual.Bios.Attributes.Count > 0,
        "boot" => actual.Boot.Mode is not null ||
                  actual.Boot.Order.Count > 0 ||
                  actual.Boot.Entries.Count > 0,
        "raid" => actual.Raid.Controllers.Count > 0,
        "bmc" => actual.Bmc.Users.Count > 0 ||
                 actual.Bmc.Services.Count > 0 ||
                 actual.Bmc.Network.Ip.Length > 0 ||
                 actual.Bmc.Network.Dhcp,
        _ => true,
    };

    /// <summary>
    /// 展开规则路径里的通配下标：<c>raid.controllers[*].vds</c> → 两侧出现过的每个控制器下标。
    /// 一个实例都没有时返回空列表（由调用方按"天然为 0 / 不存在"处理）。
    /// </summary>
    private static IReadOnlyList<string> Expand(
        string path,
        IReadOnlyDictionary<string, string> actualFlat,
        IReadOnlyDictionary<string, string>? baselineFlat)
    {
        var marker = path.IndexOf(Wildcard, StringComparison.Ordinal);
        if (marker < 0)
        {
            return [path];
        }

        var prefix = path[..marker];
        var suffix = path[(marker + Wildcard.Length)..];
        var indices = Indices(actualFlat, prefix)
            .Union(baselineFlat is null ? Enumerable.Empty<int>() : Indices(baselineFlat, prefix))
            .OrderBy(index => index)
            .ToList();
        if (indices.Count == 0)
        {
            return [];
        }

        var paths = new List<string>();
        foreach (var index in indices)
        {
            var concrete = string.Concat(
                prefix,
                "[",
                index.ToString(CultureInfo.InvariantCulture),
                "]",
                suffix);
            paths.AddRange(Expand(concrete, actualFlat, baselineFlat));
        }

        return paths;
    }

    /// <summary>扁平字典里 <c>prefix[下标]</c> 出现过的全部下标。</summary>
    private static IEnumerable<int> Indices(IReadOnlyDictionary<string, string> flat, string prefix)
    {
        var head = prefix + "[";
        foreach (var key in flat.Keys)
        {
            if (!key.StartsWith(head, StringComparison.Ordinal))
            {
                continue;
            }

            // 从 head 之后找右括号：多级通配（raid.controllers[0].vds[0]）里更靠前的括号属于上一层
            var close = key.IndexOf(']', head.Length);
            if (close > head.Length &&
                int.TryParse(
                    key.AsSpan(head.Length, close - head.Length),
                    NumberStyles.None,
                    CultureInfo.InvariantCulture,
                    out var index))
            {
                yield return index;
            }
        }
    }

    /// <summary>读一个目标：标量（含空串与 <c>&lt;none&gt;</c>）、集合（有子键）、或不存在。</summary>
    /// <param name="exclude">规则声明的排除表：命中的子键不参与比较（见 <see cref="Rule.Exclude"/>）。</param>
    private static Target Read(
        IReadOnlyDictionary<string, string> flat,
        string path,
        IReadOnlyList<string>? exclude = null)
    {
        if (flat.TryGetValue(path, out var scalar))
        {
            return Target.ScalarValue(scalar);
        }

        var children = Children(flat, path, exclude);
        return children.Count == 0 ? Target.Missing : new Target(TargetKind.Collection, null, children);
    }

    /// <summary>
    /// 取 <paramref name="path"/> 下的直接子键（相对键，如 <c>[0].vds[0].level</c>、<c>.ip</c>），
    /// 命中 <paramref name="exclude"/> 的子键直接跳过。
    /// </summary>
    private static IReadOnlyDictionary<string, string> Children(
        IReadOnlyDictionary<string, string> flat,
        string path,
        IReadOnlyList<string>? exclude)
    {
        var children = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var (key, value) in flat)
        {
            if (key.Length <= path.Length || !key.StartsWith(path, StringComparison.Ordinal))
            {
                continue;
            }

            if (key[path.Length] is ('.' or '[') && !Excluded(key[path.Length..], exclude))
            {
                children[key[path.Length..]] = value;
            }
        }

        return children;
    }

    /// <summary>
    /// 子键是否被排除表命中：<c>BootOrder*</c> 命中 <c>.BootOrder1</c>，<c>BootMode</c> 只命中同名字键。
    /// 比较的是去掉前导 <c>.</c>/<c>[</c> 的名字。
    /// </summary>
    private static bool Excluded(string relativeKey, IReadOnlyList<string>? exclude)
    {
        if (exclude is not { Count: > 0 })
        {
            return false;
        }

        var name = relativeKey.TrimStart('.', '[');
        return exclude.Any(pattern => pattern.EndsWith('*')
            ? name.StartsWith(pattern[..^1], StringComparison.Ordinal)
            : name.Equals(pattern, StringComparison.Ordinal));
    }

    private static bool Same(Target actual, Target expected) =>
        actual.Kind == TargetKind.Scalar && expected.Kind == TargetKind.Scalar
            ? string.Equals(actual.Scalar, expected.Scalar, StringComparison.Ordinal)
            : actual.Kind == TargetKind.Collection &&
              expected.Kind == TargetKind.Collection &&
              actual.Children.Count == expected.Children.Count &&
              actual.Children.All(child =>
                  expected.Children.TryGetValue(child.Key, out var value) &&
                  string.Equals(child.Value, value, StringComparison.Ordinal));

    private static string Describe(Target target) => target.Kind switch
    {
        TargetKind.Scalar => $"“{target.Scalar}”",
        TargetKind.Collection => $"{target.Count} 项",
        _ => "不存在",
    };

    /// <summary>
    /// 造一条结论：除了 id/状态/说明，还把规则作者写的类别、期望值与说明带出去，
    /// 报告层就不用按 id 前缀猜"这条规则在要求什么"。
    /// </summary>
    private static RuleVerdict Status(Rule rule, string status, string? message) =>
        new(rule.Id, status, message, rule.Class, rule.Expected, rule.Message);

    /// <summary>缺项按 <see cref="Rule.OnMissing"/> 处理（例如 OS 规则在 M1 一律降级为备注）。</summary>
    private static RuleVerdict Missing(Rule rule, string message) => rule.OnMissing switch
    {
        RuleStatus.Fail => Status(rule, RuleStatus.Fail, message),
        RuleStatus.Na => Status(rule, RuleStatus.Na, message),
        _ => Status(rule, RuleStatus.Note, message),
    };

    /// <summary>不满足按 <see cref="Rule.OnFail"/> 处理（<c>Note</c> 用于"允许差异"类）。</summary>
    private static RuleVerdict Failed(Rule rule, string message) =>
        rule.OnFail == RuleStatus.Note
            ? Status(rule, RuleStatus.Note, message)
            : Status(rule, RuleStatus.Fail, message);

    /// <summary>通配路径的多条结论合成一条：Fail &gt; Unverified &gt; Note &gt; Na &gt; Pass。</summary>
    private static RuleVerdict Combine(Rule rule, IReadOnlyList<RuleVerdict> verdicts)
    {
        if (verdicts.Count == 1)
        {
            return verdicts[0];
        }

        foreach (var status in new[] { RuleStatus.Fail, RuleStatus.Unverified, RuleStatus.Note, RuleStatus.Na })
        {
            if (verdicts.FirstOrDefault(verdict => verdict.Status == status) is { } hit)
            {
                return hit with { RuleId = rule.Id };
            }
        }

        return Status(rule, RuleStatus.Pass, null);
    }

    private enum TargetKind
    {
        Missing,
        Scalar,
        Collection
    }

    /// <summary>规则取值目标。集合的 <see cref="Children"/> 是相对子键，便于整体比子树（不含数组下标重排）。</summary>
    private sealed record Target(
        TargetKind Kind,
        string? Scalar,
        IReadOnlyDictionary<string, string> Children)
    {
        private static readonly IReadOnlyDictionary<string, string> NoChildren =
            new Dictionary<string, string>(StringComparer.Ordinal);

        public static Target Missing { get; } = new(TargetKind.Missing, null, NoChildren);

        public static Target ScalarValue(string value) => new(TargetKind.Scalar, value, NoChildren);

        /// <summary>空串与 <c>&lt;none&gt;</c> 占位都算"空"。</summary>
        public bool IsEmpty => Kind == TargetKind.Scalar
            ? Scalar!.Length == 0 || Scalar == SnapshotFlattener.NonePlaceholder
            : Children.Count == 0;

        /// <summary>集合元素个数：标量占位 0、普通标量 1、集合按直接下标/子键去重计数。</summary>
        public int Count => Kind switch
        {
            TargetKind.Scalar => Scalar == SnapshotFlattener.NonePlaceholder ? 0 : 1,
            TargetKind.Collection => Children.Keys.Select(Head).Distinct(StringComparer.Ordinal).Count(),
            _ => 0,
        };

        /// <summary>相对键的第一段：<c>[0].vds[0].level</c> → <c>[0]</c>、<c>.ip</c> → <c>.ip</c>。</summary>
        private static string Head(string key)
        {
            if (key[0] == '[')
            {
                var close = key.IndexOf(']', StringComparison.Ordinal);
                return close < 0 ? key : key[..(close + 1)];
            }

            var end = key.IndexOfAny(['.', '['], 1);
            return end < 0 ? key : key[..end];
        }
    }
}
