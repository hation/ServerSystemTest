using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>
/// ResultParser：解析 result.json（success/action/mode/vendor/deviceId/verify/written/skippedAssetTag/backupFile/fields）。
/// 缺字段容错（verify/written/fields 缺省给空/默认）；非法 JSON / 文件缺失 → 不抛且 Success=false。
/// </summary>
public class ResultParserTests
{
    [Fact]
    public void Parse_ValidResult_MapsAllFields()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "action": "Set",
              "mode": "Web",
              "vendor": "H3C",
              "deviceId": 1,
              "host": "10.0.0.10",
              "fields": [
                { "key": "asset_tag", "label": "资产标签", "value": "ASSET-001" },
                { "key": "product_name", "label": "产品型号", "value": "R4900 G5" }
              ],
              "writable": ["asset_tag"],
              "written": [
                { "key": "asset_tag", "label": "资产标签", "old": "OLD-001", "new": "ASSET-001" }
              ],
              "verify": "passed",
              "skippedAssetTag": false,
              "backupFile": "C:\\bak\\10.0.0.10-20261207-backup.json"
            }
            """);
        var r = ResultParser.Parse(path);
        Assert.True(r.Success);
        Assert.Equal("Set", r.Action);
        Assert.Equal("Web", r.Mode);
        Assert.Equal("H3C", r.Vendor);
        Assert.Equal(1, r.DeviceId);
        Assert.Equal("passed", r.Verify);
        Assert.False(r.SkippedAssetTag);
        Assert.Equal(@"C:\bak\10.0.0.10-20261207-backup.json", r.BackupFile);
        Assert.Equal(2, r.Fields.Count);
        Assert.Equal(new FruResultField("asset_tag", "资产标签", "ASSET-001"), r.Fields[0]);
        Assert.Equal(new FruResultField("product_name", "产品型号", "R4900 G5"), r.Fields[1]);
        Assert.Single(r.Written);
        // written 的 Value 取脚本 written[].new，OldValue 取 written[].old
        Assert.Equal(new FruResultField("asset_tag", "资产标签", "ASSET-001") { OldValue = "OLD-001" }, r.Written[0]);
        // writable：可写字段键列表（脚本按模式决定：IPMI 12 字段 / Redfish 仅 asset_tag）
        Assert.Single(r.Writable);
        Assert.Equal("asset_tag", r.Writable[0]);
    }

    [Fact]
    public void Parse_MissingVerifyWrittenFields_Tolerated()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "action": "Show",
              "mode": "Redfish",
              "vendor": "unknown",
              "deviceId": 0
            }
            """);
        var r = ResultParser.Parse(path);
        Assert.True(r.Success);
        Assert.Equal("Show", r.Action);
        Assert.Equal("Redfish", r.Mode);
        Assert.Equal("unknown", r.Vendor);
        Assert.Equal(0, r.DeviceId);
        Assert.Equal("", r.Verify);
        Assert.False(r.SkippedAssetTag);
        Assert.Equal("", r.BackupFile);
        Assert.Empty(r.Written);
        Assert.Empty(r.Writable);
        Assert.Empty(r.Fields);
    }

    [Fact]
    public void Parse_SuccessFalse_IsNotSuccess()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": false,
              "action": "Set",
              "mode": "Web",
              "vendor": "H3C",
              "verify": "failed",
              "skippedAssetTag": false,
              "backupFile": ""
            }
            """);
        var r = ResultParser.Parse(path);
        Assert.False(r.Success);
        Assert.Equal("failed", r.Verify);
    }

    [Fact]
    public void Parse_InvalidJson_NoThrow_SuccessFalse()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, "not json {{{");
        var r = ResultParser.Parse(path);
        Assert.False(r.Success);
        Assert.Equal("", r.Action);
        Assert.Empty(r.Fields);
        Assert.Empty(r.Written);
    }

    [Fact]
    public void Parse_MissingFile_NoThrow_SuccessFalse()
    {
        var missing = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "h3cfrugui-missing-" + Guid.NewGuid().ToString("N") + ".json");
        var r = ResultParser.Parse(missing);
        Assert.False(r.Success);
        Assert.Empty(r.Fields);
        Assert.Empty(r.Written);
    }

    [Fact]
    public void Parse_PartialFieldObjects_Tolerated()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "fields": [ { "value": "X" }, "not-an-object" ],
              "written": [ { "key": "asset_tag" } ]
            }
            """);
        var r = ResultParser.Parse(path);
        Assert.True(r.Success);
        // fields[0] 缺 key/label → 默认空；非对象项跳过
        Assert.Single(r.Fields);
        Assert.Equal(new FruResultField("", "", "X"), r.Fields[0]);
        // written 缺 label/new → 默认空
        Assert.Single(r.Written);
        Assert.Equal(new FruResultField("asset_tag", "", ""), r.Written[0]);
    }

    [Fact]
    public void Parse_DeviceNameAndDevices_Mapped()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "action": "Show",
              "mode": "Ipmi",
              "deviceId": 15,
              "deviceName": "PSU1",
              "devices": [
                { "id": 15, "name": "PSU1", "boardMfg": "Inspur", "boardProduct": "PSU",
                  "boardSerial": "PSU-SN-01" }
              ]
            }
            """);
        var r = ResultParser.Parse(path);
        Assert.Equal("PSU1", r.DeviceName);
        var d = Assert.Single(r.Devices);
        Assert.Equal(15, d.Id);
        Assert.Equal("PSU1", d.Name);
        Assert.Equal("PSU-SN-01", d.BoardSerial);
        Assert.Equal("PSU1（ID 15）", d.Display);
    }

    [Fact]
    public void Parse_MissingDeviceNameAndDevices_DefaultsToEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """{ "success": true, "action": "Show", "deviceId": 0 }""");
        var r = ResultParser.Parse(path);
        Assert.Equal("", r.DeviceName);
        Assert.Empty(r.Devices);
    }

    [Fact]
    public void Parse_InvalidJson_DevicesEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, "not json {{{");
        Assert.Empty(ResultParser.Parse(path).Devices);
    }

    // ---- helpers ----
    private static string Path(TempDir dir, string name)
        => System.IO.Path.Combine(dir.Path, name);

    private static string WriteJson(TempDir dir, string content)
    {
        var path = Path(dir, "result.json");
        File.WriteAllText(path, content);
        return path;
    }

    private sealed class TempDir : IDisposable
    {
        public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "h3cfrugui-tests-" + Guid.NewGuid().ToString("N"));

        public TempDir() => Directory.CreateDirectory(Path);

        public void Dispose()
        {
            try { Directory.Delete(Path, true); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
}
