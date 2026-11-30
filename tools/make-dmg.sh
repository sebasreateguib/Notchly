#!/bin/sh
# Compila Notchly en Release y genera build/Notchly-<versión>.dmg para compartir.
#
# Uso: tools/make-dmg.sh
#
# La app va firmada pero NO notarizada (requiere la cuenta paga de Apple). Quien la
# descargue tiene que abrirla una vez desde Ajustes del Sistema > Privacidad y seguridad >
# "Abrir igualmente", o correr: xattr -cr /Applications/Notchly.app
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DERIVED="$ROOT/build/DerivedData-Release"
APP="$DERIVED/Build/Products/Release/Notchly.app"
STAGING="$ROOT/build/dmg-staging"

xcodegen > /dev/null
xcodebuild -project Notchly.xcodeproj -scheme Notchly -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" -quiet build

codesign --verify --deep --strict "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$ROOT/build/Notchly-$VERSION.dmg"

rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

hdiutil create -volname "Notchly" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG" > /dev/null
rm -rf "$STAGING"

echo "Listo: $DMG"
