// Firmware-Dateien lesen und das NanoVNA-H4 über dfu-util sichern, beschreiben und prüfen
import Foundation

let anfang = 0x0800_0000, groesse = 262_144, seite = 2048
let brett = Data("NanoVNA-H 4".utf8)        // steht in jeder Firmware für den H4
let kennung = Data("DTBILD01".utf8)

private extension Data {
    func zahl(_ o: Int, _ n: Int) -> Int { (0..<n).reduce(0) { $0 | Int(self[startIndex + o + $1]) << (8 * $1) } }
    mutating func setze(_ o: Int, _ n: Int, _ w: Int) { for i in 0..<n { self[startIndex + o + i] = UInt8(w >> (8 * i) & 255) } }
}
private func le(_ w: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8(w >> (8 * $0) & 255) }) }
private func crc(_ d: Data) -> Int {        // wie am Ende jeder .dfu
    var c: UInt32 = 0xFFFF_FFFF
    for b in d { c ^= UInt32(b); for _ in 0..<8 { c = c & 1 != 0 ? c >> 1 ^ 0xEDB8_8320 : c >> 1 } }
    return Int(c)
}

struct Firmware {
    var teile: [(adresse: Int, daten: Data)]

    init(dfu url: URL) throws {
        let d = try Data(contentsOf: url), kaputt = Fehler("Die Datei ist beschädigt oder keine passende .dfu.")
        guard d.count > 301, d.prefix(5) == Data("DfuSe".utf8), d[10] == 1, d.zahl(6, 4) == d.count - 16, crc(d.dropLast(4)) == d.zahl(d.count - 4, 4) else { throw kaputt }
        guard d.zahl(d.count - 12, 2) == 0x0483, d.zahl(d.count - 14, 2) == 0xDF11, d[11..<17] == Data("Target".utf8), d[17] == 0 else { throw kaputt }
        teile = []; var o = 11 + 274
        for _ in 0..<min(d.zahl(281, 4), 64) {
            guard o + 8 <= d.count - 16 else { throw kaputt }
            let a = d.zahl(o, 4), n = d.zahl(o + 4, 4); o += 8
            guard n > 0, o + n <= d.count - 16 else { throw kaputt }
            teile.append((a, Data(d[o..<o + n]))); o += n
        }
        guard o == d.count - 16, !teile.isEmpty else { throw kaputt }
        guard teile.contains(where: { $0.daten.range(of: brett) != nil }) else { throw Fehler("Diese Firmware ist nicht für den NanoVNA-H4.") }
        guard teile.contains(where: { $0.adresse == anfang && plausibel($0.daten) }) else { throw Fehler("In der Datei fehlt der Anfang der Firmware.") }
        // Werkskalibrierung (0x08023800 bis 0x08028000) und DipStick-Speicher (ab 0x0802D800) bleiben unberührt
        for t in teile {
            let e = t.adresse + t.daten.count
            guard t.adresse >= anfang, t.adresse % seite == 0, e <= 0x0802_3800 || (t.adresse >= 0x0802_8000 && e <= 0x0802_D800)
            else { throw Fehler("Diese Datei würde die Kalibrierung überschreiben. Ich spiele sie nicht auf.") }
        }
    }

    init(sicherung url: URL) throws {
        let d = try Data(contentsOf: url)
        guard d.count == groesse, plausibel(d), d.range(of: brett) != nil else { throw Fehler("Das ist keine vollständige Sicherung eines NanoVNA-H4.") }
        teile = [(anfang, d)]
    }

    /// Wo das Startbild liegt: Teil, Stelle und Platz in Bytes. Fehlt es, kann die Firmware kein austauschbares Startbild.
    var bildplatz: (teil: Int, stelle: Int, platz: Int)? {
        var t: (Int, Int, Int)?
        for (i, x) in teile.enumerated() {
            var ab = x.daten.startIndex
            while let r = x.daten.range(of: kennung, in: ab..<x.daten.endIndex) {
                if t != nil { return nil }      // doppelt: lieber nichts anfassen
                let s = r.lowerBound - x.daten.startIndex
                guard s + 20 <= x.daten.count else { return nil }
                let p = x.daten.zahl(s + 8, 2)
                guard (100...20000).contains(p), s + 20 + p <= x.daten.count else { return nil }
                t = (i, s, p); ab = r.upperBound
            }
        }
        return t
    }

