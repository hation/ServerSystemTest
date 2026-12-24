using System.Globalization;
using System.IO;
using BarcodeScanGui.Core.Aggregation;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Core.Excel;

/// <summary>
/// 批次 Excel 导出：<see cref="ResultAggregator"/> 聚合 → 按去重模式取列集 → <see cref="XlsxWriter"/> 落盘。
/// 「来源图片」单元格直接用聚合层给出的 <c>图名#图内序号</c> 文本（多张来源按上传顺序用「；」分隔，逐张可自证位置）。
/// 原子写入（先写同级临时文件再改名），失败不留半成品，也不吞异常原因。
/// </summary>
public static class ExcelExporter
{
    public const string SheetName = "扫码结果";

    /// <summary>导出到 <c>&lt;batchDir&gt;\扫码结果-&lt;yyyyMMdd-HHmmss&gt;.xlsx</c>；失败返回 <c>null</c> 并给出原因。</summary>
    public static string? Export(
        string batchDirectory,
        IReadOnlyList<ScanResult> results,
        DedupMode mode,
        out string? error)
        => Export(batchDirectory, results, mode, DateTime.Now, out error);

    /// <inheritdoc cref="Export(string, IReadOnlyList{ScanResult}, DedupMode, out string?)"/>
    public static string? Export(
        string batchDirectory,
        IReadOnlyList<ScanResult> results,
        DedupMode mode,
        DateTime now,
        out string? error)
    {
        error = null;

        try
        {
            ArgumentException.ThrowIfNullOrWhiteSpace(batchDirectory);
            ArgumentNullException.ThrowIfNull(results);

            Directory.CreateDirectory(batchDirectory);

            var columns = ExcelColumns.For(mode);
            var rows = BuildRows(ResultAggregator.Aggregate(results, mode), mode);
            var target = BatchPaths.ExcelPath(batchDirectory, now);
            var temporary = target + ".tmp-" + Guid.NewGuid().ToString("N");

            try
            {
                XlsxWriter.Write(temporary, SheetName, columns, rows);
                File.Move(temporary, target, overwrite: true);
            }
            catch
            {
                TryDelete(temporary);
                throw;
            }

            return target;
        }
        catch (Exception ex)
        {
            error = string.IsNullOrWhiteSpace(ex.Message) ? ex.GetType().Name : ex.Message;
            return null;
        }
    }

    private static IReadOnlyList<IReadOnlyList<string>> BuildRows(
        IReadOnlyList<AggregatedRow> rows,
        DedupMode mode)
    {
        var deduplicate = mode == DedupMode.Deduplicate;
        var list = new List<IReadOnlyList<string>>(rows.Count);

        foreach (var row in rows)
        {
            var cells = new List<string>(ExcelColumns.CountFor(mode))
            {
                row.Seq.ToString(CultureInfo.InvariantCulture),
                row.Text,
                row.Format,
                row.SourceImages,
                row.IndexInImage.ToString(CultureInfo.InvariantCulture),
                row.Status,
            };

            if (deduplicate)
            {
                cells.Add(row.Occurrences.ToString(CultureInfo.InvariantCulture));
            }

            list.Add(cells);
        }

        return list;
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
            // 清理临时文件失败不影响返回的错误原因。
        }
    }
}
