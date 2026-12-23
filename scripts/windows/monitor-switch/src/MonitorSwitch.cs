// monitor-switch: moves the LG OLED between this PC (DisplayPort) and the Mac (HDMI 1)
// when the USB switch moves the Glove80 / its small USB hub.
//
//   monitor-switch.exe            watch USB (started at login); on shutdown (not restart) send the OLED to the Mac
//   monitor-switch.exe boot       at power-up (boot task, before login): OLED to this PC if the USB switch is here
//   monitor-switch.exe status     show OLED input reading and whether the trigger is present
//   monitor-switch.exe windows    switch the OLED to this PC now
//   monitor-switch.exe mac        switch the OLED to the Mac now
//
// The portrait LG ULTRAGEAR (27GN800) is left alone: it ignores input commands over DDC/CI
// (tested: 0xF4 and 0x60, source 0x50 and 0x51, over HDMI and DisplayPort).
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

static class App
{
    // ---- configuration ----
    const string OledEdid = "GSM5CEA";          // LG ULTRAGEAR+ (EDID manufacturer + product code)
    const ushort ToWindows = 0xD0, ToMac = 0x90; // LG VCP 0xF4 values: DisplayPort, HDMI 1
    const int ReadsWindows = 7, ReadsMac = 6;     // what VCP 0xF4 reads back on each input
    // "At this PC" while ANY of these is present, so one unplugged or frozen device can't trigger a switch.
    static readonly string[] Triggers = { @"USB\VID_16C0&PID_27DB\", @"USB\VID_1A40&PID_0101\" }; // Glove80, small hub
    const int StartupGraceSec = 30, ResumeGraceSec = 20, SettleMs = 1500, WakeCheckMs = 3000, WakeWatchSec = 60;

    static readonly string Dir = AppDomain.CurrentDomain.BaseDirectory;
    static readonly string LogPath = Path.Combine(Dir, "log.txt");
    static readonly string MaskPath = Path.Combine(Dir, "oled-output.txt");
    static readonly object logLock = new object();

    public static void Log(string s)
    {
        string line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " " + s;
        Console.WriteLine(line);
        lock (logLock)
        {
            try
            {
                FileInfo f = new FileInfo(LogPath);
                if (f.Exists && f.Length > 1000000) File.Delete(LogPath);
                File.AppendAllText(LogPath, line + Environment.NewLine);
            }
            catch { }
        }
    }

    // ---- USB presence ----
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern IntPtr SetupDiGetClassDevs(IntPtr guid, string enumerator, IntPtr hwnd, int flags);
    [DllImport("setupapi.dll")] static extern bool SetupDiEnumDeviceInfo(IntPtr set, int index, ref SP_DEVINFO_DATA data);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern bool SetupDiGetDeviceInstanceId(IntPtr set, ref SP_DEVINFO_DATA data, StringBuilder id, int size, out int req);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
    [StructLayout(LayoutKind.Sequential)] struct SP_DEVINFO_DATA { public int cbSize; public Guid ClassGuid; public int DevInst; public IntPtr Reserved; }

    public static bool TriggerPresent()
    {
        IntPtr set = SetupDiGetClassDevs(IntPtr.Zero, "USB", IntPtr.Zero, 0x2 | 0x4); // PRESENT | ALLCLASSES
        if (set == new IntPtr(-1)) return true; // can't tell: assume nothing changed
        try
        {
            SP_DEVINFO_DATA d = new SP_DEVINFO_DATA(); d.cbSize = Marshal.SizeOf(d);
            StringBuilder sb = new StringBuilder(512); int req;
            for (int i = 0; SetupDiEnumDeviceInfo(set, i, ref d); i++)
            {
                if (!SetupDiGetDeviceInstanceId(set, ref d, sb, sb.Capacity, out req)) continue;
                string id = sb.ToString().ToUpperInvariant();
                foreach (string t in Triggers) if (id.StartsWith(t)) return true;
            }
            return false;
        }
        finally { SetupDiDestroyDeviceInfoList(set); }
    }

    // ---- OLED ----
    static Output oled;
    static Output FindOled()
    {
        if (oled != null && Ddc.GetVcp(oled, 0xF4) >= 0) return oled;
        Nv.Init();
        for (int t = 0; t < 5; t++)
        {
            foreach (Output o in Ddc.Outputs())
                if (o.Product == OledEdid)
                {
                    oled = o;
                    try { File.WriteAllText(MaskPath, o.Mask.ToString("X8")); } catch { }
                    return o;
                }
            Thread.Sleep(400);
        }
        // EDID can be unreadable while the monitor changes input: fall back to the output it was last found on.
        try
        {
            Output o = new Output(); o.Gpu = Nv.Gpus[0]; o.Mask = Convert.ToUInt32(File.ReadAllText(MaskPath).Trim(), 16);
            if (Ddc.GetVcp(o, 0xF4) >= 0) { oled = o; return o; }
        }
        catch { }
        return null;
    }

    public static int Reading() { Output o = FindOled(); return o == null ? -1 : Ddc.GetVcp(o, 0xF4); }

    // Switch the OLED; stillWanted() returning false cancels (the switch was clicked again).
    public static bool SwitchOled(bool toMac, Func<bool> stillWanted) { return SwitchOled(toMac, stillWanted, 8, 2000); }

    public static bool SwitchOled(bool toMac, Func<bool> stillWanted, int tries, int waitMs)
    {
        string name = toMac ? "Mac (HDMI 1)" : "Windows (DisplayPort)";
        ushort send = toMac ? ToMac : ToWindows; int want = toMac ? ReadsMac : ReadsWindows;
        for (int i = 1; i <= tries; i++)
        {
            if (!stillWanted()) { Log("OLED: cancelled"); return false; }
            Output o = FindOled();
            if (o == null) { Log("OLED: not found, try " + i); Thread.Sleep(1000); continue; }
            int c = Ddc.GetVcp(o, 0xF4);
            if (c == want) { Log("OLED: on " + name); return true; }
            Ddc.SetVcp(o, 0x50, 0xF4, send);
            Thread.Sleep(waitMs);
            int n = Ddc.GetVcp(o, 0xF4);
            if (n == want) { Log("OLED: switched to " + name + " (reading " + c + " -> " + n + ", try " + i + ")"); return true; }
        }
        Log("OLED: could not confirm " + name);
        return false;
    }

    // ---- shutdown and power-up ----

    // Windows logs event 1074 ("power off" / "restart") when a shutdown starts, before apps are told.
    static bool IsRestart()
    {
        try
        {
            string q = "*[System[EventID=1074 and TimeCreated[timediff(@SystemTime) <= 600000]]]";
            using (System.Diagnostics.Eventing.Reader.EventLogReader r = new System.Diagnostics.Eventing.Reader.EventLogReader(
                new System.Diagnostics.Eventing.Reader.EventLogQuery("System", System.Diagnostics.Eventing.Reader.PathType.LogName, q) { ReverseDirection = true }))
            using (System.Diagnostics.Eventing.Reader.EventRecord e = r.ReadEvent())
            {
                if (e == null || e.Properties.Count < 5) return false;
                return string.Equals(e.Properties[4].Value as string, "restart", StringComparison.OrdinalIgnoreCase);
            }
        }
        catch { return false; }
    }

    // Boot task (runs as SYSTEM before login): take the OLED only if the USB switch is at this PC.
    static int Boot()
    {
        Log("boot: power-up check");
        // USB devices and the display driver come up a little after the task starts: wait for them.
        bool here = false;
        for (int i = 0; i < 30 && !(here = TriggerPresent()); i++) Thread.Sleep(1000);
        if (!here) { Log("boot: Glove80/hub not at this PC; leaving the OLED alone"); return 0; }
        for (int i = 0; i < 60; i++)
        {
            try { if (FindOled() != null) break; } catch { }
            Thread.Sleep(1000);
        }
        return SwitchOled(false, delegate { return true; }) ? 0 : 1;
    }

    // ---- watcher ----
    class Watcher : NativeWindow
    {
        const int WM_DEVICECHANGE = 0x219, DBT_DEVNODES_CHANGED = 7, DBT_DEVICEARRIVAL = 0x8000, DBT_DEVICEREMOVECOMPLETE = 0x8004;
        const int WM_POWERBROADCAST = 0x218, PBT_APMSUSPEND = 4, PBT_APMRESUMESUSPEND = 7, PBT_APMRESUMEAUTOMATIC = 0x12;
        const int WM_QUERYENDSESSION = 0x11, WM_ENDSESSION = 0x16;
        const long ENDSESSION_LOGOFF = 0x80000000;

        bool state;
        DateTime quietUntil;
        int gen;
        readonly object genLock = new object();
        readonly System.Windows.Forms.Timer settle = new System.Windows.Forms.Timer();
        readonly System.Windows.Forms.Timer poll = new System.Windows.Forms.Timer();
        readonly System.Windows.Forms.Timer wake = new System.Windows.Forms.Timer();
        int wakeChecks;
        bool pollNoticed;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct DEV_BROADCAST_DEVICEINTERFACE
        {
            public int dbcc_size; public int dbcc_devicetype; public int dbcc_reserved; public Guid dbcc_classguid;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 255)] public string dbcc_name;
        }
        [DllImport("user32.dll", SetLastError = true)] static extern IntPtr RegisterDeviceNotification(IntPtr h, ref DEV_BROADCAST_DEVICEINTERFACE f, int flags);

