using System;
using System.IO;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// BatchRequestFactory：把弹窗「批量执行」参数校验 + 请求组装抽成纯逻辑。
/// 校验不通过一律抛 <see cref="ArgumentException"/>（可读中文消息），便于弹窗直接弹提示。
/// </summary>
public sealed class BatchRequestFactoryTests
{
    [Fact]
    public void Build_Bios_Ok() =>
        Assert.Equal("bios", BatchRequestFactory.Build("bios", new[] { "10.0.0.12", "" }, "admin", "p", TempConfigJson(), null, null).Kind);

    [Fact]
    public void Build_DedupsAndTrimsHosts()
    {
        var req = BatchRequestFactory.Build("bios", new[] { " 10.0.0.12 ", "10.0.0.12", "" }, "admin", null, TempConfigJson(), null, null);
        Assert.Equal(new[] { "10.0.0.12" }, req.Hosts);
    }

    [Fact]
    public void Build_Bios_RequiresExistingConfig() =>
        Assert.Throws<ArgumentException>(() => BatchRequestFactory.Build("bios", new[] { "10.0.0.12" }, "admin", null, @"C:\nope.json", null, null));

    [Fact]
    public void Build_Fru_RequiresKeyValueSet() =>
        Assert.Throws<ArgumentException>(() => BatchRequestFactory.Build("fru", new[] { "10.0.0.12" }, "admin", null, null, 1, "ProductNameOnlyNoEquals"));

    [Fact]
    public void Build_UnknownKind_Throws() =>
        Assert.Throws<ArgumentException>(() => BatchRequestFactory.Build("nope", new[] { "10.0.0.12" }, "admin", null, null, null, null));

    /// <summary>生成一个实际存在的 *.json 文件路径（尽力清理其占位的临时文件）。</summary>
    private static string TempConfigJson()
    {
        var placeholder = Path.GetTempFileName();
        var jsonPath = placeholder + ".json";
        File.WriteAllText(jsonPath, "{}");
        try { File.Delete(placeholder); } catch { /* 尽力清理，失败可忽略 */ }
        return jsonPath;
    }
}
