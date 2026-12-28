#!/usr/bin/env bash
# Build a notarized MartyMac DMG, and with --publish, release it on GitHub.
# Run it through make:
#
#   make dmg      # -> build/MartyMac-<version>.dmg, notarized
#   make release  # ...and create GitHub release v<version>
#   make publish  # release the DMG already in build/, without building or
#                 # notarizing again (--publish-only)
#
#   scripts/release.sh --check  # only check that signing and notarizing are set up
#
# Needs, from the environment or .env (gitignored):
#   RELEASE_IDENTITY  "Developer ID Application: Name (TEAMID)"; if unset, the
#                     only Developer ID Application identity in the keychain
#   NOTARY_PROFILE    a notarytool keychain profile (default: martymac-notary),
#                     made once with:
#                     xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <TEAMID>
#   BUILD_KEYCHAIN    optional: a keychain holding both of the above, for builds
#                     without a login session (SSH). Unlocked with the password in
#                     BUILD_KEYCHAIN_PASSWORD_FILE and locked again afterwards.
#                     scripts/setup-build-keychain.sh makes one.
# --publish-only needs none of these: only gh, and a DMG built since the app last changed.
# The version comes from MARKETING_VERSION in project.yml.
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
PUBLISH_ONLY=0
CHECK=0
case "${1:-}" in
  "") ;;
  --publish) PUBLISH=1 ;;
  --publish-only) PUBLISH=1; PUBLISH_ONLY=1 ;;
  --check) CHECK=1 ;;
  *) fail "unknown option '$1': use --publish, --publish-only or --check" ;;
esac

