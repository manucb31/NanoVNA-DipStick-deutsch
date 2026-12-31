// Startbild packen, Firmware-Dateien pruefen und das NanoVNA-H4 ueber dfu-util sichern, beschreiben und pruefen.
// Gleicher Ablauf wie mac/flasher (startbild.swift, geraet.swift).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

public class Fehler : Exception { public Fehler(string t) : base(t) { } }

public struct Farbe {
    public int R, G, B;
    public Farbe(int r, int g, int b) { R = r; G = g; B = b; }
    public Farbe Gerundet => new Farbe(R & 0xf8, G & 0xfc, B & 0xf8);
    public int Code => (G & 0x1c) << 11 | (B & 0xf8) << 5 | (R & 0xf8) | (G & 0xe0) >> 5;      // wie RGB565() in nanovna.h
    public byte[] Sichtbar => new[] { (byte)((R >> 3) * 255 / 31), (byte)((G >> 2) * 255 / 63), (byte)((B >> 3) * 255 / 31) };
    public float Abstand(float x, float y, float z) { float a = R - x, c = G - y, d = B - z; return 2 * a * a + 4 * c * c + 3 * d * d; }
}

public class Startbild {
    public const int Breite = 320, Hoehe = 480, Texthoehe = 100;
    public byte[] Punkte; public Farbe[] Farben; public byte[] Daten; public int Stufe;
    public byte[] Pixel { get { var o = new byte[Punkte.Length * 3]; for (int i = 0; i < Punkte.Length; i++) Array.Copy(Farben[Punkte[i]].Sichtbar, 0, o, 3 * i, 3); return o; } }

    class Packer {
        ulong low; uint r = 0xFFFFFFFF; ulong cache; int n = 1; public List<byte> Aus = new List<byte>(); uint[] p = Enumerable.Repeat(1024u, 1024).ToArray();
        public void Schieben() {
            if (low < 0xFF000000UL || low > 0xFFFFFFFFUL) {
                ulong c = low >> 32, t = cache;
                while (n > 0) { Aus.Add((byte)((t + c) & 255)); t = 255; n--; }
                cache = (low >> 24) & 255;
            }
            n++; low = (low & 0xFFFFFF) << 8;
        }
        public void Bit(int k, int b) {
            uint w = p[k], m = (r >> 11) * w;
            if (b != 0) { low += m; r -= m; p[k] = w - (w >> 4); } else { r = m; p[k] = w + ((2048 - w) >> 4); }
            while (r < 1u << 24) { r <<= 8; Schieben(); }
        }
    }
    public static byte[] Packe(byte[] z) {
        var e = new Packer();
        for (int y = 0; y < Hoehe; y++) for (int x = 0; x < Breite; x++) {
            int i = y * Breite + x, l = x > 0 ? z[i - 1] : 0, o = y > 0 ? z[i - Breite] : 0, or = y > 0 && x < Breite - 1 ? z[i - Breite + 1] : 0, ol = y > 0 && x > 0 ? z[i - Breite - 1] : 0;
            int c = (l | o << 2 | or << 4 | ol << 6) * 4, v = z[i];
            e.Bit(c + 1, v >> 1); e.Bit(c + (2 | v >> 1), v & 1);
        }
        for (int i = 0; i < 5; i++) e.Schieben();
        var a = e.Aus.Skip(1).ToList(); while (a.Count > 5 && a[a.Count - 1] == 0) a.RemoveAt(a.Count - 1);
        return a.ToArray();
    }

