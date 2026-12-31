// Startbild: macht aus einem Bild 320 x 480 Punkte mit 4 Farben und packt es wie deutsch/startbild.py (Bit-Kodierer wie LZMA).
import AppKit

let breite = 320, hoehe = 480

struct Fehler: LocalizedError { let text: String; init(_ t: String) { text = t }; var errorDescription: String? { text } }
struct Farbe: Equatable {
    var r: Int, g: Int, b: Int
    /// Auf die Farben des Bildschirms gerundet (5, 6 und 5 Bit)
    var gerundet: Farbe { Farbe(r: r & 0xf8, g: g & 0xfc, b: b & 0xf8) }
    /// Wie RGB565() in nanovna.h
    var code: UInt16 { UInt16((g & 0x1c) << 11 | (b & 0xf8) << 5 | (r & 0xf8) | (g & 0xe0) >> 5) }
    /// So zeigt es der Bildschirm
    var sichtbar: [UInt8] { [UInt8((r >> 3) * 255 / 31), UInt8((g >> 2) * 255 / 63), UInt8((b >> 3) * 255 / 31)] }
    func abstand(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let a = Float(r) - x, c = Float(g) - y, d = Float(b) - z
        return 2 * a * a + 4 * c * c + 3 * d * d
    }
}

struct Startbild {
    var punkte: [UInt8]          // Farbnummer 0 bis 3 je Punkt
    var farben: [Farbe]
    var daten: [UInt8]
    var stufe: Int               // 0 = unverändert, höher = stärker vereinfacht

    var pixel: [UInt8] { punkte.flatMap { farben[Int($0)].sichtbar } }
    var bild: NSImage? {
        let p = pixel
        guard let q = CGDataProvider(data: Data(p) as CFData),
              let c = CGImage(width: breite, height: hoehe, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: breite * 3,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                              provider: q, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: c, size: NSSize(width: breite, height: hoehe))
    }
}

private struct Packer {
    var low: UInt64 = 0, r: UInt32 = 0xFFFF_FFFF, cache: UInt64 = 0, n = 1
    var aus: [UInt8] = [], p = [UInt32](repeating: 1024, count: 256 * 4)
    mutating func schieben() {
        if low < 0xFF00_0000 || low > 0xFFFF_FFFF {
            let c = low >> 32; var t = cache
            while n > 0 { aus.append(UInt8((t + c) & 255)); t = 255; n -= 1 }
            cache = (low >> 24) & 255
        }
        n += 1; low = (low & 0xFF_FFFF) << 8
    }
    mutating func bit(_ k: Int, _ b: Int) {
        let w = p[k], m = (r >> 11) * w
        if b != 0 { low += UInt64(m); r -= m; p[k] = w - (w >> 4) } else { r = m; p[k] = w + ((2048 - w) >> 4) }
        while r < 1 << 24 { r <<= 8; schieben() }
    }
}
func packe(_ z: [UInt8]) -> [UInt8] {
    var e = Packer()
    for y in 0..<hoehe { for x in 0..<breite {
        func g(_ i: Int, _ j: Int) -> Int { x + i >= 0 && x + i < breite && y + j >= 0 ? Int(z[(y + j) * breite + x + i]) : 0 }
        let c = (g(-1, 0) | g(0, -1) << 2 | g(1, -1) << 4 | g(-1, -1) << 6) * 4, v = Int(z[y * breite + x])
        e.bit(c + 1, v >> 1); e.bit(c + (2 | v >> 1), v & 1)
    } }
    for _ in 0..<5 { e.schieben() }
    var o = Array(e.aus.dropFirst())
    while o.count > 5, o.last == 0 { o.removeLast() }
    return o
}

