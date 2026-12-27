#!/bin/sh
# Build the Blood UI, bundle the official signed nym-vpnc, and install Bloody Nym.app.
set -eu

NYM_VPNC_VERSION="${NYM_VPNC_VERSION:-2026.18.0}"
APP_NAME="Bloody Nym"
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BUILD="${TMPDIR:-/tmp}/bloody-nym-build"
mkdir -p "$BUILD"

BLOOD_BIN="${BLOOD:-$HOME/.blood/bin/blood}"
if [ ! -x "$BLOOD_BIN" ]; then
    BLOOD_BIN=$(command -v blood || true)
fi
if [ -z "$BLOOD_BIN" ] || [ ! -x "$BLOOD_BIN" ]; then
    echo "Blood compiler not found. Install from https://github.com/anomalyco/blood and set BLOOD." >&2
    exit 1
fi

# 1. Locate or download the official signed nym-vpnc CLI.
if [ -n "${NYM_VPNC_BIN:-}" ] && [ -x "$NYM_VPNC_BIN" ]; then
    VPNC_SRC="$NYM_VPNC_BIN"
elif [ -x "$BUILD/nym-vpnc" ]; then
    VPNC_SRC="$BUILD/nym-vpnc"
else
    PKG="$BUILD/nym-vpnc-${NYM_VPNC_VERSION}.pkg"
    URL="https://github.com/nymtech/nym-vpn-client/releases/download/nym-vpn-v${NYM_VPNC_VERSION}/nym-vpnc-${NYM_VPNC_VERSION}.pkg"
    echo "Downloading $URL"
    curl -fsSL "$URL" -o "$PKG"
    rm -rf "$BUILD/expanded"
    pkgutil --expand-full "$PKG" "$BUILD/expanded"
    cp "$BUILD/expanded/net.nymtech.vpnc.pkg/Payload/bin/nym-vpnc" "$BUILD/nym-vpnc"
    chmod +x "$BUILD/nym-vpnc"
    VPNC_SRC="$BUILD/nym-vpnc"
fi
if ! codesign --verify --strict "$VPNC_SRC" >/dev/null 2>&1; then
    echo "nym-vpnc signature verification failed: $VPNC_SRC" >&2
    exit 1
fi
if ! codesign -dv --verbose=2 "$VPNC_SRC" 2>&1 | grep -q 'Authority=Developer ID Application: Nym Technologies SA'; then
    echo "nym-vpnc is not signed by Nym Technologies SA: $VPNC_SRC" >&2
    exit 1
fi

# 2. Build the Blood binary.
(cd "$ROOT" && "$BLOOD_BIN" build bloody_nym.main -o "$BUILD/bloody-nym")

# 3. Assemble the app bundle. Do not use codesign --deep: the bundled nym-vpnc
#    must keep its Nym Developer ID signature for the daemon's client check.
APP="$ROOT/build/$APP_NAME.app"
rm -rf "$ROOT/build"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/bloody-nym" "$APP/Contents/MacOS/bloody-nym"
cp "$VPNC_SRC" "$APP/Contents/Resources/nym-vpnc"
chmod +x "$APP/Contents/Resources/nym-vpnc"
cp "$ROOT"/seed/seed_*.txt "$APP/Contents/Resources/"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
codesign --force --sign - --identifier org.bloodynym.app "$APP"
if ! codesign --verify --strict "$APP" >/dev/null 2>&1; then
    echo "ad-hoc bundle signature failed" >&2
    exit 1
fi
if ! codesign -dv --verbose=2 "$APP/Contents/Resources/nym-vpnc" 2>&1 | grep -q 'Authority=Developer ID Application: Nym Technologies SA'; then
    echo "bundled nym-vpnc lost its Nym signature" >&2
    exit 1
fi

# 4. Install.
DEST="${INSTALL_DIR:-/Applications}"
if [ ! -w "$DEST" ]; then
    DEST="$HOME/Applications"
    mkdir -p "$DEST"
fi
rm -rf "$DEST/$APP_NAME.app"
cp -R "$APP" "$DEST/$APP_NAME.app"
echo "Installed $DEST/$APP_NAME.app"
