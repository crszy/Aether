# Aether recorder: prints the monitors ffmpeg's ddagrab can capture, one per line: "<output_idx> <x> <y> <w> <h>".
# ddagrab uses the default (first) adapter's outputs; a monitor on another GPU is not listed (the recorder uses gdigrab).
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class AetherDxgi {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct OutputDesc {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        public int Left, Top, Right, Bottom;
        public int Attached;
        public int Rotation;
        public IntPtr Monitor;
    }
    [ComImport, Guid("aec22fb8-76f3-4639-9be0-28eb43a67a2e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IDXGIObject { }
    [ComImport, Guid("7b7166ec-21c7-44ae-b21a-c9ae321ae369"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IDXGIFactory {
        void SetPrivateData(); void SetPrivateDataInterface(); void GetPrivateData(); void GetParent();
        [PreserveSig] int EnumAdapters(uint i, out IDXGIAdapter a);
    }
    [ComImport, Guid("2411e7e1-12ac-4ccf-bd14-9798e8534dc0"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IDXGIAdapter {
        void SetPrivateData(); void SetPrivateDataInterface(); void GetPrivateData(); void GetParent();
        [PreserveSig] int EnumOutputs(uint i, out IDXGIOutput o);
    }
    [ComImport, Guid("ae02eedb-c735-4690-8d52-5a8dc20213aa"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IDXGIOutput {
        void SetPrivateData(); void SetPrivateDataInterface(); void GetPrivateData(); void GetParent();
        [PreserveSig] int GetDesc(out OutputDesc d);
    }
    [DllImport("dxgi.dll")] static extern int CreateDXGIFactory1(ref Guid riid, out IDXGIFactory f);
    public static string List() {
        var g = new Guid("7b7166ec-21c7-44ae-b21a-c9ae321ae369");
        IDXGIFactory f; if (CreateDXGIFactory1(ref g, out f) != 0) return "";
        IDXGIAdapter a; if (f.EnumAdapters(0, out a) != 0) return "";
        var sb = new System.Text.StringBuilder();
        for (uint i = 0; ; i++) {
            IDXGIOutput o; if (a.EnumOutputs(i, out o) != 0) break;
            OutputDesc d; if (o.GetDesc(out d) != 0) continue;
            sb.AppendLine(i + " " + d.Left + " " + d.Top + " " + (d.Right - d.Left) + " " + (d.Bottom - d.Top));
        }
        return sb.ToString();
    }
}
"@
[AetherDxgi]::List()
