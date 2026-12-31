import AppKit

/// Uruchamia łącznik (wbudowany Tailscale) i zwraca adres lokalnego SOCKS5. Kończy się razem z aplikacją.
final class Lacznik {
    private var wejscie: Pipe?

    func start(katalog: URL, nazwa: String, klucz: String?, powiedz: @escaping (String) -> Void) async throws -> [String: Any] {
        koniec()   // po nieudanej próbie; obiektu Process nie da się uruchomić drugi raz
        let proces = Process(), wejscie = Pipe(), wyjscie = Pipe()
        self.wejscie = wejscie
        proces.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/lacznik")
        proces.standardInput = wejscie
        proces.standardOutput = wyjscie
        try proces.run()
        var dane = try JSONSerialization.data(withJSONObject: ["katalog": katalog.path, "nazwa": nazwa, "klucz": klucz ?? "", "tagi": ["tag:deviceomatic-app"]])
        dane.append(0x0A)
        try wejscie.fileHandleForWriting.write(contentsOf: dane)
        for try await linia in wyjscie.fileHandleForReading.bytes.lines {
            guard let z = try JSONSerialization.jsonObject(with: Data(linia.utf8)) as? [String: Any] else { continue }
            switch z["co"] as? String {
            case "gotowy": return z
            case "stan": powiedz("Tailscale: \(z["stan"] ?? "")")
            case "logowanie":
                // Otwieramy wyłącznie stronę logowania Tailscale.
                if let a = (z["adres"] as? String).flatMap(URL.init), a.scheme == "https", a.host == "login.tailscale.com" { NSWorkspace.shared.open(a) }
                powiedz("Tailscale: zaloguj się w przeglądarce")
            case "blad": throw Blad("Tailscale (\(z["etap"] ?? "")): \(z["tekst"] ?? "")")
            default: break
            }
        }
        throw Blad("Łącznik zakończył się przed połączeniem.")
    }

    func koniec() { try? wejscie?.fileHandleForWriting.close(); wejscie = nil }
}

struct Blad: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}
