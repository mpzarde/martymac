#!/usr/bin/env bash
# Build MartyMac.app. With --install, also copy it to $INSTALL_DIR (default
# /Applications) and launch it.
#
#   ./scripts/build-app.sh            # -> build/MartyMac.app
#   ./scripts/build-app.sh --install  # -> /Applications/MartyMac.app, then open
#
# For distribution (scripts/release.sh sets these): UNIVERSAL=1 builds for Apple
# silicon and Intel; HARDENED=1 signs with the hardened runtime and a secure
# timestamp, which notarization requires.
#
# Signing: a real certificate (e.g. "Apple Development: Name (TEAMID)") keeps
# Screen Recording / Accessibility grants across rebuilds. The identity comes from,
# in order: $CODESIGN_IDENTITY, CODESIGN_IDENTITY in .env (gitignored), or a prompt
# listing your certificates (in a terminal), which can save the choice to .env.
# Without any of those it signs ad-hoc ("-"): that works, but macOS may ask for
# permissions again after each rebuild.
set -euo pipefail

NAME="MartyMac"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/$NAME.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
ENV_FILE="$ROOT/.env"

cd "$ROOT"

# Reads KEY=value from .env without executing it.
env_value() {
  [ -f "$ENV_FILE" ] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$ENV_FILE" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"
}

choose_identity() {
  local ids=() line
  while IFS= read -r line; do ids+=("$line"); done < <(
    security find-identity -v -p codesigning 2>/dev/null | sed -n 's/^ *[0-9]*) [0-9A-F]* "\(.*\)"$/\1/p'
  )
  if [ ${#ids[@]} -eq 0 ]; then
    echo "-"
    return
  fi
  {
    echo "Choose a signing certificate (keeps macOS permissions across rebuilds):"
    local i
    for i in "${!ids[@]}"; do echo "  $((i + 1))) ${ids[$i]}"; done
    echo "  0) none: sign ad-hoc"
  } >&2
  local pick
  read -r -p "Number [1]: " pick </dev/tty
  pick="${pick:-1}"
  if ! [[ "$pick" =~ ^[0-9]+$ ]] || [ "$pick" -eq 0 ] || [ "$pick" -gt ${#ids[@]} ]; then
    echo "-"
    return
  fi
  local chosen="${ids[$((pick - 1))]}" save
  read -r -p "Save it to .env for next time? [Y/n] " save </dev/tty
  if [[ ! "$save" =~ ^[Nn] ]]; then
    echo "CODESIGN_IDENTITY=\"$chosen\"" >> "$ENV_FILE"
    echo "    saved to .env" >&2
  fi
  echo "$chosen"
}

SIGN_ID="${CODESIGN_IDENTITY:-$(env_value CODESIGN_IDENTITY)}"
if [ -z "$SIGN_ID" ]; then
  if [ -t 0 ] && [ -t 1 ]; then
    SIGN_ID="$(choose_identity)"
  else
    SIGN_ID="-"
  fi
fi
if [ "$SIGN_ID" = "-" ]; then
  echo "==> Signing ad-hoc (macOS may ask for permissions again)"
else
  echo "==> Signing with: $SIGN_ID"
fi
ARCH_ARGS=()
if [ "${UNIVERSAL:-}" = "1" ]; then
  ARCH_ARGS=(--arch arm64 --arch x86_64)
  echo "==> Building (release, universal)"
else
  echo "==> Building (release)"
fi
swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}
BIN="$(swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)/mzmac"

echo "==> Assembling $APP"
rm -rf "$APP" "$ROOT/build/mzmac.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
cp "$ROOT/packaging/Info.plist" "$APP/Contents/Info.plist"
# The version lives in Sources/mzmac/App/AppInfo.swift; stamp it into the bundle.
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT/Sources/mzmac/App/AppInfo.swift")"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
cp "$ROOT/packaging/AppIcon.icns" "$ROOT/packaging/MenuBarIcon.png" "$ROOT/packaging/MenuBarIcon@2x.png" \
  "$APP/Contents/Resources/"
SIGN_ARGS=(--force --sign "$SIGN_ID")
if [ "${HARDENED:-}" = "1" ]; then
  SIGN_ARGS+=(--options runtime --timestamp)
fi
codesign "${SIGN_ARGS[@]}" "$APP"

if [ "${1:-}" = "--install" ]; then
  echo "==> Installing to $INSTALL_DIR"
  pkill -x "$NAME" 2>/dev/null || true
  pkill -x mzmac 2>/dev/null || true    # the app's name before the rename
  sleep 0.5
  rm -rf "$INSTALL_DIR/$NAME.app" "$INSTALL_DIR/mzmac.app"
  cp -R "$APP" "$INSTALL_DIR/"
  touch "$INSTALL_DIR/$NAME.app"   # nudge Finder/Dock to pick up the new icon
  open "$INSTALL_DIR/$NAME.app"
  echo "    running; look for the clipboard icon in the menu bar"
fi
