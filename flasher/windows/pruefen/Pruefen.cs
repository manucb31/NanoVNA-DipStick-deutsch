// Prueft Kern.cs ohne Windows und ohne Geraet, mit nachgemachtem dfu-util
using System; using System.IO; using System.Linq;
static class Pruefen {
    static int Main(string[] a) {
        Func<string, string> w = n => { int i = Array.IndexOf(a, n); return i >= 0 && i + 1 < a.Length ? a[i + 1] : null; };
        try {
            var f = w("--sicherung") != null ? Firmware.AusSicherung(w("--sicherung")) : Firmware.AusDfu(w("--firmware"));
            if (w("--roh") != null) {      // 320 x 480 RGB, danach bei --maske je Punkt ein Byte Schrift
                if (f.Platz == 0) throw new Fehler("kein Bildplatz");
                var b = Startbild.Aus(File.ReadAllBytes(w("--roh")), w("--maske") == null ? null : File.ReadAllBytes(w("--maske")).Select(x => x > 127).ToArray(), f.Platz); f.Setze(b);
                if (w("--platz") != null) { Teil t; int s, p; f.Bildplatz(out t, out s, out p); File.WriteAllBytes(w("--platz") + ".bin", t.Daten.Skip(s).Take(20 + p).ToArray()); File.WriteAllBytes(w("--platz") + ".soll", b.Pixel); Console.WriteLine("Stufe " + b.Stufe + ", " + b.Daten.Length + " Bytes"); return 0; }
            }
            if (w("--dfu-aus") != null) { File.WriteAllBytes(w("--dfu-aus"), f.AlsDfu()); return 0; }
            var g = new Geraet(w("--dfu")); Console.WriteLine("Zustand: " + g.Suche());
            Console.WriteLine("ALLES GUT " + Path.GetFileName(g.Spiele(f, w("--spiele"), () => a.Contains("--ja")))); return 0;
        } catch (Fehler e) { Console.WriteLine("FEHLER: " + e.Message); return 1; }
    }
}
