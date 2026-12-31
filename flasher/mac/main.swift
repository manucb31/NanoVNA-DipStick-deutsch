// NanoVNA Flasher: Firmware mit eigenem Startbild auf das NanoVNA-H4 spielen, mit Sicherung und Prüfung.  by DO6MFD and DO6YL
import AppKit
import UniformTypeIdentifiers

let mittel = Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")
let eingebaut = mittel.appendingPathComponent("NanoVNA-H4_DipStick-DT-2.01-deutsch-13-by-DO6MFD-DO6YL.dfu")
let sicherungen = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/NanoVNA Sicherungen")
func wert(_ n: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
let werkzeug = wert("--dfu").map { URL(fileURLWithPath: $0) } ?? mittel.appendingPathComponent("dfu-util")

/// Feld, in das man ein Bild ziehen kann
final class Bildfeld: NSImageView {
    var neu: (URL) -> Void = { _ in }
    private func datei(_ s: NSDraggingInfo) -> URL? {
        (s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]) as? [URL])?.first
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { isEnabled && datei(s) != nil ? .copy : [] }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { isEnabled && datei(s) != nil ? .copy : [] }
    override func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { guard isEnabled, let u = datei(s) else { return false }; neu(u); return true }
    override func concludeDragOperation(_ s: NSDraggingInfo?) {}
}

final class Steuerung: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {
    let geraet = Geraet(werkzeug: werkzeug)
    let arbeit = DispatchQueue(label: "geraet"), rechnen = DispatchQueue(label: "bild", qos: .userInitiated)
    var fenster: NSWindow!
    let punkt = NSTextField(labelWithString: "●"), stand = NSTextField(labelWithString: "Suche NanoVNA …"), hilfe = NSTextField(wrappingLabelWithString: "")
    let fwWahl = NSPopUpButton(), fwInfo = NSTextField(wrappingLabelWithString: "")
    let bildWahl = NSPopUpButton(), feld = Bildfeld(), waehlen = NSButton(title: "Bild auswählen …", target: nil, action: nil)
    let text = NSTextField(), fuellen = NSButton(checkboxWithTitle: "Bildschirm ganz ausfüllen", target: nil, action: nil), bildInfo = NSTextField(wrappingLabelWithString: "")
    let los = NSButton(title: "Aufspielen", target: nil, action: nil), nurSichern = NSButton(title: "Nur sichern", target: nil, action: nil), zurueck = NSButton(title: "Sicherung zurückspielen …", target: nil, action: nil)
    let balken = NSProgressIndicator(), schritt = NSTextField(wrappingLabelWithString: "")
    var firmware: Firmware?, fwName = "", quelle: URL?, bild: Startbild?, lauf = 0, rechnet = false
    var zustand = Zustand.keins, beschaeftigt = false, wache: NSObjectProtocol?

