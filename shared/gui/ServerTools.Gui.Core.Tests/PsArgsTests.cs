using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>PsArgs：同一份参数的双形态输出（旧 -Command 内联串 / 会话协议 JSON 对象 / 日志可读串）。</summary>
public class PsArgsTests
{
    // ---- ToCommandLine：与历史 ArgsBuilder.JoinArgs 口径逐字一致 ----

    [Fact]
    public void ToCommandLine_SwitchAndPlainValue_Unquoted()
    {
        var a = new PsArgs().Add("Action", "Show").AddSwitch("Yes");

        Assert.Equal("-Action Show -Yes", a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_ValueWithSpace_Quoted()
    {
        var a = new PsArgs().Add("Pass", "pwd 123");

        Assert.Equal("-Pass 'pwd 123'", a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_ValueWithSingleQuote_QuoteDoubled()
    {
        var a = new PsArgs().Add("Pass", "p'wd");

        Assert.Equal("-Pass 'p''wd'", a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_EmptyValue_Omitted()
    {
        // 与旧实现等价：旧的 args builder 对 null/空白值整段不加（脚本侧 -Yes 时缺密码直接报错，不会 Read-Host 挂起）
        var a = new PsArgs().Add("User", "").Add("Pass", null).AddSwitch("Yes");

        Assert.Equal("-Yes", a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_NoItem_IsEmptyString()
    {
        Assert.Equal("", new PsArgs().ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_ManyValues_CommaJoinedArrayLiteral()
    {
        // 与旧 -Set/-BackupDir 段一致：单个参数名 + 每个值各自单引号 + 逗号连接（不能重复传参）
        var a = new PsArgs().Add("Action", "Migrate").AddMany("BackupDir", new[] { @"C:\b1", @"C:\my backups" });

        Assert.Equal(@"-Action Migrate -BackupDir 'C:\b1','C:\my backups'", a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_ManyValues_BlankItemsSkipped()
    {
        var a = new PsArgs().AddMany("Set", new[] { "asset_tag=A", "", "  " });

        Assert.Equal("-Set 'asset_tag=A'", a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_ManyValues_AllBlank_Omitted()
    {
        var a = new PsArgs().AddMany("Set", new[] { "", "  " }).AddSwitch("Yes");

        Assert.Equal("-Yes", a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_MultiSegment_FixedOrderKept()
    {
        // 多段拼接场景（旧 Set/MigrateIdentity）：段与段之间恰好一个空格
        var a = new PsArgs()
            .Add("Action", "Set")
            .Add("DeviceId", "0")
            .AddMany("Set", new[] { "a=1", "b=2" })
            .AddSwitch("Force")
            .AddSwitch("Yes")
            .Add("OutDir", @"C:\out");

        Assert.Equal(@"-Action Set -DeviceId 0 -Set 'a=1','b=2' -Force -Yes -OutDir C:\out", a.ToCommandLine());
    }

    // ---- ToJsonArgs：键为不含前导 '-' 的 ps1 参数名 ----

    [Fact]
    public void ToJsonArgs_KeysWithoutLeadingDash_ValuesAsGiven()
    {
        var a = new PsArgs().Add("Base", "https://10.0.0.10").Add("DeviceId", "0");

        var json = a.ToJsonArgs();

        Assert.Equal(new[] { "Base", "DeviceId" }, json.Keys);
        Assert.Equal("https://10.0.0.10", json["Base"]);
        Assert.Equal("0", json["DeviceId"]);
    }

    [Fact]
    public void ToJsonArgs_Switch_IsBoolTrue()
    {
        var json = new PsArgs().AddSwitch("Yes").ToJsonArgs();

        Assert.IsType<bool>(json["Yes"]);
        Assert.Equal(true, json["Yes"]);
    }

    [Fact]
    public void ToJsonArgs_ManyValues_IsStringArray()
    {
        var json = new PsArgs().AddMany("Set", new[] { "a=1", "b=2", "" }).ToJsonArgs();

        Assert.Equal(new[] { "a=1", "b=2" }, Assert.IsType<string[]>(json["Set"]));
    }

    [Fact]
    public void ToJsonArgs_OmittedItems_NotPresent()
    {
        var json = new PsArgs().Add("Pass", "").ToJsonArgs();

        Assert.Empty(json);
    }

    // ---- ToDisplayLine：日志可读用，非敏感取值一律单引号包裹、敏感取值打码为 *** ----

    [Fact]
    public void ToDisplayLine_SensitiveValueMasked_OthersQuoted()
    {
        // 非敏感取值一律单引号包裹（含空格也整体可见）；-Pass 的取值打成 ***，token 数量与顺序不变
        var a = new PsArgs().Add("Base", "https://10.0.0.10").Add("Pass", "pwd 123").AddSwitch("Yes");

        Assert.Equal("-Base 'https://10.0.0.10' -Pass *** -Yes", a.ToDisplayLine());
    }

    [Fact]
    public void ToDisplayLine_SensitiveNames_CaseInsensitive()
    {
        var a = new PsArgs()
            .Add("password", "p1")
            .Add("IPMIPASS", "p2")
            .Add("NewPassword", "p3")
            .Add("User", "admin");

        Assert.Equal("-password *** -IPMIPASS *** -NewPassword *** -User 'admin'", a.ToDisplayLine());
    }

    [Fact]
    public void ToDisplayLine_ManyValues_CommaJoinedQuoted()
    {
        var a = new PsArgs().AddMany("BackupDir", new[] { @"C:\b1", @"C:\b2" });

        Assert.Equal(@"-BackupDir 'C:\b1','C:\b2'", a.ToDisplayLine());
    }

    // ---- 参数名约束：对外不带前导 '-' ----

    [Theory]
    [InlineData("-Pass")]
    [InlineData("")]
    [InlineData("  ")]
    public void Add_IllegalName_Throws(string name)
        => Assert.Throws<ArgumentException>(() => new PsArgs().Add(name, "v"));

    [Fact]
    public void AddSwitch_LeadingDash_Throws()
        => Assert.Throws<ArgumentException>(() => new PsArgs().AddSwitch("-Yes"));

    // ---- 与 PsQuoting 的一致性：ToCommandLine 只是 PsQuoting.Join 的组合薄壳，不允许第二套转义规则 ----

    [Theory]
    [InlineData("D1")]                                  // 无需引号
    [InlineData("3,5")]                                 // 逗号 → 必须引号，否则被 PS 当数组
    [InlineData("it's ok")]                             // 空格 + 单引号 → 引号且单引号翻倍
    public void ToCommandLine_MatchesPsQuotingJoin(string value)
    {
        var a = new PsArgs().Add("Batch", value);

        Assert.Equal(PsQuoting.Join(new[] { "-Batch", value }), a.ToCommandLine());
        Assert.Equal("-Batch " + PsQuoting.Join(new[] { value }), a.ToCommandLine());
    }

    [Fact]
    public void ToCommandLine_MultiToken_SpaceJoinedByPsQuoting()
    {
        var a = new PsArgs()
            .Add("Base", "https://10.0.0.10")
            .AddSwitch("Yes")
            .AddMany("BackupDir", new[] { @"C:\b 1" });

        var expected = "-Base " + PsQuoting.Join(new[] { "https://10.0.0.10" })
                       + " -Yes"
                       + " -BackupDir " + PsQuoting.Quote(@"C:\b 1");

        Assert.Equal(expected, a.ToCommandLine());
        Assert.Equal(@"-Base https://10.0.0.10 -Yes -BackupDir 'C:\b 1'", a.ToCommandLine());
    }
}
