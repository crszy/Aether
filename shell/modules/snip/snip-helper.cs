// Aether snip helper (Windows). Built once on this machine by SnipTool.qml with the .NET Framework csc that ships
// with Windows, into %LOCALAPPDATA%\aether\snip-helper.exe; snip.ps1 does the same job when the build is not there.
//   grab X Y W H              capture that screen rectangle to a temp BMP (fast to write and to read), print its path
//   crop SRC X Y W H [DIR]    cut the rect out of SRC, save a PNG to Pictures\Aether Snips (or DIR), copy it to the
//                             clipboard, delete SRC, print the saved path
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

static class SnipHelper
{
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

    [STAThread]
    static int Main(string[] a)
    {
        try { SetProcessDPIAware(); } catch { }
        try
        {
            if (a.Length >= 5 && a[0] == "grab")
            {
                int x = int.Parse(a[1]), y = int.Parse(a[2]), w = int.Parse(a[3]), h = int.Parse(a[4]);
                if (w <= 0 || h <= 0) return 2;
                string tmp = Path.Combine(Path.GetTempPath(), "aether-snip-" + Guid.NewGuid().ToString("N") + ".bmp");
                using (var bmp = new Bitmap(w, h, PixelFormat.Format24bppRgb))
                {
                    using (var g = Graphics.FromImage(bmp)) g.CopyFromScreen(x, y, 0, 0, new Size(w, h));
                    bmp.Save(tmp, ImageFormat.Bmp);
                }
                Out(tmp);
                return 0;
            }
            if (a.Length >= 6 && a[0] == "crop")
            {
                string src = a[1];
                int x = int.Parse(a[2]), y = int.Parse(a[3]), w = int.Parse(a[4]), h = int.Parse(a[5]);
                if (!File.Exists(src)) return 3;
                string dir = a.Length >= 7 && a[6].Length > 0 ? a[6]
                    : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Aether Snips");
                Directory.CreateDirectory(dir);
                string file = Path.Combine(dir, "snip-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + ".png");
                using (var source = new Bitmap(src))
                {
                    x = Math.Max(0, Math.Min(x, source.Width - 1));
                    y = Math.Max(0, Math.Min(y, source.Height - 1));
                    var r = new Rectangle(x, y, Math.Min(w, source.Width - x), Math.Min(h, source.Height - y));
                    using (var cut = source.Clone(r, PixelFormat.Format32bppArgb))
                    {
                        cut.Save(file, ImageFormat.Png);
                        try { Clipboard.SetImage(cut); } catch { }
                    }
                }
                try { File.Delete(src); } catch { }
                Out(file);
                return 0;
            }
            if (a.Length >= 2 && a[0] == "drop")   // cancelled: just delete the temp
            {
                try { File.Delete(a[1]); } catch { }
                return 0;
            }
        }
        catch (Exception e)
        {
            Console.Error.WriteLine(e.Message);
            return 1;
        }
        return 2;
    }

    static void Out(string s)
    {
        var o = Console.OpenStandardOutput();
        var b = System.Text.Encoding.UTF8.GetBytes(s + "\n");
        o.Write(b, 0, b.Length);
        o.Flush();
    }
}
