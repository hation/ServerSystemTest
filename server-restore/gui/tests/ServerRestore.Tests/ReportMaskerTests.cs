using ServerRestore.Core.Model;
using ServerRestore.Core.Report;
using ServerRestore.Core.Verify;

namespace ServerRestore.Tests;

/// <summary>
/// 报告脱敏（<c>--mask</c>）：仅对 Markdown 正文做文本替换，不改渲染逻辑。
/// 覆盖点分 IPv4、压缩/完整 IPv6、MAC、FQDN 主机名、H3C 序列号，以及 BMC 用户名差异行；
/// 同时验证不会误伤规则编号 / 小节标题 / 时间这些"看起来像但其实是结构"的内容。
/// </summary>
public class ReportMaskerTests
{
    [Theory]
    [InlineData("BMC 地址 192.168.1.10 已变化", "BMC 地址 ***.***.***.*** 已变化")]
    [InlineData("| network.ip | 192.168.1.10 | 192.168.1.99 | 值变化 |", "| network.ip | ***.***.***.*** | ***.***.***.*** | 值变化 |")]
    public void Masks_ipv4(string input, string expected)
        => Assert.Equal(expected, ReportMasker.Mask(input));

    [Theory]
    [InlineData("fe80::1", "***")]
    [InlineData("2001:db8::1", "***")]
    [InlineData("2001:0db8:0000:0000:0000:0000:0000:0001", "***")]
    [InlineData("::1", "***")]
    public void Masks_ipv6(string address, string expected)
    {
        var result = ReportMasker.Mask($"地址 {address} 不可达");
        Assert.Equal($"地址 {expected} 不可达", result);
    }

    [Theory]
    [InlineData("AA:BB:CC:DD:EE:FF")]
    [InlineData("aa-bb-cc-dd-ee-ff")]
    public void Masks_mac(string mac)
    {
        var result = ReportMasker.Mask($"网卡 {mac} 变了");
        Assert.Equal("网卡 *** 变了", result);
    }

    [Theory]
    [InlineData("无法连接 bmc-01.example.com", "无法连接 ***")]
    [InlineData("主机 srv01.corp.local 超时", "主机 *** 超时")]
    public void Masks_hostname(string input, string expected)
        => Assert.Equal(expected, ReportMasker.Mask(input));

    [Theory]
    [InlineData("序列号 210235A1XX 变化", "序列号 *** 变化")]
    [InlineData("P0-210235A1XX-20260101T080000000", "P0-***-20260101T080000000")]
    public void Masks_serial(string input, string expected)
        => Assert.Equal(expected, ReportMasker.Mask(input));

    [Fact]
    public void Masks_bmc_user_name_row()
    {
        // 差异表里 bmc 域用户名字段：只掩「基线」「当前」两个取值单元，路径与类型保留
        var row = "| users[0].name | admin | svcacct | 值变化 |";
        Assert.Equal("| users[0].name | *** | *** | 值变化 |", ReportMasker.Mask(row));
    }

    [Theory]
    [InlineData("### bios")]
    [InlineData("| r1.identity.model | 与基线一致（不应变化） | - | 一致 | Pass |")]
    [InlineData("**当前快照未采到的项（Meta.Unknowns）**")]
    [InlineData("采集于 2026-03-02 09:30:00 +08:00")]
    [InlineData("UEFI / Disabled / RAID1")]
    public void Leaves_structure_and_safe_text_untouched(string text)
        => Assert.Equal(text, ReportMasker.Mask(text));

    [Fact]
    public void Empty_text_is_returned_as_is()
        => Assert.Equal(string.Empty, ReportMasker.Mask(string.Empty));

    [Fact]
    public void Masks_identifiers_in_a_real_report_end_to_end()
    {
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Meta = baseline.Meta with
            {
                Stage = "P1",
                SnapshotId = "P1-210235A1XX-20260102T080000000",
                Unknowns = ["bmc.network 不可读：无法连接 bmc-01.example.com"],
            },
            Bmc = baseline.Bmc with
            {
                Users = [new BmcUser("admin", "Administrator", true), new BmcUser("svcacct", "Operator", false)],
                Network = new BmcNetwork("192.168.1.99", false),
            },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, RuleSet.LoadDefault());
        var markdown = MarkdownReportWriter.Write(report, actual, baseline);

        // 未脱敏：报告里确实带着要保护的设备标识
        Assert.Contains("210235A1XX", markdown, StringComparison.Ordinal);
        Assert.Contains("192.168.1.99", markdown, StringComparison.Ordinal);
        Assert.Contains("bmc-01.example.com", markdown, StringComparison.Ordinal);
        Assert.Contains("svcacct", markdown, StringComparison.Ordinal);

        var masked = ReportMasker.Mask(markdown);

        Assert.DoesNotContain("210235A1XX", masked, StringComparison.Ordinal);
        Assert.DoesNotContain("192.168.1.99", masked, StringComparison.Ordinal);
        Assert.DoesNotContain("bmc-01.example.com", masked, StringComparison.Ordinal);
        Assert.DoesNotContain("svcacct", masked, StringComparison.Ordinal);
        Assert.Contains("***", masked, StringComparison.Ordinal);

        // 结构与标题不能被打散
        Assert.Contains("# 服务器还原验收报告", masked, StringComparison.Ordinal);
        Assert.Contains("## 取证路径", masked, StringComparison.Ordinal);
    }
}
