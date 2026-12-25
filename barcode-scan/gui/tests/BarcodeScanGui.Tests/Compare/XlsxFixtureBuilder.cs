using System.IO.Compression;
using System.Xml.Linq;

namespace BarcodeScanGui.Tests.Compare;

/// <summary>
/// 测试用 .xlsx 生成器：双 sheet + sharedStrings，纯 ZipArchive + XDocument，不依赖任何第三方库。
/// 文本以 <see cref="RichText"/> 包一层时写成富文本 run（<c>&lt;si&gt;&lt;r&gt;&lt;t&gt;</c>），用于验证拼接；
/// 以 <see cref="Phonetic"/> 包一层时附带 <c>&lt;rPh&gt;</c> 注音 run，用于验证注音不进入单元格文本。
/// </summary>
internal static class XlsxFixtureBuilder
{
    private const string RichTextPrefix = "\u0001runs:";
    private const string PhoneticPrefix = "\u0001phonetic:";

    private static readonly XNamespace SpreadsheetNs = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
    private static readonly XNamespace RelationshipNs = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
    private static readonly XNamespace PackageRelationshipNs = "http://schemas.openxmlformats.org/package/2006/relationships";
    private static readonly XNamespace ContentTypesNs = "http://schemas.openxmlformats.org/package/2006/content-types";

    public static string RichText(params string[] runs) => RichTextPrefix + string.Join('|', runs);

    /// <summary><c>text</c> 作为普通 run、<c>note</c> 作为 <c>&lt;rPh&gt;</c> 注音 run（注音不应进入单元格文本）。</summary>
    public static string Phonetic(string text, string note) => PhoneticPrefix + text + "|" + note;

    public static string CreateWorkbook(string path, params (string SheetName, string[][] Rows)[] sheets) =>
        CreateWorkbookWithStates(
            path,
            sheets.Select(sheet => (sheet.SheetName, (string?)null, sheet.Rows)).ToArray());

    /// <summary>同 <see cref="CreateWorkbook"/>，但工作表元素不写 <c>r:id</c>（用于验证「关系定义缺失」的中文报错）。</summary>
    public static string CreateWorkbookWithoutSheetRelationshipId(
        string path,
        params (string SheetName, string[][] Rows)[] sheets) =>
        CreateWorkbookCore(
            path,
            sheets.Select(sheet => (sheet.SheetName, (string?)null, sheet.Rows)).ToArray(),
            omitSheetRelationshipIds: true);

    /// <summary>同 <see cref="CreateWorkbook"/>，但可指定工作表可见性（<c>state="hidden" / "veryHidden"</c>，<c>null</c> 为可见）。</summary>
    public static string CreateWorkbookWithStates(
        string path,
        params (string SheetName, string? State, string[][] Rows)[] sheets) =>
        CreateWorkbookCore(path, sheets, omitSheetRelationshipIds: false);