    static void Lauf(float[] q, float[] z, int laenge, int schritt, int start, int radius) {
        float n = 2 * radius + 1, s = 0; Func<int, float> w = i => q[start + Math.Min(Math.Max(i, 0), laenge - 1) * schritt];
        for (int i = -radius; i <= radius; i++) s += w(i);
        for (int i = 0; i < laenge; i++) { z[start + i * schritt] = s / n; s += w(i + radius + 1) - w(i - radius); }
    }
    static float[] Weich(float[] a, int radius) {
        if (radius == 0) return a;
        a = (float[])a.Clone(); var b = new float[a.Length];
        for (int k = 0; k < 2; k++) {
            for (int y = 0; y < Hoehe; y++) for (int c = 0; c < 3; c++) Lauf(a, b, Breite, 3, y * Breite * 3 + c, radius);
            for (int x = 0; x < Breite; x++) for (int c = 0; c < 3; c++) Lauf(b, a, Hoehe, Breite * 3, x * 3 + c, radius);
        }
        return a;
    }
    static int Naechste(List<Farbe> f, float[] a, int i, out float d) {
        int k = 0; d = float.MaxValue;
        for (int n = 0; n < f.Count; n++) { float e = f[n].Abstand(a[i], a[i + 1], a[i + 2]); if (e < d) { d = e; k = n; } }
        return k;
    }
    static Farbe[] Suche(float[] a, int zahl, Farbe[] fest) {      // k-Means, die festen Farben bleiben
        var f = fest.ToList(); const int S = 21; float d;
        while (f.Count < zahl) {      // zuerst die haeufigste Farbe, danach jeweils die am schlechtesten getroffene
            var h = new Dictionary<int, float>();
            for (int i = 0; i < a.Length; i += S) {
                int k = ((int)a[i] >> 4) << 10 | ((int)a[i + 1] >> 4) << 5 | (int)a[i + 2] >> 4; float g = 1; if (f.Count > 0) Naechste(f, a, i, out g);
                float w; h.TryGetValue(k, out w); h[k] = w + g;
            }
            int m = h.OrderByDescending(x => x.Value).ThenBy(x => x.Key).First().Key;
            f.Add(new Farbe((m >> 10) * 16 + 8, (m >> 5 & 31) * 16 + 8, (m & 31) * 16 + 8));
        }
        for (int r = 0; r < 12; r++) {
            var s = new double[f.Count, 4];
            for (int i = 0; i < a.Length; i += S) { int k = Naechste(f, a, i, out d); s[k, 0] += a[i]; s[k, 1] += a[i + 1]; s[k, 2] += a[i + 2]; s[k, 3]++; }
            for (int k = fest.Length; k < f.Count; k++) if (s[k, 3] > 0) f[k] = new Farbe((int)(s[k, 0] / s[k, 3]), (int)(s[k, 1] / s[k, 3]), (int)(s[k, 2] / s[k, 3]));
        }
        while (f.Count < 4) f.Add(f[0]);
        return f.Select(x => x.Gerundet).ToArray();
    }
    static void OhneFlecken(byte[] z, int m) {      // Flecken unter m Punkten nehmen die haeufigste Nachbarfarbe an
        if (m == 0) return;
        var war = new bool[z.Length]; var fleck = new List<int>();
        for (int s = 0; s < z.Length; s++) {
            if (war[s]) continue;
            byte v = z[s]; var nachbar = new int[4]; fleck.Clear(); fleck.Add(s); war[s] = true;
            for (int i = 0; i < fleck.Count; i++) {
                int q = fleck[i], x = q % Breite;
                for (int r = 0; r < 4; r++) {
                    int k = r == 0 ? (x > 0 ? q - 1 : -1) : r == 1 ? (x < Breite - 1 ? q + 1 : -1) : r == 2 ? q - Breite : q + Breite;
                    if (k < 0 || k >= z.Length) continue;
                    if (z[k] != v) nachbar[z[k]]++; else if (!war[k]) { war[k] = true; fleck.Add(k); }
                }
            }
            int w = Array.IndexOf(nachbar, nachbar.Max());
            if (fleck.Count < m && nachbar[w] > 0) foreach (int q in fleck) z[q] = (byte)w;
        }
    }

