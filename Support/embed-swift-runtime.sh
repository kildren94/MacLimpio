#!/bin/bash
# Incluye dentro de la app las librerías de Swift que macOS 11 Big Sur no trae de serie
# (concurrencia: async/await). En macOS 12+ se usa la del sistema; en Big Sur, la incluida.
# Uso: Support/embed-swift-runtime.sh build/MacLimpio.app
set -euo pipefail

APP="$1"
BIN="$APP/Contents/MacOS/MacLimpio"
FRAMEWORKS="$APP/Contents/Frameworks"

if ! otool -L "$BIN" | grep -q "libswift_Concurrency"; then
    echo "• La app no usa la librería de concurrencia: nada que incluir."
    exit 0
fi

DEV_DIR="$(xcode-select -p)"
LIB=""
for candidate in \
    "$DEV_DIR/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.5/macosx/libswift_Concurrency.dylib" \
    "$DEV_DIR/usr/lib/swift-5.5/macosx/libswift_Concurrency.dylib"; do
    if [[ -f "$candidate" ]]; then LIB="$candidate"; break; fi
done
if [[ -z "$LIB" ]]; then
    LIB="$(find "$DEV_DIR" -name libswift_Concurrency.dylib -path '*swift-5.5*' 2>/dev/null | head -1 || true)"
fi

if [[ -z "$LIB" ]]; then
    echo "::warning::No se encontró libswift_Concurrency para Big Sur. La app funcionará en macOS 12 o superior."
    exit 0
fi

echo "• Incluyendo $LIB"
mkdir -p "$FRAMEWORKS"
cp "$LIB" "$FRAMEWORKS/"
chmod u+w "$FRAMEWORKS/libswift_Concurrency.dylib"
if ! otool -l "$BIN" | grep -q "@executable_path/../Frameworks"; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$BIN"
fi
otool -l "$BIN" | grep -A2 LC_RPATH | grep path || true
