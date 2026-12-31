import AppKit
import CRdzen

/// Próba E0: jedno okno z pulpitem przez rdzeń RustDeska i wbudowany Tailscale.
final class Aplikacja: NSObject, NSApplicationDelegate {
    let katalog = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Deviceomatic")
    var konf: [String: Any] = [:]
    let sesja = Sesja(nr: 1), ekran = Ekran(nr: 1), lacznik = Lacznik()
    var siec: [String: Any]?, trwa = false, opis = ""
    let id = NSTextField(), haslo = NSSecureTextField(), stan = NSTextField(labelWithString: "")
    let przezTailscale = NSButton(checkboxWithTitle: "wbudowany Tailscale", target: nil, action: nil)
    let przycisk = NSButton(title: "Połącz", target: nil, action: nil)
    var okno: NSWindow!

    func applicationDidFinishLaunching(_: Notification) {
        // Adres serwera i klucz publiczny nie są w kodzie: ~/Library/Application Support/Deviceomatic/proba.json
        if let d = try? Data(contentsOf: katalog.appendingPathComponent("proba.json")) { konf = (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:] }
        NSApp.mainMenu = menu()
        id.placeholderString = "ID komputera"; haslo.placeholderString = "Hasło"
        id.stringValue = konf["id"] as? String ?? ""
        przezTailscale.state = (konf["tailscale"] as? Bool ?? true) ? .on : .off
        przycisk.target = self; przycisk.action = #selector(polacz)
        let pasek = NSStackView(views: [id, haslo, przezTailscale, przycisk])
        pasek.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        id.widthAnchor.constraint(equalToConstant: 130).isActive = true
        haslo.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let calosc = NSStackView(views: [pasek, ekran, stan])
        calosc.orientation = .vertical; calosc.alignment = .leading; calosc.spacing = 4
        ekran.widthAnchor.constraint(equalTo: calosc.widthAnchor).isActive = true
        ekran.setContentHuggingPriority(.defaultLow, for: .vertical)
        okno = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        okno.title = "Device-o-matic — próba E0"; okno.contentView = calosc; okno.center(); okno.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        sesja.naObraz = { [ekran] in ekran.pokaz($0) }
        sesja.naZdarzenie = { [weak self] in self?.zdarzenie($0) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let s = self, s.trwa else { return }
            s.stan.stringValue = "\(s.opis)  ·  \(s.ekran.wezKlatki()) kl./s"
        }
        powiedz("Rdzeń " + String(cString: dom_wersja()) + (konf.isEmpty ? "  ·  brak pliku proba.json w \(katalog.path)" : ""))
    }

    /// Bez menu nie działają ⌘Q ani wklejanie w polach. Gdy obraz ma fokus, skróty przejmuje Ekran.
    func menu() -> NSMenu {
        let glowne = NSMenu()
        for (nazwa, pozycje) in [("Device-o-matic", [("Zakończ", #selector(NSApplication.terminate(_:)), "q")]),
                                 ("Edycja", [("Wytnij", #selector(NSText.cut(_:)), "x"), ("Kopiuj", #selector(NSText.copy(_:)), "c"),
                                             ("Wklej", #selector(NSText.paste(_:)), "v"), ("Zaznacz wszystko", #selector(NSText.selectAll(_:)), "a")])] {
            let m = NSMenu(title: nazwa)
            pozycje.forEach { m.addItem(withTitle: $0.0, action: $0.1, keyEquivalent: $0.2) }
            glowne.addItem(withTitle: nazwa, action: nil, keyEquivalent: "").submenu = m
        }
        return glowne
    }

    func powiedz(_ s: String) { DispatchQueue.main.async { self.opis = s; self.stan.stringValue = s } }

    func zdarzenie(_ z: [String: Any]) {
        switch z["co"] as? String {
        case "komputer": powiedz("\(z["nazwa"] ?? "") (\(z["system"] ?? ""))")
        case "komunikat": powiedz("\(z["tytul"] ?? ""): \(z["tekst"] ?? "")")
        case "gotowe": okno.makeFirstResponder(ekran)
        default: break
        }
    }

    @objc func polacz() {
        if trwa { sesja.rozlacz(); return }
        trwa = true; przycisk.title = "Rozłącz"
        let dane: [String: Any] = ["id": id.stringValue.replacingOccurrences(of: " ", with: ""), "haslo": haslo.stringValue, "relay": true, "schowek": konf["schowek"] as? Bool ?? true]
        let tailscale = przezTailscale.state == .on
        Task { @MainActor in
            defer { trwa = false; przycisk.title = "Połącz" }
            do {
                var k: [String: Any] = ["serwer": konf["serwer"] ?? "", "relay": konf["relay"] ?? "", "klucz": konf["klucz"] ?? ""]
                if tailscale {
                    if siec == nil { siec = try await lacznik.start(katalog: katalog.appendingPathComponent("tailscale"), nazwa: "deviceomatic-app", klucz: konf["ts_klucz"] as? String, powiedz: powiedz) }
                    k["socks"] = "socks5://\(siec!["socks"]!)"; k["socks_login"] = siec!["login"]; k["socks_haslo"] = siec!["haslo"]
                }
                guard dom_konfiguruj(json(k)) else { throw Blad("Brak adresu serwera albo klucza.") }
                powiedz("Łączę…")
                let (s, j) = (sesja, json(dane))
                let kod = await withCheckedContinuation { c in Thread.detachNewThread { c.resume(returning: s.polacz(j)) } }
                powiedz(kod == 0 ? "Rozłączono." : "\(opis) (kod \(kod))")
            } catch { powiedz(error.localizedDescription) }
        }
    }

    func json(_ o: [String: Any]) -> String { String(decoding: (try? JSONSerialization.data(withJSONObject: o)) ?? Data(), as: UTF8.self) }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
    func applicationWillTerminate(_: Notification) { sesja.rozlacz(); lacznik.koniec() }
}

let aplikacja = Aplikacja()
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.delegate = aplikacja
NSApplication.shared.run()