/// Bild laden, drehen wie in der Kamera vorgesehen und auf den Bildschirm legen. Unten bleibt Platz für den Text.
private func lade(_ url: URL, bildhoehe: Int, fuellen: Bool) throws -> [Float] {
    guard let q = CGImageSourceCreateWithURL(url as CFURL, nil),
          let c = CGImageSourceCreateThumbnailAtIndex(q, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary)
    else { throw Fehler("Dieses Bild kann ich nicht lesen.") }
    var roh = [UInt8](repeating: 0, count: breite * hoehe * 4)
    roh.withUnsafeMutableBytes { p in
        guard let k = CGContext(data: p.baseAddress, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: breite * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        k.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); k.fill(CGRect(x: 0, y: 0, width: breite, height: hoehe))
        let feld = CGRect(x: 0, y: hoehe - bildhoehe, width: breite, height: bildhoehe)
        let fx = feld.width / CGFloat(c.width), fy = feld.height / CGFloat(c.height), f = fuellen ? max(fx, fy) : min(fx, fy)
        let w = CGFloat(c.width) * f, h = CGFloat(c.height) * f
        k.clip(to: feld); k.interpolationQuality = .high
        k.draw(c, in: CGRect(x: feld.midX - w / 2, y: feld.midY - h / 2, width: w, height: h))
    }
    return (0..<breite * hoehe * 3).map { Float(roh[$0 / 3 * 4 + $0 % 3]) }
}

private func weich(_ a: [Float], _ radius: Int) -> [Float] {
    if radius == 0 { return a }
    var a = a, b = a; let n = Float(2 * radius + 1)
    func lauf(_ q: [Float], _ z: inout [Float], _ laenge: Int, _ schritt: Int, _ start: Int) {
        func w(_ i: Int) -> Float { q[start + min(max(i, 0), laenge - 1) * schritt] }
        var s: Float = 0; for i in -radius...radius { s += w(i) }
        for i in 0..<laenge { z[start + i * schritt] = s / n; s += w(i + radius + 1) - w(i - radius) }
    }
    for _ in 0..<2 {
        for y in 0..<hoehe { for c in 0..<3 { lauf(a, &b, breite, 3, y * breite * 3 + c) } }
        for x in 0..<breite { for c in 0..<3 { lauf(b, &a, hoehe, breite * 3, x * 3 + c) } }
    }
    return a
}

/// Sucht passende Farben (k-Means). Die festen bleiben, wie sie sind.
private func farben(_ a: [Float], _ zahl: Int, fest: [Farbe]) -> [Farbe] {
    var f = fest; let probe = stride(from: 0, to: a.count, by: 3 * 7)
    if f.isEmpty {      // Anfang: die häufigste Farbe
        var h = [Int: Int](); for i in probe { h[(Int(a[i]) >> 5) << 10 | (Int(a[i + 1]) >> 5) << 5 | Int(a[i + 2]) >> 5, default: 0] += 1 }
        let k = h.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key
        f = [Farbe(r: (k >> 10) * 32 + 16, g: (k >> 5 & 31) * 32 + 16, b: (k & 31) * 32 + 16)]
    }
    while f.count < zahl {      // dann jeweils die Farbe, die bisher am schlechtesten getroffen wird und trotzdem oft vorkommt
        var h = [Int: Float]()
        for i in probe { h[(Int(a[i]) >> 4) << 10 | (Int(a[i + 1]) >> 4) << 5 | Int(a[i + 2]) >> 4, default: 0] += f.map { $0.abstand(a[i], a[i + 1], a[i + 2]) }.min()! }
        let k = h.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key
        f.append(Farbe(r: (k >> 10) * 16 + 8, g: (k >> 5 & 31) * 16 + 8, b: (k & 31) * 16 + 8))
    }
    for _ in 0..<12 {
        var s = [[Float]](repeating: [0, 0, 0, 0], count: f.count)
        for i in probe {
            let k = f.indices.min { f[$0].abstand(a[i], a[i + 1], a[i + 2]) < f[$1].abstand(a[i], a[i + 1], a[i + 2]) }!
            s[k][0] += a[i]; s[k][1] += a[i + 1]; s[k][2] += a[i + 2]; s[k][3] += 1
        }
        for k in fest.count..<f.count where s[k][3] > 0 { f[k] = Farbe(r: Int(s[k][0] / s[k][3]), g: Int(s[k][1] / s[k][3]), b: Int(s[k][2] / s[k][3])) }
    }
    f = f.map(\.gerundet); while f.count < 4 { f.append(f[0]) }
    return f
}

