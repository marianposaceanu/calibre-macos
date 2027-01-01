#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${FOLIO_OUTPUT:-$PWD/.build/Folio.app}"
mkdir -p "$app/Contents/"{MacOS,Resources}
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx27.0" -O -whole-module-optimization Sources/*.swift -o "$app/Contents/MacOS/Folio"
cp Resources/bridge.py "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
if [[ -f scripts/Icon.swift ]]; then
  xcrun swift scripts/Icon.swift
  iconutil -c icns .build/Folio.iconset -o "$app/Contents/Resources/Folio.icns"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
