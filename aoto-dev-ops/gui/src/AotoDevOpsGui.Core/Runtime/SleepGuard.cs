using System.Runtime.InteropServices;

namespace AotoDevOpsGui.Core.Runtime;

/// <summary>
/// 执行 install/retry 期间阻止系统休眠：调用 <c>SetThreadExecutionState</c>，
/// 释放时恢复 <c>ES_CONTINUOUS</c>。非 Windows 平台为无操作，便于跨平台单测。
/// </summary>
public sealed class SleepGuard : IDisposable
{
    private const uint EsContinuous = 0x80000000;
    private const uint EsSystemRequired = 0x00000001;

    private readonly bool _isWindows;
    private bool _active;

    public SleepGuard()
        : this(OperatingSystem.IsWindows())
    {
    }

    /// <param name="isWindows">仅供测试注入；非 Windows 时构造与释放都不调用原生 API。</param>
    public SleepGuard(bool isWindows)
    {
        _isWindows = isWindows;
        if (_isWindows)
        {
            Activate();
        }
    }

    /// <summary>是否已成功请求系统保持唤醒。</summary>
    public bool IsActive => _active;

    public void Dispose()
    {
        if (!_active)
        {
            return;
        }

        try
        {
            SetThreadExecutionState(EsContinuous);
        }
        catch (DllNotFoundException)
        {
        }
        catch (EntryPointNotFoundException)
        {
        }
        finally
        {
            _active = false;
        }
    }

    private void Activate()
    {
        try
        {
            _active = SetThreadExecutionState(EsContinuous | EsSystemRequired) != 0;
        }
        catch (DllNotFoundException)
        {
            _active = false;
        }
        catch (EntryPointNotFoundException)
        {
            _active = false;
        }
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint SetThreadExecutionState(uint esFlags);
}
