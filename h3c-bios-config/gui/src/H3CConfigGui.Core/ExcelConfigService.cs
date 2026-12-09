using ClosedXML.Excel;

namespace H3CConfigGui.Core;

/// <summary>Excel 导入的单行错误（含 1-based Excel 行号）。</summary>
public sealed class ExcelImportError
{
    /// <summary>Excel 行号（1-based，含表头行）。</summary>
    public int Row { get; init; }

    /// <summary>错误描述。</summary>
    public string Message { get; init; } = "";
}

/// <summary>Excel 导入结果：成功映射的行与校验错误（错误不抛出，集中返回）。</summary>
public sealed class ExcelImportResult
{
    /// <summary>成功映射的配置行。</summary>
    public IReadOnlyList<ConfigStateItem> Rows { get; init; } = Array.Empty<ConfigStateItem>();

    /// <summary>校验错误。</summary>
    public IReadOnlyList<ExcelImportError> Errors { get; init; } = Array.Empty<ExcelImportError>();
}

/// <summary>
/// Excel 导入/导出/模板服务（ClosedXML）。列固定为：<c>类型 | 配置项 | 目标值 | 角色 | 是否启用 | 备注</c>。
/// 类型值：<c>BIOS</c> / <c>网络</c> / <c>协议</c> / <c>账号</c>（大小写不敏感，自动去空格）。
/// </summary>
public class ExcelConfigService
{
    private static readonly string[] Headers = { "类型", "配置项", "目标值", "角色", "是否启用", "备注" };

    /// <summary>导入单个 sheet 的配置工作簿；校验错误收集到 <see cref="ExcelImportResult.Errors"/>，不抛出。</summary>
    public ExcelImportResult Import(string path, IReadOnlyList<ConfigItemDescriptor> catalog)
    {
        var rows = new List<ConfigStateItem>();
        var errors = new List<ExcelImportError>();

        using var workbook = new XLWorkbook(path);
        var sheet = workbook.Worksheets.First();
        var lastRow = sheet.LastRowUsed()?.RowNumber() ?? 1;

        for (var row = 2; row <= lastRow; row++)
        {
            var typeRaw = ReadCell(sheet, row, 1);
            var key = ReadCell(sheet, row, 2);
            var target = ReadCell(sheet, row, 3);
            var role = ReadCell(sheet, row, 4);
            var enableRaw = ReadCell(sheet, row, 5);

            if (string.IsNullOrWhiteSpace(typeRaw) && string.IsNullOrWhiteSpace(key)
                && string.IsNullOrWhiteSpace(target) && string.IsNullOrWhiteSpace(role)
                && string.IsNullOrWhiteSpace(enableRaw))
            {
                continue;
            }

            var type = NormalizeType(typeRaw);
            if (type == null)
            {
                errors.Add(new ExcelImportError { Row = row, Message = $"第 {row} 行：未知类型「{typeRaw}」" });
                continue;
            }

            bool? enable = null;
            if (!string.IsNullOrWhiteSpace(enableRaw))
            {
                if (!TryParseEnable(enableRaw, out var parsedEnable))
                {
                    errors.Add(new ExcelImportError
                    {
                        Row = row,
                        Message = $"第 {row} 行：「是否启用」值「{enableRaw}」无法识别（应为 是/否）"
                    });
                    continue;
                }
                enable = parsedEnable;
            }

            if (type == "account")
            {
                if (string.IsNullOrWhiteSpace(key))
                {
                    errors.Add(new ExcelImportError { Row = row, Message = $"第 {row} 行：账号行缺少用户名（配置项）" });
                    continue;
                }
                if (string.IsNullOrWhiteSpace(target))
                {
                    errors.Add(new ExcelImportError { Row = row, Message = $"第 {row} 行：账号「{key}」缺少密码（目标值）" });
                    continue;
                }

                var account = ConfigStateItem.Create(type, key, key, "", false);
                account.Target = target;
                account.RoleId = role;
                account.Apply = enable ?? true;
                rows.Add(account);
                continue;
            }

            if (string.IsNullOrWhiteSpace(target))
            {
                errors.Add(new ExcelImportError { Row = row, Message = $"第 {row} 行：配置项「{key}」缺少目标值" });
                continue;
            }

            var descriptor = catalog.FirstOrDefault(d =>
                string.Equals(d.Key, key, StringComparison.OrdinalIgnoreCase));
            if (descriptor == null)
            {
                errors.Add(new ExcelImportError { Row = row, Message = $"第 {row} 行：未知配置项「{key}」" });
                continue;
            }

            var descriptorType = NormalizeType(descriptor.Type) ?? descriptor.Type;
            if (!string.Equals(descriptorType, type, StringComparison.OrdinalIgnoreCase))
            {
                errors.Add(new ExcelImportError
                {
                    Row = row,
                    Message = $"第 {row} 行：类型「{typeRaw}」与配置项「{key}」的类型「{descriptor.Type}」不一致"
                });
                continue;
            }

            if (!string.IsNullOrWhiteSpace(target) && descriptor.Values.Count > 0
                && !descriptor.Values.Any(v => string.Equals(v, target, StringComparison.OrdinalIgnoreCase)))
            {
                errors.Add(new ExcelImportError
                {
                    Row = row,
                    Message = $"第 {row} 行：配置项「{key}」的目标值「{target}」不在可选范围（{string.Join("/", descriptor.Values)}）内"
                });
                continue;
            }

            var item = ConfigStateItem.Create(type, descriptor.Key, descriptor.Label, descriptor.Field, descriptor.Risky);
            item.Target = target;
            item.RoleId = role;
            item.Apply = enable ?? !descriptor.Risky;
            rows.Add(item);
        }

        return new ExcelImportResult { Rows = rows, Errors = errors };
    }

