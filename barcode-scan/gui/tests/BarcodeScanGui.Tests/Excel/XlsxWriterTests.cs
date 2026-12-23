using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using BarcodeScanGui.Core.Excel;

namespace BarcodeScanGui.Tests.Excel;

public class XlsxWriterTests
{
    private static readonly string[] ExpectedEntries =
    {
        "[Content_Types].xml",
        "_rels/.rels",
        "xl/workbook.xml",
        "xl/_rels/workbook.xml.rels",
        "xl/styles.xml",
        "xl/worksheets/sheet1.xml",
    };

    [Fact]
    public void Write_ProducesSixPackageParts()
    {
        WithTempFile(path =>
        {
            XlsxWriter.Write(path, "扫描结果", Columns(("序号", 8.5), ("条码内容", 30)), Rows(new[] { "1", "abc" }));

            using var archive = ZipFile.OpenRead(path);
            Assert.Equal(ExpectedEntries, archive.Entries.Select(e => e.FullName).ToArray());
        });
    }

    [Fact]
    public void EscapeXml_EscapesMarkupAndQuotes()
    {
        Assert.Equal("&lt;a&amp;b&quot;c&quot;&gt;", XlsxWriter.EscapeXml("<a&b\"c\">"));
    }

    [Fact]
    public void EscapeXml_RemovesControlCharacters()
    {
        Assert.Equal("ab", XlsxWriter.EscapeXml("a\u0000b\u0008"));
        Assert.Equal("a\tb", XlsxWriter.EscapeXml("a\tb"));
    }

    [Fact]
    public void Write_ChineseAndMarkup_RoundTripsThroughEscapedSheetXml()
    {
        WithTempFile(path =>
        {
            XlsxWriter.Write(path, "扫描结果", Columns(("条码内容", 30)), Rows(new[] { "中文<&条码" }));

            var sheetXml = ReadEntry(path, "xl/worksheets/sheet1.xml");

            Assert.Contains("中文" + XlsxWriter.EscapeXml("<&") + "条码", sheetXml);
            Assert.Contains("inlineStr", sheetXml);
        });
    }

    [Fact]
    public void Write_NoRows_StillContainsHeaderRow()
    {
        WithTempFile(path =>
        {
            XlsxWriter.Write(path, "扫描结果", Columns(("序号", 8.5), ("条码内容", 30)), Array.Empty<IReadOnlyList<string>>());

            var sheetXml = ReadEntry(path, "xl/worksheets/sheet1.xml");

            Assert.Contains("序号", sheetXml);
            Assert.Contains("条码内容", sheetXml);
            Assert.Contains("r=\"A1\"", sheetXml);
            Assert.Contains("r=\"B1\"", sheetXml);
            Assert.DoesNotContain("r=\"A2\"", sheetXml);
        });
    }

    [Fact]
    public void Write_ThreeColumnsTwoRows_EmitsEveryCellReference()
    {
        WithTempFile(path =>
        {
            var columns = Columns(("A", 8.5), ("B", 12), ("C", 20));
            var rows = Rows(new[] { "a1", "b1", "c1" }, new[] { "a2", "b2", "c2" });

            XlsxWriter.Write(path, "Sales:2026", columns, rows);

            var sheetXml = ReadEntry(path, "xl/worksheets/sheet1.xml");
            foreach (var reference in new[] { "A1", "B1", "C1", "A2", "B2", "C2" })
            {
                Assert.Contains("r=\"" + reference + "\"", sheetXml);
            }

            Assert.Contains("<pane", sheetXml);
            Assert.Contains("state=\"frozen\"", sheetXml);
        });
    }

    [Fact]
    public void Write_IllegalSheetNameCharacters_AreReplaced()
    {
        WithTempFile(path =>
        {
            XlsxWriter.Write(path, "a[b]c:d*e?f/g\\h", Columns(("H", 10)), Array.Empty<IReadOnlyList<string>>());

            var workbookXml = ReadEntry(path, "xl/workbook.xml");

            Assert.Contains("name=\"a_b_c_d_e_f_g_h\"", workbookXml);
        });
    }

    private static IReadOnlyList<SheetColumn> Columns(params (string Header, double Width)[] columns) =>
        columns.Select(c => new SheetColumn(c.Header, c.Width)).ToArray();

    private static IReadOnlyList<IReadOnlyList<string>> Rows(params string[][] rows) => rows;

    private static string ReadEntry(string path, string entryName)
    {
        using var archive = ZipFile.OpenRead(path);
        var entry = archive.GetEntry(entryName);
        Assert.NotNull(entry);
        using var reader = new StreamReader(entry!.Open());
        return reader.ReadToEnd();
    }

    private static void WithTempFile(Action<string> action)
    {
        var directory = Path.Combine(Path.GetTempPath(), "barcode-scan-xlsx-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        var path = Path.Combine(directory, "out.xlsx");
        try
        {
            action(path);
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }
}
