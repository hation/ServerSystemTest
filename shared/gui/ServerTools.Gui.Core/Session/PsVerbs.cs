namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 常驻会话的动词表（纯常量 + 判定，不含任何执行逻辑）。
/// <para><b>权威源是 ps1 侧</b> <c>Session-Host.ps1</c> 的 <c>Get-PsiVerbSpec</c>：本表只是它在 C# 侧的镜像，
/// 新增/改名动词必须先改 ps1，再来同步这里（并以 <c>PsVerbsTests</c> 的逐个动词断言兜住漂移）。
/// 这张表是 GUI 侧唯一「哪些动作能被会话执行 / 哪些可以安全重放」的判断依据。</para>
/// <para><b>匹配严格度方向</b>：本表用 <see cref="StringComparer.Ordinal"/>（大小写敏感），
/// 而 ps1 的 <c>switch -eq</c> 与 hashtable 查找是<b>大小写不敏感</b>的。所以本侧是更严格的一方：
/// 大小写写错的动作在 ps1 侧仍能执行，在本侧却会被判「未知 / 不可重放」。
/// 这个不对称是刻意的——<b>宁可少重放，不可多重放</b>（把写动作误判成可重放会重复写主机）。</para>
/// </summary>
public static class PsVerbs
{
    /// <summary>读取 FRU 字段。</summary>
    public const string FruShow = "fru.Show";

    /// <summary>写入 FRU 字段（写动作）。</summary>
    public const string FruSet = "fru.Set";

    /// <summary>列出 FRU 可编辑项。</summary>
    public const string FruList = "fru.List";

    /// <summary>预览 BIOS 配置变更（只读）。</summary>
    public const string BiosPreview = "bios.Preview";

    /// <summary>下发 BIOS 配置（写动作）。</summary>
    public const string BiosApply = "bios.Apply";

    /// <summary>列出 BIOS 配置目录（纯本地，唯一 <c>NeedsHost=false</c> 的动词）。</summary>
    public const string BiosListCatalog = "bios.ListCatalog";

    /// <summary>采集配置快照（只读）。</summary>
    public const string SnapshotSnapshot = "snapshot.Snapshot";

    /// <summary>恢复配置快照（写动作）。</summary>
    public const string SnapshotRestore = "snapshot.Restore";

    /// <summary>校验配置快照（只读）。</summary>
    public const string SnapshotVerify = "snapshot.Verify";

    /// <summary>全部动作动词（不含保留动作 <c>cancel</c>/<c>close</c>）；与 ps1 侧同样共 9 个。</summary>
    public static readonly IReadOnlyList<string> All = new[]
    {
        FruShow, FruSet, FruList, BiosPreview, BiosApply, BiosListCatalog, SnapshotSnapshot, SnapshotRestore,
        SnapshotVerify,
    };

    /// <summary>
    /// 只读且可安全重放的动词集合（与 ps1 侧 <c>ReadOnly = $true</c> 的 6 个动词一一对应）。
    /// 只有集合内的动作允许在 <c>EHOSTDOWN</c>/<c>ETIMEOUT</c> 后重启重放；
    /// 写动作（<c>fru.Set</c>/<c>bios.Apply</c>/<c>snapshot.Restore</c>）一律不重放——
    /// 重复写入主机造成的后果比「让用户重试」严重得多。
    /// </summary>
    private static readonly HashSet<string> ReadOnlyVerbs = new(StringComparer.Ordinal)
    {
        FruShow, FruList, BiosPreview, BiosListCatalog, SnapshotSnapshot, SnapshotVerify,
    };

    private static readonly HashSet<string> KnownVerbs = new(All, StringComparer.Ordinal);

    /// <summary>是否为已知动作动词（<see cref="StringComparer.Ordinal"/>，比 ps1 的大小写不敏感匹配更严格）。</summary>
    public static bool IsKnown(string? action) => action is not null && KnownVerbs.Contains(action);

    /// <summary>是否为只读且可重放的动词。<c>cancel</c>/<c>close</c> 与未知动作一律返回 <c>false</c>。</summary>
    public static bool IsReadOnly(string? action) => action is not null && ReadOnlyVerbs.Contains(action);
}