        public Watcher()
        {
            CreateHandle(new CreateParams()); // hidden top-level window: gets device and power broadcasts
            state = TriggerPresent();
            quietUntil = DateTime.Now.AddSeconds(StartupGraceSec);
            settle.Interval = SettleMs;
            settle.Tick += delegate { settle.Stop(); Check(); };
            // Ask for USB arrival/removal notifications explicitly (broadcasts alone are not always delivered).
            DEV_BROADCAST_DEVICEINTERFACE f = new DEV_BROADCAST_DEVICEINTERFACE();
            f.dbcc_size = Marshal.SizeOf(f); f.dbcc_devicetype = 5; // DBT_DEVTYP_DEVICEINTERFACE
            f.dbcc_classguid = new Guid("A5DCBF10-6530-11D2-901F-00C04FB951ED"); // GUID_DEVINTERFACE_USB_DEVICE
            if (RegisterDeviceNotification(Handle, ref f, 0) == IntPtr.Zero) Log("RegisterDeviceNotification failed: " + Marshal.GetLastWin32Error());
            // Backup: look once a second, in case a notification is missed.
            poll.Interval = 1000;
            poll.Tick += delegate
            {
                if (settle.Enabled) return;
                bool p = TriggerPresent();
                if (p != state) { if (!pollNoticed) Log("poll noticed trigger " + (p ? "present" : "absent")); pollNoticed = true; settle.Start(); }
                else pollNoticed = false;
            };
            poll.Start();
            // After wake: a USB click can't wake this PC, so the click may have happened during sleep, or the
            // OLED may have wandered to the Mac while there was no picture. If the Glove80/hub is here, take it.
            wake.Interval = WakeCheckMs;
            wake.Tick += delegate
            {
                bool here = TriggerPresent();
                if (!here && ++wakeChecks < WakeWatchSec) { wake.Interval = 1000; return; } // USB can take ~15 s to come back after wake
                wake.Stop(); wake.Interval = WakeCheckMs; wakeChecks = 0;
                if (!here) { Log("after wake: Glove80/hub not at this PC within " + WakeWatchSec + "s; leaving the OLED alone"); return; }
                Log("after wake: Glove80/hub at this PC -> OLED to Windows");
                int g; lock (genLock) { g = ++gen; }
                ThreadPool.QueueUserWorkItem(delegate { lock (this) { SwitchOled(false, delegate { lock (genLock) { return g == gen; } }); } });
            };
            Log("started; trigger " + (state ? "present (at this PC)" : "absent (at the Mac)") + "; ignoring changes for " + StartupGraceSec + "s");
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_DEVICECHANGE)
            {
                int e = m.WParam.ToInt32();
                if (e == DBT_DEVICEARRIVAL || e == DBT_DEVICEREMOVECOMPLETE) Log("USB device " + (e == DBT_DEVICEARRIVAL ? "arrived" : "removed"));
                if (e == DBT_DEVNODES_CHANGED || e == DBT_DEVICEARRIVAL || e == DBT_DEVICEREMOVECOMPLETE) { settle.Stop(); settle.Start(); }
            }
            else if (m.Msg == WM_QUERYENDSESSION)
            {
                quietUntil = DateTime.MaxValue; // devices disappearing during shutdown are not a click
                m.Result = new IntPtr(1);
                return;
            }
            else if (m.Msg == WM_ENDSESSION)
            {
                if (m.WParam != IntPtr.Zero && (m.LParam.ToInt64() & ENDSESSION_LOGOFF) == 0)
                {
                    if (IsRestart()) Log("restarting: leaving the OLED alone");
                    else
                    {
                        Log("shutting down -> OLED to Mac");
                        try { SwitchOled(true, delegate { return true; }, 2, 1200); } catch (Exception e) { Log("shutdown switch failed: " + e.Message); }
                    }
                }
                else if (m.WParam == IntPtr.Zero) quietUntil = DateTime.Now.AddSeconds(ResumeGraceSec); // shutdown cancelled
                m.Result = IntPtr.Zero;
                return;
            }
            else if (m.Msg == WM_POWERBROADCAST)
            {
                int e = m.WParam.ToInt32();
                if (e == PBT_APMSUSPEND) { quietUntil = DateTime.MaxValue; wake.Stop(); Log("going to sleep"); }
                else if (e == PBT_APMRESUMEAUTOMATIC || e == PBT_APMRESUMESUSPEND)
                {
                    quietUntil = DateTime.Now.AddSeconds(ResumeGraceSec);
                    Log("woke up; ignoring USB changes for " + ResumeGraceSec + "s");
                    settle.Stop(); settle.Start();
                    wake.Stop(); wake.Interval = WakeCheckMs; wakeChecks = 0; wake.Start(); // both resume messages can arrive: check once
                }
            }
            base.WndProc(ref m);
        }

        void Check()
        {
            bool now = TriggerPresent();
            if (DateTime.Now < quietUntil)
            {
                // Boot, sleep, wake: follow the USB state silently, never switch.
                if (now != state) Log("trigger " + (now ? "appeared" : "disappeared") + " during startup/wake: not switching");
                state = now;
                if (quietUntil != DateTime.MaxValue) { settle.Stop(); settle.Interval = Math.Max(500, (int)(quietUntil - DateTime.Now).TotalMilliseconds + 500); settle.Start(); }
                return;
            }
            settle.Interval = SettleMs;
            if (now == state) { Log("USB changed; trigger still " + (now ? "present" : "absent") + ": nothing to do"); return; }
            state = now;
            int g; lock (genLock) { g = ++gen; }
            Log("USB switch clicked: devices " + (now ? "arrived" : "left") + " -> OLED to " + (now ? "Windows" : "Mac"));
            bool toMac = !now;
            ThreadPool.QueueUserWorkItem(delegate
            {
                lock (this) // one switch at a time; a newer click cancels an older one
                {
                    SwitchOled(toMac, delegate { lock (genLock) { return g == gen; } });
                }
            });
        }
    }

    static Watcher watcher; // keeps the hidden window alive
    [DllImport("kernel32.dll")] static extern bool AttachConsole(int pid);

    [STAThread]
    static int Main(string[] args)
    {
        if (args.Length > 0)
        {
            AttachConsole(-1); Console.WriteLine();
            try
            {
                switch (args[0].ToLowerInvariant())
                {
                    case "status":
                        Console.WriteLine("OLED input reading: " + Reading() + "  (" + ReadsWindows + " = Windows/DisplayPort, " + ReadsMac + " = Mac/HDMI 1, -1 = unreachable)");
                        Console.WriteLine("Glove80/hub present: " + TriggerPresent());
                        return 0;
                    case "windows": return SwitchOled(false, delegate { return true; }) ? 0 : 1;
                    case "mac": return SwitchOled(true, delegate { return true; }) ? 0 : 1;
                    case "boot": return Boot();
                    case "shutdown-type": Console.WriteLine("latest shutdown in the last 10 min was a restart: " + IsRestart()); return 0;
                    default: Console.WriteLine("use: monitor-switch [status | windows | mac | boot]"); return 2;
                }
            }
            catch (Exception e) { Console.WriteLine("error: " + e.Message); return 1; }
        }

        bool created;
        using (Mutex single = new Mutex(true, @"Local\monitor-switch", out created))
        {
            if (!created) return 0; // already running
            try { watcher = new Watcher(); Application.Run(); }
            catch (Exception e) { Log("crashed: " + e); return 1; }
        }
        return 0;
    }
}
