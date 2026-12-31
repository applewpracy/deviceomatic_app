using System.Diagnostics;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Deviceomatic;

/// Uruchamia lacznik.exe (wbudowany Tailscale) i zwraca adres lokalnego SOCKS5. Kończy się razem z aplikacją.
sealed class Lacznik : IDisposable
{
    Process? p;
    public async Task<JsonObject> Start(string katalog, string nazwa, string? klucz, Action<string> powiedz)
    {
        p = Process.Start(new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "lacznik.exe"))
        { RedirectStandardInput = true, RedirectStandardOutput = true, UseShellExecute = false, CreateNoWindow = true })!;
        await p.StandardInput.WriteLineAsync(JsonSerializer.Serialize(new { katalog, nazwa, klucz = klucz ?? "", tagi = new[] { "tag:deviceomatic-app" } }));
        await p.StandardInput.FlushAsync();
        while (await p.StandardOutput.ReadLineAsync() is { } linia)
        {
            var z = JsonNode.Parse(linia)!.AsObject();
            switch ((string?)z["co"])
            {
                case "gotowy": return z;
                case "stan": powiedz($"Tailscale: {z["stan"]}"); break;
                case "logowanie":
                    // Otwieramy wyłącznie stronę logowania Tailscale.
                    var adres = new Uri((string)z["adres"]!);
                    if (adres is { Scheme: "https", Host: "login.tailscale.com" })
                        Process.Start(new ProcessStartInfo(adres.AbsoluteUri) { UseShellExecute = true });
                    powiedz("Tailscale: zaloguj się w przeglądarce");
                    break;
                case "blad": throw new InvalidOperationException($"Tailscale ({z["etap"]}): {z["tekst"]}");
            }
        }
        throw new InvalidOperationException("Łącznik zakończył się przed połączeniem.");
    }
    public void Dispose() { try { p?.StandardInput.Close(); } catch (IOException) { } }
}
