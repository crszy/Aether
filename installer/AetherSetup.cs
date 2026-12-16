// Aether's installer (AetherSetup.exe), uninstaller (built with /define:UNINSTALL as AetherUninstall.exe) and updater
// (built with /define:UPDATER as AetherUpdate.exe) and sign-in helper (/define:SIGNIN as AetherSignIn.exe).
// C# 5 / .NET Framework 4.x, built with the csc.exe that ships with Windows (make-installer.ps1).
// The version is Paths.Version below - bump it (and the GitHub release tag, vX.Y.Z) for every release.
// Installs for the current user only (no administrator): %LOCALAPPDATA%\Programs\Aether by default.
// The program files ride inside the exe as the "payload.zip" resource.
using System;
using System.Collections;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace AetherSetup
{
    static class Program
    {
        [STAThread]
        static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
#if UNINSTALL
            Application.Run(new UninstallForm());
#elif SIGNIN
            SignIn.Run(args);
#elif UPDATER
            Updater.Run(args);
#else
            // AetherSetup.exe --unpack-only <folder>: only unpacks (no shortcuts, registry or settings) - for testing
            if (args.Length == 2 && args[0] == "--unpack-only")
            {
                SetupForm.Unpack(args[1], null);
                return;
            }
            // AetherSetup.exe --update <folder> [--wait <pid>]: what AetherUpdate.exe runs - replaces the program in an
            // existing install, keeps shortcuts and settings, and starts Aether again. No setup window.
            if (args.Length >= 2 && args[0] == "--update")
            {
                string dir = Path.GetFullPath(args[1]);
                int wait = 0;
                if (args.Length == 4 && args[2] == "--wait")
                    int.TryParse(args[3], out wait);
                if (Paths.IsAetherInstall(dir))
                {
                    if (wait > 0)
                        try { Process.GetProcessById(wait).WaitForExit(30000); } catch (Exception) { }
                    SplashForm up = new SplashForm(dir);
                    Application.Run(up);
                    if (up.Error == null)
                        return;
                    MessageBox.Show("Aether could not be updated:\n" + up.Error + "\n\nThe version you had is still installed. You can run AetherSetup.exe by hand instead.",
                        "Aether update", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                // not an install we know: the normal setup asks where to put it
            }
            // AetherSetup.exe --silent [--location <folder>]: no window at all (winget, scripts). Start Menu shortcuts,
            // no desktop icon, no autostart, AetherWM left off, and Aether is not started. Without --location it goes
            // where Aether already is (an upgrade), else the default folder. Exit code 0 = installed.
            if (args.Length >= 1 && (args[0] == "--silent" || args[0] == "/S" || args[0] == "/silent"))
            {
                string loc = null;
                for (int i = 1; i + 1 < args.Length; i++)
                    if (args[i] == "--location") loc = args[i + 1];
                Environment.ExitCode = SplashForm.Silent(loc);
                return;
            }
            // the real setup: unpack to a temp folder behind a splash, then run setup-ui (QML) with that folder's
            // own Quickshell. "--classic" (or the QML setup failing to start) = the plain form below.
            if (args.Length == 1 && args[0] == "--classic")
            {
                Application.Run(new SetupForm());
                return;
            }
            // --no-update-check: a setup that was handed over to (it is the newest) - skip the GitHub check
            bool noCheck = false;
            List<string> rest = new List<string>();
            foreach (string a in args)
                if (a == "--no-update-check") noCheck = true; else rest.Add(a);
            if (rest.Count == 1 && rest[0] == "--classic")
            {
                Application.Run(new SetupForm());
                return;
            }
            SplashForm splash = new SplashForm();
            splash.NoUpdateCheck = noCheck;
            Application.Run(splash);
            if (splash.Fallback)
                Application.Run(new SetupForm(splash.Why));
#endif
        }
    }

#if !UNINSTALL
    // The Atlas look (after AtlasSplash's splash.cpp, the same motion Aether's settings window opens with): a dark
    // card springs open from a small circle, a soft blob morphs between shapes behind the Aether mark, then a title,
    // a status line and a slim progress bar. Setup's splash and the update prompt both use it. Drawn by hand into a
    // per-pixel-alpha (layered) window, so the rounded card and its shadow sit straight on the desktop.
    static class Atlas
    {
        public static readonly Color Card = Color.FromArgb(0x1E, 0x1F, 0x22);
        public static readonly Color Raised = Color.FromArgb(0x2B, 0x2D, 0x31);
        public static readonly Color RaisedHover = Color.FromArgb(0x38, 0x3A, 0x40);
        public static readonly Color Track = Color.FromArgb(0x31, 0x33, 0x38);
        public static readonly Color Ink = Color.FromArgb(0xF2, 0xF3, 0xF5);
        public static readonly Color Dim = Color.FromArgb(0x94, 0x9B, 0xA4);
        public static readonly Color Accent = Color.FromArgb(0x58, 0xA0, 0xFF);
        public static readonly Color AccentHover = Color.FromArgb(0x74, 0xB2, 0xFF);
        public static readonly Color OnAccent = Color.FromArgb(0x0B, 0x1A, 0x33);
        public static readonly Color Bad = Color.FromArgb(0xF2, 0x8B, 0x82);
        public const int CW = 320, CH = 388; // the card at rest

        public static double Clamp01(double x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
        public static double Lerp(double a, double b, double t) { return a + (b - a) * t; }
        public static double EaseOut(double t) { t = Clamp01(t); return 1 - Math.Pow(1 - t, 3); }
        // underdamped spring step response 0 -> 1 (splash.cpp's bE): about 20% overshoot
        public static double BE(double t)
        {
            if (t <= 0)
                return 0;
            const double k = 6.8, w = 16;
            return 1 - Math.Exp(-k * t) * (Math.Cos(w * t) + (k / w) * Math.Sin(w * t));
        }

        // the morphing blob: NS shapes as radius multipliers around NB points (circle, squircle, cookie, flower,
        // soft triangle, soft pentagon)
        const int NB = 72, NS = 6;
        static readonly double[,] SH = MakeShapes();
        static double[,] MakeShapes()
        {
            double[,] s = new double[NS, NB];
            for (int i = 0; i < NB; i++)
            {
                double a = i * 2 * Math.PI / NB, c = Math.Abs(Math.Cos(a)), sn = Math.Abs(Math.Sin(a));
                s[0, i] = 1;
                s[1, i] = Math.Pow(Math.Pow(c, 4) + Math.Pow(sn, 4), -0.25) / 1.10;
                s[2, i] = 1 + 0.075 * Math.Cos(8 * a);
                s[3, i] = 1 + 0.13 * Math.Cos(6 * a);
                s[4, i] = (1 + 0.17 * Math.Cos(3 * a)) * 0.97;
                s[5, i] = 1 + 0.10 * Math.Cos(5 * a);
            }
            return s;
        }

        public static GraphicsPath Blob(float cx, float cy, double r, double rot, int a, int b, double f)
        {
            PointF[] pts = new PointF[NB];
            for (int i = 0; i < NB; i++)
            {
                double th = i * 2 * Math.PI / NB, rr = Math.Max(1, r * ((1 - f) * SH[a, i] + f * SH[b, i]));
                pts[i] = new PointF((float)(cx + rr * Math.Cos(th + rot)), (float)(cy + rr * Math.Sin(th + rot)));
            }
            GraphicsPath p = new GraphicsPath();
            p.AddPolygon(pts);
            return p;
        }

        public static GraphicsPath Rounded(RectangleF r, float rad)
        {
            rad = Math.Min(rad, Math.Min(r.Width, r.Height) / 2);
            GraphicsPath p = new GraphicsPath();
            if (rad < 0.5f)
            {
                p.AddRectangle(r);
                return p;
            }
            float d = rad * 2;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static Color A(Color c, double a)
        {
            return Color.FromArgb((int)Math.Round(255 * Clamp01(a)), c.R, c.G, c.B);
        }

        static Image mark;
        static bool markTried;
        // the Aether mark (assets/aether-mark.png, built in as a resource); null if missing
        public static Image Mark
        {
            get
            {
                if (!markTried)
                {
                    markTried = true;
                    try
                    {
                        Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("aether-mark.png");
                        if (s != null)
                            mark = Image.FromStream(s); // GDI+ keeps reading the stream: it stays open
                    }
                    catch (Exception) { }
                }
                return mark;
            }
        }

        public static Font Px(float size, bool bold)
        {
            return new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel);
        }

        public static SizeF Measure(Graphics g, string s, Font f)
        {
            return g.MeasureString(s, f, PointF.Empty, StringFormat.GenericTypographic);
        }

        // centred on cx
        public static void Text(Graphics g, string s, Font f, Color c, float cx, float y)
        {
            if (string.IsNullOrEmpty(s) || c.A == 0)
                return;
            SizeF z = Measure(g, s, f);
            using (Brush b = new SolidBrush(c))
                g.DrawString(s, f, b, cx - z.Width / 2, y, StringFormat.GenericTypographic);
        }

        // the blob, the glow that breathes under the mark, and the mark springing up then bobbing (SplashCard.qml)
        public static void Hero(Graphics g, double t, float cx, float lcy, float markW, double blobR, double alpha)
        {
            double ca = EaseOut((t - 0.45) / 0.4) * alpha;
            double bob = Math.Sin(t * 1.3) * -3;
            if (ca > 0.01)
            {
                double period = 1.3, tm = Math.Max(0, t - 0.4), f;
                int j = (int)Math.Floor(tm / period);
                f = BE(tm - j * period);
                using (GraphicsPath p = Blob(cx, lcy, blobR * BE(t - 0.35), t * 0.18, j % NS, (j + 1) % NS, f))
                using (Brush b = new SolidBrush(A(Accent, 0.14 * ca)))
                    g.FillPath(b, p);
            }
            double oa = EaseOut((t - 0.95) / 0.15) * alpha;
            if (oa > 0.01)
            {
                double pulse = 0.5 + 0.5 * Math.Sin(t * 2.4);
                float gr = (float)((46 + 8 * pulse) * BE(t - 0.95) + 1), oy = (float)(lcy + 6 + bob);
                using (GraphicsPath p = new GraphicsPath())
                {
                    p.AddEllipse(cx - gr, oy - gr, gr * 2, gr * 2);
                    using (PathGradientBrush b = new PathGradientBrush(p))
                    {
                        b.CenterColor = A(Accent, 0.30 * oa * (0.6 + 0.4 * pulse));
                        b.SurroundColors = new Color[] { A(Accent, 0) };
                        g.FillPath(b, p);
                    }
                }
            }
            Image m = Mark;
            double op = EaseOut((t - 0.40) / 0.2) * alpha;
            if (m != null && op > 0.01)
            {
                double sp = BE(t - 0.40);
                float w = markW, h = markW * m.Height / m.Width, sc = (float)(0.55 + 0.45 * sp);
                GraphicsState st = g.Save();
                g.TranslateTransform(cx, (float)(lcy + bob));
                g.RotateTransform((float)((1 - sp) * -6));
                g.ScaleTransform(sc, sc);
                ColorMatrix cm = new ColorMatrix();
                cm.Matrix33 = (float)op;
                using (ImageAttributes ia = new ImageAttributes())
                {
                    ia.SetColorMatrix(cm);
                    g.DrawImage(m, new PointF[] { new PointF(-w / 2, -h / 2), new PointF(w / 2, -h / 2), new PointF(-w / 2, h / 2) },
                        new RectangleF(0, 0, m.Width, m.Height), GraphicsUnit.Pixel, ia);
                }
                g.Restore(st);
            }
        }

        // the slim bar: a #313338 track with the accent over it
        public static void Bar(Graphics g, float cx, float y, float w, double prog, double alpha)
        {
            if (alpha <= 0.01)
                return;
            RectangleF r = new RectangleF(cx - w / 2, y, w, 4);
            using (GraphicsPath p = Rounded(r, 2))
            using (Brush b = new SolidBrush(A(Track, alpha)))
                g.FillPath(b, p);
            float fw = Math.Max(4, (float)(w * Clamp01(prog)));
            using (GraphicsPath p = Rounded(new RectangleF(r.X, y, fw, 4), 2))
            using (Brush b = new SolidBrush(A(Accent, alpha)))
                g.FillPath(b, p);
        }

        // a pill button; hover lightens it
        public static void Button(Graphics g, RectangleF r, string text, bool primary, bool hover, double alpha)
        {
            if (alpha <= 0.01)
                return;
            Color fill = primary ? (hover ? AccentHover : Accent) : (hover ? RaisedHover : Raised);
            using (GraphicsPath p = Rounded(r, 12))
            using (Brush b = new SolidBrush(A(fill, alpha)))
                g.FillPath(b, p);
            using (Font f = Px(14, true))
            {
                SizeF z = Measure(g, text, f);
                Text(g, text, f, A(primary ? OnAccent : Ink, alpha), r.X + r.Width / 2, r.Y + (r.Height - z.Height) / 2);
            }
        }
    }

    // a borderless per-pixel-alpha window holding one Atlas card. It springs open from a circle when shown and folds
    // back into it (Fold). Per-monitor DPI aware on its own (the rest of the program is not), so the card stays sharp.
    abstract class AtlasWindow : Form
    {
        protected const int PadX = 40, PadY = 46; // room round the card for the spring's overshoot and the shadow
        protected float Zoom = 1f;
        readonly Stopwatch clock = new Stopwatch();
        readonly System.Windows.Forms.Timer frame = new System.Windows.Forms.Timer();
        double foldAt = -1;
        Action afterFold;
        Point pos;
        bool placed;

        protected double T { get { return clock.Elapsed.TotalSeconds; } }
        protected bool Folding { get { return foldAt >= 0; } }
        // true: the card opens in the bottom-right corner of the main screen, like a notification; else centred
        protected virtual bool InCorner { get { return false; } }

        protected AtlasWindow()
        {
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = true;
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch (Exception) { }
            frame.Interval = 15;
            frame.Tick += delegate { Render(); };
        }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= 0x80000; // WS_EX_LAYERED
                return cp;
            }
        }

        protected override void CreateHandle()
        {
            IntPtr old = Native.Aware();
            try { base.CreateHandle(); }
            finally { Native.Restore(old); }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            Zoom = Native.DpiOf(Handle) / 96f;
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x02E0) // WM_DPICHANGED: moved to a screen with another scale
                Zoom = ((int)(long)m.WParam & 0xFFFF) / 96f;
            base.WndProc(ref m);
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            if (!frame.Enabled)
            {
                clock.Restart();
                frame.Start();
            }
        }

        // shows the card again (it springs open anew)
        public void Open()
        {
            foldAt = -1;
            afterFold = null;
            clock.Restart();
            frame.Start();
            if (!Visible)
                Show();
            Render();
        }

        // folds the card into its circle and away, then runs then (null: hides the window)
        public void Fold(Action then)
        {
            if (foldAt >= 0 || !Visible)
            {
                if (then != null)
                    then();
                return;
            }
            foldAt = T;
            afterFold = then;
        }

        // card space: (0,0) is the top-left of the card at rest
        protected PointF CardPoint(Point client)
        {
            return new PointF(client.X / Zoom - PadX, client.Y / Zoom - PadY);
        }

        // left-drag on the card moves the window
        protected void Drag()
        {
            Native.ReleaseCapture();
            Native.SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero); // WM_NCLBUTTONDOWN, HTCAPTION
        }

        // draws what is on the card, in card space; alpha fades it with the card
        protected abstract void DrawCard(Graphics g, double t, double alpha);

        void Render()
        {
            double t = T, w, h, r, cardA, contentA = 1;
            if (foldAt < 0)
            {
                double e = Atlas.BE(t - 0.10);
                w = Atlas.Lerp(56, Atlas.CW, e);
                h = Atlas.Lerp(56, Atlas.CH, e);
                r = Math.Max(20, Atlas.Lerp(300, 20, Atlas.Clamp01(e)));
                cardA = Atlas.EaseOut((t - 0.02) / 0.15);
            }
            else
            {
                double tc = t - foldAt;
                if (tc > 0.72)
                {
                    frame.Stop();
                    foldAt = -1;
                    Action then = afterFold;
                    afterFold = null;
                    if (then != null)
                        then();
                    else
                        Hide();
                    return;
                }
                double m = Math.Max(Atlas.EaseOut(tc / 0.4), Math.Min(1, Atlas.BE(tc))), sh = Atlas.EaseOut((tc - 0.42) / 0.25);
                w = Atlas.Lerp(Atlas.CW, 56, m) * (1 - sh);
                h = Atlas.Lerp(Atlas.CH, 56, m) * (1 - sh);
                r = Atlas.Lerp(20, 300, m);
                cardA = 1 - sh;
                contentA = 1 - Atlas.EaseOut(tc / 0.12);
            }
            // the intro needs every frame; after it only the blob and the bob move
            frame.Interval = t < 3 || foldAt >= 0 ? 15 : 33;

            int bw = (int)Math.Ceiling((Atlas.CW + 2 * PadX) * Zoom), bh = (int)Math.Ceiling((Atlas.CH + 2 * PadY) * Zoom);
            using (Bitmap bmp = new Bitmap(bw, bh, PixelFormat.Format32bppPArgb))
            {
                using (Graphics g = Graphics.FromImage(bmp))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.ScaleTransform(Zoom, Zoom);
                    float cx = PadX + Atlas.CW / 2f, cy = PadY + Atlas.CH / 2f;
                    if (w > 1 && h > 1 && cardA > 0.005)
                    {
                        RectangleF card = new RectangleF(cx - (float)w / 2, cy - (float)h / 2, (float)w, (float)h);
                        // a soft shadow under the card
                        for (int i = 1; i <= 6; i++)
                        {
                            RectangleF s = card;
                            s.Inflate(i * 2.5f, i * 2.5f);
                            s.Offset(0, 8);
                            using (GraphicsPath p = Atlas.Rounded(s, (float)r + i * 2.5f))
                            using (Brush b = new SolidBrush(Color.FromArgb((int)(9 * cardA), 0, 0, 0)))
                                g.FillPath(b, p);
                        }
                        using (GraphicsPath p = Atlas.Rounded(card, (float)r))
                        {
                            using (Brush b = new SolidBrush(Atlas.A(Atlas.Card, cardA)))
                                g.FillPath(b, p);
                            if (contentA > 0.005)
                            {
                                GraphicsState st = g.Save();
                                g.SetClip(p, CombineMode.Intersect);
                                g.TranslateTransform(PadX, PadY);
                                DrawCard(g, t, contentA * cardA);
                                g.Restore(st);
                            }
                            using (Pen pen = new Pen(Color.FromArgb((int)(18 * cardA), 255, 255, 255), 1f))
                                g.DrawPath(pen, p);
                        }
                    }
                }
                Push(bmp);
            }
        }

        void Push(Bitmap bmp)
        {
            IntPtr old = Native.Aware();
            IntPtr screen = Native.GetDC(IntPtr.Zero), mem = Native.CreateCompatibleDC(screen), hb = IntPtr.Zero, was = IntPtr.Zero;
            try
            {
                if (!placed)
                {
                    pos = Native.PlaceOnPrimary(bmp.Width, bmp.Height, InCorner, (int)(16 * Zoom), (int)(PadX * Zoom), (int)(PadY * Zoom));
                    placed = true;
                }
                else
                {
                    Native.RECT wr;
                    if (Native.GetWindowRect(Handle, out wr))
                        pos = new Point(wr.Left, wr.Top); // where a drag left it
                }
                hb = bmp.GetHbitmap(Color.FromArgb(0));
                was = Native.SelectObject(mem, hb);
                Native.POINT dst = new Native.POINT(pos.X, pos.Y), src = new Native.POINT(0, 0);
                Native.SIZE size = new Native.SIZE(bmp.Width, bmp.Height);
                Native.BLENDFUNCTION blend = new Native.BLENDFUNCTION();
                blend.SourceConstantAlpha = 255;
                blend.AlphaFormat = 1; // AC_SRC_ALPHA
                Native.UpdateLayeredWindow(Handle, screen, ref dst, ref size, mem, ref src, 0, ref blend, 2); // ULW_ALPHA
            }
            finally
            {
                if (was != IntPtr.Zero)
                    Native.SelectObject(mem, was);
                if (hb != IntPtr.Zero)
                    Native.DeleteObject(hb);
                Native.DeleteDC(mem);
                Native.ReleaseDC(IntPtr.Zero, screen);
                Native.Restore(old);
            }
        }
    }

    static class Native
    {
        [StructLayout(LayoutKind.Sequential)]
        public struct POINT { public int X, Y; public POINT(int x, int y) { X = x; Y = y; } }
        [StructLayout(LayoutKind.Sequential)]
        public struct SIZE { public int CX, CY; public SIZE(int x, int y) { CX = x; CY = y; } }
        [StructLayout(LayoutKind.Sequential)]
        public struct RECT { public int Left, Top, Right, Bottom; }
        [StructLayout(LayoutKind.Sequential)]
        public struct MONITORINFO { public int Size; public RECT Monitor, Work; public int Flags; }
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        public struct BLENDFUNCTION { public byte BlendOp, BlendFlags, SourceConstantAlpha, AlphaFormat; }

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);
        [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hwnd);
        [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hwnd, IntPtr hdc);
        [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr hdc);
        [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr hdc, IntPtr obj);
        [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr obj);
        [DllImport("user32.dll")] public static extern bool ReleaseCapture();
        [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hwnd, int msg, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT r);
        [DllImport("user32.dll")] public static extern IntPtr MonitorFromPoint(POINT pt, int flags);
        [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr hwnd, int flags);
        [DllImport("user32.dll")] public static extern bool GetMonitorInfo(IntPtr mon, ref MONITORINFO mi);
        [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
        [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr hwnd);

        // per-monitor aware (v2) for this thread until Restore; Windows before 10 1703 just stays as it is
        public static IntPtr Aware()
        {
            try { return SetThreadDpiAwarenessContext((IntPtr)(-4)); }
            catch (Exception) { return IntPtr.Zero; }
        }
        public static void Restore(IntPtr old)
        {
            if (old != IntPtr.Zero)
                try { SetThreadDpiAwarenessContext(old); } catch (Exception) { }
        }
        public static float DpiOf(IntPtr hwnd)
        {
            try
            {
                uint d = GetDpiForWindow(hwnd);
                if (d > 0)
                    return d;
            }
            catch (Exception) { }
            using (Graphics g = Graphics.FromHwnd(hwnd))
                return g.DpiX;
        }

        // the main screen's work area: centred, or the card margin px from the bottom-right corner
        public static Point PlaceOnPrimary(int w, int h, bool corner, int margin, int padX, int padY)
        {
            MONITORINFO mi = new MONITORINFO();
            mi.Size = Marshal.SizeOf(typeof(MONITORINFO));
            GetMonitorInfo(MonitorFromPoint(new POINT(0, 0), 1), ref mi); // MONITOR_DEFAULTTOPRIMARY
            RECT a = mi.Work;
            if (corner)
                return new Point(a.Right - w + padX - margin, a.Bottom - h + padY - margin);
            return new Point(a.Left + (a.Right - a.Left - w) / 2, a.Top + (a.Bottom - a.Top - h) / 2);
        }
    }

    // GitHub releases: the newest one, and downloading its AetherSetup.exe (size and SHA-256 checked as it comes in)
    static class GitHub
    {
        public class Release
        {
            public string Version, Tag, Notes, Page, Url, Digest;
            public long Size;
        }

        // the newest release that is not a draft or a pre-release, with its AetherSetup.exe
        public static Release Latest(int timeoutMs)
        {
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; // TLS 1.2 (GitHub needs it; .NET 4 may not default to it)
            HttpWebRequest q = (HttpWebRequest)WebRequest.Create("https://api.github.com/repos/" + Paths.Repo + "/releases/latest");
            q.UserAgent = "AetherUpdate/" + Paths.Version;
            q.Accept = "application/vnd.github+json";
            q.Timeout = timeoutMs;
            q.ReadWriteTimeout = timeoutMs;
            string json;
            using (WebResponse resp = q.GetResponse())
            using (StreamReader rd = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                json = rd.ReadToEnd();
            Dictionary<string, object> d = new System.Web.Script.Serialization.JavaScriptSerializer { MaxJsonLength = int.MaxValue }
                .Deserialize<Dictionary<string, object>>(json);
            Release r = new Release();
            r.Tag = d["tag_name"] as string ?? "";
            r.Version = r.Tag.TrimStart('v', 'V');
            r.Notes = d.ContainsKey("body") ? d["body"] as string : null;
            r.Page = d.ContainsKey("html_url") ? d["html_url"] as string : null;
            IEnumerable assets = d.ContainsKey("assets") ? d["assets"] as IEnumerable : null;
            if (assets != null)
                foreach (object o in assets)
                {
                    Dictionary<string, object> a = o as Dictionary<string, object>;
                    if (a == null || !string.Equals(a["name"] as string, "AetherSetup.exe", StringComparison.OrdinalIgnoreCase))
                        continue;
                    r.Url = a["browser_download_url"] as string;
                    r.Size = Convert.ToInt64(a["size"]);
                    r.Digest = a.ContainsKey("digest") ? a["digest"] as string : null;
                }
            if (r.Url == null)
                throw new Exception("the latest release (" + r.Tag + ") has no AetherSetup.exe");
            return r;
        }

        // 2.10.0 > 2.9.1; anything after '-' or '+' is ignored
        public static int Compare(string a, string b)
        {
            string[] x = a.Split('-', '+')[0].Split('.'), y = b.Split('-', '+')[0].Split('.');
            for (int i = 0; i < Math.Max(x.Length, y.Length); i++)
            {
                int p = 0, q = 0;
                if (i < x.Length) int.TryParse(x[i], out p);
                if (i < y.Length) int.TryParse(y[i], out q);
                if (p != q)
                    return p.CompareTo(q);
            }
            return 0;
        }

        // progress(bytes so far, total) returns false to stop
        public delegate bool Progress(long got, long total);

        // %TEMP%\AetherUpdate\AetherSetup-<version>.exe, or null when progress stopped it. Throws when the download
        // fails or does not match the release (size, and the SHA-256 GitHub lists).
        public static string Download(Release r, Progress progress)
        {
            string folder = Path.Combine(Path.GetTempPath(), "AetherUpdate");
            Directory.CreateDirectory(folder);
            foreach (string old in Directory.GetFiles(folder, "AetherSetup-*.exe"))
                try { File.Delete(old); } catch (Exception) { } // one that is running stays
            string file = Path.Combine(folder, "AetherSetup-" + r.Version + ".exe");
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
            HttpWebRequest q = (HttpWebRequest)WebRequest.Create(r.Url);
            q.UserAgent = "AetherUpdate/" + Paths.Version;
            q.Timeout = 30000;
            q.ReadWriteTimeout = 60000;
            bool done = false;
            try
            {
                using (WebResponse resp = q.GetResponse())
                using (Stream s = resp.GetResponseStream())
                using (FileStream fs = File.Create(file))
                using (SHA256 sha = SHA256.Create())
                {
                    long total = resp.ContentLength > 0 ? resp.ContentLength : r.Size, got = 0;
                    byte[] buf = new byte[81920];
                    int n;
                    while ((n = s.Read(buf, 0, buf.Length)) > 0)
                    {
                        fs.Write(buf, 0, n);
                        sha.TransformBlock(buf, 0, n, null, 0);
                        got += n;
                        if (progress != null && !progress(got, total))
                            return null;
                    }
                    sha.TransformFinalBlock(buf, 0, 0);
                    if (r.Size > 0 && got != r.Size)
                        throw new Exception("the download is incomplete (" + got + " of " + r.Size + " bytes)");
                    if (r.Digest != null && r.Digest.StartsWith("sha256:", StringComparison.OrdinalIgnoreCase))
                    {
                        string want = r.Digest.Substring(7).ToLowerInvariant();
                        string have = BitConverter.ToString(sha.Hash).Replace("-", "").ToLowerInvariant();
                        if (have != want)
                            throw new Exception("the download does not match the release (SHA-256 differs)");
                    }
                }
                done = true;
                return file;
            }
            finally
            {
                if (!done)
                    try { File.Delete(file); } catch (Exception) { }
            }
        }
    }
#endif

#if !UNINSTALL && !UPDATER
    // the setup's Atlas card: checks GitHub for a newer Aether (and hands over to it), unpacks the files to %TEMP%
    // and starts the setup window; it comes back while the choices are carried out
    partial class SplashForm : AtlasWindow
    {
        public bool Fallback;
        public string Why;        // why the plain setup is used instead of the setup window
        public bool NoUpdateCheck; // --no-update-check: this setup was handed over to, so it is the newest
        public string Error;      // update mode: why it failed (null = it worked)
        readonly string updateDir; // update mode: the install to replace (no setup window)
        string temp;
        volatile int percent;
        volatile string detail;   // the small line under the bar
        volatile bool keepThisOne; // Esc while a newer setup downloads: install this one instead
        string lineShown;
        double lineAt, barShown;

        public SplashForm(string updateDir) : this()
        {
            this.updateDir = updateDir;
            message = "Updating to Aether " + Paths.Version;
        }

        public SplashForm()
        {
            Text = "Aether Setup";
            KeyPreview = true;
            Shown += delegate { new Thread(Work) { IsBackground = true }.Start(); };
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            base.OnKeyDown(e);
            if (e.KeyCode == Keys.Escape && detail != null)
                keepThisOne = true;
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left)
                Drag();
        }

        protected override void DrawCard(Graphics g, double t, double alpha)
        {
            float cx = Atlas.CW / 2f;
            double ca = Atlas.EaseOut((t - 0.45) / 0.4) * alpha;
            Atlas.Hero(g, t, cx, 142, 168, 98, alpha);

            using (Font f = Atlas.Px(22, true))
                Atlas.Text(g, "Aether", f, Atlas.A(Atlas.Ink, Atlas.EaseOut((t - 0.8) / 0.35) * ca), cx, (float)(236 + (1 - Atlas.BE(t - 0.8)) * 10));

            // the status line springs in each time it changes; the bar springs to the progress
            string msg = message;
            if (msg != lineShown)
            {
                lineShown = msg;
                lineAt = Math.Max(t, 1.0);
            }
            double lu = t - lineAt, ba = Atlas.EaseOut((t - 1.0) / 0.3) * ca;
            if (lu >= 0)
                using (Font f = Atlas.Px(13, false))
                    Atlas.Text(g, msg, f, Atlas.A(Atlas.Dim, Atlas.EaseOut(lu / 0.2) * ca), cx, (float)(272 + (1 - Atlas.BE(lu)) * 8));
            double want = percent / 100.0;
            barShown = want < barShown ? want : barShown + (want - barShown) * 0.12;
            Atlas.Bar(g, cx, 316, 160, barShown, ba);
            string d = detail;
            using (Font f = Atlas.Px(11.5f, false))
            {
                if (d != null)
                    Atlas.Text(g, d, f, Atlas.A(Atlas.Dim, 0.8 * ba), cx, 330);
                Atlas.Text(g, "Setup · " + Paths.Version, f, Atlas.A(Atlas.Dim, 0.45 * ba), cx, 358);
            }
        }

        // a newer release on GitHub: download its setup (checked) and run that one instead. false = carry on with
        // this one (offline, nothing newer, Esc, or the download failed).
        bool HandOverToNewer()
        {
            Say("Checking for updates");
            GitHub.Release r;
            try { r = GitHub.Latest(6000); }
            catch (Exception) { return false; }
            if (r == null || GitHub.Compare(r.Version, Paths.Version) <= 0)
                return false;
            Say("Downloading Aether " + r.Version);
            percent = 0;
            detail = "Esc installs " + Paths.Version + " instead";
            string file = null;
            try
            {
                file = GitHub.Download(r, delegate (long got, long total)
                {
                    if (total > 0)
                    {
                        percent = (int)Math.Min(100, got * 100 / total);
                        detail = (got / 1048576) + " of " + (total / 1048576) + " MB · Esc installs " + Paths.Version + " instead";
                    }
                    return !keepThisOne;
                });
            }
            catch (Exception) { }
            detail = null;
            percent = 0;
            if (file == null)
                return false;
            try
            {
                Say("Starting Aether " + r.Version);
                Process.Start(new ProcessStartInfo(file, "--no-update-check") { UseShellExecute = false, WorkingDirectory = Path.GetTempPath() });
                Thread.Sleep(600);
                return true;
            }
            catch (Exception) { return false; }
        }

        // Install, and when it fails: say why and offer another go. Never the plain setup - the choices are made already
        void Carry(string plan)
        {
            string target = null;
            while (true)
            {
                try
                {
                    target = PlanTarget(plan);
                    Install(plan);
                    return;
                }
                catch (Exception ex)
                {
                    Paths.Log("install: " + ex);
                    bool again = temp != null && File.Exists(plan); // the unpacked files are still here
                    DialogResult r = MessageBox.Show("Aether could not be installed:\n" + ex.Message +
                        (again ? "\n\nClose what is using it and press Retry." : "\n\nRun AetherSetup.exe again to repair it."),
                        "Aether Setup", again ? MessageBoxButtons.RetryCancel : MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    if (again && r == DialogResult.Retry)
                        continue;
                    // the Aether that was there was stopped for this: bring it back
                    if (target != null && Paths.IsAetherInstall(target))
                        try { Process.Start(new ProcessStartInfo(Paths.Launcher(target)) { WorkingDirectory = target, UseShellExecute = false }); } catch (Exception) { }
                    return;
                }
            }
        }

        void Work()
        {
            try
            {
                if (updateDir == null && !NoUpdateCheck && HandOverToNewer())
                    return;

                Say(updateDir == null ? "Unpacking" : "Updating to Aether " + Paths.Version);
                temp = Path.Combine(Path.GetTempPath(), "AetherSetup-" + DateTime.Now.Ticks);
                Directory.CreateDirectory(temp);
                using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
                using (ZipArchive zip = new ZipArchive(s, ZipArchiveMode.Read))
                {
                    int n = zip.Entries.Count, i = 0;
                    string root = Path.GetFullPath(temp).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                    foreach (ZipArchiveEntry e in zip.Entries)
                    {
                        i++;
                        string target = Path.GetFullPath(Path.Combine(temp, e.FullName));
                        if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                            continue;
                        if (e.FullName.EndsWith("/") || e.FullName.EndsWith("\\"))
                        {
                            Directory.CreateDirectory(target);
                            continue;
                        }
                        Directory.CreateDirectory(Path.GetDirectoryName(target));
                        e.ExtractToFile(target, true);
                        percent = i * 100 / n;
                    }
                }

                if (updateDir != null)
                {
                    Update(updateDir);
                    return;
                }

                Say("Starting setup");
                string qs = Path.Combine(temp, "qs", "qsw.exe");
                string ui = Path.Combine(temp, "config", "AetherSetup.qml"); // Caelestia's config folder, so it uses its parts
                if (!File.Exists(qs) || !File.Exists(ui))
                    throw new Exception("setup files missing");
                ProcessStartInfo psi = new ProcessStartInfo(qs, "-p \"" + ui + "\"");
                psi.UseShellExecute = false;
                psi.WorkingDirectory = temp;
                psi.EnvironmentVariables["PATH"] = Path.Combine(temp, "caelestia", "lib") + ";" + Path.Combine(temp, "qs") + ";" + Environment.GetEnvironmentVariable("PATH");
                string qsDir = Path.Combine(temp, "qs");
                psi.EnvironmentVariables["QML_IMPORT_PATH"] = Path.Combine(qsDir, "qml_modules") + ";" + Path.Combine(qsDir, "shims") + ";" + Path.Combine(temp, "caelestia", "qml") + ";" + Path.Combine(qsDir, "qml");
                psi.EnvironmentVariables["QT_PLUGIN_PATH"] = Path.Combine(qsDir, "plugins");
                psi.EnvironmentVariables["AETHER_SRC"] = temp;
                string plan = Path.Combine(temp, "install-plan.json");
                // a setup window that cannot start (a graphics driver, usually) gets a second go drawn by the
                // processor; only then is it the plain setup
                for (int go = 0; go < 2; go++)
                {
                    if (go == 1)
                    {
                        Say("Starting setup another way");
                        psi.EnvironmentVariables["QSG_RHI_PREFER_SOFTWARE_RENDERER"] = "1";
                    }
                    Process p = Process.Start(psi);
                    DateTime started = DateTime.Now;
                    if (!p.WaitForExit(1500))
                        BeginInvoke((MethodInvoker)delegate { Fold(null); }); // folds away; the setup window takes over
                    p.WaitForExit();
                    Fallback = p.ExitCode != 0 && !File.Exists(plan) && (DateTime.Now - started).TotalSeconds < 20;
                    if (!Fallback)
                        break;
                    Why = "error 0x" + p.ExitCode.ToString("X8");
                    Paths.Log("the setup window ended after " + (int)(DateTime.Now - started).TotalSeconds + " s, " + Why + (go == 1 ? " (software drawing)" : ""));
                }

                // "Install" in the setup window wrote its choices here; carry them out
                if (File.Exists(plan))
                    Carry(plan);
            }
            catch (Exception ex)
            {
                Paths.Log(ex.ToString());
                if (updateDir != null)
                    Error = ex.Message;
                else
                {
                    Fallback = true;
                    Why = ex.Message;
                }
            }
            finally
            {
                // the temp copy is ours alone; the installed copy lives in the chosen folder
                try { if (temp != null && Directory.Exists(temp)) Directory.Delete(temp, true); } catch (Exception) { }
                BeginInvoke((MethodInvoker)delegate { Fold(Close); });
            }
        }
    }
#endif

#if !UNINSTALL && !UPDATER
    partial class SplashForm
    {
        string message = "Getting everything ready…";

        bool silent; // --silent: never shown, so nothing to update on screen

        // --silent: unpack to temp, then the same Install the setup window's plan runs, with fixed choices
        public static int Silent(string target)
        {
            if (string.IsNullOrEmpty(target))
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(Paths.UninstallKey))
                {
                    string had = k == null ? null : k.GetValue("InstallLocation") as string;
                    if (!string.IsNullOrEmpty(had) && Paths.IsAetherInstall(had))
                        target = had;
                }
            }
            if (string.IsNullOrEmpty(target))
                target = Paths.DefaultDir();
            SplashForm f = new SplashForm();
            f.silent = true;
            string plan = Path.Combine(Path.GetTempPath(), "aether-silent-plan-" + DateTime.Now.Ticks + ".json");
            try
            {
                f.temp = Path.Combine(Path.GetTempPath(), "AetherSetup-" + DateTime.Now.Ticks);
                SetupForm.Unpack(f.temp, null);
                File.WriteAllText(plan, "{\"target\":" + Paths.Json(Path.GetFullPath(target)) +
                    ",\"startMenu\":true,\"desktop\":false,\"autostart\":false,\"tiling\":false}");
                f.Install(plan);
                return 0;
            }
            catch (Exception ex)
            {
                try { File.WriteAllText(Path.Combine(Path.GetTempPath(), "AetherSetup-silent.log"), ex.ToString()); } catch (Exception) { }
                return 1;
            }
            finally
            {
                try { File.Delete(plan); } catch (Exception) { }
                try { if (f.temp != null && Directory.Exists(f.temp)) Directory.Delete(f.temp, true); } catch (Exception) { }
            }
        }

        void Say(string text)
        {
            if (silent)
                return;
            message = text;
            BeginInvoke((MethodInvoker)delegate { if (!Visible || Folding) Open(); });
        }

        // moves the unpacked files into place (a rename on the same drive: no second copy for Defender to scan),
        // writes the settings, makes the shortcuts and starts Aether
        static string PlanTarget(string planPath)
        {
            System.Collections.Generic.Dictionary<string, object> plan = new System.Web.Script.Serialization.JavaScriptSerializer().Deserialize<System.Collections.Generic.Dictionary<string, object>>(File.ReadAllText(planPath));
            return Path.GetFullPath((string)plan["target"]);
        }

        void Install(string planPath)
        {
            System.Web.Script.Serialization.JavaScriptSerializer js = new System.Web.Script.Serialization.JavaScriptSerializer();
            System.Collections.Generic.Dictionary<string, object> plan = js.Deserialize<System.Collections.Generic.Dictionary<string, object>>(File.ReadAllText(planPath));
            string target = Path.GetFullPath((string)plan["target"]);
            percent = 100;
            Say("Installing");

            string old = MoveIntoPlace(target);
            try { File.Delete(Path.Combine(target, "install-plan.json")); } catch (Exception) { } // came along with the temp copy

            string settings = plan.ContainsKey("settingsJson") ? plan["settingsJson"] as string : null;
            if (!string.IsNullOrEmpty(settings))
            {
                string cfg = (string)plan["configDir"];
                Directory.CreateDirectory(cfg);
                File.WriteAllText(Path.Combine(cfg, "windows.json"), settings);
            }

            Say("Making shortcuts");
            string args = "-NoProfile -ExecutionPolicy Bypass -File \"" + Path.Combine(target, "setup-ui", "finish.ps1") + "\" -Dir \"" + target + "\"" +
                " -Version " + Paths.Version + " -StartMenu " + ((bool)plan["startMenu"] ? "1" : "0") + " -Desktop " + ((bool)plan["desktop"] ? "1" : "0") + " -Autostart " + ((bool)plan["autostart"] ? "1" : "0");
            Process fin = Process.Start(new ProcessStartInfo("powershell.exe", args) { CreateNoWindow = true, UseShellExecute = false });
            fin.WaitForExit();

            // Aether as the whole desktop: no Explorer from the next sign-in; and, if asked, no Windows sign-in page
            // (one UAC prompt and the password, in AetherSignIn.exe)
            if (plan.ContainsKey("fullDesktop") && (bool)plan["fullDesktop"])
            {
                Say("Making Aether your desktop");
                FullDesktop.Shell(target, true);
                if (plan.ContainsKey("signInLock") && (bool)plan["signInLock"])
                {
                    Say("Sign-in: waiting for your password");
                    FullDesktop.AutoLogon(target, true);
                }
            }

            if ((bool)plan["tiling"])
                Process.Start(new ProcessStartInfo("cmd.exe", "/c start \"AetherWM\" powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"" +
                    Path.Combine(target, "extras", "aether-tiling", "build-aether-tiling.ps1") + "\" -Yes") { UseShellExecute = false });

            if (!silent)
            {
                Say("Starting Aether");
                Process.Start(new ProcessStartInfo(Paths.Launcher(target)) { WorkingDirectory = target, UseShellExecute = false });
            }

            // the previous install (only if it really was one) goes once Aether is running from the new one
            if (old != null && Paths.IsAetherInstall(old))
                try { Directory.Delete(old, true); } catch (Exception) { }
            if (!silent)
                Thread.Sleep(1500);
        }

        // stops Aether in target, moves the old install aside (returned, or null) and the unpacked temp copy into its
        // place. If the new copy cannot go in, the old one is put back and it throws.
        string MoveIntoPlace(string target)
        {
            Paths.StopRunning(target);
            string old = null;
            if (Directory.Exists(target) && Directory.EnumerateFileSystemEntries(target).GetEnumerator().MoveNext())
            {
                // only ever replace an Aether Shell install - never a folder that belongs to something else
                if (!Paths.IsAetherInstall(target))
                    throw new Exception(target + " already holds another program - pick an empty folder.");
                old = target + ".old-" + DateTime.Now.Ticks;
                // Aether's watcher (Aether.exe --watch) leaves a moment after the shell: give it time
                Exception last = null;
                for (int i = 0; i < 40; i++)
                {
                    try { Directory.Move(target, old); last = null; break; }
                    catch (IOException e) { last = e; Thread.Sleep(250); }
                    catch (UnauthorizedAccessException e) { last = e; Thread.Sleep(250); }
                }
                if (last != null)
                    throw new Exception("a program is still using files in " + target + " (" + last.Message + ")");
            }
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            bool moved = false;
            for (int i = 0; i < 20 && !moved; i++)
            {
                try { Directory.Move(temp, target); moved = true; }
                catch (IOException) { Thread.Sleep(250); } // the setup window may still hold its files for a moment
            }
            if (!moved)
            {
                // another drive: copy once, then the temp copy is removed in finally
                Say("Copying to the other drive…");
                Process rc = Process.Start(new ProcessStartInfo("robocopy.exe", "\"" + temp + "\" \"" + target + "\" /E /MT:16 /NFL /NDL /NJH /NJS /NP") { CreateNoWindow = true, UseShellExecute = false });
                rc.WaitForExit();
                if (rc.ExitCode >= 8)
                {
                    // put the old install back so Aether still works: two try blocks, because a locked file left in
                    // the partial copy must not stop the move back
                    if (old != null)
                    {
                        try { if (Directory.Exists(target)) Directory.Delete(target, true); } catch (Exception) { }
                        try { if (Directory.Exists(old)) Directory.Move(old, target); } catch (Exception) { }
                    }
                    if (old != null && Directory.Exists(old))
                        throw new Exception("copy failed - your previous install is still in " + old);
                    throw new Exception("copy failed");
                }
            }
            else
            {
                temp = null; // it is the installed copy now
            }
            return old;
        }

        // update mode: the new program into an existing install. Shortcuts, autostart and settings stay as they are;
        // AetherWM's build lives outside the folder (%LOCALAPPDATA%\AetherShell\aetherwm) and stays too.
        void Update(string target)
        {
            percent = 100;
            Say("Closing Aether");
            string old;
            try
            {
                old = MoveIntoPlace(target);
            }
            catch (Exception)
            {
                // Aether was stopped for the update: bring the old one back before reporting
                if (Paths.IsAetherInstall(target))
                    try { Process.Start(new ProcessStartInfo(Paths.Launcher(target)) { WorkingDirectory = target, UseShellExecute = false }); } catch (Exception) { }
                throw;
            }

            Paths.WriteAppsEntry(target);
            Paths.RenameLauncher(target);
            Paths.Terminal(target, false);

            Say("Starting Aether " + Paths.Version);
            Process.Start(new ProcessStartInfo(Paths.Launcher(target)) { WorkingDirectory = target, UseShellExecute = false });
            if (old != null && Paths.IsAetherInstall(old))
                try { Directory.Delete(old, true); } catch (Exception) { }
            Thread.Sleep(1500);
        }
    }
