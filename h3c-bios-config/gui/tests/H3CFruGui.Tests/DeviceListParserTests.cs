using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>
/// DeviceListParser：读 result.json 的 <c>devices</c> 数组 → <see cref="FruDeviceInfo"/> 列表。
/// 容错：文件缺失、非法 JSON、非对象根、devices 缺失/非数组 → 空列表，绝不抛；数组内非对象项跳过。
/// </summary>
public class DeviceListParserTests
{
    [Fact]
    public void Parse_SingleDevice_MapsAllFieldsAndDisplay()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "action": "List",
              "mode": "Ipmi",
              "deviceId": -1,
              "devices": [
                {
                  "id": 9,
                  "name": "RISERA",
                  "boardMfg": "Inspur",
                  "boardProduct": "RI",
                  "boardSerial": "RIR401GN0534A01",
                  "productMfg": "",
                  "productName": "",
                  "productSerial": ""
                }
              ]
            }
            """);
        var list = DeviceListParser.Parse(path);
        var d = Assert.Single(list);
        Assert.Equal(9, d.Id);
        Assert.Equal("RISERA", d.Name);
        Assert.Equal("Inspur", d.BoardMfg);
        Assert.Equal("RI", d.BoardProduct);
        Assert.Equal("RIR401GN0534A01", d.BoardSerial);
        Assert.Equal("RISERA（ID 9）", d.Display);
    }

    [Fact]
    public void Parse_MultipleDevices_PreservesOrder()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "devices": [
                { "id": 0, "name": "Builtin FRU Device" },
                { "id": 9, "name": "RISERA" },
                { "id": 15, "name": "PSU1" }
              ]
            }
            """);
        var list = DeviceListParser.Parse(path);
        Assert.Equal(3, list.Count);
        Assert.Equal(new[] { 0, 9, 15 }, list.Select(d => d.Id));
        Assert.Equal("PSU1（ID 15）", list[2].Display);
    }

    [Fact]
    public void Parse_MissingOptionalFields_DefaultsToEmptyAndSkipsNonObject()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "devices": [
                "not-an-object",
                { "id": 13, "name": "PSU2", "boardMfg": null, "boardProduct": null, "boardSerial": null }
              ]
            }
            """);
        var list = DeviceListParser.Parse(path);
        var d = Assert.Single(list);
        // 脚本侧缺失字段是 ''，但规范示例里也给过 null：一律视为空串
        Assert.Equal(13, d.Id);
        Assert.Equal("", d.BoardMfg);
        Assert.Equal("", d.BoardProduct);
        Assert.Equal("", d.BoardSerial);
    }

    [Fact]
    public void Parse_MissingOrInvalidId_SkipsEntryKeepingOthersInOrder()
    {
        // id 缺失/字符串/越界一律跳过：绝不臆造 Id=0（那是真实的 Builtin FRU Device，会写错设备）
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "devices": [
                { "id": 9, "name": "RISERA" },
                { "name": "NOID" },
                { "id": "10", "name": "STRINGID" },
                { "id": 4294967296, "name": "TOOBIG" },
                { "id": 15, "name": "PSU1" }
              ]
            }
            """);
        var list = DeviceListParser.Parse(path);
        Assert.Equal(new[] { 9, 15 }, list.Select(d => d.Id));
        Assert.Equal(new[] { "RISERA", "PSU1" }, list.Select(d => d.Name));
    }

    [Fact]
    public void Parse_DevicesMissing_IsEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """{ "success": true, "action": "Show", "deviceId": 0 }""");
        Assert.Empty(DeviceListParser.Parse(path));
    }

    [Fact]
    public void Parse_DevicesNotArray_IsEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """{ "success": true, "devices": { "id": 9 } }""");
        Assert.Empty(DeviceListParser.Parse(path));
    }

    [Fact]
    public void Parse_NonObjectRoot_IsEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """[ { "id": 9, "name": "RISERA" } ]""");
        Assert.Empty(DeviceListParser.Parse(path));
    }

    [Fact]
    public void Parse_InvalidJson_NoThrow_IsEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, "not json {{{");
        Assert.Empty(DeviceListParser.Parse(path));
    }

    [Fact]
    public void Parse_MissingFile_NoThrow_IsEmpty()
    {
        var missing = System.IO.Path.Combine(
            System.IO.Path.GetTempPath(), "h3cfrugui-missing-" + Guid.NewGuid().ToString("N") + ".json");
        Assert.Empty(DeviceListParser.Parse(missing));
    }

    [Fact]
    public void Parse_EmptyPath_IsEmpty()
        => Assert.Empty(DeviceListParser.Parse(""));

    [Fact]
    public void Parse_Utf8Bom_Tolerated()
    {
        // PowerShell 5.1 Set-Content -Encoding UTF8 落盘带 \uFEFF
        using var dir = new TempDir();
        var path = System.IO.Path.Combine(dir.Path, "result.json");
        File.WriteAllText(path, "\uFEFF{ \"devices\": [ { \"id\": 14, \"name\": \"RISERB\" } ] }");
        var d = Assert.Single(DeviceListParser.Parse(path));
        Assert.Equal("RISERB（ID 14）", d.Display);
    }

    // ---- helpers ----
    private static string WriteJson(TempDir dir, string content)
    {
        var path = System.IO.Path.Combine(dir.Path, "result.json");
        File.WriteAllText(path, content);
        return path;
    }

    private sealed class TempDir : IDisposable
    {
        public string Path { get; } = System.IO.Path.Combine(
            System.IO.Path.GetTempPath(), "h3cfrugui-tests-" + Guid.NewGuid().ToString("N"));

        public TempDir() => Directory.CreateDirectory(Path);

        public void Dispose()
        {
            try { Directory.Delete(Path, true); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
}