    /// rgb: 320 x 480 Punkte. text: null oder je Punkt, ob dort Schrift ist (zaehlt nur in den unteren 100 Zeilen).
    public static Startbild Aus(byte[] rgb, bool[] text, int platz) {
        var a = rgb.Select(x => (float)x).ToArray(); int h = text != null ? Hoehe - Texthoehe : Hoehe;
        var fest = text != null ? new[] { new Farbe(0, 0, 0), new Farbe(255, 255, 255) } : new Farbe[0];
        var stufen = new[] { new[] {0,4,0}, new[] {0,4,12}, new[] {1,4,20}, new[] {1,4,40}, new[] {2,4,60}, new[] {3,4,100}, new[] {4,4,200}, new[] {5,4,400}, new[] {4,3,300}, new[] {6,3,600}, new[] {6,2,500}, new[] {10,2,1500} };
        for (int i = 0; i < stufen.Length; i++) {
            var w = Weich(a, stufen[i][0]); var f = Suche(w, stufen[i][1], fest); var nutzbar = f.Take(stufen[i][1]).ToList();
            var z = new byte[Breite * Hoehe]; float d; for (int k = 0; k < Breite * h; k++) z[k] = (byte)Naechste(nutzbar, w, 3 * k, out d);
            OhneFlecken(z, stufen[i][2]);
            if (text != null) for (int k = Breite * h; k < z.Length; k++) z[k] = (byte)(text[k] ? 1 : 0);
            var o = Packe(z); if (o.Length <= platz) return new Startbild { Punkte = z, Farben = f, Daten = o, Stufe = i };
        }
        throw new Fehler("Dieses Bild ist zu detailreich für den kleinen Speicher. Bitte ein einfacheres nehmen, zum Beispiel ein Logo.");
    }
}

public class Teil { public int Adresse; public byte[] Daten; }

public class Firmware {
    public const int Anfang = 0x08000000, Groesse = 262144, Seite = 2048;
    public static readonly byte[] Brett = Encoding.ASCII.GetBytes("NanoVNA-H 4"), Kennung = Encoding.ASCII.GetBytes("DTBILD01");
    public List<Teil> Teile = new List<Teil>();

    public static int Finde(byte[] d, byte[] w, int ab = 0) {
        for (int i = ab; i <= d.Length - w.Length; i++) { int k = 0; while (k < w.Length && d[i + k] == w[k]) k++; if (k == w.Length) return i; }
        return -1;
    }
    static uint Crc(byte[] d, int n) { uint c = 0xFFFFFFFF; for (int i = 0; i < n; i++) { c ^= d[i]; for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? c >> 1 ^ 0xEDB88320 : c >> 1; } return c; }
    /// Der Anfang jeder STM32-Firmware: Stapel im Arbeitsspeicher, Start im Programmspeicher
    static bool Plausibel(byte[] d) { return d.Length > 8 && BitConverter.ToUInt32(d, 0) >> 16 == 0x2000 && BitConverter.ToUInt32(d, 4) >= Anfang && BitConverter.ToUInt32(d, 4) < Anfang + Groesse; }

