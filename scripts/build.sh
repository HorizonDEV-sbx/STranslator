#!/bin/bash
# Compila STranslator.app in dist/. Con --install aggiorna anche /Applications/STranslator.app.
# Richiede Xcode o i Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${STRANSLATOR_VERSION:-0.4.0}"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
app="$work/STranslator.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/icon.iconset" dist

swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx14.6 \
  Sources/*.swift -o "$app/Contents/MacOS/STranslator"
ditto Resources "$app/Contents/Resources"
# Caricata nei processi Wine (x86_64): tiene Steam fuori dal Dock
clang -fobjc-arc -O2 -Wall -dynamiclib -arch arm64 -arch x86_64 -mmacosx-version-min=14.6 -framework Foundation \
  Native/dock.m -o "$app/Contents/Resources/dock.dylib"
codesign --force --sign - "$app/Contents/Resources/dock.dylib"
swift scripts/icon.swift "$work/icon.iconset"
iconutil -c icns "$work/icon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>STranslator</string>
  <key>CFBundleIdentifier</key><string>local.stranslator.app</string>
  <key>CFBundleName</key><string>STranslator</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array>
    <string>en</string><string>it</string><string>es</string><string>fr</string><string>de</string>
    <string>pt-BR</string><string>ru</string><string>ja</string><string>zh-Hans</string>
  </array>
  <key>LSMinimumSystemVersion</key><string>14.6</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xattr -cr "$app"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
rm -rf dist/STranslator.app
ditto "$app" dist/STranslator.app
echo "Creata: $PWD/dist/STranslator.app"
if [ "${1:-}" = --install ]; then
  if pgrep -qf /Applications/STranslator.app/Contents/MacOS/STranslator; then echo "Chiudi STranslator e riprova."; exit 1; fi
  rm -rf /Applications/STranslator.app
  ditto dist/STranslator.app /Applications/STranslator.app
  echo "Installata: /Applications/STranslator.app"
fi
