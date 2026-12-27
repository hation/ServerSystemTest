using System.Text;
using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Tests.Config;

public sealed class HostsCsvServiceTests
{
    private static readonly UTF8Encoding Utf8WithBom = new(encoderShouldEmitUTF8Identifier: true);

    [Fact]
    public void LoadEmptyFileReturnsEmptyList()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("hosts.csv", string.Empty, new UTF8Encoding(false));

        var hosts = new HostsCsvService().Load(path);

        Assert.Empty(hosts);
    }

    [Fact]
    public void LoadHeaderOnlyReturnsEmptyList()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("hosts.csv", "ip,brand,hostname,diskIndex,allowReinstall,note\n", Utf8WithBom);

        var hosts = new HostsCsvService().Load(path);

        Assert.Empty(hosts);
    }

    [Fact]
    public void LoadParsesBomQuotedNoteAndFields()
    {
        using var temp = new TempDirectory();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note\r\n" +
            "192.168.1.12,H3C,node-012,0,false,\"机房A, 1排\"\r\n" +
            "192.168.1.13,H3C,node-013,1,TRUE,可清空\r\n";
        var path = temp.WriteText("hosts.csv", csv, Utf8WithBom);

        var hosts = new HostsCsvService().Load(path);

        Assert.Equal(2, hosts.Count);
        Assert.Equal("192.168.1.12", hosts[0].Ip);
        Assert.Equal("H3C", hosts[0].Brand);
        Assert.Equal("node-012", hosts[0].Hostname);
        Assert.Equal(0, hosts[0].DiskIndex);
        Assert.False(hosts[0].AllowReinstall);
        Assert.Equal("机房A, 1排", hosts[0].Note);
        Assert.Equal(1, hosts[1].DiskIndex);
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
            new HostEntry { Ip = "10.0.0" },
        };

        var errors = new HostsCsvService().Validate(hosts);

        Assert.Contains(errors, e => e.Contains("IP 不能为空", StringComparison.Ordinal));
        Assert.Contains(errors, e => e.Contains("重复 IP", StringComparison.Ordinal));
        Assert.Contains(errors, e => e.Contains("非法 IPv4", StringComparison.Ordinal));
    }

    [Fact]
    public void SaveWritesBomAndPreservesUnknownColumns()
    {
        using var temp = new TempDirectory();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note,owner\r\n" +
            "192.168.1.12,H3C,node-012,0,false,\"机房A, 1排\",张三\r\n";
        var source = temp.WriteText("source.csv", csv, Utf8WithBom);
        var target = Path.Combine(temp.Path, "hosts.csv");

        var service = new HostsCsvService();
        var hosts = service.Load(source);
        service.Save(target, hosts);

        var bytes = File.ReadAllBytes(target);
        Assert.True(bytes.Length >= 3);
        Assert.Equal(0xEF, bytes[0]);
        Assert.Equal(0xBB, bytes[1]);
        Assert.Equal(0xBF, bytes[2]);

        var reloaded = service.Load(target);
        var entry = Assert.Single(reloaded);
        Assert.Equal("机房A, 1排", entry.Note);
        Assert.Equal("张三", entry.Extra["owner"]);
        Assert.Contains("owner", File.ReadAllText(target, Encoding.UTF8));
    }

    [Fact]
    public void SaveKeepsBackupWhenReplacingExistingFile()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText(
            "hosts.csv",
            "ip,brand,hostname,diskIndex,allowReinstall,note\n10.0.0.1,H3C,n1,0,true,\n",
            Utf8WithBom);

        var service = new HostsCsvService();
        service.Save(path, new[] { new HostEntry { Ip = "10.0.0.2", Brand = "H3C" } });

        var backup = path + ".bak";
        Assert.True(File.Exists(backup));
        Assert.Contains("10.0.0.1", File.ReadAllText(backup, Encoding.UTF8));
        Assert.Equal("10.0.0.2", Assert.Single(service.Load(path)).Ip);
    }

    [Fact]
    public void WriteTemplateCreatesHeaderWithBom()
    {
        using var temp = new TempDirectory();
        var path = Path.Combine(temp.Path, "hosts-template.csv");

        new HostsCsvService().WriteTemplate(path);

        var bytes = File.ReadAllBytes(path);
        Assert.Equal(new byte[] { 0xEF, 0xBB, 0xBF }, bytes.Take(3).ToArray());
        Assert.Equal(
            "ip,brand,hostname,diskIndex,allowReinstall,note,template",
            File.ReadAllText(path, Encoding.UTF8).Trim());
        Assert.Empty(new HostsCsvService().Load(path));
    }

    [Fact]
    public void LoadKeepsIllegalDiskIndexRawAndValidateReportsIt()
    {
        using var temp = new TempDirectory();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note\r\n" +
            "10.0.0.1,H3C,n1,1O,true,\r\n" +
            "10.0.0.2,H3C,n2,-1,true,\r\n" +
            "10.0.0.3,H3C,n3,,true,\r\n" +
            "10.0.0.4,H3C,n4,2,true,\r\n";
        var path = temp.WriteText("hosts.csv", csv, Utf8WithBom);

        var service = new HostsCsvService();
        var hosts = service.Load(path);
        var errors = service.Validate(hosts);

        Assert.Equal("1O", hosts[0].DiskIndexRaw);
        Assert.Equal("-1", hosts[1].DiskIndexRaw);
        Assert.Equal(string.Empty, hosts[2].DiskIndexRaw);
        Assert.Equal(0, hosts[2].DiskIndex);
        Assert.Equal(2, hosts[3].DiskIndex);

        Assert.Equal(2, errors.Count);
        Assert.Contains(errors, e => e.Contains("diskIndex", StringComparison.OrdinalIgnoreCase)
            && e.Contains("1O", StringComparison.Ordinal)
            && e.Contains("10.0.0.1", StringComparison.Ordinal));
        Assert.Contains(errors, e => e.Contains("diskIndex", StringComparison.OrdinalIgnoreCase)
            && e.Contains("-1", StringComparison.Ordinal)
            && e.Contains("10.0.0.2", StringComparison.Ordinal));
    }

    [Fact]
    public void SaveKeepsIllegalDiskIndexUnchanged()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText(
            "source.csv",
            "ip,brand,hostname,diskIndex,allowReinstall,note\n10.0.0.1,H3C,n1,1O,true,\n",
            Utf8WithBom);
        var target = Path.Combine(temp.Path, "hosts.csv");

        var service = new HostsCsvService();
        service.Save(target, service.Load(source));

        Assert.Contains("10.0.0.1,H3C,n1,1O,true", File.ReadAllText(target, Encoding.UTF8));
        Assert.Equal("1O", Assert.Single(service.Load(target)).DiskIndexRaw);
    }

    [Fact]
    public void SaveWritesNewDiskIndexWhenUserChangesIt()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText(
            "source.csv",
            "ip,brand,hostname,diskIndex,allowReinstall,note\n10.0.0.1,H3C,n1,1O,true,\n",
            Utf8WithBom);
        var target = Path.Combine(temp.Path, "hosts.csv");

        var service = new HostsCsvService();
        var hosts = service.Load(source).ToList();
        hosts[0].DiskIndex = 3;
        service.Save(target, hosts);

        Assert.Equal("3", Assert.Single(service.Load(target)).DiskIndexRaw);
        Assert.Contains("10.0.0.1,H3C,n1,3,true", File.ReadAllText(target, Encoding.UTF8));
    }

    [Fact]
    public void SaveRoundTripsEscapedQuotesAndEmbeddedNewlines()
    {
        using var temp = new TempDirectory();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note\r\n" +
            "10.0.0.1,H3C,n1,0,true,\"第一行\r\n第二行 \"\"引用\"\" 文本\"\r\n";
        var source = temp.WriteText("source.csv", csv, Utf8WithBom);
        var target = Path.Combine(temp.Path, "hosts.csv");

        var service = new HostsCsvService();
        var loaded = service.Load(source);
        Assert.Equal("第一行\r\n第二行 \"引用\" 文本", Assert.Single(loaded).Note);

        service.Save(target, loaded);

        Assert.Equal(
            "第一行\r\n第二行 \"引用\" 文本",
            Assert.Single(service.Load(target)).Note);
    }

    [Fact]
    public void SaveThenLoadRoundTripsEveryKnownAndUnknownColumn()
    {
        using var temp = new TempDirectory();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note,owner,ticket\r\n" +
            "10.0.0.1,H3C,n1,0,true,\"含,逗号\",张三,T-1\r\n" +
            "10.0.0.2,H3C,n2,1,false,备注2,,\r\n";
        var source = temp.WriteText("source.csv", csv, Utf8WithBom);
        var target = Path.Combine(temp.Path, "hosts.csv");
        var service = new HostsCsvService();

        var loaded = service.Load(source);
        service.Save(target, loaded);
        var reloaded = service.Load(target);

        Assert.Equal(2, reloaded.Count);
        Assert.Equal("10.0.0.1", reloaded[0].Ip);
        Assert.Equal("H3C", reloaded[0].Brand);
        Assert.Equal("n1", reloaded[0].Hostname);
        Assert.Equal("0", reloaded[0].DiskIndexRaw);
        Assert.True(reloaded[0].AllowReinstall);
        Assert.Equal("含,逗号", reloaded[0].Note);
        Assert.Equal("张三", reloaded[0].Extra["owner"]);
        Assert.Equal("T-1", reloaded[0].Extra["ticket"]);
        Assert.Equal(string.Empty, reloaded[1].Extra["owner"]);
        Assert.Equal(string.Empty, reloaded[1].Extra["ticket"]);
        Assert.Equal(
            new[] { "ip", "brand", "hostname", "diskIndex", "allowReinstall", "note", "template", "owner", "ticket" },
            File.ReadAllText(target, Encoding.UTF8).Split('\n')[0].Trim().Split(','));
    }

    [Fact]
    public void LoadMissingFileThrows()
    {
        using var temp = new TempDirectory();

        Assert.Throws<FileNotFoundException>(
            () => new HostsCsvService().Load(Path.Combine(temp.Path, "missing.csv")));
    }

    [Fact]
    public void LoadParsesTemplateColumn()
    {
        using var temp = new TempDirectory();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note,template\r\n" +
            "10.0.0.1,H3C,n1,0,true,备注1,kylin-v10sp3-minimal\r\n" +
            "10.0.0.2,H3C,n2,1,false,,\r\n";
        var path = temp.WriteText("hosts.csv", csv, Utf8WithBom);

        var hosts = new HostsCsvService().Load(path);

        Assert.Equal(2, hosts.Count);
        Assert.Equal("kylin-v10sp3-minimal", hosts[0].Template);
        Assert.Equal(string.Empty, hosts[1].Template);
    }

    [Fact]
    public void LoadOldCsvWithoutTemplateColumnLeavesEmptyAndSaveEmitsColumn()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText(
            "source.csv",
            "ip,brand,hostname,diskIndex,allowReinstall,note\n10.0.0.1,H3C,n1,0,true,\n",
            Utf8WithBom);
        var target = Path.Combine(temp.Path, "hosts.csv");

        var service = new HostsCsvService();
        var hosts = service.Load(source);
        Assert.Equal(string.Empty, Assert.Single(hosts).Template);

        service.Save(target, hosts);

        var text = File.ReadAllText(target, Encoding.UTF8);
        Assert.Contains("ip,brand,hostname,diskIndex,allowReinstall,note,template", text);
        Assert.Contains("10.0.0.1,H3C,n1,0,true,,", text);
    }

    [Fact]
    public void SaveThenLoadRoundTripsTemplateValue()
    {
        using var temp = new TempDirectory();
        const string csv =
            "ip,brand,hostname,diskIndex,allowReinstall,note,template\r\n" +
            "10.0.0.1,H3C,n1,0,true,备注,kylin-v10sp3-minimal\r\n";
        var source = temp.WriteText("source.csv", csv, Utf8WithBom);
        var target = Path.Combine(temp.Path, "hosts.csv");
        var service = new HostsCsvService();

        var loaded = service.Load(source);
        service.Save(target, loaded);

        var reloaded = Assert.Single(service.Load(target));
        Assert.Equal("kylin-v10sp3-minimal", reloaded.Template);
        Assert.Contains("kylin-v10sp3-minimal", File.ReadAllText(target, Encoding.UTF8));
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiTests",
                Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(Path);
        }

        public string Path { get; }

        public string WriteText(string name, string content, Encoding encoding)
        {
            var full = System.IO.Path.Combine(Path, name);
            File.WriteAllText(full, content, encoding);
            return full;
        }

        public void Dispose()
        {
            try
            {
                if (Directory.Exists(Path))
                {
                    Directory.Delete(Path, recursive: true);
                }
            }
            catch (IOException)
            {
                // 测试清理失败不掩盖断言结果
            }
        }
    }
}
