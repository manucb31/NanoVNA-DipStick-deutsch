#!/bin/zsh
# Baut "NanoVNA Flasher.app" in diesen Ordner, für Apple-Chip und Intel ab macOS 13. Die Firmware (.dfu) muss in diesem Ordner liegen.
set -e
cd "${0:A:h}"; A="NanoVNA Flasher.app"; F=NanoVNA-H4_DipStick-DT-2.01-deutsch-13-by-DO6MFD-DO6YL.dfu; R="$A/Contents/Resources"
[ -x dfu-util/dfu-util ] || zsh dfu-util/bauen.sh
mkdir -p "$A/Contents/MacOS" "$R"; Z=$(mktemp -d)
for c in arm64 x86_64; do swiftc -O -swift-version 5 -target $c-apple-macos13.0 main.swift startbild.swift geraet.swift -o $Z/$c & done; wait
lipo -create $Z/arm64 $Z/x86_64 -output "$A/Contents/MacOS/NanoVNAFlasher"
cp symbol.icns $F "$R/"; cp dfu-util/dfu-util "$R/dfu-util"
tar xOf dfu-util/dfu-util-0.11.tar.gz dfu-util-0.11/COPYING > "$R/LIZENZ-dfu-util.txt"; tar xOf dfu-util/libusb-1.0.27.tar.bz2 libusb-1.0.27/COPYING > "$R/LIZENZ-libusb.txt"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>NanoVNA Flasher</string><key>CFBundleDisplayName</key><string>NanoVNA Flasher</string>
<key>CFBundleIdentifier</key><string>de.familie.nanovna-flasher</string><key>CFBundleExecutable</key><string>NanoVNAFlasher</string>
<key>CFBundleIconFile</key><string>symbol</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>
<key>NSDocumentsFolderUsageDescription</key><string>NanoVNA Flasher speichert hier die Sicherungen deines NanoVNA.</string>
<key>NSHighResolutionCapable</key><true/><key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
P
codesign --force -s - "$R/dfu-util"; codesign --force -s - "$A"; codesign --verify --strict --deep "$A"
