using BarcodeScanGui.Core.Excel;

namespace BarcodeScanGui.Core.Compare;

/// <summary>扫描枪文件里的一个单元格（保留 sheet 名与地址，便于定位漏识别）。</summary>
public sealed record ScannerCell(string SheetName, string Address, string Text);

/// <summary>
/// 扫描枪 Excel 导入结果。<see cref="Codes"/> 为去重后的码文本（保留原始大小写，按读取顺序）；
/// <see cref="UsedColumns"/> 形如 <c>Sheet1!C</c>，逐 sheet 列出选中的列；某个 sheet 一列都没挑到时该 sheet 记作
/// <c>Sheet2!（全部单元格）</c>，整本工作簿一列都没挑到时为单个 <c>（全部单元格）</c>；
/// <see cref="Locations"/> 给出每个码首次出现的完整地址（如 <c>Sheet1!C5</c>）。
/// </summary>
public sealed record ScannerImportResult(
    IReadOnlyList<string> Codes,
    IReadOnlyList<string> UsedColumns,
    int CandidateCount,
    int SheetCount,
    IReadOnlyDictionary<string, string>? Locations = null);

/// <summary>
/// 从扫描枪导出的 .xlsx 里挑出条码列并去重，宁少勿滥。逐 sheet 判定后合并各 sheet 的选中列：
/// ① 该 sheet 首个非空行的表头含条码类关键词（<c>条码 / barcode / 扫码码 / 二维码 / QR / SN / serial / 序列号 / code</c>）
///    且该列复核通过（knownCodes 命中 ≥1 或「像条码」占比 ≥60%）→ 用命中的列；
/// ② 该 sheet 无表头命中 → 按 knownCodes 归一化命中数挑列（至少 2 次命中）；
/// ③ 该 sheet 仍无命中 → 按「像条码」比例挑列（候选 ≥2 且占比 ≥80%，序号码 / 时间序列号 / 数量已被
///    <see cref="LooksLikeBarcodeValue"/> 排除）；
/// ④ 该 sheet 一列都没挑到 → 该 sheet 退化为全表所有像条码的单元格。
/// 已选中的列不再用 <see cref="LooksLikeBarcodeValue"/> 过滤值（纯字母码、含空格码都保留），只排除表头文本与日期 / 时间值。
/// </summary>
public static class ScannerWorkbookReader
{
    /// <summary>一列都没挑到时的回退标记（此时取全表所有像条码的单元格）。</summary>
    private const string AllCells = "（全部单元格）";

    /// <summary>表头关键词（小写，命中即视为条码列候选）：中文标识 + 英文列名缩写。</summary>
    private static readonly string[] HeaderKeywords =
    {
        "条码", "barcode", "扫码码", "二维码", "qr", "sn", "serial", "序列号", "code",
    };

    public static ScannerImportResult Read(string path, IReadOnlyCollection<string>? knownCodes = null)
    {
        var cells = XlsxReader.Read(path);

        var sheetOrder = new List<string>();
        var columnCells = new Dictionary<(string Sheet, string Column), List<XlsxCell>>();
        var columnOrder = new List<(string Sheet, string Column)>();

        foreach (var cell in cells)
        {
            if (!sheetOrder.Contains(cell.SheetName))
            {
                sheetOrder.Add(cell.SheetName);
            }

            var key = (cell.SheetName, ColumnLetters(cell.Address));
            if (!columnCells.TryGetValue(key, out var list))
            {
                list = new List<XlsxCell>();
                columnCells[key] = list;
                columnOrder.Add(key);
            }

            list.Add(cell);
        }

        var known = BuildKnownSet(knownCodes);
        var candidateCount = cells.Count(cell => LooksLikeBarcodeValue(cell.Text));
        var firstRowBySheet = FirstRowBySheet(columnCells, columnOrder);
        var selected = SelectColumns(columnCells, columnOrder, sheetOrder, firstRowBySheet, known);
        var selectedSheets = selected.Select(key => key.Sheet).ToHashSet(StringComparer.Ordinal);
        var selectedSet = new HashSet<(string Sheet, string Column)>(selected);

        var usedColumns = new List<string>();
        foreach (var sheet in sheetOrder)
        {
            var columns = selected
                .Where(key => string.Equals(key.Sheet, sheet, StringComparison.Ordinal))
                .Select(key => key.Sheet + "!" + key.Column)
                .ToList();

            if (columns.Count > 0)
            {
                usedColumns.AddRange(columns);
            }
            else if (selected.Count > 0)
            {
                usedColumns.Add(sheet + "!" + AllCells);
            }
        }

        if (usedColumns.Count == 0)
        {
            usedColumns.Add(AllCells);
        }

        var codes = new List<string>();
        var locations = new Dictionary<string, string>(StringComparer.Ordinal);

        foreach (var cell in cells)
        {
            var key = (cell.SheetName, ColumnLetters(cell.Address));
            var isSelectedColumn = selectedSet.Contains(key);
            if (selectedSheets.Contains(cell.SheetName) && !isSelectedColumn)
            {
                continue;
            }

            var text = cell.Text.Trim();
            if (isSelectedColumn)
            {
                if (!IsUsableSelectedValue(text, firstRowBySheet[cell.SheetName], cell.RowIndex))
                {
                    continue;
                }
            }
            else if (!LooksLikeBarcodeValue(text) && !known.Contains(NormalizeForMatch(text)))
            {
                continue;
            }

            if (locations.ContainsKey(text))
            {
                continue;
            }

            locations[text] = cell.SheetName + "!" + cell.Address;
            codes.Add(text);
        }

        return new ScannerImportResult(codes, usedColumns, candidateCount, sheetOrder.Count, locations);
    }

