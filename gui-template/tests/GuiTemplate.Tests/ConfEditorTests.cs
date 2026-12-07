using GuiTemplate.Core;

namespace GuiTemplate.Tests;

public class ConfEditorTests
{
    private static string WriteTempConf(string content)
    {
        var path = Path.Combine(Path.GetTempPath(), $"conf_test_{Guid.NewGuid():N}.conf");
        File.WriteAllText(path, content);
        return path;
    }

    [Fact]
    public void LoadAll_SkipsCommentsBlankSections()
    {
        var path = WriteTempConf(
            "# 注释\nSAMPLE_MIB=1024\n\n[Section]\nKEY=1\nVERIFY_FULL_DISK=0 # 行尾注释\n");
        var map = ConfEditor.LoadAll(path);
        Assert.Equal("1024", map["SAMPLE_MIB"]);
        Assert.Equal("1", map["KEY"]);
        Assert.Equal("0", map["VERIFY_FULL_DISK"]);   // 行尾注释被去掉
        File.Delete(path);
    }

    [Fact]
    public void Save_PreservesCommentsAndOrder_OnlyReplacesEdits()
    {
        var path = WriteTempConf(
            "# 头部注释\nSAMPLE_MIB=1024\nVERIFY_FULL_DISK=0\n# 尾部注释\n");
        Assert.True(ConfEditor.Save(path, new Dictionary<string, string>
        {
            ["SAMPLE_MIB"] = "2048",
            ["UNKNOWN_KEY"] = "x",   // 文件中没有的键不回写
        }));

        var lines = File.ReadAllLines(path);
        Assert.Equal("# 头部注释", lines[0]);
        Assert.Equal("SAMPLE_MIB=2048", lines[1]);
        Assert.Equal("VERIFY_FULL_DISK=0", lines[2]);   // 未编辑的键原样
        Assert.Equal("# 尾部注释", lines[3]);
        File.Delete(path);
    }

    [Fact]
    public void Save_MissingFile_ReturnsFalse()
    {
        Assert.False(ConfEditor.Save(@"Z:\不存在\file.conf", new Dictionary<string, string>()));
    }
}
