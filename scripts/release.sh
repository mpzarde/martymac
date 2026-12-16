#!/usr/bin/env bash
# Build a notarized MartyMac DMG, and with --publish, release it on GitHub.
#
#   ./scripts/release.sh             # -> build/MartyMac-<version>.dmg, notarized
#   ./scripts/release.sh --publish   # ...and create GitHub release v<version>
#
# Needs, from the environment or .env (gitignored):
#   RELEASE_IDENTITY  "Developer ID Application: Name (TEAMID)"; if unset, the
#                     only Developer ID Application identity in the keychain
#   NOTARY_PROFILE    a notarytool keychain profile (default: martymac-notary),
#                     made once with:
#                     xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <TEAMID>
# The version comes from Sources/mzmac/App/AppInfo.swift.
set -euo pipefail

NAME="MartyMac"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT/.env"
cd "$ROOT"

env_value() {
  [ -f "$ENV_FILE" ] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$ENV_FILE" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"
}

fail() { echo "error: $*" >&2; exit 1; }

PUBLISH=0
[ "${1:-}" = "--publish" ] && PUBLISH=1

VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/mzmac/App/AppInfo.swift)"
[ -n "$VERSION" ] || fail "could not read the version from AppInfo.swift"
TAG="v$VERSION"

IDENTITY="${RELEASE_IDENTITY:-$(env_value RELEASE_IDENTITY)}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/^ *[0-9]*) [0-9A-F]* "\(Developer ID Application:.*\)"$/\1/p')"
  [ "$(printf '%s\n' "$IDENTITY" | grep -c .)" = "1" ] \
    || fail "set RELEASE_IDENTITY: found $(printf '%s\n' "$IDENTITY" | grep -c .) Developer ID Application identities"
fi
PROFILE="${NOTARY_PROFILE:-$(env_value NOTARY_PROFILE)}"
PROFILE="${PROFILE:-martymac-notary}"

if [ "$PUBLISH" = "1" ]; then
  [ -z "$(git status --porcelain)" ] || fail "commit your changes first: the release is tagged at HEAD"
  git fetch -q origin
  [ "$(git rev-parse HEAD)" = "$(git rev-parse '@{u}')" ] || fail "push first: HEAD is not the same as its upstream"
  ! gh release view "$TAG" >/dev/null 2>&1 || fail "release $TAG already exists"
fi

echo "==> $NAME $VERSION, signed by: $IDENTITY, notary profile: $PROFILE"
xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null \
  || fail "notary profile '$PROFILE' doesn't work; see the comment at the top of this script"

# Notarizes a file and waits; shows Apple's log if it's rejected.
notarize() {
  local file="$1" out id
  echo "==> Notarizing $(basename "$file") (usually a few minutes)"
  out="$(xcrun notarytool submit "$file" --keychain-profile "$PROFILE" --wait 2>&1)" || true
  echo "$out" | sed 's/^/    /'
  if ! echo "$out" | grep -q "status: Accepted"; then
    id="$(echo "$out" | sed -n 's/^ *id: //p' | head -n 1)"
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2
    fail "notarization of $(basename "$file") was not accepted"
  fi
}

# 1. The app: universal, hardened runtime, Developer ID.
CODESIGN_IDENTITY="$IDENTITY" UNIVERSAL=1 HARDENED=1 "$ROOT/scripts/build-app.sh"
APP="$ROOT/build/$NAME.app"
codesign --verify --strict --verbose=2 "$APP"
echo "    architectures: $(lipo -archs "$APP/Contents/MacOS/$NAME")"

# 2. Notarize and staple the app itself, so it passes Gatekeeper even offline
#    after it's been copied out of the DMG.
ZIP="$ROOT/build/$NAME-notarize.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
notarize "$ZIP"
rm -f "$ZIP"
xcrun stapler staple "$APP"

# 3. The DMG: the app and an Applications shortcut to drag it onto.
DMG="$ROOT/build/$NAME-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
echo "==> Creating $(basename "$DMG")"
hdiutil create -quiet -volname "$NAME $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
codesign --force --sign "$IDENTITY" --timestamp "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

# 4. Check both the way Gatekeeper will on someone else's Mac.
echo "==> Gatekeeper"
spctl --assess --type execute --verbose=2 "$APP" 2>&1 | sed 's/^/    /'
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG" 2>&1 | sed 's/^/    /'
xcrun stapler validate "$DMG" | sed 's/^/    /'

SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "==> $DMG"
echo "    sha256 $SHA"

[ "$PUBLISH" = "1" ] || { echo "    (not published; run with --publish to create GitHub release $TAG)"; exit 0; }

# 5. GitHub release, tagged at HEAD. Notes: RELEASE_NOTES.md if present, plus
#    install steps and the checksum.
NOTES="$(mktemp)"
{
  [ -f "$ROOT/RELEASE_NOTES.md" ] && { cat "$ROOT/RELEASE_NOTES.md"; echo; }
  echo "## Install"
  echo
  echo "Open \`$(basename "$DMG")\` and drag **$NAME** onto **Applications**. It's signed with a Developer ID and notarized by Apple. Requires macOS 15 Sequoia or later, on Apple silicon or Intel."
  echo
  echo "SHA-256: \`$SHA\`"
} > "$NOTES"
echo "==> Publishing GitHub release $TAG"
gh release create "$TAG" "$DMG" --target "$(git rev-parse HEAD)" --title "$NAME $VERSION" --notes-file "$NOTES"
rm -f "$NOTES"
