using System.Globalization;
using BarcodeScanGui.Core.Excel;

namespace BarcodeScanGui.Core.Compare;

/// <summary>
/// 对比结果导出：<c>汇总 / 漏识别 / 本工具多出 / 已匹配</c> 四个工作表，表头加粗并冻结首行；
/// 文件名为 <c>对比结果-&lt;yyyyMMdd-HHmmss&gt;.xlsx</c>（同秒重复导出追加 <c>-2</c>、<c>-3</c> 不覆盖上一份），
/// 原子写入（先写同级临时文件再改名），失败不留半成品；返回绝对路径。
/// </summary>
public static class ComparisonWorkbookExporter
{
    public const string SummarySheetName = "汇总";
    public const string MissingSheetName = "漏识别";
    public const string ExtraSheetName = "本工具多出";
    public const string MatchedSheetName = "已匹配";

    private const string Placeholder = "—";
    private const string SourceSeparator = "；";

    public static string Export(string directory, ComparisonResult result, string? scannerFileName, DateTime now)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(directory);
        ArgumentNullException.ThrowIfNull(result);

        Directory.CreateDirectory(directory);

        var target = NextFreePath(
            Path.GetFullPath(Path.Combine(directory, $"对比结果-{now:yyyyMMdd-HHmmss}.xlsx")));
        var temporary = target + ".tmp-" + Guid.NewGuid().ToString("N");

        var sheets = new List<XlsxSheet>
        {
            BuildSummary(result, scannerFileName, now),
            BuildDetails(MissingSheetName, result.MissingInOurs, showScannerLocation: true),
            BuildDetails(ExtraSheetName, result.ExtraInOurs, showScannerLocation: false),
            BuildDetails(MatchedSheetName, result.Matched, showScannerLocation: true),
        };

        try
        {
            XlsxWriter.Write(temporary, sheets);
            File.Move(temporary, target, overwrite: true);
        }
        catch
        {
            TryDelete(temporary);
            throw;
        }

        return target;
    }

    /// <summary>同秒重复导出时依次追加 <c>-2</c>、<c>-3</c>…，避免覆盖上一份结果。</summary>
    private static string NextFreePath(string path)
    {
        if (!File.Exists(path))
        {
            return path;
        }

        var directory = Path.GetDirectoryName(path)!;
        var name = Path.GetFileNameWithoutExtension(path);
        var extension = Path.GetExtension(path);
        for (var index = 2; ; index++)
        {
            var candidate = Path.Combine(
                directory,
                name + "-" + index.ToString(CultureInfo.InvariantCulture) + extension);
            if (!File.Exists(candidate))
            {
                return candidate;
            }
        }
    }

    private static void TryDelete(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                File.Delete(path);
            }
        }
        catch (Exception)
        {
            // 清理临时文件失败不影响导出结果与异常原因。
        }
    }

    private static XlsxSheet BuildSummary(ComparisonResult result, string? scannerFileName, DateTime now)
    {
        var rate = result.ScannerTotal == 0
            ? 0d
            : result.MatchedCount * 100d / result.ScannerTotal;
        var rateText = rate.ToString("0.0", CultureInfo.InvariantCulture) + "%";
        var timeText = now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);

        var rows = new List<IReadOnlyList<string>>
        {
            new[] { "扫描枪条码数", result.ScannerTotal.ToString(CultureInfo.InvariantCulture) },
            new[] { "本工具码数", result.OursTotal.ToString(CultureInfo.InvariantCulture) },
            new[] { "匹配数", result.MatchedCount.ToString(CultureInfo.InvariantCulture) },
            new[] { "匹配率", rateText },
            new[] { "漏识别数", result.MissingInOurs.Count.ToString(CultureInfo.InvariantCulture) },
            new[] { "本工具多出数", result.ExtraInOurs.Count.ToString(CultureInfo.InvariantCulture) },
            new[] { "对比时间", timeText },
            new[] { "扫描枪文件名", string.IsNullOrWhiteSpace(scannerFileName) ? "（未提供）" : scannerFileName! },
        };

        return new XlsxSheet(
            SummarySheetName,
            new[] { new SheetColumn("项目", 18), new SheetColumn("内容", 44) },
            rows);
    }

    private static XlsxSheet BuildDetails(string sheetName, IReadOnlyList<ComparisonItem> items, bool showScannerLocation)
    {
        var rows = new List<IReadOnlyList<string>>(items.Count);
        foreach (var item in items)
        {
            rows.Add(new[]
            {
                item.Text,
                !showScannerLocation || string.IsNullOrWhiteSpace(item.ScannerLocation) ? Placeholder : item.ScannerLocation!,
                item.Sources.Count == 0 ? Placeholder : string.Join(SourceSeparator, item.Sources),
            });
        }

        return new XlsxSheet(
            sheetName,
            new[]
            {
                new SheetColumn("码内容", 30),
                new SheetColumn("扫描枪位置", 22),
                new SheetColumn("来源图片", 40),
            },
            rows);
    }
}
