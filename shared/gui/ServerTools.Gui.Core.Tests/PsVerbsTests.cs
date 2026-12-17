using System.Linq;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// <see cref="PsVerbs"/> 与 ps1 侧 <c>h3c-bios-config\scripts\Session-Host.ps1</c> 动词表的一致性用例。
/// <para><b>为什么逐个动词断言</b>：只断言「数量对」挡不住「删一个、补一个」的漂移——复审反证过：
/// 把 <c>snapshot.Snapshot</c> 从只读集合里删掉，原有用例全绿。ps1 的 <c>Get-PsiVerbSpec</c> 是唯一权威，
/// 本文件就是它在 C# 侧的「抄写核对表」：ps1 改了动词表，这里必须先跟着改，否则编译不过。</para>
/// </summary>
public sealed class PsVerbsTests
{
    /// <summary>ps1 侧 <c>Get-PsiVerbSpec</c> 的全部动作动词（9 个，不含保留动作 <c>cancel</c>/<c>close</c>）。</summary>
    private static readonly string[] Ps1AllVerbs =
    {
        "fru.Show", "fru.Set", "fru.List",
        "bios.Preview", "bios.Apply", "bios.ListCatalog",
        "snapshot.Snapshot", "snapshot.Restore", "snapshot.Verify",
    };

    /// <summary>ps1 侧 <c>ReadOnly = $true</c> 的 6 个动词（可安全重启重放）。</summary>
    private static readonly string[] Ps1ReadOnlyVerbs =
    {
        "fru.Show", "fru.List", "bios.Preview", "bios.ListCatalog", "snapshot.Snapshot", "snapshot.Verify",
    };

    /// <summary><see cref="PsVerbs.All"/> 必须恰好等于 ps1 的 9 个动词：不多（会接受 ps1 不认的动作）、不少（会漏掉可复用动作）。</summary>
    [Fact]
    public void All_恰好等于ps1的9个动词()
    {
        Assert.Equal(Ps1AllVerbs.Length, PsVerbs.All.Count);

        foreach (var verb in Ps1AllVerbs)
        {
            Assert.Contains(verb, PsVerbs.All);
            Assert.True(PsVerbs.IsKnown(verb), $"ps1 认得的动作 {verb} 在 C# 侧也必须已知。");
        }

        // 逐个动词双向对齐（顺序不敏感）：任一元素被替换都会在这里失败
        Assert.Equal(
            Ps1AllVerbs.OrderBy(v => v, StringComparer.Ordinal),
            PsVerbs.All.OrderBy(v => v, StringComparer.Ordinal));
    }

    /// <summary>
    /// 只读集合必须恰好等于 ps1 侧 <c>ReadOnly = $true</c> 的 6 个：
    /// 少一个 → 只读动作失去重启重放能力（可用性下降）；多一个 → 写动作被重放（数据事故）。
    /// </summary>
    [Fact]
    public void ReadOnlyVerbs_恰好等于ps1的6个只读动词()
    {
        var readOnlyInCSharp = Ps1AllVerbs.Where(PsVerbs.IsReadOnly).ToArray();

        Assert.Equal(Ps1ReadOnlyVerbs.Length, readOnlyInCSharp.Length);
        foreach (var verb in Ps1ReadOnlyVerbs)
        {
            Assert.True(PsVerbs.IsReadOnly(verb), $"ps1 侧 {verb} 为只读，C# 侧必须允许重放。");
        }

        Assert.Equal(
            Ps1ReadOnlyVerbs.OrderBy(v => v, StringComparer.Ordinal),
            readOnlyInCSharp.OrderBy(v => v, StringComparer.Ordinal));
    }

    /// <summary>写动作逐个断言「不可重放」——这几个错了就是重复写主机，后果不可逆，因此逐个写死。</summary>
    [Fact]
    public void 写动作逐个断言不可重放()
    {
        Assert.False(PsVerbs.IsReadOnly(PsVerbs.FruSet));
        Assert.False(PsVerbs.IsReadOnly(PsVerbs.BiosApply));
        Assert.False(PsVerbs.IsReadOnly(PsVerbs.SnapshotRestore));

        // 保留动作不是「动作动词」：即使被传来也一律按不可重放处理
        Assert.False(PsVerbs.IsKnown(SessionProtocol.ActionCancel));
        Assert.False(PsVerbs.IsKnown(SessionProtocol.ActionClose));
        Assert.False(PsVerbs.IsReadOnly(SessionProtocol.ActionCancel));
        Assert.False(PsVerbs.IsReadOnly(SessionProtocol.ActionClose));

        // 大小写不一致 → 本侧判「未知/不可重放」：ps1 的 -eq 大小写不敏感、本侧 Ordinal，
        // 方向是刻意选「宁可少重放，不可多重放」
        Assert.False(PsVerbs.IsKnown("fru.show"));
        Assert.False(PsVerbs.IsReadOnly("snapshot.snapshot"));
    }
}
