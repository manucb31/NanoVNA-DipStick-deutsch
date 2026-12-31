// NanoVNA Flasher fuer Windows 10 und 11: Firmware mit eigenem Startbild auf das NanoVNA-H4 spielen.  by DO6MFD and DO6YL
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

static class Bildlader {
    /// Bild (oder nur Schwarz) auf 320 x 480 legen. Unten bleibt Platz fuer den Text.
    public static byte[] Lade(string pfad, bool mitText, bool fuellen) {
        int h = mitText ? Startbild.Hoehe - Startbild.Texthoehe : Startbild.Hoehe;
        using (var z = new Bitmap(Startbild.Breite, Startbild.Hoehe, PixelFormat.Format24bppRgb)) using (var g = Graphics.FromImage(z)) {
            g.Clear(Color.Black);
            if (pfad != null) try {
                using (var strom = new MemoryStream(File.ReadAllBytes(pfad))) using (var b = Image.FromStream(strom)) {
                    if (b.PropertyIdList.Contains(0x0112)) switch (b.GetPropertyItem(0x0112).Value[0]) {      // so gedreht, wie es die Kamera vorsieht
                        case 2: b.RotateFlip(RotateFlipType.RotateNoneFlipX); break; case 3: b.RotateFlip(RotateFlipType.Rotate180FlipNone); break;
                        case 4: b.RotateFlip(RotateFlipType.Rotate180FlipX); break; case 5: b.RotateFlip(RotateFlipType.Rotate90FlipX); break;
                        case 6: b.RotateFlip(RotateFlipType.Rotate90FlipNone); break; case 7: b.RotateFlip(RotateFlipType.Rotate270FlipX); break;
                        case 8: b.RotateFlip(RotateFlipType.Rotate270FlipNone); break;
                    }
                    double fx = (double)Startbild.Breite / b.Width, fy = (double)h / b.Height, f = fuellen ? Math.Max(fx, fy) : Math.Min(fx, fy);
                    int w = (int)Math.Round(b.Width * f), k = (int)Math.Round(b.Height * f);
                    g.SetClip(new Rectangle(0, 0, Startbild.Breite, h)); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    using (var art = new ImageAttributes()) { art.SetWrapMode(WrapMode.TileFlipXY); g.DrawImage(b, new Rectangle((Startbild.Breite - w) / 2, (h - k) / 2, w, k), 0, 0, b.Width, b.Height, GraphicsUnit.Pixel, art); }
                }
            } catch (Exception e) when (e is ArgumentException || e is ExternalException || e is OutOfMemoryException || e is IOException || e is UnauthorizedAccessException) { throw new Fehler("Dieses Bild kann ich nicht lesen. Bitte ein JPG oder PNG nehmen."); }
            return Roh(z);
        }
    }
    public static bool[] Maske(string text) {
        using (var z = new Bitmap(Startbild.Breite, Startbild.Hoehe, PixelFormat.Format24bppRgb)) using (var g = Graphics.FromImage(z)) {
            g.Clear(Color.Black); g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            for (int n = 60; n >= 8; n--) using (var s = new Font("Segoe UI", n, FontStyle.Bold, GraphicsUnit.Pixel)) {
                var m = g.MeasureString(text, s, PointF.Empty, StringFormat.GenericTypographic); if (m.Width > 300 && n > 8) continue;
                g.DrawString(text, s, Brushes.White, (Startbild.Breite - m.Width) / 2, Startbild.Hoehe - Startbild.Texthoehe / 2 - m.Height / 2, StringFormat.GenericTypographic); break;
            }
            var r = Roh(z); return Enumerable.Range(0, r.Length / 3).Select(i => r[3 * i] > 127).ToArray();
        }
    }
    static byte[] Roh(Bitmap b) {
        var d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb); var o = new byte[b.Width * b.Height * 3]; var z = new byte[d.Stride];
        for (int y = 0; y < b.Height; y++) { Marshal.Copy(d.Scan0 + y * d.Stride, z, 0, d.Stride); for (int x = 0; x < b.Width; x++) for (int c = 0; c < 3; c++) o[(y * b.Width + x) * 3 + c] = z[3 * x + 2 - c]; }
        b.UnlockBits(d); return o;
    }
    public static Bitmap Zeige(Startbild s) {
        var p = s.Pixel; var b = new Bitmap(Startbild.Breite, Startbild.Hoehe, PixelFormat.Format24bppRgb); var d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb); var z = new byte[d.Stride];
        for (int y = 0; y < b.Height; y++) { for (int x = 0; x < b.Width; x++) for (int c = 0; c < 3; c++) z[3 * x + 2 - c] = p[(y * b.Width + x) * 3 + c]; Marshal.Copy(z, 0, d.Scan0 + y * d.Stride, d.Stride); }
        b.UnlockBits(d); return b;
    }
}

