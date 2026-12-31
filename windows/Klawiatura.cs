using System.Runtime.InteropServices;

namespace Deviceomatic;

/// Klawisze dla sterowanego komputera, także te, które Windows bierze dla siebie (Tab, Alt+Tab, klawisz Windows).
/// Działa tylko, gdy obraz ma fokus, a nasze okno jest na wierzchu; poza tym klawisze przechodzą dalej nietknięte.
sealed partial class Klawiatura(nint okno, Func<bool> polaczone, Func<uint, bool, bool, bool> wyslij) : IDisposable
{
    delegate nint Procedura(int n, nuint w, nint l);
    [StructLayout(LayoutKind.Sequential)] struct Zdarzenie { public uint Vk, Skan, Flagi, Czas; public nuint Dodatkowe; }

    [LibraryImport("user32", SetLastError = true)] private static partial nint SetWindowsHookExW(int rodzaj, Procedura p, nint modul, uint watek);
    [LibraryImport("user32")][return: MarshalAs(UnmanagedType.Bool)] private static partial bool UnhookWindowsHookEx(nint hak);
    [LibraryImport("user32")] private static partial nint CallNextHookEx(nint hak, int n, nuint w, nint l);
    [LibraryImport("user32")] private static partial nint GetForegroundWindow();
    [LibraryImport("user32")] private static partial short GetKeyState(int vk);
    [LibraryImport("kernel32", StringMarshalling = StringMarshalling.Utf16)] private static partial nint GetModuleHandleW(string? nazwa);

    const int WH_KEYBOARD_LL = 13, VK_PAUSE = 0x13, VK_CAPITAL = 0x14, VK_NUMLOCK = 0x90, VK_RSHIFT = 0xA1;
    const uint Rozszerzony = 0x01, Puszczony = 0x80, SztucznyCtrl = 0x21D;

    readonly HashSet<uint> wcisniete = [];
    Procedura? procedura;       // w polu, żeby nie zniknęła przy odśmiecaniu pamięci
    nint hak;

    public bool Alt => wcisniete.Contains(0x38) || wcisniete.Contains(0xE038);
    public bool Ctrl => wcisniete.Contains(0x1D) || wcisniete.Contains(0xE01D);
    public bool Shift => wcisniete.Contains(0x2A) || wcisniete.Contains(0x36);

    /// false = Windows odmówił przechwycenia.
    public bool Wlacz()
    {
        if (hak != 0) return true;
        procedura = Klawisz;
        hak = SetWindowsHookExW(WH_KEYBOARD_LL, procedura, GetModuleHandleW(null), 0);
        return hak != 0;
    }

    public void Wylacz()
    {
        if (hak != 0) UnhookWindowsHookEx(hak);
        hak = 0;
        Pusc();
    }

    /// Puszcza na sterowanym komputerze wszystko, co było wciśnięte — inaczej np. Alt zostałby tam wciśnięty.
    void Pusc()
    {
        foreach (var k in wcisniete.ToArray()) wyslij(k, false, false);
        wcisniete.Clear();
    }

    nint Klawisz(int n, nuint w, nint l)
    {
        if (n < 0) return CallNextHookEx(hak, n, w, l);
        if (!polaczone()) { wcisniete.Clear(); return CallNextHookEx(hak, n, w, l); }
        if (GetForegroundWindow() != okno) { Pusc(); return CallNextHookEx(hak, n, w, l); }
        var z = Marshal.PtrToStructure<Zdarzenie>(l);
        if (z.Skan == SztucznyCtrl) return 1;       // Windows dokłada lewy Ctrl do AltGr; zdalny komputer zepsułby na nim „ą”
        if (z.Vk == VK_PAUSE) return CallNextHookEx(hak, n, w, l);
        var kod = z.Skan & 0xFF;
        if ((z.Flagi & Rozszerzony) != 0 && z.Vk is not (VK_NUMLOCK or VK_RSHIFT)) kod |= 0xE000;
        var dol = (z.Flagi & Puszczony) == 0;
        // Klawisz wciśnięty jeszcze przed wejściem w obraz puszcza się u nas, nie tam.
        if (!dol && !wcisniete.Remove(kod)) return CallNextHookEx(hak, n, w, l);
        if (!wyslij(kod, dol, (GetKeyState(VK_CAPITAL) & 1) != 0)) return CallNextHookEx(hak, n, w, l);
        if (dol) wcisniete.Add(kod);
        // Caps Lock i Num Lock idą też do Windows, żeby ich stan i lampki się zgadzały (tak samo robi RustDesk).
        return z.Vk is VK_CAPITAL or VK_NUMLOCK ? CallNextHookEx(hak, n, w, l) : 1;
    }

    public void Dispose() => Wylacz();
}