#endif

    static class Theme
    {
        public static readonly Color Back = Color.FromArgb(17, 19, 24);
        public static readonly Color Card = Color.FromArgb(29, 32, 40);
        public static readonly Color Text = Color.FromArgb(226, 226, 233);
        public static readonly Color Sub = Color.FromArgb(160, 163, 175);
        public static readonly Color Accent = Color.FromArgb(178, 197, 255);
        public static readonly Color OnAccent = Color.FromArgb(24, 46, 96);

        public static Button MakeButton(string text, bool primary)
        {
            Button b = new Button();
            b.Text = text;
            b.FlatStyle = FlatStyle.Flat;
            b.FlatAppearance.BorderSize = 0;
            b.BackColor = primary ? Accent : Card;
            b.ForeColor = primary ? OnAccent : Text;
            b.Font = new Font("Segoe UI Semibold", 10f);
            b.Height = 38;
            b.Width = 150;
            b.Cursor = Cursors.Hand;
            return b;
        }

        public static Label MakeLabel(string text, float size, Color color, bool bold)
        {
            Label l = new Label();
            l.Text = text;
            l.AutoSize = true;
            l.ForeColor = color;
            l.BackColor = Color.Transparent;
            l.Font = new Font(bold ? "Segoe UI Semibold" : "Segoe UI", size);
            return l;
        }

        public static CheckBox MakeCheck(string text, bool on)
        {
            CheckBox c = new CheckBox();
            c.Text = text;
            c.Checked = on;
            c.AutoSize = true;
            c.ForeColor = Text;
            c.Font = new Font("Segoe UI", 10f);
            c.FlatStyle = FlatStyle.Flat;
            return c;
        }
    }

    static class Paths
    {
        public const string AppName = "Aether Shell"; // not "Aether": another program uses that name
        public const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\AetherShell"; // not "Aether": another program uses it
        public const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        public const string Version = "2.5.2";        // this build; releases are tagged v<Version> on GitHub
        public const string Repo = "crszy/Aether";    // where AetherUpdate.exe looks for new releases

        // a folder that really is an Aether install (the only kind setup replaces or uninstall removes)
        public static bool IsAetherInstall(string dir)
        {
            return File.Exists(Launcher(dir)) && File.Exists(Path.Combine(dir, "qs", "qs.exe"));
        }

        // Aether's launcher: Aether.exe; installs up to 2.4.9 only have it under its old name, Caelestia.exe (which
        // still ships, and hands over to Aether.exe, for shortcuts and sign-in settings made back then)
        public static string Launcher(string dir)
        {
            string exe = Path.Combine(dir, "Aether.exe"), was = Path.Combine(dir, "Caelestia.exe");
            return !File.Exists(exe) && File.Exists(was) ? was : exe;
        }

        // what went wrong in setup, for a bug report: %TEMP%\AetherSetup.log
        public static void Log(string text)
        {
            try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "AetherSetup.log"), DateTime.Now.ToString("s") + " " + Version + " " + text + Environment.NewLine); }
            catch (Exception) { }
        }

        // after an update from the Caelestia.exe days: the shortcuts and the start-with-Windows entry that exist name Aether.exe
        public static void RenameLauncher(string dir)
        {
            string exe = Path.Combine(dir, "Aether.exe"), was = Path.Combine(dir, "Caelestia.exe");
            if (!File.Exists(exe)) return;
            try
            {
                using (RegistryKey run = Registry.CurrentUser.OpenSubKey(RunKey, true))
                {
                    string v = run == null ? null : run.GetValue("Caelestia") as string;
                    if (v != null && string.Equals(v.Trim().Trim('"'), was, StringComparison.OrdinalIgnoreCase))
                        run.SetValue("Caelestia", "\"" + exe + "\"");
                }
                string main = Path.Combine(StartMenuDir(), "Aether Shell.lnk"), set = Path.Combine(StartMenuDir(), "Aether Shell settings.lnk");
                if (File.Exists(main)) Shortcut(main, exe, "", exe, "Aether Shell - Linux shells on Windows");
                if (File.Exists(set)) Shortcut(set, exe, "--settings", exe, "Aether Shell settings");
                if (File.Exists(DesktopLink())) Shortcut(DesktopLink(), exe, "", exe, "Aether Shell - Linux shells on Windows");
            }
            catch (Exception) { }
        }

        // aether's Linux tools from any terminal (bin\install-path.ps1): bin on the user PATH, Hyprland's environment,
        // the PowerShell profile hook. remove = undo it (uninstall). Best effort: setup never fails on it
        public static void Terminal(string dir, bool remove)
        {
            string script = Path.Combine(dir, "bin", "install-path.ps1");
            if (!File.Exists(script)) return;
            try
            {
                Process p = Process.Start(new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\" -Dir \"" + dir + "\"" + (remove ? " -Remove" : ""))
                    { CreateNoWindow = true, UseShellExecute = false, WorkingDirectory = Path.GetTempPath() });
                p.WaitForExit(30000);
            }
            catch (Exception) { }
        }

        // the Settings > Apps entry (keeps what is there, sets the version and location)
        public static void WriteAppsEntry(string dir)
        {
            string exe = Launcher(dir);
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(UninstallKey))
            {
                k.SetValue("DisplayName", "Aether Shell");
                k.SetValue("DisplayIcon", exe);
                k.SetValue("DisplayVersion", Version);
                k.SetValue("Publisher", "Aether Shell");
                k.SetValue("InstallLocation", dir);
                k.SetValue("UninstallString", "\"" + Path.Combine(dir, "AetherUninstall.exe") + "\"");
                k.SetValue("NoModify", 1, RegistryValueKind.DWord);
                k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            }
        }

        public static string DefaultDir()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", AppName);
        }
        public static string StartMenuDir()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), AppName);
        }
        public static string DesktopLink()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), AppName + ".lnk");
        }
        public static string ConfigDir()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "caelestia");
        }

        public static void Shortcut(string link, string target, string args, string icon, string description)
        {
            Type t = Type.GetTypeFromProgID("WScript.Shell");
            object shell = Activator.CreateInstance(t);
            object sc = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { link });
            Type st = sc.GetType();
            st.InvokeMember("TargetPath", BindingFlags.SetProperty, null, sc, new object[] { target });
            st.InvokeMember("Arguments", BindingFlags.SetProperty, null, sc, new object[] { args ?? "" });
            st.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, sc, new object[] { Path.GetDirectoryName(target) });
            st.InvokeMember("IconLocation", BindingFlags.SetProperty, null, sc, new object[] { icon + ",0" });
            st.InvokeMember("Description", BindingFlags.SetProperty, null, sc, new object[] { description });
            st.InvokeMember("Save", BindingFlags.InvokeMethod, null, sc, null);
        }

        // does anything of Aether run from that folder (the shell, or the watcher that would start it again)?
        static bool RunsFrom(string dir)
        {
            string root = Path.GetFullPath(dir).TrimEnd('\\') + "\\";
            bool found = false;
            foreach (string name in new string[] { "qsw", "Aether", "Caelestia" })
                foreach (Process p in Process.GetProcessesByName(name))
                {
                    try { found = found || p.MainModule.FileName.StartsWith(root, StringComparison.OrdinalIgnoreCase); }
                    catch (System.ComponentModel.Win32Exception) { found = true; } // runs as administrator, cannot be read: ask
                    catch (Exception) { }                                          // gone already
                    finally { p.Dispose(); }
                }
            return found;
        }

        // asks a running Aether in that folder to quit (its files are in use while it runs). Only then: "--stop" stops
        // the one shell that runs, also when that is another copy
        public static void StopRunning(string dir)
        {
            string launcher = Launcher(dir);
            if (!File.Exists(launcher))
                return;
            try
            {
                Process p = !RunsFrom(dir) ? null : Process.Start(new ProcessStartInfo(launcher, "--stop") { UseShellExecute = false, CreateNoWindow = true });
                if (p != null)
                    p.WaitForExit(15000);
            }
            catch (Exception) { }
            // the update watcher of that install holds AetherUpdate.exe open: end it too (not this process)
            int me = Process.GetCurrentProcess().Id;
            string full = Path.GetFullPath(Path.Combine(dir, "AetherUpdate.exe"));
            foreach (Process u in Process.GetProcessesByName("AetherUpdate"))
            {
                try
                {
                    if (u.Id != me && string.Equals(u.MainModule.FileName, full, StringComparison.OrdinalIgnoreCase))
                    {
                        u.Kill();
                        u.WaitForExit(5000);
                    }
                }
                catch (Exception) { }
                finally { u.Dispose(); }
            }
            Thread.Sleep(1500);
        }

        public static string Json(string s)
        {
            return "\"" + s.Replace("\\", "/").Replace("\"", "\\\"") + "\"";
        }
    }

    // a dark, borderless-looking window with a header
    class AetherForm : Form
    {
        protected Panel Body;

        public AetherForm(string title, string subtitle)
        {
            Text = title;
            BackColor = Theme.Back;
            ForeColor = Theme.Text;
            // a dialog frame: tiling window managers (AetherWM, komorebi) float it instead of tiling it full width
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(640, 460);
            Font = new Font("Segoe UI", 10f);
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch (Exception) { }

            Label head = Theme.MakeLabel(title, 22f, Theme.Text, true);
            head.Location = new Point(32, 26);
            Controls.Add(head);
            Label sub = Theme.MakeLabel(subtitle, 10.5f, Theme.Sub, false);
            sub.Location = new Point(35, 72);
            sub.MaximumSize = new Size(570, 0);
            Controls.Add(sub);

            Body = new Panel();
            // below the subtitle however many lines it wraps to
            Body.Location = new Point(32, Math.Max(116, 72 + sub.GetPreferredSize(new Size(570, 0)).Height + 16));
            Body.Size = new Size(576, 320);
            Body.BackColor = Theme.Back;
            Controls.Add(Body);
        }
    }