    /// <summary>逐 sheet 挑列并合并：先表头+复核，再 knownCodes 命中，最后严格比例；都落空则整张表兜底。</summary>
    private static List<(string Sheet, string Column)> SelectColumns(
        IReadOnlyDictionary<(string Sheet, string Column), List<XlsxCell>> columnCells,
        IReadOnlyList<(string Sheet, string Column)> columnOrder,
        IReadOnlyList<string> sheetOrder,
        IReadOnlyDictionary<string, int> firstRowBySheet,
        HashSet<string> known)
    {
        var selected = new HashSet<(string Sheet, string Column)>();
        foreach (var sheet in sheetOrder)
        {
            var sheetColumns = columnOrder
                .Where(key => string.Equals(key.Sheet, sheet, StringComparison.Ordinal))
                .ToList();

            var byHeader = sheetColumns
                .Where(key => IsHeaderHit(columnCells[key], firstRowBySheet[key.Sheet]))
                .Where(key => PassesHeaderVerification(columnCells[key], firstRowBySheet[key.Sheet], known))
                .ToList();
            if (byHeader.Count > 0)
            {
                selected.UnionWith(byHeader);
                continue;
            }

            var byKnownHits = SelectByKnownHits(sheetColumns, columnCells, known);
            if (byKnownHits.Count > 0)
            {
                selected.UnionWith(byKnownHits);
                continue;
            }

            selected.UnionWith(SelectByRatio(sheetColumns, columnCells, firstRowBySheet));
        }

        return columnOrder.Where(key => selected.Contains(key)).ToList();
    }

    private static Dictionary<string, int> FirstRowBySheet(
        IReadOnlyDictionary<(string Sheet, string Column), List<XlsxCell>> columnCells,
        IReadOnlyList<(string Sheet, string Column)> columnOrder)
    {
        var firstRowBySheet = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var key in columnOrder)
        {
            var firstRow = columnCells[key].Min(cell => cell.RowIndex);
            if (!firstRowBySheet.TryGetValue(key.Sheet, out var existing) || firstRow < existing)
            {
                firstRowBySheet[key.Sheet] = firstRow;
            }
        }

