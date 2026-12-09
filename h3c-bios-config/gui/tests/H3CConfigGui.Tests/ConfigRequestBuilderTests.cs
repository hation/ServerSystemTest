using System.Text.Json;
using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

/// <summary>ConfigRequestBuilder：配置页模型 → H3C-Config.ps1 的 -ConfigPath JSON（version=1）。</summary>
public class ConfigRequestBuilderTests
{
    private static ConfigPageRow Bios(string key, string field, string target, bool apply)
        => new("bios", key, key, "BIOS", field) { Target = target, Apply = apply };

    private static ConfigPageRow Network(string key, string field, string target, bool apply)
        => new("network", key, key, "网络", field) { Target = target, Apply = apply };

    private static ConfigPageRow Protocol(string key, string target, bool apply)
        => new("protocol", key, key, "协议", key + ".ProtocolEnabled") { Target = target, Apply = apply };

    private static ConfigPageRow Account(string username, string password, string roleId, string mode,
        bool apply)
        => new("account", username, username, "账号", "accounts")
        {
            Username = username,
            Password = password,
            RoleId = roleId,
            Mode = mode,
            Apply = apply,
        };

    private static JsonDocument Parse(string json) => JsonDocument.Parse(json);

    [Fact]
    public void Build_MapsAllSections_AndKeepsUnappliedRows()
    {
        var model = new ConfigPageModel { Reboot = true };
        model.Bios.Add(Bios("iommu", "IOMMU", "Enabled", true));
        model.Bios.Add(Bios("boot", "BootMode", "", false));
        model.Network.Add(Network("bmc_ip_source", "", "DHCP", false));
        model.Protocol.Add(Protocol("IPMI", "Enabled", true));
        model.Protocol.Add(Protocol("KVMIP", "Disabled", true));
        model.Accounts.Add(Account("ops", "P@ss w0rd", "Administrator", "create-or-reset", true));

        using var doc = Parse(ConfigRequestBuilder.Build(model));
        var root = doc.RootElement;

        Assert.Equal(1, root.GetProperty("version").GetInt32());
        Assert.True(root.GetProperty("reboot").GetBoolean());

        var bios = root.GetProperty("bios");
        Assert.Equal(2, bios.GetArrayLength());
        Assert.Equal("IOMMU", bios[0].GetProperty("field").GetString());
        Assert.Equal("Enabled", bios[0].GetProperty("target").GetString());
        Assert.True(bios[0].GetProperty("apply").GetBoolean());
        Assert.False(bios[1].GetProperty("apply").GetBoolean());

        var network = Assert.Single(root.GetProperty("network").EnumerateArray());
        Assert.Equal("eth1", network.GetProperty("interface").GetString());
        Assert.Equal("DHCP", network.GetProperty("addressOrigin").GetString());
        Assert.False(network.GetProperty("apply").GetBoolean());

        var protocol = root.GetProperty("protocol");
        Assert.Equal(2, protocol.GetArrayLength());
        Assert.Equal("IPMI", protocol[0].GetProperty("protocol").GetString());
        Assert.True(protocol[0].GetProperty("target").GetBoolean());
        Assert.Equal("KVMIP", protocol[1].GetProperty("protocol").GetString());
        Assert.False(protocol[1].GetProperty("target").GetBoolean());

        var account = Assert.Single(root.GetProperty("accounts").EnumerateArray());
        Assert.Equal("ops", account.GetProperty("username").GetString());
        Assert.Equal("P@ss w0rd", account.GetProperty("password").GetString());
        Assert.Equal("Administrator", account.GetProperty("roleId").GetString());
        Assert.Equal("create-or-reset", account.GetProperty("mode").GetString());
        Assert.True(account.GetProperty("enabled").GetBoolean());
        Assert.True(account.GetProperty("apply").GetBoolean());
    }

    [Fact]
    public void Build_NetworkInterface_UsesRowFieldWhenPresent()
    {
        var model = new ConfigPageModel();
        model.Network.Add(Network("bmc_ip_source", "eth2", "Static", true));

        using var doc = Parse(ConfigRequestBuilder.Build(model));

        var network = Assert.Single(doc.RootElement.GetProperty("network").EnumerateArray());
        Assert.Equal("eth2", network.GetProperty("interface").GetString());
        Assert.Equal("Static", network.GetProperty("addressOrigin").GetString());
    }