    func applicationDidFinishLaunching(_ n: Notification) {
        menue(); baue(); ladeFirmware(eingebaut, "Deutsche Fassung 13 (eingebaut)")
        fenster.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.suche() }; suche()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        if beschaeftigt { meldung("Bitte noch warten", "Das NanoVNA wird gerade bearbeitet. Danach kannst du die App beenden."); return .terminateCancel }
        return .terminateNow
    }
    func windowShouldClose(_ w: NSWindow) -> Bool {
        if beschaeftigt { meldung("Bitte noch warten", "Das NanoVNA wird gerade bearbeitet. Danach kannst du das Fenster schließen.") }
        return !beschaeftigt
    }

    private func menue() {
        let m = NSMenu(), a = NSMenuItem(), b = NSMenuItem(), h = NSMenuItem(); [a, b, h].forEach(m.addItem)
        a.submenu = NSMenu(); a.submenu!.addItem(withTitle: "Über NanoVNA Flasher", action: #selector(ueber), keyEquivalent: "").target = self
        a.submenu!.addItem(.separator()); a.submenu!.addItem(withTitle: "NanoVNA Flasher beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        b.submenu = NSMenu(title: "Bearbeiten")
        for (t, s, k) in [("Ausschneiden", #selector(NSText.cut(_:)), "x"), ("Kopieren", #selector(NSText.copy(_:)), "c"), ("Einsetzen", #selector(NSText.paste(_:)), "v"), ("Alles auswählen", #selector(NSText.selectAll(_:)), "a")] { b.submenu!.addItem(withTitle: t, action: s, keyEquivalent: k) }
        h.submenu = NSMenu(title: "Ablage"); h.submenu!.addItem(withTitle: "Ordner mit Sicherungen öffnen", action: #selector(ordner), keyEquivalent: "o").target = self
        NSApp.mainMenu = m
    }
    @objc func ueber() {
        meldung("NanoVNA Flasher 1.0", "by DO6MFD and DO6YL\n\nFirmware: DipStick von Dude Tested and Friends, NanoVNA-D von DiSlord, NanoVNA von edy555 (GPL).\nAufspielen mit dfu-util (GPL) und libusb (LGPL).\n\nNur für den NanoVNA-H4. Ohne Gewähr.")
    }
    @objc func ordner() { try? FileManager.default.createDirectory(at: sicherungen, withIntermediateDirectories: true); NSWorkspace.shared.open(sicherungen) }

    func baue() {
        func titel(_ t: String) -> NSTextField { let l = NSTextField(labelWithString: t); l.font = .boldSystemFont(ofSize: 14); return l }
        for l in [hilfe, fwInfo, bildInfo] { l.textColor = .secondaryLabelColor; l.font = .systemFont(ofSize: 12); l.preferredMaxLayoutWidth = 330 }
        schritt.preferredMaxLayoutWidth = 520; hilfe.preferredMaxLayoutWidth = 520; fwInfo.preferredMaxLayoutWidth = 520
        punkt.font = .systemFont(ofSize: 18)
        fwWahl.addItems(withTitles: ["Deutsche Fassung 13 (eingebaut)", "Andere Datei …"]); fwWahl.target = self; fwWahl.action = #selector(firmwareWahl)
        bildWahl.addItems(withTitles: ["Kein Startbild", "Eigenes Startbild", "So lassen wie in der Datei"]); bildWahl.target = self; bildWahl.action = #selector(bildArt)
        feld.wantsLayer = true; feld.layer!.backgroundColor = NSColor.black.cgColor; feld.layer!.cornerRadius = 6; feld.imageScaling = .scaleProportionallyUpOrDown
        feld.registerForDraggedTypes([.fileURL])
        feld.neu = { [weak self] u in self?.nimm(u) }; feld.setAccessibilityLabel("Vorschau vom Startbild, Bild hierher ziehen")
        feld.widthAnchor.constraint(equalToConstant: 160).isActive = true; feld.heightAnchor.constraint(equalToConstant: 240).isActive = true
        waehlen.target = self; waehlen.action = #selector(bildWaehlen)
        text.placeholderString = "Text unten, zum Beispiel dein Rufzeichen"; text.delegate = self; text.widthAnchor.constraint(equalToConstant: 300).isActive = true
        fuellen.target = self; fuellen.action = #selector(rechne)
        balken.isIndeterminate = false; balken.minValue = 0; balken.maxValue = 1
        los.target = self; los.action = #selector(aufspielen); los.keyEquivalent = "\r"; nurSichern.target = self; nurSichern.action = #selector(sichern); zurueck.target = self; zurueck.action = #selector(wiederherstellen)
        func stapel(_ v: [NSView], _ r: NSUserInterfaceLayoutOrientation, _ a: NSLayoutConstraint.Attribute, _ s: CGFloat = 8) -> NSStackView { let k = NSStackView(views: v); k.orientation = r; k.alignment = a; k.spacing = s; return k }
        let rechts = stapel([bildWahl, waehlen, text, fuellen, bildInfo], .vertical, .leading, 10)
        let alles = stapel([titel("1. NanoVNA verbinden"), stapel([punkt, stand], .horizontal, .centerY, 6), hilfe,
                            titel("2. Firmware"), fwWahl, fwInfo, titel("3. Startbild"), stapel([feld, rechts], .horizontal, .top, 16),
                            stapel([los, nurSichern, zurueck], .horizontal, .centerY, 10), balken, schritt], .vertical, .leading)
        for i in [2, 5, 7] { alles.setCustomSpacing(18, after: alles.arrangedSubviews[i]) }
        alles.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        balken.widthAnchor.constraint(equalToConstant: 520).isActive = true
        alles.widthAnchor.constraint(equalToConstant: 560).isActive = true
        fenster = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        fenster.title = "NanoVNA Flasher"; fenster.isReleasedWhenClosed = false; fenster.delegate = self; fenster.contentView = alles
        fenster.setContentSize(NSSize(width: 560, height: 630)); fenster.center(); zeige()
    }

    // MARK: Anzeige
    func meldung(_ t: String, _ i: String, knoepfe: [String]) -> Int {
        let a = NSAlert(); a.messageText = t; a.informativeText = i; knoepfe.forEach { a.addButton(withTitle: $0) }
        return a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }
    @discardableResult func meldung(_ t: String, _ i: String) -> Int { meldung(t, i, knoepfe: ["OK"]) }
    func zeige() {
        let platz = firmware?.bildplatz != nil, eigenes = platz && bildWahl.indexOfSelectedItem == 1
        switch zustand {
        case .bereit: punkt.textColor = .systemGreen; stand.stringValue = "NanoVNA-H4 ist bereit"
        case .keins: punkt.textColor = .systemOrange; stand.stringValue = "Kein NanoVNA im DFU-Modus gefunden"
        case .mehrere: punkt.textColor = .systemRed; stand.stringValue = "Mehrere Geräte gefunden, bitte nur eines anstecken"
        case .fremd: punkt.textColor = .systemRed; stand.stringValue = "Dieses Gerät passt nicht zum NanoVNA-H4"
        case .werkzeugfehler: punkt.textColor = .systemRed; stand.stringValue = "dfu-util startet nicht"
        }
        hilfe.stringValue = zustand == .bereit ? "Der Bildschirm am Gerät bleibt dunkel, das ist richtig so."
            : "So geht es: NanoVNA ausschalten und per USB anstecken. Drehschalter gedrückt halten und einschalten. Der Bildschirm bleibt dunkel (DFU-Modus)."
        bildWahl.isEnabled = platz && !beschaeftigt
        for c in [waehlen, text, fuellen, feld] as [NSControl] { c.isEnabled = eigenes && !beschaeftigt }
        fwWahl.isEnabled = !beschaeftigt
        let geht = zustand == .bereit && !beschaeftigt
        los.isEnabled = geht && firmware != nil && !(eigenes && (bild == nil || rechnet)); nurSichern.isEnabled = geht; zurueck.isEnabled = geht
        feld.image = eigenes ? bild?.bild : nil
        if !platz { bildInfo.stringValue = firmware == nil ? "" : "Diese Firmware hat keinen Platz für ein eigenes Startbild. Das geht ab der deutschen Fassung 13." }
        else if bildWahl.indexOfSelectedItem == 0 { bildInfo.stringValue = "Das NanoVNA startet ohne Bild." }
        else if bildWahl.indexOfSelectedItem == 2 { bildInfo.stringValue = "Das Startbild aus der Firmware-Datei bleibt unverändert." }
    }
    func suche() {
        if beschaeftigt { return }
        arbeit.async { [self] in let z = geraet.suche(); DispatchQueue.main.async { if !self.beschaeftigt, z != self.zustand { self.zustand = z; self.zeige() } } }
    }

    // MARK: Firmware
    func ladeFirmware(_ u: URL, _ name: String) {
        do { firmware = try Firmware(dfu: u); fwName = name; fwInfo.stringValue = u == eingebaut ? "DipStick DT-2.01 auf Deutsch, by DO6MFD and DO6YL" : u.lastPathComponent }
        catch { firmware = nil; fwName = ""; fwInfo.stringValue = "\(u.lastPathComponent): \(error.localizedDescription)" }
        rechne(); zeige()
    }
    @objc func firmwareWahl() {
        if fwWahl.indexOfSelectedItem == 0 { ladeFirmware(eingebaut, "Deutsche Fassung 13 (eingebaut)"); return }
        let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension: "dfu") ?? .data]; p.message = "Firmware für den NanoVNA-H4 (.dfu) auswählen"
        if p.runModal() == .OK, let u = p.url { ladeFirmware(u, u.lastPathComponent) } else { fwWahl.selectItem(at: 0); firmwareWahl() }
    }

    // MARK: Startbild
    @objc func bildArt() { rechne(); zeige() }
    @objc func bildWaehlen() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.message = "Bild für den Start auswählen"
        if p.runModal() == .OK, let u = p.url { nimm(u) }
    }
    func nimm(_ u: URL) { quelle = u; rechne() }
    func controlTextDidChange(_ n: Notification) { rechne() }
    @objc func rechne() {
        lauf += 1; let l = lauf
        guard bildWahl.indexOfSelectedItem == 1, let platz = firmware?.bildplatz?.platz else { return }
        let t = text.stringValue, f = fuellen.state == .on, q = quelle
        if q == nil && t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { bild = nil; rechnet = false; bildInfo.stringValue = "Zieh ein Bild in das schwarze Feld oder gib einen Text ein. Am besten klappen Logos und einfache Motive."; zeige(); return }
        rechnet = true; bildInfo.stringValue = "Bild wird umgewandelt …"; zeige()
        rechnen.async { [self] in
            guard DispatchQueue.main.sync(execute: { l == self.lauf }) else { return }
            let e = Result { try startbild(aus: q, text: t, fuellen: f, platz: platz) }
            DispatchQueue.main.async {
                guard l == self.lauf else { return }
                self.rechnet = false
                switch e {
                case .success(let b):
                    self.bild = b
                    self.bildInfo.stringValue = "So sieht es auf dem Gerät aus: 4 Farben, \(b.daten.count) von \(platz) Bytes." + (b.stufe > 4 ? "\nDas Bild wurde stark vereinfacht, damit es passt." : b.stufe > 1 ? "\nDas Bild wurde etwas vereinfacht, damit es passt." : "")
                case .failure(let x): self.bild = nil; self.bildInfo.stringValue = x.localizedDescription
                }
                self.zeige()
            }
        }
    }

    // MARK: Gerät
    private func arbeite<T>(_ was: @escaping () throws -> T, danach: @escaping (T) -> Void) {
        beschaeftigt = true; zeige()
        wache = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled], reason: "NanoVNA wird bearbeitet")
        geraet.melde = { t, w in DispatchQueue.main.async { self.balken.doubleValue = w; self.schritt.stringValue = "\(t) … \(Int(w * 100)) %   Bitte das Kabel nicht abziehen." } }
        arbeit.async { [self] in
            let e = Result { try was() }
            DispatchQueue.main.async {
                self.beschaeftigt = false; if let w = self.wache { ProcessInfo.processInfo.endActivity(w); self.wache = nil }
                self.balken.doubleValue = 0
                switch e {
                case .success(let x): self.zeige(); danach(x)
                case .failure(let f): self.schritt.stringValue = "Nicht geschafft."; self.zeige(); self.meldung("Das hat nicht geklappt", f.localizedDescription)
                }
                self.suche()
            }
        }
    }
    private func frageH4() -> Bool {
        DispatchQueue.main.sync { self.meldung("Ist das wirklich ein NanoVNA-H4?", "Auf dem Gerät ist keine Firmware für den H4 zu erkennen. Das kann nach einem abgebrochenen Aufspielen so sein.\n\nMach nur weiter, wenn es sicher ein NanoVNA-H4 (4 Zoll) ist. Die Sicherung ist gespeichert.", knoepfe: ["Abbrechen", "Ja, es ist ein H4"]) == 1 }
    }
    private func fertig(_ s: URL) {
        balken.doubleValue = 1; schritt.stringValue = "Alles gut: aufgespielt und durch Zurücklesen geprüft."
        meldung("Alles gut!", "Aufgespielt und geprüft. Schalte dein NanoVNA jetzt aus und normal wieder ein.\n\nSicherung vom Stand davor: \(s.lastPathComponent) im Ordner Dokumente, NanoVNA Sicherungen")
    }
    @objc func aufspielen() {
        guard var f = firmware else { return }
        var b = "wie in der Datei"
        do {
            if f.bildplatz != nil, bildWahl.indexOfSelectedItem == 0 { try f.setze(nil); b = "keins" }
            if f.bildplatz != nil, bildWahl.indexOfSelectedItem == 1 { guard let x = bild else { return }; try f.setze(x); b = "eigenes Bild" }
        } catch { meldung("Das geht nicht", error.localizedDescription); return }
        if f.bildplatz == nil { b = "nicht austauschbar" }
        guard meldung("Jetzt aufspielen?", "Firmware: \(fwName)\nStartbild: \(b)\n\nVorher wird dein NanoVNA automatisch gesichert. Bitte das Kabel nicht abziehen.", knoepfe: ["Aufspielen", "Abbrechen"]) == 0 else { return }
        arbeite({ try self.geraet.spiele(f, sichernIn: sicherungen, frage: self.frageH4) }, danach: fertig)
    }
    @objc func sichern() {
        arbeite({ try self.geraet.sichere(in: sicherungen).datei }) { u in self.balken.doubleValue = 1; self.schritt.stringValue = "Gesichert und geprüft: \(u.lastPathComponent)"; NSWorkspace.shared.activateFileViewerSelecting([u]) }
    }
    @objc func wiederherstellen() {
        let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]; p.directoryURL = sicherungen; p.message = "Sicherung (.bin) auswählen"
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            let f = try Firmware(sicherung: u)
            guard meldung("Sicherung zurückspielen?", "\(u.lastPathComponent)\n\nDas ersetzt alles auf dem Gerät: Firmware, Kalibrierung, Einstellungen und gespeicherte Messungen. Nimm nur eine Sicherung von genau diesem Gerät, sonst stimmt die Kalibrierung nicht.\n\nDer jetzige Stand wird vorher gesichert.", knoepfe: ["Zurückspielen", "Abbrechen"]) == 0 else { return }
            arbeite({ try self.geraet.spiele(f, sichernIn: sicherungen, frage: self.frageH4) }, danach: fertig)
        } catch { meldung("Das geht nicht", error.localizedDescription) }
    }
}