    /// nil = kein Startbild
    mutating func setze(_ b: Startbild?) throws {
        guard let (i, s, p) = bildplatz else { throw Fehler("Diese Firmware hat keinen Platz für ein eigenes Startbild. Das geht ab Fassung 13.") }
        let d = b?.daten ?? []
        guard d.count <= p else { throw Fehler("Das Startbild ist zu groß.") }
        teile[i].daten.setze(s + 10, 2, d.count)
        if let b { for k in 0..<4 { teile[i].daten.setze(s + 12 + 2 * k, 2, Int(b.farben[k].code)) } }
        let a = teile[i].daten.startIndex + s + 20
        teile[i].daten.replaceSubrange(a..<a + p, with: d + [UInt8](repeating: 0, count: p - d.count))
    }

    /// Wie tools/dfuse_pack.py
    var alsDFU: Data {
        var e = Data(); for t in teile { e.append(le(t.adresse, 4)); e.append(le(t.daten.count, 4)); e.append(t.daten) }
        let ziel: [Data] = [Data("Target".utf8), le(0, 1), le(1, 4), Data("ST...".utf8), Data(count: 250), le(e.count, 4), le(teile.count, 4), e]
        let vorne: [Data] = [Data("DfuSe".utf8), le(1, 1), le(11 + 274 + e.count, 4), le(1, 1)]
        let hinten: [Data] = [le(0, 2), le(0xDF11, 2), le(0x0483, 2), le(0x011A, 2), Data("UFD".utf8), le(16, 1)]
        let d = Data((vorne + ziel + hinten).joined())
        return d + le(crc(d), 4)
    }
}

/// Der Anfang jeder STM32-Firmware: Stapel im Arbeitsspeicher, Start im Programmspeicher
func plausibel(_ d: Data) -> Bool {
    d.count > 8 && d.zahl(0, 4) >> 16 == 0x2000 && (anfang..<anfang + groesse).contains(d.zahl(4, 4))
}

enum Zustand: Equatable { case keins, bereit, mehrere, fremd, werkzeugfehler }

final class Geraet {
    let werkzeug: URL
    init(werkzeug: URL) { self.werkzeug = werkzeug }
    /// Schritt und Fortschritt von 0 bis 1, kommt nicht im Hauptfaden an
    var melde: (String, Double) -> Void = { _, _ in }

