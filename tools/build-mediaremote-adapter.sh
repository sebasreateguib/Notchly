#!/bin/sh
# Compila mediaremote-adapter desde el código fuente (submódulo Vendor/mediaremote-adapter)
# y lo copia dentro de Notchly.app. Lo corre Xcode en cada build (ver project.yml).
#
# Resultado dentro de la app:
#   Contents/Frameworks/MediaRemoteAdapter.framework
#   Contents/Resources/MediaRemoteAdapter/mediaremote-adapter.pl
#   Contents/Resources/MediaRemoteAdapter/MediaRemoteAdapterTestClient
set -eu

SRC="$SRCROOT/Vendor/mediaremote-adapter"
OUT="$SRCROOT/build/mediaremote-adapter"

if [ ! -f "$SRC/CMakeLists.txt" ]; then
  # Sin el adaptador la app compila igual, pero la música muestra "Falta el adaptador de música".
  echo "warning: falta Vendor/mediaremote-adapter (la música no va a funcionar). Corre: git submodule update --init"
  exit 0
fi

CMAKE="$(command -v cmake || echo /opt/homebrew/bin/cmake)"
if [ ! -x "$CMAKE" ]; then
  echo "error: falta cmake. Instálalo con: brew install cmake"
  exit 1
fi

# Solo recompila si no existe o si cambió el código del adaptador.
if [ ! -d "$OUT/MediaRemoteAdapter.framework" ] || [ -n "$(find "$SRC/src" "$SRC/CMakeLists.txt" -newer "$OUT/MediaRemoteAdapter.framework" 2>/dev/null | head -1)" ]; then
  "$CMAKE" -S "$SRC" -B "$OUT" -DCMAKE_BUILD_TYPE=Release > /dev/null
  "$CMAKE" --build "$OUT" > /dev/null
  touch "$OUT/MediaRemoteAdapter.framework"
fi

APP="$TARGET_BUILD_DIR/$WRAPPER_NAME"
FRAMEWORKS="$APP/Contents/Frameworks"
RESOURCES="$APP/Contents/Resources/MediaRemoteAdapter"
mkdir -p "$FRAMEWORKS" "$RESOURCES"

rm -rf "$FRAMEWORKS/MediaRemoteAdapter.framework"
cp -R "$OUT/MediaRemoteAdapter.framework" "$FRAMEWORKS/"
cp "$SRC/bin/mediaremote-adapter.pl" "$RESOURCES/"
cp "$OUT/MediaRemoteAdapterTestClient" "$RESOURCES/"

SIGN="${EXPANDED_CODE_SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN" --timestamp=none "$FRAMEWORKS/MediaRemoteAdapter.framework"
codesign --force --sign "$SIGN" --timestamp=none "$RESOURCES/MediaRemoteAdapterTestClient"
