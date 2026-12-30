// Zeigt die Fotos, die unterwegs auf der Speicherkarte des NanoVNA gelandet sind. Liest nur, löscht nichts auf der Karte.
import AppKit

final class Kartenfotos: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let v: Verbindung, ordner: Bildordner, gesichert: () -> Void
    private(set) var namen: [String] = [], fotos: [String: CGImage] = [:]
    private var laedt = false, durchgang = 0
    let fenster = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 620), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let tabelle = NSTableView(); private let gross = NSImageView(), text = NSTextField(labelWithString: "")
    private var knoepfe: [NSButton] = []

    init(_ v: Verbindung, _ o: Bildordner, gesichert: @escaping () -> Void) {
        self.v = v; ordner = o; self.gesichert = gesichert; super.init()
        fenster.title = "Fotos auf dem NanoVNA"; fenster.isReleasedWhenClosed = false; fenster.delegate = self; fenster.contentMinSize = NSSize(width: 520, height: 320)
        let c = NSTableColumn(identifier: .init("foto")); c.width = 210; tabelle.addTableColumn(c); tabelle.headerView = nil
        tabelle.rowHeight = 90; tabelle.allowsMultipleSelection = true; tabelle.dataSource = self; tabelle.delegate = self
        let rolle = NSScrollView(); rolle.documentView = tabelle; rolle.hasVerticalScroller = true
        gross.imageScaling = .scaleProportionallyUpOrDown
        for r in [NSLayoutConstraint.Orientation.horizontal, .vertical] { gross.setContentCompressionResistancePriority(.defaultLow, for: r) }
        knoepfe = [("In Downloads sichern", #selector(sichern)), ("Alle sichern", #selector(alleSichern)), ("Neu laden", #selector(neuLaden))].map { NSButton(title: $0.0, target: self, action: $0.1) }
        text.lineBreakMode = .byTruncatingTail; text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let reihe = NSStackView(views: knoepfe), w = NSView(); fenster.contentView = w
        for x in [rolle, gross, text, reihe] as [NSView] { x.translatesAutoresizingMaskIntoConstraints = false; w.addSubview(x) }
        NSLayoutConstraint.activate([
            rolle.topAnchor.constraint(equalTo: w.topAnchor), rolle.leadingAnchor.constraint(equalTo: w.leadingAnchor), rolle.widthAnchor.constraint(equalToConstant: 230), rolle.bottomAnchor.constraint(equalTo: text.topAnchor, constant: -10),
            gross.topAnchor.constraint(equalTo: w.topAnchor, constant: 10), gross.leadingAnchor.constraint(equalTo: rolle.trailingAnchor, constant: 10), gross.trailingAnchor.constraint(equalTo: w.trailingAnchor, constant: -10), gross.bottomAnchor.constraint(equalTo: rolle.bottomAnchor),
            text.leadingAnchor.constraint(equalTo: w.leadingAnchor, constant: 14), text.trailingAnchor.constraint(equalTo: w.trailingAnchor, constant: -14), text.bottomAnchor.constraint(equalTo: reihe.topAnchor, constant: -10),
            reihe.leadingAnchor.constraint(equalTo: w.leadingAnchor, constant: 14), reihe.bottomAnchor.constraint(equalTo: w.bottomAnchor, constant: -12)])
        fenster.center(); stand()
    }
    func zeige() { fenster.makeKeyAndOrderFront(nil); if !laedt { neuLaden() } }
    func windowWillClose(_ n: Notification) { v.kartePause() }
    @objc func neuLaden() {
        guard !laedt else { return }
        laedt = true; durchgang += 1; let d = durchgang; namen = []; fotos = [:]; gross.image = nil; tabelle.reloadData(); text.stringValue = "Lese die Speicherkarte …"; stand()
        v.holeFotos { e in DispatchQueue.main.async { [self] in
            guard d == durchgang else { return }
            switch e {
            case .liste(let n): namen = n; tabelle.reloadData(); text.stringValue = "\(n.count) Fotos gefunden, lade …"
            case .foto(let n, let daten):
                fotos[n] = NSBitmapImageRep(data: daten)?.cgImage
                if let i = namen.firstIndex(of: n) { tabelle.reloadData(forRowIndexes: [i], columnIndexes: [0]) }
                text.stringValue = "Lade Fotos: \(fotos.count) von \(namen.count)"
                if tabelle.selectedRow < 0 { tabelle.selectRowIndexes([0], byExtendingSelection: false) }
                zeigeGross()
            case .ende(let f): laedt = false; text.stringValue = f ?? (namen.isEmpty ? "Auf der Karte sind keine Fotos." : "\(fotos.count) von \(namen.count) Fotos geladen")
            }
            stand()
        } }
    }
    private var auswahl: [String] { tabelle.selectedRowIndexes.filter { $0 < namen.count }.map { namen[$0] }.filter { fotos[$0] != nil } }
    private func stand() { knoepfe[0].isEnabled = !auswahl.isEmpty; knoepfe[1].isEnabled = !laedt && !fotos.isEmpty; knoepfe[2].isEnabled = !laedt }
    private func zeigeGross() { gross.image = auswahl.first.flatMap { fotos[$0] }.map { NSImage(cgImage: $0, size: .zero) } }
    func tableViewSelectionDidChange(_ n: Notification) { zeigeGross(); stand() }
    func numberOfRows(in t: NSTableView) -> Int { namen.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let n = namen[row], i = NSImageView(), f = NSTextField(labelWithString: (n as NSString).deletingPathExtension); i.imageScaling = .scaleProportionallyUpOrDown
        i.image = fotos[n].map { NSImage(cgImage: $0, size: .zero) }
        let s = NSStackView(views: [i, f]); s.spacing = 10; NSLayoutConstraint.activate([i.widthAnchor.constraint(equalToConstant: 56), i.heightAnchor.constraint(equalToConstant: 84)]); return s
    }
    @objc func sichern() { ablegen(auswahl) }
    @objc func alleSichern() { ablegen(namen.filter { fotos[$0] != nil }) }
    private func ablegen(_ n: [String]) {
        do { for x in n { _ = try ordner.sichere(fotos[x]!, (x as NSString).deletingPathExtension) }
            text.stringValue = n.count == 1 ? "\(n[0]) liegt im Download-Ordner" : "\(n.count) Fotos liegen im Download-Ordner"; gesichert()
        } catch { meldeFehler("Sichern im Download-Ordner ging nicht", error) }
    }
}