    private func starte(_ a: [String], _ text: String? = nil) -> (ok: Bool, ausgabe: String) {
        let p = Process(), r = Pipe(); p.executableURL = werkzeug; p.arguments = a; p.standardOutput = r; p.standardError = r; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (false, "dfu-util startet nicht: \(error.localizedDescription)") }
        var alles = Data()
        while case let d = r.fileHandleForReading.availableData, !d.isEmpty {
            alles += d
            if let text, let s = String(data: d, encoding: .utf8), let w = s.range(of: #"\d+(?=%)"#, options: [.regularExpression, .backwards]), let z = Double(s[w]) {
                melde(s.contains("Erase") && !s.contains("Download") ? "Speicher wird gelöscht" : text, z / 100)
            }
        }
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: alles, as: UTF8.self))
    }

    func suche() -> Zustand {
        let (ok, t) = starte(["-l"])
        if !ok && !t.contains("Found DFU") { return t.contains("dfu-util 0.") ? .keins : .werkzeugfehler }
        let z = t.split(separator: "\n").filter { $0.contains("Found DFU: [0483:df11]") && $0.contains("alt=0") }
        if z.isEmpty { return .keins }
        if z.count > 1 { return .mehrere }
        return z[0].contains("@Internal Flash  /0x08000000/128*0002Kg") ? .bereit : .fremd
    }

    private func lies(_ text: String) throws -> Data {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("nanovna-\(UUID().uuidString).bin"); defer { try? FileManager.default.removeItem(at: u) }
        melde(text, 0)
        let (ok, t) = starte(["-d", "0483:df11", "-a", "0", "-s", "0x08000000:\(groesse)", "-U", u.path], text)
        guard ok, let d = try? Data(contentsOf: u), d.count == groesse else { throw Fehler("Das Gerät ließ sich nicht auslesen. Bitte Kabel prüfen und noch einmal versuchen.\n\n" + ende(t)) }
        return d
    }
    private func ende(_ t: String) -> String { t.split(whereSeparator: \.isNewline).suffix(3).joined(separator: "\n") }

    /// Liest zweimal, vergleicht und speichert. Die Datei wird danach noch einmal geprüft.
    func sichere(in ordner: URL) throws -> (datei: URL, daten: Data) {
        guard suche() == .bereit else { throw Fehler("Es ist nicht genau ein NanoVNA-H4 im DFU-Modus verbunden.") }
        let a = try lies("Sicherung, 1. Durchgang"), b = try lies("Sicherung, 2. Durchgang")
        guard a == b else { throw Fehler("Die beiden Sicherungen sind verschieden. Es wurde nichts verändert. Bitte ein anderes Kabel versuchen.") }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let u = ordner.appendingPathComponent("NanoVNA-H4_\(f.string(from: Date())).bin")
        do {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            try a.write(to: u, options: .withoutOverwriting)
        } catch { throw Fehler("Die Sicherung ließ sich nicht speichern. Es wurde nichts verändert.\n\n\(error.localizedDescription)") }
        guard (try? Data(contentsOf: u)) == a else { throw Fehler("Die gespeicherte Sicherung stimmt nicht. Es wurde nichts verändert.") }
        return (u, a)
    }

    /// Sichern, schreiben, zurücklesen, vergleichen. `frage` kommt, wenn auf dem Gerät keine H4-Firmware zu erkennen ist.
    func spiele(_ f: Firmware, sichernIn ordner: URL, frage: () -> Bool) throws -> URL {
        let (sicherung, vorher) = try sichere(in: ordner)
        if vorher.range(of: Data("tinySA".utf8)) != nil { throw Fehler("Das ist ein tinySA, kein NanoVNA-H4. Es wurde nichts verändert.") }
        if vorher.range(of: brett) == nil, !frage() { throw Fehler("Abgebrochen. Es wurde nichts verändert.") }
        guard suche() == .bereit else { throw Fehler("Das Gerät ist nicht mehr verbunden. Es wurde nichts verändert.") }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("nanovna-\(UUID().uuidString).dfu"); defer { try? FileManager.default.removeItem(at: u) }
        try f.alsDFU.write(to: u)
        let hilfe = "\n\nDas Gerät ist nicht kaputt: Lass es im DFU-Modus, prüfe das Kabel und starte das Aufspielen noch einmal.\n\nSicherung: \(sicherung.lastPathComponent)"
        melde("Firmware wird geschrieben", 0)
        let (ok, t) = starte(["-d", "0483:df11", "-a", "0", "-D", u.path], "Firmware wird geschrieben")
        guard ok else { throw Fehler("Das Aufspielen ist fehlgeschlagen." + hilfe + "\n\n" + ende(t)) }
        let nachher: Data
        do { nachher = try lies("Prüfung: zurücklesen") } catch { throw Fehler("Die Prüfung nach dem Aufspielen hat nicht geklappt." + hilfe) }
        var seiten = Set<Int>()
        for t in f.teile {
            let o = t.adresse - anfang
            guard nachher[o..<o + t.daten.count] == t.daten else { throw Fehler("Die Prüfung hat Fehler gefunden." + hilfe) }
            seiten.formUnion(o / seite...(o + t.daten.count - 1) / seite)
        }
        for s in 0..<groesse / seite where !seiten.contains(s) {
            let r = s * seite..<(s + 1) * seite
            guard vorher[r] == nachher[r] else { throw Fehler("Außerhalb der Firmware hat sich etwas verändert. Bitte die Sicherung zurückspielen: \(sicherung.lastPathComponent)") }
        }
        return sicherung
    }
}
