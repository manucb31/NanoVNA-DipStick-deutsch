# DipStick by DO6MFD and DO6YL

**Deutsche Fassung der Firmware DipStick für den NanoVNA-H4** (Fassung 13, Basis DT-2.01, Stand 31.12.2026)

*Unofficial German version of [DipStick by Dude Tested](https://github.com/HamRadioDude/NanoVNA-DipStick) for the NanoVNA-H4, with a few extra features.*

![Hauptmenü, Antennen-Rechner und Info-Seite](bilder/uebersicht.png)

## Neu gegenüber dem Original

- **Auf Deutsch:** Menüs, Hinweise und Hilfeseiten, mit Umlauten
- **Zentimeter statt Prozent:** Der Antennen-Check zeigt, um wie viel gekürzt oder verlängert werden muss (Dipol, Viertelwelle, Endfed)
- **Antennen-Rechner:** Drahtlängen für Dipol, Viertelwelle, Endfed und Delta Loop
- **Prozent in die Antenne:** zeigt neben dem SWR, wie viel Leistung in die Antenne geht
- **Freenet und PMR446** als fertige Bänder
- **Bildschirmfotos auf Speicherkarte:** lange oben links drücken, ansehen unter Gespeichert > Fotos
- **Namen für Messungen:** zum Beispiel Balkon, Garten, Dach oder Auto
- **Eigenes Startbild** (ab Fassung 13): lässt sich mit dem NanoVNA Flasher austauschen
- **Farbschema Blau**, der Kabel-Check startet immer in Metern

## Aufspielen

**Nur für den NanoVNA-H4 (4 Zoll).** Nicht für H, F, V2 oder andere Modelle. Inoffizielle Fassung ohne Gewähr, Aufspielen auf eigene Gefahr.

Am einfachsten geht es mit dem **NanoVNA Flasher** (siehe unten). Von Hand mit `dfu-util`:

1. Die `.dfu`-Datei unter **Releases** herunterladen.
2. Gerät ausschalten und per USB anstecken. Drehschalter gedrückt halten und einschalten. Der Bildschirm bleibt meist dunkel (DFU-Modus).
3. Zuerst den alten Stand sichern:
   `dfu-util -d 0483:df11 -a 0 -s 0x08000000:262144 -U sicherung.bin`
4. Dann aufspielen:
   `dfu-util -d 0483:df11 -a 0 -D NanoVNA-H4_DipStick-DT-2.01-deutsch-13-by-DO6MFD-DO6YL.dfu`
5. Aus- und normal wieder einschalten, danach die Kalibrierung prüfen.

## NanoVNA Flasher

Spielt die Firmware ohne Befehle auf: sichert vorher automatisch, prüft danach durch Zurücklesen, spielt Sicherungen zurück und setzt ein eigenes Startbild ein (320 x 480 Punkte, 4 Farben, am besten Logos oder Text).

- **Mac** (ab macOS 13): am echten NanoVNA-H4 getestet, auf einem Mac mit Apple-Chip. Quellcode in `flasher/mac`.
- **Windows 10 und 11** (64 Bit): auf unserem Windows-PC getestet. Einmalig kann ein USB-Treiber nötig sein, das Programm erklärt die Schritte. Quellcode in `flasher/windows`.

`NanoVNA-Flasher-Mac.zip` oder `NanoVNA-Flasher-Windows.zip` unter **Releases** laden und ganz entpacken. Die Firmware ist schon dabei. Beide Programme sind nicht von Apple oder Microsoft verifiziert, deshalb kommt beim ersten Öffnen eine Warnung. Was dann zu tun ist, steht in der beigelegten `LIESMICH.txt`.

## NanoVNA Live (App für den Mac)

Zeigt den Bildschirm des NanoVNA-H4 live am Mac, dazu Bedienung per Maus, Fotos, Videos und Ansehen der Fotos von der Speicherkarte. Bilder und Videos landen im Download-Ordner.

1. `NanoVNA-Live-Mac.zip` unter **Releases** laden, entpacken und die App in den Ordner Programme ziehen.
2. Die App ist nicht von Apple verifiziert. Beim ersten Öffnen kommt deshalb eine Warnung. Danach unter **Systemeinstellungen > Datenschutz & Sicherheit** auf **Dennoch öffnen** klicken.
3. NanoVNA normal einschalten und per USB anstecken.

Für Macs mit Apple-Chip oder Intel ab macOS 13. Mit echtem Gerät getestet nur auf einem Mac mit Apple-Chip. Die App bitte normal beenden (Cmd + Q), sonst kann das NanoVNA hängen bleiben, bis das Kabel abgezogen wird.

## Selbst bauen

Arm GNU Toolchain 13.2.rel1 und Python 3 werden gebraucht:

```
make TARGET=F303
```

Die fertige Datei liegt danach in `build/H4.dfu`. NanoVNA Live baut `mac-app/bauen.sh`.

**NanoVNA Flasher:** Für den Mac `build/H4.dfu` als `NanoVNA-H4_DipStick-DT-2.01-deutsch-13-by-DO6MFD-DO6YL.dfu` nach `flasher/mac` kopieren und dort `bauen.sh` starten. Für Windows baut `flasher/windows/bauen.sh ZIELORDNER` das Programm (.NET SDK ab Version 8). Daneben gehören die Firmware und `dfu-util.exe`, das ist `win64/dfu-util-static.exe` aus den [offiziellen Paketen von dfu-util 0.11](https://dfu-util.sourceforge.net/releases/).

## Fehler und Fragen

Bitte **hier** unter [Issues](https://github.com/manucb31/NanoVNA-DipStick-deutsch/issues) melden, nicht beim Original. Dude Tested ist für diese Fassung nicht verantwortlich.

*Please report problems with this German version here, not to the original project.*

Übersetzung, Erweiterungen und Apps sind mit Hilfe einer KI (Claude) entstanden.

## Dank und Lizenz

- **DipStick** von Dude Tested and Friends: [Original](https://github.com/HamRadioDude/NanoVNA-DipStick), Beschreibung in [README-DipStick-Original.md](README-DipStick-Original.md)
- **NanoVNA-D** von [DiSlord](https://github.com/DiSlord/NanoVNA-D)
- **NanoVNA** von [edy555](https://github.com/ttrftech/NanoVNA)
- **dfu-util** (GPL) und **libusb** (LGPL) im NanoVNA Flasher, Quellen in `flasher/mac/dfu-util`. Das `dfu-util.exe` für Windows ist das offizielle Paket 0.11, laut dessen Beschreibung mit [libusb v1.0.24-66-g1a90627](https://github.com/libusb/libusb/commit/1a90627)

Geändert vom 29. bis 31.12.2026 von DO6MFD und DO6YL. Freie Software unter der GPL, siehe [LICENSE](LICENSE).

73 de DO6MFD und DO6YL
