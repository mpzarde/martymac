#!/usr/bin/env bash
# Build mzmac.app. With --install, also copy it to $INSTALL_DIR (default
# /Applications) and launch it.
#
#   ./scripts/build-app.sh            # -> build/mzmac.app
#   ./scripts/build-app.sh --install  # -> /Applications/mzmac.app, then open
#
# CODESIGN_IDENTITY: a real certificate (e.g. "Apple Development: Name (TEAMID)")
# keeps Screen Recording / Accessibility grants across rebuilds. The default
# ad-hoc signature ("-") works, but macOS may ask again after each rebuild.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/mzmac.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
SIGN_ID="${CODESIGN_IDENTITY:--}"

cd "$ROOT"
echo "==> Building (release)"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/mzmac"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/mzmac"
cp "$ROOT/packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/packaging/AppIcon.icns" "$ROOT/packaging/MenuBarIcon.png" "$ROOT/packaging/MenuBarIcon@2x.png" \
  "$APP/Contents/Resources/"
codesign --force --sign "$SIGN_ID" "$APP"

if [ "${1:-}" = "--install" ]; then
  echo "==> Installing to $INSTALL_DIR"
  pkill -x mzmac 2>/dev/null || true
  sleep 0.5
  rm -rf "$INSTALL_DIR/mzmac.app"
  cp -R "$APP" "$INSTALL_DIR/"
  touch "$INSTALL_DIR/mzmac.app"   # nudge Finder/Dock to pick up the new icon
  open "$INSTALL_DIR/mzmac.app"
  echo "    running; look for the clipboard icon in the menu bar"
fi
