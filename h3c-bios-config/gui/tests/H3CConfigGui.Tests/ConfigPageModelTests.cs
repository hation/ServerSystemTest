using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class ConfigPageModelTests
{
    private static ConfigResultRow Bios(string key = "vt", string current = "Enabled", string target = "",
        bool apply = false, string verdict = "")
        => new()
        {
            Type = "bios",
            Key = key,
            Label = key,
            Group = "BIOS",
            Field = key,
            Current = current,
            Target = target,
            Apply = apply,
            Values = new[] { "Enabled", "Disabled" },
            Verdict = verdict,
        };

    private static ConfigResultRow Network(string current = "Static", string target = "", bool apply = false)
        => new()
        {
            Type = "network",
            Key = "bmc_ip_source",
            Label = "BMC IP 来源",
            Group = "网络",
            Field = "AddressOrigin",
            Current = current,
            Target = target,
            Apply = apply,
            Values = new[] { "Static", "DHCP" },
            Risky = true,
        };

    private static ConfigResultRow Protocol(string key = "IPMI", string current = "Enabled")
        => new()
        {
            Type = "protocol",
            Key = key,
            Label = key,
            Group = "协议",
            Field = "IPMI.ProtocolEnabled",
            Current = current,
            Target = "",
            Apply = false,
            Values = new[] { "Enabled", "Disabled" },
        };

    private static ConfigResultRow Account(string username, string current = "已存在", bool apply = true)
        => new()
        {
            Type = "account",
            Key = username,
            Label = username,
            Group = "账号",
            Field = "accounts",
            Current = current,
            Target = "已设置",
            Apply = apply,
        };

    private static ConfigState Baseline() => new()
    {
        Hosts = new List<string> { "10.0.0.1" },
        LastHost = "10.0.0.1",
        LastUser = "admin",
        LastScanRanges = new List<string> { "10.0.0.0/24" },
        LastExcelPath = @"C:\tmp\cfg.xlsx",
    };

    [Fact]
    public void Build_NoSavedState_UsesTypeDefaults()
    {
        var preview = new ConfigResult
        {
            Success = true,
            Rows = new[] { Bios(apply: false), Network(apply: true), Protocol() },
        };

        var model = ConfigPageModel.Build(preview, new ConfigState());

        Assert.Single(model.Bios);
        Assert.Single(model.Network);
        Assert.Single(model.Protocol);
        Assert.Empty(model.Accounts);

        Assert.Equal("vt", model.Bios[0].Key);
        Assert.Equal("Enabled", model.Bios[0].Current);
        Assert.True(model.Bios[0].Apply);
        Assert.Empty(model.Bios[0].Target);

        Assert.False(model.Network[0].Apply);
        Assert.True(model.Protocol[0].Apply);
        Assert.Equal("Enabled", model.Protocol[0].Target);
        Assert.False(model.Reboot);
    }

    [Fact]
    public void Build_SavedState_OverridesTargetAndApply()
    {
        var saved = Baseline();
        saved.Reboot = true;
        saved.Items.Add(new ConfigStateItem
        {
            Type = "bios",
            Key = "vt",
            Label = "vt",
            Field = "vt",
            Target = "Disabled",
            Apply = false,
        });
        saved.Items.Add(new ConfigStateItem
        {
            Type = "network",
            Key = "bmc_ip_source",
            Label = "BMC IP 来源",
            Field = "AddressOrigin",
            Target = "DHCP",
            Apply = true,
        });

        var model = ConfigPageModel.Build(
            new ConfigResult { Rows = new[] { Bios(apply: true), Network(apply: false) } }, saved);

        var bios = Assert.Single(model.Bios);
        Assert.Equal("Disabled", bios.Target);
        Assert.False(bios.Apply);

        var network = Assert.Single(model.Network);
        Assert.Equal("DHCP", network.Target);
        Assert.True(network.Apply);
        Assert.True(model.Reboot);
    }

    [Fact]
    public void Build_SkippedVerdict_DefaultsUnchecked_ButSavedStateWins()
    {
        var preview = new ConfigResult
        {
            Rows = new[]
            {
                Bios(key: "boot", apply: true, verdict: "不写入"),
                Bios(key: "vt", apply: true, verdict: "跳过-不允许值"),
            },
        };
        var saved = new ConfigState();
        saved.Items.Add(new ConfigStateItem
        {
            Type = "bios",
            Key = "vt",
            Label = "vt",
            Field = "vt",
            Target = "Disabled",
            Apply = true,
        });

        var model = ConfigPageModel.Build(preview, saved);

        var boot = Assert.Single(model.Bios, r => r.Key == "boot");
        Assert.False(boot.Apply);

        var vt = Assert.Single(model.Bios, r => r.Key == "vt");
        Assert.True(vt.Apply);
        Assert.Equal("Disabled", vt.Target);
    }

    [Fact]
    public void Build_Accounts_PrefillsSavedRoleModeAndPassword()
    {
        var saved = new ConfigState();
        saved.Items.Add(new ConfigStateItem
        {
            Type = "account",
            Key = "ops",
            Label = "ops",
            Field = "accounts",
            Username = "ops",
            RoleId = "Operator",
            Mode = "create-or-reset",
            Apply = true,
        });
        saved.AccountPasswords["ops"] = "Passw0rd!";

        var model = ConfigPageModel.Build(new ConfigResult { Rows = new[] { Account("ops") } }, saved);

        var row = Assert.Single(model.Accounts);
        Assert.Equal("ops", row.Username);
        Assert.Equal("Operator", row.RoleId);
        Assert.Equal("create-or-reset", row.Mode);
        Assert.Equal("Passw0rd!", row.Password);
        Assert.True(row.Apply);
    }

    [Fact]
    public void Build_AddsSavedAccountMissingFromPreview_WithDefaults()
    {
        var saved = new ConfigState();
        saved.Items.Add(new ConfigStateItem
        {
            Type = "account",
            Key = "newuser",
            Label = "newuser",
            Username = "newuser",
            Apply = true,
        });

        var model = ConfigPageModel.Build(new ConfigResult(), saved);

        var row = Assert.Single(model.Accounts);
        Assert.Equal("newuser", row.Username);
        Assert.Equal("Administrator", row.RoleId);
        Assert.Equal("create-or-reset", row.Mode);
        Assert.True(row.Apply);
    }

    [Fact]
    public void Build_IgnoresSavedRowsMissingFromPreview_ForNonAccountTypes()
    {
        var saved = new ConfigState();
        saved.Items.Add(new ConfigStateItem
        {
            Type = "bios",
            Key = "gone",
            Target = "Enabled",
            Apply = true,
        });

        var model = ConfigPageModel.Build(new ConfigResult { Rows = new[] { Bios() } }, saved);

        var row = Assert.Single(model.Bios);
        Assert.Equal("vt", row.Key);
    }

    [Fact]
    public void ToState_KeepsBaselineFields_AndRoundTripsRowsAndPasswords()
    {
        var baseline = Baseline();
        var model = ConfigPageModel.Build(
            new ConfigResult { Rows = new[] { Bios(apply: false), Account("ops") } }, baseline);
        model.Reboot = true;
        model.Bios[0].Target = "Disabled";
        model.Bios[0].Apply = true;
        model.Accounts[0].Password = "Secret1!";
        model.Accounts[0].RoleId = "Operator";

        var state = ConfigPageModel.ToState(model, baseline);

        Assert.Equal(new[] { "10.0.0.1" }, state.Hosts);
        Assert.Equal("10.0.0.1", state.LastHost);
        Assert.Equal("admin", state.LastUser);
        Assert.Equal(new[] { "10.0.0.0/24" }, state.LastScanRanges);
        Assert.Equal(@"C:\tmp\cfg.xlsx", state.LastExcelPath);
        Assert.True(state.Reboot);

        var bios = Assert.Single(state.Items, i => i.Type == "bios");
        Assert.Equal("Disabled", bios.Target);
        Assert.True(bios.Apply);

        var account = Assert.Single(state.Items, i => i.Type == "account");
        Assert.Equal("ops", account.Username);
        Assert.Equal("Operator", account.RoleId);
        Assert.Equal("create-or-reset", account.Mode);
        Assert.Equal("", account.Target);
        Assert.Equal("Secret1!", state.AccountPasswords["ops"]);
    }

    [Fact]
    public void NewAccount_UsesSafeDefaults()
    {
        var row = ConfigPageModel.NewAccount();

        Assert.True(row.IsAccount);
        Assert.Equal("", row.Username);
        Assert.Equal("Administrator", row.RoleId);
        Assert.Equal("create-or-reset", row.Mode);
        Assert.True(row.Apply);
        Assert.Equal("账号", row.Group);
    }

    [Fact]
    public void Row_RaisesPropertyChanged_ForMutableFields()
    {
        var row = ConfigPageModel.Build(new ConfigResult { Rows = new[] { Bios() } }, new ConfigState()).Bios[0];
        var changed = new List<string?>();
        row.PropertyChanged += (_, e) => changed.Add(e.PropertyName);

        row.Target = "Disabled";
        row.Apply = false;
        row.Note = "备注";

        Assert.Contains(nameof(ConfigPageRow.Target), changed);
        Assert.Contains(nameof(ConfigPageRow.Apply), changed);
        Assert.Contains(nameof(ConfigPageRow.Note), changed);
    }

    // ---------------- ApplyImported ----------------

    private static ConfigStateItem Imported(string type, string key, string target, bool apply,
        string roleId = "", string mode = "", string username = "")
        => new()
        {
            Type = type,
            Key = key,
            Label = key,
            Field = key,
            Target = target,
            Apply = apply,
            RoleId = roleId,
            Mode = mode,
            Username = username,
        };

    [Fact]
    public void ApplyImported_MergesNonAccountRowsByTypeAndKey_IgnoringCase()
    {
        var model = ConfigPageModel.Build(
            new ConfigResult { Rows = new[] { Bios(key: "vt"), Network(), Protocol() } }, new ConfigState());

        model.ApplyImported(new[]
        {
            Imported("BIOS", "VT", "Disabled", true),
            Imported("Network", "BMC_IP_SOURCE", "DHCP", true),
            Imported("protocol", "ipmi", "Disabled", false),
        });

        Assert.Equal("Disabled", model.Bios[0].Target);
        Assert.True(model.Bios[0].Apply);
        Assert.Equal("DHCP", model.Network[0].Target);
        Assert.True(model.Network[0].Apply);
        Assert.Equal("Disabled", model.Protocol[0].Target);
        Assert.False(model.Protocol[0].Apply);
    }

    [Fact]
    public void ApplyImported_IgnoresUnmatchedAndUnknownRows()
    {
        var model = ConfigPageModel.Build(new ConfigResult { Rows = new[] { Bios(key: "vt") } }, new ConfigState());

        model.ApplyImported(new[]
        {
            Imported("bios", "not-exist", "Enabled", true),
            Imported("unknown", "vt", "Enabled", true),
        });

        Assert.Equal("", model.Bios[0].Target);
        Assert.True(model.Bios[0].Apply); // 默认勾选未被改动
    }

    [Fact]
    public void ApplyImported_AccountMatchByUsername_OverwritesPasswordRoleModeApply()
    {
        var model = ConfigPageModel.Build(
            new ConfigResult { Rows = new[] { Account("ops") } }, new ConfigState());

        model.ApplyImported(new[]
        {
            Imported("账号", "OPS", "NewP@ss", false, roleId: "Operator", mode: "reset", username: "OPS"),
        });

        var row = Assert.Single(model.Accounts);
        Assert.Equal("ops", row.Username);
        Assert.Equal("NewP@ss", row.Password);
        Assert.Equal("Operator", row.RoleId);
        Assert.Equal("reset", row.Mode);
        Assert.False(row.Apply);
    }

    [Fact]
    public void ApplyImported_AccountKeepsDefaultsWhenImportedRoleAndModeBlank()
    {
        var model = ConfigPageModel.Build(
            new ConfigResult { Rows = new[] { Account("ops") } }, new ConfigState());

        model.ApplyImported(new[] { Imported("account", "ops", "NewP@ss", true) });

        var row = Assert.Single(model.Accounts);
        Assert.Equal("NewP@ss", row.Password);
        Assert.Equal("Administrator", row.RoleId);
        Assert.Equal("create-or-reset", row.Mode);
    }

    [Fact]
    public void ApplyImported_AccountNotFound_AddsNewRowWithSafeDefaults()
    {
        var model = ConfigPageModel.Build(new ConfigResult { Rows = new[] { Bios() } }, new ConfigState());

        model.ApplyImported(new[]
        {
            Imported("account", "newuser", "Secret1!", true, username: "newuser"),
        });

        var row = Assert.Single(model.Accounts);
        Assert.Equal("newuser", row.Username);
        Assert.Equal("Secret1!", row.Password);
        Assert.Equal("Administrator", row.RoleId);
        Assert.Equal("create-or-reset", row.Mode);
        Assert.True(row.Apply);
    }

    [Fact]
    public void ApplyImported_BiosMatchesByField_ForDuplicateUsbKey()
    {
        ConfigResultRow Usb(string field) => new()
        {
            Type = "bios",
            Key = "usb_3_0",
            Label = field,
            Group = "USB",
            Field = field,
            Current = "Auto",
            Values = new[] { "Enabled", "Disabled", "Auto" },
        };

        var model = ConfigPageModel.Build(new ConfigResult
        {
            Rows = new[]
            {
                Usb("XHCI2enable(MCM1/Die0)"),
                Usb("XHCI3enable(MCM1/Die1)"),
                Usb("XHCIController1enable(Die1)"),
            },
        }, new ConfigState());

        model.ApplyImported(new[]
        {
            Imported("bios", "XHCI2enable(MCM1/Die0)", "Disabled", true),
            Imported("bios", "XHCI3enable(MCM1/Die1)", "Enabled", true),
            Imported("bios", "XHCIController1enable(Die1)", "Auto", false),
        });

        Assert.Equal("Disabled", model.Bios[0].Target);
        Assert.Equal("Enabled", model.Bios[1].Target);
        Assert.Equal("Auto", model.Bios[2].Target);
        Assert.True(model.Bios[0].Apply);
        Assert.True(model.Bios[1].Apply);
        Assert.False(model.Bios[2].Apply);
    }

    [Fact]
    public void ApplyImported_BiosByFieldName_AndProtocolByProtocolName()
    {
        var preview = new ConfigResult
        {
            Rows = new[]
            {
                new ConfigResultRow
                {
                    Type = "bios", Key = "iommu", Label = "IOMMU", Group = "BIOS",
                    Field = "IOMMU", Current = "Disabled", Values = new[] { "Enabled", "Disabled" },
                },
                new ConfigResultRow
                {
                    Type = "protocol", Key = "ipmi_lan_access", Label = "IPMI", Group = "协议",
                    Field = "IPMI.ProtocolEnabled", Current = "Enabled",
                    Values = new[] { "Enabled", "Disabled" },
                },
            },
        };
        var model = ConfigPageModel.Build(preview, new ConfigState());

        model.ApplyImported(new[]
        {
            Imported("BIOS", "IOMMU", "Enabled", true),
            Imported("协议", "IPMI", "Disabled", true),
        });

        Assert.Equal("Enabled", model.Bios[0].Target);
        Assert.Equal("Disabled", model.Protocol[0].Target);
    }

    [Fact]
    public void BuildCatalog_UsesFieldForBios_FixedNetworkKey_AndProtocolName()
    {
        ConfigResultRow Usb(string field) => new()
        {
            Type = "bios", Key = "usb_3_0", Label = field, Group = "USB", Field = field,
            Values = new[] { "Enabled", "Disabled", "Auto" },
        };

        var preview = new ConfigResult
        {
            Rows = new[]
            {
                Usb("XHCI2enable(MCM1/Die0)"),
                Usb("XHCI3enable(MCM1/Die1)"),
                Usb("XHCIController1enable(Die1)"),
                new ConfigResultRow
                {
                    Type = "network", Key = "bmc_ip_source", Label = "BMC IP 来源",
                    Group = "网络", Field = "AddressOrigin", Values = new[] { "Static", "DHCP" }, Risky = true,
                },
                new ConfigResultRow
                {
                    Type = "protocol", Key = "ipmi_lan_access", Label = "IPMI",
                    Group = "协议", Field = "IPMI.ProtocolEnabled", Values = new[] { "Enabled", "Disabled" },
                },
                new ConfigResultRow { Type = "account", Key = "ops", Label = "ops", Field = "accounts" },
            },
        };

        var catalog = ConfigPageModel.BuildCatalog(preview);

        var biosKeys = catalog.Where(c => c.Type == "bios").Select(c => c.Key).ToList();
        Assert.Equal(3, biosKeys.Count);
        Assert.Equal(3, biosKeys.Distinct(StringComparer.OrdinalIgnoreCase).Count());
        Assert.Contains("XHCI2enable(MCM1/Die0)", biosKeys);

        var network = Assert.Single(catalog, c => c.Type == "network");
        Assert.Equal("bmc_ip_source", network.Key);

        var protocol = Assert.Single(catalog, c => c.Type == "protocol");
        Assert.Equal("IPMI", protocol.Key);
    }

    [Fact]
    public void ApplyImported_NullInput_NoThrow()
    {
        var model = ConfigPageModel.Build(new ConfigResult { Rows = new[] { Bios() } }, new ConfigState());

        model.ApplyImported(null!);

        Assert.Single(model.Bios);
    }
}