/// Flecken unter m Punkten nehmen die häufigste Farbe ihrer Nachbarn an
private func ohneFlecken(_ z: [UInt8], _ m: Int) -> [UInt8] {
    if m == 0 { return z }
    var z = z, war = [Bool](repeating: false, count: z.count)
    for s in z.indices where !war[s] {
        let v = z[s]; var fleck = [s], i = 0, nachbar = [0, 0, 0, 0]; war[s] = true
        while i < fleck.count {
            let q = fleck[i], x = q % breite; i += 1
            for (ok, k) in [(x > 0, q - 1), (x < breite - 1, q + 1), (q >= breite, q - breite), (q + breite < z.count, q + breite)] where ok {
                if z[k] != v { nachbar[Int(z[k])] += 1 } else if !war[k] { war[k] = true; fleck.append(k) }
            }
        }
        if fleck.count < m, let w = nachbar.indices.max(by: { nachbar[$0] < nachbar[$1] }), nachbar[w] > 0 { for q in fleck { z[q] = UInt8(w) } }
    }
    return z
}

/// Der Text als Schwarzweiß-Maske für die unteren 100 Zeilen
private func textmaske(_ text: String) -> [Bool] {
    var roh = [UInt8](repeating: 0, count: breite * hoehe), g: CGFloat = 56
    func zeile(_ g: CGFloat) -> NSAttributedString { NSAttributedString(string: text, attributes: [.font: NSFont.boldSystemFont(ofSize: g), .foregroundColor: NSColor.white]) }
    while g > 8, zeile(g).size().width > 300 { g -= 1 }
    roh.withUnsafeMutableBytes { p in
        guard let k = CGContext(data: p.baseAddress, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: breite,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: k, flipped: false)
        let s = zeile(g).size(); zeile(g).draw(at: NSPoint(x: (CGFloat(breite) - s.width) / 2, y: 50 - s.height / 2))
        NSGraphicsContext.restoreGraphicsState()
    }
    return roh.map { $0 > 127 }
}

/// Wandelt das Bild um und vereinfacht es so lange, bis es in den Platz passt
func startbild(aus url: URL?, text: String, fuellen: Bool, platz: Int) throws -> Startbild {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines), mitText = !text.isEmpty
    if url == nil && !mitText { throw Fehler("Bitte ein Bild oder einen Text angeben.") }
    let h = mitText ? hoehe - 100 : hoehe
    let a = try url.map { try lade($0, bildhoehe: h, fuellen: fuellen) } ?? [Float](repeating: 0, count: breite * hoehe * 3)
    let maske = mitText ? textmaske(text) : [], fest = mitText ? [Farbe(r: 0, g: 0, b: 0), Farbe(r: 255, g: 255, b: 255)] : []
    let stufen = [(0, 4, 0), (0, 4, 12), (1, 4, 20), (1, 4, 40), (2, 4, 60), (3, 4, 100), (4, 4, 200), (5, 4, 400), (4, 3, 300), (6, 3, 600), (6, 2, 500), (10, 2, 1500)]
    for (i, (radius, zahl, fleck)) in stufen.enumerated() {
        let w = weich(a, radius), f = farben(w, zahl, fest: fest)
        var z = [UInt8](repeating: 0, count: breite * hoehe)
        for k in 0..<breite * h { var d = Float.infinity; for n in 0..<zahl { let e = f[n].abstand(w[3 * k], w[3 * k + 1], w[3 * k + 2]); if e < d { d = e; z[k] = UInt8(n) } } }
        z = ohneFlecken(z, fleck)
        if mitText { for k in breite * h..<breite * hoehe { z[k] = maske[k] ? 1 : 0 } }
        let o = packe(z)
        if o.count <= platz { return Startbild(punkte: z, farben: f, daten: o, stufe: i) }
    }
    throw Fehler("Dieses Bild ist zu detailreich für den kleinen Speicher. Bitte ein einfacheres nehmen, zum Beispiel ein Logo.")
}
