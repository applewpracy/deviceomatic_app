import CoreGraphics
import CRdzen
import Foundation

/// Jedna sesja pulpitu. Rdzeń woła nas ze swojego wątku; do okna idzie zawsze najnowsza klatka.
final class Sesja {
    let nr: UInt64
    var naZdarzenie: (([String: Any]) -> Void)?
    var naObraz: ((CGImage) -> Void)?
    private var czeka = false
    private var ostatnia: CGImage?
    private let blokada = NSLock()
    private static var sesje: [UInt64: Sesja] = [:]
    private static let blokadaSesji = NSLock()

    init(nr: UInt64) {
        self.nr = nr
        Self.blokadaSesji.withLock { Self.sesje[nr] = self }
    }

    private static func znajdz(_ nr: UInt64) -> Sesja? { blokadaSesji.withLock { sesje[nr] } }

    /// Blokuje do końca sesji — wołać poza głównym wątkiem.
    func polacz(_ json: String) -> Int32 {
        dom_polacz(nr, json, { nr, p in
            guard let p, let z = try? JSONSerialization.jsonObject(with: Data(bytes: p, count: strlen(p))) as? [String: Any] else { return }
            DispatchQueue.main.async { Sesja.znajdz(nr)?.naZdarzenie?(z) }
        }, { nr, bajty, szer, wys, krok in
            guard let bajty else { return }
            Sesja.znajdz(nr)?.klatka(Data(bytes: bajty, count: krok * wys), szer, wys, krok)
        })
    }

    private func klatka(_ d: Data, _ w: Int, _ h: Int, _ krok: Int) {
        let format = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let zrodlo = CGDataProvider(data: d as CFData),
              let o = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: krok,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format, provider: zrodlo,
                              decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        let rysuj = blokada.withLock { () -> Bool in
            ostatnia = o
            defer { czeka = true }
            return !czeka
        }
        guard rysuj else { return }
        DispatchQueue.main.async { [self] in
            let o = blokada.withLock { () -> CGImage? in czeka = false; return ostatnia }
            if let o { naObraz?(o) }
        }
    }

    func rozlacz() { dom_rozlacz(nr) }
}
