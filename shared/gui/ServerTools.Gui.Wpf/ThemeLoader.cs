using System;
using System.Linq;
using System.Windows;

namespace ServerTools.Gui.Wpf;

/// <summary>
/// 主题加载器：把深色覆盖字典按 pack URI 幂等地挂到应用顶层合并字典末尾
/// （后合并的优先，用于覆盖 HandyControl Theme.xaml 中不随皮肤切换的固定颜色键），
/// 浅色切换时再幂等移除。行为等价于各壳 App.xaml.cs 的「2b) 深色覆盖」段。
/// </summary>
public static class ThemeLoader
{
    /// <summary>
    /// 幂等地把 <paramref name="packUri"/> 指向的 ResourceDictionary 追加到
    /// <see cref="Application.Current"/> 顶层 MergedDictionaries 末尾（已存在则不重复添加）。
    /// <see cref="Application.Current"/> 为 null 时安全返回。
    /// </summary>
    public static void ApplyDarkOverride(string packUri)
    {
        var resources = Application.Current?.Resources;
        if (resources is null) { return; }

        if (Find(resources, packUri) is not null) { return; }

        resources.MergedDictionaries.Add(new ResourceDictionary { Source = new Uri(packUri, UriKind.Absolute) });
    }

    /// <summary>
    /// 幂等地移除 <see cref="ResourceDictionary.Source"/> 以 <paramref name="packUri"/> 结尾的字典
    /// （浅色切换时调用）。<see cref="Application.Current"/> 为 null 时安全返回。
    /// </summary>
    public static void RemoveDarkOverride(string packUri)
    {
        var resources = Application.Current?.Resources;
        if (resources is null) { return; }

        var existing = Find(resources, packUri);
        if (existing is not null) { resources.MergedDictionaries.Remove(existing); }
    }

    private static ResourceDictionary? Find(ResourceDictionary resources, string packUri)
        => resources.MergedDictionaries.FirstOrDefault(
            d => d.Source?.ToString().EndsWith(packUri, StringComparison.Ordinal) == true);
}
