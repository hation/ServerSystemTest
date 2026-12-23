using System.Globalization;

namespace BarcodeScanGui.Core.Export;

/// <summary>
/// 自动导出闸门（纯逻辑，可注入时间）：60 秒静默窗口、同一批次只自动导一次、导出中不允许并发触发，
/// 单次失败不永久停摆（失败后重置静默窗口，等下一次静默或新上传再试）。
/// </summary>
public sealed class AutoExportGate
{
    public const int DefaultIdleSeconds = 60;

    private readonly object _sync = new();
    private DateTime? _lastUploadAt;
    private bool _exported;
    private bool _inProgress;
    private bool _enabled = true;

    public AutoExportGate(TimeSpan? idleDelay = null)
    {
        var delay = idleDelay ?? TimeSpan.FromSeconds(DefaultIdleSeconds);
        if (delay <= TimeSpan.Zero)
        {
            throw new ArgumentOutOfRangeException(nameof(idleDelay), delay, "静默窗口必须大于 0。");
        }

        IdleDelay = delay;
    }

    public TimeSpan IdleDelay { get; }

    /// <summary>界面「完成后自动导出」开关。</summary>
    public bool Enabled
    {
        get
        {
            lock (_sync)
            {
                return _enabled;
            }
        }

        set
        {
            lock (_sync)
            {
                _enabled = value;
            }
        }
    }

    public DateTime? LastUploadAt
    {
        get
        {
            lock (_sync)
            {
                return _lastUploadAt;
            }
        }
    }

    public bool Exported
    {
        get
        {
            lock (_sync)
            {
                return _exported;
            }
        }
    }

    public bool ExportInProgress
    {
        get
        {
            lock (_sync)
            {
                return _inProgress;
            }
        }
    }

    /// <summary>收到一次上传：重置静默窗口。</summary>
    public void NotifyUpload(DateTime now)
    {
        lock (_sync)
        {
            _lastUploadAt = now;
        }
    }

    /// <summary>开新批次：清空全部状态（包括已导出标记）。</summary>
    public void ResetBatch()
    {
        lock (_sync)
        {
            _lastUploadAt = null;
            _exported = false;
            _inProgress = false;
        }
    }

    public bool ShouldAutoExport(DateTime now)
    {
        lock (_sync)
        {
            if (!_enabled || _exported || _inProgress || _lastUploadAt is null)
            {
                return false;
            }

            return now - _lastUploadAt.Value >= IdleDelay;
        }
    }

    /// <summary>并发保护：手动导出与自动导出都先拿闸门，拿到才真正导。</summary>
    public bool TryBeginExport()
    {
        lock (_sync)
        {
            if (_inProgress)
            {
                return false;
            }

            _inProgress = true;
            return true;
        }
    }

    /// <summary>
    /// 导出结束：成功则本批次标记为已导出；失败只重置静默窗口（不永久停摆，也不每秒重试）。
    /// </summary>
    public void EndExport(bool success, DateTime now)
    {
        lock (_sync)
        {
            _inProgress = false;
            if (success)
            {
                _exported = true;
            }
            else if (_lastUploadAt is not null)
            {
                _lastUploadAt = now;
            }
        }
    }

    /// <summary>异常路径释放闸门（不改变已导出标记）。</summary>
    public void CancelExport()
    {
        lock (_sync)
        {
            _inProgress = false;
        }
    }
}
