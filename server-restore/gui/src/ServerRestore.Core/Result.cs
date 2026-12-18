namespace ServerRestore.Core;

/// <summary>
/// 采集/查询结果：<see cref="Ok"/> 带值，<see cref="Missing"/> 表示目标不存在（正常情况，不是错误），
/// <see cref="Fail"/> 表示真实错误。M1 只读采集用 Missing 区分“设备没这块”与“采集失败”。
/// </summary>
public readonly record struct Result<T>
{
    private Result(T value, bool isMissing, string? error)
    {
        Value = value;
        IsMissing = isMissing;
        Error = error;
    }

    public T Value { get; }

    public bool IsMissing { get; }

    public string? Error { get; }

    public bool IsOk => Error is null && !IsMissing;

    public static Result<T> Ok(T value) => new(value, false, null);

    public static Result<T> Missing(string reason)
    {
        ArgumentNullException.ThrowIfNull(reason);
        return new(default!, true, reason);
    }

    public static Result<T> Fail(string error)
    {
        ArgumentNullException.ThrowIfNull(error);
        return new(default!, false, error);
    }
}
