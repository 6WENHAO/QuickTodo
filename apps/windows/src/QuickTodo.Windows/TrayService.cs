using System.Runtime.InteropServices;

namespace QuickTodo.Windows;

/// <summary>Windows 系统托盘：左键弹窗/浮动，右键菜单（对齐 mac 菜单栏图标行为）。非 Windows 上为无操作。</summary>
public sealed class TrayService : IDisposable
{
    private readonly Controller _c;
    private IntPtr _hwnd;
    private IntPtr _hIcon;
    private System.Drawing.Icon? _managedIcon;
    private WndProc? _proc;
    private const int CallbackMsg = 0x8000 + 0x200;
    private uint _taskbarCreatedMsg;
    private bool _installed;
    private const int WM_COMMAND = 0x0111;
    private const int WM_LBUTTONUP = 0x0202;
    private const int WM_RBUTTONUP = 0x0205;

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
            RegisterClassExW(ref wc);
            _hwnd = CreateWindowExW(0, className, "QuickTodo", 0, 0, 0, 0, 0, IntPtr.Zero, IntPtr.Zero, hInstance, IntPtr.Zero);
            if (_hwnd == IntPtr.Zero) return;
            _taskbarCreatedMsg = RegisterWindowMessageW("TaskbarCreated");
            LoadIcon();
            AddIcon();
            _installed = true;
        }
        catch
        {
            // 托盘失败不影响主窗口
        }
    }

    private void LoadIcon()
    {
        try
        {
            var stream = typeof(TrayService).Assembly.GetManifestResourceStream("AppIcon.ico");
            if (stream is null) return;
            _managedIcon = new System.Drawing.Icon(stream);
            _hIcon = _managedIcon.Handle;
        }
        catch
        {
        }
    }

    private void AddIcon()
    {
        if (_hwnd == IntPtr.Zero) return;
        var data = new NOTIFYICONDATAW
        {
            cbSize = Marshal.SizeOf<NOTIFYICONDATAW>(),
            hWnd = _hwnd,
            uID = 1,
            uFlags = 0x1 | 0x2 | 0x4, // NIF_MESSAGE | NIF_ICON | NIF_TIP
            uCallbackMessage = CallbackMsg,
            hIcon = _hIcon,
            szTip = "QuickTodo",
            szInfo = "",
            szInfoTitle = "",
        };
        Shell_NotifyIconW(0, ref data); // NIM_ADD
    }

    private IntPtr WndProcImpl(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam)
    {
        if (_taskbarCreatedMsg != 0 && msg == _taskbarCreatedMsg)
        {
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
        var cmd = TrackPopupMenu(menu, 0x0002 | 0x0100, pt.X, pt.Y, 0, _hwnd, IntPtr.Zero);
        DestroyMenu(menu);
        PostMessageW(_hwnd, 0, IntPtr.Zero, IntPtr.Zero);
        if (cmd != 0) OnMenu(cmd);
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
            var data = new NOTIFYICONDATAW { cbSize = Marshal.SizeOf<NOTIFYICONDATAW>(), hWnd = _hwnd, uID = 1 };
            Shell_NotifyIconW(2, ref data); // NIM_DELETE
            DestroyWindow(_hwnd);
            _managedIcon?.Dispose();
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

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern bool Shell_NotifyIconW(int cmd, ref NOTIFYICONDATAW data);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern uint RegisterWindowMessageW(string name);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern ushort RegisterClassExW(ref WNDCLASSEXW wc);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr CreateWindowExW(int exStyle, string className, string windowName, int style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
    [DllImport("user32.dll")] private static extern IntPtr DefWindowProcW(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool DestroyWindow(IntPtr hWnd);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr GetModuleHandleW(string? name);
    private static IntPtr GetModuleHandle(string? name) => GetModuleHandleW(name);
    [DllImport("user32.dll")] private static extern IntPtr CreatePopupMenu();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern bool AppendMenuW(IntPtr menu, uint flags, uint id, string text);
    [DllImport("user32.dll")] private static extern int TrackPopupMenu(IntPtr menu, uint flags, int x, int y, int reserved, IntPtr hWnd, IntPtr rect);
    [DllImport("user32.dll")] private static extern bool DestroyMenu(IntPtr menu);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] private static extern bool PostMessageW(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
}
