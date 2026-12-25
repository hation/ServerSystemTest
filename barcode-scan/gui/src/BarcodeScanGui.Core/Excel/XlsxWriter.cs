using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Xml;

namespace BarcodeScanGui.Core.Excel;

/// <summary>多 sheet 导出用：一个工作表的名称、列集与数据行。</summary>
public sealed record XlsxSheet(
    string Name,
    IReadOnlyList<SheetColumn> Columns,
    IReadOnlyList<IReadOnlyList<string>> Rows);

public static class XlsxWriter
{
    private const string SpreadsheetNs = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
    private const string RelationshipNs = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
    private const string PackageRelationshipNs = "http://schemas.openxmlformats.org/package/2006/relationships";
    private const string ContentTypesNs = "http://schemas.openxmlformats.org/package/2006/content-types";

    private static readonly char[] InvalidSheetNameChars = { '[', ']', ':', '*', '?', '/', '\\' };

    public static void Write(
        string path,
        string sheetName,
        IReadOnlyList<SheetColumn> columns,
        IReadOnlyList<IReadOnlyList<string>> rows)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        ArgumentNullException.ThrowIfNull(sheetName);
        ArgumentNullException.ThrowIfNull(columns);
        ArgumentNullException.ThrowIfNull(rows);

        var directory = Path.GetDirectoryName(Path.GetFullPath(path));
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var safeSheetName = SanitizeSheetName(sheetName);