#if !UNINSTALL && !UPDATER
    class SetupForm : AetherForm
    {
        TextBox dirBox;
        CheckBox startMenu, desktop, autostart;
        ProgressBar bar;
        Label status;
        Button install, browse, open;
        string installedDir;

        public SetupForm() : this(null) { }

        // why = the setup window could not start: say so, rather than just looking like an old installer
        public SetupForm(string why) : base("Aether", (why == null ? "" : "The full setup window could not start here (" + why + "), so this is the plain one. It installs the same Aether.\n") + "Linux desktop shells on Windows - Caelestia, end-4, DankMaterial, Noctalia, Zenith, Ryoku, serpantinum, DarkShadowShell and Debian GNOME.\nAfter installing you pick your look, your bars and your title bars.")
        {
            Label where = Theme.MakeLabel("Install to", 10f, Theme.Sub, false);
            where.Location = new Point(0, 0);
            Body.Controls.Add(where);

            dirBox = new TextBox();
            dirBox.Text = Paths.DefaultDir();
            dirBox.Location = new Point(0, 24);
            dirBox.Width = 440;
            dirBox.BackColor = Theme.Card;
            dirBox.ForeColor = Theme.Text;
            dirBox.BorderStyle = BorderStyle.FixedSingle;
            dirBox.Font = new Font("Segoe UI", 10.5f);
            Body.Controls.Add(dirBox);

            browse = Theme.MakeButton("Browse…", false);
            browse.Location = new Point(452, 21);
            browse.Width = 124;
            browse.Height = 32;
            browse.Click += delegate
            {
                using (FolderBrowserDialog d = new FolderBrowserDialog())
                {
                    d.SelectedPath = dirBox.Text;
                    if (d.ShowDialog(this) == DialogResult.OK)
                        dirBox.Text = Path.Combine(d.SelectedPath, Paths.AppName);
                }
            };
            Body.Controls.Add(browse);

            startMenu = Theme.MakeCheck("Start menu shortcut", true);
            startMenu.Location = new Point(0, 74);
            Body.Controls.Add(startMenu);
            desktop = Theme.MakeCheck("Desktop shortcut", false);
            desktop.Location = new Point(0, 104);
            Body.Controls.Add(desktop);
            autostart = Theme.MakeCheck("Start Aether when I sign in", false);
            autostart.Location = new Point(0, 134);
            Body.Controls.Add(autostart);

            Label note = Theme.MakeLabel("For this Windows user only - no administrator needed. Your settings stay in %USERPROFILE%\\.config\\caelestia.", 9f, Theme.Sub, false);
            note.Location = new Point(0, 176);
            note.MaximumSize = new Size(570, 0);
            Body.Controls.Add(note);

            bar = new ProgressBar();
            bar.Location = new Point(0, 224);
            bar.Size = new Size(576, 8);
            bar.Style = ProgressBarStyle.Continuous;
            bar.Visible = false;
            Body.Controls.Add(bar);

            status = Theme.MakeLabel("", 9.5f, Theme.Sub, false);
            status.Location = new Point(0, 240);
            Body.Controls.Add(status);

            install = Theme.MakeButton("Install", true);
            install.Location = new Point(426, 276);
            install.Click += delegate { Start(); };
            Body.Controls.Add(install);

            open = Theme.MakeButton("Open Aether", true);
            open.Location = new Point(426, 276);
            open.Visible = false;
            open.Click += delegate
            {
                try { Process.Start(new ProcessStartInfo(Paths.Launcher(installedDir)) { WorkingDirectory = installedDir }); } catch (Exception) { }
                Close();
            };
            Body.Controls.Add(open);

            AcceptButton = install;
        }

        void Start()
        {
            string dir = dirBox.Text.Trim();
            if (dir.Length == 0)
                return;
            install.Enabled = browse.Enabled = dirBox.Enabled = startMenu.Enabled = desktop.Enabled = autostart.Enabled = false;
            bar.Visible = true;
            bool sm = startMenu.Checked, dt = desktop.Checked, au = autostart.Checked;
            Thread t = new Thread(delegate () { Work(dir, sm, dt, au); });
            t.IsBackground = true;
            t.Start();
        }

        // unpacks the payload into dir (never outside it); form = progress, or null
        public static void Unpack(string dir, SetupForm form)
        {
            Directory.CreateDirectory(dir);
            using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
            using (ZipArchive zip = new ZipArchive(s, ZipArchiveMode.Read))
            {
                int n = zip.Entries.Count, i = 0;
                string root = Path.GetFullPath(dir).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                foreach (ZipArchiveEntry e in zip.Entries)
                {
                    i++;
                    string target = Path.GetFullPath(Path.Combine(dir, e.FullName));
                    if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                        continue;
                    if (e.FullName.EndsWith("/") || e.FullName.EndsWith("\\"))
                    {
                        Directory.CreateDirectory(target);
                        continue;
                    }
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    e.ExtractToFile(target, true);
                    if (form != null && i % 40 == 0)
                        form.Say("Unpacking… " + e.Name, 2 + i * 88 / n);
                }
            }
        }

        void Say(string text, int percent)
        {
            BeginInvoke((MethodInvoker)delegate
            {
                status.Text = text;
                if (percent >= 0)
                    bar.Value = Math.Max(0, Math.Min(100, percent));
            });
        }

        void Work(string dir, bool sm, bool dt, bool au)
        {
            try
            {
                Say("Closing Aether if it is running…", 0);
                Paths.StopRunning(dir);

                Say("Unpacking…", 1);
                Unpack(dir, this);

                Say("Shortcuts…", 92);
                string exe = Paths.Launcher(dir);
                if (sm)
                {
                    Directory.CreateDirectory(Paths.StartMenuDir());
                    Paths.Shortcut(Path.Combine(Paths.StartMenuDir(), "Aether Shell.lnk"), exe, "", exe, "Aether - Linux shells on Windows");
                    Paths.Shortcut(Path.Combine(Paths.StartMenuDir(), "Aether Shell settings.lnk"), exe, "--settings", exe, "Aether settings");
                    string un = Path.Combine(dir, "AetherUninstall.exe");
                    if (File.Exists(un))
                        Paths.Shortcut(Path.Combine(Paths.StartMenuDir(), "Uninstall Aether Shell.lnk"), un, "", un, "Remove Aether");
                    string upd = Path.Combine(dir, "AetherUpdate.exe");
                    if (File.Exists(upd))
                        Paths.Shortcut(Path.Combine(Paths.StartMenuDir(), "Check for Aether updates.lnk"), upd, "--now", exe, "Check for a new version of Aether");
                }
                if (dt)
                    Paths.Shortcut(Paths.DesktopLink(), exe, "", exe, "Aether - Linux shells on Windows");
                using (RegistryKey run = Registry.CurrentUser.CreateSubKey(Paths.RunKey))
                {
                    if (au)
                        run.SetValue("Caelestia", "\"" + exe + "\"");
                }

                // Settings > Apps entry
                Paths.WriteAppsEntry(dir);
                Paths.Terminal(dir, false);

                // first start: the "Make it yours" setup, with the video behind the settings. An existing
                // windows.json (someone who already uses Caelestia/Aether) is left exactly as it is.
                Directory.CreateDirectory(Paths.ConfigDir());
                string wj = Path.Combine(Paths.ConfigDir(), "windows.json");
                if (!File.Exists(wj))
                {
                    string video = Path.Combine(dir, "media", "aether-background.mp4");
                    File.WriteAllText(wj, "{\n    \"setupPending\": true,\n    \"settingsStyle\": \"aether\",\n    \"riceBackground\": " +
                        (File.Exists(video) ? Paths.Json(video) : "\"\"") + ",\n    \"riceDim\": 0.35\n}\n");
                }

                installedDir = dir;
                BeginInvoke((MethodInvoker)delegate
                {
                    bar.Value = 100;
                    status.Text = "Installed. Open Aether to pick your look.";
                    install.Visible = false;
                    open.Visible = true;
                    AcceptButton = open;
                });
            }
            catch (Exception ex)
            {
                BeginInvoke((MethodInvoker)delegate
                {
                    status.Text = "Install failed: " + ex.Message;
                    status.ForeColor = Color.FromArgb(255, 180, 171);
                    install.Enabled = browse.Enabled = dirBox.Enabled = true;
                });
            }
        }
    }
