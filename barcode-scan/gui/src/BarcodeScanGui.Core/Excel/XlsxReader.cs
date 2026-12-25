using System.Globalization;
using System.IO.Compression;
using System.Xml;
using System.Xml.Linq;

namespace BarcodeScanGui.Core.Excel;

/// <summary>读出的单元格；<see cref="RowIndex"/> / <see cref="ColumnIndex"/> 从 1 开始（Excel 习惯）。</summary>
public sealed record XlsxCell(string SheetName, string Address, int RowIndex, int ColumnIndex, string Text);

/// <summary>
/// 零依赖 .xlsx 读取（<see cref="ZipArchive"/> + <see cref="XDocument"/>）：按工作簿顺序返回各 sheet 的非空单元格。
/// 支持共享字符串（含富文本 <c>&lt;r&gt;&lt;t&gt;</c> 拼接）、内联字符串、公式结果与数值；损坏/非 xlsx 一律抛带中文说明的
/// <see cref="InvalidDataException"/>，旧版 .xls 直接提示另存为 .xlsx。隐藏/深度隐藏的 sheet 不读，XML 解析禁用 DTD（防 XXE）。
/// </summary>
public static class XlsxReader
{
    /// <summary>XML 解析约束：禁止 DTD（防 XXE / 实体膨胀），不解析外部资源，限制单文档字符数以挡住超大文档。</summary>
    private static readonly XmlReaderSettings ReaderSettings = new()
    {
        DtdProcessing = DtdProcessing.Prohibit,
        XmlResolver = null,
        MaxCharactersInDocument = 200_000_000,
    };

