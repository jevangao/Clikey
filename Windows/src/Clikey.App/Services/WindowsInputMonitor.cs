using System.Diagnostics;
using System.Runtime.InteropServices;
using Clikey.App.Native;
using Clikey.Core.Models;
using static Clikey.App.Native.RawInputInterop;

namespace Clikey.App.Services;

/// <summary>
/// 基于 Win32 只读 Raw Input API (WM_INPUT + RIDEV_INPUTSINK) 的全局键鼠监听器。
///
/// 隐私与低功耗保证：
/// - 纯只读旁路监听，不安装 WH_KEYBOARD_LL 拦截钩子，绝不修改或延迟系统输入；
/// - 仅提取硬件扫描码/虚拟键码与鼠标按键动作，直接按「日期 + 半小时槽位 + 键位」在内存累加；
/// - 关闭鼠标移动距离统计时，纯移动事件在读取首个整型标志后立即返回，零锁竞争、极低能耗。
/// </summary>
public sealed class WindowsInputMonitor : IDisposable
{
    private readonly object _bufferLock = new();
    private MonitorDeltaSnapshot _delta = new();
    private readonly HashSet<string> _heldKeys = new(StringComparer.Ordinal);
    private InputMonitorConfig _config = new();
    private bool _paused;

    // 触控板高精度平滑滚动去抖
    private long _lastSmoothScrollTick;
    private int _smoothScrollAccum;
    // 绝对坐标设备（触控板/数位板）上一次位置
    private (double X, double Y)? _lastAbsolutePos;
    // 分钟级缓存本地日期与半小时槽位，消除高频事件中的 DateTime.Now 与字符串格式化分配
    private long _cachedMinuteBucket = -1;
    private string _cachedDayString = string.Empty;
    private int _cachedSlot;
    private TimeSpan _cachedUtcOffset = TimeZoneInfo.Local.GetUtcOffset(DateTime.Now);
    // 消息循环线程复用非托管缓冲区，消除每次 WM_INPUT 的 AllocHGlobal/FreeHGlobal 开销
    private nint _rawBuffer;
    private int _rawBufferCapacity;

    private readonly object _lifecycleLock = new();
    private Thread? _workerThread;
    private uint _workerThreadId;
    private nint _messageHwnd;
    private WndProcDelegate? _wndProcKeepAlive;
    private string? _windowClassName;
    private MonitorState _state = MonitorState.Stopped;
    private bool _disposed;

    public event Action? DeviceListChanged;

    public MonitorState State
    {
        get
        {
            lock (_lifecycleLock) return _state;
        }
    }

    public bool IsPaused
    {
        get
        {
            lock (_bufferLock) return _paused;
        }
        set
        {
            lock (_bufferLock)
            {
                _paused = value;
                if (value)
                {
                    _heldKeys.Clear();
                    _lastAbsolutePos = null;
                }
            }
        }
    }

    public void UpdateConfig(InputMonitorConfig newConfig)
    {
        lock (_bufferLock)
        {
            _config = newConfig;
            if (!newConfig.TrackMouseDistance)
            {
                _lastAbsolutePos = null;
            }
        }
    }

    public MonitorState Start()
    {
        lock (_lifecycleLock)
        {
            if (_state == MonitorState.Running) return _state;

            using var ready = new ManualResetEventSlim(false);
            var startedOk = false;

            _workerThread = new Thread(() => RunMessageLoop(ready, ok => startedOk = ok))
            {
                Name = "Clikey.RawInputMonitor",
                IsBackground = true
            };
            _workerThread.Start();
            ready.Wait(TimeSpan.FromSeconds(3));

            _state = startedOk ? MonitorState.Running : MonitorState.Error;
            return _state;
        }
    }