#elif UNINSTALL
    class UninstallForm : AetherForm
    {
        Label status;
        Button remove;

        public UninstallForm() : base("Remove Aether", "Removes the program, its shortcuts and its Settings > Apps entry.\nYour settings in %USERPROFILE%\\.config\\caelestia are kept.")
        {
            status = Theme.MakeLabel("", 10f, Theme.Sub, false);
            status.Location = new Point(0, 10);
            status.MaximumSize = new Size(570, 0);
            Body.Controls.Add(status);

            remove = Theme.MakeButton("Remove", true);
            remove.Location = new Point(426, 276);
            remove.Click += delegate { Remove(); };
            Body.Controls.Add(remove);

            Button cancel = Theme.MakeButton("Cancel", false);
            cancel.Location = new Point(266, 276);
            cancel.Click += delegate { Close(); };
            Body.Controls.Add(cancel);
        }

        void Remove()
        {
            remove.Enabled = false;
            string dir = Path.GetDirectoryName(Application.ExecutablePath);
            status.Text = "Closing Aether…";
            Refresh();
            // Aether as the whole desktop: Explorer back, and Windows' own sign-in (before the files go)
            FullDesktop.Undo(dir);
            Paths.StopRunning(dir);
            Paths.Terminal(dir, true);
            try { if (Directory.Exists(Paths.StartMenuDir()))Directory.Delete(Paths.StartMenuDir(), true); } catch (Exception) { }
            try { if (File.Exists(Paths.DesktopLink())) File.Delete(Paths.DesktopLink()); } catch (Exception) { }
            try
            {
                using (RegistryKey run = Registry.CurrentUser.OpenSubKey(Paths.RunKey, true))
                {
                    if (run != null && run.GetValue("Caelestia") != null)
                        run.DeleteValue("Caelestia");
                }
                Registry.CurrentUser.DeleteSubKeyTree(Paths.UninstallKey, false);
            }
            catch (Exception) { }

            // the install folder goes once this window has closed (this exe lives in it); only a folder that
            // really is an Aether install (Aether.exe + qs\qs.exe inside) is removed
            if (Paths.IsAetherInstall(dir))
            {
                ProcessStartInfo psi = new ProcessStartInfo("cmd.exe", "/c ping -n 3 127.0.0.1 >nul & rmdir /s /q \"" + dir + "\"");
                psi.CreateNoWindow = true;
                psi.UseShellExecute = false;
                psi.WorkingDirectory = Path.GetTempPath();
                Process.Start(psi);
            }
            status.Text = "Aether is removed.";
            remove.Visible = false;
        }
    }