    [Fact]
    public void Build_NetworkInterface_FallsBackToEth1_WhenFieldIsAddressOrigin()
    {
        // 页面行的 Field 来自 Preview 的脚本字段（网络行为 AddressOrigin），不是网口名。
        var model = new ConfigPageModel();
        model.Network.Add(Network("bmc_ip_source", "AddressOrigin", "DHCP", true));

        using var doc = Parse(ConfigRequestBuilder.Build(model));

        var network = Assert.Single(doc.RootElement.GetProperty("network").EnumerateArray());
        Assert.Equal("eth1", network.GetProperty("interface").GetString());
    }

    [Fact]
    public void Build_ProtocolName_PrefersFieldPrefixOverManifestKey()
    {
        var model = new ConfigPageModel();
        model.Protocol.Add(new ConfigPageRow("protocol", "ipmi_lan_access", "IPMI", "协议", "IPMI.ProtocolEnabled")
        {
            Target = "Disabled",
            Apply = true,
        });

        using var doc = Parse(ConfigRequestBuilder.Build(model));

        var protocol = Assert.Single(doc.RootElement.GetProperty("protocol").EnumerateArray());
        Assert.Equal("IPMI", protocol.GetProperty("protocol").GetString());
    }

    [Fact]
    public void Build_ProtocolName_FallsBackToKeyWhenFieldMissing()
    {
        var model = new ConfigPageModel();
        model.Protocol.Add(Protocol("KVMIP", "Enabled", true));

        using var doc = Parse(ConfigRequestBuilder.Build(model));

        var protocol = Assert.Single(doc.RootElement.GetProperty("protocol").EnumerateArray());
        Assert.Equal("KVMIP", protocol.GetProperty("protocol").GetString());
    }

    [Theory]
    [InlineData("Enabled", true, true)]
    [InlineData("disabled", false, true)]
    [InlineData("TRUE", true, true)]
    [InlineData("False", false, true)]
    [InlineData("Maybe", false, false)]
    [InlineData("", false, false)]
    public void Build_ProtocolTarget_StrictlyParsesBoolean(string targetText, bool expectedTarget,
        bool expectedApply)
    {
        var model = new ConfigPageModel();
        model.Protocol.Add(Protocol("IPMI", targetText, true));

        using var doc = Parse(ConfigRequestBuilder.Build(model));

        var protocol = Assert.Single(doc.RootElement.GetProperty("protocol").EnumerateArray());
        Assert.Equal(expectedTarget, protocol.GetProperty("target").GetBoolean());
        Assert.Equal(expectedApply, protocol.GetProperty("apply").GetBoolean());
    }

    [Fact]
    public void Build_SkipsAccountRowsWithoutUsername()
    {
        var model = new ConfigPageModel();
        model.Accounts.Add(Account("", "secret", "Administrator", "create-or-reset", true));
        model.Accounts.Add(Account("ops", "secret", "Administrator", "create-or-reset", true));

        using var doc = Parse(ConfigRequestBuilder.Build(model));

        var account = Assert.Single(doc.RootElement.GetProperty("accounts").EnumerateArray());
        Assert.Equal("ops", account.GetProperty("username").GetString());
    }

    [Fact]
    public void Build_AccountDefaultsRoleAndModeWhenBlank()
    {
        var model = new ConfigPageModel();
        model.Accounts.Add(Account("ops", "secret", "", "", true));

        using var doc = Parse(ConfigRequestBuilder.Build(model));

        var account = Assert.Single(doc.RootElement.GetProperty("accounts").EnumerateArray());
        Assert.Equal("Administrator", account.GetProperty("roleId").GetString());
        Assert.Equal("create-or-reset", account.GetProperty("mode").GetString());
    }

    [Fact]
    public void Build_EmptyModel_WritesEmptySections()
    {
        using var doc = Parse(ConfigRequestBuilder.Build(new ConfigPageModel()));
        var root = doc.RootElement;

        Assert.Equal(1, root.GetProperty("version").GetInt32());
        Assert.False(root.GetProperty("reboot").GetBoolean());
        Assert.Equal(0, root.GetProperty("bios").GetArrayLength());
        Assert.Equal(0, root.GetProperty("network").GetArrayLength());
        Assert.Equal(0, root.GetProperty("protocol").GetArrayLength());
        Assert.Equal(0, root.GetProperty("accounts").GetArrayLength());
    }
}