    public void Stop()
    {
        Thread? threadToJoin;
        uint threadId;

        lock (_lifecycleLock)
        {
            if (_state == MonitorState.Stopped) return;
            threadToJoin = _workerThread;
            threadId = _workerThreadId;
            _workerThread = null;
            _workerThreadId = 0;
            _state = MonitorState.Stopped;
        }

        if (threadId != 0)
        {
            PostThreadMessage(threadId, WM_QUIT, nint.Zero, nint.Zero);
        }

        threadToJoin?.Join(TimeSpan.FromSeconds(1.5));

        lock (_bufferLock)
        {
            _heldKeys.Clear();
            _lastAbsolutePos = null;
        }
    }

    public MonitorDeltaSnapshot PeekPendingSnapshot()
    {
        lock (_bufferLock)
        {
            return _delta.Clone();
        }
    }

    public MonitorDeltaSnapshot DrainPendingSnapshot()
    {
        lock (_bufferLock)
        {
            var current = _delta;
            _delta = new MonitorDeltaSnapshot();
            return current;
        }
    }

    public void ResetTransientKeyState()
    {
        lock (_bufferLock)
        {
            _heldKeys.Clear();
            _lastAbsolutePos = null;
        }
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        Stop();
    }

    // ------------------------------------------------------------------
    // 后台消息窗口线程
    // ------------------------------------------------------------------

    private void RunMessageLoop(ManualResetEventSlim ready, Action<bool> reportStarted)
    {
        _workerThreadId = GetCurrentThreadId();
        var hInstance = GetModuleHandle(null);
        _windowClassName = $"ClikeyRawInputSink_{Guid.NewGuid():N}";
        _wndProcKeepAlive = WndProc;

        var wc = new WNDCLASSEX
        {
            cbSize = (uint)Marshal.SizeOf<WNDCLASSEX>(),
            lpfnWndProc = _wndProcKeepAlive,
            hInstance = hInstance,
            lpszClassName = _windowClassName
        };

        var atom = RegisterClassEx(ref wc);
        if (atom == 0)
        {
            reportStarted(false);
            ready.Set();
            return;
        }

        _messageHwnd = CreateWindowEx(
            0, _windowClassName, "ClikeyRawInputSink", 0,
            0, 0, 0, 0,
            HWND_MESSAGE, nint.Zero, hInstance, nint.Zero);

        if (_messageHwnd == nint.Zero)
        {
            UnregisterClass(_windowClassName, hInstance);
            reportStarted(false);
            ready.Set();
            return;
        }

        var devices = new[]
        {
            new RAWINPUTDEVICE
            {
                usUsagePage = HID_USAGE_PAGE_GENERIC,
                usUsage = HID_USAGE_GENERIC_KEYBOARD,
                dwFlags = RIDEV_INPUTSINK | RIDEV_DEVNOTIFY,
                hwndTarget = _messageHwnd
            },
            new RAWINPUTDEVICE
            {
                usUsagePage = HID_USAGE_PAGE_GENERIC,
                usUsage = HID_USAGE_GENERIC_MOUSE,
                dwFlags = RIDEV_INPUTSINK,
                hwndTarget = _messageHwnd
            }
        };

        var registered = RegisterRawInputDevices(devices, (uint)devices.Length, (uint)Marshal.SizeOf<RAWINPUTDEVICE>());
        if (!registered)
        {
            DestroyWindow(_messageHwnd);
            _messageHwnd = nint.Zero;
            UnregisterClass(_windowClassName, hInstance);
            reportStarted(false);
            ready.Set();
            return;
        }

        reportStarted(true);
        ready.Set();

        while (GetMessage(out var msg, nint.Zero, 0, 0) > 0)
        {
            DispatchMessage(ref msg);
        }

        // 注销监听并释放消息窗口
        var unregister = new[]
        {
            new RAWINPUTDEVICE { usUsagePage = HID_USAGE_PAGE_GENERIC, usUsage = HID_USAGE_GENERIC_KEYBOARD, dwFlags = RIDEV_REMOVE, hwndTarget = nint.Zero },
            new RAWINPUTDEVICE { usUsagePage = HID_USAGE_PAGE_GENERIC, usUsage = HID_USAGE_GENERIC_MOUSE, dwFlags = RIDEV_REMOVE, hwndTarget = nint.Zero }
        };
        RegisterRawInputDevices(unregister, (uint)unregister.Length, (uint)Marshal.SizeOf<RAWINPUTDEVICE>());

        if (_messageHwnd != nint.Zero)
        {
            DestroyWindow(_messageHwnd);
            _messageHwnd = nint.Zero;
        }
        if (_windowClassName is not null)
        {
            UnregisterClass(_windowClassName, hInstance);
        }
        if (_rawBuffer != nint.Zero)
        {
            Marshal.FreeHGlobal(_rawBuffer);
            _rawBuffer = nint.Zero;
            _rawBufferCapacity = 0;
        }
    }