#endif

#if !UPDATER
    // Aether as the whole desktop, like Hyprland on Linux: no Explorer (Winlogon Shell = "Aether.exe --session",
    // config\assets\aether-session.ps1), and - when you also want it - no Windows sign-in page: Windows signs you in by
    // itself (autologon) and Aether's own lock screen comes up at once, checking your Windows password.
    // Autologon is machine-wide and needs administrator, so only AetherSignIn.exe asks for it; the password you type
    // there is checked with Windows and kept as Windows keeps it for autologon (an LSA secret, as Sysinternals
    // Autologon does), never in a file or the registry. The mark that the launcher locks at sign-in is per user:
    // %LOCALAPPDATA%\AetherShell\lock-at-signin.
    static class FullDesktop
    {
        public static string LockMark()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AetherShell", "lock-at-signin");
        }

        // config\assets\aether-session.ps1 -Enable / -Disable (Winlogon Shell, this user only)
        public static void Shell(string dir, bool on)
        {
            string script = Path.Combine(dir, "config", "assets", "aether-session.ps1");
            if (!File.Exists(script)) return;
            try
            {
                Process p = Process.Start(new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\" " + (on ? "-Enable" : "-Disable"))
                    { CreateNoWindow = true, UseShellExecute = false, WorkingDirectory = Path.GetTempPath() });
                p.WaitForExit(30000);
            }
            catch (Exception) { }
        }

        // AetherSignIn.exe as administrator (one UAC prompt): "--on DOMAIN\user" asks for the password, "--off" undoes
        // it. true = it was done (false: UAC or the password box was cancelled)
        public static bool AutoLogon(string dir, bool on)
        {
            string exe = Path.Combine(dir, "AetherSignIn.exe");
            if (!File.Exists(exe)) return false;
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(exe, on ? "--on \"" + Environment.UserDomainName + "\\" + Environment.UserName + "\"" : "--off");
                psi.UseShellExecute = true;
                psi.Verb = "runas";
                Process p = Process.Start(psi);
                p.WaitForExit();
                if (p.ExitCode != 0) return false;
            }
            catch (Exception) { return false; } // UAC declined
            try
            {
                if (on) { Directory.CreateDirectory(Path.GetDirectoryName(LockMark())); File.WriteAllText(LockMark(), ""); }
                else if (File.Exists(LockMark())) File.Delete(LockMark());
            }
            catch (Exception) { }
            return true;
        }

        public static bool LockAtSignIn() { return File.Exists(LockMark()); }

        // do you sign in to a copy of Aether in another folder? Then the sign-in is that copy's, not this one's
        static bool SignInIsAnotherCopy(string dir)
        {
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows NT\CurrentVersion\Winlogon"))
            {
                string shell = (k == null ? null : k.GetValue("Shell") as string) ?? "";
                return shell.EndsWith("--session", StringComparison.OrdinalIgnoreCase) &&
                    !shell.TrimStart('"').StartsWith(Path.GetFullPath(dir).TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase);
            }
        }

        // uninstall / back to Explorer: everything the full desktop changed goes back
        public static void Undo(string dir)
        {
            if (SignInIsAnotherCopy(dir)) return;
            if (LockAtSignIn() && !AutoLogon(dir, false))
                MessageBox.Show("Windows still signs you in by itself (autologon), and Aether is no longer there to lock the screen.\n\n" +
                    "Turn it off: run netplwiz and tick \"Users must enter a user name and password\", or run AetherSignIn.exe --off as administrator before removing Aether.",
                    "Aether", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            Shell(dir, false);
        }
    }
