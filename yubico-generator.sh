#!/bin/bash
set -euo pipefail

TARFILE="${1:-}"
if [ -z "$TARFILE" ]; then
    echo "Uso: $0 archivo.tar.gz"
    exit 1
fi

APPDIR="$HOME/YubicoAuthenticator.AppDir"
APP_ID="com.yubico.yubioath"
PACKAGE_NAME="yubikey-authenticator"
ARCH=$(uname -m)

case "$ARCH" in
    x86_64|aarch64) ;;
    *) echo "❌ Arquitectura no soportada: $ARCH"; exit 1 ;;
esac

# Versión: la que venga del entorno (workflow) o la de la carpeta del tarball
if [ -z "${VERSION:-}" ]; then
    VERSION=$(tar -tf "$TARFILE" | awk -F/ 'NR==1 {print $1}' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
fi

OUTPUT="$HOME/${PACKAGE_NAME}-${VERSION}-${ARCH}.AppImage"
echo "🔧 Generando AppImage para $PACKAGE_NAME $VERSION ($ARCH)"

# appimagetool de la misma arquitectura que el runner
APPIMAGETOOL="$HOME/appimagetool-${ARCH}"
if [ ! -x "$APPIMAGETOOL" ]; then
    wget -q "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-${ARCH}.AppImage" -O "$APPIMAGETOOL"
    chmod +x "$APPIMAGETOOL"
fi

# Extraer directamente en el AppDir, sin depender del nombre de la carpeta
rm -rf "$APPDIR"
mkdir -p "$APPDIR"
tar -xf "$TARFILE" -C "$APPDIR" --strip-components=1

find "$APPDIR" -name "*.desktop" -delete

if [ ! -f "$APPDIR/authenticator" ]; then
    echo "❌ No se encontró el binario 'authenticator'"
    exit 1
fi
chmod +x "$APPDIR/authenticator"

ICON_SRC=$(find "$APPDIR" -name "app-icon.png" -print -quit)
if [ -z "$ICON_SRC" ]; then
    echo "❌ No se encontró app-icon.png"
    exit 1
fi
cp "$ICON_SRC" "$APPDIR/${APP_ID}.png"

# Desktop embebido: sin rutas absolutas
cat > "$APPDIR/${APP_ID}.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Yubico Auth
GenericName=Yubikey Authenticator
Comment=Manage your Yubikey devices safely and easily.
Exec=AppRun
Icon=${APP_ID}
Terminal=false
Categories=Settings;Security;
StartupNotify=true
X-GNOME-UsesNotifications=true
X-GNOME-SingleWindow=true
DBusActivatable=false
StartupWMClass=${APP_ID}
EOF

# AppRun: --install / --uninstall integran el AppImage en el menú del usuario
cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/bash
HERE="$(dirname "$(readlink -f "$0")")"
APP_ID="com.yubico.yubioath"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
DESKTOP="$DATA/applications/$APP_ID.desktop"
ICON="$DATA/icons/$APP_ID.png"

case "${1:-}" in
    --install)
        if [ -z "${APPIMAGE:-}" ]; then
            echo "Ejecuta --install desde el fichero .AppImage" >&2
            exit 1
        fi
        mkdir -p "$DATA/applications" "$DATA/icons"
        cp "$HERE/$APP_ID.png" "$ICON"
        # Se sustituyen Exec e Icon por las rutas reales de este usuario
        while IFS= read -r line; do
            case "$line" in
                Exec=*) printf 'Exec="%s"\n' "$APPIMAGE" ;;
                Icon=*) printf 'Icon=%s\n' "$ICON" ;;
                *)      printf '%s\n' "$line" ;;
            esac
        done < "$HERE/$APP_ID.desktop" > "$DESKTOP"
        echo "Instalado: $DESKTOP"
        ;;
    --uninstall)
        rm -f "$DESKTOP" "$ICON"
        echo "Desinstalado"
        ;;
    *)
        exec "$HERE/authenticator" "$@"
        ;;
esac
EOF
chmod +x "$APPDIR/AppRun"

# APPIMAGE_EXTRACT_AND_RUN evita depender de FUSE para ejecutar appimagetool
APPIMAGE_EXTRACT_AND_RUN=1 ARCH="$ARCH" "$APPIMAGETOOL" "$APPDIR" "$OUTPUT"

echo "🎉 AppImage generado: $OUTPUT"
