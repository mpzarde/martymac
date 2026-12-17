#!/usr/bin/env bash
# Remove MartyMac: quit it, delete the app, its clipboard history, its settings
# and its Screen Recording / Accessibility permissions.
#
#   make uninstall              # remove everything
#   make uninstall KEEP_DATA=1  # keep clipboard history and settings
#
# Also cleans up the app's old name (mzmac.app) if it's still around. The bundle
# ID kept its old name, so macOS keeps permissions and settings across the rename.
set -uo pipefail

BUNDLE_ID="local.mzmac.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
SUPPORT="$HOME/Library/Application Support"

echo "==> Quitting"
pkill -x MartyMac 2>/dev/null
pkill -x mzmac 2>/dev/null
sleep 0.5

echo "==> Removing the app"
rm -rf "$INSTALL_DIR/MartyMac.app" "$INSTALL_DIR/mzmac.app"

echo "==> Resetting permissions"
tccutil reset ScreenCapture "$BUNDLE_ID" >/dev/null 2>&1
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1
# So a reinstall gets macOS's own prompts again, even with --keep-data.
defaults delete "$BUNDLE_ID" permission.asked.screenRecording >/dev/null 2>&1
defaults delete "$BUNDLE_ID" permission.asked.accessibility >/dev/null 2>&1

if [ "${1:-}" = "--keep-data" ]; then
  echo "    kept history in $SUPPORT/MartyMac and settings"
else
  echo "==> Removing clipboard history and settings"
  rm -rf "$SUPPORT/MartyMac" "$SUPPORT/mzmac"
  defaults delete "$BUNDLE_ID" >/dev/null 2>&1
  rm -f "$HOME/Library/Preferences/$BUNDLE_ID.plist"
fi

echo "Done. If MartyMac still appears in System Settings > General > Login Items,"
echo "turn it off there; macOS drops the entry once it notices the app is gone."
