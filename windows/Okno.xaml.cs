using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.System;
using Windows.UI.Core;

namespace Deviceomatic;

public sealed partial class Okno : Window
{
    const ulong Sesja = 1;
    internal static readonly string Katalog = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Deviceomatic");
    readonly JsonObject konf;
    readonly Lacznik lacznik = new();
    JsonObject? siec;
    // Trzymane w polach: rdzeń woła je z własnego wątku, więc nie mogą zniknąć przy odśmiecaniu pamięci.
    readonly Rdzen.Zdarzenie naZdarzenie;
    readonly Rdzen.Klatka naKlatke;
    readonly object blokada = new();
    byte[] bufor = [];
    int szer, wys, klatki;
    bool czeka, trwa;
    WriteableBitmap? bitmapa;
    string opis = "";

    public Okno()
    {
        InitializeComponent();
        naZdarzenie = Zdarzenie;
        naKlatke = Klatka;
        // Adres serwera i klucz publiczny nie są w kodzie: %LOCALAPPDATA%\Deviceomatic\proba.json
        var plik = Path.Combine(Katalog, "proba.json");
        konf = File.Exists(plik) ? JsonNode.Parse(File.ReadAllText(plik))!.AsObject() : [];
        Id.Text = (string?)konf["id"] ?? "";
        Haslo.Password = (string?)konf["haslo"] ?? "";
        PrzezTailscale.IsChecked = (bool?)konf["tailscale"] ?? true;
        // Preview: okno przejmuje Tab (zmiana pola) przed zwykłym KeyDown, a ma on trafić do sterowanego komputera.
        Pole.PreviewKeyDown += (_, e) => Klawisz(e, true);
        Pole.PreviewKeyUp += (_, e) => Klawisz(e, false);
        Pole.PointerMoved += (_, e) => Mysz(e, 0);
        // Handled: bez tego okno po kliknięciu zabiera fokus z obrazu i klawisze nie docierają do komputera.
        Pole.PointerPressed += (_, e) => { e.Handled = true; Pole.Focus(FocusState.Pointer); Pole.CapturePointer(e.Pointer); Mysz(e, 1); };
        Pole.PointerReleased += (_, e) => { e.Handled = true; Mysz(e, 2); Pole.ReleasePointerCapture(e.Pointer); };
        Pole.PointerWheelChanged += (_, e) => Mysz(e, 3);
        Closed += (_, _) => { Rdzen.dom_rozlacz(Sesja); lacznik.Dispose(); };
        var zegar = DispatcherQueue.CreateTimer();
        zegar.Interval = TimeSpan.FromSeconds(1);
        zegar.Tick += (_, _) => { if (trwa) Stan.Text = $"{opis}  ·  {Interlocked.Exchange(ref klatki, 0)} kl./s"; };
        zegar.Start();
        Powiedz(konf.Count == 0 ? $"Brak pliku {plik}" : "Rdzeń " + Marshal.PtrToStringUTF8(Rdzen.dom_wersja()));
        if ((bool?)konf["od_razu"] ?? false) Polacz_Click(this, new RoutedEventArgs());
    }

    void Powiedz(string s)
    {
        opis = s;
        Stan.Text = s;
        try { Directory.CreateDirectory(Katalog); File.AppendAllText(Path.Combine(Katalog, "proba.log"), $"{DateTime.Now:HH:mm:ss.f} {s}\n"); } catch (IOException) { }
    }

    async void Polacz_Click(object s, RoutedEventArgs e)
    {
        if (trwa) { Rdzen.dom_rozlacz(Sesja); return; }
        try
        {
            var k = new JsonObject { ["serwer"] = konf["serwer"]?.DeepClone(), ["relay"] = konf["relay"]?.DeepClone(), ["klucz"] = konf["klucz"]?.DeepClone() };
            if (PrzezTailscale.IsChecked == true)
            {
                siec ??= await lacznik.Start(Path.Combine(Katalog, "tailscale"), "deviceomatic-app", (string?)konf["ts_klucz"], Powiedz);
                k["socks"] = "socks5://" + (string)siec["socks"]!;
                k["socks_login"] = siec["login"]!.DeepClone();
                k["socks_haslo"] = siec["haslo"]!.DeepClone();
            }
            if (!Rdzen.dom_konfiguruj(k.ToJsonString())) { Powiedz("Brak adresu serwera albo klucza."); return; }
            var dane = JsonSerializer.Serialize(new { id = Id.Text.Replace(" ", ""), haslo = Haslo.Password, relay = true, schowek = (bool?)konf["schowek"] ?? true });
            trwa = true; Polacz.Content = "Rozłącz"; Powiedz("Łączę…");
            var kod = await Task.Factory.StartNew(() => Rdzen.dom_polacz(Sesja, dane, naZdarzenie, naKlatke), TaskCreationOptions.LongRunning);
            Powiedz(kod == 0 ? "Rozłączono." : $"{opis} (kod {kod})");
        }
        catch (Exception x) { Powiedz(x.Message); }
        finally { trwa = false; Polacz.Content = "Połącz"; }
    }

