// Bilder und Videos vom NanoVNA: speichern im Download-Ordner und verwalten. Fasst nur "NanoVNA_….png" und "NanoVNA_….mp4" an.
import AppKit

struct Bildordner {
    static let vorsatz = "NanoVNA_"
    var ort = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]

    func liste() throws -> [(url: URL, wann: Date)] {
        try FileManager.default.contentsOfDirectory(at: ort, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)
            .filter { $0.lastPathComponent.hasPrefix(Self.vorsatz) && ["png", "mp4"].contains($0.pathExtension.lowercased()) }
            .map { ($0, (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
    }
    private func frei(_ name: String, _ art: String = "png") -> URL {
        var u = ort.appendingPathComponent("\(name).\(art)"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = ort.appendingPathComponent("\(name)_\(n).\(art)"); n += 1 }
        return u
    }
    private var zeitname: String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"; return Self.vorsatz + f.string(from: Date()) }
    func uebernimm(_ video: URL) throws -> URL { let z = frei(zeitname, "mp4"); try FileManager.default.moveItem(at: video, to: z); return z }
    func speichere(_ b: CGImage) throws -> URL {
        guard let d = NSBitmapImageRep(cgImage: b).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        let u = frei(zeitname); try d.write(to: u, options: .withoutOverwriting); return u
    }
    /// Foto von der Karte. Liegt genau dieses Bild schon da, entsteht keine zweite Kopie.
    func sichere(_ b: CGImage, _ name: String) throws -> URL {
        guard let d = NSBitmapImageRep(cgImage: b).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        let da = ort.appendingPathComponent(Self.vorsatz + name + ".png"); if (try? Data(contentsOf: da)) == d { return da }
        let u = frei(Self.vorsatz + name); try d.write(to: u, options: .withoutOverwriting); return u
    }
    /// Der Vorsatz "NanoVNA_" bleibt immer, damit das Bild in der Liste bleibt.
    func benenne(_ u: URL, _ neu: String) throws -> URL {
        var s = neu.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if s.lowercased().hasSuffix("." + u.pathExtension.lowercased()) { s = String(s.dropLast(4)) }
        if s.hasPrefix(Self.vorsatz) { s = String(s.dropFirst(Self.vorsatz.count)) }
        if s.isEmpty || Self.vorsatz + s == u.deletingPathExtension().lastPathComponent { return u }
        let z = frei(Self.vorsatz + s, u.pathExtension); try FileManager.default.moveItem(at: u, to: z); return z
    }
    func papierkorb(_ u: URL) throws -> URL? { var z: NSURL?; try FileManager.default.trashItem(at: u, resultingItemURL: &z); return z as URL? }
}

func meldeFehler(_ titel: String, _ e: Error) {
    let a = NSAlert(); a.alertStyle = .warning; a.messageText = titel; a.informativeText = e.localizedDescription; a.runModal()
}

final class Verwaltung: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    let ordner: Bildordner
    private(set) var bilder: [(url: URL, wann: Date)] = []
    let fenster = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 480), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let tabelle = NSTableView()
    private let leer = NSTextField(labelWithString: "Noch nichts da. Cmd + S macht ein Bild, Cmd + R nimmt ein Video auf.")
    private var knoepfe: [NSButton] = []
    private let zeit: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "dd.MM.yyyy, HH:mm 'Uhr'"; return f }()

    init(_ o: Bildordner) {
        ordner = o; super.init()
        fenster.title = "NanoVNA-Bilder und -Videos"; fenster.isReleasedWhenClosed = false; fenster.delegate = self; fenster.contentMinSize = NSSize(width: 600, height: 260)
        for (id, titel, b) in [("bild", "Bild", 70.0), ("name", "Name (doppelklicken zum Öffnen)", 360.0), ("wann", "Gemacht am", 170.0)] {
            let c = NSTableColumn(identifier: .init(id)); c.title = titel; c.width = b; tabelle.addTableColumn(c)
        }
        tabelle.rowHeight = 90; tabelle.allowsMultipleSelection = true; tabelle.usesAlternatingRowBackgroundColors = true
        tabelle.dataSource = self; tabelle.delegate = self; tabelle.target = self; tabelle.doubleAction = #selector(oeffnen)
        let rolle = NSScrollView(); rolle.documentView = tabelle; rolle.hasVerticalScroller = true
        knoepfe = [("Öffnen", #selector(oeffnen)), ("Umbenennen …", #selector(umbenennen)), ("Im Finder zeigen", #selector(zeigen)), ("In den Papierkorb", #selector(loeschen))]
            .map { NSButton(title: $0.0, target: self, action: $0.1) }
        let reihe = NSStackView(views: knoepfe), v = NSView(); fenster.contentView = v
        for x in [rolle, reihe, leer] as [NSView] { x.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(x) }
        NSLayoutConstraint.activate([
            rolle.topAnchor.constraint(equalTo: v.topAnchor), rolle.leadingAnchor.constraint(equalTo: v.leadingAnchor), rolle.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            rolle.bottomAnchor.constraint(equalTo: reihe.topAnchor, constant: -12), reihe.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14),
            reihe.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -12), leer.centerXAnchor.constraint(equalTo: rolle.centerXAnchor), leer.centerYAnchor.constraint(equalTo: rolle.centerYAnchor)])
        fenster.center(); knopfstand()
    }
    func zeige() { lade(); fenster.makeKeyAndOrderFront(nil) }
    func windowDidBecomeKey(_ n: Notification) { lade() }
    func lade() {
        let gewaehlt = Set(auswahl)
        do { bilder = try ordner.liste(); leer.stringValue = "Noch nichts da. Cmd + S macht ein Bild, Cmd + R nimmt ein Video auf." }
        catch { bilder = []; leer.stringValue = "Kein Zugriff auf den Download-Ordner.\nBitte in den Systemeinstellungen unter\nDatenschutz & Sicherheit > Dateien & Ordner erlauben." }
        leer.isHidden = !bilder.isEmpty; tabelle.reloadData()
        tabelle.selectRowIndexes(IndexSet(bilder.indices.filter { gewaehlt.contains(bilder[$0].url) }), byExtendingSelection: false); knopfstand()
    }
    private var auswahl: [URL] { tabelle.selectedRowIndexes.filter { $0 < bilder.count }.map { bilder[$0].url } }
    private func knopfstand() { let n = auswahl.count; for (i, k) in knoepfe.enumerated() { k.isEnabled = i == 1 ? n == 1 : n > 0 } }
    func tableViewSelectionDidChange(_ n: Notification) { knopfstand() }
    func numberOfRows(in t: NSTableView) -> Int { bilder.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let b = bilder[row], z = NSTableCellView(), inhalt: NSView
        if c?.identifier.rawValue == "bild" { let i = NSImageView(); i.image = b.url.pathExtension.lowercased() == "mp4" ? videoVorschau(b.url).map { NSImage(cgImage: $0, size: .zero) } : NSImage(contentsOf: b.url); i.imageScaling = .scaleProportionallyUpOrDown; inhalt = i }
        else { let f = NSTextField(labelWithString: c?.identifier.rawValue == "name" ? (b.url.pathExtension.lowercased() == "mp4" ? "🎬 " : "") + b.url.deletingPathExtension().lastPathComponent : zeit.string(from: b.wann)); f.lineBreakMode = .byTruncatingMiddle; f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); inhalt = f }
        inhalt.translatesAutoresizingMaskIntoConstraints = false; z.addSubview(inhalt)
        var r = [inhalt.leadingAnchor.constraint(equalTo: z.leadingAnchor, constant: 2), inhalt.trailingAnchor.constraint(equalTo: z.trailingAnchor, constant: -2), inhalt.centerYAnchor.constraint(equalTo: z.centerYAnchor)]
        if inhalt is NSImageView { r.append(inhalt.heightAnchor.constraint(equalToConstant: 84)) }
        NSLayoutConstraint.activate(r); return z
    }
    @objc func oeffnen() { auswahl.forEach { NSWorkspace.shared.open($0) } }
    @objc func zeigen() { if !auswahl.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(auswahl) } }
    @objc func umbenennen() {
        guard let u = auswahl.first else { return }
        let a = NSAlert(); a.messageText = "Umbenennen"; a.informativeText = "„NanoVNA_“ bleibt automatisch vorne stehen."
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24)); f.stringValue = String(u.deletingPathExtension().lastPathComponent.dropFirst(Bildordner.vorsatz.count))
        a.accessoryView = f; a.addButton(withTitle: "Umbenennen"); a.addButton(withTitle: "Abbrechen"); a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do { _ = try ordner.benenne(u, f.stringValue) } catch { meldeFehler("Umbenennen ging nicht", error) }
        lade()
    }
    @objc func loeschen() {
        let u = auswahl; guard !u.isEmpty else { return }
        let a = NSAlert(); a.messageText = u.count == 1 ? "Diese Aufnahme in den Papierkorb legen?" : "\(u.count) Aufnahmen in den Papierkorb legen?"
        a.informativeText = "Du kannst sie von dort zurückholen."; a.addButton(withTitle: "In den Papierkorb"); a.addButton(withTitle: "Abbrechen")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do { for x in u { _ = try ordner.papierkorb(x) } } catch { meldeFehler("Das ging nicht", error) }
        lade()
    }
}