#endif

#if SIGNIN
    // AetherSignIn.exe
    //   (no argument)          shows whether Windows signs you in to Aether by itself, with a button to turn it on/off
    //   --on DOMAIN\user       (as administrator) asks for that user's password, checks it, turns autologon on
    //   --off                  (as administrator) turns autologon off and forgets the password
    static class SignIn
    {
        const string Winlogon = @"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon";

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool LogonUserW(string user, string domain, IntPtr password, int type, int provider, out IntPtr token);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

        [StructLayout(LayoutKind.Sequential)]
        struct LsaString { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }
        [StructLayout(LayoutKind.Sequential)]
        struct LsaObjectAttributes { public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public uint Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService; }
        [DllImport("advapi32.dll")] static extern uint LsaOpenPolicy(IntPtr system, ref LsaObjectAttributes attributes, uint access, out IntPtr policy);
        [DllImport("advapi32.dll")] static extern uint LsaStorePrivateData(IntPtr policy, ref LsaString key, ref LsaString data);
        [DllImport("advapi32.dll", EntryPoint = "LsaStorePrivateData")] static extern uint LsaClearPrivateData(IntPtr policy, ref LsaString key, IntPtr data);
        [DllImport("advapi32.dll")] static extern uint LsaClose(IntPtr policy);
        [DllImport("advapi32.dll")] static extern int LsaNtStatusToWinError(uint status);

        public static void Run(string[] args)
        {
            if (args.Length >= 1 && args[0] == "--off")
            {
                Environment.ExitCode = Off() ? 0 : 1;
                return;
            }
            if (args.Length >= 1 && args[0] == "--on")
            {
                string who = args.Length >= 2 ? args[1] : Environment.UserDomainName + "\\" + Environment.UserName;
                PasswordForm f = new PasswordForm(who);
                Application.Run(f);
                Environment.ExitCode = f.Done ? 0 : 1;
                return;
            }
            Application.Run(new StatusForm());
        }

        public static bool IsOn()
        {
            using (RegistryKey k = Registry.LocalMachine.OpenSubKey(Winlogon))
                return k != null && (k.GetValue("AutoAdminLogon") as string) == "1";
        }

        static void Split(string who, out string domain, out string user)
        {
            int i = who.IndexOf('\\');
            domain = i < 0 ? Environment.MachineName : who.Substring(0, i);
            user = i < 0 ? who : who.Substring(i + 1);
        }

        // null = right password; else what is wrong
        public static string Check(string who, string password)
        {
            string domain, user;
            Split(who, out domain, out user);
            IntPtr pw = Marshal.StringToHGlobalUni(password);
            try
            {
                IntPtr token;
                if (LogonUserW(user, domain, pw, 2 /* interactive */, 0, out token)) { CloseHandle(token); return null; }
                int err = Marshal.GetLastWin32Error();
                if (err == 1327 && password.Length == 0) return null;   // an account with no password: Windows signs in to it anyway
                // 1385 (ERROR_LOGON_TYPE_NOT_GRANTED): the password may be right, but Windows would refuse the
                // automatic sign-in, so do not pretend it was accepted
                if (err == 1385) return "Windows will not let " + who + " sign in automatically (interactive sign-in is not granted to it). Pick another account.";
                if (err == 1326) return "That is not the password for " + who + ".";
                return "Windows did not accept it (" + new Win32Exception(err).Message + ").";
            }
            finally
            {
                // wipe the copy we made
                byte[] zero = new byte[(password.Length + 1) * 2];
                Marshal.Copy(zero, 0, pw, zero.Length);
                Marshal.FreeHGlobal(pw);
            }
        }

        static uint StoreSecret(string value)
        {
            LsaObjectAttributes oa = new LsaObjectAttributes();
            oa.Length = Marshal.SizeOf(typeof(LsaObjectAttributes));
            IntPtr policy;
            uint st = LsaOpenPolicy(IntPtr.Zero, ref oa, 0x20 /* POLICY_CREATE_SECRET */, out policy);
            if (st != 0) return st;
            LsaString key = new LsaString();
            key.Buffer = Marshal.StringToHGlobalUni("DefaultPassword");
            key.Length = (ushort)("DefaultPassword".Length * 2);
            key.MaximumLength = (ushort)(key.Length + 2);
            try
            {
                if (value == null)
                    return LsaClearPrivateData(policy, ref key, IntPtr.Zero);
                LsaString data = new LsaString();
                data.Buffer = Marshal.StringToHGlobalUni(value);
                data.Length = (ushort)(value.Length * 2);
                data.MaximumLength = (ushort)(data.Length + 2);
                try { return LsaStorePrivateData(policy, ref key, ref data); }
                finally
                {
                    Marshal.Copy(new byte[data.MaximumLength], 0, data.Buffer, data.MaximumLength);
                    Marshal.FreeHGlobal(data.Buffer);
                }
            }
            finally
            {
                Marshal.FreeHGlobal(key.Buffer);
                LsaClose(policy);
            }
        }

        // null = done
        public static string On(string who, string password)
        {
            string domain, user;
            Split(who, out domain, out user);
            uint st = StoreSecret(password);
            if (st != 0) return "Windows would not keep the password (" + new Win32Exception(LsaNtStatusToWinError(st)).Message + ").";
            using (RegistryKey k = Registry.LocalMachine.CreateSubKey(Winlogon))
            {
                k.SetValue("DefaultUserName", user);
                k.SetValue("DefaultDomainName", domain);
                if (k.GetValue("DefaultPassword") != null) k.DeleteValue("DefaultPassword");   // never in plain text
                if (k.GetValue("AutoLogonCount") != null) k.DeleteValue("AutoLogonCount");     // not just a few times
                k.SetValue("AutoAdminLogon", "1");
            }
            return null;
        }

        public static bool Off()
        {
            try
            {
                using (RegistryKey k = Registry.LocalMachine.CreateSubKey(Winlogon))
                {
                    k.SetValue("AutoAdminLogon", "0");
                    if (k.GetValue("DefaultPassword") != null) k.DeleteValue("DefaultPassword");
                }
                uint st = StoreSecret(null);
                return st == 0 || LsaNtStatusToWinError(st) == 2;   // 2: there was none
            }
            catch (Exception) { return false; }
        }

        class PasswordForm : AetherForm
        {
            public bool Done;
            readonly string who;
            TextBox box;
            Label status;
            Button ok;

            public PasswordForm(string who) : base("Sign in to Aether",
                "Windows will sign " + who + " in by itself when the PC starts, and Aether's lock screen comes up a moment later. " +
                "Type your Windows password once here: Windows checks it and keeps it the way it keeps every automatic sign-in " +
                "(an LSA secret). Aether never writes it to a file or sends it anywhere.")
            {
                this.who = who;
                ClientSize = new Size(640, Body.Top + 196);
                Label l = Theme.MakeLabel("Windows password for " + who, 10f, Theme.Sub, false);
                l.Location = new Point(0, 8);
                Body.Controls.Add(l);
                box = new TextBox();
                box.UseSystemPasswordChar = true;
                box.Location = new Point(0, 34);
                box.Width = 576;
                box.BackColor = Theme.Card;
                box.ForeColor = Theme.Text;
                box.BorderStyle = BorderStyle.FixedSingle;
                box.Font = new Font("Segoe UI", 11f);
                Body.Controls.Add(box);
                status = Theme.MakeLabel("A PIN or a face/fingerprint is not enough here: it has to be the password.", 9.5f, Theme.Sub, false);
                status.Location = new Point(0, 74);
                status.MaximumSize = new Size(570, 0);
                Body.Controls.Add(status);
                ok = Theme.MakeButton("Turn it on", true);
                ok.Location = new Point(426, 140);
                ok.Click += delegate { Apply(); };
                Body.Controls.Add(ok);
                Button cancel = Theme.MakeButton("Not now", false);
                cancel.Location = new Point(266, 140);
                cancel.Click += delegate { Close(); };
                Body.Controls.Add(cancel);
                AcceptButton = ok;
                Shown += delegate { Activate(); box.Focus(); };
            }

            void Apply()
            {
                ok.Enabled = false;
                string pw = box.Text;
                string err = Check(who, pw);
                if (err == null) err = On(who, pw);
                pw = null;
                if (err == null)
                {
                    box.Text = "";
                    Done = true;
                    Close();
                    return;
                }
                status.Text = err;
                status.ForeColor = Color.FromArgb(255, 180, 171);
                box.SelectAll();
                box.Focus();
                ok.Enabled = true;
            }
        }

        class StatusForm : AetherForm
        {
            Label state;
            Button toggle;

            public StatusForm() : base("Sign in to Aether", "With Aether as your whole desktop, Windows can sign you in by itself and Aether's lock screen is the first thing you see. This needs administrator once.")
            {
                ClientSize = new Size(640, Body.Top + 196);
                state = Theme.MakeLabel("", 11f, Theme.Text, false);
                state.Location = new Point(0, 10);
                state.MaximumSize = new Size(570, 0);
                Body.Controls.Add(state);
                toggle = Theme.MakeButton("", true);
                toggle.Location = new Point(426, 140);
                toggle.Click += delegate
                {
                    string dir = Path.GetDirectoryName(Application.ExecutablePath);
                    bool on = !(IsOn() && FullDesktop.LockAtSignIn());
                    if (FullDesktop.AutoLogon(dir, on) && on) FullDesktop.Shell(dir, true);
                    Show_();
                };
                Body.Controls.Add(toggle);
                Button close = Theme.MakeButton("Close", false);
                close.Location = new Point(266, 140);
                close.Click += delegate { Close(); };
                Body.Controls.Add(close);
                Show_();
            }

            void Show_()
            {
                bool on = IsOn() && FullDesktop.LockAtSignIn();
                state.Text = on ? "On: Windows signs you in by itself and Aether's lock screen comes up right after."
                    : IsOn() ? "Windows signs in by itself, but Aether does not lock at sign-in (set up outside Aether)."
                    : "Off: you sign in on Windows' own sign-in page.";
                toggle.Text = on ? "Turn it off" : "Turn it on";
            }
        }
    }
