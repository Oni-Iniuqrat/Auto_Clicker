// ============================================================================
// AutoClicker Secure Portable v3.0 - Motor nativo (Windows)
// Archivo: App/Modules/Engine.cs
//
// Compilado en tiempo de ejecucion por Add-Type (Windows PowerShell 5.1).
// IMPORTANTE: mantener compatibilidad con C# 5 (compilador CodeDom de
// .NET Framework 4.x): sin interpolacion $"", sin ?., sin "=>" en miembros,
// sin nameof, sin "out var".
//
// Contenido:
//   1. Estructuras Win32 (POINT, RECT, INPUT...)
//   2. Native        - P/Invoke (user32, shcore, winmm)
//   3. Dpi           - Conciencia DPI por monitor
//   4. MonitorInfo / VirtualDesktop - Escritorio virtual y multimonitor
//   5. Mouse / Keyboard - Operaciones basicas
//   6. ClickPoint / EnginePlan - Modelo de ejecucion
//   7. ClickEngine   - Motor asincrono con Stopwatch
// ============================================================================

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace ACv3
{
    // ------------------------------------------------------------------------
    // 1. ESTRUCTURAS WIN32
    // ------------------------------------------------------------------------

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT
    {
        public int X;
        public int Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    internal struct MONITORINFOEX
    {
        public int cbSize;
        public RECT rcMonitor;
        public RECT rcWork;
        public uint dwFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szDevice;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct MOUSEINPUT
    {
        public int dx;
        public int dy;
        public uint mouseData;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    // MOUSEINPUT es el miembro mas grande de la union INPUT, por lo que
    // basta para obtener el tamano correcto en x86 (28) y x64 (40).
    [StructLayout(LayoutKind.Sequential)]
    internal struct INPUT
    {
        public uint type;
        public MOUSEINPUT mi;
    }

    internal delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdc, ref RECT rect, IntPtr data);

    // ------------------------------------------------------------------------
    // 2. P/INVOKE
    // ------------------------------------------------------------------------

    public static class Native
    {
        public const int SM_XVIRTUALSCREEN = 76;
        public const int SM_YVIRTUALSCREEN = 77;
        public const int SM_CXVIRTUALSCREEN = 78;
        public const int SM_CYVIRTUALSCREEN = 79;
        public const int SM_CMONITORS = 80;
        public const int SM_SWAPBUTTON = 23;

        internal const uint INPUT_MOUSE = 0;
        internal const uint MOUSEEVENTF_LEFTDOWN = 0x0002;
        internal const uint MOUSEEVENTF_LEFTUP = 0x0004;
        internal const uint MOUSEEVENTF_RIGHTDOWN = 0x0008;
        internal const uint MOUSEEVENTF_RIGHTUP = 0x0010;
        internal const uint MOUSEEVENTF_MIDDLEDOWN = 0x0020;
        internal const uint MOUSEEVENTF_MIDDLEUP = 0x0040;

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool GetCursorPos(out POINT lpPoint);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool SetCursorPos(int x, int y);

        [DllImport("user32.dll")]
        public static extern short GetAsyncKeyState(int vKey);

        [DllImport("user32.dll")]
        public static extern int GetSystemMetrics(int nIndex);

        [DllImport("user32.dll", SetLastError = true)]
        internal static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        internal static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumProc lpfnEnum, IntPtr dwData);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        [return: MarshalAs(UnmanagedType.Bool)]
        internal static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFOEX lpmi);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        internal static extern bool SetProcessDPIAware();

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        internal static extern bool SetProcessDpiAwarenessContext(IntPtr value);

        [DllImport("shcore.dll")]
        internal static extern int SetProcessDpiAwareness(int value);

        [DllImport("shcore.dll")]
        internal static extern int GetDpiForMonitor(IntPtr hmonitor, int dpiType, out uint dpiX, out uint dpiY);

        [DllImport("winmm.dll")]
        internal static extern uint timeBeginPeriod(uint uPeriod);

        [DllImport("winmm.dll")]
        internal static extern uint timeEndPeriod(uint uPeriod);
    }

    // ------------------------------------------------------------------------
    // 3. DPI
    // ------------------------------------------------------------------------

    public static class Dpi
    {
        private static string _mode = "Sin inicializar";

        public static string Mode { get { return _mode; } }

        /// <summary>
        /// Intenta Per-Monitor V2 (Win10 1703+), luego Per-Monitor (8.1+),
        /// luego System Aware. Debe llamarse antes de crear ventanas.
        /// </summary>
        public static string Initialize()
        {
            try
            {
                // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
                if (Native.SetProcessDpiAwarenessContext(new IntPtr(-4)))
                {
                    _mode = "PerMonitorV2";
                    return _mode;
                }
            }
            catch (EntryPointNotFoundException) { }
            catch (DllNotFoundException) { }

            try
            {
                // PROCESS_PER_MONITOR_DPI_AWARE = 2 ; S_OK = 0 ; E_ACCESSDENIED = ya establecido
                int hr = Native.SetProcessDpiAwareness(2);
                if (hr == 0)
                {
                    _mode = "PerMonitor";
                    return _mode;
                }
                if (hr == unchecked((int)0x80070005))
                {
                    _mode = "PreestablecidoPorProceso";
                    return _mode;
                }
            }
            catch (EntryPointNotFoundException) { }
            catch (DllNotFoundException) { }

            try
            {
                if (Native.SetProcessDPIAware())
                {
                    _mode = "SystemAware";
                    return _mode;
                }
            }
            catch (EntryPointNotFoundException) { }

            _mode = "NoDisponible";
            return _mode;
        }
    }

    // ------------------------------------------------------------------------
    // 4. MULTIMONITOR / ESCRITORIO VIRTUAL
    // ------------------------------------------------------------------------

    public class MonitorInfo
    {
        public int Index { get; set; }
        public string Device { get; set; }
        public bool Primary { get; set; }
        public int Left { get; set; }
        public int Top { get; set; }
        public int Right { get; set; }   // exclusivo
        public int Bottom { get; set; }  // exclusivo
        public int Width { get { return Right - Left; } }
        public int Height { get { return Bottom - Top; } }
        public int WorkLeft { get; set; }
        public int WorkTop { get; set; }
        public int WorkRight { get; set; }
        public int WorkBottom { get; set; }
        public int DpiX { get; set; }
        public int ScalePercent { get { return (int)Math.Round(DpiX * 100.0 / 96.0); } }

        public bool Contains(int x, int y)
        {
            return x >= Left && x < Right && y >= Top && y < Bottom;
        }

        public override string ToString()
        {
            return string.Format("#{0} {1}{2} [{3},{4}] {5}x{6} @{7}%",
                Index, Device, Primary ? " (principal)" : "", Left, Top, Width, Height, ScalePercent);
        }
    }

    public static class VirtualDesktop
    {
        public static int Left { get { return Native.GetSystemMetrics(Native.SM_XVIRTUALSCREEN); } }
        public static int Top { get { return Native.GetSystemMetrics(Native.SM_YVIRTUALSCREEN); } }
        public static int Width { get { return Native.GetSystemMetrics(Native.SM_CXVIRTUALSCREEN); } }
        public static int Height { get { return Native.GetSystemMetrics(Native.SM_CYVIRTUALSCREEN); } }
        public static int Right { get { return Left + Width - 1; } }   // inclusivo
        public static int Bottom { get { return Top + Height - 1; } }  // inclusivo

        public static List<MonitorInfo> GetMonitors()
        {
            List<MonitorInfo> list = new List<MonitorInfo>();
            MonitorEnumProc proc = delegate (IntPtr hMon, IntPtr hdc, ref RECT r, IntPtr data)
            {
                MONITORINFOEX mi = new MONITORINFOEX();
                mi.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
                if (Native.GetMonitorInfo(hMon, ref mi))
                {
                    MonitorInfo m = new MonitorInfo();
                    m.Index = list.Count + 1;
                    m.Device = (mi.szDevice ?? "").Replace("\\\\.\\", "");
                    m.Primary = (mi.dwFlags & 1) != 0;
                    m.Left = mi.rcMonitor.Left;
                    m.Top = mi.rcMonitor.Top;
                    m.Right = mi.rcMonitor.Right;
                    m.Bottom = mi.rcMonitor.Bottom;
                    m.WorkLeft = mi.rcWork.Left;
                    m.WorkTop = mi.rcWork.Top;
                    m.WorkRight = mi.rcWork.Right;
                    m.WorkBottom = mi.rcWork.Bottom;
                    m.DpiX = 96;
                    try
                    {
                        uint dx, dy;
                        if (Native.GetDpiForMonitor(hMon, 0, out dx, out dy) == 0 && dx > 0)
                        {
                            m.DpiX = (int)dx;
                        }
                    }
                    catch (DllNotFoundException) { }
                    catch (EntryPointNotFoundException) { }
                    list.Add(m);
                }
                return true;
            };
            Native.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, proc, IntPtr.Zero);
            GC.KeepAlive(proc);
            return list;
        }

        /// <summary>Dentro del rectangulo envolvente del escritorio virtual.</summary>
        public static bool InBounds(int x, int y)
        {
            return x >= Left && y >= Top && x <= Right && y <= Bottom;
        }

        /// <summary>
        /// Dentro de algun monitor real. El rectangulo envolvente puede incluir
        /// zonas sin monitor cuando las pantallas tienen tamanos distintos.
        /// </summary>
        public static bool IsOnAnyMonitor(int x, int y)
        {
            List<MonitorInfo> mons = GetMonitors();
            if (mons.Count == 0)
            {
                return InBounds(x, y);
            }
            foreach (MonitorInfo m in mons)
            {
                if (m.Contains(x, y)) return true;
            }
            return false;
        }

        public static MonitorInfo MonitorAt(int x, int y)
        {
            foreach (MonitorInfo m in GetMonitors())
            {
                if (m.Contains(x, y)) return m;
            }
            return null;
        }

        public static string Describe()
        {
            return string.Format("X: {0} .. {1} | Y: {2} .. {3} | {4}x{5} | Monitores: {6}",
                Left, Right, Top, Bottom, Width, Height, Native.GetSystemMetrics(Native.SM_CMONITORS));
        }
    }

    // ------------------------------------------------------------------------
    // 5. MOUSE / TECLADO
    // ------------------------------------------------------------------------

    public static class Mouse
    {
        public const int Left = 0;
        public const int Right = 1;
        public const int Middle = 2;

        public static POINT GetPosition()
        {
            POINT p;
            Native.GetCursorPos(out p);
            return p;
        }

        public static bool MoveTo(int x, int y)
        {
            return Native.SetCursorPos(x, y);
        }

        /// <summary>Mueve y verifica que el cursor quedo exactamente en (x,y).</summary>
        public static bool MoveToVerified(int x, int y)
        {
            for (int attempt = 0; attempt < 3; attempt++)
            {
                Native.SetCursorPos(x, y);
                POINT p = GetPosition();
                if (p.X == x && p.Y == y) return true;
                Thread.Sleep(2);
            }
            return false;
        }

        internal static void Flags(int button, out uint down, out uint up)
        {
            switch (button)
            {
                case Right:
                    down = Native.MOUSEEVENTF_RIGHTDOWN; up = Native.MOUSEEVENTF_RIGHTUP; break;
                case Middle:
                    down = Native.MOUSEEVENTF_MIDDLEDOWN; up = Native.MOUSEEVENTF_MIDDLEUP; break;
                default:
                    down = Native.MOUSEEVENTF_LEFTDOWN; up = Native.MOUSEEVENTF_LEFTUP; break;
            }
        }

        private static INPUT Make(uint flags)
        {
            INPUT i = new INPUT();
            i.type = Native.INPUT_MOUSE;
            i.mi = new MOUSEINPUT();
            i.mi.dwFlags = flags;
            return i;
        }

        private static uint Send(INPUT[] inputs)
        {
            return Native.SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(INPUT)));
        }

        /// <summary>Clic sencillo en la posicion actual. Devuelve clics enviados.</summary>
        public static int Click(int button)
        {
            uint d, u;
            Flags(button, out d, out u);
            uint sent = Send(new INPUT[] { Make(d), Make(u) });
            if (sent != 2)
            {
                // Garantiza que el boton no quede presionado.
                Send(new INPUT[] { Make(u) });
                throw new InvalidOperationException("SendInput rechazado (UIPI o escritorio seguro). Codigo: " + Marshal.GetLastWin32Error());
            }
            return 1;
        }

        /// <summary>Doble clic. gapMs = 0 envia los cuatro eventos juntos.</summary>
        public static int DoubleClick(int button, int gapMs)
        {
            if (gapMs <= 0)
            {
                uint d, u;
                Flags(button, out d, out u);
                uint sent = Send(new INPUT[] { Make(d), Make(u), Make(d), Make(u) });
                if (sent != 4)
                {
                    Send(new INPUT[] { Make(u) });
                    throw new InvalidOperationException("SendInput rechazado. Codigo: " + Marshal.GetLastWin32Error());
                }
                return 2;
            }
            Click(button);
            Thread.Sleep(gapMs);
            Click(button);
            return 2;
        }

        /// <summary>Libera cualquier boton que pudiera haber quedado presionado.</summary>
        /// <summary>
        /// Arrastre: pulsa en (x1,y1), mueve en linea recta hasta (x2,y2) durante ms y suelta.
        /// El boton se suelta siempre (finally). Devuelve 1 (cuenta como un clic en las estadisticas).
        /// </summary>
        public static int Drag(int button, int x1, int y1, int x2, int y2, int ms)
        {
            uint d, u;
            Flags(button, out d, out u);
            MoveTo(x1, y1);
            if (Send(new INPUT[] { Make(d) }) != 1)
                throw new InvalidOperationException("SendInput rechazado (UIPI o escritorio seguro). Codigo: " + Marshal.GetLastWin32Error());
            try
            {
                Stopwatch sw = Stopwatch.StartNew();
                int steps = Math.Max(2, ms / 10);
                for (int i = 1; i <= steps; i++)
                {
                    double t = (double)i / steps;
                    MoveTo(x1 + (int)Math.Round((x2 - x1) * t), y1 + (int)Math.Round((y2 - y1) * t));
                    int rest = (int)(ms * t) - (int)sw.ElapsedMilliseconds;
                    if (rest > 0) Thread.Sleep(rest);
                }
            }
            finally
            {
                Send(new INPUT[] { Make(u) });
            }
            return 1;
        }

        public static void ReleaseAll()
        {
            List<INPUT> ups = new List<INPUT>();
            ups.Add(Make(Native.MOUSEEVENTF_LEFTUP));
            if (Keyboard.IsDown(0x02)) ups.Add(Make(Native.MOUSEEVENTF_RIGHTUP));
            if (Keyboard.IsDown(0x04)) ups.Add(Make(Native.MOUSEEVENTF_MIDDLEUP));
            try { Send(ups.ToArray()); } catch { }
        }

        public static void Release(int button)
        {
            uint d, u;
            Flags(button, out d, out u);
            try { Send(new INPUT[] { Make(u) }); } catch { }
        }
    }

    public static class Keyboard
    {
        public static bool IsDown(int vk)
        {
            return (Native.GetAsyncKeyState(vk) & 0x8000) != 0;
        }
    }

    // ------------------------------------------------------------------------
    // 6. MODELO
    // ------------------------------------------------------------------------

    public class ClickPoint
    {
        public ClickPoint()
        {
            Id = Guid.NewGuid().ToString();
            Name = "Punto";
            Enabled = true;
            DelayMs = -1;
            Action = "Click";
            SwipeMs = 300;
        }

        public string Id { get; set; }
        public string Name { get; set; }
        public int X { get; set; }
        public int Y { get; set; }
        public bool Enabled { get; set; }
        public int Order { get; set; }
        /// <summary>-1 = usar el intervalo del perfil.</summary>
        public int DelayMs { get; set; }

        /// <summary>"Click" (clic del perfil) o "Swipe" (arrastre/deslizamiento hasta EndX,EndY).</summary>
        public string Action { get; set; }
        public int EndX { get; set; }
        public int EndY { get; set; }
        /// <summary>Duracion del arrastre en ms (50 - 5000).</summary>
        public int SwipeMs { get; set; }
        public bool IsSwipe { get { return string.Equals(Action, "Swipe", StringComparison.OrdinalIgnoreCase); } }
        public string ActionText { get { return IsSwipe ? string.Format("Arrastre a ({0},{1}) {2} ms", EndX, EndY, SwipeMs) : "Clic"; } }

        public string EnabledText { get { return Enabled ? "Si" : "No"; } }
        public string DelayText { get { return DelayMs < 0 ? "(perfil)" : DelayMs.ToString() + " ms"; } }

        public ClickPoint Clone()
        {
            ClickPoint c = new ClickPoint();
            c.Id = Id; c.Name = Name; c.X = X; c.Y = Y; c.Enabled = Enabled; c.Order = Order; c.DelayMs = DelayMs;
            c.Action = Action; c.EndX = EndX; c.EndY = EndY; c.SwipeMs = SwipeMs;
            return c;
        }

        public override string ToString()
        {
            return string.Format("{0}. {1} ({2}, {3}){4}", Order, Name, X, Y, Enabled ? "" : " [inactivo]");
        }
    }

    public class EnginePlan
    {
        public EnginePlan()
        {
            Points = new List<ClickPoint>();
            IntervalMs = 1000;
            DoubleClickGapMs = 80;
            StopKey = 0x75;       // F6
            PauseKey = 0x76;      // F7
            EmergencyKey = 0x77;  // F8
            PollHotkeys = true;
            SafetyMaxCycles = 1000000;
            VerifyPosition = true;
        }

        public List<ClickPoint> Points { get; set; }
        public int IntervalMs { get; set; }
        public int InitialDelayMs { get; set; }
        public int Button { get; set; }
        public bool DoubleClick { get; set; }
        public int DoubleClickGapMs { get; set; }
        public long MaxCycles { get; set; }
        public long MaxClicks { get; set; }
        public double MaxDurationSec { get; set; }
        public int CyclePauseMs { get; set; }
        public bool FixedRate { get; set; }
        public int StopKey { get; set; }
        public int PauseKey { get; set; }
        public int EmergencyKey { get; set; }
        public bool PollHotkeys { get; set; }
        public long SafetyMaxCycles { get; set; }
        public bool VerifyPosition { get; set; }
        /// <summary>Mueve el cursor pero no genera clics (pruebas).</summary>
        public bool DryRun { get; set; }
        public string ProfileName { get; set; }
    }

    public enum EngineState
    {
        Idle = 0,
        Waiting = 1,
        Running = 2,
        Paused = 3,
        Stopping = 4,
        Finished = 5,
        Error = 6
    }

    // ------------------------------------------------------------------------
    // 7. MOTOR
    // ------------------------------------------------------------------------

    public class ClickEngine
    {
        private readonly object _lock = new object();
        private readonly Queue<string> _events = new Queue<string>();
        private Thread _thread;
        private EnginePlan _plan;
        private List<ClickPoint> _points;

        private volatile bool _stopRequested;
        private volatile bool _emergency;
        private volatile bool _paused;
        private volatile int _state;

        private long _cycles;
        private long _clicks;
        private long _skipped;
        private volatile string _currentPoint = "";
        private volatile int _currentIndex = -1;
        private volatile string _endReason = "";
        private volatile string _lastError = "";
        private volatile string _phase = "";

        // milisegundos * 1000 almacenados como long para lectura atomica
        private long _remainingUs;
        private long _phaseTotalUs;

        private readonly Stopwatch _active = new Stopwatch();   // excluye pausas y espera inicial
        private readonly Stopwatch _wall = new Stopwatch();     // tiempo total real
        private DateTime _startedUtc;

        private bool _lastStop, _lastPause, _lastEmergency;

        // --- Estado publico (seguro entre hilos) ---
        public EngineState State { get { return (EngineState)_state; } }
        public bool IsBusy
        {
            get
            {
                EngineState s = State;
                return s == EngineState.Waiting || s == EngineState.Running || s == EngineState.Paused || s == EngineState.Stopping;
            }
        }
        public bool IsPaused { get { return _paused; } }
        public bool WasEmergency { get { return _emergency; } }
        public long Cycles { get { return Interlocked.Read(ref _cycles); } }
        public long Clicks { get { return Interlocked.Read(ref _clicks); } }
        public long Skipped { get { return Interlocked.Read(ref _skipped); } }
        public string CurrentPoint { get { return _currentPoint; } }
        public int CurrentIndex { get { return _currentIndex; } }
        public string Phase { get { return _phase; } }
        public string EndReason { get { return _endReason; } }
        public string LastError { get { return _lastError; } }
        public double RemainingMs { get { return Interlocked.Read(ref _remainingUs) / 1000.0; } }
        public double PhaseTotalMs { get { return Interlocked.Read(ref _phaseTotalUs) / 1000.0; } }
        public TimeSpan ActiveElapsed { get { return _active.Elapsed; } }
        public TimeSpan WallElapsed { get { return _wall.Elapsed; } }
        public DateTime StartedUtc { get { return _startedUtc; } }
        public EnginePlan Plan { get { return _plan; } }

        /// <summary>Tiempo restante estimado de la sesion (s). -1 = indeterminado.</summary>
        public double SessionRemainingSec
        {
            get
            {
                EnginePlan p = _plan;
                if (p == null) return -1;
                double best = -1;
                if (p.MaxDurationSec > 0)
                {
                    best = Math.Max(0, p.MaxDurationSec - _active.Elapsed.TotalSeconds);
                }
                if (p.MaxCycles > 0 && _points != null && _points.Count > 0)
                {
                    long left = p.MaxCycles - Cycles;
                    double perCycleMs = 0;
                    foreach (ClickPoint cp in _points)
                    {
                        perCycleMs += (cp.DelayMs >= 0 ? cp.DelayMs : p.IntervalMs);
                    }
                    perCycleMs += p.CyclePauseMs;
                    double est = Math.Max(0, (left * perCycleMs) / 1000.0);
                    best = best < 0 ? est : Math.Min(best, est);
                }
                return best;
            }
        }

        public string[] DrainEvents()
        {
            lock (_events)
            {
                string[] arr = _events.ToArray();
                _events.Clear();
                return arr;
            }
        }

        private void Log(string message)
        {
            lock (_events)
            {
                _events.Enqueue(DateTime.Now.ToString("HH:mm:ss.fff") + "|" + message);
                while (_events.Count > 5000) _events.Dequeue();
            }
        }

        /// <summary>Valida el plan. Devuelve lista de errores (vacia = valido).</summary>
        public static List<string> Validate(EnginePlan plan)
        {
            List<string> errors = new List<string>();
            if (plan == null) { errors.Add("Plan nulo."); return errors; }
            if (plan.IntervalMs < 10 || plan.IntervalMs > 86400000) errors.Add("Intervalo fuera de rango (10 ms - 24 h).");
            if (plan.InitialDelayMs < 0 || plan.InitialDelayMs > 3600000) errors.Add("Espera inicial fuera de rango (0 - 3600 s).");
            if (plan.Button < 0 || plan.Button > 2) errors.Add("Boton no valido.");
            if (plan.DoubleClickGapMs < 0 || plan.DoubleClickGapMs > 2000) errors.Add("Separacion de doble clic fuera de rango (0 - 2000 ms).");
            if (plan.MaxCycles < 0 || plan.MaxClicks < 0 || plan.MaxDurationSec < 0) errors.Add("Limites negativos no permitidos.");
            if (plan.CyclePauseMs < 0) errors.Add("Pausa entre ciclos negativa.");
            if (plan.SafetyMaxCycles <= 0) errors.Add("Limite de seguridad de ciclos debe ser mayor que 0.");
            int active = 0;
            if (plan.Points != null)
            {
                foreach (ClickPoint p in plan.Points)
                {
                    if (p == null || !p.Enabled) continue;
                    active++;
                    if (!VirtualDesktop.IsOnAnyMonitor(p.X, p.Y))
                    {
                        errors.Add(string.Format("El punto '{0}' ({1},{2}) esta fuera de los monitores.", p.Name, p.X, p.Y));
                    }
                    if (p.DelayMs < -1 || p.DelayMs > 86400000) errors.Add(string.Format("Retardo invalido en '{0}'.", p.Name));
                    if (p.IsSwipe)
                    {
                        if (!VirtualDesktop.IsOnAnyMonitor(p.EndX, p.EndY))
                            errors.Add(string.Format("El fin del arrastre de '{0}' ({1},{2}) esta fuera de los monitores.", p.Name, p.EndX, p.EndY));
                        if (p.SwipeMs < 50 || p.SwipeMs > 5000) errors.Add(string.Format("Duracion de arrastre invalida en '{0}' (50 - 5000 ms).", p.Name));
                    }
                }
            }
            if (active == 0) errors.Add("No hay puntos activos.");
            return errors;
        }

        public void Start(EnginePlan plan)
        {
            lock (_lock)
            {
                if (IsBusy) throw new InvalidOperationException("El motor ya esta en ejecucion.");
                List<string> errors = Validate(plan);
                if (errors.Count > 0) throw new ArgumentException(string.Join(" ", errors.ToArray()));

                _plan = plan;
                _points = new List<ClickPoint>();
                foreach (ClickPoint p in plan.Points)
                {
                    if (p != null && p.Enabled) _points.Add(p.Clone());
                }
                _points.Sort(delegate (ClickPoint a, ClickPoint b) { return a.Order.CompareTo(b.Order); });

                _stopRequested = false;
                _emergency = false;
                _paused = false;
                Interlocked.Exchange(ref _cycles, 0);
                Interlocked.Exchange(ref _clicks, 0);
                Interlocked.Exchange(ref _skipped, 0);
                Interlocked.Exchange(ref _remainingUs, 0);
                Interlocked.Exchange(ref _phaseTotalUs, 0);
                _currentPoint = "";
                _currentIndex = -1;
                _endReason = "";
                _lastError = "";
                _phase = "";
                _active.Reset();
                _wall.Reset();
                _wall.Start();
                _startedUtc = DateTime.UtcNow;

                // Estado inicial de teclas para detectar solo pulsaciones nuevas.
                _lastStop = plan.StopKey > 0 && Keyboard.IsDown(plan.StopKey);
                _lastPause = plan.PauseKey > 0 && Keyboard.IsDown(plan.PauseKey);
                _lastEmergency = plan.EmergencyKey > 0 && Keyboard.IsDown(plan.EmergencyKey);

                _state = (int)EngineState.Waiting;
                _thread = new Thread(Run);
                _thread.IsBackground = true;
                _thread.Priority = ThreadPriority.AboveNormal;
                _thread.Name = "ACv3.ClickEngine";
                _thread.Start();
            }
        }

        public void Stop(string reason)
        {
            if (!IsBusy) return;
            if (string.IsNullOrEmpty(_endReason)) _endReason = string.IsNullOrEmpty(reason) ? "Detenido por el usuario" : reason;
            _stopRequested = true;
            _paused = false;
        }

        public void Emergency()
        {
            _emergency = true;
            _endReason = "Parada de emergencia";
            _stopRequested = true;
            _paused = false;
            Mouse.ReleaseAll();
        }

        public void TogglePause()
        {
            if (!IsBusy) return;
            _paused = !_paused;
            Log(_paused ? "INFO|Pausado" : "INFO|Reanudado");
        }

        public void SetPaused(bool paused)
        {
            if (!IsBusy) return;
            if (_paused != paused) TogglePause();
        }

        /// <summary>Espera a que el hilo termine (ms). true si termino.</summary>
        public bool Join(int timeoutMs)
        {
            Thread t = _thread;
            if (t == null) return true;
            return t.Join(timeoutMs);
        }

        // --------------------------------------------------------------------
        // Hilo de ejecucion
        // --------------------------------------------------------------------

        private enum WaitResult { Completed, Stopped, LimitReached }

        private void PollHotkeys()
        {
            if (!_plan.PollHotkeys) return;

            bool s = _plan.StopKey > 0 && Keyboard.IsDown(_plan.StopKey);
            bool p = _plan.PauseKey > 0 && Keyboard.IsDown(_plan.PauseKey);
            bool e = _plan.EmergencyKey > 0 && Keyboard.IsDown(_plan.EmergencyKey);

            if (e && !_lastEmergency)
            {
                Log("WARN|Tecla de emergencia");
                Emergency();
            }
            else if (s && !_lastStop)
            {
                Log("INFO|Tecla de detencion");
                Stop("Detenido con tecla de acceso rapido");
            }
            else if (p && !_lastPause)
            {
                TogglePause();
            }

            _lastStop = s;
            _lastPause = p;
            _lastEmergency = e;
        }

        private bool DurationReached()
        {
            return _plan.MaxDurationSec > 0 && _active.Elapsed.TotalSeconds >= _plan.MaxDurationSec;
        }

        /// <summary>
        /// Espera activa compensada con Stopwatch. Solo acumula el tiempo no
        /// pausado; no depende de la suma de Sleep(). countsAsActive indica si
        /// el tiempo debe contarse en la duracion de la sesion.
        /// </summary>
        private WaitResult Wait(double ms, string phase, bool countsAsActive)
        {
            _phase = phase;
            Interlocked.Exchange(ref _phaseTotalUs, (long)(ms * 1000));
            Stopwatch sw = Stopwatch.StartNew();
            double last = 0;
            double waited = 0;
            EngineState runningState = countsAsActive ? EngineState.Running : EngineState.Waiting;

            while (true)
            {
                PollHotkeys();
                if (_stopRequested) return WaitResult.Stopped;

                double now = sw.Elapsed.TotalMilliseconds;
                double delta = now - last;
                last = now;

                if (_paused)
                {
                    if (_active.IsRunning) _active.Stop();
                    _state = (int)EngineState.Paused;
                }
                else
                {
                    waited += delta;
                    if (countsAsActive && !_active.IsRunning) _active.Start();
                    _state = (int)runningState;
                }

                double rem = ms - waited;
                Interlocked.Exchange(ref _remainingUs, (long)(Math.Max(0, rem) * 1000));

                if (countsAsActive && DurationReached())
                {
                    if (string.IsNullOrEmpty(_endReason)) _endReason = "Duracion maxima alcanzada";
                    return WaitResult.LimitReached;
                }

                if (rem <= 0) return WaitResult.Completed;

                if (_paused || rem > 25) Thread.Sleep(10);
                else if (rem > 3) Thread.Sleep(1);
                else Thread.SpinWait(200);
            }
        }

        private bool LimitsReached()
        {
            if (_stopRequested) return true;
            if (_plan.MaxCycles > 0 && Cycles >= _plan.MaxCycles)
            {
                _endReason = "Ciclos completados";
                return true;
            }
            if (_plan.MaxClicks > 0 && Clicks >= _plan.MaxClicks)
            {
                _endReason = "Cantidad de clics alcanzada";
                return true;
            }
            if (DurationReached())
            {
                _endReason = "Duracion maxima alcanzada";
                return true;
            }
            if (Cycles >= _plan.SafetyMaxCycles)
            {
                _endReason = "Limite de seguridad de ciclos alcanzado";
                return true;
            }
            return false;
        }

        private void Run()
        {
            bool periodSet = false;
            int consecutiveFailures = 0;
            try
            {
                try { periodSet = Native.timeBeginPeriod(1) == 0; } catch { periodSet = false; }

                Log(string.Format("INFO|Inicio de sesion. Perfil: {0}. Puntos activos: {1}. Intervalo: {2} ms. Modo: {3}{4}",
                    _plan.ProfileName ?? "(sin nombre)", _points.Count, _plan.IntervalMs,
                    _plan.FixedRate ? "cadencia fija" : "intervalo tras clic", _plan.DryRun ? " (SIMULACION, sin clics)" : ""));

                if (_plan.InitialDelayMs > 0)
                {
                    WaitResult r = Wait(_plan.InitialDelayMs, "Espera inicial", false);
                    if (r != WaitResult.Completed) return;
                }

                _state = (int)EngineState.Running;
                _active.Start();
                double nextAt = 0;   // para cadencia fija (ms de tiempo activo)
                int idx = 0;

                while (!LimitsReached())
                {
                    ClickPoint p = _points[idx];
                    _currentIndex = idx;
                    _currentPoint = p.Name;
                    _phase = "Clic";

                    bool ok = true;
                    if (!VirtualDesktop.IsOnAnyMonitor(p.X, p.Y) || (p.IsSwipe && !VirtualDesktop.IsOnAnyMonitor(p.EndX, p.EndY)))
                    {
                        Log(string.Format("ERROR|Punto fuera de los monitores: {0} ({1},{2})", p.Name, p.X, p.Y));
                        _endReason = "Punto fuera de los monitores";
                        break;
                    }

                    if (_plan.VerifyPosition)
                    {
                        ok = Mouse.MoveToVerified(p.X, p.Y);
                    }
                    else
                    {
                        Mouse.MoveTo(p.X, p.Y);
                    }

                    if (!ok)
                    {
                        Interlocked.Increment(ref _skipped);
                        consecutiveFailures++;
                        Log(string.Format("WARN|No se pudo verificar la posicion de '{0}'. Clic omitido.", p.Name));
                        if (consecutiveFailures >= 3)
                        {
                            _endReason = "Posicion no verificable (3 intentos)";
                            break;
                        }
                    }
                    else
                    {
                        consecutiveFailures = 0;
                        if (!_plan.DryRun && !_stopRequested)
                        {
                            int n = p.IsSwipe ? Mouse.Drag(_plan.Button, p.X, p.Y, p.EndX, p.EndY, p.SwipeMs)
                                : (_plan.DoubleClick ? Mouse.DoubleClick(_plan.Button, _plan.DoubleClickGapMs) : Mouse.Click(_plan.Button));
                            Interlocked.Add(ref _clicks, n);
                        }
                        else if (_plan.DryRun)
                        {
                            Interlocked.Add(ref _clicks, p.IsSwipe ? 1 : (_plan.DoubleClick ? 2 : 1));
                        }
                    }

                    idx++;
                    if (idx >= _points.Count)
                    {
                        idx = 0;
                        Interlocked.Increment(ref _cycles);
                    }

                    if (LimitsReached()) break;

                    double waitMs = p.DelayMs >= 0 ? p.DelayMs : _plan.IntervalMs;
                    if (idx == 0 && _plan.CyclePauseMs > 0) waitMs += _plan.CyclePauseMs;

                    if (_plan.FixedRate)
                    {
                        double nowActive = _active.Elapsed.TotalMilliseconds;
                        if (nextAt <= 0) nextAt = nowActive - 0.0001;
                        nextAt += waitMs;
                        double target = nextAt - nowActive;
                        if (target < 0)
                        {
                            if (-target > waitMs) nextAt = nowActive; // atraso grande: resincroniza
                            target = 0;
                        }
                        waitMs = target;
                    }

                    if (waitMs > 0)
                    {
                        WaitResult wr = Wait(waitMs, "Intervalo", true);
                        if (wr != WaitResult.Completed) break;
                    }
                    else
                    {
                        PollHotkeys();
                    }
                }
            }
            catch (Exception ex)
            {
                _lastError = ex.Message;
                _endReason = "Error: " + ex.Message;
                Log("ERROR|" + ex.Message);
                _state = (int)EngineState.Error;
            }
            finally
            {
                try { Mouse.Release(_plan.Button); Mouse.ReleaseAll(); } catch { }
                if (periodSet) { try { Native.timeEndPeriod(1); } catch { } }
                _active.Stop();
                _wall.Stop();
                Interlocked.Exchange(ref _remainingUs, 0);
                _phase = "";
                if (string.IsNullOrEmpty(_endReason)) _endReason = _stopRequested ? "Detenido por el usuario" : "Finalizado";
                Log(string.Format("INFO|Fin de sesion: {0}. Ciclos: {1}. Clics: {2}. Omitidos: {3}. Tiempo activo: {4:F1} s",
                    _endReason, Cycles, Clicks, Skipped, _active.Elapsed.TotalSeconds));
                if (_state != (int)EngineState.Error) _state = (int)EngineState.Finished;
            }
        }
    }
}
