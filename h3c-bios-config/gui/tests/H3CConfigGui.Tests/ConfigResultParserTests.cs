using System.Text;
using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

/// <summary>ConfigResultParser：解析 H3C-Config.ps1 result.json（server/rows/verdict/accounts/reboot/dhcpSwitch），缺字段容错、非法输入不抛。</summary>
public class ConfigResultParserTests
{
    private static string TempJson(string json, bool bom = false)
    {
        var path = Path.Combine(Path.GetTempPath(), $"config-result-{Guid.NewGuid():N}.json");
        File.WriteAllText(path, json, new UTF8Encoding(bom));
        return path;
    }

    private const string FullJson = """
        {
          "success": true,
          "action": "Apply",
          "code": 0,
          "backupPath": "C:\\bak\\config-backup-SN123-20261209-101010.json",
          "snapshotPath": "C:\\bak\\snapshot-SN123.json",
          "server": { "serialNumber": "SN123", "model": "H3C UniServer R4900 G5", "biosVersion": "6W116" },
          "rows": [
            {
              "type": "bios", "key": "IOMMU", "label": "IOMMU", "group": "虚拟化", "field": "IOMMU",
              "current": "Disabled", "target": "Enabled", "apply": true, "values": ["Enabled", "Disabled"],
              "default": "Disabled", "risky": false, "verdict": "将修改", "note": ""
            },
            {
              "type": "bios", "key": "BootOrder", "label": "启动顺序", "group": "启动", "field": "BootOrder",
              "current": "A|B", "target": "", "apply": false, "values": [],
              "default": "", "risky": true, "verdict": "跳过-不支持", "note": "只读"
            }
          ],
          "patched": ["IOMMU"],
          "accounts": [
            { "username": "ops", "action": "created" },
            { "username": "admin", "action": "manual" }
          ],
          "reboot": true,
          "dhcpSwitch": { "interface": "eth1", "mac": "00:11:22:33:44:55", "serialNumber": "SN123" },
          "warnings": ["网络读取失败"],
          "error": null
        }
        """;

    [Fact]
    public void Parse_ValidResult_PopulatesAllFields()
    {
        var r = ConfigResultParser.Parse(TempJson(FullJson));

        Assert.True(r.Success);
        Assert.Equal("Apply", r.Action);
        Assert.Equal(0, r.Code);
        Assert.Equal("C:\\bak\\config-backup-SN123-20261209-101010.json", r.BackupPath);
        Assert.Equal("C:\\bak\\snapshot-SN123.json", r.SnapshotPath);

        Assert.Equal("SN123", r.Server.SerialNumber);
        Assert.Equal("H3C UniServer R4900 G5", r.Server.Model);
        Assert.Equal("6W116", r.Server.BiosVersion);

        Assert.Equal(2, r.Rows.Count);
        var row = r.Rows[0];
        Assert.Equal("bios", row.Type);
        Assert.Equal("IOMMU", row.Key);
        Assert.Equal("IOMMU", row.Label);
        Assert.Equal("虚拟化", row.Group);
        Assert.Equal("IOMMU", row.Field);
        Assert.Equal("Disabled", row.Current);
        Assert.Equal("Enabled", row.Target);
        Assert.True(row.Apply);
        Assert.Equal(new[] { "Enabled", "Disabled" }, row.Values);
        Assert.Equal("Disabled", row.Default);
        Assert.False(row.Risky);
        Assert.Equal("将修改", row.Verdict);
        Assert.Equal("", row.Note);

        var second = r.Rows[1];
        Assert.False(second.Apply);
        Assert.True(second.Risky);
        Assert.Empty(second.Values);
        Assert.Equal("跳过-不支持", second.Verdict);
        Assert.Equal("只读", second.Note);

        Assert.Equal(new[] { "IOMMU" }, r.Patched);
        Assert.Equal(2, r.Accounts.Count);
        Assert.Equal("ops", r.Accounts[0].Username);
        Assert.Equal("created", r.Accounts[0].Action);
        Assert.Equal("manual", r.Accounts[1].Action);

        Assert.True(r.Reboot);
        Assert.NotNull(r.DhcpSwitch);
        Assert.Equal("eth1", r.DhcpSwitch!.Interface);
        Assert.Equal("00:11:22:33:44:55", r.DhcpSwitch.Mac);
        Assert.Equal("SN123", r.DhcpSwitch.SerialNumber);

        Assert.Equal(new[] { "网络读取失败" }, r.Warnings);
        Assert.Equal("", r.Error);
    }

    [Fact]
    public void Parse_MissingOptionalFields_DefaultsApplied()
    {
        var r = ConfigResultParser.Parse(TempJson("""{ "success": true }"""));

        Assert.True(r.Success);
        Assert.Equal("", r.Action);
        Assert.Equal(0, r.Code);
        Assert.Equal("", r.BackupPath);
        Assert.Equal("", r.SnapshotPath);
        Assert.Equal("", r.Server.SerialNumber);
        Assert.Equal("", r.Server.Model);
        Assert.Equal("", r.Server.BiosVersion);
        Assert.Empty(r.Rows);
        Assert.Empty(r.Patched);
        Assert.Empty(r.Accounts);
        Assert.False(r.Reboot);
        Assert.Null(r.DhcpSwitch);
        Assert.Empty(r.Warnings);
        Assert.Equal("", r.Error);
    }

    [Fact]
    public void Parse_NullError_Tolerated()
    {
        var r = ConfigResultParser.Parse(TempJson("""{ "success": false, "error": null, "dhcpSwitch": null }"""));

        Assert.False(r.Success);
        Assert.Equal("", r.Error);
        Assert.Null(r.DhcpSwitch);
    }

    [Fact]
    public void Parse_BomPrefixedFile_Parsed()
    {
        var r = ConfigResultParser.Parse(TempJson(FullJson, bom: true));

        Assert.True(r.Success);
        Assert.Equal("SN123", r.Server.SerialNumber);
        Assert.Equal("Apply", r.Action);
    }

    [Fact]
    public void Parse_InvalidJson_NoThrow_SuccessFalse()
    {
        var r = ConfigResultParser.Parse(TempJson("not-json {{{"));

        Assert.False(r.Success);
        Assert.Empty(r.Rows);
    }

    [Fact]
    public void Parse_MissingFile_NoThrow_SuccessFalse()
    {
        var r = ConfigResultParser.Parse(Path.Combine(Path.GetTempPath(), "no-such-config-result.json"));

        Assert.False(r.Success);
        Assert.Equal("", r.Action);
    }

    [Fact]
    public void Parse_NonObjectRoot_NoThrow_SuccessFalse()
    {
        var r = ConfigResultParser.Parse(TempJson("[1, 2, 3]"));

        Assert.False(r.Success);
        Assert.Empty(r.Rows);
    }
}