    public static Firmware AusDfu(string pfad) {
        var d = File.ReadAllBytes(pfad); var kaputt = new Fehler("Die Datei ist beschädigt oder keine passende .dfu."); int n = d.Length;
        Func<int, string, bool> steht = (o, t) => Encoding.ASCII.GetString(d, o, t.Length) == t;
        if (n <= 301 || !steht(0, "DfuSe") || d[10] != 1 || BitConverter.ToUInt32(d, 6) != n - 16 || Crc(d, n - 4) != BitConverter.ToUInt32(d, n - 4)
            || BitConverter.ToUInt16(d, n - 12) != 0x0483 || BitConverter.ToUInt16(d, n - 14) != 0xDF11 || !steht(11, "Target") || d[17] != 0) throw kaputt;
        var f = new Firmware(); long p = 285; uint zahl = BitConverter.ToUInt32(d, 281);
        for (int i = 0; i < Math.Min(zahl, 64); i++) {
            if (p + 8 > n - 16) throw kaputt;
            uint a = BitConverter.ToUInt32(d, (int)p), l = BitConverter.ToUInt32(d, (int)p + 4); p += 8;
            if (l == 0 || p + l > n - 16) throw kaputt;
            // Werkskalibrierung (0x08023800 bis 0x08028000) und DipStick-Speicher (ab 0x0802D800) bleiben unberuehrt
            long e = (long)a + l;
            if (a < Anfang || a % Seite != 0 || !(e <= 0x08023800 || a >= 0x08028000 && e <= 0x0802D800)) throw new Fehler("Diese Datei würde die Kalibrierung überschreiben. Ich spiele sie nicht auf.");
            f.Teile.Add(new Teil { Adresse = (int)a, Daten = d.Skip((int)p).Take((int)l).ToArray() }); p += l;
        }
        if (p != n - 16 || f.Teile.Count == 0) throw kaputt;
        if (!f.Teile.Any(t => Finde(t.Daten, Brett) >= 0)) throw new Fehler("Diese Firmware ist nicht für den NanoVNA-H4.");
        if (!f.Teile.Any(t => t.Adresse == Anfang && Plausibel(t.Daten))) throw new Fehler("In der Datei fehlt der Anfang der Firmware.");
        return f;
    }
    public static Firmware AusSicherung(string pfad) {
        var d = File.ReadAllBytes(pfad);
        if (d.Length != Groesse || !Plausibel(d) || Finde(d, Brett) < 0) throw new Fehler("Das ist keine vollständige Sicherung eines NanoVNA-H4.");
        return new Firmware { Teile = { new Teil { Adresse = Anfang, Daten = d } } };
    }

    public bool Bildplatz(out Teil teil, out int stelle, out int platz) {
        teil = null; stelle = platz = 0;
        foreach (var t in Teile) for (int s = Finde(t.Daten, Kennung); s >= 0; s = Finde(t.Daten, Kennung, s + 8)) {
            if (teil != null || s + 20 > t.Daten.Length) { teil = null; return false; }      // doppelt: lieber nichts anfassen
            int p = BitConverter.ToUInt16(t.Daten, s + 8); if (p < 100 || p > 20000 || s + 20 + p > t.Daten.Length) { teil = null; return false; }
            teil = t; stelle = s; platz = p;
        }
        return teil != null;
    }
    public int Platz { get { Teil t; int s, p; return Bildplatz(out t, out s, out p) ? p : 0; } }
    public void Setze(Startbild b) {      // null = kein Startbild
        Teil t; int s, p; if (!Bildplatz(out t, out s, out p)) throw new Fehler("Diese Firmware hat keinen Platz für ein eigenes Startbild. Das geht ab Fassung 13.");
        var d = b == null ? new byte[0] : b.Daten; if (d.Length > p) throw new Fehler("Das Startbild ist zu groß.");
        t.Daten[s + 10] = (byte)d.Length; t.Daten[s + 11] = (byte)(d.Length >> 8);
        if (b != null) for (int k = 0; k < 4; k++) { t.Daten[s + 12 + 2 * k] = (byte)b.Farben[k].Code; t.Daten[s + 13 + 2 * k] = (byte)(b.Farben[k].Code >> 8); }
        Array.Clear(t.Daten, s + 20, p); Array.Copy(d, 0, t.Daten, s + 20, d.Length);
    }
    public byte[] AlsDfu() {      // wie tools/dfuse_pack.py
        var m = new MemoryStream(); var w = new BinaryWriter(m); int e = Teile.Sum(t => 8 + t.Daten.Length);
        w.Write(Encoding.ASCII.GetBytes("DfuSe")); w.Write((byte)1); w.Write(285 + e); w.Write((byte)1);
        w.Write(Encoding.ASCII.GetBytes("Target")); w.Write((byte)0); w.Write(1); w.Write(Encoding.ASCII.GetBytes("ST...")); w.Write(new byte[250]); w.Write(e); w.Write(Teile.Count);
        foreach (var t in Teile) { w.Write(t.Adresse); w.Write(t.Daten.Length); w.Write(t.Daten); }
        w.Write((ushort)0); w.Write((ushort)0xDF11); w.Write((ushort)0x0483); w.Write((ushort)0x011A); w.Write(Encoding.ASCII.GetBytes("UFD")); w.Write((byte)16); w.Flush();
        w.Write(Crc(m.ToArray(), (int)m.Length)); w.Flush(); return m.ToArray();
    }
}