    private nint WndProc(nint hWnd, uint msg, nint wParam, nint lParam)
    {
        if (msg == WM_INPUT)
        {
            ProcessRawInput(lParam);
            return nint.Zero;
        }

        if (msg == WM_INPUT_DEVICE_CHANGE)
        {
            ResetTransientKeyState();
            DeviceListChanged?.Invoke();
            return nint.Zero;
        }

        return DefWindowProc(hWnd, msg, wParam, lParam);
    }

    private void ProcessRawInput(nint hRawInput)
    {
        var headerSize = (uint)Marshal.SizeOf<RAWINPUTHEADER>();
        uint size = 0;
        if (GetRawInputData(hRawInput, RID_INPUT, nint.Zero, ref size, headerSize) != 0 || size == 0 || size > 4096)
        {
            return;
        }

        var required = (int)size;
        if (_rawBuffer == nint.Zero || _rawBufferCapacity < required)
        {
            if (_rawBuffer != nint.Zero)
            {
                Marshal.FreeHGlobal(_rawBuffer);
            }
            _rawBufferCapacity = Math.Max(required, 128);
            _rawBuffer = Marshal.AllocHGlobal(_rawBufferCapacity);
        }

        if (GetRawInputData(hRawInput, RID_INPUT, _rawBuffer, ref size, headerSize) != size)
        {
            return;
        }

        var header = Marshal.PtrToStructure<RAWINPUTHEADER>(_rawBuffer);
        var dataPtr = nint.Add(_rawBuffer, (int)headerSize);

        if (header.dwType == RIM_TYPEKEYBOARD)
        {
            var kb = Marshal.PtrToStructure<RAWKEYBOARD>(dataPtr);
            HandleKeyboard(kb);
        }
        else if (header.dwType == RIM_TYPEMOUSE)
        {
            var mouse = Marshal.PtrToStructure<RAWMOUSE>(dataPtr);
            HandleMouse(mouse);
        }
    }

    private (string Day, int Slot) GetCachedDayAndSlotLocked()
    {
        var nowUtc = DateTime.UtcNow;
        var minuteBucket = nowUtc.Ticks / TimeSpan.TicksPerMinute;
        var offset = TimeZoneInfo.Local.GetUtcOffset(nowUtc);
        if (minuteBucket == _cachedMinuteBucket && offset == _cachedUtcOffset && _cachedDayString.Length > 0)
        {
            return (_cachedDayString, _cachedSlot);
        }

        var localNow = nowUtc + offset;
        _cachedMinuteBucket = minuteBucket;
        _cachedUtcOffset = offset;
        _cachedDayString = DateSlotHelper.DayString(localNow);
        _cachedSlot = DateSlotHelper.HalfHourSlot(localNow);
        return (_cachedDayString, _cachedSlot);
    }

    private void HandleKeyboard(in RAWKEYBOARD kb)
    {
        var isBreak = (kb.Flags & RI_KEY_BREAK) != 0;
        var isE0 = (kb.Flags & RI_KEY_E0) != 0;
        var isE1 = (kb.Flags & RI_KEY_E1) != 0;

        var keyCode = EventKey.FromWindowsRawKey(kb.VKey, kb.MakeCode, isE0, isE1);
        if (keyCode is null) return;

        lock (_bufferLock)
        {
            if (_paused) return;

            if (isBreak)
            {
                _heldKeys.Remove(keyCode);
                return;
            }

            if (_config.IgnoreAutoRepeat && !_heldKeys.Add(keyCode))
            {
                return;
            }

            var (day, slot) = GetCachedDayAndSlotLocked();
            _delta.AddKey(day, slot, keyCode);
        }
    }

