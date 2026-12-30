#!/bin/zsh
# Baut "NanoVNA Live.app" in diesen Ordner, für Apple-Chip und Intel ab macOS 13. Braucht Xcode oder die Command Line Tools.
set -e
cd "${0:A:h}"; A="NanoVNA Live.app"
mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
Q=(main.swift bilder.swift video.swift karte.swift); Z=$(mktemp -d)
for c in arm64 x86_64; do swiftc -O -swift-version 5 -target $c-apple-macos13.0 $Q -o $Z/$c; done
lipo -create $Z/arm64 $Z/x86_64 -output "$A/Contents/MacOS/NanoVNALive"
cp symbol.icns "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>NanoVNA Live</string><key>CFBundleDisplayName</key><string>NanoVNA Live</string>
<key>CFBundleIdentifier</key><string>de.familie.nanovna-live</string><key>CFBundleExecutable</key><string>NanoVNALive</string>
<key>CFBundleIconFile</key><string>symbol</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.4</string><key>CFBundleVersion</key><string>5</string>
<key>NSDownloadsFolderUsageDescription</key><string>NanoVNA Live speichert und verwaltet hier deine Bilder.</string>
<key>NSHighResolutionCapable</key><true/><key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
P
codesign --force -s - "$A"
