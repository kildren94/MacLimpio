#!/bin/bash
# Compila MacLimpio y arma MacLimpio.app
# Uso:
#   ./build.sh            → crea build/MacLimpio.app
#   ./build.sh --install  → además la copia a /Applications
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="MacLimpio"
APP_DIR="build/${APP_NAME}.app"

if ! command -v swift >/dev/null 2>&1; then
    echo "❌ No se encontró Swift. Instala las herramientas de desarrollo con:"
    echo "   xcode-select --install"
    exit 1
fi

echo "▶︎ Compilando (release)…"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "▶︎ Armando ${APP_NAME}.app…"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"
cp Support/Info.plist "$APP_DIR/Contents/Info.plist"
cp Support/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
printf "APPL????" > "$APP_DIR/Contents/PkgInfo"
bash Support/embed-swift-runtime.sh "$APP_DIR"

echo "▶︎ Firmando (ad-hoc, uso local)…"
codesign --force --deep --sign - "$APP_DIR"

echo "✅ Listo: $APP_DIR"

if [[ "${1:-}" == "--install" ]]; then
    DEST="/Applications"
    # Si tu usuario no puede escribir en /Applications, se instala en tu carpeta personal.
    if [[ ! -w "$DEST" ]]; then
        DEST="$HOME/Applications"
        mkdir -p "$DEST"
    fi
    osascript -e "tell application \"${APP_NAME}\" to quit" >/dev/null 2>&1 || true
    rm -rf "${DEST}/${APP_NAME}.app"
    cp -R "$APP_DIR" "$DEST/"
    echo "✅ Instalada en ${DEST}/${APP_NAME}.app"
    open "${DEST}/${APP_NAME}.app"
else
    open "$APP_DIR"
fi
