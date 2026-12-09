using ClosedXML.Excel;
using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class ExcelConfigServiceTests
{
    private static readonly ConfigItemDescriptor[] Catalog =
    {
        new()
        {
            Type = "bios", Key = "boot_mode", Label = "启动模式", Group = "BIOS",
            Field = "BootMode", Values = new[] { "UEFI", "Legacy" }, Default = "UEFI", Risky = false
        },
        new()
        {
            Type = "network", Key = "dhcp", Label = "DHCP", Group = "网络",
            Field = "Dhcp", Values = new[] { "是", "否" }, Default = "否", Risky = true
        },
        new()
        {
            Type = "protocol", Key = "snmp", Label = "SNMP", Group = "协议",
            Field = "Snmp", Values = new[] { "启用", "禁用" }, Default = "禁用", Risky = false
        }
    };

    private static readonly string[] Header = { "类型", "配置项", "目标值", "角色", "是否启用", "备注" };

    private static string TempXlsx()
        => Path.Combine(Path.GetTempPath(), "h3c-excel-" + Guid.NewGuid().ToString("N") + ".xlsx");

    private static void WriteWorkbook(string path, params string[][] rows)
    {
        using var wb = new XLWorkbook();
        var ws = wb.Worksheets.Add("Sheet1");
        for (var c = 0; c < Header.Length; c++) { ws.Cell(1, c + 1).Value = Header[c]; }
        for (var r = 0; r < rows.Length; r++)
        {
            for (var c = 0; c < rows[r].Length && c < Header.Length; c++) { ws.Cell(r + 2, c + 1).Value = rows[r][c]; }
        }
        wb.SaveAs(path);
    }

    [Fact]
    public void ImportValidWorkbook_MapsAllFourTypes()
    {
        var path = TempXlsx();
        try
        {
            WriteWorkbook(path,
                new[] { "BIOS", "boot_mode", "UEFI", "", "是", "" },
                new[] { "网络", "dhcp", "是", "admin", "", "" },
                new[] { "协议", "snmp", "禁用", "", "0", "" },
                new[] { "账号", "admin", "P@ss", "管理员", "是", "" });

            var result = new ExcelConfigService().Import(path, Catalog);

            Assert.Empty(result.Errors);
            Assert.Equal(4, result.Rows.Count);

            var bios = result.Rows.Single(r => r.Type == "bios");
            Assert.Equal("boot_mode", bios.Key);
            Assert.Equal("UEFI", bios.Target);
            Assert.True(bios.Apply);

            var network = result.Rows.Single(r => r.Type == "network");
            Assert.Equal("dhcp", network.Key);
            Assert.Equal("是", network.Target);
            Assert.False(network.Apply); // 风险项 + 空「是否启用」→ 默认不启用

            var protocol = result.Rows.Single(r => r.Type == "protocol");
            Assert.Equal("snmp", protocol.Key);
            Assert.Equal("禁用", protocol.Target);
            Assert.False(protocol.Apply); // "0"

            var account = result.Rows.Single(r => r.Type == "account");
            Assert.Equal("admin", account.Key);
            Assert.Equal("P@ss", account.Target);
            Assert.Equal("管理员", account.RoleId);
            Assert.True(account.Apply);
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ImportInvalidRows_CollectsErrorsWithRowNumbers_AndKeepsValidRows()
    {
        var path = TempXlsx();
        try
        {
            WriteWorkbook(path,
                new[] { "未知类型", "x", "y", "", "是", "" },   // 行 2：未知类型
                new[] { "BIOS", "unknown_key", "UEFI", "", "是", "" }, // 行 3：未知配置项
                new[] { "BIOS", "boot_mode", "BadValue", "", "是", "" }, // 行 4：非法目标值
                new[] { "账号", "admin2", "", "管理员", "是", "" }, // 行 5：账号缺密码
                new[] { "BIOS", "boot_mode", "UEFI", "", "是", "" }); // 行 6：合法

            var result = new ExcelConfigService().Import(path, Catalog);

            Assert.Equal(4, result.Errors.Count);
            Assert.Equal(new[] { 2, 3, 4, 5 }, result.Errors.Select(e => e.Row).OrderBy(r => r).ToArray());
            Assert.Single(result.Rows);
            Assert.Equal("boot_mode", result.Rows[0].Key);
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ExportModified_WritesOnlyAppliedRows()
    {
        var path = TempXlsx();
        try
        {
            var applied = ConfigStateItem.Create("bios", "boot_mode", "启动模式", "BootMode", false);
            applied.Target = "Legacy";
            var skipped = ConfigStateItem.Create("network", "dhcp", "DHCP", "Dhcp", true);
            skipped.Target = "是"; // Apply=false → 不导出
            var account = ConfigStateItem.Create("account", "admin", "admin", "", false);
            account.Target = "secret";
            account.RoleId = "管理员";

            new ExcelConfigService().ExportModified(path, new[] { applied, skipped, account });

            using var wb = new XLWorkbook(path);
            var ws = wb.Worksheet("本次修改项");
            Assert.Equal(Header, Enumerable.Range(1, 6).Select(c => ws.Cell(1, c).GetString()).ToArray());

            var dataRows = ws.RowsUsed().Skip(1).ToList();
            Assert.Equal(2, dataRows.Count);
            var accountRow = dataRows.Single(r => r.Cell(1).GetString() == "账号");
            Assert.Equal("secret", accountRow.Cell(3).GetString());
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ExportFull_WritesTwoSheets_AndOmitsAccountPasswordInFullSheet()
    {
        var path = TempXlsx();
        try
        {
            var applied = ConfigStateItem.Create("bios", "boot_mode", "启动模式", "BootMode", false);
            applied.Target = "Legacy";
            var account = ConfigStateItem.Create("account", "admin", "admin", "", false);
            account.Target = "secret";
            account.RoleId = "管理员";

            new ExcelConfigService().ExportFull(path, new[] { applied }, new[] { applied, account });

            using var wb = new XLWorkbook(path);
            Assert.True(wb.Worksheets.Contains("本次修改项"));
            Assert.True(wb.Worksheets.Contains("完整当前配置"));

            var full = wb.Worksheet("完整当前配置");
            var fullHeaders = Enumerable.Range(1, 6).Select(c => full.Cell(1, c).GetString()).ToArray();
            Assert.Equal(Header, fullHeaders);

            var accountRow = full.RowsUsed().Skip(1).Single(r => r.Cell(1).GetString() == "账号");
            Assert.Equal("", accountRow.Cell(3).GetString()); // 完整表不写密码
            Assert.DoesNotContain("密码", fullHeaders);
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void WriteTemplate_WritesOneSampleRowPerCatalogItem()
    {
        var path = TempXlsx();
        try
        {
            new ExcelConfigService().WriteTemplate(path, Catalog);

            using var wb = new XLWorkbook(path);
            var ws = wb.Worksheet("配置模板");
            Assert.Equal(Header, Enumerable.Range(1, 6).Select(c => ws.Cell(1, c).GetString()).ToArray());

            var dataRows = ws.RowsUsed().Skip(1).ToList();
            Assert.Equal(Catalog.Length, dataRows.Count);
            foreach (var descriptor in Catalog)
            {
                var row = dataRows.Single(r => r.Cell(2).GetString() == descriptor.Key);
                Assert.Equal(descriptor.Default, row.Cell(3).GetString());
            }
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ImportMissingTargetOrUsername_CollectsErrorsWithRowNumbers()
    {
        var path = TempXlsx();
        try
        {
            WriteWorkbook(path,
                new[] { "BIOS", "boot_mode", "", "", "是", "" },      // 行 2：非账号缺目标值
                new[] { "网络", "dhcp", "", "", "是", "" },           // 行 3：非账号缺目标值
                new[] { "账号", "", "P@ss", "管理员", "是", "" },      // 行 4：账号缺用户名
                new[] { "账号", "admin", "", "管理员", "是", "" },     // 行 5：账号缺密码
                new[] { "BIOS", "boot_mode", "UEFI", "", "是", "" });  // 行 6：合法

            var result = new ExcelConfigService().Import(path, Catalog);

            Assert.Equal(new[] { 2, 3, 4, 5 }, result.Errors.Select(e => e.Row).OrderBy(r => r).ToArray());
            Assert.Contains(result.Errors, e => e.Row == 2 && e.Message.Contains("缺少目标值"));
            Assert.Contains(result.Errors, e => e.Row == 3 && e.Message.Contains("缺少目标值"));
            Assert.Contains(result.Errors, e => e.Row == 4 && e.Message.Contains("缺少用户名"));
            Assert.Contains(result.Errors, e => e.Row == 5 && e.Message.Contains("缺少密码"));

            var row = Assert.Single(result.Rows);
            Assert.Equal("UEFI", row.Target);
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ExportModified_ThenImport_WithPreviewCatalog_RoundTrips()
    {
        var preview = new ConfigResult
        {
            Rows = new[]
            {
                new ConfigResultRow
                {
                    Type = "bios", Key = "iommu", Label = "IOMMU", Group = "BIOS", Field = "IOMMU",
                    Current = "Disabled", Values = new[] { "Enabled", "Disabled" },
                },
                new ConfigResultRow
                {
                    Type = "bios", Key = "usb_3_0", Label = "XHCI2", Group = "USB",
                    Field = "XHCI2enable(MCM1/Die0)", Current = "Auto",
                    Values = new[] { "Enabled", "Disabled", "Auto" },
                },
                new ConfigResultRow
                {
                    Type = "network", Key = "bmc_ip_source", Label = "BMC IP 来源", Group = "网络",
                    Field = "AddressOrigin", Current = "Static",
                    Values = new[] { "Static", "DHCP" }, Risky = true,
                },
                new ConfigResultRow
                {
                    Type = "protocol", Key = "ipmi_lan_access", Label = "IPMI", Group = "协议",
                    Field = "IPMI.ProtocolEnabled", Current = "Enabled",
                    Values = new[] { "Enabled", "Disabled" },
                },
            },
        };
        var catalog = ConfigPageModel.BuildCatalog(preview);

        // 与 ConfigWindow 导出一致：Key 写导入标识（BIOS=Field、network=bmc_ip_source、protocol=协议名）。
        var exported = new[]
        {
            new ConfigStateItem { Type = "bios", Key = "IOMMU", Label = "IOMMU", Field = "IOMMU", Target = "Enabled", Apply = true },
            new ConfigStateItem { Type = "bios", Key = "XHCI2enable(MCM1/Die0)", Label = "XHCI2", Field = "XHCI2enable(MCM1/Die0)", Target = "Disabled", Apply = true },
            new ConfigStateItem { Type = "network", Key = "bmc_ip_source", Label = "BMC IP 来源", Field = "AddressOrigin", Target = "DHCP", Apply = true },
            new ConfigStateItem { Type = "protocol", Key = "IPMI", Label = "IPMI", Field = "IPMI.ProtocolEnabled", Target = "Disabled", Apply = true },
        };

        var path = TempXlsx();
        try
        {
            var service = new ExcelConfigService();
            service.ExportModified(path, exported);
            var imported = service.Import(path, catalog);

            Assert.Empty(imported.Errors);
            Assert.Equal(4, imported.Rows.Count);
            Assert.Contains(imported.Rows, r => r.Type == "bios" && r.Key == "IOMMU" && r.Target == "Enabled");
            Assert.Contains(imported.Rows, r => r.Type == "bios" && r.Key == "XHCI2enable(MCM1/Die0)" && r.Target == "Disabled");
            Assert.Contains(imported.Rows, r => r.Type == "network" && r.Key == "bmc_ip_source" && r.Target == "DHCP");
            Assert.Contains(imported.Rows, r => r.Type == "protocol" && r.Key == "IPMI" && r.Target == "Disabled");
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ImportTypeValues_AreCaseInsensitive()
    {
        var path = TempXlsx();
        try
        {
            WriteWorkbook(path,
                new[] { "bios", "boot_mode", "UEFI", "", "是", "" },
                new[] { "NETWORK", "dhcp", "是", "", "是", "" },
                new[] { "Protocol", "snmp", "禁用", "", "是", "" },
                new[] { "Account", "admin", "P@ss", "管理员", "是", "" });

            var result = new ExcelConfigService().Import(path, Catalog);

            Assert.Empty(result.Errors);
            Assert.Equal(4, result.Rows.Count);
            Assert.Contains(result.Rows, r => r.Type == "bios");
            Assert.Contains(result.Rows, r => r.Type == "network" && r.Key == "dhcp");
            Assert.Contains(result.Rows, r => r.Type == "protocol" && r.Key == "snmp");
            Assert.Contains(result.Rows, r => r.Type == "account" && r.Target == "P@ss");
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ExportFull_AccountTypeCaseVariant_StillOmitsPasswordInFullSheet()
    {
        var path = TempXlsx();
        try
        {
            var account = new ConfigStateItem
            {
                Type = "Account", Key = "admin", Target = "secret", Apply = true, RoleId = "管理员"
            };

            new ExcelConfigService().ExportFull(path, new[] { account }, new[] { account });

            using var wb = new XLWorkbook(path);
            var full = wb.Worksheet("完整当前配置");
            var accountRow = full.RowsUsed().Skip(1).Single(r => r.Cell(2).GetString() == "admin");
            Assert.Equal("", accountRow.Cell(3).GetString());

            var modified = wb.Worksheet("本次修改项");
            var modifiedRow = modified.RowsUsed().Skip(1).Single(r => r.Cell(2).GetString() == "admin");
            Assert.Equal("secret", modifiedRow.Cell(3).GetString());
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ImportTypeCatalogMismatch_ProducesErrorWithRowNumber()
    {
        var path = TempXlsx();
        try
        {
            WriteWorkbook(path,
                new[] { "网络", "boot_mode", "UEFI", "", "是", "" }, // 行 2：类型与目录不一致
                new[] { "BIOS", "boot_mode", "UEFI", "", "是", "" }); // 行 3：合法

            var result = new ExcelConfigService().Import(path, Catalog);

            var error = Assert.Single(result.Errors);
            Assert.Equal(2, error.Row);
            Assert.Single(result.Rows);
            Assert.Equal("bios", result.Rows[0].Type);
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ImportInvalidEnable_ProducesErrorsAndDoesNotApply()
    {
        var path = TempXlsx();
        try
        {
            WriteWorkbook(path,
                new[] { "BIOS", "boot_mode", "UEFI", "", "no", "" },    // 行 2：非法
                new[] { "BIOS", "boot_mode", "Legacy", "", "禁用", "" }, // 行 3：非法
                new[] { "账号", "admin", "P@ss", "管理员", "no", "" },    // 行 4：非法
                new[] { "BIOS", "boot_mode", "UEFI", "", "是", "" });    // 行 5：合法

            var result = new ExcelConfigService().Import(path, Catalog);

            Assert.Equal(new[] { 2, 3, 4 }, result.Errors.Select(e => e.Row).OrderBy(r => r).ToArray());
            var row = Assert.Single(result.Rows);
            Assert.Equal("UEFI", row.Target);
            Assert.True(row.Apply);
        }
        finally { File.Delete(path); }
    }
}
