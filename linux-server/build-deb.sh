#!/usr/bin/env bash
# Build remotegamepad_1.1.0_all.deb (architecture: all).
# Usage: ./build-deb.sh [output-directory]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE="remotegamepad"
VERSION="1.1.0"
ARCH="all"
OUT_DIR="${1:-$HERE}"
BUILD_DIR="$HERE/build/${PACKAGE}_${VERSION}_${ARCH}"
OUTPUT="$OUT_DIR/${PACKAGE}_${VERSION}_${ARCH}.deb"

if ! command -v dpkg-deb >/dev/null 2>&1; then
    echo "error: dpkg-deb is required (sudo apt install dpkg-dev)" >&2
    exit 1
fi

echo "[build-deb] staging into $BUILD_DIR"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cp -a "$HERE/pkgroot/." "$BUILD_DIR/"

# Python server -> /usr/bin/remotegamepad-server (executable).
install -d -m 0755 "$BUILD_DIR/usr/bin"
install -m 0755 "$HERE/remotegamepad-server" "$BUILD_DIR/usr/bin/remotegamepad-server"

# GTK desktop app -> /usr/bin/remotegamepad-app (executable).
install -m 0755 "$HERE/remotegamepad-app" "$BUILD_DIR/usr/bin/remotegamepad-app"

# Root helper for the "Fix access" button -> /usr/lib/remotegamepad/fix-permission.
install -d -m 0755 "$BUILD_DIR/usr/lib/remotegamepad"
install -m 0755 "$HERE/remotegamepad-fix-permission" \
    "$BUILD_DIR/usr/lib/remotegamepad/fix-permission"

# Fix ownership/permissions inside the package.
find "$BUILD_DIR" -type d -exec chmod 0755 {} +
find "$BUILD_DIR" -type f -exec chmod 0644 {} +
chmod 0755 "$BUILD_DIR/usr/bin/remotegamepad-server" \
    "$BUILD_DIR/usr/bin/remotegamepad-app" \
    "$BUILD_DIR/usr/lib/remotegamepad/fix-permission" \
    "$BUILD_DIR/DEBIAN/postinst" "$BUILD_DIR/DEBIAN/prerm" "$BUILD_DIR/DEBIAN/postrm"
chmod 0644 "$BUILD_DIR/DEBIAN/control"

# The server and app files ship without a .py suffix but must compile cleanly.
python3 -m py_compile "$HERE/remotegamepad-server" "$HERE/remotegamepad-app" || {
    echo "error: remotegamepad-server or remotegamepad-app has Python syntax errors" >&2
    exit 1
}
sh -n "$HERE/remotegamepad-fix-permission" || {
    echo "error: remotegamepad-fix-permission has shell syntax errors" >&2
    exit 1
}
rm -rf "$HERE/__pycache__"

mkdir -p "$OUT_DIR"
echo "[build-deb] building $OUTPUT"
dpkg-deb --root-owner-group --build "$BUILD_DIR" "$OUTPUT"
dpkg-deb --info "$OUTPUT"
echo "[build-deb] done: $OUTPUT"