    private void HandleMouse(in RAWMOUSE mouse)
    {
        // 快速省电路径：无按键/滚轮且未开启鼠标移动统计时直接返回，零锁竞争
        if (mouse.usButtonFlags == 0 && !_config.TrackMouseDistance)
        {
            return;
        }

        lock (_bufferLock)
        {
            if (_paused) return;

            var flags = mouse.usButtonFlags;
            string? cachedDay = null;
            var cachedSlot = 0;

            (string Day, int Slot) EnsureSlot()
            {
                if (cachedDay is null)
                {
                    (cachedDay, cachedSlot) = GetCachedDayAndSlotLocked();
                }
                return (cachedDay, cachedSlot);
            }

            if ((flags & RI_MOUSE_LEFT_BUTTON_DOWN) != 0)
            {
                var (d, s) = EnsureSlot();
                _delta.AddKey(d, s, EventKey.LeftClick);
            }
            if ((flags & RI_MOUSE_RIGHT_BUTTON_DOWN) != 0)
            {
                var (d, s) = EnsureSlot();
                _delta.AddKey(d, s, EventKey.RightClick);
            }
            if ((flags & RI_MOUSE_MIDDLE_BUTTON_DOWN) != 0)
            {
                var (d, s) = EnsureSlot();
                _delta.AddKey(d, s, EventKey.MiddleClick);
            }
            if ((flags & (RI_MOUSE_BUTTON_4_DOWN | RI_MOUSE_BUTTON_5_DOWN)) != 0)
            {
                var (d, s) = EnsureSlot();
                _delta.AddKey(d, s, EventKey.OtherClick);
            }

            if ((flags & (RI_MOUSE_WHEEL | RI_MOUSE_HWHEEL)) != 0)
            {
                var wheelDelta = Math.Abs((short)mouse.usButtonData);
                if (wheelDelta >= 120)
                {
                    var (d, s) = EnsureSlot();
                    _delta.AddKey(d, s, EventKey.Scroll);
                    _smoothScrollAccum = 0;
                }
                else if (wheelDelta > 0)
                {
                    var nowMs = Stopwatch.GetTimestamp() * 1000 / Stopwatch.Frequency;
                    _smoothScrollAccum += wheelDelta;
                    if (_smoothScrollAccum >= 120 || nowMs - _lastSmoothScrollTick >= 350)
                    {
                        _smoothScrollAccum = 0;
                        _lastSmoothScrollTick = nowMs;
                        var (d, s) = EnsureSlot();
                        _delta.AddKey(d, s, EventKey.Scroll);
                    }
                }
            }

            if (_config.TrackMouseDistance)
            {
                double dist = 0;
                if ((mouse.usFlags & MOUSE_MOVE_ABSOLUTE) != 0)
                {
                    var screenW = Math.Max(GetSystemMetrics(SM_CXVIRTUALSCREEN), 1920);
                    var screenH = Math.Max(GetSystemMetrics(SM_CYVIRTUALSCREEN), 1080);
                    var curX = mouse.lLastX / 65535.0 * screenW;
                    var curY = mouse.lLastY / 65535.0 * screenH;
                    if (_lastAbsolutePos is { } prev)
                    {
                        var dx = curX - prev.X;
                        var dy = curY - prev.Y;
                        dist = Math.Sqrt(dx * dx + dy * dy);
                    }
                    _lastAbsolutePos = (curX, curY);
                }
                else if (mouse.lLastX != 0 || mouse.lLastY != 0)
                {
                    dist = Math.Sqrt((double)mouse.lLastX * mouse.lLastX + (double)mouse.lLastY * mouse.lLastY);
                }

                if (dist > 0.5 && dist < 400.0)
                {
                    var (d, s) = EnsureSlot();
                    _delta.AddDistance(d, s, dist);
                }
            }
        }
    }
}
