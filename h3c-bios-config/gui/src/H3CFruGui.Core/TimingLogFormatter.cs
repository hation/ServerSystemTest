namespace H3CFruGui.Core;

/// <summary>
/// 分步耗时日志：把 progress.jsonl 的 timer 行格式化为日志面板行，并按「已输出条数」取出新增行。
/// 纯函数（不读盘、不持状态）：定时器每次 tick 传入 <see cref="ProgressScanner.ReadTimings"/> 的结果与已输出条数，
/// 同一行只输出一次；不参与进度条比例计算。
/// </summary>
public static class TimingLogFormatter
{
    /// <summary>单行格式：<c>[耗时] http:GET /redfish/v1/ 117ms</c>。</summary>
    public static string Format(TimingEntry entry) => $"[耗时] {entry.Step} {entry.Ms}ms";

    /// <summary>
    /// 取第 <paramref name="shownCount"/> 条之后的新增 timer 行：返回格式化文本与新的已输出条数。
    /// <paramref name="entries"/> 为 null 或空表时原样返回 <paramref name="shownCount"/>（不复位）：
    /// 空表多是读盘瞬间的中间态（<see cref="ProgressScanner.ReadTimings"/> 遇 IO 异常也返回空表），
    /// 复位成 0 会让下一 tick 把已输出过的 timer 行重打一遍。
    /// <paramref name="shownCount"/> 大于当前行数（新批次换目录）时按当前行数复位，避免负索引；
    /// 批次切换的复位由调用方把已输出条数置 0 完成。
    /// </summary>
    public static (IReadOnlyList<string> Lines, int ShownCount) TakeNew(
        IReadOnlyList<TimingEntry>? entries, int shownCount)
    {
        if (entries is null || entries.Count == 0) { return (Array.Empty<string>(), shownCount); }

        var start = shownCount < 0 ? 0 : Math.Min(shownCount, entries.Count);
        if (start == entries.Count) { return (Array.Empty<string>(), entries.Count); }

        var lines = new List<string>(entries.Count - start);
        for (var i = start; i < entries.Count; i++)
        {
            lines.Add(Format(entries[i]));
        }
        return (lines, entries.Count);
    }
}
