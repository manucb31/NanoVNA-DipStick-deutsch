// NanoVNA Live: spiegelt den Bildschirm des NanoVNA-H4 über USB in ein Fenster.
// Nutzt "capture" (Startbild), "refresh on" (jede Änderung sofort) und "touch"/"release" (Mausklick = Fingertipp).
// Test ohne Fenster: NanoVNALive --port /dev/... --bild aus.png --sekunden 5 [--tipp x,y]
import AppKit
import AVFoundation
import IOKit

/// Nur ein Anschluss, der sich selbst NanoVNA nennt. Andere USB-Geräte werden nie angesprochen.
func findePort() -> String? {
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(it) }
    while case let d = IOIteratorNext(it), d != 0 {
        defer { IOObjectRelease(d) }
        let name = IORegistryEntryCreateCFProperty(d, "USB Product Name" as CFString, nil, 0)?.takeRetainedValue() as? String ?? ""
        guard name.lowercased().contains("nanovna") else { continue }
        if let p = IORegistryEntrySearchCFProperty(d, kIOServicePlane, "IOCalloutDevice" as CFString, nil,
                                                   IOOptionBits(kIORegistryIterateRecursively)) as? String { return p }
    }
    return nil
}

/// Zeichenfläche 480x480, gezeigt wird je nach Lage 320x480 (hochkant) oder 480x320 (quer).
final class Leinwand {
    static let n = 480
    private var px = [UInt32](repeating: 0xFF00_0000, count: n * n)
    private var quer = false
    private let schloss = NSLock()
    private(set) var teile = 0

