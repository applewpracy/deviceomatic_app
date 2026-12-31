import AppKit
import CRdzen

/// Obraz zdalnego komputera; przekazuje mysz i klawiaturę.
final class Ekran: NSView {
    let nr: UInt64
    private var rozmiar = CGSize.zero
    private(set) var klatki = 0
    private var wcisnieteModyfikatory: Set<UInt16> = []

    init(nr: UInt64) {
        self.nr = nr
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspect
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    func pokaz(_ o: CGImage) {
        rozmiar = CGSize(width: o.width, height: o.height)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer?.contents = o
        CATransaction.commit()
        klatki += 1
    }
    func wezKlatki() -> Int { defer { klatki = 0 }; return klatki }

    private func wyslij(_ e: NSEvent, _ rodzaj: Int32, _ przycisk: Int32 = 0) {
        guard rozmiar.width > 0, bounds.width > 0 else { return }
        let skala = min(bounds.width / rozmiar.width, bounds.height / rozmiar.height)
        let p = convert(e.locationInWindow, from: nil)
        let x = (p.x - (bounds.width - rozmiar.width * skala) / 2) / skala
        let y = ((bounds.height - p.y) - (bounds.height - rozmiar.height * skala) / 2) / skala
        _ = dom_mysz(nr, rodzaj | przycisk << 3, Int32(min(max(x, 0), rozmiar.width - 1)), Int32(min(max(y, 0), rozmiar.height - 1)), modyfikatory(e))
    }
    private func modyfikatory(_ e: NSEvent) -> UInt8 {
        let f = e.modifierFlags
        return (f.contains(.option) ? 1 : 0) | (f.contains(.control) ? 2 : 0) | (f.contains(.shift) ? 4 : 0) | (f.contains(.command) ? 8 : 0)
    }

    override func mouseMoved(with e: NSEvent) { wyslij(e, 0) }
    override func mouseDragged(with e: NSEvent) { wyslij(e, 0) }
    override func rightMouseDragged(with e: NSEvent) { wyslij(e, 0) }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); wyslij(e, 1, 1) }
    override func mouseUp(with e: NSEvent) { wyslij(e, 2, 1) }
    override func rightMouseDown(with e: NSEvent) { wyslij(e, 1, 2) }
    override func rightMouseUp(with e: NSEvent) { wyslij(e, 2, 2) }
    override func scrollWheel(with e: NSEvent) {
        let dy = e.scrollingDeltaY
        if dy != 0 { _ = dom_mysz(nr, 3, 0, dy > 0 ? 1 : -1, modyfikatory(e)) }
    }

    private func klawisz(_ e: NSEvent, _ dol: Bool) { _ = dom_klawisz(nr, UInt32(e.keyCode), dol, e.modifierFlags.contains(.capsLock)) }
    override func keyDown(with e: NSEvent) { klawisz(e, true) }
    override func keyUp(with e: NSEvent) { klawisz(e, false) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        // Skróty z ⌘ idą do zdalnego komputera, gdy obraz ma fokus. macOS nie zgłasza puszczenia klawisza przy ⌘.
        guard window?.firstResponder === self, e.type == .keyDown, e.modifierFlags.contains(.command) else { return false }
        klawisz(e, true); klawisz(e, false)
        return true
    }
    override func flagsChanged(with e: NSEvent) {
        if e.keyCode == 57 { klawisz(e, true); klawisz(e, false); return }   // Caps Lock
        let dol = wcisnieteModyfikatory.insert(e.keyCode).inserted
        if !dol { wcisnieteModyfikatory.remove(e.keyCode) }
        klawisz(e, dol)
    }
    override func resignFirstResponder() -> Bool {
        wcisnieteModyfikatory.forEach { _ = dom_klawisz(nr, UInt32($0), false, false) }
        wcisnieteModyfikatory = []
        return true
    }
}
