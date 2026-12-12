[CmdletBinding()]
param(
    # The game ships under more than one build name: larp.exe in the LARP build,
    # victory.exe in the Xiaohu build, cnf.exe in the CNF build. Give a list and
    # whichever of them is running is the game the panel follows; one name still
    # works as before. games.txt beside this script adds more without an edit here.
    [string[]]$GameProcess = @('larp', 'victory', 'cnf'),
    [string]$PlayerProcess = 'spotify',
    # session follows whatever the Windows media session calls current, so a
    # YouTube Music tab in Chrome or Edge and Windows Media Player both work
    [ValidateSet('spotify', 'vlc', 'session')]
    [string]$Player = 'spotify',
    [int]$VlcPort = 8080,
    [string]$VlcPassword = 'vimusic',
    # session mode only: what to open when a game starts and no session exists,
    # e.g. https://music.youtube.com. Empty leaves the music to you.
    [string]$SessionUrl = '',
    [switch]$PauseOnUnfocus,
    [switch]$Probe,
    [switch]$DryRun,
    [int]$DrySeconds = 12,
    [int]$OverlayPreview = 0,
    # kept clear of the game's top-right HUD: in from the right edge so the panel
    # misses the cash-on-hand meter, and only a few pixels down from the top edge
    # so it reads as part of the screen's edge rather than a floating box
    [int]$OverlayRight = 290,
    [int]$OverlayTop = 4,
    [switch]$Status,
    [switch]$TestControls,
    # off: never fetch a player that is not on the machine; the log then says
    # which one is missing instead
    [switch]$NoAutoInstall
)

$ErrorActionPreference = 'Stop'

# Which player the overlay drives. Spotify is read through the Windows media
# session; desktop VLC publishes no media session at all, so it is read through
# its own HTTP interface instead (start VLC with --extraintf http).
if ($Player -eq 'vlc' -and -not $PSBoundParameters.ContainsKey('PlayerProcess')) { $PlayerProcess = 'vlc' }
# session mode has no fixed app: the media keys go global, and -PlayerProcess only
# pins an app for the volume chords and for aimed key presses
if ($Player -eq 'session' -and -not $PSBoundParameters.ContainsKey('PlayerProcess')) { $PlayerProcess = '' }
$script:playerProcessPinned = $PSBoundParameters.ContainsKey('PlayerProcess')
$script:playerKind = $Player
# More builds can be added without touching this script: games.txt beside it holds
# one process name per line, and blank lines and '#' comments are skipped. A name
# already in -GameProcess is not added twice. Passing -GameProcess explicitly is
# the override for a one-off run, so then the file is left alone.
$script:gamesFile = Join-Path $PSScriptRoot 'games.txt'
if (-not $PSBoundParameters.ContainsKey('GameProcess') -and (Test-Path -LiteralPath $script:gamesFile)) {
    try {
        foreach ($extra in (Get-Content -LiteralPath $script:gamesFile)) {
            $name = ($extra -split '#')[0].Trim()
            if ($name -and ($GameProcess -notcontains $name)) { $GameProcess += $name }
        }
    }
    catch { }
}
# 'larp or victory or cnf' wherever the log or the tray says which game is watched
$script:gameNames = (@($GameProcess) | Where-Object { $_ }) -join ' or '
$script:vlcBase = 'http://127.0.0.1:' + $VlcPort + '/'
$script:vlcAuth = @{ Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(':' + $VlcPassword)) }
$script:LogPath = Join-Path $PSScriptRoot '..\logs\spotify-dj.log'
if ($OverlayPreview -gt 0) {
    $script:previewUntil = (Get-Date).AddSeconds($OverlayPreview)
} else {
    $script:previewUntil = $null
}

# Where the panel sits: a fixed distance in from the game window's top right.
# Ctrl+Alt+Shift+arrows shift it a step at a time, and the spot is remembered
# beside the cover-art cache (this machine's taste, not part of the program) so
# it is still where it was left the next time the helper starts.
$script:overlayStep = 10
$script:overlayRight = $OverlayRight
$script:overlayTop = $OverlayTop
$script:posDir = Join-Path $env:LOCALAPPDATA 'VIMusicOverlay'
$script:posPath = Join-Path $script:posDir 'overlay-positions.txt'
$script:posLegacy = Join-Path $script:posDir 'overlay-position.txt'
$script:positions = @{}
$script:posKey = 'default'
try {
    if (Test-Path -LiteralPath $script:posPath) {
        foreach ($line in (Get-Content -LiteralPath $script:posPath)) {
            $kv = $line -split '=', 2
            if ($kv.Count -ne 2) { continue }
            $xy = $kv[1] -split ','
            if ($xy.Count -ne 2) { continue }
            $script:positions[$kv[0].Trim().ToLowerInvariant()] = @([int]$xy[0], [int]$xy[1])
        }
    }
    # the single shared spot from before: it becomes the 'default' row, so an
    # upgrade keeps the place the panel was left in
    elseif (Test-Path -LiteralPath $script:posLegacy) {
        $old = ((Get-Content -LiteralPath $script:posLegacy -TotalCount 1) -split ',')
        if ($old.Count -eq 2) { $script:positions['default'] = @([int]$old[0], [int]$old[1]) }
    }
}
catch { }

