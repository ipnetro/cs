# IP-NET: checks, switches or restarts CS 1.6 for the OBS rotation script, without bringing it to the front.
# Started hidden by ipnet-hltv-rotate.lua:  ipnet-switch.ps1 <ip:port> check|switch|restart
#   check   - do nothing if the game is healthy, otherwise restart it
#   switch  - change server inside the running game (restart it if it is not healthy)
#   restart - close the game and start it again
# If another window is in front, the game is put behind it again. If the owner has CS in front, it stays there.
param([string]$Addr, [string]$Mode = 'check')
if ($Addr -notmatch '^[\d.]+:\d+$') { exit 1 }

$gameDir = 'C:\Program Files (x86)\Steam\steamapps\common\Half-Life'

Add-Type @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
public static class IpnetWin {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowW(string cls, string title);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int c, uint flags);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();

  public static IntPtr Game() { return FindWindowW("SDL_app", "Counter-Strike"); }
  public static IntPtr Front() { return GetForegroundWindow(); }

  static string Owner(IntPtr h) {
    uint pid; GetWindowThreadProcessId(h, out pid);
    try { return Process.GetProcessById((int)pid).ProcessName.ToLowerInvariant(); } catch { return ""; }
  }
  static void Back(IntPtr game) {
    if (game != IntPtr.Zero) SetWindowPos(game, new IntPtr(1), 0, 0, 0, 0, 0x4013); // bottom, no move/size/activate, async
  }
  static void Focus(IntPtr h) {
    if (!IsWindow(h)) return;
    SetForegroundWindow(h);
    IntPtr fg = GetForegroundWindow();
    if (fg == h || fg == IntPtr.Zero || IsHungAppWindow(fg)) return;
    uint pid; uint t = GetWindowThreadProcessId(fg, out pid); uint me = GetCurrentThreadId();
    if (AttachThreadInput(me, t, true)) { SetForegroundWindow(h); AttachThreadInput(me, t, false); }
  }
  // Keeps the game behind the window the owner is using. Returns how many times it had to step in.
  public static int KeepBehind(IntPtr front, int ms) {
    int n = 0; IntPtr seen = IntPtr.Zero; Stopwatch w = Stopwatch.StartNew();
    while (w.ElapsedMilliseconds < ms) {
      IntPtr game = Game();
      if (game != IntPtr.Zero && game != seen) { seen = game; Back(game); }
      IntPtr fg = GetForegroundWindow();
      if (fg != IntPtr.Zero && fg != front) {
        string o = Owner(fg);
        if (o == "hl" || o == "steam" || o == "steamwebhelper") { Back(game); Focus(front); n++; }
        else front = fg; // the owner moved to another window
      }
      Thread.Sleep(10);
    }
    return n;
  }
}
'@

$healthy = [IpnetWin]::Game() -ne [IntPtr]::Zero
if ($Mode -eq 'check' -and $healthy) { exit 0 }

$front = [IpnetWin]::Front()
$ownerInGame = $healthy -and ($front -eq [IpnetWin]::Game())

if ($Mode -eq 'switch' -and $healthy) {
  Start-Process "steam://connect/$Addr"
  $guard = 8000
} else {
  Get-Process hl -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 3
  Start-Process "$gameDir\hl.exe" -ArgumentList "-steam -game cstrike -nomouse +connect $Addr" -WorkingDirectory $gameDir
  $guard = 15000
}
if (-not $ownerInGame) { "stepped in: " + [IpnetWin]::KeepBehind($front, $guard) }