public enum Zustand { Keins, Bereit, Mehrere, Fremd, Treiber, Werkzeugfehler }

public class Geraet {
    readonly string werkzeug; public Action<string, double> Melde = (t, w) => { };
    public Geraet(string werkzeug) { this.werkzeug = werkzeug; }

    /// dfu-util arbeitet im Ordner fuer Zwischendateien, so stoeren Umlaute und Leerzeichen im Benutzernamen nicht
    bool Starte(string argumente, string text, out string ausgabe) {
        var alles = new StringBuilder();
        try {
            using (var p = new Process()) {
                p.StartInfo = new ProcessStartInfo(werkzeug, argumente) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, WorkingDirectory = Path.GetTempPath() };
                p.Start(); var err = Task.Run(() => p.StandardError.ReadToEnd()); var puffer = new char[512]; int n;
                while ((n = p.StandardOutput.Read(puffer, 0, puffer.Length)) > 0) {
                    var s = new string(puffer, 0, n); alles.Append(s); if (text == null) continue;
                    var m = Regex.Matches(s, @"(\d+)%"); if (m.Count > 0) Melde(s.Contains("Erase") && !s.Contains("Download") ? "Speicher wird gelöscht" : text, int.Parse(m[m.Count - 1].Groups[1].Value) / 100.0);
                }
                alles.Append('\n').Append(err.Result); p.WaitForExit(); ausgabe = alles.ToString(); return p.ExitCode == 0;
            }
        } catch (Exception e) when (e is System.ComponentModel.Win32Exception || e is IOException || e is InvalidOperationException) { ausgabe = "dfu-util startet nicht: " + e.Message; return false; }
    }
    public Zustand Suche() {
        string t; Starte("-l", null, out t); if (!t.Contains("dfu-util 0.")) return Zustand.Werkzeugfehler;
        var z = t.Split('\n').Where(x => x.Contains("Found DFU: [0483:df11]") && x.Contains("alt=0")).ToList();
        if (z.Count == 0) return Regex.IsMatch(t, "Cannot open DFU device 0483:df11", RegexOptions.IgnoreCase) ? Zustand.Treiber : Zustand.Keins;
        return z.Count > 1 ? Zustand.Mehrere : z[0].Contains("@Internal Flash  /0x08000000/128*0002Kg") ? Zustand.Bereit : Zustand.Fremd;
    }
    static string Ende(string t) { var z = t.Split('\r', '\n').Where(x => x.Trim() != "").ToList(); return string.Join("\n", z.Skip(Math.Max(0, z.Count - 3))); }
    static void Weg(string p) { try { File.Delete(p); } catch (IOException) { } catch (UnauthorizedAccessException) { } }

    byte[] Lies(string text) {
        string n = "nanovna-" + Guid.NewGuid().ToString("N") + ".bin", p = Path.Combine(Path.GetTempPath(), n), t; Melde(text, 0);
        try {
            bool ok = Starte("-d 0483:df11 -a 0 -s 0x08000000:" + Firmware.Groesse + " -U " + n, text, out t); var d = ok && File.Exists(p) ? File.ReadAllBytes(p) : new byte[0];
            if (d.Length != Firmware.Groesse) throw new Fehler("Das Gerät ließ sich nicht auslesen. Bitte Kabel prüfen und noch einmal versuchen.\n\n" + Ende(t));
            return d;
        } finally { Weg(p); }
    }
    /// Liest zweimal, vergleicht und speichert. Die Datei wird danach noch einmal geprueft.
    public string Sichere(string ordner, out byte[] daten) {
        if (Suche() != Zustand.Bereit) throw new Fehler("Es ist nicht genau ein NanoVNA-H4 im DFU-Modus verbunden.");
        var a = Lies("Sicherung, 1. Durchgang"); var b = Lies("Sicherung, 2. Durchgang");
        if (!a.SequenceEqual(b)) throw new Fehler("Die beiden Sicherungen sind verschieden. Es wurde nichts verändert. Bitte ein anderes Kabel versuchen.");
        string p = Path.Combine(ordner, "NanoVNA-H4_" + DateTime.Now.ToString("yyyy-MM-dd_HH-mm-ss", CultureInfo.InvariantCulture) + ".bin");
        try { Directory.CreateDirectory(ordner); using (var f = new FileStream(p, FileMode.CreateNew)) f.Write(a, 0, a.Length); if (!File.ReadAllBytes(p).SequenceEqual(a)) throw new IOException("Die gespeicherte Datei stimmt nicht."); }
        catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { throw new Fehler("Die Sicherung ließ sich nicht speichern. Es wurde nichts verändert.\n\n" + e.Message); }
        daten = a; return p;
    }
    /// Sichern, schreiben, zuruecklesen, vergleichen. frage kommt, wenn auf dem Geraet keine H4-Firmware zu erkennen ist.
    public string Spiele(Firmware f, string ordner, Func<bool> frage) {
        byte[] vorher; string sicherung = Sichere(ordner, out vorher), name = Path.GetFileName(sicherung), t;
        if (Firmware.Finde(vorher, Encoding.ASCII.GetBytes("tinySA")) >= 0) throw new Fehler("Das ist ein tinySA, kein NanoVNA-H4. Es wurde nichts verändert.");
        if (Firmware.Finde(vorher, Firmware.Brett) < 0 && !frage()) throw new Fehler("Abgebrochen. Es wurde nichts verändert.");
        if (Suche() != Zustand.Bereit) throw new Fehler("Das Gerät ist nicht mehr verbunden. Es wurde nichts verändert.");
        string hilfe = "\n\nDas Gerät ist nicht kaputt: Lass es im DFU-Modus, prüfe das Kabel und starte das Aufspielen noch einmal.\n\nSicherung: " + name;
        string n = "nanovna-" + Guid.NewGuid().ToString("N") + ".dfu", p = Path.Combine(Path.GetTempPath(), n);
        try {
            File.WriteAllBytes(p, f.AlsDfu()); Melde("Firmware wird geschrieben", 0);
            if (!Starte("-d 0483:df11 -a 0 -D " + n, "Firmware wird geschrieben", out t)) throw new Fehler("Das Aufspielen ist fehlgeschlagen." + hilfe + "\n\n" + Ende(t));
        } finally { Weg(p); }
        byte[] nachher; try { nachher = Lies("Prüfung: zurücklesen"); } catch (Fehler) { throw new Fehler("Die Prüfung nach dem Aufspielen hat nicht geklappt." + hilfe); }
        var seiten = new HashSet<int>();
        foreach (var x in f.Teile) {
            int o = x.Adresse - Firmware.Anfang; for (int i = 0; i < x.Daten.Length; i++) if (nachher[o + i] != x.Daten[i]) throw new Fehler("Die Prüfung hat Fehler gefunden." + hilfe);
            for (int s = o / Firmware.Seite; s <= (o + x.Daten.Length - 1) / Firmware.Seite; s++) seiten.Add(s);
        }
        for (int i = 0; i < Firmware.Groesse; i++) if (vorher[i] != nachher[i] && !seiten.Contains(i / Firmware.Seite)) throw new Fehler("Außerhalb der Firmware hat sich etwas verändert. Bitte die Sicherung zurückspielen: " + name);
        return sicherung;
    }
}
