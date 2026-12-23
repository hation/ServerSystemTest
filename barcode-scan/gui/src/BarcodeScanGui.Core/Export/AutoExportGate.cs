using System.Globalization;

namespace BarcodeScanGui.Core.Export;

/// <summary>
/// 自动导出闸门（纯逻辑，可注入时间）：60 秒静默窗口、同一批次内每轮新上传都能再自动导一次、
/// 导出中不允许并发触发，单次失败不永久停摆（失败后重置静默窗口，等下一次静默或新上传再试）。
/// <para>批次代号：<see cref="ResetBatch"/> 递增代号，导出开始时记录当时的代号，结束时携带。
/// 旧批次仍在跑的导出其代号已过期，收尾时不得改动新批次状态（否则新批次的自动导出会被永久抑制）。</para>
/// </summary>
public sealed class AutoExportGate
{
    public const int DefaultIdleSeconds = 60;

    private readonly object _sync = new();
    private DateTime? _lastUploadAt;
    private bool _exported;
    private bool _inProgress;
    private bool _enabled = true;
    private int _batchGeneration;

    // 本次导出开始后是否又收到新上传：有的话这次导出的结果不完整，不能标记「已导出」。
    private bool _uploadDuringExport;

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

    /// <summary>当前批次代号（每次 <see cref="ResetBatch"/> 递增）；导出结束时要带回开始时的代号。</summary>
    public int BatchGeneration
    {
        get
        {
            lock (_sync)
            {
                return _batchGeneration;
            }
        }
    }

    /// <summary>收到一次新上传：重置静默窗口，并撤销「已导出」——同一批次第二拨上传后仍要再自动导出一次。</summary>
    public void NotifyUpload(DateTime now)
    {
        lock (_sync)
        {
            _lastUploadAt = now;
            _exported = false;
            if (_inProgress)
            {
                _uploadDuringExport = true;
            }
        }
    }

    /// <summary>开新批次：递增代号并清空全部状态（包括已导出标记），旧批次的导出收尾随即失效。</summary>
    public void ResetBatch()
    {
        lock (_sync)
        {
            _batchGeneration++;
            _lastUploadAt = null;
            _exported = false;
            _inProgress = false;
            _uploadDuringExport = false;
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

    /// <summary>并发保护：手动导出与自动导出都先拿闸门，拿到才真正导；<paramref name="batchGeneration"/> 为本次导出所属批次。</summary>
    public bool TryBeginExport(out int batchGeneration)
    {
        lock (_sync)
        {
            batchGeneration = _batchGeneration;
            if (_inProgress)
            {
                return false;
            }

            _inProgress = true;
            _uploadDuringExport = false;
            return true;
        }
    }

    /// <summary>
    /// 导出结束：成功且导出期间没有新上传才标记本批次「已导出」（有新上传则等下一轮静默再导）；
    /// 失败只重置静默窗口（不永久停摆，也不每秒重试）。
    /// 携带的 <paramref name="batchGeneration"/> 已过期（期间开过新批次）时不做任何改动。
    /// </summary>
    public void EndExport(bool success, DateTime now, int batchGeneration)
    {
        lock (_sync)
        {
            if (batchGeneration != _batchGeneration)
            {
                return;
            }

            _inProgress = false;
            if (success)
            {
                _exported = !_uploadDuringExport;
            }
            else if (_lastUploadAt is not null)
            {
                _lastUploadAt = now;
            }

            _uploadDuringExport = false;
        }
    }

    /// <summary>异常路径释放闸门（不改变已导出标记）；代号过期时不做任何改动。</summary>
    public void CancelExport(int batchGeneration)
    {
        lock (_sync)
        {
            if (batchGeneration != _batchGeneration)
            {
                return;
            }

            _inProgress = false;
            _uploadDuringExport = false;
        }
    }
}
