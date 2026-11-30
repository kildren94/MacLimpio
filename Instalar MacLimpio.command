#!/bin/bash
# Instalador de MacLimpio: haz doble clic sobre este archivo en el Finder.
cd "$(dirname "$0")" || exit 1
clear

pausa() {
    echo ""
    read -n 1 -s -r -p "Pulsa cualquier tecla para cerrar esta ventana…"
    echo ""
}

echo "========================================"
echo "        Instalador de MacLimpio"
echo "========================================"
echo ""

# 0. Compilar requiere macOS 12 o superior (en Big Sur, descarga la app ya lista)
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
if [[ "$MAJOR" -lt 12 ]]; then
    echo "Tu Mac tiene macOS $(sw_vers -productVersion)."
    echo "Para compilar se necesita macOS 12 o superior, pero la app sí funciona en tu Mac."
    echo ""
    echo "👉 Descárgala ya lista desde:"
    echo "   https://github.com/kildren94/MacLimpio/releases/latest/download/MacLimpio.dmg"
    open "https://github.com/kildren94/MacLimpio/releases/latest/download/MacLimpio.dmg"
    pausa
    exit 0
fi

# 1. Herramientas de desarrollo de Apple (incluyen el compilador de Swift)
if ! xcode-select -p >/dev/null 2>&1; then
    echo "Paso 1 de 2: falta instalar las «Herramientas de línea de comandos» de Apple."
    echo "Son gratuitas y oficiales de Apple (alrededor de 1 GB)."
    echo ""
    xcode-select --install >/dev/null 2>&1
    echo "👉 Se abrió una ventana de macOS: pulsa «Instalar» y espera a que termine."
    echo "👉 Cuando termine, vuelve a hacer doble clic en «Instalar MacLimpio»."
    pausa
    exit 0
fi

echo "✔︎ Herramientas de Apple instaladas."
echo ""
echo "Paso 2 de 2: compilando MacLimpio. La primera vez puede tardar 3 a 5 minutos…"
echo ""

# Quita la marca de «descargado de internet» de los archivos del proyecto.
xattr -dr com.apple.quarantine . 2>/dev/null

if bash ./build.sh --install; then
    echo ""
    echo "🎉 ¡Listo! MacLimpio quedó instalada en Aplicaciones y ya se está abriendo."
    echo "   Puedes borrar esta carpeta si quieres; la app ya no la necesita."
    pausa
else
    echo ""
    echo "❌ Algo falló al compilar."
    echo "   Selecciona todo el texto de esta ventana (⌘A), cópialo (⌘C)"
    echo "   y pégaselo a Claude para que lo corrija."
    pausa
    exit 1
fi
