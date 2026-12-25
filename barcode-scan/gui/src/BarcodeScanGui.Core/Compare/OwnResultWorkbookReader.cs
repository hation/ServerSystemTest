using BarcodeScanGui.Core.Excel;

namespace BarcodeScanGui.Core.Compare;

/// <summary>
/// 读本工具导出的「扫码结果-*.xlsx」：按表头定位 <c>码内容</c> / <c>来源图片（#图内序号）</c> / <c>状态</c> 列（多个 sheet 都有
/// 表头时按「sheet 顺序, 行号」取第一个），只收「状态 = 已识别」且码内容非 <c>—</c> 的行；来源图片按「；」拆开后
/// 原样保留 <c>图名#图内序号</c>（与当前批次模式的展示口径一致，便于逐张自证位置）。
/// </summary>
public static class OwnResultWorkbookReader
{
    private const string TextHeader = "码内容";
    private const string SourcesHeader = "来源图片";
    private const string StatusHeader = "状态";
    private const string Placeholder = "—";
    private const string RecognizedStatus = "已识别";
    private const char SourceSeparator = '；';

    public static IReadOnlyList<ComparisonCode> Read(string path)
    {
        var cells = XlsxReader.Read(path);

        var header = FindHeader(cells)
            ?? throw new InvalidDataException("这不是本工具导出的结果文件（未找到『码内容』列）");

        var rows = cells
            .Where(cell => cell.SheetName == header.SheetName && cell.RowIndex > header.RowIndex)
            .GroupBy(cell => cell.RowIndex);

        var codes = new List<ComparisonCode>();
        foreach (var row in rows.OrderBy(group => group.Key))
        {
            var textCell = row.FirstOrDefault(cell => cell.ColumnIndex == header.TextColumn);
            if (textCell is null)
            {
                continue;
            }

            var text = textCell.Text.Trim();
            if (text.Length == 0 || text == Placeholder)
            {
                continue;
            }

            if (header.StatusColumn is not null)
            {
                var status = row.FirstOrDefault(cell => cell.ColumnIndex == header.StatusColumn.Value)?.Text.Trim();
                if (!string.Equals(status, RecognizedStatus, StringComparison.Ordinal))
                {
                    continue;
                }
            }

            var sources = header.SourcesColumn is null
                ? new List<string>()
                : ParseSources(row.FirstOrDefault(cell => cell.ColumnIndex == header.SourcesColumn.Value)?.Text);

            codes.Add(new ComparisonCode(text, sources));
        }

        return codes;
    }

    private static Header? FindHeader(IReadOnlyList<XlsxCell> cells)
    {
        var sheetOrder = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var cell in cells)
        {
            if (!sheetOrder.ContainsKey(cell.SheetName))
            {
                sheetOrder[cell.SheetName] = sheetOrder.Count;
            }
        }

        foreach (var row in cells
                     .GroupBy(cell => (cell.SheetName, cell.RowIndex))
                     .OrderBy(group => sheetOrder[group.Key.SheetName])
                     .ThenBy(group => group.Key.RowIndex))
        {
            var textColumn = FindColumn(row, TextHeader);
            if (textColumn is null)
            {
                continue;
            }

            return new Header(
                row.Key.SheetName,
                row.Key.RowIndex,
                textColumn.Value,
                FindColumn(row, SourcesHeader),
                FindColumn(row, StatusHeader));
        }

        return null;
    }

    private static int? FindColumn(IEnumerable<XlsxCell> row, string headerText)
    {
        foreach (var cell in row)
        {
            if (HeaderText(cell.Text) == headerText)
            {
                return cell.ColumnIndex;
            }
        }

        return null;
    }

    /// <summary>表头允许带 <c>（…）</c> / <c>(…)</c> 后缀，例如 <c>来源图片（#图内序号）</c>。</summary>
    private static string HeaderText(string text)
    {
        var trimmed = text.Trim();
        var bracket = trimmed.IndexOfAny(new[] { '（', '(' });
        return (bracket >= 0 ? trimmed[..bracket] : trimmed).Trim();
    }

    /// <summary>「来源图片」按「；」拆开，保留导出时的 <c>图名#图内序号</c> 文本（不剥后缀），同图去重。</summary>
    private static List<string> ParseSources(string? text)
    {
        var sources = new List<string>();
        if (string.IsNullOrWhiteSpace(text))
        {
            return sources;
        }

        foreach (var part in text.Split(SourceSeparator))
        {
            var source = part.Trim();
            if (source.Length > 0 && !sources.Contains(source, StringComparer.Ordinal))
            {
                sources.Add(source);
            }
        }

        return sources;
    }

    private sealed record Header(string SheetName, int RowIndex, int TextColumn, int? SourcesColumn, int? StatusColumn);
}
