#!/bin/sh
# Compila tools/notchly-hook.c (el helper de los hooks de agentes) y lo mete en
# Notchly.app/Contents/MacOS/notchly-hook. Lo corre Xcode en cada build (ver project.yml).
set -eu
APP="$TARGET_BUILD_DIR/$WRAPPER_NAME"
OUT="$APP/Contents/MacOS/notchly-hook"
xcrun clang -O2 -Wall -mmacosx-version-min=14.0 -arch arm64 -arch x86_64 \
    -o "$OUT" "$SRCROOT/tools/notchly-hook.c"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --timestamp=none --options runtime "$OUT"