        using var file = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None);
        using var archive = new ZipArchive(file, ZipArchiveMode.Create);

        WritePart(archive, "[Content_Types].xml", writer => WriteContentTypes(writer, 1));
        WritePart(archive, "_rels/.rels", WritePackageRelationships);
        WritePart(archive, "xl/workbook.xml", writer => WriteWorkbook(writer, new[] { safeSheetName }));
        WritePart(archive, "xl/_rels/workbook.xml.rels", writer => WriteWorkbookRelationships(writer, 1));
        WritePart(archive, "xl/styles.xml", WriteStyles);
        WritePart(archive, "xl/worksheets/sheet1.xml", writer => WriteWorksheet(writer, columns, rows));
    }

    /// <summary>多工作表写入（sheet 按传入顺序，首个 sheet 为 sheet1.xml）；表头加粗且冻结首行。</summary>
    public static void Write(string path, IReadOnlyList<XlsxSheet> sheets)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        ArgumentNullException.ThrowIfNull(sheets);
        if (sheets.Count == 0)
        {
            throw new ArgumentException("至少需要一个工作表。", nameof(sheets));
        }

        var directory = Path.GetDirectoryName(Path.GetFullPath(path));
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var safeNames = new List<string>(sheets.Count);
        foreach (var sheet in sheets)
        {
            ArgumentNullException.ThrowIfNull(sheet);
            ArgumentNullException.ThrowIfNull(sheet.Columns);
            safeNames.Add(SanitizeSheetName(sheet.Name ?? string.Empty));
        }

        using var file = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None);
        using var archive = new ZipArchive(file, ZipArchiveMode.Create);

        WritePart(archive, "[Content_Types].xml", writer => WriteContentTypes(writer, safeNames.Count));
        WritePart(archive, "_rels/.rels", WritePackageRelationships);
        WritePart(archive, "xl/workbook.xml", writer => WriteWorkbook(writer, safeNames));
        WritePart(archive, "xl/_rels/workbook.xml.rels", writer => WriteWorkbookRelationships(writer, safeNames.Count));
        WritePart(archive, "xl/styles.xml", WriteStyles);

        for (var i = 0; i < sheets.Count; i++)
        {
            var sheet = sheets[i];
            var rows = sheet.Rows ?? Array.Empty<IReadOnlyList<string>>();
            WritePart(
                archive,
                "xl/worksheets/sheet" + (i + 1).ToString(CultureInfo.InvariantCulture) + ".xml",
                writer => WriteWorksheet(writer, sheet.Columns, rows));
        }
    }

    public static string EscapeXml(string value)
    {
        var cleaned = Sanitize(value ?? string.Empty);
        var builder = new StringBuilder(cleaned.Length);
        foreach (var ch in cleaned)
        {
            switch (ch)
            {
                case '&':
                    builder.Append("&amp;");
                    break;
                case '<':
                    builder.Append("&lt;");
                    break;
                case '>':
                    builder.Append("&gt;");
                    break;
                case '"':
                    builder.Append("&quot;");
                    break;
                default:
                    builder.Append(ch);
                    break;
            }
        }

        return builder.ToString();
    }

    private static void WritePart(ZipArchive archive, string entryName, Action<XmlWriter> writeBody)
    {
        var entry = archive.CreateEntry(entryName, CompressionLevel.Optimal);
        using var stream = entry.Open();
        var settings = new XmlWriterSettings
        {
            Encoding = new UTF8Encoding(false),
            CloseOutput = false,
        };
        using var writer = XmlWriter.Create(stream, settings);
        writeBody(writer);
    }

    private static void WriteContentTypes(XmlWriter writer, int sheetCount)
    {
        writer.WriteStartDocument();
        writer.WriteStartElement("Types", ContentTypesNs);
        WriteOverride(writer, "rels", "application/vnd.openxmlformats-package.relationships+xml");
        WriteOverride(writer, "xml", "application/xml");
        WriteOverride(writer, "/xl/workbook.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml");
        for (var i = 1; i <= sheetCount; i++)
        {
            WriteOverride(
                writer,
                "/xl/worksheets/sheet" + i.ToString(CultureInfo.InvariantCulture) + ".xml",
                "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml");
        }

        WriteOverride(writer, "/xl/styles.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml");
        writer.WriteEndElement();
        writer.WriteEndDocument();
    }

    private static void WriteOverride(XmlWriter writer, string partNameOrExtension, string contentType)
    {
        var isDefault = !partNameOrExtension.StartsWith('/');
        writer.WriteStartElement(isDefault ? "Default" : "Override");
        writer.WriteAttributeString(isDefault ? "Extension" : "PartName", partNameOrExtension);
        writer.WriteAttributeString("ContentType", contentType);
        writer.WriteEndElement();
    }

    private static void WritePackageRelationships(XmlWriter writer)
    {
        writer.WriteStartDocument();
        writer.WriteStartElement("Relationships", PackageRelationshipNs);
        writer.WriteStartElement("Relationship");
        writer.WriteAttributeString("Id", "rId1");
        writer.WriteAttributeString("Type", RelationshipNs + "/officeDocument");
        writer.WriteAttributeString("Target", "xl/workbook.xml");
        writer.WriteEndElement();
        writer.WriteEndElement();
        writer.WriteEndDocument();
    }

    private static void WriteWorkbook(XmlWriter writer, IReadOnlyList<string> sheetNames)
    {
        writer.WriteStartDocument();
        writer.WriteStartElement("workbook", SpreadsheetNs);
        writer.WriteAttributeString("xmlns", "r", null, RelationshipNs);
        writer.WriteStartElement("sheets");
        for (var i = 0; i < sheetNames.Count; i++)
        {
            writer.WriteStartElement("sheet");
            writer.WriteAttributeString("name", sheetNames[i]);
            writer.WriteAttributeString("sheetId", (i + 1).ToString(CultureInfo.InvariantCulture));
            writer.WriteAttributeString("id", RelationshipNs, RelationshipId(i));
            writer.WriteEndElement();
        }

        writer.WriteEndElement();
        writer.WriteEndElement();
        writer.WriteEndDocument();
    }

    private static void WriteWorkbookRelationships(XmlWriter writer, int sheetCount)
    {
        writer.WriteStartDocument();
        writer.WriteStartElement("Relationships", PackageRelationshipNs);
        for (var i = 0; i < sheetCount; i++)
        {
            WriteRelationship(
                writer,
                RelationshipId(i),
                RelationshipNs + "/worksheet",
                "worksheets/sheet" + (i + 1).ToString(CultureInfo.InvariantCulture) + ".xml");
        }

        WriteRelationship(writer, RelationshipId(sheetCount), RelationshipNs + "/styles", "styles.xml");
        writer.WriteEndElement();
        writer.WriteEndDocument();
    }

    private static string RelationshipId(int index) => "rId" + (index + 1).ToString(CultureInfo.InvariantCulture);

    private static void WriteRelationship(XmlWriter writer, string id, string type, string target)
    {
        writer.WriteStartElement("Relationship");
        writer.WriteAttributeString("Id", id);
        writer.WriteAttributeString("Type", type);
        writer.WriteAttributeString("Target", target);
        writer.WriteEndElement();
    }

    private static void WriteStyles(XmlWriter writer)
    {
        writer.WriteStartDocument();
        writer.WriteStartElement("styleSheet", SpreadsheetNs);

        writer.WriteStartElement("fonts");
        writer.WriteAttributeString("count", "2");
        WriteFont(writer, bold: false);
        WriteFont(writer, bold: true);
        writer.WriteEndElement();

        writer.WriteStartElement("fills");
        writer.WriteAttributeString("count", "2");
        WritePatternFill(writer, "none");
        WritePatternFill(writer, "gray125");
        writer.WriteEndElement();

        writer.WriteStartElement("borders");
        writer.WriteAttributeString("count", "1");
        writer.WriteStartElement("border");
        writer.WriteStartElement("left");
        writer.WriteEndElement();
        writer.WriteStartElement("right");
        writer.WriteEndElement();
        writer.WriteStartElement("top");
        writer.WriteEndElement();
        writer.WriteStartElement("bottom");
        writer.WriteEndElement();
        writer.WriteStartElement("diagonal");
        writer.WriteEndElement();
        writer.WriteEndElement();
        writer.WriteEndElement();

        writer.WriteStartElement("cellStyleXfs");
        writer.WriteAttributeString("count", "1");
        WriteCellFormat(writer, fontId: "0", applyFont: false);
        writer.WriteEndElement();

        writer.WriteStartElement("cellXfs");
        writer.WriteAttributeString("count", "2");
        WriteCellFormat(writer, fontId: "0", applyFont: false);
        WriteCellFormat(writer, fontId: "1", applyFont: true);
        writer.WriteEndElement();

        writer.WriteStartElement("cellStyles");
        writer.WriteAttributeString("count", "1");
        writer.WriteStartElement("cellStyle");
        writer.WriteAttributeString("name", "Normal");
        writer.WriteAttributeString("xfId", "0");
        writer.WriteAttributeString("builtinId", "0");
        writer.WriteEndElement();
        writer.WriteEndElement();

        writer.WriteStartElement("dxfs");
        writer.WriteAttributeString("count", "0");
        writer.WriteEndElement();

        writer.WriteEndElement();
        writer.WriteEndDocument();
    }

    private static void WriteFont(XmlWriter writer, bool bold)
    {
        writer.WriteStartElement("font");
        if (bold)
        {
            writer.WriteStartElement("b");
            writer.WriteEndElement();
        }

        writer.WriteStartElement("sz");
        writer.WriteAttributeString("val", "11");
        writer.WriteEndElement();
        writer.WriteStartElement("name");
        writer.WriteAttributeString("val", "Calibri");
        writer.WriteEndElement();
        writer.WriteEndElement();
    }

    private static void WritePatternFill(XmlWriter writer, string patternType)
    {
        writer.WriteStartElement("fill");
        writer.WriteStartElement("patternFill");
        writer.WriteAttributeString("patternType", patternType);
        writer.WriteEndElement();
        writer.WriteEndElement();
    }

    private static void WriteCellFormat(XmlWriter writer, string fontId, bool applyFont)
    {
        writer.WriteStartElement("xf");
        writer.WriteAttributeString("numFmtId", "0");
        writer.WriteAttributeString("fontId", fontId);
        writer.WriteAttributeString("fillId", "0");
        writer.WriteAttributeString("borderId", "0");
        writer.WriteAttributeString("xfId", "0");
        if (applyFont)
        {
            writer.WriteAttributeString("applyFont", "1");
        }

        writer.WriteEndElement();
    }

    private static void WriteWorksheet(
        XmlWriter writer,
        IReadOnlyList<SheetColumn> columns,
        IReadOnlyList<IReadOnlyList<string>> rows)
    {
        writer.WriteStartDocument();
        writer.WriteStartElement("worksheet", SpreadsheetNs);

        writer.WriteStartElement("sheetViews");
        writer.WriteStartElement("sheetView");
        writer.WriteAttributeString("workbookViewId", "0");
        writer.WriteStartElement("pane");
        writer.WriteAttributeString("ySplit", "1");
        writer.WriteAttributeString("topLeftCell", "A2");
        writer.WriteAttributeString("state", "frozen");
        writer.WriteEndElement();
        writer.WriteEndElement();
        writer.WriteEndElement();

        writer.WriteStartElement("sheetFormatPr");
        writer.WriteAttributeString("defaultRowHeight", "15");
        writer.WriteEndElement();

        writer.WriteStartElement("cols");
        for (var i = 0; i < columns.Count; i++)
        {
            writer.WriteStartElement("col");
            writer.WriteAttributeString("min", (i + 1).ToString(CultureInfo.InvariantCulture));
            writer.WriteAttributeString("max", (i + 1).ToString(CultureInfo.InvariantCulture));
            writer.WriteAttributeString("width", columns[i].Width.ToString("R", CultureInfo.InvariantCulture));
            writer.WriteAttributeString("customWidth", "1");
            writer.WriteEndElement();
        }

        writer.WriteEndElement();

        writer.WriteStartElement("sheetData");
        writer.WriteStartElement("row");
        writer.WriteAttributeString("r", "1");
        for (var i = 0; i < columns.Count; i++)
        {
            WriteCell(writer, ColumnName(i) + "1", columns[i].Header, bold: true);
        }

        writer.WriteEndElement();

        for (var rowIndex = 0; rowIndex < rows.Count; rowIndex++)
        {
            var rowNumber = rowIndex + 2;
            var cells = rows[rowIndex];
            writer.WriteStartElement("row");
            writer.WriteAttributeString("r", rowNumber.ToString(CultureInfo.InvariantCulture));
            for (var columnIndex = 0; columnIndex < columns.Count; columnIndex++)
            {
                var text = cells is not null && columnIndex < cells.Count ? cells[columnIndex] : null;
                WriteCell(writer, ColumnName(columnIndex) + rowNumber, text, bold: false);
            }

            writer.WriteEndElement();
        }

        writer.WriteEndElement();
        writer.WriteEndElement();
        writer.WriteEndDocument();
    }

    private static void WriteCell(XmlWriter writer, string cellReference, string? text, bool bold)
    {
        writer.WriteStartElement("c");
        writer.WriteAttributeString("r", cellReference);
        writer.WriteAttributeString("t", "inlineStr");
        if (bold)
        {
            writer.WriteAttributeString("s", "1");
        }

        writer.WriteStartElement("is");
        writer.WriteStartElement("t");
        writer.WriteString(Sanitize(text ?? string.Empty));
        writer.WriteEndElement();
        writer.WriteEndElement();
        writer.WriteEndElement();
    }

    private static string SanitizeSheetName(string sheetName)
    {
        var builder = new StringBuilder(sheetName.Length);
        foreach (var ch in sheetName)
        {
            builder.Append(Array.IndexOf(InvalidSheetNameChars, ch) >= 0 ? '_' : ch);
        }

        var sanitized = Sanitize(builder.ToString());
        return sanitized.Length == 0 ? "Sheet1" : sanitized;
    }

    private static string ColumnName(int columnIndex)
    {
        var name = string.Empty;
        var value = columnIndex + 1;
        while (value > 0)
        {
            var remainder = (value - 1) % 26;
            name = (char)('A' + remainder) + name;
            value = (value - 1) / 26;
        }

        return name;
    }

    private static string Sanitize(string value)
    {
        var builder = new StringBuilder(value.Length);
        for (var i = 0; i < value.Length; i++)
        {
            var ch = value[i];
            if (char.IsHighSurrogate(ch) && i + 1 < value.Length && char.IsLowSurrogate(value[i + 1]))
            {
                builder.Append(ch).Append(value[i + 1]);
                i++;
                continue;
            }

            if (ch == '\t' || ch == '\n' || ch == '\r' ||
                (ch >= '\u0020' && ch <= '\uD7FF') ||
                (ch >= '\uE000' && ch <= '\uFFFD'))
            {
                builder.Append(ch);
            }
        }

        return builder.ToString();
    }
}