    /// <summary>导出「本次修改项」：仅包含已启用且目标值非空的行。</summary>
    public void ExportModified(string path, IEnumerable<ConfigStateItem> modifiedRows)
    {
        using var workbook = new XLWorkbook();
        WriteSheet(workbook, "本次修改项", FilterModified(modifiedRows), includePassword: true);
        workbook.SaveAs(path);
    }

    /// <summary>导出「本次修改项」与「完整当前配置」两个 sheet；完整表不写账号密码。</summary>
    public void ExportFull(string path, IEnumerable<ConfigStateItem> modifiedRows, IEnumerable<ConfigStateItem> fullRows)
    {
        using var workbook = new XLWorkbook();
        WriteSheet(workbook, "本次修改项", FilterModified(modifiedRows), includePassword: true);
        WriteSheet(workbook, "完整当前配置", fullRows, includePassword: false);
        workbook.SaveAs(path);
    }

    /// <summary>写入配置模板：每个配置项一行示例，目标值取默认值。</summary>
    public void WriteTemplate(string path, IEnumerable<ConfigItemDescriptor> catalog)
    {
        using var workbook = new XLWorkbook();
        var sheet = workbook.Worksheets.Add("配置模板");
        WriteHeader(sheet);

        var row = 2;
        foreach (var descriptor in catalog)
        {
            sheet.Cell(row, 1).Value = ToDisplayType(descriptor.Type);
            sheet.Cell(row, 2).Value = descriptor.Key;
            sheet.Cell(row, 3).Value = descriptor.Default;
            sheet.Cell(row, 4).Value = "";
            sheet.Cell(row, 5).Value = descriptor.Risky ? "否" : "是";
            sheet.Cell(row, 6).Value = "";
            row++;
        }

        ApplyLayout(sheet);
        workbook.SaveAs(path);
    }

    private static IEnumerable<ConfigStateItem> FilterModified(IEnumerable<ConfigStateItem> rows)
        => rows.Where(r => r.Apply && !string.IsNullOrWhiteSpace(r.Target)).ToList();

    private static void WriteSheet(XLWorkbook workbook, string name, IEnumerable<ConfigStateItem> rows, bool includePassword)
    {
        var sheet = workbook.Worksheets.Add(name);
        WriteHeader(sheet);

        var row = 2;
        foreach (var item in rows)
        {
            var isAccount = IsAccount(item.Type);
            sheet.Cell(row, 1).Value = ToDisplayType(item.Type);
            sheet.Cell(row, 2).Value = item.Key;
            sheet.Cell(row, 3).Value = isAccount && !includePassword ? "" : item.Target;
            sheet.Cell(row, 4).Value = item.RoleId;
            sheet.Cell(row, 5).Value = item.Apply ? "是" : "否";
            sheet.Cell(row, 6).Value = "";
            row++;
        }

        ApplyLayout(sheet);
    }

    private static void WriteHeader(IXLWorksheet sheet)
    {
        for (var column = 0; column < Headers.Length; column++)
        {
            sheet.Cell(1, column + 1).Value = Headers[column];
        }
    }

    private static void ApplyLayout(IXLWorksheet sheet)
    {
        sheet.Row(1).Style.Font.Bold = true;
        sheet.Column(1).Width = 10;
        sheet.Column(2).Width = 18;
        sheet.Column(3).Width = 22;
        sheet.Column(4).Width = 14;
        sheet.Column(5).Width = 10;
        sheet.Column(6).Width = 24;
    }

    private static string ReadCell(IXLWorksheet sheet, int row, int column)
        => sheet.Cell(row, column).GetString().Trim().TrimStart('\uFEFF').Trim();

    private static string? NormalizeType(string raw)
    {
        return raw.Trim().ToLowerInvariant() switch
        {
            "bios" => "bios",
            "网络" or "network" => "network",
            "协议" or "protocol" => "protocol",
            "账号" or "account" => "account",
            _ => null
        };
    }

    private static bool IsAccount(string type)
        => string.Equals(type, "account", StringComparison.OrdinalIgnoreCase)
           || string.Equals(type, "账号", StringComparison.OrdinalIgnoreCase);

    private static string ToDisplayType(string type)
        => NormalizeType(type) switch
        {
            "bios" => "BIOS",
            "network" => "网络",
            "protocol" => "协议",
            "account" => "账号",
            _ => type
        };

    private static bool TryParseEnable(string raw, out bool value)
    {
        switch (raw.Trim().ToLowerInvariant())
        {
            case "是" or "true" or "1":
                value = true;
                return true;
            case "否" or "false" or "0":
                value = false;
                return true;
            default:
                value = false;
                return false;
        }
    }
}
