using System.Globalization;
using System.IO;
using BarcodeScanGui.Core.Compare;

namespace BarcodeScanGui.Tests.Compare;

public class ScannerWorkbookReaderTests
{
    private const string ScannerFile = "scanner.xlsx";

    [Fact]
    public void Read_WithKnownCodes_PicksColumnsByHitsAndDedupesCodesAcrossSheets()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = CreateHeaderlessDualSheetScanner(directory);

            var result = ScannerWorkbookReader.Read(
                path,
                new[] { "WFKD37BE", "H3C-ABC123", "XYZ98765" });

            Assert.Equal(new[] { "Sheet1!A", "Sheet2!A" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE", "H3C-ABC123", "XYZ98765" }, result.Codes);
            Assert.Equal(5, result.CandidateCount);
            Assert.Equal(2, result.SheetCount);

            Assert.NotNull(result.Locations);
            Assert.Equal("Sheet1!A1", result.Locations!["WFKD37BE"]);
            Assert.Equal("Sheet1!A2", result.Locations["H3C-ABC123"]);
            Assert.Equal("Sheet2!A1", result.Locations["XYZ98765"]);
        });
    }

    [Fact]
    public void Read_FewKnownCodeHits_FallsBackToRatioRulePerSheet()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = CreateHeaderlessDualSheetScanner(directory);

            // Sheet1 命中 2 次走 knownCodes 分支；Sheet2 只命中 1 次，必须由严格比例兜底选中。
            var result = ScannerWorkbookReader.Read(path, new[] { "WFKD37BE" });

            Assert.Equal(new[] { "Sheet1!A", "Sheet2!A" }, result.UsedColumns);
            Assert.Equal(3, result.Codes.Count);
        });
    }

    [Fact]
    public void Read_HeaderOnlyOnOneSheet_StillReadsOtherSheetByRatio()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "条码" },
                    new[] { "WFKD37BE" },
                    new[] { "H3C-ABC123" },
                }),
                ("Sheet2", new[]
                {
                    new[] { "XYZ98765" },
                    new[] { "H3C-QQQ111" },
                    new[] { "WFKD37BE" },
                }));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(new[] { "Sheet1!A", "Sheet2!A" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE", "H3C-ABC123", "XYZ98765", "H3C-QQQ111" }, result.Codes);
            Assert.Equal(2, result.SheetCount);
        });
    }

    [Fact]
    public void Read_ScanTimeAndRemarkNumberHeaders_AreNotSelected()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "扫码时间", "备注编号", "条码" },
                    new[] { "2026-12-25 10:00:01", "一号机", "WFKD37BE" },
                    new[] { "2026-12-25 10:00:02", "二号机", "H3C-ABC123" },
                }));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(new[] { "Sheet1!C" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE", "H3C-ABC123" }, result.Codes);
        });
    }

    [Fact]
    public void Read_HeaderColumnWithPureLetterCode_KeepsIt()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "条码" },
                    new[] { "WFKD37BE" },
                    new[] { "ABCDEFG" },
                    new[] { "H3C-ABC123" },
                }));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(new[] { "Sheet1!A" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE", "ABCDEFG", "H3C-ABC123" }, result.Codes);
            Assert.Equal("Sheet1!A3", result.Locations!["ABCDEFG"]);
        });
    }

    [Fact]
    public void Read_NoKnownCodes_KeepsOnlyBarcodeLikeColumns()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "条码", "备注", "校验码" },
                    new[] { "WFKD37BE", "一号机", "ABC123" },
                    new[] { "H3C-ABC123", "二号机", "中文备注" },
                    new[] { "XYZ98765", "三号机", "备注三" },
                }));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(new[] { "Sheet1!A" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE", "H3C-ABC123", "XYZ98765" }, result.Codes);
            Assert.Equal(4, result.CandidateCount);
            Assert.Equal(1, result.SheetCount);
        });
    }

    [Fact]
    public void Read_BarcodeWithSequenceTimeQuantityColumns_PicksOnlyBarcodeColumn()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var rows = new List<string[]> { new[] { "条码", "序号", "时间", "数量" } };
            for (var index = 1; index <= 40; index++)
            {
                rows.Add(new[]
                {
                    "H3C-A" + index.ToString("D3", CultureInfo.InvariantCulture),
                    (1000 + index).ToString(CultureInfo.InvariantCulture),
                    "46346.41684027" + index.ToString("D2", CultureInfo.InvariantCulture),
                    "1000",
                });
            }

            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(path, ("Sheet1", rows.ToArray()));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(new[] { "Sheet1!A" }, result.UsedColumns);
            Assert.Equal(40, result.Codes.Count);
            Assert.Equal("H3C-A001", result.Codes[0]);
            Assert.Equal("H3C-A040", result.Codes[39]);
            Assert.Equal(40, result.CandidateCount);
            Assert.Equal(1, result.SheetCount);
            Assert.Equal("Sheet1!A2", result.Locations!["H3C-A001"]);
            Assert.Equal(40, result.Locations!.Count);

            Assert.DoesNotContain("1001", result.Codes);
            Assert.DoesNotContain("46346.4168402701", result.Codes);
            Assert.DoesNotContain("1000", result.Codes);
        });
    }

    [Fact]
    public void Read_NoHeaderWithKnownCodes_PicksOnlyRealCodeColumn()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "WFKD37BE", "1001", "46346.4168402778" },
                    new[] { "H3C-ABC123", "1002", "46346.4168402779" },
                    new[] { "XYZ98765", "1003", "46346.4168402780" },
                    new[] { "WFKD37BE", "1004", "46346.4168402781" },
                }));

            var result = ScannerWorkbookReader.Read(path, new[] { "WFKD37BE", "H3C-ABC123", "XYZ98765" });

            Assert.Equal(new[] { "Sheet1!A" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE", "H3C-ABC123", "XYZ98765" }, result.Codes);
            Assert.Equal("Sheet1!A1", result.Locations!["WFKD37BE"]);
        });
    }

    [Fact]
    public void Read_NoHeaderNoKnownCodes_NumericNoiseOnly_FallsBackToAllCellsWithoutSequenceOrTime()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "1001", "46346.4168402778", "WFKD37BE" },
                    new[] { "1002", "46346.4168402779", "" },
                    new[] { "1003", "46346.4168402780", "" },
                }));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(new[] { "（全部单元格）" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE" }, result.Codes);
            Assert.Equal(1, result.CandidateCount);
            Assert.Equal("Sheet1!C1", result.Locations!["WFKD37BE"]);

            Assert.DoesNotContain("1001", result.Codes);
            Assert.DoesNotContain("46346.4168402778", result.Codes);
        });
    }

    [Fact]
    public void Read_NoColumnPassesThreshold_FallsBackToEveryBarcodeLikeCell()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "说明" },
                    new[] { "WFKD37BE" },
                    new[] { "备注二号" },
                }));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(new[] { "（全部单元格）" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE" }, result.Codes);
            Assert.Equal(1, result.CandidateCount);
            Assert.Equal("Sheet1!A2", result.Locations!["WFKD37BE"]);
        });
    }

    [Fact]
    public void Read_HiddenAndVeryHiddenSheets_SkipTheirCells()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, ScannerFile);
            XlsxFixtureBuilder.CreateWorkbookWithStates(
                path,
                ("Sheet1", null, new[]
                {
                    new[] { "条码" },
                    new[] { "WFKD37BE" },
                }),
                ("Sheet2", "hidden", new[]
                {
                    new[] { "条码" },
                    new[] { "HIDDEN123" },
                }),
                ("Sheet3", "veryHidden", new[]
                {
                    new[] { "条码" },
                    new[] { "VERYHID456" },
                }));

            var result = ScannerWorkbookReader.Read(path);

            Assert.Equal(1, result.SheetCount);
            Assert.Equal(new[] { "Sheet1!A" }, result.UsedColumns);
            Assert.Equal(new[] { "WFKD37BE" }, result.Codes);
            Assert.Equal(new[] { "WFKD37BE" }, result.Locations!.Keys.ToArray());

            Assert.DoesNotContain("HIDDEN123", result.Codes);
            Assert.DoesNotContain("VERYHID456", result.Codes);
        });
    }

    /// <summary>双 sheet 且<b>没有表头行</b>，确保用例真正走 knownCodes 命中 / 严格比例分支。</summary>
    private static string CreateHeaderlessDualSheetScanner(string directory)
    {
        var path = Path.Combine(directory, ScannerFile);
        XlsxFixtureBuilder.CreateWorkbook(
            path,
            ("Sheet1", new[]
            {
                new[] { "WFKD37BE", "2026-12-25 10:00:01", "一号机" },
                new[] { "H3C-ABC123", "2026-12-25 10:00:02", "二号机" },
                new[] { "WFKD37BE", "2026-12-25 10:00:03", "重复" },
            }),
            ("Sheet2", new[]
            {
                new[] { "XYZ98765", "2026-12-25 11:00:00", "三号机" },
                new[] { "WFKD37BE", "2026-12-25 11:00:01", "跨表重复" },
            }));

        return path;
    }
}