    private static string CreateWorkbookCore(
        string path,
        (string SheetName, string? State, string[][] Rows)[] sheets,
        bool omitSheetRelationshipIds)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);

        var cellsBySheet = new List<List<(string Address, int SharedIndex)>>();
        var sharedStrings = new List<string>();
        var sharedIndex = new Dictionary<string, int>(StringComparer.Ordinal);

        foreach (var (_, _, rows) in sheets)
        {
            var cells = new List<(string, int)>();
            for (var rowIndex = 0; rowIndex < rows.Length; rowIndex++)
            {
                for (var columnIndex = 0; columnIndex < rows[rowIndex].Length; columnIndex++)
                {
                    var text = rows[rowIndex][columnIndex];
                    if (string.IsNullOrEmpty(text))
                    {
                        continue;
                    }

                    if (!sharedIndex.TryGetValue(text, out var index))
                    {
                        index = sharedStrings.Count;
                        sharedStrings.Add(text);
                        sharedIndex[text] = index;
                    }

                    cells.Add((((char)('A' + columnIndex)).ToString() + (rowIndex + 1), index));
                }
            }

            cellsBySheet.Add(cells);
        }

        using var file = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None);
        using var archive = new ZipArchive(file, ZipArchiveMode.Create);

        Write(archive, "[Content_Types].xml", new XDocument(
            new XElement(ContentTypesNs + "Types",
                Default("rels", "application/vnd.openxmlformats-package.relationships+xml"),
                Default("xml", "application/xml"),
                Override("/xl/workbook.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"),
                Enumerable.Range(1, sheets.Length).Select(i =>
                    Override($"/xl/worksheets/sheet{i}.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml")),
                Override("/xl/sharedStrings.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"),
                Override("/xl/styles.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"))));

        Write(archive, "_rels/.rels", new XDocument(
            new XElement(PackageRelationshipNs + "Relationships",
                new XElement("Relationship",
                    new XAttribute("Id", "rId1"),
                    new XAttribute("Type", RelationshipNs.NamespaceName + "/officeDocument"),
                    new XAttribute("Target", "xl/workbook.xml")))));

        var sheetElements = sheets.Select((sheet, i) => new XElement(
            SpreadsheetNs + "sheet",
            new XAttribute("name", sheet.SheetName),
            new XAttribute("sheetId", (i + 1).ToString()),
            sheet.State is null ? null : new XAttribute("state", sheet.State),
            omitSheetRelationshipIds ? null : new XAttribute(RelationshipNs + "id", "rId" + (i + 1))));

        Write(archive, "xl/workbook.xml", new XDocument(
            new XElement(SpreadsheetNs + "workbook",
                new XAttribute(XNamespace.Xmlns + "r", RelationshipNs),
                new XElement(SpreadsheetNs + "sheets", sheetElements))));

        Write(archive, "xl/_rels/workbook.xml.rels", new XDocument(
            new XElement(PackageRelationshipNs + "Relationships",
                sheets.Select((_, i) => new XElement("Relationship",
                    new XAttribute("Id", "rId" + (i + 1)),
                    new XAttribute("Type", RelationshipNs.NamespaceName + "/worksheet"),
                    new XAttribute("Target", $"worksheets/sheet{i + 1}.xml"))),
                new XElement("Relationship",
                    new XAttribute("Id", "rId" + (sheets.Length + 1)),
                    new XAttribute("Type", RelationshipNs.NamespaceName + "/sharedStrings"),
                    new XAttribute("Target", "sharedStrings.xml")))));

        Write(archive, "xl/sharedStrings.xml", new XDocument(
            new XElement(SpreadsheetNs + "sst",
                new XAttribute("count", sharedStrings.Count.ToString()),
                new XAttribute("uniqueCount", sharedStrings.Count.ToString()),
                sharedStrings.Select(BuildSharedStringItem))));

        Write(archive, "xl/styles.xml", new XDocument(
            new XElement(SpreadsheetNs + "styleSheet",
                new XElement(SpreadsheetNs + "cellXfs",
                    new XAttribute("count", "1"),
                    new XElement(SpreadsheetNs + "xf",
                        new XAttribute("numFmtId", "0"),
                        new XAttribute("fontId", "0"),
                        new XAttribute("fillId", "0"),
                        new XAttribute("borderId", "0"),
                        new XAttribute("xfId", "0"))))));

        for (var i = 0; i < cellsBySheet.Count; i++)
        {
            var rows = sheets[i].Rows;
            Write(archive, $"xl/worksheets/sheet{i + 1}.xml", new XDocument(
                new XElement(SpreadsheetNs + "worksheet",
                    new XElement(SpreadsheetNs + "sheetViews",
                        new XElement(SpreadsheetNs + "sheetView", new XAttribute("workbookViewId", "0"))),
                    new XElement(SpreadsheetNs + "sheetData",
                        rows.Select((row, rowIndex) => new XElement(SpreadsheetNs + "row",
                            new XAttribute("r", (rowIndex + 1).ToString()),
                            cellsBySheet[i]
                                .Where(cell => RowOf(cell.Address) == rowIndex + 1)
                                .Select(cell => new XElement(SpreadsheetNs + "c",
                                    new XAttribute("r", cell.Address),
                                    new XAttribute("t", "s"),
                                    new XElement(SpreadsheetNs + "v", cell.SharedIndex.ToString())))))),
                    new XElement(SpreadsheetNs + "dimension", new XAttribute("ref", "A1")))));
        }

        return path;
    }

    private static XElement BuildSharedStringItem(string text)
    {
        if (text.StartsWith(PhoneticPrefix, StringComparison.Ordinal))
        {
            var parts = text[PhoneticPrefix.Length..].Split('|');
            var body = parts[0];
            return new XElement(SpreadsheetNs + "si",
                new XElement(SpreadsheetNs + "r",
                    new XElement(SpreadsheetNs + "t", body)),
                new XElement(SpreadsheetNs + "rPh",
                    new XAttribute("sb", "0"),
                    new XAttribute("eb", body.Length.ToString()),
                    new XElement(SpreadsheetNs + "t", parts.Length > 1 ? parts[1] : string.Empty)));
        }

        if (!text.StartsWith(RichTextPrefix, StringComparison.Ordinal))
        {
            return new XElement(SpreadsheetNs + "si",
                new XElement(SpreadsheetNs + "t", new XAttribute(XNamespace.Xml + "space", "preserve"), text));
        }

        var runs = text[RichTextPrefix.Length..].Split('|');
        return new XElement(SpreadsheetNs + "si",
            runs.Select(run => new XElement(SpreadsheetNs + "r",
                new XElement(SpreadsheetNs + "t", run))));
    }

    private static int RowOf(string address)
    {
        var index = 0;
        foreach (var ch in address)
        {
            if (char.IsDigit(ch))
            {
                index = index * 10 + (ch - '0');
            }
        }

        return index;
    }

    private static XElement Default(string extension, string contentType) =>
        new(ContentTypesNs + "Default", new XAttribute("Extension", extension), new XAttribute("ContentType", contentType));

    private static XElement Override(string partName, string contentType) =>
        new(ContentTypesNs + "Override", new XAttribute("PartName", partName), new XAttribute("ContentType", contentType));

    private static void Write(ZipArchive archive, string name, XDocument document)
    {
        var entry = archive.CreateEntry(name, CompressionLevel.Optimal);
        using var stream = entry.Open();
        document.Save(stream, SaveOptions.DisableFormatting);
    }

    public static void WithTempDirectory(Action<string> action)
    {
        var directory = Path.Combine(Path.GetTempPath(), "barcode-scan-compare-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            action(directory);
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }
}