        return firstRowBySheet;
    }

    /// <summary>该列首行（表头行）文本是否含条码关键词。</summary>
    private static bool IsHeaderHit(List<XlsxCell> cells, int firstRow) =>
        cells.FirstOrDefault(cell => cell.RowIndex == firstRow) is { } header && ContainsHeaderKeyword(header.Text);

    /// <summary>
    /// 表头命中后的复核：knownCodes 至少命中 1 次，或数据区「像条码」占比 ≥60%；
    /// 否则「备注编号」「扫码时间」这类列不会被选中。
    /// </summary>
    private static bool PassesHeaderVerification(List<XlsxCell> cells, int firstRow, HashSet<string> known)
    {
        var dataCells = cells.Where(cell => cell.RowIndex > firstRow).ToList();
        if (dataCells.Count == 0)
        {
            dataCells = cells.Where(cell => cell.RowIndex != firstRow).ToList();
        }

        if (dataCells.Count == 0)
        {
            return false;
        }

        if (known.Count > 0 && dataCells.Any(cell => known.Contains(NormalizeForMatch(cell.Text))))
        {
            return true;
        }

        var codeLike = dataCells.Count(cell => LooksLikeBarcodeValue(cell.Text));
        return codeLike >= dataCells.Count * 0.6;
    }

    private static List<(string Sheet, string Column)> SelectByKnownHits(
        IReadOnlyList<(string Sheet, string Column)> sheetColumns,
        IReadOnlyDictionary<(string Sheet, string Column), List<XlsxCell>> columnCells,
        HashSet<string> known)
    {
        if (known.Count == 0 || sheetColumns.Count == 0)
        {
            return new List<(string Sheet, string Column)>();
        }

        var hits = sheetColumns
            .Select(key => (key, count: columnCells[key].Count(cell => known.Contains(NormalizeForMatch(cell.Text)))))
            .ToList();
        var maxHit = hits.Max(entry => entry.count);
        if (maxHit < 2)
        {
            return new List<(string Sheet, string Column)>();
        }

        var threshold = Math.Max(2, maxHit * 0.3);
        return hits.Where(entry => entry.count >= threshold).Select(entry => entry.key).ToList();
    }

    private static List<(string Sheet, string Column)> SelectByRatio(
        IReadOnlyList<(string Sheet, string Column)> sheetColumns,
        IReadOnlyDictionary<(string Sheet, string Column), List<XlsxCell>> columnCells,
        IReadOnlyDictionary<string, int> firstRowBySheet) =>
        sheetColumns
            .Where(key =>
            {
                var cells = columnCells[key];
                var firstRow = firstRowBySheet[key.Sheet];
                // 无表头时首行本身就是数据：不能按固定行号裁掉，否则单行批次永远凑不够 2 个候选。
                var firstRowIsHeader = cells.Any(cell => cell.RowIndex == firstRow && IsHeaderKeywordText(cell.Text));
                var dataCells = firstRowIsHeader
                    ? cells.Where(cell => cell.RowIndex > firstRow).ToList()
                    : cells;

                if (dataCells.Count == 0)
                {
                    return false;
                }

                var candidates = dataCells.Count(cell => LooksLikeBarcodeValue(cell.Text));
                return candidates >= 2 && candidates >= dataCells.Count * 0.8;
            })
            .ToList();

    private static bool ContainsHeaderKeyword(string text)
    {
        var lower = text.Trim().ToLowerInvariant();
        if (lower.Length == 0)
        {
            return false;
        }

        foreach (var keyword in HeaderKeywords)
        {
            if (lower.Contains(keyword, StringComparison.Ordinal))
            {
                return true;
            }
        }

        return false;
    }

    /// <summary>
    /// 已选中列里保留哪些值：只排除表头文本本身与明显的日期 / 时间值（含冒号、日期样式、Excel 日期时间序列号小数）。
    /// 纯字母码（<c>ABCDEFG</c>）、含空格码都不丢弃，因此不再套用 <see cref="LooksLikeBarcodeValue"/>。
    /// </summary>
    private static bool IsUsableSelectedValue(string text, int firstRow, int rowIndex)
    {
        if (text.Length == 0)
        {
            return false;
        }

        if (IsHeaderKeywordText(text))
        {
            return false;
        }

        if (rowIndex == firstRow && ContainsHeaderKeyword(text))
        {
            return false;
        }

        if (text.Contains(':'))
        {
            return false;
        }

        if (LooksLikeDate(text))
        {
            return false;
        }

        if (IsPureDecimal(text))
        {
            return false;
        }

        return true;
    }

    /// <summary>「像条码」判定（只用于挑列与整表兜底）：长度 4~64、无空白、含数字、非纯中文；并排除序号 / 数量 / 时间 / 表头等干扰值。</summary>
    private static bool LooksLikeBarcodeValue(string text)
    {
        var trimmed = text.Trim();
        if (trimmed.Length < 4 || trimmed.Length > 64)
        {
            return false;
        }

        if (IsHeaderKeywordText(trimmed))
        {
            return false;
        }

        var hasDigit = false;
        var hasNonChinese = false;
        foreach (var ch in trimmed)
        {
            if (char.IsWhiteSpace(ch))
            {
                return false;
            }

            if (ch >= '0' && ch <= '9')
            {
                hasDigit = true;
            }

            if (!IsChinese(ch))
            {
                hasNonChinese = true;
            }
        }

        if (!hasDigit || !hasNonChinese)
        {
            return false;
        }

        // 时间文本（含冒号）、日期文本、纯小数（含 Excel 时间序列号 46346.4168…）、科学计数，都不是条码。
        if (trimmed.Contains(':'))
        {
            return false;
        }

        if (LooksLikeDate(trimmed))
        {
            return false;
        }

        if (trimmed.Contains("E+", StringComparison.Ordinal) || trimmed.Contains("e+", StringComparison.Ordinal))
        {
            return false;
        }

        // 纯整数不足 6 位 → 是序号 / 数量，不是条码；6~32 位的纯数字仍可能是 EAN / UPC / 内部数字码。
        if (IsPureInteger(trimmed) && trimmed.Length < 6)
        {
            return false;
        }

        if (IsPureDecimal(trimmed))
        {
            return false;
        }

        return true;
    }

    /// <summary>表头关键词文本本身（如单元格就是 <c>条码</c> / <c>SN</c>）不算条码。</summary>
    private static bool IsHeaderKeywordText(string text)
    {
        var lower = text.Trim().ToLowerInvariant();
        foreach (var keyword in HeaderKeywords)
        {
            if (string.Equals(lower, keyword, StringComparison.Ordinal))
            {
                return true;
            }
        }

        return false;
    }

    private static bool IsPureInteger(string text)
    {
        foreach (var ch in text)
        {
            if (ch < '0' || ch > '9')
            {
                return false;
            }
        }

        return text.Length > 0;
    }

    /// <summary>纯小数（<c>46346.4168402778</c> / <c>12.50</c>）：整串只有数字与小数点，且含小数点。</summary>
    private static bool IsPureDecimal(string text)
    {
        if (text.IndexOf('.') < 0)
        {
            return false;
        }

        var digits = 0;
        foreach (var ch in text)
        {
            if (ch == '.')
            {
                continue;
            }

            if (ch < '0' || ch > '9')
            {
                return false;
            }

            digits++;
        }

        return digits > 0;
    }

    /// <summary>日期文本样式：<c>yyyy-m-d</c> / <c>yyyy/m/d</c> / <c>yyyy.m.d</c>（分隔符可混用）。</summary>
    private static bool LooksLikeDate(string text)
    {
        for (var start = 0; start + 6 <= text.Length; start++)
        {
            if (start > 0 && char.IsDigit(text[start - 1]))
            {
                continue;
            }

            if (!char.IsDigit(text[start]) || !char.IsDigit(text[start + 1]) ||
                !char.IsDigit(text[start + 2]) || !char.IsDigit(text[start + 3]))
            {
                continue;
            }

            var position = start + 4;
            if (position >= text.Length || !IsDateSeparator(text[position]))
            {
                continue;
            }

            position++;
            var monthDigits = ReadDigits(text, ref position);
            if (monthDigits == 0 || position >= text.Length || !IsDateSeparator(text[position]))
            {
                continue;
            }

            position++;
            var dayDigits = ReadDigits(text, ref position);
            if (dayDigits > 0)
            {
                return true;
            }
        }

        return false;
    }

    private static int ReadDigits(string text, ref int position)
    {
        var count = 0;
        while (position < text.Length && count < 2 && char.IsDigit(text[position]))
        {
            position++;
            count++;
        }

        return count;
    }

    private static bool IsDateSeparator(char ch) => ch is '-' or '/' or '.';

    private static HashSet<string> BuildKnownSet(IReadOnlyCollection<string>? knownCodes)
    {
        var known = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (knownCodes is null)
        {
            return known;
        }

        foreach (var code in knownCodes)
        {
            var normalized = NormalizeForMatch(code);
            if (normalized.Length > 0)
            {
                known.Add(normalized);
            }
        }

        return known;
    }

    private static bool IsChinese(char ch) =>
        (ch >= '\u3400' && ch <= '\u4DBF') || (ch >= '\u4E00' && ch <= '\u9FFF') || (ch >= '\uF900' && ch <= '\uFAFF');

    private static string NormalizeForMatch(string text)
    {
        var builder = new System.Text.StringBuilder(text.Length);
        foreach (var ch in text.Trim())
        {
            if (ch is >= '\u200B' and <= '\u200F' or '\u2060' or '\uFEFF' or '\u00AD')
            {
                continue;
            }

            builder.Append(ch);
        }

        return builder.ToString().Trim().ToUpperInvariant();
    }

    private static string ColumnLetters(string address)
    {
        var letters = new System.Text.StringBuilder();
        foreach (var ch in address.Trim())
        {
            if (!char.IsLetter(ch))
            {
                break;
            }

            letters.Append(char.ToUpperInvariant(ch));
        }

        return letters.ToString();
    }
}
