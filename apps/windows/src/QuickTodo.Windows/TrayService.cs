using System.Reflection;
using System.Runtime.InteropServices;
using Avalonia.Threading;

namespace QuickTodo.Windows;

/// <summary>Windows 系统托盘：左键弹窗/浮动，右键菜单（对齐 mac 菜单栏图标行为）。非 Windows 上为无操作。</summary>
public sealed class TrayService : IDisposable
{
    private readonly Controller _c;
    private IntPtr _hwnd;
    private IntPtr _hIcon;
    private readonly List<IntPtr> _ownedIcons = new();
    private WndProc? _proc;
    private const int CallbackMsg = 0x0400 + 0x40; // WM_APP + 0x40
    private uint _taskbarCreatedMsg;
    private bool _installed;
    private bool _iconAdded;
    private bool _menuCommandHandled;
    private DispatcherTimer? _retryTimer;
    private int _retryTries;
    private const int WM_COMMAND = 0x0111;
    private const int WM_LBUTTONUP = 0x0202;
    private const int WM_RBUTTONUP = 0x0205;

    private const int NIM_ADD = 0;
    private const int NIM_MODIFY = 1;
    private const int NIM_DELETE = 2;
    private const int NIF_MESSAGE = 0x1;
    private const int NIF_ICON = 0x2;
    private const int NIF_TIP = 0x4;
    private const int IDI_APPLICATION = 32512;

    private delegate IntPtr WndProc(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);

    public TrayService(Controller c) { _c = c; }

