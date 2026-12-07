# Aether: hides a guest rice's always-on windows (services/GuestHost.qml). Waits -Settle seconds for the guest to
# show its bar, dock and wallpaper, hides every visible window of its process then, and keeps them hidden while it
# runs. Windows it opens later (launcher, notification pop-ups) are left alone. -Keep: window titles never hidden
# (regex alternatives, "none" for none).
param([int]$GuestPid, [int]$Settle = 8, [string]$Keep = "none")
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Collections.Generic; using System.Text;
public class AetherGuest {
  public delegate bool P(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(P p, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr h, StringBuilder b, int n);
  public static string Title(IntPtr h) { var b = new StringBuilder(256); GetWindowTextW(h, b, 256); return b.ToString(); }
  public static List<IntPtr> Of(uint pid) {
    var r = new List<IntPtr>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid && IsWindowVisible(h)) r.Add(h); return true; }, IntPtr.Zero);
    return r;
  }
}
'@
$deadline = (Get-Date).AddSeconds($Settle)
$hidden = New-Object 'System.Collections.Generic.HashSet[long]'
# during the settle time every window that shows is an always-on one; after it, only those stay hidden
while ($true) {
    $p = Get-Process -Id $GuestPid -ErrorAction SilentlyContinue
    if (-not $p) { exit 0 }
    $settling = (Get-Date) -lt $deadline
    foreach ($h in [AetherGuest]::Of([uint32]$GuestPid)) {
        if ($Keep -ne "none" -and [AetherGuest]::Title($h) -match $Keep) { continue }
        if ($settling) { [void]$hidden.Add($h.ToInt64()) }
        if ($hidden.Contains($h.ToInt64())) { [void][AetherGuest]::ShowWindow($h, 0) }
    }
    Start-Sleep -Milliseconds $(if ($settling) { 100 } else { 1000 })
}