    private static func farbe(_ a: UInt8, _ b: UInt8) -> UInt32 {
        let v = UInt32(a) << 8 | UInt32(b)
        return 0xFF00_0000 | ((v >> 11) * 255 / 31) << 16 | ((v >> 5 & 63) * 255 / 63) << 8 | (v & 31) * 255 / 31
    }
    var groesse: (b: Int, h: Int) { schloss.lock(); defer { schloss.unlock() }; return quer ? (480, 320) : (320, 480) }
    /// Bildpunkt im Fenster zu den Querformat-Koordinaten, die "touch" erwartet (wie dt_touch_to_portrait, umgekehrt)
    func tippziel(_ x: Int, _ y: Int) -> (Int, Int) { schloss.lock(); defer { schloss.unlock() }; return quer ? (x, y) : (y, 319 - x) }
    func startbild(_ d: ArraySlice<UInt8>, neu: Bool = true) {
        schloss.lock(); defer { schloss.unlock() }
        if neu { quer = false }
        if quer {
            for y in 0..<320 { for x in 0..<480 { let i = d.startIndex + (y * 480 + x) * 2; px[y * Self.n + x] = Self.farbe(d[i], d[i + 1]) } }
            return
        }
        for y in 0..<480 { for x in 0..<320 {
            let i = d.startIndex + ((319 - x) * 480 + y) * 2
            px[y * Self.n + x] = Self.farbe(d[i], d[i + 1])
        } }
    }
    func teil(x: Int, y: Int, w: Int, h: Int, daten d: ArraySlice<UInt8>, einfarbig: Bool) {
        schloss.lock(); defer { schloss.unlock() }
        if x + w > 320 { quer = true } else if y + h > 320 { quer = false }
        var i = d.startIndex
        for r in y..<(y + h) { for c in x..<(x + w) {
            px[r * Self.n + c] = Self.farbe(d[i], d[i + 1])
            if !einfarbig { i += 2 }
        } }
        teile += 1
    }
    func bild() -> CGImage? {
        schloss.lock(); let kopie = px, q = quer; schloss.unlock()
        let (b, h) = q ? (480, 320) : (320, 480)
        let daten = kopie.withUnsafeBytes { Data($0) }
        guard let p = CGDataProvider(data: daten as CFData) else { return nil }
        return CGImage(width: b, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.n * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// Zerlegt den Datenstrom: "bulk\r\n" oder "fill\r\n", x y w h (int16), Bildpunkte, "ch> \r\n".
struct Zerleger {
    private var buf = [UInt8]()
    var gestoert = false                    // ein Bildteil kam kaputt an: ganzes Bild neu holen
    private static let ganz = Array("capture\r\n".utf8), ganzBytes = 480 * 320 * 2
    private static let bulk = Array("bulk\r\n".utf8), fill = Array("fill\r\n".utf8), ende = Array("ch> \r\n".utf8)

    mutating func dazu(_ neu: ArraySlice<UInt8>, _ l: Leinwand) -> Bool {
        buf += neu
        var i = 0, gemalt = false
        while buf.count - i >= 14 {
            let kopf = buf[i..<(i + 6)], voll = kopf.elementsEqual(Self.bulk)
            if buf[i] == 0x63, buf[i..<(i + 9)].elementsEqual(Self.ganz) {
                if buf.count < i + 9 + Self.ganzBytes { break }
                l.startbild(buf[(i + 9)..<(i + 9 + Self.ganzBytes)], neu: false); gemalt = true; i += 9 + Self.ganzBytes; continue
            }
            guard voll || kopf.elementsEqual(Self.fill) else { i += 1; continue }
            let z = (0..<4).map { Int(Int16(bitPattern: UInt16(buf[i + 6 + $0 * 2]) | UInt16(buf[i + 7 + $0 * 2]) << 8)) }
            let (x, y, w, h) = (z[0], z[1], z[2], z[3])
            guard x >= 0, y >= 0, w > 0, h > 0, x + w <= 480, y + h <= 480, !voll || w * h * 2 <= 65535 else { i += 1; continue }
            let a = i + 14, e = a + (voll ? w * h * 2 : 2)
            if buf.count < e + 6 { break }
            guard buf[e..<(e + 6)].elementsEqual(Self.ende) else { gestoert = true; i += 1; continue }   // gestörter Teil: weitersuchen
            l.teil(x: x, y: y, w: w, h: h, daten: buf[a..<e], einfarbig: !voll)
            gemalt = true; i = e + 6
        }
        buf.removeFirst(i)
        return gemalt
    }
}

final class Verbindung {
    let leinwand = Leinwand()
    var neuesBild: () -> Void = {}
    var status: (String) -> Void = { _ in }
    private let festerPort: String?
    private let schloss = NSLock()
    private var _stopp = false
    private var stopp: Bool { schloss.lock(); defer { schloss.unlock() }; return _stopp }
    private let fertig = DispatchSemaphore(value: 0)

    private var auftraege: [String] = []
    private func naechster() -> String? { schloss.lock(); defer { schloss.unlock() }; return auftraege.first }
    private func erledigt() { schloss.lock(); auftraege.removeFirst(); schloss.unlock() }
    private func leeren() { schloss.lock(); auftraege = []; schloss.unlock() }

    init(port: String?) { festerPort = port }
    func druecke(_ x: Int, _ y: Int) {
        let (a, b) = leinwand.tippziel(x, y); schloss.lock(); defer { schloss.unlock() }
        if auftraege.count < 6 { auftraege += ["touch \(a) \(b)"] }
    }
    enum Karte { case liste([String]), foto(String, Data), ende(String?) }
    private var karte: ((Karte) -> Void)?, karteAus = false
    func holeFotos(_ f: @escaping (Karte) -> Void) {
        schloss.lock(); let geht = karte == nil && _live; if geht { karte = f; karteAus = false }; schloss.unlock()
        if !geht { f(.ende("Der NanoVNA ist nicht verbunden oder noch beschäftigt. Bitte anstecken und neu laden.")) }
    }
    func kartePause() { schloss.lock(); karteAus = true; schloss.unlock() }
    private var _live = false
    private func setzeLive(_ b: Bool) { schloss.lock(); _live = b; let k = b ? nil : karte; if !b { karte = nil }; schloss.unlock(); k?(.ende("Die Verbindung ist abgerissen.")) }
    private var kartenwunsch: ((Karte) -> Void)? { schloss.lock(); defer { schloss.unlock() }; return karte }
    private var abbruch: Bool { schloss.lock(); defer { schloss.unlock() }; return karteAus || _stopp }

    /// Befehl senden, Antwort ohne Echo. fertig sagt, ob alles da ist. nil = Gerät weg oder keine Antwort
    private func antwort(_ fd: Int32, _ b: String, _ fertig: ([UInt8]) -> Bool) -> [UInt8]? {
        sende(fd, b); let echo = b.utf8.count + 2; var buf = [UInt8](), bis = Date().addingTimeInterval(8)
        while Date() < bis {
            guard let d = lies(fd, 200) else { return nil }
            if !d.isEmpty { buf += d; bis = Date().addingTimeInterval(8) }
            if buf.count >= echo, fertig(buf) { return Array(buf[echo...]) }
        }
        return nil
    }
    /// Liest nur (sd_list, sd_read). Ergebnis false = Verbindung neu aufbauen
    private func liesKarte(_ fd: Int32, _ f: (Karte) -> Void) -> Bool {
        let prompt = Array("ch> ".utf8)
        guard let l = antwort(fd, "sd_list *.BMP", { $0.suffix(4).elementsEqual(prompt) }) else { f(.ende("Der NanoVNA antwortet nicht.")); return false }
        let t = String(decoding: l, as: UTF8.self)
        if t.contains("err: no card") { f(.ende("Keine Speicherkarte erkannt. Bitte Karte einstecken und neu laden.")); return true }
        var dateien: [(String, Int)] = []
        for z in t.split(whereSeparator: \.isNewline) {
            let p = z.split(separator: " ")
            if p.count == 2, let g = Int(p[1]), g > 66, g < 3_000_000, p[0].range(of: "^[A-Za-z0-9_~-]{1,8}\\.[Bb][Mm][Pp]$", options: .regularExpression) != nil { dateien.append((String(p[0]), g)) }
        }
        dateien.sort { $0.0 > $1.0 }; f(.liste(dateien.map(\.0)))
        var kaputt = 0
        for (n, g) in dateien {
            if abbruch { f(.ende("Laden abgebrochen.")); return true }
            let e = "sd_read \(n)".utf8.count + 2
            guard let a = antwort(fd, "sd_read \(n)", { $0.count >= e + 4 + g + 4 || ($0.count < e + 64 && $0.suffix(4).elementsEqual(prompt)) }) else { f(.ende("Beim Lesen von \(n) kam nichts mehr an.")); return false }
            let laenge = a.count >= 4 ? (0..<4).reduce(0) { $0 | Int(a[$1]) << ($1 * 8) } : 0
            if laenge == g, a.count >= 4 + g { f(.foto(n, Data(a[4..<(4 + g)]))) } else { kaputt += 1; guard bisRuhe(fd, hoechstens: 4) else { return false } }
        }
        f(.ende(kaputt > 0 ? "\(kaputt) Fotos ließen sich nicht lesen." : nil)); return true
    }
    func lasseLos() { schloss.lock(); auftraege += ["release"]; schloss.unlock() }
    func start() { let t = Thread { self.lauf() }; t.qualityOfService = .userInteractive; t.start() }
    /// Wartet, bis die Spiegelung am Gerät abgeschaltet ist.
    func ende() { schloss.lock(); _stopp = true; schloss.unlock(); _ = fertig.wait(timeout: .now() + 5) }

    private func lauf() {
        while !stopp {
            guard let p = festerPort ?? findePort() else { status("Bitte NanoVNA einschalten und per USB anstecken"); usleep(700_000); continue }
            let fd = open(p, O_RDWR | O_NOCTTY | O_NONBLOCK)
            guard fd >= 0 else { status("Anschluss ist belegt oder weg"); usleep(700_000); continue }
            if ioctl(fd, UInt(0x2000740D)) != 0 { /* TIOCEXCL: nur eine App gleichzeitig */ }
            var t = termios(); tcgetattr(fd, &t); cfmakeraw(&t); tcsetattr(fd, TCSANOW, &t); tcflush(fd, TCIOFLUSH)
            status("Verbinde …")
            while spiegle(fd) {}            // true: Karte gelesen, Live-Bild neu starten
            setzeLive(false)
            close(fd)
            if !stopp { status("Verbindung getrennt, ich versuche es erneut"); usleep(700_000) }
        }
        fertig.signal()
    }
    /// nil = Gerät weg, leer = gerade nichts da
    private func lies(_ fd: Int32, _ ms: Int32) -> [UInt8]? {
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let r = poll(&p, 1, ms)
        if r == 0 || (r < 0 && errno == EINTR) { return [] }
        if r < 0 { return nil }
        var b = [UInt8](repeating: 0, count: 65536)
        let n = read(fd, &b, b.count)
        if n > 0 { return Array(b[0..<n]) }
        return n < 0 && (errno == EAGAIN || errno == EINTR) ? [] : nil
    }
    private func sende(_ fd: Int32, _ s: String) { let b = Array((s + "\r").utf8); _ = write(fd, b, b.count) }
    private func bisRuhe(_ fd: Int32, hoechstens: Double) -> Bool {
        let bis = Date().addingTimeInterval(hoechstens)
        while Date() < bis { guard let d = lies(fd, 300) else { return false }; if d.isEmpty { return true } }
        return true
    }
    private func spiegle(_ fd: Int32) -> Bool {
        sende(fd, ""); sende(fd, "refresh off")
        guard bisRuhe(fd, hoechstens: 4) else { return false }
        sende(fd, "capture")
        let marke = Array("capture\r\n".utf8), soll = 480 * 320 * 2
        var buf = [UInt8](), bis = Date().addingTimeInterval(8)
        while Date() < bis, !stopp, buf.count < marke.count + soll + 4 {
            guard let d = lies(fd, 200) else { return false }
            buf += d; if !d.isEmpty { bis = max(bis, Date().addingTimeInterval(2)) }
        }
        if stopp { _ = bisRuhe(fd, hoechstens: 2); return false }
        guard buf.count >= marke.count + soll, let i = (0...(buf.count - marke.count - soll)).first(where: { buf[$0..<($0 + marke.count)].elementsEqual(marke) })
        else { status("NanoVNA antwortet nicht, bitte aus- und einschalten"); return false }
        leinwand.startbild(buf[(i + marke.count)..<(i + marke.count + soll)]); neuesBild()
        leeren(); sende(fd, "refresh on"); setzeLive(true); status("live")
        var z = Zerleger(), gedrueckt = false, zuletzt = Date.distantPast, geholt = Date.distantPast
        while !stopp {
            if let f = kartenwunsch {
                if gedrueckt { sende(fd, "release") }
                sende(fd, "refresh off"); guard bisRuhe(fd, hoechstens: 3) else { return false }
                let ok = liesKarte(fd, f); schloss.lock(); karte = nil; schloss.unlock()
                return ok && !stopp
            }
            // Das Gerät braucht nach dem Drücken etwas Zeit, sonst geht ein kurzer Tipp verloren
            if let a = naechster(), Date().timeIntervalSince(zuletzt) > (gedrueckt ? 0.2 : 0.1) {
                erledigt()
                if a != "release" || gedrueckt { sende(fd, a); gedrueckt = a != "release"; zuletzt = Date() }
            }
            if z.gestoert, !gedrueckt, Date().timeIntervalSince(zuletzt) > 0.4, Date().timeIntervalSince(geholt) > 1.5 {
                z.gestoert = false; geholt = Date(); sende(fd, "capture")
            }
            guard let d = lies(fd, 25) else { return false }
            if !d.isEmpty, z.dazu(d[...], leinwand) { neuesBild() }
        }
        // Wichtig: weiterlesen, bis das Gerät fertig ist, sonst wartet es auf uns und hängt.
        if gedrueckt { sende(fd, "release") }
        sende(fd, "refresh off"); _ = bisRuhe(fd, hoechstens: 3)
        return false
    }
}

/// Zeigt das Bild und macht aus Mausklicks Fingertipps
final class Bildschirm: NSView {
    var v: Verbindung?
    /// Punkt im Fenster zu Bildpunkt, nil im schwarzen Rand
    static func punkt(_ p: NSPoint, in g: NSSize, bild: (b: Int, h: Int)) -> (Int, Int)? {
        let b = CGFloat(bild.b), h = CGFloat(bild.h), f = min(g.width / b, g.height / h); guard f > 0 else { return nil }
        let x = (p.x - (g.width - b * f) / 2) / f, y = (g.height - p.y - (g.height - h * f) / 2) / f
        return x >= 0 && y >= 0 && x < b && y < h ? (Int(x), Int(y)) : nil
    }
    override func mouseDown(with e: NSEvent) {
        guard let v, let (x, y) = Self.punkt(convert(e.locationInWindow, from: nil), in: bounds.size, bild: v.leinwand.groesse) else { return }
        v.druecke(x, y)
    }
    override func mouseUp(with e: NSEvent) { v?.lasseLos() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

final class App: NSObject, NSApplicationDelegate {
    let v: Verbindung; var fenster: NSWindow!; let ebene = CALayer(); var signale: [DispatchSourceSignal] = []
    private let schloss = NSLock(); private var wartet = false; private var wach: NSObjectProtocol?
    private var live = false; let ordner = Bildordner(); lazy var verwaltung = Verwaltung(ordner)
    init(_ v: Verbindung) { self.v = v }

    @objc func bildMachen() {
        guard live, let b = v.leinwand.bild() else { NSSound.beep(); fenster.subtitle = "Kein Live-Bild, nichts gespeichert"; return }
        do {
            let u = try ordner.speichere(b); if aufnahme == nil { fenster.subtitle = "Gespeichert: " + u.lastPathComponent }
            NSSound(named: "Pop")?.play(); if verwaltung.fenster.isVisible { verwaltung.lade() }
        } catch { meldeFehler("Das Bild ließ sich nicht im Download-Ordner speichern", error) }
    }
    private var aufnahme: Aufnahme?, takt: Timer?
    private let videoKnopf = NSButton(), videoMenue = NSMenuItem(title: "Video aufnehmen", action: #selector(videoUmschalten), keyEquivalent: "r")
    private func videoAnzeige() {
        let an = aufnahme != nil
        videoKnopf.image = NSImage(systemSymbolName: an ? "stop.circle.fill" : "record.circle", accessibilityDescription: an ? "Video stoppen" : "Video aufnehmen")
        if an { videoKnopf.image = videoKnopf.image?.withSymbolConfiguration(.init(paletteColors: [.white, .systemRed])) }
        videoKnopf.toolTip = (an ? "Video stoppen" : "Video aufnehmen") + " (Cmd + R)"
        videoMenue.title = an ? "Video stoppen und speichern" : "Video aufnehmen"
    }
    @objc func videoUmschalten() {
        if aufnahme != nil { videoStoppen(); return }
        guard live else { NSSound.beep(); fenster.subtitle = "Kein Live-Bild, keine Aufnahme"; return }
        do {
            _ = try ordner.liste()                       // fragt jetzt nach dem Zugriff, nicht erst nach der Aufnahme
            let l = v.leinwand; aufnahme = try Aufnahme { l.bild() }
        } catch { meldeFehler("Die Aufnahme ließ sich nicht starten", error); return }
        fenster.subtitle = "● Aufnahme 0:00"
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let a = self.aufnahme else { return }
            self.fenster.subtitle = String(format: "● Aufnahme %d:%02d", Int(a.dauer) / 60, Int(a.dauer) % 60)
        }
        RunLoop.main.add(t, forMode: .common); takt = t; videoAnzeige()
    }
    private func videoStoppen() {
        guard let a = aufnahme else { return }
        aufnahme = nil; takt?.invalidate(); takt = nil; videoAnzeige()
        do { let u = try a.fertig(ordner); fenster.subtitle = "Gespeichert: " + u.lastPathComponent; if verwaltung.fenster.isVisible { verwaltung.lade() } }
        catch { fenster.subtitle = "Video nicht gespeichert"; meldeFehler("Das Video ließ sich nicht im Download-Ordner speichern.\nEs liegt eventuell noch hier: \(a.datei.path)", error) }
    }
    lazy var kartenfotos = Kartenfotos(v, ordner) { [weak self] in if let w = self?.verwaltung, w.fenster.isVisible { w.lade() } }
    @objc func fotosVomGeraet() {
        if aufnahme != nil { NSSound.beep(); let a = NSAlert(); a.messageText = "Bitte zuerst das Video stoppen"; a.informativeText = "Beim Lesen der Speicherkarte macht das Live-Bild kurz Pause."; a.runModal(); return }
        kartenfotos.zeige()
    }
    @objc func bilderVerwalten() { verwaltung.zeige() }
    @objc func ordnerOeffnen() { NSWorkspace.shared.open(ordner.ort) }

    func applicationDidFinishLaunching(_ n: Notification) {
        let m = NSMenu(), a = NSMenuItem(), u = NSMenu(); m.addItem(a); a.submenu = u
        u.addItem(withTitle: "NanoVNA Live beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); NSApp.mainMenu = m
        // Bearbeiten-Menü, damit Kopieren und Einfügen beim Umbenennen gehen
        let e = NSMenuItem(), em = NSMenu(title: "Bearbeiten"); m.addItem(e); e.submenu = em
        em.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x"); em.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        em.addItem(withTitle: "Einfügen", action: #selector(NSText.paste(_:)), keyEquivalent: "v"); em.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let b = NSMenuItem(), bm = NSMenu(title: "Bilder"); m.addItem(b); b.submenu = bm; videoMenue.target = self
        for (t, s, k) in [("Bild machen", #selector(bildMachen), "s"), ("Bilder und Videos verwalten …", #selector(bilderVerwalten), "b"), ("Fotos vom NanoVNA …", #selector(fotosVomGeraet), "k"), ("Download-Ordner öffnen", #selector(ordnerOeffnen), "")] {
            bm.addItem(withTitle: t, action: s, keyEquivalent: k).target = self
            if k == "s" { bm.addItem(videoMenue) }
        }
        fenster = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        fenster.isReleasedWhenClosed = false; fenster.title = "NanoVNA Live"
        let kn = NSButton(image: NSImage(systemSymbolName: "camera", accessibilityDescription: "Bild machen")!, target: self, action: #selector(bildMachen))
        kn.bezelStyle = .texturedRounded; kn.toolTip = "Bild machen (Cmd + S)"; kn.frame = NSRect(x: 44, y: 0, width: 44, height: 28)
        videoKnopf.bezelStyle = .texturedRounded; videoKnopf.title = ""; videoKnopf.imagePosition = .imageOnly; videoKnopf.target = self; videoKnopf.action = #selector(videoUmschalten); videoKnopf.frame = NSRect(x: 0, y: 0, width: 44, height: 28); videoAnzeige()
        let beide = NSView(frame: NSRect(x: 0, y: 0, width: 92, height: 28)); beide.addSubview(videoKnopf); beide.addSubview(kn)
        let zu = NSTitlebarAccessoryViewController(); zu.view = beide; zu.layoutAttribute = .trailing; fenster.addTitlebarAccessoryViewController(zu)
        let s = Bildschirm(); s.v = v; s.wantsLayer = true; s.layer = ebene; fenster.contentView = s
        ebene.backgroundColor = NSColor.black.cgColor; ebene.contentsGravity = .resizeAspect; ebene.magnificationFilter = .linear
        fenster.contentMinSize = NSSize(width: 240, height: 240); fenster.center(); fenster.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        wach = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Live-Bild")
        for s in [SIGTERM, SIGINT, SIGHUP] {
            signal(s, SIG_IGN); let q = DispatchSource.makeSignalSource(signal: s, queue: .main)
            q.setEventHandler { NSApp.terminate(nil) }; q.resume(); signale.append(q)
        }
        v.status = { t in DispatchQueue.main.async { self.live = t == "live"; if !self.live { self.videoStoppen() }; self.fenster.title = "NanoVNA Live: " + t } }
        v.neuesBild = { [self] in
            schloss.lock(); defer { schloss.unlock() }
            if wartet { return }; wartet = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [self] in
                schloss.lock(); wartet = false; schloss.unlock()
                CATransaction.begin(); CATransaction.setDisableActions(true); ebene.contents = v.leinwand.bild(); CATransaction.commit()
            }
        }
        v.start()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool { fenster.makeKeyAndOrderFront(nil); return true }
    func applicationWillTerminate(_ n: Notification) { videoStoppen(); v.ende() }
}

func wert(_ n: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
let v = Verbindung(port: wert("--port"))
if let ziel = wert("--bild") {
    v.status = { print($0) }; v.start()
    if let o = wert("--karte") {
        Thread.sleep(forTimeInterval: 1.5); let s = DispatchSemaphore(value: 0)
        v.holeFotos { e in switch e {
            case .liste(let n): print("Karte:", n)
            case .foto(let n, let d): if let c = NSBitmapImageRep(data: d)?.cgImage { print(n, c.width, c.height, (try? Bildordner(ort: URL(fileURLWithPath: o)).sichere(c, n))?.lastPathComponent ?? "Fehler") } else { print(n, "nicht lesbar") }
            case .ende(let f): print("Ende:", f ?? "ok"); s.signal() } }
        s.wait()
    }
    var auf: Aufnahme?
    if wert("--video") != nil { Thread.sleep(forTimeInterval: 1.5); auf = try Aufnahme { v.leinwand.bild() } }
    let dauer = Double(wert("--sekunden") ?? "5") ?? 5
    if let t = wert("--tipp")?.split(separator: ",").compactMap({ Int($0) }), t.count == 2 { Thread.sleep(forTimeInterval: dauer / 2); v.druecke(t[0], t[1]); v.lasseLos(); Thread.sleep(forTimeInterval: dauer / 2) }
    else { Thread.sleep(forTimeInterval: dauer) }
    if let auf, let o = wert("--video") {            // Test: aufnehmen, ablegen, erstes und letztes Bild herausziehen
        let u = try auf.fertig(Bildordner(ort: URL(fileURLWithPath: o))), a = AVURLAsset(url: u), s = a.duration.seconds, t = a.tracks(withMediaType: .video).first
        print("Video:", u.lastPathComponent, "Sekunden:", s, "Größe:", t?.naturalSize ?? .zero, "Bilder/s:", t?.nominalFrameRate ?? 0)
        for (n, z) in [("anfang", 0), ("mitte", s * 0.75)] { if let c = videoVorschau(u, bei: z) { try NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(o)/\(n).png")) } }
    }
    v.ende()
    print("Teile live empfangen:", v.leinwand.teile)
    if let b = v.leinwand.bild(), let d = NSBitmapImageRep(cgImage: b).representation(using: .png, properties: [:]) { try d.write(to: URL(fileURLWithPath: ziel)) }
} else if let o = wert("--selbsttest") {
    for (p, g) in [(NSPoint(x: 0, y: 719), NSSize(width: 480, height: 720)), (NSPoint(x: 400, y: 1), NSSize(width: 800, height: 480)), (NSPoint(x: 10, y: 100), NSSize(width: 800, height: 480))] {
        print("Punkt", p, "in", g, "->", Bildschirm.punkt(p, in: g, bild: (320, 480)).map { "\($0)" } ?? "Rand")
    }
    // Prüft Speichern, Umbenennen, Papierkorb in einem Testordner und legt eine Ansicht der Verwaltung ab
    _ = NSApplication.shared; let b = Bildordner(ort: URL(fileURLWithPath: o)), l = Leinwand().bild()!
    let a = try b.speichere(l), c = try b.speichere(l), d = try b.benenne(a, "CB/Antenne.png"), e = try b.benenne(c, "CB-Antenne")
    print(a.lastPathComponent, c.lastPathComponent, d.lastPathComponent, e.lastPathComponent)
    let w = Verwaltung(b); w.lade(); w.tabelle.selectRowIndexes([0], byExtendingSelection: false); w.fenster.layoutIfNeeded()
    let s = w.fenster.contentView!, r = s.bitmapImageRepForCachingDisplay(in: s.bounds)!; s.cacheDisplay(in: s.bounds, to: r)
    try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: o + "/ansicht.png"))
    print("Liste:", w.bilder.map { $0.url.lastPathComponent })
    if let z = try b.papierkorb(e) { try FileManager.default.removeItem(at: z) }
    print("nach Papierkorb:", try b.liste().map { $0.url.lastPathComponent })
} else {
    let app = NSApplication.shared, d = App(v); app.delegate = d; app.setActivationPolicy(.regular); app.run()
}
