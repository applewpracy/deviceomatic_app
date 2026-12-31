using System.Runtime.InteropServices;

namespace Deviceomatic;

/// Interfejs C rdzenia — patrz rdzen/dom.h.
static partial class Rdzen
{
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] public delegate void Zdarzenie(ulong sesja, nint json);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] public delegate void Klatka(ulong sesja, nint bajty, nuint szer, nuint wys, nuint krok);

    const string B = "librustdesk";
    [LibraryImport(B, StringMarshalling = StringMarshalling.Utf8)][return: MarshalAs(UnmanagedType.U1)] public static partial bool dom_konfiguruj(string json);
    [LibraryImport(B, StringMarshalling = StringMarshalling.Utf8)] public static partial int dom_polacz(ulong sesja, string json, Zdarzenie z, Klatka k);
    [LibraryImport(B)] public static partial void dom_rozlacz(ulong sesja);
    [LibraryImport(B)][return: MarshalAs(UnmanagedType.U1)] public static partial bool dom_mysz(ulong sesja, int maska, int x, int y, byte mod);
    [LibraryImport(B)][return: MarshalAs(UnmanagedType.U1)] public static partial bool dom_klawisz(ulong sesja, uint kod, [MarshalAs(UnmanagedType.U1)] bool dol, [MarshalAs(UnmanagedType.U1)] bool caps);
    [LibraryImport(B)][return: MarshalAs(UnmanagedType.U1)] public static partial bool dom_ctrl_alt_del(ulong sesja);
    [LibraryImport(B)] public static partial nint dom_wersja();
}