    public void Install()
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            _proc = WndProcImpl;
            var hInstance = GetModuleHandle(null);
            var className = "QuickTodoTrayWnd_" + Environment.ProcessId;
            var wc = new WNDCLASSEXW
            {
                cbSize = Marshal.SizeOf<WNDCLASSEXW>(),
                lpfnWndProc = Marshal.GetFunctionPointerForDelegate(_proc),
                hInstance = hInstance,
                lpszClassName = className,
            };
            var reg = RegisterClassExW(ref wc);
            Diag.Log("tray: RegisterClassEx=" + reg + " err=" + Marshal.GetLastWin32Error() + " size=" + wc.cbSize);
            if (reg == 0) return;
            _hwnd = CreateWindowExW(0, className, "QuickTodo", 0, 0, 0, 0, 0, IntPtr.Zero, IntPtr.Zero, hInstance, IntPtr.Zero);
            Diag.Log("tray: hwnd=" + _hwnd + " err=" + Marshal.GetLastWin32Error());
            if (_hwnd == IntPtr.Zero) return;
            // RegisterWindowMessage 位于 user32.dll（不是 shell32.dll）
            _taskbarCreatedMsg = RegisterWindowMessageW("TaskbarCreated");
            LoadIcon();
            Diag.Log("tray: icon=" + _hIcon + " taskbarMsg=" + _taskbarCreatedMsg);
            AddIcon();
            _installed = true;
        }
        catch (Exception ex)
        {
            Diag.Log("tray: install exception " + ex);
        }
    }

    private void TrackIcon(IntPtr handle)
    {
        if (handle != IntPtr.Zero) _ownedIcons.Add(handle);
    }

    /// <summary>按 优先级 取托盘 HICON：exe 资源 → 发布目录 AppIcon.ico → 嵌入式 AppIcon.ico → 系统默认图标。</summary>
    private void LoadIcon()
    {
        try
        {
            var exe = Environment.ProcessPath;
            if (!string.IsNullOrEmpty(exe))
            {
                var n = ExtractIconExW(exe, 0, out var large, out var small, 1);
                Diag.Log("tray: ExtractIconEx=" + n + " large=" + large + " small=" + small);
                if (n > 0 && n != uint.MaxValue)
                {
                    if (small != IntPtr.Zero || large != IntPtr.Zero)
                    {
                        TrackIcon(large);
                        TrackIcon(small);
                        var chosen = small != IntPtr.Zero ? small : large;
                        var unused = small != IntPtr.Zero ? large : IntPtr.Zero;
                        if (unused != IntPtr.Zero) DestroyIcon(unused);
                        _hIcon = chosen;
                        return;
                    }
                }
            }
        }
        catch (Exception ex) { Diag.Log("tray: ExtractIconEx error " + ex.Message); }

        var ico = Path.Combine(AppContext.BaseDirectory, "AppIcon.ico");
        if (!File.Exists(ico))
        {
            try
            {
                using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("AppIcon.ico");
                if (stream is not null)
                {
                    ico = Path.Combine(Store.DataDirectory, "AppIcon.ico");
                    Directory.CreateDirectory(Store.DataDirectory);
                    using var fs = File.Create(ico);
                    stream.CopyTo(fs);
                }
            }
            catch (Exception ex) { Diag.Log("tray: extract embedded icon error " + ex.Message); }
        }

        try
        {
            if (File.Exists(ico))
            {
                var h = LoadImageW(IntPtr.Zero, ico, 1 /* IMAGE_ICON */, 16, 16, 0x0010 /* LR_LOADFROMFILE */);
                Diag.Log("tray: LoadImage(" + ico + ")=" + h + " err=" + Marshal.GetLastWin32Error());
                if (h != IntPtr.Zero) { TrackIcon(h); _hIcon = h; return; }
            }
        }
        catch (Exception ex) { Diag.Log("tray: LoadImage error " + ex.Message); }

        try
        {
            _hIcon = LoadIconW(IntPtr.Zero, (IntPtr)IDI_APPLICATION); // 系统默认图标（不需要 DestroyIcon）
            Diag.Log("tray: stock icon=" + _hIcon);
        }
        catch { }
    }

    private void EnsureRetry()
    {
        if (_retryTimer is null)
        {
            _retryTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
            _retryTimer.Tick += (_, _) =>
            {
                if (_iconAdded || _retryTries++ > 20) { _retryTimer!.Stop(); return; }
                AddIcon();
            };
        }
        if (!_retryTimer.IsEnabled) _retryTimer.Start();
    }

    private void AddIcon()
    {
        if (_hwnd == IntPtr.Zero) return;
        var data = new NOTIFYICONDATAW
        {
            cbSize = Marshal.SizeOf<NOTIFYICONDATAW>(),
            hWnd = _hwnd,
            uID = 1,
            uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP,
            uCallbackMessage = CallbackMsg,
            hIcon = _hIcon,
            szTip = "QuickTodo",
        };
        var ok = Shell_NotifyIconW(NIM_ADD, ref data);
        var err = Marshal.GetLastWin32Error();
        if (!ok)
        {
            // 任务栏重建后残留图标：NIM_ADD 会失败，改用 NIM_MODIFY 更新已有图标
            ok = Shell_NotifyIconW(NIM_MODIFY, ref data);
            err = Marshal.GetLastWin32Error();
            Diag.Log("tray: Shell_NotifyIcon(NIM_ADD)=False err=" + Marshal.GetLastWin32Error()
                + " -> NIM_MODIFY=" + ok + " err=" + err + " hIcon=" + _hIcon);
        }
        else
        {
            Diag.Log("tray: Shell_NotifyIcon(NIM_ADD)=" + ok + " err=" + err + " hIcon=" + _hIcon);
        }
        _iconAdded = ok;
        if (ok) _retryTimer?.Stop();
        else EnsureRetry();
    }

    private IntPtr WndProcImpl(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam)
    {
        if (_taskbarCreatedMsg != 0 && msg == _taskbarCreatedMsg)
        {
            Diag.Log("tray: TaskbarCreated received, re-adding icon");
            _iconAdded = false;
            AddIcon();
            return IntPtr.Zero;
        }
        if (msg == CallbackMsg)
        {
            var mouse = (int)(lParam.ToInt64() & 0xFFFF);
            if (mouse == WM_LBUTTONUP) { OnLeftClick(); return IntPtr.Zero; }
            if (mouse == WM_RBUTTONUP) { ShowMenu(); return IntPtr.Zero; }
            return IntPtr.Zero;
        }
        if (msg == WM_COMMAND)
        {
            var id = (int)(wParam.ToInt64() & 0xFFFF);
            _menuCommandHandled = true;
            OnMenu(id);
            return IntPtr.Zero;
        }
        return DefWindowProcW(hWnd, msg, wParam, lParam);
    }

    private void OnLeftClick()
    {
        if (_c.P.FloatingWindow)
        {
            ShowMenu();
            return;
        }
        var anchor = CursorX();
        if (anchor is not null) _c.SetPopupAnchor(anchor.Value);
        _c.TogglePopup();
    }

    private static int? CursorX()
    {
        if (GetCursorPos(out var p)) return p.X;
        return null;
    }

    private void ShowMenu()
    {
        var menu = CreatePopupMenu();
        if (menu == IntPtr.Zero) return;
        if (_c.P.FloatingWindow) AppendMenuW(menu, 0, 1, "显示/隐藏浮窗");
        AppendMenuW(menu, 0, 2, "设置…");
        AppendMenuW(menu, 0, 3, "立即同步");
        AppendMenuW(menu, (uint)(_c.P.Top ? 8 : 0), 4, "总在最前"); // MF_CHECKED = 0x8
        AppendMenuW(menu, 0, 5, "清除已完成");
        AppendMenuW(menu, 0, 6, "检查更新…");
        AppendMenuW(menu, 0, 7, "退出快速待办");
        GetCursorPos(out var pt);
        SetForegroundWindow(_hwnd);
        _menuCommandHandled = false;
        var cmd = TrackPopupMenu(menu, 0x0002 | 0x0100, pt.X, pt.Y, 0, _hwnd, IntPtr.Zero);
        DestroyMenu(menu);
        PostMessageW(_hwnd, 0, IntPtr.Zero, IntPtr.Zero);
        // TrackPopupMenu 与 WM_COMMAND 都会带回命令 ID，避免同一菜单项被执行两次
        if (cmd != 0 && !_menuCommandHandled) OnMenu(cmd);
        _menuCommandHandled = false;
    }

    private void OnMenu(int id)
    {
        switch (id)
        {
            case 1: _c.TogglePanel(); break;
            case 2: _c.OpenSettings(); break;
            case 3: _c.Sync.SyncNow(); break;
            case 4: _c.ToggleTop(); break;
            case 5: _c.ArchiveDone(); break;
            case 6: _ = _c.CheckForUpdates(true); break;
            case 7: _c.Exit(); break;
        }
    }

    public void Dispose()
    {
        if (!_installed || _hwnd == IntPtr.Zero) return;
        try
        {
            _retryTimer?.Stop();
            if (_iconAdded)
            {
                var data = new NOTIFYICONDATAW { cbSize = Marshal.SizeOf<NOTIFYICONDATAW>(), hWnd = _hwnd, uID = 1 };
                Shell_NotifyIconW(NIM_DELETE, ref data);
                _iconAdded = false;
            }
            DestroyWindow(_hwnd);
            _hwnd = IntPtr.Zero;
            foreach (var h in _ownedIcons) DestroyIcon(h);
            _ownedIcons.Clear();
            _installed = false;
        }
        catch { }
    }

    // ---------- P/Invoke ----------

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct WNDCLASSEXW
    {
        public int cbSize;
        public int style;
        public IntPtr lpfnWndProc;
        public int cbClsExtra;
        public int cbWndExtra;
        public IntPtr hInstance;
        public IntPtr hIcon;
        public IntPtr hCursor;
        public IntPtr hbrBackground;
        public string? lpszMenuName;
        public string lpszClassName;
        public IntPtr hIconSm;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct NOTIFYICONDATAW
    {
        public int cbSize;
        public IntPtr hWnd;
        public int uID;
        public int uFlags;
        public int uCallbackMessage;
        public IntPtr hIcon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string szTip;
        public int dwState;
        public int dwStateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string szInfo;
        public int uTimeoutOrVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string szInfoTitle;
        public int dwInfoFlags;
        public Guid guidItem;
        public IntPtr hBalloonIcon;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct POINT { public int X; public int Y; }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool Shell_NotifyIconW(int cmd, ref NOTIFYICONDATAW data);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint RegisterWindowMessageW(string name);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern ushort RegisterClassExW(ref WNDCLASSEXW wc);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateWindowExW(int exStyle, string className, string windowName, int style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
    [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr DefWindowProcW(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool DestroyWindow(IntPtr hWnd);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool DestroyIcon(IntPtr hIcon);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern IntPtr GetModuleHandleW(string? name);
    private static IntPtr GetModuleHandle(string? name) => GetModuleHandleW(name);
    [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr CreatePopupMenu();
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern bool AppendMenuW(IntPtr menu, uint flags, uint id, string text);
    [DllImport("user32.dll", SetLastError = true)] private static extern int TrackPopupMenu(IntPtr menu, uint flags, int x, int y, int reserved, IntPtr hWnd, IntPtr rect);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool DestroyMenu(IntPtr menu);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool PostMessageW(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint ExtractIconExW(string lpszFile, int nIconIndex, out IntPtr phiconLarge, out IntPtr phiconSmall, uint nIcons);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr LoadImageW(IntPtr hInst, string name, uint type, int cx, int cy, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr LoadIconW(IntPtr hInstance, IntPtr iconName);
}
