#!/bin/bash
# Baut den Fokus-Launcher OHNE Xcode-Oberfläche (es reichen die Command Line Tools: xcode-select --install).
# Ergebnis: build/FokusLauncher.app
#   ./build.sh           → nur bauen
#   ./build.sh install   → bauen, alte Version beenden, nach /Applications kopieren und starten
#   ./build.sh test      → Selbsttest der Rechenlogik
set -euo pipefail
cd "$(dirname "$0")"

# Selbsttest der Rechenlogik:  ./build.sh test
if [ "${1:-}" = "test" ]; then
  mkdir -p build
  swiftc -swift-version 5 FokusLauncher/Logic.swift Tests/main.swift -o build/selftest
  exec build/selftest
fi

APP="build/FokusLauncher.app"
VERSION="$(cat VERSION 2>/dev/null || echo 1.0)"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
# Signatur: in GitHub Actions eine feste eigene Signatur (damit macOS die Rechte nach Updates behält),
# lokal "-" (= nur für diesen Mac).
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "→ Kompiliere …"
swiftc -O -parse-as-library -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  FokusLauncher/*.swift FokusLauncher/Views/*.swift \
  -o "$APP/Contents/MacOS/FokusLauncher"

# App-Symbol
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>FokusLauncher</string>
  <key>CFBundleIdentifier</key><string>local.fokuslauncher.app</string>
  <key>CFBundleName</key><string>FokusLauncher</string>
  <key>CFBundleDisplayName</key><string>Fokus-Launcher</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Der Fokus-Launcher steuert Spotify (Playlist abspielen/pausieren) und schließt Finder-Fenster, wenn du ein Profil startest.</string>
</dict>
</plist>
PLIST

echo "→ Signiere (lokal) …"
codesign --force --sign "$SIGN_IDENTITY" "$APP"

echo "✓ Fertig: $APP"

if [ "${1:-}" = "install" ]; then
  echo "→ Alte Version beenden und ersetzen …"
  pkill -x FokusLauncher 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/FokusLauncher.app"
  cp -R "$APP" "/Applications/FokusLauncher.app"
  open "/Applications/FokusLauncher.app"
  echo "✓ Installiert in /Applications und gestartet."
else
  echo "  Starten mit: open \"$APP\"   (oder: ./build.sh install)"
fi
