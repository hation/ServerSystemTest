using System.Text.Json.Nodes;
using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class ConfigStateStoreTests
{
    private static string NewTempFile()
        => Path.Combine(Path.GetTempPath(), $"config_state_{Guid.NewGuid():N}.json");

    [Fact]
    public void Load_MissingFile_ReturnsDefaults()
    {
        var file = NewTempFile();
        var state = new ConfigStateStore(file).Load();

        Assert.False(state.Reboot);
        Assert.Empty(state.Items);
        Assert.Empty(state.Hosts);
        Assert.Empty(state.LastScanRanges);
        Assert.Empty(state.AccountPasswords);
    }

    [Fact]
    public void Load_EmptyFile_ReturnsDefaults()
    {
        var file = NewTempFile();
        File.WriteAllText(file, "");
        try
        {
            var state = new ConfigStateStore(file).Load();

            Assert.False(state.Reboot);
            Assert.Empty(state.Items);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Create_Risky_DefaultsApplyFalse()
    {
        var item = ConfigStateItem.Create("network", "dhcp", "DHCP", "dhcp", risky: true);
        Assert.False(item.Apply);
    }

    [Fact]
    public void Create_NonRisky_DefaultsApplyTrue()
    {
        var item = ConfigStateItem.Create("bios", "vt", "VT-x", "vt-x", risky: false);
        Assert.True(item.Apply);
    }

    [Fact]
    public void SaveThenLoad_RoundTrips()
    {
        var file = NewTempFile();
        try
        {
            var state = new ConfigState
            {
                Hosts = new List<string> { "10.1.1.1", "server2" },
                LastHost = "server2",
                LastUser = "admin",
                LastScanRanges = new List<string> { "10.0.0.0/24" },
                LastExcelPath = @"C:\tmp\cfg.xlsx",
                Reboot = true,
                Items = new List<ConfigStateItem>
                {
                    ConfigStateItem.Create("network", "dhcp", "DHCP", "dhcp", risky: true),
                    ConfigStateItem.Create("bios", "vt", "VT-x", "vt-x", risky: false)
                }
            };
            state.Items[1].Target = "Enabled";
            state.Items[1].RoleId = "role-1";
            state.Items[1].Mode = "auto";
            state.Items[1].Username = "admin";

            new ConfigStateStore(file).Save(state);
            var loaded = new ConfigStateStore(file).Load();

            Assert.Equal(new[] { "10.1.1.1", "server2" }, loaded.Hosts);
            Assert.Equal("server2", loaded.LastHost);
            Assert.Equal("admin", loaded.LastUser);
            Assert.Equal(new[] { "10.0.0.0/24" }, loaded.LastScanRanges);
            Assert.Equal(@"C:\tmp\cfg.xlsx", loaded.LastExcelPath);
            Assert.True(loaded.Reboot);
            Assert.Equal(2, loaded.Items.Count);

            Assert.Equal("network", loaded.Items[0].Type);
            Assert.Equal("dhcp", loaded.Items[0].Key);
            Assert.False(loaded.Items[0].Apply);

            var bios = loaded.Items[1];
            Assert.Equal("bios", bios.Type);
            Assert.True(bios.Apply);
            Assert.Equal("Enabled", bios.Target);
            Assert.Equal("role-1", bios.RoleId);
            Assert.Equal("auto", bios.Mode);
            Assert.Equal("admin", bios.Username);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Save_PasswordEncryptedOnDisk_LoadReturnsPlaintext()
    {
        var file = NewTempFile();
        try
        {
            var state = new ConfigState();
            state.AccountPasswords["ops"] = "Passw0rd!";

            new ConfigStateStore(file).Save(state);
            var raw = File.ReadAllText(file);
            Assert.DoesNotContain("Passw0rd!", raw);

            var loaded = new ConfigStateStore(file).Load();
            Assert.Equal("Passw0rd!", loaded.AccountPasswords["ops"]);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_TamperedCiphertext_ReturnsEmptyWithoutCrash()
    {
        var file = NewTempFile();
        try
        {
            var state = new ConfigState();
            state.AccountPasswords["ops"] = "Passw0rd!";
            new ConfigStateStore(file).Save(state);

            var root = JsonNode.Parse(File.ReadAllText(file))!.AsObject();
            root["AccountPasswords"]!["ops"] = "AAAA-not-a-valid-ciphertext";
            File.WriteAllText(file, root.ToJsonString());

            var loaded = new ConfigStateStore(file).Load();
            Assert.Equal("", loaded.AccountPasswords["ops"]);
        }
        finally { File.Delete(file); }
    }
}
