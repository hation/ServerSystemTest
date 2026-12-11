using System.Text;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>HostsCsvService：hosts.csv 读写与校验，行为基准照抄 aoto（列契约、BOM、未知列保留）。</summary>
public sealed class HostsCsvServiceTests
{
    private static readonly UTF8Encoding Utf8WithBom = new(encoderShouldEmitUTF8Identifier: true);

    private static string NewDir()
    {
        var dir = Path.Combine(Path.GetTempPath(), "ServerToolsGuiTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        return dir;
    }

    private static string Write(string dir, string name, string content, Encoding encoding)
    {
        var full = Path.Combine(dir, name);
        File.WriteAllText(full, content, encoding);
        return full;
    }

    [Fact]
    public void LoadParsesBomQuotedNoteAndFields()
    {
        var dir = NewDir();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note\r\n" +
            "192.168.1.12,H3C,node-012,0,false,\"机房A, 1排\"\r\n" +
            "192.168.1.13,H3C,node-013,1,TRUE,可清空\r\n";
        var path = Write(dir, "hosts.csv", csv, Utf8WithBom);

        var hosts = new HostsCsvService().Load(path);

        Assert.Equal(2, hosts.Count);
        Assert.Equal("192.168.1.12", hosts[0].Ip);
        Assert.Equal(0, hosts[0].DiskIndex);
        Assert.Equal("机房A, 1排", hosts[0].Note);
        Assert.True(hosts[1].AllowReinstall);
    }

    [Fact]
    public void ValidateReportsEmptyDuplicateAndIllegalIp()
    {
        var hosts = new[]
        {
            new HostEntry { Ip = string.Empty },
            new HostEntry { Ip = "10.0.0.1" },
            new HostEntry { Ip = "10.0.0.1" },
            new HostEntry { Ip = "10.0.0.256" },
        };

        var errors = new HostsCsvService().Validate(hosts);

        Assert.Contains(errors, e => e.Contains("IP 不能为空", StringComparison.Ordinal));
        Assert.Contains(errors, e => e.Contains("重复 IP", StringComparison.Ordinal));
        Assert.Contains(errors, e => e.Contains("非法 IPv4", StringComparison.Ordinal));
    }

    [Fact]
    public void SaveWritesBomAndPreservesUnknownColumns()
    {
        var dir = NewDir();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note,owner\r\n" +
            "192.168.1.12,H3C,node-012,0,false,\"机房A, 1排\",张三\r\n";
        var source = Write(dir, "source.csv", csv, Utf8WithBom);
        var target = Path.Combine(dir, "hosts.csv");

        var service = new HostsCsvService();
        service.Save(target, service.Load(source));

        var bytes = File.ReadAllBytes(target);
        Assert.Equal(new byte[] { 0xEF, 0xBB, 0xBF }, bytes.Take(3).ToArray());

        var entry = Assert.Single(service.Load(target));
        Assert.Equal("机房A, 1排", entry.Note);
        Assert.Equal("张三", entry.Extra["owner"]);
    }

    [Fact]
    public void WriteTemplateCreatesHeaderWithBom()
    {
        var dir = NewDir();
        var path = Path.Combine(dir, "hosts-template.csv");

        new HostsCsvService().WriteTemplate(path);

        Assert.Equal(new byte[] { 0xEF, 0xBB, 0xBF }, File.ReadAllBytes(path).Take(3).ToArray());
        Assert.Equal(
            "ip,brand,hostname,diskIndex,allowReinstall,note",
            File.ReadAllText(path, Encoding.UTF8).Trim());
        Assert.Empty(new HostsCsvService().Load(path));
    }

    [Fact]
    public void LoadKeepsIllegalDiskIndexRaw()
    {
        var dir = NewDir();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note\r\n" +
            "10.0.0.1,H3C,n1,1O,true,\r\n";
        var path = Write(dir, "hosts.csv", csv, Utf8WithBom);

        var entry = Assert.Single(new HostsCsvService().Load(path));

        Assert.Equal("1O", entry.DiskIndexRaw);
        Assert.Equal(0, entry.DiskIndex);
    }

    [Fact]
    public void LoadMissingFileThrows()
    {
        var dir = NewDir();
        Assert.Throws<FileNotFoundException>(
            () => new HostsCsvService().Load(Path.Combine(dir, "missing.csv")));
    }
}