VERSION="$(sed -n 's/^ *MARKETING_VERSION: *"*\([^"]*\)"*$/\1/p' project.yml)"
[ -n "$VERSION" ] || fail "could not read MARKETING_VERSION from project.yml"
TAG="v$VERSION"
APP="$ROOT/build/$NAME.app"
DMG="$ROOT/build/$NAME-$VERSION.dmg"

if [ "$PUBLISH" = "1" ]; then
  [ -z "$(git status --porcelain)" ] || fail "commit your changes first: the release is tagged at HEAD"
  git fetch -q origin
  [ "$(git rev-parse HEAD)" = "$(git rev-parse '@{u}')" ] || fail "push first: HEAD is not the same as its upstream"
  ! gh release view "$TAG" >/dev/null 2>&1 || fail "release $TAG already exists"
fi

KEYCHAIN=""
NOTARY_AUTH=()
STAGE=""
cleanup() {
  [ -z "$STAGE" ] || rm -rf "$STAGE"
  # A release running meanwhile still needs the keychain, and locks it itself.
  [ "$CHECK" = "0" ] || ! pgrep -qf 'scripts/release\.sh( --publish)?$' || return 0
  [ -z "$KEYCHAIN" ] || security lock-keychain "$KEYCHAIN" || true
}
trap cleanup EXIT

# Unlocks BUILD_KEYCHAIN, if there is one.
unlock_build_keychain() {
  local keychain password_file
  keychain="${BUILD_KEYCHAIN:-$(env_value BUILD_KEYCHAIN)}"
  [ -n "$keychain" ] || return 0
  password_file="${BUILD_KEYCHAIN_PASSWORD_FILE:-$(env_value BUILD_KEYCHAIN_PASSWORD_FILE)}"
  password_file="${password_file:-$HOME/.config/martymac/build-keychain.password}"
  [[ "$keychain" != *[[:space:]]* ]] || fail "BUILD_KEYCHAIN can't contain spaces: $keychain"
  [ -f "$keychain" ] || fail "no build keychain at $keychain: run scripts/setup-build-keychain.sh"
  [ -r "$password_file" ] || fail "can't read the build keychain's password from $password_file"
  security list-keychains | grep -qF "\"$keychain\"" \
    || fail "$keychain isn't on the keychain search list (security list-keychains), so codesign can't use it"
  # On stdin, so the password doesn't show up in the process list.
  echo "unlock-keychain -p \"$(cat "$password_file")\" \"$keychain\"" | security -i \
    || fail "could not unlock $keychain with the password in $password_file"
  KEYCHAIN="$keychain"
}

# Notarizes a file and waits; shows Apple's log if it's rejected.
notarize() {
  local file="$1" out id
  echo "==> Notarizing $(basename "$file") (usually a few minutes)"
  out="$(xcrun notarytool submit "$file" "${NOTARY_AUTH[@]}" --wait 2>&1)" || true
  echo "$out" | sed 's/^/    /'
  if ! echo "$out" | grep -q "status: Accepted"; then
    id="$(echo "$out" | sed -n 's/^ *id: //p' | head -n 1)"
    [ -n "$id" ] && xcrun notarytool log "$id" "${NOTARY_AUTH[@]}" >&2
    fail "notarization of $(basename "$file") was not accepted"
  fi
}

# Finds the certificate and the notary profile, and checks that both can be used.
prepare_signing() {
  local out
  unlock_build_keychain
  IDENTITY="${RELEASE_IDENTITY:-$(env_value RELEASE_IDENTITY)}"
  if [ -z "$IDENTITY" ]; then
    IDENTITY="$(security find-identity -v -p codesigning ${KEYCHAIN:+"$KEYCHAIN"} | sed -n 's/^ *[0-9]*) [0-9A-F]* "\(Developer ID Application:.*\)"$/\1/p')"
    [ "$(printf '%s\n' "$IDENTITY" | grep -c .)" = "1" ] \
      || fail "set RELEASE_IDENTITY: found $(printf '%s\n' "$IDENTITY" | grep -c .) Developer ID Application identities"
  fi
  PROFILE="${NOTARY_PROFILE:-$(env_value NOTARY_PROFILE)}"
  PROFILE="${PROFILE:-martymac-notary}"
  NOTARY_AUTH=(--keychain-profile "$PROFILE" ${KEYCHAIN:+--keychain "$KEYCHAIN"})
  SIGNER="$IDENTITY"
  if [ -n "$KEYCHAIN" ]; then
    # By fingerprint: the login keychain may hold a certificate with the same name.
    SIGNER="$(security find-identity -v -p codesigning "$KEYCHAIN" | grep -F "\"$IDENTITY\"" | awk 'NR == 1 { print $2 }' || true)"
    [ -n "$SIGNER" ] || fail "'$IDENTITY' isn't in $KEYCHAIN"
  fi

  echo "==> $NAME $VERSION, signed by: $IDENTITY, notary profile: $PROFILE"
  out="$(xcrun notarytool history "${NOTARY_AUTH[@]}" 2>&1)" \
    || fail "notary profile '$PROFILE' doesn't work; see the comment at the top of this script. notarytool said: $out"
}

# Builds, signs, notarizes and staples the app and the DMG.
build_dmg() {
  prepare_signing

  # 1. The app: universal, hardened runtime, Developer ID.
  CODESIGN_IDENTITY="$SIGNER" make app UNIVERSAL=1 TIMESTAMP=1 SIGN_KEYCHAIN="$KEYCHAIN"
  codesign --verify --strict --verbose=2 "$APP"
  echo "    architectures: $(lipo -archs "$APP/Contents/MacOS/$NAME")"

  # 2. Notarize and staple the app itself, so it passes Gatekeeper even offline
  #    after it's been copied out of the DMG.
  local zip="$ROOT/build/$NAME-notarize.zip"
  rm -f "$zip"
  ditto -c -k --keepParent "$APP" "$zip"
  notarize "$zip"
  rm -f "$zip"
  xcrun stapler staple "$APP"

  # 3. The DMG: the app and an Applications shortcut to drag it onto.
  STAGE="$(mktemp -d)"
  ditto "$APP" "$STAGE/$NAME.app"
  ln -s /Applications "$STAGE/Applications"
  rm -f "$DMG"
  echo "==> Creating $(basename "$DMG")"
  hdiutil create -quiet -volname "$NAME $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
  codesign --force --sign "$SIGNER" ${KEYCHAIN:+--keychain "$KEYCHAIN"} --timestamp "$DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"

  # 4. Check both the way Gatekeeper will on someone else's Mac.
  echo "==> Gatekeeper"
  spctl --assess --type execute --verbose=2 "$APP" 2>&1 | sed 's/^/    /'
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG" 2>&1 | sed 's/^/    /'
  xcrun stapler validate "$DMG" | sed 's/^/    /'
}

# Checks that the DMG in build/ is current and notarized, instead of building it.
check_existing_dmg() {
  [ -f "$DMG" ] || fail "no $(basename "$DMG") in build/: run make dmg first"
  # Only commits that change what goes into the app make the DMG stale.
  [ "$(stat -f %m "$DMG")" -ge "$(git log -1 --format=%ct -- Sources packaging project.yml Makefile)" ] \
    || fail "$(basename "$DMG") is older than the app's last change: run make dmg again"
  echo "==> Publishing the existing $(basename "$DMG"), without notarizing again"
  xcrun stapler validate "$DMG" 2>&1 | sed 's/^/    /'
  xcrun stapler validate -q "$DMG" || fail "$(basename "$DMG") has no notarization ticket stapled"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG" 2>&1 | sed 's/^/    /'
  spctl --assess --type open --context context:primary-signature "$DMG" 2>/dev/null \
    || fail "Gatekeeper rejects $(basename "$DMG")"
}

if [ "$CHECK" = "1" ]; then
  prepare_signing
  echo "    ready to sign and notarize"
  exit 0
fi

if [ "$PUBLISH_ONLY" = "1" ]; then
  check_existing_dmg
else
  build_dmg
fi

SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "==> $DMG"
echo "    sha256 $SHA"

[ "$PUBLISH" = "1" ] || { echo "    (not published; run make publish to create GitHub release $TAG from this DMG)"; exit 0; }

# 5. GitHub release, tagged at HEAD. Notes: RELEASE_NOTES.md if present, with
#    install steps and the checksum added before its "## Uninstall" section (or
#    at the end, if it has none).
INSTALL="$(mktemp)"
{
  echo "## Install"
  echo
  echo "Open \`$(basename "$DMG")\` and drag **$NAME** onto **Applications**. It's signed with a Developer ID and notarized by Apple. Requires macOS 15 Sequoia or later, on Apple silicon or Intel."
  echo
  echo "SHA-256: \`$SHA\`"
  echo
} > "$INSTALL"
NOTES="$(mktemp)"
if [ -f "$ROOT/RELEASE_NOTES.md" ] && grep -q '^## Uninstall' "$ROOT/RELEASE_NOTES.md"; then
  awk -v install="$INSTALL" '/^## Uninstall/ && !done { while ((getline line < install) > 0) print line; done = 1 } { print }' \
    "$ROOT/RELEASE_NOTES.md" > "$NOTES"
else
  { [ -f "$ROOT/RELEASE_NOTES.md" ] && { cat "$ROOT/RELEASE_NOTES.md"; echo; }; cat "$INSTALL"; } > "$NOTES"
fi
rm -f "$INSTALL"
echo "==> Publishing GitHub release $TAG"
gh release create "$TAG" "$DMG" --target "$(git rev-parse HEAD)" --title "$NAME $VERSION" --notes-file "$NOTES"
rm -f "$NOTES"