function Write-Log([string]$Message) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message
    if (-not $DryRun) {
        try { Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8 } catch { }
    }
    if ($DryRun -or $Probe) { Write-Host $line }
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if (-not ('AudioPeek' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

public static class AudioPeek
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    internal class MMDeviceEnumeratorCo { }

    [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator
    {
        int EnumAudioEndpoints_Placeholder();
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ppDevice);
    }

    [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, int dwClsCtx, IntPtr pActivationParams,
                                   [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
    }

    [Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionManager2
    {
        int GetAudioSessionControl_Placeholder();
        int GetSimpleAudioVolume_Placeholder();
        [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator SessionEnum);
    }

    [Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionEnumerator
    {
        [PreserveSig] int GetCount(out int SessionCount);
        [PreserveSig] int GetSession(int SessionCount, out IAudioSessionControl Session);
    }

    [Guid("F4B1A599-7266-4319-A8CA-E70ACB11E8CD"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionControl
    {
        [PreserveSig] int GetState(out int pRetVal);
    }

    [Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ISimpleAudioVolume
    {
        [PreserveSig] int SetMasterVolume(float level, ref Guid eventContext);
        [PreserveSig] int GetMasterVolume(out float level);
        [PreserveSig] int SetMute(bool mute, ref Guid eventContext);
        [PreserveSig] int GetMute(out bool mute);
    }

    [Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionControl2
    {
        [PreserveSig] int GetState(out int pRetVal);
        [PreserveSig] int GetDisplayName(out IntPtr pRetVal);
        [PreserveSig] int SetDisplayName(IntPtr value, ref Guid eventContext);
        [PreserveSig] int GetIconPath(out IntPtr pRetVal);
        [PreserveSig] int SetIconPath(IntPtr value, ref Guid eventContext);
        [PreserveSig] int GetGroupingParam(out Guid pRetVal);
        [PreserveSig] int SetGroupingParam(ref Guid grouping, ref Guid eventContext);
        [PreserveSig] int RegisterAudioSessionNotification(IntPtr newNotifications);
        [PreserveSig] int UnregisterAudioSessionNotification(IntPtr newNotifications);
        [PreserveSig] int GetSessionIdentifier(out IntPtr pRetVal);
        [PreserveSig] int GetSessionInstanceIdentifier(out IntPtr pRetVal);
        [PreserveSig] int GetProcessId(out uint pRetVal);
        [PreserveSig] int IsSystemSoundsSession();
        [PreserveSig] int SetDuckingPreference(bool optOut);
    }

    static IMMDevice DefaultDevice()
    {
        var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCo();
        IMMDevice dev;
        int hr = en.GetDefaultAudioEndpoint(0, 0, out dev);
        if (hr != 0) Marshal.ThrowExceptionForHR(hr);
        return dev;
    }

    static IAudioSessionEnumerator Sessions()
    {
        var dev = DefaultDevice();
        object o; Guid iid = typeof(IAudioSessionManager2).GUID;
        int hr = dev.Activate(ref iid, 23, IntPtr.Zero, out o);
        if (hr != 0) Marshal.ThrowExceptionForHR(hr);
        IAudioSessionEnumerator en;
        hr = ((IAudioSessionManager2)o).GetSessionEnumerator(out en);
        if (hr != 0) Marshal.ThrowExceptionForHR(hr);
        return en;
    }

    static string StateName(int s)
    {
        switch (s) { case 0: return "inactive"; case 1: return "active"; case 2: return "expired"; default: return "?" + s; }
    }

    static string NameOf(IAudioSessionControl ctl)
    {
        var c2 = ctl as IAudioSessionControl2;
        if (c2 == null) return "(unknown)";
        uint pid;
        if (c2.GetProcessId(out pid) != 0 || pid == 0) return "(system sounds)";
        try { return Process.GetProcessById((int)pid).ProcessName; } catch { return "(gone)"; }
    }

    // -1 not found, 0 inactive, 1 active (audio flowing), 2 expired
    public static int StateForProcess(string name)
    {
        try
        {
            var en = Sessions();
            int n; en.GetCount(out n);
            int best = -1;
            for (int i = 0; i < n; i++)
            {
                IAudioSessionControl ctl;
                if (en.GetSession(i, out ctl) != 0 || ctl == null) continue;
                if (!string.Equals(NameOf(ctl), name, StringComparison.OrdinalIgnoreCase)) continue;
                int st; ctl.GetState(out st);
                if (st == 1) return 1;
                if (best < 0) best = st;
            }
            return best;
        }
        catch { return -1; }
    }

    // The app's own slider in the Windows mixer. Spotify's internal volume has no
    // interface, so this is the closest thing to 'Spotify's volume'; VLC is driven
    // through its HTTP volume instead, which is the slider in VLC's window.
    // Returns the new level 0..1, or -1 when no session for that name is there.
    public static float AddAppVolume(string name, float delta)
    {
        try
        {
            var en = Sessions();
            int n; en.GetCount(out n);
            for (int i = 0; i < n; i++)
            {
                IAudioSessionControl ctl;
                if (en.GetSession(i, out ctl) != 0 || ctl == null) continue;
                if (!string.Equals(NameOf(ctl), name, StringComparison.OrdinalIgnoreCase)) continue;
                var vol = ctl as ISimpleAudioVolume;
                if (vol == null) continue;
                float level; vol.GetMasterVolume(out level);
                float next = level + delta;
                if (next < 0f) next = 0f;
                if (next > 1f) next = 1f;
                Guid ctx = Guid.Empty;
                if (vol.SetMasterVolume(next, ref ctx) != 0) return -1f;
                return next;
            }
        }
        catch { }
        return -1f;
    }

    public static string Dump()
    {
        var sb = new System.Text.StringBuilder();
        try
        {
            var en = Sessions();
            int n; en.GetCount(out n);
            sb.AppendLine("audio sessions on the default output: " + n);
            for (int i = 0; i < n; i++)
            {
                IAudioSessionControl ctl;
                if (en.GetSession(i, out ctl) != 0 || ctl == null) continue;
                int st; ctl.GetState(out st);
                sb.AppendLine(string.Format("  {0,-24} {1}", NameOf(ctl), StateName(st)));
            }
        }
        catch (Exception ex) { sb.AppendLine("error reading sessions: " + ex.Message); }
        return sb.ToString();
    }

    // A full session walk costs ~40 ms, far too slow to run inside the paint loop.
    // A background thread samples it about twice a second instead, so the loop only
    // ever reads a number and the picture reacts within a frame of a pause.
    static volatile int watched = -1;
    static volatile bool dirty = true;
    static string watchName;
    static System.Threading.Thread watchThread;

    public static int Watched { get { return watched; } }

    public static void Nudge() { dirty = true; }

    public static void Watch(string processName)
    {
        watchName = processName;
        if (watchThread != null) return;
        try { watched = StateForProcess(processName); } catch { watched = -1; }
        watchThread = new System.Threading.Thread(Loop);
        watchThread.IsBackground = true;
        watchThread.Start();
    }

    static void Loop()
    {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        while (true)
        {
            if (dirty || sw.ElapsedMilliseconds >= 500)
            {
                dirty = false;
                sw.Restart();
                try { watched = StateForProcess(watchName); } catch { watched = -1; }
            }
            System.Threading.Thread.Sleep(50);
        }
    }
}

public static class MediaKeys
{
    [DllImport("user32.dll")]
    static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    [DllImport("user32.dll")]
    static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    const uint KEYUP = 2;

    static void Tap(byte vk)
    {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(40);
        keybd_event(vk, 0, KEYUP, UIntPtr.Zero);
    }

    // A media key is offered to whichever window has focus first, so a game that
    // takes the keyboard for itself swallows it and the player never hears it.
    // Posting the same command (WM_APPCOMMAND) to the player's own window works the
    // same whatever has focus, and falls back to the key tap when there is no window.
    [DllImport("user32.dll")]
    static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);

    const uint WM_APPCOMMAND = 0x319;

    public static bool AppCommandTo(string processName, int command)
    {
        try
        {
            foreach (var p in System.Diagnostics.Process.GetProcessesByName(processName))
            {
                if (p.MainWindowHandle == IntPtr.Zero) continue;
                if (PostMessage(p.MainWindowHandle, WM_APPCOMMAND, IntPtr.Zero, (IntPtr)(command << 16))) return true;
            }
        }
        catch { }
        return false;
    }

    public static void PlayPause(string processName) { if (!AppCommandTo(processName, 14)) Tap(0xB3); }
    public static void Next(string processName) { if (!AppCommandTo(processName, 11)) Tap(0xB0); }
    public static void Previous(string processName) { if (!AppCommandTo(processName, 12)) Tap(0xB1); }

    public static bool ForegroundIs(string processName)
    {
        uint pid;
        GetWindowThreadProcessId(GetForegroundWindow(), out pid);
        if (pid == 0) return false;
        try { return string.Equals(Process.GetProcessById((int)pid).ProcessName, processName, StringComparison.OrdinalIgnoreCase); }
        catch { return false; }
    }
}

// Chords made of ordinary keys. RegisterHotKey only takes one key plus
// Ctrl/Alt/Shift/Win, and games use Ctrl and Alt themselves, so the modifier here
// is the bracket keys held down instead: '[' and ']' together for the transport,
// and those two plus '\' for the panel. A low-level keyboard hook sees the chord
// first, so the trigger key is swallowed and the game never acts on it either.
// The hook runs on its own thread with its own message loop, so a slow moment in
// the main loop can never leave the keyboard waiting.
public static class KeyChords
{
    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetWindowsHookEx(int idHook, HookProc lpfn, IntPtr hMod, uint dwThreadId);
    [DllImport("user32.dll")]
    static extern bool UnhookWindowsHookEx(IntPtr hhk);
    [DllImport("user32.dll")]
    static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")]
    static extern int GetMessage(out MSG lpMsg, IntPtr hWnd, uint wMsgFilterMin, uint wMsgFilterMax);
    [DllImport("user32.dll")]
    static extern bool PostThreadMessage(uint idThread, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll")]
    static extern uint GetCurrentThreadId();

    delegate IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)]
    struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int ptX; public int ptY; }

    const int WH_KEYBOARD_LL = 13;
    const int WM_KEYDOWN = 0x0100, WM_KEYUP = 0x0101, WM_SYSKEYDOWN = 0x0104, WM_SYSKEYUP = 0x0105, WM_QUIT = 0x0012;
    const int VK_LBRACKET = 0xDB, VK_RBRACKET = 0xDD, VK_BACKSLASH = 0xDC;

    static HookProc proc;                 // held in a field so the GC keeps the callback
    static IntPtr hook = IntPtr.Zero;
    static uint hookThread;
    static readonly bool[] held = new bool[256];
    static readonly System.Collections.Generic.HashSet<int> swallowed = new System.Collections.Generic.HashSet<int>();
    static readonly System.Collections.Generic.Queue<int> fired = new System.Collections.Generic.Queue<int>();
    static readonly object gate = new object();

    public static bool Installed { get { return hook != IntPtr.Zero; } }

    public static bool Install()
    {
        if (hook != IntPtr.Zero) return true;
        var ready = new System.Threading.ManualResetEvent(false);
        var pump = new System.Threading.Thread(delegate()
        {
            hookThread = GetCurrentThreadId();
            proc = Callback;
            hook = SetWindowsHookEx(WH_KEYBOARD_LL, proc, IntPtr.Zero, 0);
            ready.Set();
            if (hook == IntPtr.Zero) return;
            MSG msg;
            while (GetMessage(out msg, IntPtr.Zero, 0, 0) > 0) { }
        });
        pump.IsBackground = true;
        pump.Name = "spotify-dj chords";
        pump.Start();
        ready.WaitOne(3000);
        return hook != IntPtr.Zero;
    }

    public static void Remove()
    {
        var h = hook;
        if (h == IntPtr.Zero) return;
        hook = IntPtr.Zero;
        UnhookWindowsHookEx(h);
        if (hookThread != 0) PostThreadMessage(hookThread, WM_QUIT, IntPtr.Zero, IntPtr.Zero);
    }

    // the next completed chord, or 0 when none is waiting
    public static int Next()
    {
        lock (gate) { return fired.Count > 0 ? fired.Dequeue() : 0; }
    }

    // Which action a key completes, given the keys already held down. Ids match
    // the helper's switch: 1-9 the transport and tray actions, 10-13 the panel.
    static int Chord(int vk)
    {
        bool left = held[VK_LBRACKET], right = held[VK_RBRACKET], back = held[VK_BACKSLASH];
        if (left && right && back)
        {
            switch (vk)
            {
                case 0x25: return 10;  // [ ] \ Left   panel left
                case 0x27: return 11;  // [ ] \ Right  panel right
                case 0x26: return 12;  // [ ] \ Up     panel up
                case 0x28: return 13;  // [ ] \ Down   panel down
            }
            return 0;
        }
        if (left && right)
        {
            switch (vk)
            {
                case 0x28: return 1;   // [ ] Down    play/pause
                case 0x27: return 2;   // [ ] Right   next track
                case 0x25: return 3;   // [ ] Left    previous track
                case 0x48: return 4;   // [ ] H       overlay on/off
                case 0x43: return 5;   // [ ] C       change player
                case 0x53: return 6;   // [ ] S       start the player
                case 0x55: return 7;   // [ ] U       volume up
                case 0x44: return 8;   // [ ] D       volume down
                case 0x54: return 9;   // [ ] T       clear the panel background
            }
        }
        return 0;
    }

    static IntPtr Callback(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0)
        {
            int msg = wParam.ToInt32();
            int vk = System.Runtime.InteropServices.Marshal.ReadInt32(lParam) & 0xFF;   // KBDLLHOOKSTRUCT.vkCode
            bool isDown = msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN;
            if (isDown)
            {
                // the brackets are already held when the trigger key arrives, and
                // the key is matched before it is marked down itself
                int id = held[vk] ? 0 : Chord(vk);
                held[vk] = true;
                if (id != 0)
                {
                    lock (gate) { fired.Enqueue(id); }
                    swallowed.Add(vk);
                    return (IntPtr)1;
                }
            }
            else if (msg == WM_KEYUP || msg == WM_SYSKEYUP)
            {
                held[vk] = false;
                if (swallowed.Remove(vk)) return (IntPtr)1;
            }
        }
        return CallNextHookEx(hook, nCode, wParam, lParam);
    }
}

public static class Gamepad
{
    [StructLayout(LayoutKind.Sequential)]
    struct XINPUT_GAMEPAD
    {
        public ushort wButtons;
        public byte bLeftTrigger;
        public byte bRightTrigger;
        public short sThumbLX;
        public short sThumbLY;
        public short sThumbRX;
        public short sThumbRY;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct XINPUT_STATE
    {
        public uint dwPacketNumber;
        public XINPUT_GAMEPAD Gamepad;
    }

    [DllImport("xinput1_4.dll")]
    static extern int XInputGetState(int dwUserIndex, out XINPUT_STATE pState);

    const ushort DPAD_UP = 0x0001, DPAD_DOWN = 0x0002, DPAD_LEFT = 0x0004, DPAD_RIGHT = 0x0008;
    const ushort RB = 0x0200;

    static int last = 0;

    // true if any pad is connected
    public static bool Connected()
    {
        for (int i = 0; i < 4; i++)
        {
            XINPUT_STATE s;
            if (XInputGetState(i, out s) == 0) return true;
        }
        return false;
    }

    // 0 nothing, 1 previous, 2 next, 3 play/pause; only while RB is held
    public static int Poll()
    {
        int hit = 0;
        for (int i = 0; i < 4; i++)
        {
            XINPUT_STATE s;
            if (XInputGetState(i, out s) != 0) continue;
            ushort b = s.Gamepad.wButtons;
            if ((b & RB) != 0)
            {
                if ((b & DPAD_RIGHT) != 0) hit = 2;
                else if ((b & DPAD_LEFT) != 0) hit = 1;
                else if ((b & DPAD_DOWN) != 0) hit = 3;
            }
            break;
        }
        if (hit != last)
        {
            last = hit;
            if (hit != 0) return hit;
        }
        return 0;
    }
}

public static class WinRect
{
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll")]
    static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
    [DllImport("user32.dll")]
    static extern int GetWindowLong(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll")]
    static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);
    [DllImport("user32.dll")]
    static extern bool SetProcessDPIAware();

    // Windows would otherwise hand a scaled-down coordinate space (this PC runs 125%),
    // and the overlay would sit in the wrong place at the wrong size.
    public static bool BeDpiAware()
    {
        try { return SetProcessDPIAware(); } catch { return false; }
    }

    // left, top, right, bottom of the game window, or null
    public static int[] ForProcess(string name)
    {
        foreach (var q in Process.GetProcessesByName(name))
        {
            if (q.MainWindowHandle == IntPtr.Zero) continue;
            RECT r;
            if (!GetWindowRect(q.MainWindowHandle, out r)) continue;
            if (r.Right - r.Left < 200 || r.Bottom - r.Top < 200) continue;
            return new int[] { r.Left, r.Top, r.Right, r.Bottom };
        }
        return null;
    }

    public static void ClickThrough(IntPtr h)
    {
        int ex = GetWindowLong(h, -20);
        // layered | transparent (mouse goes through) | tool window | never activate
        SetWindowLong(h, -20, ex | 0x80000 | 0x20 | 0x80 | 0x08000000);
    }
}
'@ -ReferencedAssemblies 'System.dll', 'System.Core.dll', 'System.Windows.Forms.dll', 'System.Drawing.dll'
}

# the neon speaker lives in neon-speaker.cs so the same code can be rendered offline
$speakerSrc = Join-Path $PSScriptRoot 'neon-speaker.cs'
if ((Test-Path $speakerSrc) -and -not ('NeonSpeaker' -as [type])) {
    Add-Type -Path $speakerSrc -ReferencedAssemblies 'System.dll', 'System.Core.dll', 'System.Windows.Forms.dll', 'System.Drawing.dll'
}
$textSrc = Join-Path $PSScriptRoot 'neon-text.cs'
if ((Test-Path $textSrc) -and -not ('NeonText' -as [type])) {
    Add-Type -Path $textSrc -ReferencedAssemblies 'System.dll', 'System.Core.dll', 'System.Windows.Forms.dll', 'System.Drawing.dll'
}

[void][WinRect]::BeDpiAware()

# Whichever of the watched builds is running is 'the game': its window is where
# the panel sits, and its window is what has to be in the foreground.
#
# Some builds hang a few pixels over the edge of the screen (the Xiaohu build
# reports -10,-10 to 2570,1390 on a 2560x1440 desktop), and taking those pixels at
# face value would push the panel past the edge: down to -6 instead of 4, and in
# from the wrong right edge. The window is clipped to the screen it is on, so a
# build that overshoots the edge puts the panel exactly where a window that fills
# the screen exactly does.
function Get-GameWindow {
    foreach ($name in $GameProcess) {
        $r = [WinRect]::ForProcess($name)
        if (-not $r) { continue }
        $box = New-Object System.Drawing.Rectangle($r[0], $r[1], ($r[2] - $r[0]), ($r[3] - $r[1]))
        $screen = [System.Windows.Forms.Screen]::FromRectangle($box).Bounds
        $r[0] = [Math]::Max($r[0], $screen.Left)
        $r[1] = [Math]::Max($r[1], $screen.Top)
        $r[2] = [Math]::Min($r[2], $screen.Right)
        $r[3] = [Math]::Min($r[3], $screen.Bottom)
        return $r
    }
    return $null
}

function Test-GameForeground {
    foreach ($name in $GameProcess) {
        if ([MediaKeys]::ForegroundIs($name)) { return $true }
    }
    return $false
}

# keep a fast, cheap view of the player's audio state for the animation
[AudioPeek]::Watch($PlayerProcess)

# Track text and cover art come from the Windows media session through nowplaying.exe
# (built next to this script); if that binary is missing we fall back to the window title.
$npExe = Join-Path $PSScriptRoot 'nowplaying.exe'
$script:coverPath = Join-Path $env:TEMP 'spotify-dj-cover.png'
$script:coverImage = $null
$script:coverKey = ''
$script:mediaTitle = $null
$script:mediaArtist = $null
$script:mediaStatus = $null
$script:lastMediaCheck = [datetime]::MinValue

# ---- VLC: read through its HTTP interface ----
$script:vlcTitle = $null
$script:vlcArtist = $null
$script:vlcState = $null
$script:vlcKey = ''
$script:lastVlcCheck = [datetime]::MinValue

$script:artCacheDir = Join-Path $env:LOCALAPPDATA 'VIMusicOverlay\art'
$script:artMiss = @{}
$script:artPending = $null
$script:vlcAlbum = $null

# Switch which player the overlay follows while it runs (Ctrl+Alt+P). Each
# back-end keeps its own state, so drop it on a switch: the old title and cover
# would otherwise stay on screen until the new player reported something.
function Set-Player([ValidateSet('spotify', 'vlc', 'session')][string]$Kind) {
    if ($Kind -eq $script:playerKind) { return }

    # pause whatever we are leaving, so the two never play at once
    $leaving = $script:playerKind
    [void](Pause-Player $leaving)

    $script:playerKind = $Kind
    if (-not $script:playerProcessPinned) { $script:PlayerProcess = if ($Kind -eq 'session') { '' } else { $Kind } }
    # the audio watcher was sampling the player we started with; point it at the
    # one we follow now, or the sign stays still (the old app is paused)
    [AudioPeek]::Watch([string]$script:PlayerProcess)
    [AudioPeek]::Nudge()
    $script:coverImage = $null
    $script:coverKey = ''
    $script:mediaTitle = $null
    $script:mediaArtist = $null
    $script:mediaStatus = $null
    $script:lastMediaCheck = [datetime]::MinValue
    $script:vlcTitle = $null
    $script:vlcArtist = $null
    $script:vlcState = $null
    $script:vlcKey = ''
    $script:vlcAlbum = $null
    $script:lastVlcCheck = [datetime]::MinValue
    $script:artPending = $null
    $script:isPlaying = $false
    [AudioPeek]::Nudge()

    # ...and start the one we moved to if it is sitting paused, so switching
    # hands the music over rather than leaving both silent
    Start-Player
}

# Ctrl+Alt+S: start the music on whichever player is selected, and leave it
# alone if it is already playing.
function Start-Player {
    $state = Get-PlayerState $script:playerKind

    if (-not $state -or $state -eq 'unreachable' -or $state -eq 'NoSession' -or $state -eq 'Error') {
        Write-Log ('start: could not read ' + $script:playerKind + ' state')
        return
    }
    if ($state -match '^(?i)playing$') {
        Write-Log ('start: ' + $script:playerKind + ' is already playing')
        return
    }
    Send-Transport playpause
    Write-Log ('start: ' + $script:playerKind + ' (it was ' + $state + ')')
}

# Where the player's own executable lives. A media session can only be pressed,
# not created, so starting the music with a game needs the app itself. Spotify
# installs per user; the protocol handler is the fallback for an install that is
# somewhere else entirely.
function Get-PlayerApp {
    if ($script:playerKind -ne 'spotify') { return $null }
    foreach ($exe in @(
            (Join-Path $env:APPDATA 'Spotify\Spotify.exe'),
            (Join-Path $env:LOCALAPPDATA 'Spotify\Spotify.exe'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\Spotify.exe'))) {
        if (Test-Path -LiteralPath $exe) { return $exe }
    }
    return 'spotify:'
}

# Start the player, wait for its audio session to appear, then ask it to play:
# Spotify comes back up paused when it was closed paused, and a game that has just
# started should not be met by silence. Six seconds at most, and it stops waiting
# the moment the session shows up.
function Start-PlayerApp {
    if ($script:playerKind -eq 'session') {
        # there is no app of our own to start here; a browser tab or a player the
        # user opened is what publishes the session, so only a URL is opened
        if (-not $SessionUrl) {
            Write-Log 'start: no media session to press; open your music in the browser or in Windows Media Player'
            return $false
        }
        try { Start-Process -FilePath $SessionUrl }
        catch { Write-Log ('start: could not open ' + $SessionUrl + ' - ' + $_.Exception.Message); return $false }
        $deadline = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 500
            switch -regex (Get-SessionStatus) {
                '^(?i)playing$' { return $true }
                '^(?i)paused$' { Send-Transport playpause; return $true }
            }
        }
        Write-Log 'start: the page opened but no media session appeared; press play in the player'
        return $false
    }
    $app = Get-PlayerApp
    # a player that is not on the machine cannot be started: fetch it first, then
    # start what the install left behind
    if (-not (Test-PlayerInstalled $script:playerKind) -and -not $NoAutoInstall) {
        [void](Install-Prerequisite $script:playerKind)
        $app = Get-PlayerApp
    }
    if (-not $app) { return $false }
    try { Start-Process -FilePath $app }
    catch {
        Write-Log ('start: could not open ' + $app + ' - ' + $_.Exception.Message)
        return $false
    }
    # A cold Spotify takes a few seconds to show its window and longer to open an
    # audio session, so the window is what is waited for first: a transport press
    # with no window behind it falls back to a global media key, which is not what
    # this should be doing in the middle of a game. Once the window is there it is
    # pressed up to three times, three seconds apart, until audio is flowing.
    $deadline = (Get-Date).AddSeconds(15)
    $nextPress = $null
    $presses = 0
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 400
        [AudioPeek]::Nudge()
        if ([AudioPeek]::Watched -eq 1) { return $true }
        $windowUp = [bool](Get-Process -Name $PlayerProcess -ErrorAction SilentlyContinue |
            Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1)
        if (-not $windowUp) { continue }
        if ($null -eq $nextPress) { $nextPress = Get-Date }
        if ($presses -lt 3 -and (Get-Date) -ge $nextPress) {
            Send-Transport playpause
            $presses++
            $nextPress = (Get-Date).AddSeconds(3)
        }
    }
    return $false
}

# ---- prerequisites ----
# The overlay needs one app to read: Spotify or VLC. On a machine that has
# neither, the chosen one is fetched and installed quietly the first time the
# helper runs, so the music works without reading the README first. The
# media-session helper (nowplaying.exe) ships beside this script, so the Windows
# SDK is a build-time need and never a user's. -NoAutoInstall turns the downloads
# off; the log then names what is missing instead.
$script:installsTried = @{}

function Get-VlcExe {
    $candidates = @()
    if (${env:ProgramFiles}) { $candidates += (Join-Path ${env:ProgramFiles} 'VideoLAN\VLC\vlc.exe') }
    if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} 'VideoLAN\VLC\vlc.exe') }
    $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\VideoLAN\VLC\vlc.exe')
    foreach ($exe in $candidates) { if (Test-Path -LiteralPath $exe) { return $exe } }
    $found = Get-Command 'vlc' -ErrorAction SilentlyContinue
    if ($found) { return $found.Source }
    return $null
}

# Is the player on this machine at all? A start of it is not tried: this only
# looks for the app and for what the app leaves behind when it is installed.
function Test-PlayerInstalled([string]$Kind) {
    # session mode reads the Windows media session, so a browser or Windows Media
    # Player is all it needs and both are already on Windows
    if ($Kind -eq 'session') { return $true }
    if ($Kind -eq 'vlc') { return [bool](Get-VlcExe) }
    foreach ($exe in @(
            (Join-Path $env:APPDATA 'Spotify\Spotify.exe'),
            (Join-Path $env:LOCALAPPDATA 'Spotify\Spotify.exe'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\Spotify.exe'))) {
        if (Test-Path -LiteralPath $exe) { return $true }
    }
    # the store build, and any install in its own folder, still registers the link
    return [bool](Get-Item 'Registry::HKEY_CLASSES_ROOT\spotify' -ErrorAction SilentlyContinue)
}

function Invoke-Winget([string]$Id) {
    $winget = Get-Command 'winget' -ErrorAction SilentlyContinue
    if (-not $winget) { Write-Log 'install: winget is not on this machine'; return $false }
    Write-Log ('install: asking winget for ' + $Id)
    try {
        $null = & $winget.Source install --id $Id --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        $code = $LASTEXITCODE
        Write-Log ('install: winget ' + $Id + ' finished with code ' + $code)
        return ($code -eq 0)
    }
    catch {
        Write-Log ('install: winget ' + $Id + ' failed - ' + $_.Exception.Message)
        return $false
    }
}

function Save-Download([string]$Url, [string]$Name) {
    $file = Join-Path $env:TEMP $Name
    Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
    Write-Log ('install: downloading ' + $Url)
    $old = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try { Invoke-WebRequest -Uri $Url -OutFile $file -UseBasicParsing -TimeoutSec 600 }
    finally { $ProgressPreference = $old }
    # Spotify's setup is a small bootstrapper (about 1 MB) that fetches the app
    # itself, so the size check is only there to catch an error page
    if (-not (Test-Path -LiteralPath $file) -or (Get-Item -LiteralPath $file).Length -lt 200KB) {
        throw ('the download from ' + $Url + ' was empty')
    }
    return $file
}

# winget first, because it also covers a store install and follows the vendor's
# own silent switches; the vendor's installer is the fallback for a machine
# without winget.
function Install-Prerequisite([string]$Kind) {
    if (Test-PlayerInstalled $Kind) { return $true }
    if ($script:installsTried[$Kind]) { return (Test-PlayerInstalled $Kind) }
    $script:installsTried[$Kind] = $true
    Write-Log ('install: ' + $Kind + ' is not on this machine; fetching it')
    try {
        if ($Kind -eq 'spotify') {
            if (-not (Invoke-Winget 'Spotify.Spotify')) {
                # the bootstrapper installs for the signed-in user, so no administrator
                $file = Save-Download 'https://download.scdn.co/SpotifySetup.exe' 'SpotifySetup.exe'
                Start-Process -FilePath $file -ArgumentList '/silent', '/skip-app-launch' -Wait
            }
        }
        else {
            if (-not (Invoke-Winget 'VideoLAN.VLC')) {
                # the download page names the current build, so read the name off it
                # rather than pin a version that goes stale
                $page = Invoke-WebRequest -Uri 'https://get.videolan.org/vlc/last/win64/' -UseBasicParsing -TimeoutSec 60
                $href = ($page.Links | Where-Object { $_.href -match 'vlc-[\d.]+-win64\.exe$' } | Select-Object -First 1).href
                if (-not $href) { throw 'the VLC download page named no installer' }
                if ($href -notmatch '^https?://') { $href = 'https://get.videolan.org/vlc/last/win64/' + ($href -replace '^\./', '') }
                $file = Save-Download $href 'vlc-setup.exe'
                # NSIS: /S silent, /L=1033 English; the installer asks for administrator itself
                Start-Process -FilePath $file -ArgumentList '/L=1033', '/S' -Wait
            }
        }
    }
    catch {
        Write-Log ('install: could not install ' + $Kind + ' - ' + $_.Exception.Message)
    }
    $ok = Test-PlayerInstalled $Kind
    if ($ok) { Write-Log ('install: ' + $Kind + ' is installed now') }
    else { Write-Log ('install: ' + $Kind + ' is still not installed; get it from its own site') }
    return $ok
}

function Set-CoverFromBytes([byte[]]$bytes) {
    try {
        $ms = New-Object System.IO.MemoryStream(, $bytes)
        $img = [System.Drawing.Image]::FromStream($ms)
        $old = $script:coverImage
        $script:coverImage = $img
        if ($old) { try { $old.Dispose() } catch { } }
        return $true
    }
    catch { return $false }
}

# Artwork embedded in the file, served by VLC itself.
function Get-VlcArt {
    # /art is fetched with curl: VLC writes its headers with a bare CR, which the
    # .NET HTTP client refuses to parse
    try {
        $tmp = Join-Path $env:TEMP 'spotify-dj-vlc-art.bin'
        $code = & curl.exe -s -o $tmp -w '%{http_code}' -u (':' + $VlcPassword) ($script:vlcBase + 'art') 2>$null
        if ($code -eq '200' -and (Test-Path $tmp) -and (Get-Item $tmp).Length -gt 100) {
            $ok = Set-CoverFromBytes ([System.IO.File]::ReadAllBytes($tmp))
            Remove-Item $tmp -ErrorAction SilentlyContinue
            return $ok
        }
        Remove-Item $tmp -ErrorAction SilentlyContinue
    }
    catch { }
    return $false
}

# Most rips carry no artwork at all, so look the album up by name and keep the
# picture in a local cache. A match has to agree on both album and artist: a
# wrong cover is worse than none.
function Get-OnlineArt([string]$artist, [string]$album) {
    if (-not $album) { return $false }
    try { if (-not (Test-Path $script:artCacheDir)) { New-Item -ItemType Directory -Force -Path $script:artCacheDir | Out-Null } } catch { return $false }

    $safe = (('' + $artist + '|' + $album) -replace '[^\w\- ]', '_')
    if ($safe.Length -gt 90) { $safe = $safe.Substring(0, 90) }
    $file = Join-Path $script:artCacheDir ($safe.Trim() + '.jpg')
    if (Test-Path $file) {
        try { return (Set-CoverFromBytes ([System.IO.File]::ReadAllBytes($file))) } catch { return $false }
    }

    try {
        $q = ('' + $artist + ' ' + $album).Trim()
        $r = Invoke-RestMethod -Uri ('https://api.deezer.com/search/album?q=' + [uri]::EscapeDataString($q) + '&limit=8') -TimeoutSec 4
        $wantAlbum = $album.Trim().ToLower()
        $wantArtist = $artist.Trim().ToLower()
        foreach ($a in $r.data) {
            if (-not $a.cover_xl) { continue }
            $title = ([string]$a.title).ToLower()
            $byName = ([string]$a.artist.name).ToLower()
            $albumOk = $title.Contains($wantAlbum) -or $wantAlbum.Contains($title)
            $artistOk = (-not $wantArtist) -or $byName.Contains($wantArtist) -or $wantArtist.Contains($byName) -or $byName -eq 'various artists'
            if ($albumOk -and $artistOk) {
                Invoke-WebRequest -Uri ([string]$a.cover_xl) -OutFile $file -TimeoutSec 8
                Write-Log ('cover art: looked up ' + $artist + ' - ' + $album + ' (' + $a.title + ')')
                return (Set-CoverFromBytes ([System.IO.File]::ReadAllBytes($file)))
            }
        }
        Write-Log ('cover art: no album match on deezer for ' + $artist + ' - ' + $album)
    }
    catch { Write-Log ('cover art: lookup failed - ' + $_.Exception.Message) }

    # Soundtrack rips rarely exist as album releases, but MusicBrainz carries the
    # game's releases and Cover Art Archive has the sleeve.
    $mb = Get-MusicBrainzArt $artist $album
    if ($mb) {
        try {
            Copy-Item -LiteralPath $mb -Destination $file -Force
            return (Set-CoverFromBytes ([System.IO.File]::ReadAllBytes($mb)))
        }
        catch { return $false }
    }
    return $false
}

function Get-Tokens([string]$s) {
    if (-not $s) { return @() }
    return @(([regex]::Replace($s.ToLower(), '[^a-z0-9]+', ' ')).Split(' ', [StringSplitOptions]::RemoveEmptyEntries) |
             Where-Object { $_.Length -ge 2 })
}

function Invoke-MbSearch([string]$q, $headers) {
    foreach ($attempt in 1, 2) {
        try {
            $u = 'https://musicbrainz.org/ws/2/release/?query=' + [uri]::EscapeDataString($q) + '&fmt=json&limit=15'
            return (Invoke-RestMethod -Uri $u -Headers $headers -TimeoutSec 6)
        }
        catch {
            # musicbrainz throttles to one request a second and answers 503
            if ($attempt -eq 1) { Start-Sleep -Seconds 2 }
            else { Write-Log ('cover art: musicbrainz unavailable - ' + $_.Exception.Message) }
        }
    }
    return $null
}

function Get-MusicBrainzArt([string]$artist, [string]$album) {
    $headers = @{ 'User-Agent' = 'VIMusicOverlay/1.0 ( https://github.com/Dedwait/vi-music-overlay )'; 'Accept' = 'application/json' }
    $artTokens = Get-Tokens $artist
    $albumTokens = Get-Tokens $album
    if (-not $albumTokens) { return $null }

    # The disc name has to appear in the release title or its disambiguation:
    # "...Volume 1: V-Rock", or the disc name in brackets in the title.
    # The whole tag string as one query matches nothing, so widen it and score.
    $queries = @((('' + $artist + ' ' + $album).Trim()), (('' + $album).Trim()), (('' + $artist).Trim())) |
               Where-Object { $_ } | Select-Object -Unique

    $scored = @()
    $seen = @{}
    foreach ($q in $queries) {
        $m = Invoke-MbSearch $q $headers
        if ($m -and $m.releases) {
            foreach ($r in $m.releases) {
                if ($seen.ContainsKey([string]$r.id)) { continue }
                $have = Get-Tokens (([string]$r.title) + ' ' + ([string]$r.disambiguation))
                $albumShared = @($albumTokens | Where-Object { $have -contains $_ }).Count
                if ($albumShared -lt 1) { continue }
                $seen[[string]$r.id] = $true
                $artShared = @($artTokens | Where-Object { $have -contains $_ }).Count
                $scored += [pscustomobject]@{ id = $r.id; title = [string]$r.title; dis = [string]$r.disambiguation; score = ($albumShared * 10 + $artShared) }
            }
        }
        if ($scored.Count -ge 3) { break }
        Start-Sleep -Milliseconds 1100
    }
    if (-not $scored) { Write-Log ('cover art: nothing in musicbrainz for ' + $artist + ' - ' + $album); return $null }

    $tmp = Join-Path $env:TEMP 'spotify-dj-caa.bin'
    foreach ($c in ($scored | Sort-Object score -Descending | Select-Object -First 3)) {
        $code = & curl.exe -s -L -o $tmp -w '%{http_code}' ('https://coverartarchive.org/release/' + $c.id + '/front-500') 2>$null
        if ($code -eq '200' -and (Test-Path $tmp) -and (Get-Item $tmp).Length -gt 2000) {
            $label = if ($c.dis) { $c.title + ' (' + $c.dis + ')' } else { $c.title }
            Write-Log ('cover art: matched "' + $label + '" on musicbrainz for ' + $artist + ' - ' + $album)
            return $tmp
        }
        Start-Sleep -Milliseconds 600
    }
    Write-Log ('cover art: musicbrainz has no cover for ' + $artist + ' - ' + $album)
    return $null
}

function Get-VlcStatus {
    param([switch]$Force)
    $wait = if ($Force) { 0 } else { 400 }
    if (((Get-Date) - $script:lastVlcCheck).TotalMilliseconds -lt $wait) { return }
    $script:lastVlcCheck = Get-Date
    try {
        $s = Invoke-RestMethod -Uri ($script:vlcBase + 'requests/status.json') -Headers $script:vlcAuth -TimeoutSec 1
        $script:vlcState = [string]$s.state
        $meta = $s.information.category.meta
        $title = if ($meta.title) { [string]$meta.title }
                 elseif ($meta.filename) { [System.IO.Path]::GetFileNameWithoutExtension([string]$meta.filename) }
                 else { $null }
        $artist = if ($meta.artist) { [string]$meta.artist } else { $null }
        $script:vlcTitle = $title
        $script:vlcArtist = $artist
        $script:vlcAlbum = if ($meta.album) { [string]$meta.album } else { $null }
        $key = '' + $title + '|' + $artist
        if ($key -ne $script:vlcKey) {
            $script:vlcKey = $key
            $old = $script:coverImage
            $script:coverImage = $null
            if ($old) { try { $old.Dispose() } catch { } }
            $hasArt = Get-VlcArt
            # no embedded art: queue an online lookup for the slow tick, so the
            # animation never stalls on a network call
            if (-not $hasArt -and -not $script:artMiss.ContainsKey($key)) {
                $script:artPending = @{ artist = $artist; album = $script:vlcAlbum; key = $key }
            }
        }
    }
    catch {
        $script:vlcState = 'unreachable'
        $script:vlcTitle = $null
        $script:vlcArtist = $null
    }
}

# Spotify's playback status on its own, whatever player we are following
# nowplaying.exe reads the Windows media session. When nothing is playing at all
# it can sit there without answering, so the helper must never wait on it for
# ever: give it a deadline, take it down when it misses, and carry on as if there
# were no session. Without this the whole app froze at startup whenever the
# helper was started before the player (or after VLC and Spotify were both shut).
$script:npQuietUntil = [datetime]::MinValue
function Invoke-NowPlaying([string]$CoverPath) {
    if (-not (Test-Path $npExe)) { return $null }
    # Windows' media-session manager also stops answering for minutes at a time.
    # Once it has missed a deadline, leave it alone for a while instead of stalling
    # every caller: the loop asks for a track more than once a second, and a hung
    # read would make the hotkeys and the panel crawl.
    if ((Get-Date) -lt $script:npQuietUntil) { return $null }
    $out = Join-Path $env:TEMP 'spotify-dj-nowplaying.txt'
    $err = Join-Path $env:TEMP 'spotify-dj-nowplaying.err'
    try {
        $p = Start-Process -FilePath $npExe -ArgumentList ('"' + $CoverPath + '"') -PassThru -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err
        if (-not $p.WaitForExit(2000)) {
            try { $p.Kill() } catch { }
            $script:npQuietUntil = (Get-Date).AddMinutes(2)
            Write-Log 'nowplaying did not answer; following the audio session and the window title for two minutes'
            return $null
        }
        return (Get-Content -LiteralPath $out -TotalCount 1 -ErrorAction SilentlyContinue)
    }
    catch { return $null }
}

function Get-SpotifyStatus {
    if (Test-Path $npExe) {
        try {
            $line = Invoke-NowPlaying $script:coverPath
            if ($line) {
                $parts = ([string]$line).Split('|')
                if ($parts.Count -ge 5 -and $parts[3] -ne 'NoSession' -and $parts[3] -ne 'Error') { return $parts[3] }
            }
        }
        catch { }
    }
    # No answer from the media session, so ask the audio session instead: it is
    # local to this machine and never blocks, and playing or paused is all a caller
    # needs to know before sending a transport key. Without this, a media session
    # that would not answer left Ctrl+Alt+C (and play/pause) doing nothing at all.
    switch ([AudioPeek]::StateForProcess('spotify')) {
        1 { return 'playing' }
        0 { return 'paused' }
        2 { return 'paused' }
    }
    return $null
}

# The Windows media session with no app filter: whatever Windows calls current.
# A YouTube Music tab in Chrome or Edge publishes one, and so does Windows Media
# Player, so one read covers both.
function Get-SessionStatus {
    if (Test-Path $npExe) {
        try {
            $line = Invoke-NowPlaying $script:coverPath
            if ($line) {
                $parts = ([string]$line).Split('|')
                if ($parts.Count -ge 5 -and $parts[3] -ne 'NoSession' -and $parts[3] -ne 'Error') { return $parts[3] }
            }
        }
        catch { }
    }
    # the audio session answers at once and never blocks, so it is the fallback
    # when the media session is slow to reply
    if ($PlayerProcess) {
        switch ([AudioPeek]::StateForProcess([string]$PlayerProcess)) {
            1 { return 'playing' }
            0 { return 'paused' }
            2 { return 'paused' }
        }
    }
    return $null
}

function Get-PlayerState([string]$Kind) {
    if ($Kind -eq 'vlc') { Get-VlcStatus -Force; return $script:vlcState }
    if ($Kind -eq 'session') { return (Get-SessionStatus) }
    return (Get-SpotifyStatus)
}

# Silence a named player, and check that it took: a media key can land on a
# different app, so one retry is worth it before giving up.
function Pause-Player([string]$Kind) {
    $state = Get-PlayerState $Kind
    if (-not ($state -match '^(?i)playing$')) { return $false }

    Send-TransportTo $Kind playpause
    Start-Sleep -Milliseconds 250
    $after = Get-PlayerState $Kind
    if ($after -match '^(?i)playing$') {
        Send-TransportTo $Kind playpause
        Start-Sleep -Milliseconds 250
        $after = Get-PlayerState $Kind
    }

    if ($after -match '^(?i)playing$') {
        Write-Log ('could not pause ' + $Kind + ': still playing after two tries')
        return $false
    }
    Write-Log ('paused ' + $Kind)
    return $true
}

function Get-Track {
    if ($script:playerKind -eq 'vlc') {
        Get-VlcStatus
        if ($script:vlcTitle) {
            if ($script:vlcArtist) { return ($script:vlcArtist + ' - ' + $script:vlcTitle) }
            return $script:vlcTitle
        }
        return $null
    }
    if (Test-Path $npExe) {
        if (((Get-Date) - $script:lastMediaCheck).TotalSeconds -ge 3) {
            $script:lastMediaCheck = Get-Date
            try {
                $line = Invoke-NowPlaying $script:coverPath
                if ($line) {
                    $parts = ([string]$line).Split('|')
                    if ($parts.Count -ge 5 -and $parts[3] -ne 'NoSession' -and $parts[3] -ne 'Error') {
                        $script:mediaTitle = $parts[0]
                        $script:mediaArtist = $parts[1]
                        $script:mediaStatus = $parts[3]
                        $key = $parts[0] + '|' + $parts[1]
                        if ($parts[4] -eq 'saved' -and $key -ne $script:coverKey) {
                            try {
                                $bytes = [System.IO.File]::ReadAllBytes($script:coverPath)
                                $ms = New-Object System.IO.MemoryStream(, $bytes)
                                $old = $script:coverImage
                                $script:coverImage = [System.Drawing.Image]::FromStream($ms)
                                if ($old) { try { $old.Dispose() } catch { } }
                                $script:coverKey = $key
                            }
                            catch { }
                        }
                    }
                }
            }
            catch { }
        }
        if ($script:mediaTitle) {
            if ($script:mediaArtist) { return ($script:mediaArtist + ' - ' + $script:mediaTitle) }
            return $script:mediaTitle
        }
    }
    try {
        $p = Get-Process -Name $PlayerProcess -ErrorAction SilentlyContinue |
            Where-Object { $_.MainWindowTitle -and $_.MainWindowTitle.Trim() } | Select-Object -First 1
        if (-not $p) { return $null }
        $t = $p.MainWindowTitle.Trim()
        if ($t -match '^(Spotify|Spotify Free|Spotify Premium|Spotify - .*|Advertisement)$') { return $null }
        return $t
    }
    catch { return $null }
}

# transport aimed at one named player, whether or not we are following it
function Send-TransportTo([string]$Kind, [string]$Action) {
    if ($Kind -eq 'vlc') {
        $cmd = switch ($Action) { 'playpause' { 'pl_pause' } 'next' { 'pl_next' } 'previous' { 'pl_previous' } }
        try {
            Invoke-RestMethod -Uri ($script:vlcBase + 'requests/status.json?command=' + $cmd) -Headers $script:vlcAuth -TimeoutSec 2 | Out-Null
            Start-Sleep -Milliseconds 120
            Get-VlcStatus -Force
        }
        catch { Write-Log ('vlc: ' + $Action + ' failed - ' + $_.Exception.Message) }
    }
    else {
        # the process the keyboard is meant for: whichever -PlayerProcess names
        # while we follow Spotify, and Spotify itself when it is being silenced
        # from VLC mode
        # session mode has no fixed app, and an empty name makes the key global,
        # which Windows routes to whichever session is current
        $target = if ($script:playerKind -eq 'spotify' -or $script:playerKind -eq 'session') { [string]$PlayerProcess } else { 'spotify' }
        switch ($Action) {
            'playpause' { [MediaKeys]::PlayPause($target) }
            'next' { [MediaKeys]::Next($target) }
            'previous' { [MediaKeys]::Previous($target) }
        }
        [AudioPeek]::Nudge()
    }
}

# one place that knows how to press play/next/previous, whichever player is set
function Send-Transport {
    param([ValidateSet('playpause', 'next', 'previous')][string]$Action)
    Send-TransportTo $script:playerKind $Action
}

# Volume moves the player we follow, not Windows at large. VLC is turned through
# its own HTTP volume (the slider in VLC's window, which counts 256 as 100%);
# Spotify has no interface for its internal volume, so its slider in the Windows
# mixer is what changes instead. Neither touches the system volume any more.
$script:volumeStep = 5

function Change-Volume([int]$deltaPercent) {
    if ($script:playerKind -eq 'vlc') {
        $cur = -1
        try {
            $s = Invoke-RestMethod -Uri ($script:vlcBase + 'requests/status.json') -Headers $script:vlcAuth -TimeoutSec 1
            $cur = [int]$s.volume
        }
        catch { }
        if ($cur -lt 0) { Write-Log 'volume: could not read the vlc volume'; return }
        $next = $cur + [int][Math]::Round($deltaPercent * 2.56)
        if ($next -lt 0) { $next = 0 }
        if ($next -gt 512) { $next = 512 }
        try {
            Invoke-RestMethod -Uri ($script:vlcBase + 'requests/status.json?command=volume&val=' + $next) -Headers $script:vlcAuth -TimeoutSec 2 | Out-Null
            Write-Log ('volume: vlc ' + [int][Math]::Round($next / 2.56) + '%')
        }
        catch { Write-Log ('volume: vlc refused the change - ' + $_.Exception.Message) }
        return
    }

    if ($script:playerKind -eq 'session' -and -not $PlayerProcess) {
        Write-Log ('volume: nothing is pinned for the media session; add -PlayerProcess chrome (or wmplayer) to use the volume chords')
        return
    }

    $now = [AudioPeek]::AddAppVolume([string]$script:PlayerProcess, ($deltaPercent / 100.0))
    if ($now -lt 0) { Write-Log ('volume: no ' + $script:playerProcess + ' session to adjust; start the player first') }
    else { Write-Log ('volume: ' + $script:playerKind + ' ' + [int][Math]::Round($now * 100) + '%') }
}

if ($Status -or $TestControls) {
    $game = Get-Process -Name $GameProcess -ErrorAction SilentlyContinue | Select-Object -First 1
    $ps = if ($script:playerKind -eq 'session') {
        switch -regex (Get-SessionStatus) { '^(?i)playing$' { 1 } '^(?i)paused$' { 0 } '^(?i)stopped$' { 0 } default { -1 } }
    }
    else { [AudioPeek]::StateForProcess($PlayerProcess) }
    $track = Get-Track
    $label = @{ -1 = 'not found'; 0 = 'paused'; 1 = 'playing'; 2 = 'closing' }
    "game '$($script:gameNames)': " + $(if ($game) { 'running (pid ' + $game.Id + ')' } else { 'not running' })
    "player '$($(if ($PlayerProcess) { $PlayerProcess } else { 'the Windows media session' }))' via $($script:playerKind): " + $label[$ps]
    'track: ' + $(if ($track) { $track } else { '(none)' }) + $(if ($script:coverImage) { ' | cover art: yes (' + $script:coverImage.Width + 'x' + $script:coverImage.Height + ')' } else { ' | cover art: no' })
    if ($game) {
        $r = Get-GameWindow
        'game window: ' + $(if ($r) { 'left ' + $r[0] + ' top ' + $r[1] + ' right ' + $r[2] + ' bottom ' + $r[3] } else { 'no usable window found' })
    }
    else {
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        'no game window: the overlay would sit in the screen corner of a ' + $wa.Width + 'x' + $wa.Height + ' working area'
    }

    if ($TestControls) {
        # the session is what answers in session mode, and the audio session is all
        # there is for the other two
        $level = {
            if ($script:playerKind -eq 'session') {
                switch -regex ([string](Get-SessionStatus)) { '^(?i)playing$' { 1 } '^(?i)paused$' { 0 } '^(?i)stopped$' { 0 } default { -1 } }
            }
            else { [AudioPeek]::StateForProcess($PlayerProcess) }
        }
        'sending play/pause (1 of 2)...'
        Send-Transport playpause
        Start-Sleep -Milliseconds 1500
        '  state now: ' + $label[(& $level)]
        'sending play/pause (2 of 2, back to where it was)...'
        Send-Transport playpause
        Start-Sleep -Milliseconds 1500
        '  state now: ' + $label[(& $level)]
    }
    return
}

if ($Probe) {
    Write-Host ([AudioPeek]::Dump())
    Write-Host ("state of '" + $PlayerProcess + "': " + [AudioPeek]::StateForProcess($PlayerProcess))
    return
}

$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\SpotifyDjTray', [ref]$created)
if (-not $created) { Write-Log 'another copy is already running; exiting'; return }

$stateName = @{ -1 = 'not found'; 0 = 'paused'; 1 = 'playing'; 2 = 'closing' }

function Test-Game {
    $p = Get-Process -Name $GameProcess -ErrorAction SilentlyContinue | Where-Object { -not $_.HasExited } | Select-Object -First 1
    return $p
}

# ---- main loop ----
$owned = $false          # we are the ones who started the music for this session
$pausedByFocus = $false
$gameWasRunning = $false
$unfocusedSince = $null
$lastTick = Get-Date

if ($DryRun) {
    Write-Log ("dry run: watching for '" + $script:gameNames + "' for " + $DrySeconds + "s; player state is '" + $stateName[[AudioPeek]::StateForProcess($PlayerProcess)] + "'")
    $deadline = (Get-Date).AddSeconds($DrySeconds)
    while ((Get-Date) -lt $deadline) {
        $game = Test-Game
        $ps = [AudioPeek]::StateForProcess($PlayerProcess)
        if ($game -and -not $gameWasRunning) { Write-Log ('see game running (pid ' + $game.Id + '); player ' + $stateName[$ps]) }
        if (-not $game -and $gameWasRunning) { Write-Log 'game gone' }
        $gameWasRunning = [bool]$game
        Start-Sleep -Milliseconds 700
    }
    Write-Log 'dry run finished; nothing was sent to the player'
    return
}

$icon = New-Object System.Windows.Forms.NotifyIcon
$icon.Icon = [System.Drawing.SystemIcons]::Application
$icon.Text = 'VI Music Overlay'
$icon.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miToggle = $menu.Items.Add('Play / pause the player')
$miNext = $menu.Items.Add('Next track')
[void]$menu.Items.Add('-')
$miFocus = $menu.Items.Add('Pause when the game loses focus')
$miFocus.CheckOnClick = $true
$miFocus.Checked = [bool]$PauseOnUnfocus
$miLog = $menu.Items.Add('Open log')
$miOverlay = $menu.Items.Add('Show the track in the game')
$miOverlay.CheckOnClick = $true
$miOverlay.Checked = $true
$miKeys = $menu.Items.Add('Chords: hold [ and ] then Left/Right/Down, H overlay, T clear panel, C player, S start, U/D volume; add \ and an arrow to move the panel')
$miKeys.Enabled = $false
$miPad = $menu.Items.Add('Pad: hold RB with D-pad Right / Left / Down')
$miPad.Enabled = $false
[void]$menu.Items.Add('-')
$miExit = $menu.Items.Add('Exit')
$icon.ContextMenuStrip = $menu

# ---- in-game overlay: a click-through window in the top right ----

$overlay = New-Object System.Windows.Forms.Form
$overlay.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$overlay.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
$overlay.ShowInTaskbar = $false
$overlay.TopMost = $true
$overlay.BackColor = [System.Drawing.Color]::FromArgb(16, 16, 18)
$overlay.Opacity = 0.88
$lbl = New-Object NeonText
$lbl.MaxTextWidth = 700
$lbl.Location = New-Object System.Drawing.Point(14, 9)
$overlay.Controls.Add($lbl)
$pic = New-Object System.Windows.Forms.PictureBox
$pic.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$pic.Size = New-Object System.Drawing.Size(64, 64)
$pic.Location = New-Object System.Drawing.Point(10, 10)
$pic.BackColor = [System.Drawing.Color]::FromArgb(16, 16, 18)
$pic.Visible = $false
$overlay.Controls.Add($pic)
$speaker = New-Object NeonSpeaker
$speaker.Location = New-Object System.Drawing.Point(10, 8)
$overlay.Controls.Add($speaker)
$null = $overlay.Handle
[WinRect]::ClickThrough($overlay.Handle)
$script:overlayShown = $false
$script:lastAnim = [datetime]::MinValue
$script:isPlaying = $false

# The panel's backing rectangle can be keyed out, leaving just the neon sign, the
# track and the art floating over the game. Keying uses the very colour the panel
# and its controls are filled with, so every flat pixel goes away and only the
# anti-aliased neon is left. The form is kept fully opaque while keyed: the colour
# key and the window's alpha are separate mechanisms and are easier to trust one
# at a time.
# The panel starts keyed out: just the neon sign, the track and the art over the
# game, with no dark rectangle behind them. Ctrl+Alt+T brings the backing back.
$script:panelClear = $true
function Set-PanelClear {
    param([bool]$On)

    $script:panelClear = $On
    if ($On) {
        $overlay.Opacity = 1.0
        $overlay.TransparencyKey = [System.Drawing.Color]::FromArgb(16, 16, 18)
    }
    else {
        $overlay.TransparencyKey = [System.Drawing.Color]::Empty
        $overlay.Opacity = 0.88
    }
    # WinForms rewrites the layered styles when the key changes; put the
    # click-through flags back so the panel never starts eating mouse input
    [WinRect]::ClickThrough($overlay.Handle)
    if ($overlay.Visible) { $overlay.Invalidate($true) }
    Write-Log ('panel: background ' + $(if ($On) { 'transparent' } else { 'black' }))
}

# apply the starting state through the same path the hotkey uses, so the colour
# key, the window alpha and the click-through flags are set exactly as they would
# be after a toggle
Set-PanelClear $true

# Save the chosen spot beside the cover-art cache, not in the repo: it is this
# machine's taste, not part of the program. One row per game, keyed by process
# name, plus 'default' for the time no game is running.
function Save-OverlayPosition {
    try {
        if (-not (Test-Path -LiteralPath $script:posDir)) { New-Item -ItemType Directory -Force -Path $script:posDir | Out-Null }
        $script:positions[$script:posKey] = @($script:overlayRight, $script:overlayTop)
        $lines = @()
        foreach ($key in ($script:positions.Keys | Sort-Object)) {
            $lines += $key + '=' + $script:positions[$key][0] + ',' + $script:positions[$key][1]
        }
        Set-Content -LiteralPath $script:posPath -Value $lines -Encoding ASCII
    }
    catch { }
}

# Switch the panel to the spot saved for one game (its process name, lower case),
# falling back to the default spot and then to the switches when it has none yet.
function Use-OverlayPosition([string]$Key) {
    $script:posKey = $Key
    $spot = $script:positions[$Key]
    if ($spot) { $known = $true } else { $known = $false; $spot = $script:positions['default'] }
    $script:overlayRight = if ($spot) { $spot[0] } else { $OverlayRight }
    $script:overlayTop = if ($spot) { $spot[1] } else { $OverlayTop }
    Write-Log ('panel: spot for ' + $Key + ' is ' + $script:overlayRight + ' px in from the right edge, ' + $script:overlayTop + ' px down' + $(if ($known) { '' } else { ' (nothing saved for it yet)' }))
}

# The panel is measured from the game window's right edge, so 'right' moving up
# takes it further left. A game window that is not there falls back to the
# screen's corner with the same numbers.
function Move-Overlay([int]$right, [int]$top) {
    $script:overlayRight += $right
    $script:overlayTop += $top
    Save-OverlayPosition
    Write-Log ('panel: ' + $script:posKey + ' ' + $script:overlayRight + ' px in from the right edge, ' + $script:overlayTop + ' px down')
}

function Update-Overlay {
    param([bool]$GameRunning, [int]$PlayerState, [string]$Track)

    $preview = $script:previewUntil -and ((Get-Date) -lt $script:previewUntil)
    if ($preview) {
        if ($Track) { $line1 = $Track } else { $line1 = 'Daft Punk - One More Time' }
    }
    elseif ($miOverlay.Checked -and $GameRunning) {
        if ($Track) { $line1 = $Track } else { $line1 = 'Spotify' }
    }
    else {
        if ($overlay.Visible) { $overlay.Visible = $false; $script:overlayShown = $false }
        return
    }

    # neon speaker on the left, text in the middle, cover art on the right
    $art = $script:coverImage
    if ($art) { $pic.Image = $art; $pic.Visible = $true } else { $pic.Visible = $false }

    $textX = 92
    $lbl.Track = $line1
    $size = $lbl.Measure()
    $lbl.Size = $size

    # The sign and the cover art are both as tall as the panel, so they run from the
    # top edge to the bottom edge of the black rectangle rather than floating inside
    # it: the art is a square of the panel's height, and NeonSpeaker scales its 72 px
    # canvas up to the same size. The text keeps that height and sits centred in it.
    $height = [Math]::Max(($size.Height + 24), 80)
    $lbl.Location = New-Object System.Drawing.Point($textX, [Math]::Max([int](($height - $size.Height) / 2), 0))
    $artW = if ($art) { 12 + $height } else { 12 }
    $overlay.ClientSize = New-Object System.Drawing.Size(($textX + $size.Width + $artW), $height)
    $speaker.Size = New-Object System.Drawing.Size($height, $height)
    $speaker.Location = New-Object System.Drawing.Point(0, 0)
    if ($art) {
        $pic.Size = New-Object System.Drawing.Size($height, $height)
        $pic.Location = New-Object System.Drawing.Point(($textX + $size.Width + 12), 0)
    }
    $rect = Get-GameWindow
    if ($rect) {
        $x = $rect[2] - $overlay.Width - $script:overlayRight
        $y = $rect[1] + $script:overlayTop
    }
    else {
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $x = $wa.Right - $overlay.Width - $script:overlayRight
        $y = $wa.Top + $script:overlayTop
    }
    $overlay.Location = New-Object System.Drawing.Point($x, $y)
    if (-not $overlay.Visible) { $overlay.Show() }
    if (-not $script:overlayShown) {
        $script:overlayShown = $true
        $where = if ($preview) { ' (preview, no game window found)' } else { '' }
        Write-Log ('overlay shown at ' + $x + ',' + $y + ' size ' + $overlay.Width + 'x' + $overlay.Height + $where)
    }
}

$miToggle.Add_Click({ Send-Transport playpause; Write-Log 'menu: play/pause sent' })
$miNext.Add_Click({ Send-Transport next; Write-Log 'menu: next track sent' })
$miLog.Add_Click({ try { Start-Process notepad.exe $script:LogPath } catch { } })
$running = $true
# the handler runs in its own child scope, so a plain assignment here would only set a
# local copy and the loop below would never see it: the flag has to be script-scoped
$miExit.Add_Click({ $script:running = $false })

# ---- global chords ----
# Ctrl and Alt are left alone here: games use them already, and a registered
# Ctrl+Alt+key is taken from them even where it is wanted. The modifiers are the
# bracket keys held down instead, with the backslash added for the panel moves.
if (-not [KeyChords]::Install()) { Write-Log 'chords: the keyboard hook could not be installed; the bracket chords will not work' }
function Invoke-Chord([int]$Id) {
    switch ($Id) {
        1 { Send-Transport playpause; Write-Log 'chord: play/pause' }
        2 { Send-Transport next; Write-Log 'chord: next track' }
        3 { Send-Transport previous; Write-Log 'chord: previous track' }
        4 {
            $miOverlay.Checked = -not $miOverlay.Checked
            Write-Log ('chord: overlay ' + $(if ($miOverlay.Checked) { 'on' } else { 'off' }))
        }
        5 {
            # spotify -> vlc -> session -> spotify
            $next = switch ($script:playerKind) { 'spotify' { 'vlc' } 'vlc' { 'session' } default { 'spotify' } }
            Set-Player $next
            Write-Log ('chord: now following ' + $script:playerKind)
        }
        6 { Start-Player }
        7 { Change-Volume $script:volumeStep; Write-Log 'chord: volume up' }
        8 { Change-Volume (-$script:volumeStep); Write-Log 'chord: volume down' }
        9 { Set-PanelClear (-not $script:panelClear) }
        10 { Move-Overlay $script:overlayStep 0 }
        11 { Move-Overlay (-$script:overlayStep) 0 }
        12 { Move-Overlay 0 (-$script:overlayStep) }
        13 { Move-Overlay 0 $script:overlayStep }
    }
    # we just changed the transport, so re-read the state right away
    [AudioPeek]::Nudge()
}

# the player has to exist before a game can ask it to play, so a missing one is
# fetched now rather than in the middle of a session
if (-not $NoAutoInstall) { [void](Install-Prerequisite $script:playerKind) }
elseif (-not (Test-PlayerInstalled $script:playerKind)) { Write-Log ('install: ' + $script:playerKind + ' is not on this machine and -NoAutoInstall was given') }

Write-Log ("started; watching for '" + $script:gameNames + "', player '" + $(if ($PlayerProcess) { $PlayerProcess } else { 'the Windows media session' }) + "' via " + $script:playerKind + "; focus pause " + $(if ($PauseOnUnfocus) { 'on' } else { 'off' }) + "; chords " + $(if ([KeyChords]::Installed) { 'installed' } else { 'unavailable' }) + '; gamepad ' + $(if ([Gamepad]::Connected()) { 'connected' } else { 'not connected' }))

# only one player should be making noise, so silence whichever one we are not
# following (a switch between launches would otherwise leave both playing)
[void](Pause-Player $(if ($script:playerKind -eq 'vlc') { 'spotify' } else { 'vlc' }))

while ($script:running) {
    [System.Windows.Forms.Application]::DoEvents()

    # chords the keyboard hook collected since the last pass
    $chord = [KeyChords]::Next()
    while ($chord -ne 0) {
        Invoke-Chord $chord
        $chord = [KeyChords]::Next()
    }

    # animate the speaker while the panel is on screen (~16 frames a second)
    if ($overlay.Visible -and ((Get-Date) - $script:lastAnim).TotalMilliseconds -ge 62) {
        $script:lastAnim = Get-Date
        # VLC answers over HTTP in a few milliseconds; Spotify's session state comes
        # from the background watcher. Either way only playing moves the sign.
        if ($script:playerKind -eq 'vlc') {
            Get-VlcStatus
            $script:isPlaying = ($script:vlcState -eq 'playing')
        }
        # either the audio session is active or the media session says Playing:
        # the session names the wrong app for a moment after a player switch
        else { $script:isPlaying = ([AudioPeek]::Watched -eq 1) -or ($script:mediaStatus -ieq 'Playing') }
        if ($script:isPlaying) { $speaker.Advance() }
    }

    # the pad is read fast so a short button press is not missed
    $pad = [Gamepad]::Poll()
    if ($pad -eq 1) { Send-Transport previous; Write-Log 'gamepad: previous track' }
    elseif ($pad -eq 2) { Send-Transport next; Write-Log 'gamepad: next track' }
    elseif ($pad -eq 3) { Send-Transport playpause; Write-Log 'gamepad: play/pause' }
    if ($pad -ge 1) { [AudioPeek]::Nudge() }   # react within a frame

    if (((Get-Date) - $lastTick).TotalMilliseconds -ge 700) {
        $lastTick = Get-Date
        $game = Test-Game
        if ($script:playerKind -eq 'vlc') {
            Get-VlcStatus
            $ps = switch ($script:vlcState) { 'playing' { 1 } 'paused' { 0 } 'stopped' { 0 } default { -1 } }
        }
        elseif ($script:playerKind -eq 'session') {
            # the media session is read on the Get-Track tick, not here: spawning
            # nowplaying.exe every 700 ms would stall the loop
            $ps = switch -regex ([string]$script:mediaStatus) { '^(?i)playing$' { 1 } '^(?i)paused$' { 0 } '^(?i)stopped$' { 0 } default { -1 } }
        }
        else { $ps = [AudioPeek]::Watched }

        # an album with no embedded art: look a cover up once, off the animation path
        if ($script:artPending) {
            $pending = $script:artPending
            $script:artPending = $null
            if (-not (Get-OnlineArt $pending.artist $pending.album)) { $script:artMiss[$pending.key] = $true }
        }

        # session start
        if ($game -and -not $gameWasRunning) {
            # each game keeps the spot it was last left in, so a HUD in one corner
            # of one game does not follow the panel into the next one
            Use-OverlayPosition $game.ProcessName.ToLowerInvariant()
            if ($ps -eq 1) {
                $owned = $false
                Write-Log 'game started; the player was already playing, leaving it alone'
            }
            elseif ($ps -ge 0) {
                Send-Transport playpause
                $owned = $true
                Write-Log 'game started; asked the player to resume'
            }
            elseif ($script:playerKind -eq 'spotify') {
                Write-Log ('game started; ' + $PlayerProcess + ' was not running, so it was started')
                $owned = Start-PlayerApp
                if (-not $owned) { Write-Log ('game started, but ' + $PlayerProcess + ' did not come up: start the player before or during the game') }
            }
            else {
                $owned = $false
                Write-Log ('game started, but no audio session for ' + $PlayerProcess + ' exists yet: start the player before or during the game')
            }
        }

        # session end: the game is gone, so the music goes with it — it does not
        # matter whether we were the ones who started it. Pausing rather than
        # stopping keeps the track where it was for the next session.
        if (-not $game -and $gameWasRunning) {
            [void](Pause-Player $script:playerKind)
            if ($ps -eq 1) { Write-Log ('game exited; asked ' + $script:playerKind + ' to pause') }
            else { Write-Log 'game exited; the player was not playing, nothing sent' }
            $owned = $false
            $pausedByFocus = $false
            $unfocusedSince = $null
            Use-OverlayPosition 'default'
        }

        # focus pause
        if ($miFocus.Checked -and $game -and $owned) {
            if (-not (Test-GameForeground)) {
                if ($null -eq $unfocusedSince) { $unfocusedSince = Get-Date }
                elseif (((Get-Date) - $unfocusedSince).TotalSeconds -ge 2 -and -not $pausedByFocus -and $ps -eq 1) {
                    Send-Transport playpause; $pausedByFocus = $true
                    Write-Log 'game lost focus; asked the player to pause'
                }
            }
            else {
                $unfocusedSince = $null
                if ($pausedByFocus) {
                    if ($ps -ne 1) { Send-Transport playpause }
                    $pausedByFocus = $false
                    Write-Log 'game focused again; player resumed'
                }
            }
        }

        $tip = 'VI Music Overlay - game ' + $(if ($game) { 'running' } else { 'not running' }) + ', player ' + $stateName[$ps]
        if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }
        $icon.Text = $tip
        Update-Overlay -GameRunning ([bool]$game) -PlayerState $ps -Track (Get-Track)
        if ($script:previewUntil -and (Get-Date) -gt $script:previewUntil) { $script:running = $false }
        $gameWasRunning = [bool]$game
    }

    Start-Sleep -Milliseconds 40
}

[KeyChords]::Remove()
$icon.Visible = $false
$icon.Dispose()

try { $overlay.Close(); $overlay.Dispose() } catch { }
Write-Log 'exit'
$mutex.ReleaseMutex()
$mutex.Dispose()