#endif

#if UPDATER
    // AetherUpdate.exe (next to Aether.exe): looks at the latest GitHub release and, when it is newer than this
    // build, asks in an Atlas card - "Hey! A new Aether is out", Download / Not right now. Download fetches that
    // release's AetherSetup.exe (size and SHA-256 checked) and runs it with --update <this folder>.
    //   AetherUpdate.exe --check   the update watcher, which Aether's launcher starts with Aether: stays in the
    //                              background while Aether runs and checks every few hours. It asks only when no game
    //                              or full-screen app is in front, never takes the focus, and leaves when Aether stops.
    //   AetherUpdate.exe --now     (or no argument) the Start menu "Check for Aether updates": always answers
    // "Not right now" asks again a day later. Automatic checks off: HKCU\Software\AetherShell\Updater, DWORD Off = 1.
    static class Updater
    {
        public const string StateKey = @"Software\AetherShell\Updater";
        static readonly string Dir = Path.GetDirectoryName(Application.ExecutablePath);

        public static void Run(string[] args)
        {
            bool watch = args.Length > 0 && args[0] == "--check";
            bool first;
            using (Mutex one = new Mutex(true, watch ? @"Local\AetherShellUpdate" : @"Local\AetherShellUpdateNow", out first))
            {
                if (!first)
                    return; // already running
                if (watch)
                    Watch();
                else
                    CheckNow();
            }
        }

        static void CheckNow()
        {
            GitHub.Release r = null;
            string error = null;
            try { r = GitHub.Latest(20000); }
            catch (Exception ex) { error = ex.Message; }
            if (r != null && GitHub.Compare(r.Version, Paths.Version) > 0)
                Application.Run(new UpdatePrompt(r, true));
            else if (error != null)
                Application.Run(new UpdatePrompt("Couldn't check for updates", Shorten(error)));
            else
                Application.Run(new UpdatePrompt("You're up to date", "You have the newest Aether, " + Paths.Version + "."));
        }

        static void Watch()
        {
            if (!Wait(TimeSpan.FromSeconds(60)))
                return;
            while (true)
            {
                if (GetInt("Off") == 1)
                    return;
                if (Due())
                {
                    GitHub.Release r = null;
                    try
                    {
                        r = GitHub.Latest(20000);
                        SetString("LastCheck", DateTime.UtcNow.Ticks.ToString());
                    }
                    catch (Exception) { } // offline: try again on the next round
                    if (r != null && GitHub.Compare(r.Version, Paths.Version) > 0 && r.Version != GetString("Skip") && !Snoozed())
                    {
                        // a calm moment first: nothing full-screen, no game in front
                        while (Busy())
                            if (!Wait(TimeSpan.FromSeconds(30)))
                                return;
                        UpdatePrompt p = new UpdatePrompt(r, false);
                        Application.Run(p);
                        if (p.HandedOver)
                            return; // the new setup is replacing this folder
                    }
                }
                if (!Wait(TimeSpan.FromMinutes(10)))
                    return;
            }
        }

        // sleeps; false when Aether stopped meanwhile (the watcher leaves with it, so it never holds the install
        // folder while setup replaces it)
        static bool Wait(TimeSpan span)
        {
            DateTime end = DateTime.UtcNow + span;
            while (true)
            {
                if (!AetherRunning())
                    return false;
                if (DateTime.UtcNow >= end)
                    return true;
                Thread.Sleep(15000);
            }
        }

        static bool AetherRunning()
        {
            // Aether.exe, or Caelestia.exe in an install from before the rename
            foreach (string name in new string[] { "Aether", "Caelestia" })
            {
                string want = Path.GetFullPath(Path.Combine(Dir, name + ".exe"));
                if (!File.Exists(want))
                    continue;
                foreach (Process p in Process.GetProcessesByName(name))
                {
                    try
                    {
                        if (string.Equals(p.MainModule.FileName, want, StringComparison.OrdinalIgnoreCase))
                            return true;
                    }
                    catch (Exception) { return true; } // cannot tell: assume it is ours
                    finally { p.Dispose(); }
                }
            }
            return false;
        }

        // checks GitHub at most every 6 hours
        static bool Due()
        {
            long last;
            if (!long.TryParse(GetString("LastCheck"), out last))
                return true;
            return DateTime.UtcNow - new DateTime(last, DateTimeKind.Utc) > TimeSpan.FromHours(6);
        }

        // "Not right now" less than a day ago
        static bool Snoozed()
        {
            long at;
            if (!long.TryParse(GetString("Later"), out at))
                return false;
            return DateTime.UtcNow - new DateTime(at, DateTimeKind.Utc) < TimeSpan.FromHours(20);
        }

        [DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int state);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr hwnd, out int pid);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder name, int max);

        // a game, a full-screen app, a presentation or Windows' own "busy" state: not the moment to ask
        static bool Busy()
        {
            int state;
            if (SHQueryUserNotificationState(out state) == 0 && (state == 2 || state == 3 || state == 4)) // BUSY, D3D full screen, presentation
                return true;
            IntPtr fg = GetForegroundWindow();
            if (fg == IntPtr.Zero)
                return false;
            StringBuilder cls = new StringBuilder(256);
            GetClassName(fg, cls, cls.Capacity);
            string c = cls.ToString();
            if (c == "Progman" || c == "WorkerW" || c == "Shell_TrayWnd")
                return false; // the desktop
            string exe = null;
            try
            {
                int pid;
                GetWindowThreadProcessId(fg, out pid);
                using (Process p = Process.GetProcessById(pid))
                    exe = p.MainModule.FileName;
            }
            catch (Exception) { }
            if (exe != null)
            {
                string name = Path.GetFileName(exe).ToLowerInvariant();
                if (name == "qs.exe" || name == "qsw.exe" || name == "aether.exe" || name == "caelestia.exe")
                    return false; // Aether's own windows (its wallpaper and overlays cover the screen)
                if (InGameList(exe))
                    return true;
            }
            // covers its whole screen: a borderless full-screen game or video
            Native.RECT r;
            Native.MONITORINFO mi = new Native.MONITORINFO();
            mi.Size = Marshal.SizeOf(typeof(Native.MONITORINFO));
            if (Native.GetWindowRect(fg, out r) && Native.GetMonitorInfo(Native.MonitorFromWindow(fg, 2), ref mi))
                return r.Left <= mi.Monitor.Left && r.Top <= mi.Monitor.Top && r.Right >= mi.Monitor.Right && r.Bottom >= mi.Monitor.Bottom;
            return false;
        }

        // the game list AetherWM's game mode reads: %USERPROFILE%\.config\aether\games.txt, one exe name or a piece
        // of a folder path per line, # comments
        static bool InGameList(string exe)
        {
            try
            {
                string list = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "aether", "games.txt");
                if (!File.Exists(list))
                    return false;
                string p = exe.ToLowerInvariant().Replace('/', '\\'), name = Path.GetFileName(p);
                foreach (string line in File.ReadAllLines(list))
                {
                    string e = line.Split('#')[0].Trim().ToLowerInvariant().Replace('/', '\\');
                    if (e.Length > 0 && (e.Contains("\\") ? p.Contains(e) : name == e))
                        return true;
                }
            }
            catch (Exception) { }
            return false;
        }

        public static string Shorten(string s)
        {
            return s.Length > 90 ? s.Substring(0, 88) + "…" : s;
        }

        public static string GetString(string name)
        {
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(StateKey))
                return k == null ? null : k.GetValue(name) as string;
        }
        static int GetInt(string name)
        {
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(StateKey))
            {
                object v = k == null ? null : k.GetValue(name);
                return v is int ? (int)v : 0;
            }
        }
        public static void SetString(string name, string value)
        {
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(StateKey))
                k.SetValue(name, value);
        }
    }

    // "Hey! A new Aether is out": the Atlas card with Download / Not right now. The automatic one opens in the
    // bottom-right corner without taking the focus; from the Start menu it opens in the middle.
    class UpdatePrompt : AtlasWindow
    {
        public bool HandedOver;
        readonly GitHub.Release release;
        readonly bool manual;
        readonly string title, body, body2;
        readonly string dir = Path.GetDirectoryName(Application.ExecutablePath);
        string leftText, rightText; // null = no such button
        volatile string status;     // the line over the bar while it works
        volatile bool failed, busy, stop;
        volatile int percent;
        double barShown;
        int hover = -1, pressed = -1; // 0 left button, 1 right button, 2 the "what's new" link

        protected override bool ShowWithoutActivation { get { return !manual; } }
        protected override bool InCorner { get { return !manual; } }

        public UpdatePrompt(GitHub.Release r, bool manual)
        {
            release = r;
            this.manual = manual;
            Text = "Aether " + r.Version;
            title = "Hey! A new Aether is out";
            body = "Aether " + r.Version + " is ready. You have " + Paths.Version + ".";
            body2 = "It restarts Aether; your settings stay.";
            leftText = "Not right now";
            rightText = "Download";
            KeyPreview = true;
        }

        // an answer with one button (up to date, or the check failed)
        public UpdatePrompt(string title, string text)
        {
            manual = true;
            Text = "Aether";
            this.title = title;
            body = text;
            rightText = "OK";
            KeyPreview = true;
        }

        RectangleF ButtonRect(int i)
        {
            if (leftText == null)
                return new RectangleF(Atlas.CW / 2f - 68, 322, 136, 40);
            return i == 0 ? new RectangleF(20, 322, 136, 40) : new RectangleF(164, 322, 136, 40);
        }

        RectangleF LinkRect()
        {
            return new RectangleF(Atlas.CW / 2f - 60, 280, 120, 20);
        }

        bool Ready { get { return T > 1.1 && !Folding; } }

        int HitTest(Point client)
        {
            if (!Ready)
                return -1;
            PointF p = CardPoint(client);
            if (!busy)
            {
                if (leftText != null && ButtonRect(0).Contains(p))
                    return 0;
                if (rightText != null && ButtonRect(1).Contains(p))
                    return 1;
            }
            if (release != null && release.Page != null && !busy && status == null && LinkRect().Contains(p))
                return 2;
            return -1;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            hover = HitTest(e.Location);
            Cursor = hover >= 0 ? Cursors.Hand : Cursors.Default;
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            hover = -1;
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left)
                return;
            pressed = HitTest(e.Location);
            if (pressed < 0)
                Drag();
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            int was = pressed;
            pressed = -1;
            if (was >= 0 && was == HitTest(e.Location))
                Choose(was);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            base.OnKeyDown(e);
            if (e.KeyCode == Keys.Escape)
            {
                if (busy)
                    stop = true;
                else
                    Choose(leftText != null ? 0 : 1);
            }
            else if (e.KeyCode == Keys.Enter && !busy)
                Choose(1);
        }

        void Choose(int what)
        {
            if (what == 2)
            {
                try { Process.Start(release.Page); } catch (Exception) { }
                return;
            }
            if (release == null || what == 0)
            {
                if (release != null)
                    Updater.SetString("Later", DateTime.UtcNow.Ticks.ToString()); // ask again tomorrow
                Fold(Close);
                return;
            }
            Download();
        }

        void Download()
        {
            // only an installed Aether (this exe next to Aether.exe) can be updated in place
            if (!Paths.IsAetherInstall(dir))
            {
                if (release.Page != null)
                    try { Process.Start(release.Page); } catch (Exception) { }
                Fail("Not an installed copy: get it from the release page.");
                return;
            }
            busy = true;
            failed = false;
            stop = false;
            percent = 0;
            status = "Downloading Aether " + release.Version;
            new Thread(delegate ()
            {
                string file = null, problem = null;
                try
                {
                    file = GitHub.Download(release, delegate (long got, long total)
                    {
                        if (total > 0)
                        {
                            percent = (int)Math.Min(100, got * 100 / total);
                            status = "Downloading · " + (got / 1048576) + " of " + (total / 1048576) + " MB";
                        }
                        return !stop;
                    });
                }
                catch (Exception ex) { problem = ex.Message; }
                BeginInvoke((MethodInvoker)delegate
                {
                    if (problem != null)
                    {
                        Fail("Not installed: " + Updater.Shorten(problem));
                        return;
                    }
                    if (file == null) // Esc
                    {
                        busy = false;
                        status = null;
                        return;
                    }
                    try
                    {
                        status = "Starting the update";
                        // setup waits for this process to end: it replaces the folder this exe lives in
                        Process.Start(new ProcessStartInfo(file, "--update \"" + dir + "\" --wait " + Process.GetCurrentProcess().Id)
                            { UseShellExecute = false, WorkingDirectory = Path.GetTempPath() });
                        HandedOver = true;
                        Fold(Close);
                    }
                    catch (Exception ex)
                    {
                        Fail("Couldn't start the update: " + Updater.Shorten(ex.Message));
                    }
                });
            }) { IsBackground = true }.Start();
        }

        void Fail(string why)
        {
            busy = false;
            failed = true;
            status = why;
            rightText = "Try again";
        }

        protected override void DrawCard(Graphics g, double t, double alpha)
        {
            float cx = Atlas.CW / 2f;
            double ca = Atlas.EaseOut((t - 0.45) / 0.4) * alpha;
            Atlas.Hero(g, t, cx, 112, 132, 80, alpha);

            double ta = Atlas.EaseOut((t - 0.8) / 0.35) * ca;
            float rise = (float)((1 - Atlas.BE(t - 0.8)) * 10);
            using (Font f = Atlas.Px(19, true))
                Atlas.Text(g, title, f, Atlas.A(Atlas.Ink, ta), cx, 196 + rise);
            double ba = Atlas.EaseOut((t - 0.9) / 0.35) * ca;
            float rise2 = (float)((1 - Atlas.BE(t - 0.9)) * 8);
            using (Font f = Atlas.Px(13, false))
            {
                Atlas.Text(g, body, f, Atlas.A(Atlas.Dim, ba), cx, 230 + rise2);
                Atlas.Text(g, body2, f, Atlas.A(Atlas.Dim, ba), cx, 250 + rise2);
            }

            string st = status;
            if (st != null)
            {
                using (Font f = Atlas.Px(12.5f, false))
                    Atlas.Text(g, st, f, Atlas.A(failed ? Atlas.Bad : Atlas.Dim, ba), cx, failed ? 284 : 288);
            }
            else if (release != null && release.Page != null)
            {
                using (Font f = Atlas.Px(12.5f, hover == 2))
                    Atlas.Text(g, "See what's new", f, Atlas.A(Atlas.Accent, ba), cx, 282);
            }

            if (busy)
            {
                double want = percent / 100.0;
                barShown = want < barShown ? want : barShown + (want - barShown) * 0.12;
                Atlas.Bar(g, cx, 316, 220, barShown, ba);
                using (Font f = Atlas.Px(11.5f, false))
                    Atlas.Text(g, "Esc cancels", f, Atlas.A(Atlas.Dim, 0.6 * ba), cx, 334);
                return;
            }
            barShown = 0;
            // the buttons spring up last
            double bt = Atlas.EaseOut((t - 1.0) / 0.3) * ca;
            float lift = (float)((1 - Atlas.BE(t - 1.0)) * 12);
            for (int i = 0; i < 2; i++)
            {
                string label = i == 0 ? leftText : rightText;
                if (label == null)
                    continue;
                RectangleF r = ButtonRect(i);
                r.Offset(0, lift);
                if (pressed == i && hover == i)
                    r.Inflate(-1.5f, -1.5f);
                Atlas.Button(g, r, label, i == 1, hover == i, bt);
            }
        }
    }
#endif
}