// MARK: Prüfungen ohne Fenster
func pruefe(_ was: () throws -> Void) -> Never { do { try was(); exit(0) } catch { print("FEHLER:", error.localizedDescription); exit(1) } }
func bildAusArgumenten(_ f: Firmware) throws -> Startbild? {
    guard wert("--bild") != nil || wert("--text") != nil else { return nil }
    guard let p = f.bildplatz?.platz else { throw Fehler("kein Bildplatz") }
    return try startbild(aus: wert("--bild").map { URL(fileURLWithPath: $0) }, text: wert("--text") ?? "", fuellen: CommandLine.arguments.contains("--fuellen"), platz: p)
}
if let z = wert("--platz") { pruefe {      // nur umwandeln: den fertigen Platz und die erwarteten Farben schreiben
    var f = try Firmware(dfu: eingebaut); let b = try bildAusArgumenten(f); try f.setze(b); let (i, s, p) = f.bildplatz!
    try f.teile[i].daten.subdata(in: s..<s + 20 + p).write(to: URL(fileURLWithPath: z + ".bin")); if let b { try Data(b.pixel).write(to: URL(fileURLWithPath: z + ".soll")); print("Stufe \(b.stufe), \(b.daten.count) Bytes") }
} }
if let o = wert("--spiele") { pruefe {
    var f = try wert("--sicherung").map { try Firmware(sicherung: URL(fileURLWithPath: $0)) } ?? Firmware(dfu: wert("--firmware").map { URL(fileURLWithPath: $0) } ?? eingebaut)
    if let b = try bildAusArgumenten(f) { try f.setze(b) }
    let g = Geraet(werkzeug: werkzeug); var alt = ""; g.melde = { t, _ in if t != alt { alt = t; print(t) } }; print("Zustand:", g.suche())
    print("ALLES GUT", try g.spiele(f, sichernIn: URL(fileURLWithPath: o), frage: { print("Frage: wirklich H4?"); return CommandLine.arguments.contains("--ja") }).lastPathComponent)
} }

let app = NSApplication.shared, s = Steuerung()
if let z = wert("--fenster") {      // Bild vom Fenster
    app.setActivationPolicy(.prohibited); app.appearance = NSAppearance(named: .aqua); s.baue(); s.ladeFirmware(eingebaut, ""); if wert("--bild") != nil { s.bildWahl.selectItem(at: 1); s.text.stringValue = wert("--text") ?? ""; s.nimm(URL(fileURLWithPath: wert("--bild")!)) }
    s.zustand = Geraet(werkzeug: werkzeug).suche(); s.zeige()
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { let v = s.fenster.contentView!; v.layoutSubtreeIfNeeded(); let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: z)); print("Fenster", v.fittingSize); exit(0) }
    app.run()
}
app.setActivationPolicy(.regular); app.delegate = s; app.run()
