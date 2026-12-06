param(
    [string]$Action = "get"
)

$ErrorActionPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Globalization;

public class KeyboardHelper {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct GUITHREADINFO {
        public uint cbSize;
        public uint flags;
        public IntPtr hwndActive;
        public IntPtr hwndFocus;
        public IntPtr hwndCapture;
        public IntPtr hwndMenuOwner;
        public IntPtr hwndMoveSize;
        public IntPtr hwndCaret;
        public RECT rcCaret;
    }

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    public static extern bool GetGUIThreadInfo(uint idThread, ref GUITHREADINFO lpgui);

    [DllImport("user32.dll")]
    public static extern IntPtr GetKeyboardLayout(uint idThread);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    private const uint WM_INPUTLANGCHANGEREQUEST = 0x0050;
    private static readonly IntPtr INPUTLANGCHANGE_FORWARD = new IntPtr(0x0002);
    private const byte VK_LMENU = 0xA4;
    private const byte VK_LSHIFT = 0xA0;
    private const uint KEYEVENTF_KEYUP = 0x0002;

    private static IntPtr GetTargetWindow() {
        IntPtr fg = GetForegroundWindow();
        if (fg == IntPtr.Zero) {
            return FindWindow("Shell_TrayWnd", null);
        }

        uint pid;
        uint threadId = GetWindowThreadProcessId(fg, out pid);
        GUITHREADINFO gui = new GUITHREADINFO();
        gui.cbSize = (uint)Marshal.SizeOf(typeof(GUITHREADINFO));
        if (GetGUIThreadInfo(threadId, ref gui) && gui.hwndFocus != IntPtr.Zero) {
            return gui.hwndFocus;
        }
        return fg;
    }

    private static IntPtr GetTargetHkl(out IntPtr targetHwnd) {
        targetHwnd = GetTargetWindow();
        uint threadId = 0;
        if (targetHwnd != IntPtr.Zero) {
            uint pid;
            threadId = GetWindowThreadProcessId(targetHwnd, out pid);
        }
        return GetKeyboardLayout(threadId);
    }

    public static string GetLayoutInfoJson() {
        IntPtr hwnd;
        IntPtr hkl = GetTargetHkl(out hwnd);
        int langId = (int)hkl & 0xFFFF;
        string code = "EN";
        string name = "English";
        if (langId != 0) {
            try {
                var culture = new CultureInfo(langId);
                string iso = culture.TwoLetterISOLanguageName.ToUpperInvariant();
                if (!string.IsNullOrEmpty(iso)) code = iso;
                name = culture.EnglishName;
            } catch { }
        }
        string layoutId = langId.ToString("X8");
        return string.Format("{{\"code\":\"{0}\",\"name\":\"{1}\",\"layoutId\":\"{2}\"}}",
            code, name.Replace("\"", "\\\""), layoutId);
    }

    public static void SwitchNextLayout() {
        IntPtr fg = GetForegroundWindow();
        IntPtr hwnd;
        IntPtr before = GetTargetHkl(out hwnd);

        if (fg == IntPtr.Zero && hwnd != IntPtr.Zero) {
            SetForegroundWindow(hwnd);
            System.Threading.Thread.Sleep(25);
        }

        if (hwnd != IntPtr.Zero) {
            PostMessage(hwnd, WM_INPUTLANGCHANGEREQUEST, INPUTLANGCHANGE_FORWARD, IntPtr.Zero);
            System.Threading.Thread.Sleep(45);
        }

        IntPtr after = GetTargetHkl(out hwnd);
        if (after == before) {
            keybd_event(VK_LMENU, 0, 0, UIntPtr.Zero);
            keybd_event(VK_LSHIFT, 0, 0, UIntPtr.Zero);
            System.Threading.Thread.Sleep(25);
            keybd_event(VK_LSHIFT, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
            keybd_event(VK_LMENU, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        }
    }
}
"@

switch ($Action) {
    "next" {
        [KeyboardHelper]::SwitchNextLayout()
        exit 0
    }
    "get" {
        [Console]::Out.WriteLine([KeyboardHelper]::GetLayoutInfoJson())
        exit 0
    }
    "watch" {
        $last = ""
        while ($true) {
            $curr = [KeyboardHelper]::GetLayoutInfoJson()
            if ($curr -ne $last) {
                $last = $curr
                [Console]::Out.WriteLine($curr)
                [Console]::Out.Flush()
            }
            Start-Sleep -Milliseconds 120
        }
    }
    default {
        exit 1
    }
}