class Fenster : Form {
    static readonly string Ordner = AppDomain.CurrentDomain.BaseDirectory, Eingebaut = Path.Combine(Ordner, "NanoVNA-H4_DipStick-DT-2.01-deutsch-13-by-DO6MFD-DO6YL.dfu"), Werkzeug = Path.Combine(Ordner, "dfu-util.exe");
    static readonly string Sicherungen = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "NanoVNA Sicherungen");
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint art);

    readonly Geraet geraet = new Geraet(Werkzeug);
    readonly Label punkt = new Label { Text = "●", AutoSize = true }, stand = Zeile("Suche NanoVNA …"), hilfe = Zeile(""), fwInfo = Zeile(""), bildInfo = Zeile(""), schritt = Zeile("");
    readonly ComboBox fwWahl = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList }, bildWahl = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
    readonly PictureBox feld = new PictureBox { BackColor = Color.Black, SizeMode = PictureBoxSizeMode.Zoom };
    readonly Button waehlen = Knopf("Bild auswählen …"), los = Knopf("Aufspielen"), nurSichern = Knopf("Nur sichern"), zurueck = Knopf("Sicherung zurückspielen …");
    readonly TextBox text = new TextBox(); readonly CheckBox fuellen = new CheckBox { Text = "Bildschirm ganz ausfüllen", AutoSize = true };
    readonly LinkLabel treiber = new LinkLabel { Text = "Treiber einrichten (Zadig)", AutoSize = true, Visible = false }, ordner = new LinkLabel { Text = "Ordner mit Sicherungen öffnen", AutoSize = true }, ueber = new LinkLabel { Text = "Über", AutoSize = true };
    readonly ProgressBar balken = new ProgressBar { Maximum = 100 }; readonly System.Windows.Forms.Timer uhr = new System.Windows.Forms.Timer { Interval = 2000 };
    Firmware firmware; string fwName = "", quelle; Startbild bild; int lauf; bool rechnet, beschaeftigt, sucht; Zustand zustand = Zustand.Keins;

    static Label Zeile(string t) { return new Label { Text = t, AutoSize = true }; }
    static Button Knopf(string t) { return new Button { Text = t, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Padding = new Padding(8, 3, 8, 3) }; }

    public Fenster() {
        Text = "NanoVNA Flasher"; Font = new Font("Segoe UI", 9f); FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false; StartPosition = FormStartPosition.CenterScreen;
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch (ArgumentException) { }
        float k; using (var g = CreateGraphics()) k = g.DpiX / 96f; Func<int, int> px = n => (int)(n * k);      // alles passt sich der Bildschirmskalierung an
        Func<string, Label> titel = t => new Label { Text = t, AutoSize = true, Font = new Font(Font.FontFamily, 11f, FontStyle.Bold), Margin = new Padding(3, px(14), 3, px(4)) };
        Func<FlowDirection, Control[], FlowLayoutPanel> stapel = (r, c) => { var p = new FlowLayoutPanel { FlowDirection = r, WrapContents = false, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Margin = new Padding(0) }; p.Controls.AddRange(c); return p; };
        foreach (var l in new[] { hilfe, fwInfo, schritt }) l.MaximumSize = new Size(px(540), 0); bildInfo.MaximumSize = new Size(px(345), 0);
        foreach (var l in new Control[] { fwInfo, hilfe, bildInfo, waehlen, text, fuellen, treiber, schritt }) l.Margin = new Padding(3, px(5), 3, px(5));
        hilfe.MinimumSize = new Size(px(540), px(50)); schritt.MinimumSize = new Size(px(540), px(36)); bildInfo.MinimumSize = new Size(px(345), px(70));
        fwWahl.Width = px(300); bildWahl.Width = px(240); text.Width = px(300); feld.Size = new Size(px(160), px(240)); feld.Margin = new Padding(3, 3, px(16), 3); balken.Size = new Size(px(540), px(16)); balken.Margin = new Padding(3, px(12), 3, 3);
        fwWahl.Items.AddRange(new object[] { "Deutsche Fassung 13 (eingebaut)", "Andere Datei …" }); bildWahl.Items.AddRange(new object[] { "Kein Startbild", "Eigenes Startbild", "So lassen wie in der Datei" }); fwWahl.SelectedIndex = bildWahl.SelectedIndex = 0;
        var rechts = stapel(FlowDirection.TopDown, new Control[] { bildWahl, waehlen, Zeile("Text unten, zum Beispiel dein Rufzeichen:"), text, fuellen, bildInfo });
        var alles = stapel(FlowDirection.TopDown, new Control[] { titel("1. NanoVNA verbinden"), stapel(FlowDirection.LeftToRight, new Control[] { punkt, stand, treiber }), hilfe, titel("2. Firmware"), fwWahl, fwInfo,
            titel("3. Startbild"), stapel(FlowDirection.LeftToRight, new Control[] { feld, rechts }), stapel(FlowDirection.LeftToRight, new Control[] { los, nurSichern, zurueck }), balken, schritt, stapel(FlowDirection.LeftToRight, new Control[] { ordner, ueber }) });
        alles.Location = new Point(px(16), px(4)); Controls.Add(alles); AutoSize = true; AutoSizeMode = AutoSizeMode.GrowAndShrink; Padding = new Padding(px(8), px(4), px(16), px(12));
        foreach (Control c in new Control[] { this, feld }) { c.AllowDrop = true; c.DragEnter += (s, e) => { if (bildWahl.Enabled && Gezogen(e) != null) e.Effect = DragDropEffects.Copy; }; c.DragDrop += (s, e) => { var p = Gezogen(e); if (bildWahl.Enabled && p != null) { bildWahl.SelectedIndex = 1; quelle = p; Rechne(); } }; }
        fwWahl.SelectionChangeCommitted += (s, e) => FirmwareWahl(); bildWahl.SelectedIndexChanged += (s, e) => { Rechne(); Zeige(); }; waehlen.Click += (s, e) => BildWaehlen(); text.TextChanged += (s, e) => Rechne(); fuellen.CheckedChanged += (s, e) => Rechne();
        los.Click += (s, e) => Aufspielen(); nurSichern.Click += (s, e) => Sichern(); zurueck.Click += (s, e) => Wiederherstellen(); treiber.LinkClicked += (s, e) => TreiberHilfe(); uhr.Tick += (s, e) => Suche();
        ordner.LinkClicked += (s, e) => { try { Directory.CreateDirectory(Sicherungen); Process.Start(Sicherungen); } catch (Exception x) when (x is IOException || x is UnauthorizedAccessException || x is System.ComponentModel.Win32Exception) { Meldung("Das geht nicht", x.Message); } };
        ueber.LinkClicked += (s, e) => Meldung("NanoVNA Flasher 1.0", "by DO6MFD and DO6YL\n\nFirmware: DipStick von Dude Tested and Friends, NanoVNA-D von DiSlord, NanoVNA von edy555 (GPL).\nAufspielen mit dfu-util (GPL) und libusb (LGPL).\n\nNur für den NanoVNA-H4. Ohne Gewähr.");
        FormClosing += (s, e) => { if (beschaeftigt) { e.Cancel = true; Meldung("Bitte noch warten", "Das NanoVNA wird gerade bearbeitet. Danach kannst du das Fenster schließen."); } };
        Shown += (s, e) => { if (!File.Exists(Werkzeug) || !File.Exists(Eingebaut)) Meldung("Bitte zuerst entpacken", "Neben dem Programm fehlen Dateien. Klick mit der rechten Maustaste auf die ZIP-Datei, wähle „Alle extrahieren“ und starte das Programm aus dem neuen Ordner."); uhr.Start(); Suche(); };
        LadeFirmware(Eingebaut, "Deutsche Fassung 13 (eingebaut)");
    }
    static string Gezogen(DragEventArgs e) { var d = e.Data.GetData(DataFormats.FileDrop) as string[]; return d != null && d.Length == 1 && new[] { ".jpg", ".jpeg", ".png", ".bmp", ".gif", ".tif", ".tiff" }.Contains(Path.GetExtension(d[0]).ToLowerInvariant()) ? d[0] : null; }
    void Meldung(string t, string i) { MessageBox.Show(this, i, t, MessageBoxButtons.OK, MessageBoxIcon.Information); }
    bool Frage(string t, string i) { return MessageBox.Show(this, i, t, MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes; }

    void Zeige() {
        bool platz = firmware != null && firmware.Platz > 0, eigenes = platz && bildWahl.SelectedIndex == 1, geht = zustand == Zustand.Bereit && !beschaeftigt;
        punkt.ForeColor = zustand == Zustand.Bereit ? Color.Green : zustand == Zustand.Keins ? Color.DarkOrange : Color.Firebrick;
        stand.Text = zustand == Zustand.Bereit ? "NanoVNA-H4 ist bereit" : zustand == Zustand.Keins ? "Kein NanoVNA im DFU-Modus gefunden" : zustand == Zustand.Mehrere ? "Mehrere Geräte gefunden, bitte nur eines anstecken" : zustand == Zustand.Fremd ? "Dieses Gerät passt nicht zum NanoVNA-H4" : zustand == Zustand.Treiber ? "Gerät gefunden, aber der USB-Treiber fehlt" : "dfu-util startet nicht";
        treiber.Visible = zustand == Zustand.Treiber || zustand == Zustand.Keins;
        hilfe.Text = zustand == Zustand.Bereit ? "Der Bildschirm am Gerät bleibt dunkel, das ist richtig so." : zustand == Zustand.Treiber ? "Der Treiber muss auf diesem PC nur einmal eingerichtet werden. Klick dafür auf „Treiber einrichten“."
            : "So geht es: NanoVNA ausschalten und per USB anstecken. Drehschalter gedrückt halten und einschalten. Der Bildschirm bleibt dunkel (DFU-Modus). Wird es trotzdem nicht gefunden, fehlt meist der USB-Treiber.";
        fwWahl.Enabled = !beschaeftigt; bildWahl.Enabled = platz && !beschaeftigt; foreach (var c in new Control[] { waehlen, text, fuellen }) c.Enabled = eigenes && !beschaeftigt;
        los.Enabled = geht && firmware != null && !(eigenes && (bild == null || rechnet)); nurSichern.Enabled = zurueck.Enabled = geht;
        var alt = feld.Image; feld.Image = eigenes && bild != null ? Bildlader.Zeige(bild) : null; if (alt != null) alt.Dispose();
        if (!platz) bildInfo.Text = firmware == null ? "" : "Diese Firmware hat keinen Platz für ein eigenes Startbild. Das geht ab der deutschen Fassung 13.";
        else if (bildWahl.SelectedIndex == 0) bildInfo.Text = "Das NanoVNA startet ohne Bild."; else if (bildWahl.SelectedIndex == 2) bildInfo.Text = "Das Startbild aus der Firmware-Datei bleibt unverändert.";
    }
    async void Suche() {
        if (beschaeftigt || sucht) return;
        sucht = true; try { var z = await Task.Run(() => geraet.Suche()); if (!beschaeftigt && z != zustand && !IsDisposed) { zustand = z; Zeige(); } } finally { sucht = false; }
    }
    void TreiberHilfe() {
        if (Frage("Treiber einrichten", "Das ist auf jedem PC nur einmal nötig. Zadig ist ein kostenloses Programm dafür.\n\n1. NanoVNA im DFU-Modus anstecken (Bildschirm bleibt dunkel).\n2. Zadig laden und starten.\n3. Im Menü Options den Punkt „List All Devices“ einschalten.\n4. In der Liste „STM32 BOOTLOADER“ wählen. Daneben muss 0483 DF11 stehen. Nichts anderes auswählen!\n5. Rechts vom Pfeil „WinUSB“ einstellen und auf „Install Driver“ oder „Replace Driver“ klicken.\n6. Danach das NanoVNA neu anstecken.\n\nSoll ich die Seite von Zadig öffnen (zadig.akeo.ie)?"))
            try { Process.Start("https://zadig.akeo.ie"); } catch (System.ComponentModel.Win32Exception) { Meldung("Zadig", "Bitte im Browser öffnen: https://zadig.akeo.ie"); }
    }

    void LadeFirmware(string p, string name) {
        try { firmware = Firmware.AusDfu(p); fwName = name; fwInfo.Text = p == Eingebaut ? "DipStick DT-2.01 auf Deutsch, by DO6MFD and DO6YL" : Path.GetFileName(p); }
        catch (Exception e) when (e is Fehler || e is IOException || e is UnauthorizedAccessException) { firmware = null; fwName = ""; fwInfo.Text = Path.GetFileName(p) + ": " + e.Message; }
        Rechne(); Zeige();
    }
    string Datei(string titel, string filter, string start = null) { using (var d = new OpenFileDialog { Title = titel, Filter = filter, InitialDirectory = start ?? "" }) return d.ShowDialog(this) == DialogResult.OK ? d.FileName : null; }
    void FirmwareWahl() {
        string p = fwWahl.SelectedIndex == 1 ? Datei("Firmware für den NanoVNA-H4 auswählen", "Firmware (*.dfu)|*.dfu") : null;
        if (p != null) LadeFirmware(p, Path.GetFileName(p)); else { fwWahl.SelectedIndex = 0; LadeFirmware(Eingebaut, "Deutsche Fassung 13 (eingebaut)"); }
    }
    void BildWaehlen() { var p = Datei("Bild für den Start auswählen", "Bilder|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.tif;*.tiff"); if (p != null) { quelle = p; Rechne(); } }
    async void Rechne() {
        int l = ++lauf, platz = firmware == null ? 0 : firmware.Platz; if (platz == 0 || bildWahl.SelectedIndex != 1) return;
        string t = text.Text.Trim(), q = quelle; bool f = fuellen.Checked;
        if (q == null && t == "") { bild = null; rechnet = false; bildInfo.Text = "Zieh ein Bild in das schwarze Feld oder gib einen Text ein. Am besten klappen Logos und einfache Motive."; Zeige(); return; }
        rechnet = true; bildInfo.Text = "Bild wird umgewandelt …"; Zeige(); await Task.Delay(250); if (l != lauf) return;      // erst rechnen, wenn das Tippen kurz ruht
        Startbild b = null; string fehler = null;
        try { b = await Task.Run(() => Startbild.Aus(Bildlader.Lade(q, t != "", f), t == "" ? null : Bildlader.Maske(t), platz)); } catch (Fehler e) { fehler = e.Message; }
        if (l != lauf || IsDisposed) return;
        rechnet = false; bild = b; bildInfo.Text = fehler ?? "So sieht es auf dem Gerät aus: 4 Farben, " + b.Daten.Length + " von " + platz + " Bytes." + (b.Stufe > 4 ? "\nDas Bild wurde stark vereinfacht, damit es passt." : b.Stufe > 1 ? "\nDas Bild wurde etwas vereinfacht, damit es passt." : "");
        Zeige();
    }

    async void Arbeite(Func<string> was, Action<string> danach) {
        if (beschaeftigt) return; beschaeftigt = true; Zeige(); SetThreadExecutionState(0x80000001);      // PC wach halten
        geraet.Melde = (t, w) => BeginInvoke((Action)(() => { balken.Value = Math.Min(100, Math.Max(0, (int)(w * 100))); schritt.Text = t + " … " + balken.Value + " %   Bitte das Kabel nicht abziehen."; }));
        string e = null, fehler = null;
        while (sucht) await Task.Delay(50);      // nie zwei dfu-util gleichzeitig
        try { e = await Task.Run(was); } catch (Fehler x) { fehler = x.Message; } catch (Exception x) { fehler = "Unerwarteter Fehler: " + x.Message + "\n\nIst das Aufspielen schon gelaufen, lass das Gerät im DFU-Modus und versuche es noch einmal."; }
        SetThreadExecutionState(0x80000000); beschaeftigt = false; balken.Value = fehler == null ? 100 : 0; Zeige();
        if (fehler == null) danach(e); else { schritt.Text = "Nicht geschafft."; MessageBox.Show(this, fehler, "Das hat nicht geklappt", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
    }
    bool FrageH4() { return (bool)Invoke((Func<bool>)(() => Frage("Ist das wirklich ein NanoVNA-H4?", "Auf dem Gerät ist keine Firmware für den H4 zu erkennen. Das kann nach einem abgebrochenen Aufspielen so sein.\n\nMach nur weiter, wenn es sicher ein NanoVNA-H4 (4 Zoll) ist. Die Sicherung ist gespeichert.\n\nIst es sicher ein NanoVNA-H4?"))); }
    void Fertig(string s) { schritt.Text = "Alles gut: aufgespielt und durch Zurücklesen geprüft."; Meldung("Alles gut!", "Aufgespielt und geprüft. Schalte dein NanoVNA jetzt aus und normal wieder ein.\n\nSicherung vom Stand davor:\n" + s); }
    void Aufspielen() {
        if (firmware == null) return; string b = "wie in der Datei"; Firmware f;
        try {      // eigene Kopie, damit die geladene Firmware unveraendert bleibt
            f = new Firmware { Teile = firmware.Teile.Select(t => new Teil { Adresse = t.Adresse, Daten = (byte[])t.Daten.Clone() }).ToList() };
            if (f.Platz == 0) b = "nicht austauschbar"; else if (bildWahl.SelectedIndex == 0) { f.Setze(null); b = "keins"; } else if (bildWahl.SelectedIndex == 1) { if (bild == null) return; f.Setze(bild); b = "eigenes Bild"; }
        } catch (Fehler e) { Meldung("Das geht nicht", e.Message); return; }
        if (Frage("Jetzt aufspielen?", "Firmware: " + fwName + "\nStartbild: " + b + "\n\nVorher wird dein NanoVNA automatisch gesichert. Bitte das Kabel nicht abziehen.\n\nJetzt aufspielen?")) Arbeite(() => geraet.Spiele(f, Sicherungen, FrageH4), Fertig);
    }
    void Sichern() { Arbeite(() => { byte[] d; return geraet.Sichere(Sicherungen, out d); }, s => { schritt.Text = "Gesichert und geprüft: " + Path.GetFileName(s); Process.Start("explorer.exe", "/select,\"" + s + "\""); }); }
    void Wiederherstellen() {
        var p = Datei("Sicherung auswählen", "Sicherung (*.bin)|*.bin", Directory.Exists(Sicherungen) ? Sicherungen : null); if (p == null) return;
        try {
            var f = Firmware.AusSicherung(p);
            if (Frage("Sicherung zurückspielen?", Path.GetFileName(p) + "\n\nDas ersetzt alles auf dem Gerät: Firmware, Kalibrierung, Einstellungen und gespeicherte Messungen. Nimm nur eine Sicherung von genau diesem Gerät, sonst stimmt die Kalibrierung nicht.\n\nDer jetzige Stand wird vorher gesichert. Zurückspielen?")) Arbeite(() => geraet.Spiele(f, Sicherungen, FrageH4), Fertig);
        } catch (Exception e) when (e is Fehler || e is IOException || e is UnauthorizedAccessException) { Meldung("Das geht nicht", e.Message); }
    }

    [STAThread] static void Main() {
        bool neu; using (new Mutex(true, "NanoVNA-Flasher-DO6MFD", out neu)) {
            if (!neu) { MessageBox.Show("NanoVNA Flasher läuft schon.", "NanoVNA Flasher"); return; }
            Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false); Application.Run(new Fenster());
        }
    }
}