    public static IReadOnlyList<XlsxCell> Read(string path)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);

        if (!File.Exists(path))
        {
            throw new FileNotFoundException($"找不到文件：{path}", path);
        }

        var fileName = Path.GetFileName(path);
        if (string.Equals(Path.GetExtension(path), ".xls", StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidDataException($"不支持旧版 .xls 文件（{fileName}），请用 Excel 另存为 .xlsx 后重试。");
        }

        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        ZipArchive archive;
        try
        {
            archive = new ZipArchive(stream, ZipArchiveMode.Read);
        }
        catch (InvalidDataException)
        {
            throw new InvalidDataException($"文件不是有效的 .xlsx（压缩包无法解析）：{fileName}。请确认文件未损坏或另存为 .xlsx。");
        }

        using (archive)
        {
            return ReadArchive(archive, fileName);
        }
    }

    private static IReadOnlyList<XlsxCell> ReadArchive(ZipArchive archive, string fileName)
    {
        var workbookEntry = FindEntry(archive, "xl/workbook.xml")
            ?? throw new InvalidDataException($"文件不是有效的 .xlsx（缺少 xl/workbook.xml）：{fileName}。");

        var workbook = LoadXml(workbookEntry, fileName);
        var relationships = ReadWorkbookRelationships(archive, fileName);
        var sharedStrings = ReadSharedStrings(archive, fileName);

        var cells = new List<XlsxCell>();
        var missingRelationships = new List<string>();
        foreach (var sheet in EnumerateSheets(workbook))
        {
            if (IsHiddenSheet(sheet.State))
            {
                continue;
            }

            if (!relationships.TryGetValue(sheet.RelationshipId, out var target))
            {
                // 关系缺失不能静默跳过（会把整张表的内容当成不存在），先收集、解析完再统一报错。
                missingRelationships.Add(sheet.Name);
                continue;
            }

            var partName = NormalizePartName(target);
            var sheetEntry = FindEntry(archive, partName)
                ?? throw new InvalidDataException($"文件不是有效的 .xlsx（缺少工作表 {partName}）：{fileName}。");

            ReadSheetCells(LoadXml(sheetEntry, fileName), sheet.Name, sharedStrings, cells);
        }

        if (missingRelationships.Count > 0)
        {
            throw new InvalidDataException(
                $"文件不是有效的 .xlsx（工作表缺少关系定义：{string.Join("、", missingRelationships)}）：{fileName}。");
        }

        return cells;
    }

    private static bool IsHiddenSheet(string? state) =>
        string.Equals(state, "hidden", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(state, "veryHidden", StringComparison.OrdinalIgnoreCase);

    private static IEnumerable<(string Name, string RelationshipId, string? State)> EnumerateSheets(XDocument workbook)
    {
        var index = 1;
        foreach (var element in workbook.Descendants().Where(e => e.Name.LocalName == "sheet"))
        {
            var name = (string?)element.Attribute("name");
            var state = (string?)element.Attribute("state");
            var id = element.Attributes()
                .Where(a => a.Name.LocalName == "id" && a.Name.Namespace != XNamespace.None)
                .Select(a => a.Value)
                .FirstOrDefault();

            index++;

            // 缺少 r:id 也要 yield：否则整张表会被静默跳过，调用方看不到「关系定义缺失」。
            yield return (string.IsNullOrWhiteSpace(name) ? $"Sheet{index - 1}" : name!, id ?? string.Empty, state);
        }
    }

    private static Dictionary<string, string> ReadWorkbookRelationships(ZipArchive archive, string fileName)
    {
        var map = new Dictionary<string, string>(StringComparer.Ordinal);
        var entry = FindEntry(archive, "xl/_rels/workbook.xml.rels");
        if (entry is null)
        {
            return map;
        }

        foreach (var relationship in LoadXml(entry, fileName).Descendants().Where(e => e.Name.LocalName == "Relationship"))
        {
            var id = (string?)relationship.Attribute("Id");
            var target = (string?)relationship.Attribute("Target");
            if (!string.IsNullOrWhiteSpace(id) && !string.IsNullOrWhiteSpace(target))
            {
                map[id!] = target!;
            }
        }

        return map;
    }

    private static IReadOnlyList<string> ReadSharedStrings(ZipArchive archive, string fileName)
    {
        var entry = FindEntry(archive, "xl/sharedStrings.xml");
        if (entry is null)
        {
            return Array.Empty<string>();
        }

        var strings = new List<string>();
        foreach (var item in LoadXml(entry, fileName).Descendants().Where(e => e.Name.LocalName == "si"))
        {
            strings.Add(ConcatTextRun(item));
        }

        return strings;
    }

    private static void ReadSheetCells(XDocument sheet, string sheetName, IReadOnlyList<string> sharedStrings, List<XlsxCell> cells)
    {
        var sheetData = sheet.Descendants().FirstOrDefault(e => e.Name.LocalName == "sheetData");
        if (sheetData is null)
        {
            return;
        }

        var rowNumber = 0;
        foreach (var row in sheetData.Elements().Where(e => e.Name.LocalName == "row"))
        {
            var parsedRow = int.TryParse((string?)row.Attribute("r"), NumberStyles.Integer, CultureInfo.InvariantCulture, out var r)
                ? r
                : rowNumber + 1;
            rowNumber = parsedRow;

            var columnNumber = 0;
            foreach (var cell in row.Elements().Where(e => e.Name.LocalName == "c"))
            {
                var address = (string?)cell.Attribute("r");
                var columnIndex = string.IsNullOrWhiteSpace(address)
                    ? columnNumber + 1
                    : ColumnIndexFromAddress(address!) ?? columnNumber + 1;
                columnNumber = columnIndex;

                var text = ResolveCellText(cell, sharedStrings);
                if (text.Length == 0)
                {
                    continue;
                }

                cells.Add(new XlsxCell(
                    sheetName,
                    string.IsNullOrWhiteSpace(address) ? ColumnName(columnIndex) + parsedRow : address!.Trim(),
                    parsedRow,
                    columnIndex,
                    text));
            }
        }
    }

    private static string ResolveCellText(XElement cell, IReadOnlyList<string> sharedStrings)
    {
        var type = (string?)cell.Attribute("t");
        if (string.Equals(type, "inlineStr", StringComparison.Ordinal))
        {
            var inline = cell.Elements().FirstOrDefault(e => e.Name.LocalName == "is");
            return inline is null ? string.Empty : ConcatTextRun(inline);
        }

        var value = cell.Elements().FirstOrDefault(e => e.Name.LocalName == "v")?.Value;
        if (value is null)
        {
            return string.Empty;
        }

        if (string.Equals(type, "s", StringComparison.Ordinal))
        {
            return int.TryParse(value, NumberStyles.Integer, CultureInfo.InvariantCulture, out var index) &&
                   index >= 0 && index < sharedStrings.Count
                ? sharedStrings[index]
                : string.Empty;
        }

        return value;
    }

    /// <summary>拼一段富文本：跳过 <c>&lt;rPh&gt;</c>（注音）子树，否则注音会被拼进码文本。</summary>
    private static string ConcatTextRun(XElement container)
    {
        var builder = new System.Text.StringBuilder();
        foreach (var text in container.Descendants()
                     .Where(e => e.Name.LocalName == "t" &&
                                 !e.Ancestors().Any(ancestor => ancestor.Name.LocalName == "rPh")))
        {
            builder.Append(text.Value);
        }

        return builder.ToString();
    }

    private static XDocument LoadXml(ZipArchiveEntry entry, string fileName)
    {
        try
        {
            using var stream = entry.Open();
            using var reader = XmlReader.Create(stream, ReaderSettings);
            return XDocument.Load(reader, LoadOptions.None);
        }
        catch (XmlException)
        {
            throw new InvalidDataException($"文件不是有效的 .xlsx（XML 内容损坏：{entry.FullName}）：{fileName}。");
        }
    }

    private static ZipArchiveEntry? FindEntry(ZipArchive archive, string name)
    {
        var entry = archive.GetEntry(name);
        if (entry is not null)
        {
            return entry;
        }

        return archive.Entries.FirstOrDefault(e => string.Equals(e.FullName, name, StringComparison.OrdinalIgnoreCase));
    }

    private static string NormalizePartName(string target)
    {
        var relative = target.Trim();
        if (relative.StartsWith('/'))
        {
            return relative.TrimStart('/');
        }

        var parts = new List<string> { "xl" };
        foreach (var segment in relative.Split('/'))
        {
            if (segment.Length == 0 || segment == ".")
            {
                continue;
            }

            if (segment == "..")
            {
                if (parts.Count > 1)
                {
                    parts.RemoveAt(parts.Count - 1);
                }

                continue;
            }

            parts.Add(segment);
        }

        return string.Join("/", parts);
    }

    private static int? ColumnIndexFromAddress(string address)
    {
        var index = 0;
        var letters = 0;
        foreach (var ch in address.Trim())
        {
            if (!char.IsLetter(ch))
            {
                break;
            }

            index = index * 26 + (char.ToUpperInvariant(ch) - 'A' + 1);
            letters++;
        }

        return letters == 0 ? null : index;
    }

    private static string ColumnName(int columnIndex)
    {
        var name = string.Empty;
        var value = columnIndex;
        while (value > 0)
        {
            var remainder = (value - 1) % 26;
            name = (char)('A' + remainder) + name;
            value = (value - 1) / 26;
        }

        return name;
    }
}