    void Cad_Click(object s, RoutedEventArgs e) => Rdzen.dom_ctrl_alt_del(Sesja);

    void Zdarzenie(ulong _, nint json)
    {
        var z = JsonNode.Parse(Marshal.PtrToStringUTF8(json)!)!;
        var t = (string?)z["co"] switch
        {
            "komputer" => $"{z["nazwa"]} ({z["system"]})",
            "komunikat" => $"{z["tytul"]}: {z["tekst"]}",
            "polaczenie" => $"Połączenie {z["droga"]}, szyfrowane: {z["szyfrowane"]}",
            "gotowe" => $"Obraz {z["szer"]}×{z["wys"]}",
            _ => null,
        };
        if (t != null) DispatcherQueue.TryEnqueue(() => Powiedz(t));
    }

    void Klatka(ulong _, nint p, nuint w, nuint h, nuint krok)
    {
        int W = (int)w, H = (int)h, K = (int)krok;
        lock (blokada)
        {
            if (bufor.Length != W * H * 4) bufor = new byte[W * H * 4];
            for (var y = 0; y < H; y++) Marshal.Copy(p + y * K, bufor, y * W * 4, W * 4);
            szer = W; wys = H;
            Interlocked.Increment(ref klatki);
            if (czeka) return;      // poprzednia klatka jeszcze nie narysowana — pokażemy najnowszą
            czeka = true;
        }
        DispatcherQueue.TryEnqueue(Rysuj);
    }

    void Rysuj()
    {
        lock (blokada)
        {
            czeka = false;
            if (bitmapa == null || bitmapa.PixelWidth != szer || bitmapa.PixelHeight != wys)
                Obraz.Source = bitmapa = new WriteableBitmap(szer, wys);
            bufor.CopyTo(0, bitmapa.PixelBuffer, 0, bufor.Length);
        }
        bitmapa.Invalidate();
    }

    static bool Wcisniety(VirtualKey k) => InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(CoreVirtualKeyStates.Down);

    void Klawisz(KeyRoutedEventArgs e, bool dol)
    {
        if (!trwa) return;
        var kod = e.KeyStatus.ScanCode | (e.KeyStatus.IsExtendedKey ? 0xE000u : 0u);
        var caps = InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.CapitalLock).HasFlag(CoreVirtualKeyStates.Locked);
        e.Handled = Rdzen.dom_klawisz(Sesja, kod, dol, caps);
    }

    void Mysz(PointerRoutedEventArgs e, int rodzaj)
    {
        if (!trwa || bitmapa == null || Obraz.ActualWidth == 0) return;
        var p = e.GetCurrentPoint(Obraz);
        byte mod = (byte)((Wcisniety(VirtualKey.Menu) ? 1 : 0) | (Wcisniety(VirtualKey.Control) ? 2 : 0) | (Wcisniety(VirtualKey.Shift) ? 4 : 0));
        if (rodzaj == 3)
        {
            Rdzen.dom_mysz(Sesja, 3, 0, Math.Sign(p.Properties.MouseWheelDelta), mod);
            return;
        }
        var przycisk = p.Properties.PointerUpdateKind switch
        {
            PointerUpdateKind.LeftButtonPressed or PointerUpdateKind.LeftButtonReleased => 1,
            PointerUpdateKind.RightButtonPressed or PointerUpdateKind.RightButtonReleased => 2,
            PointerUpdateKind.MiddleButtonPressed or PointerUpdateKind.MiddleButtonReleased => 4,
            _ => 0,
        };
        var x = (int)Math.Clamp(p.Position.X * bitmapa.PixelWidth / Obraz.ActualWidth, 0, bitmapa.PixelWidth - 1);
        var y = (int)Math.Clamp(p.Position.Y * bitmapa.PixelHeight / Obraz.ActualHeight, 0, bitmapa.PixelHeight - 1);
        Rdzen.dom_mysz(Sesja, rodzaj | przycisk << 3, x, y, mod);
    }
}
