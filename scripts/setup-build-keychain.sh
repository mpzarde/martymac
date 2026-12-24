#!/usr/bin/env bash
# Sets up a Mac to run `make dmg` unattended (e.g. over SSH, where the login
# keychain is locked). Run it once, in a terminal:
#
#   scripts/setup-build-keychain.sh DeveloperID.p12
#
# It makes a keychain holding only the Developer ID certificate and the notary
# credentials, with a random password, and sets BUILD_KEYCHAIN in .env.
# scripts/release.sh unlocks that keychain to build, and locks it afterwards.
#
# The password is saved in ~/.config/martymac/build-keychain.password, readable
# only by you: anyone who can read your files on this Mac can sign as you.
#
# To undo: security delete-keychain <keychain>, then delete the password file and
# the BUILD_KEYCHAIN line in .env.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT/.env"
KEYCHAIN="$HOME/Library/Keychains/martymac-build.keychain-db"
PASSWORD_FILE="$HOME/.config/martymac/build-keychain.password"

fail() { echo "error: $*" >&2; exit 1; }

# Reads KEY=value from .env without executing it.
env_value() {
  [ -f "$ENV_FILE" ] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$ENV_FILE" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"
}

# Commands with passwords go to `security -i` on stdin, so that the passwords don't
# show up in the process list. This quotes an argument for it.
quoted() { printf '"%s"' "$(printf '%s' "$1" | sed 's/[\\"]/\\&/g')"; }

P12="${1:-}"
[ -n "$P12" ] || fail "usage: scripts/setup-build-keychain.sh <Developer ID .p12>"
[ -f "$P12" ] || fail "no such file: $P12"
[ -t 0 ] || fail "run this in a terminal: it asks for passwords (with ssh, use ssh -t)"
[[ "$KEYCHAIN" != *[[:space:]]* ]] || fail "the keychain's path can't contain spaces: $KEYCHAIN"
[ ! -e "$KEYCHAIN" ] || fail "$KEYCHAIN already exists; to start over: security delete-keychain $KEYCHAIN"
[ ! -e "$PASSWORD_FILE" ] || fail "$PASSWORD_FILE already exists; delete it to start over"

PROFILE="${NOTARY_PROFILE:-$(env_value NOTARY_PROFILE)}"
PROFILE="${PROFILE:-martymac-notary}"

read -r -s -p "Password of $(basename "$P12"): " P12_PASSWORD; echo
read -r -p "Apple ID of the developer account: " APPLE_ID
[ -n "$APPLE_ID" ] || fail "an Apple ID is needed for notarization"

# Until everything has worked, leave nothing behind.
DONE=0
CREATED=0
cleanup() {
  [ "$DONE" = "0" ] || return 0
  [ "$CREATED" = "0" ] || security delete-keychain "$KEYCHAIN" 2>/dev/null || true
  rm -f "$PASSWORD_FILE"
  echo "Setup did not finish; the build keychain was removed." >&2
}
trap cleanup EXIT

echo "==> Creating $KEYCHAIN"
PASSWORD="$(openssl rand -hex 32)"
mkdir -p "$(dirname "$PASSWORD_FILE")"
(umask 077; printf '%s\n' "$PASSWORD" > "$PASSWORD_FILE")
echo "create-keychain -p $PASSWORD $(quoted "$KEYCHAIN")" | security -i || fail "could not create the keychain"
CREATED=1
echo "unlock-keychain -p $PASSWORD $(quoted "$KEYCHAIN")" | security -i || fail "could not unlock the keychain"
# release.sh locks it when it's done; this is in case it's killed.
security set-keychain-settings -u -t 7200 "$KEYCHAIN"

echo "==> Importing the certificate"
echo "import $(quoted "$P12") -k $(quoted "$KEYCHAIN") -f pkcs12 -P $(quoted "$P12_PASSWORD") -T /usr/bin/codesign" \
  | security -i || fail "could not import $P12: is the password right?"
# Lets codesign use the key without a dialog.
echo "set-key-partition-list -S apple-tool:,apple:,codesign: -s -k $PASSWORD $(quoted "$KEYCHAIN")" \
  | security -i >/dev/null || fail "could not give codesign access to the key"

IDENTITY="$(security find-identity -v -p codesigning "$KEYCHAIN" | sed -n 's/^ *[0-9]*) [0-9A-F]* "\(Developer ID Application:.*\)"$/\1/p')"
[ "$(printf '%s\n' "$IDENTITY" | grep -c .)" = "1" ] \
  || fail "$P12 doesn't hold one valid Developer ID Application certificate with its private key"
echo "    $IDENTITY"
TEAM="$(security find-certificate -c "$IDENTITY" -p "$KEYCHAIN" | openssl x509 -noout -subject -nameopt multiline \
  | sed -n 's/^ *organizationalUnitName *= *//p' | head -n 1)"
[ -n "$TEAM" ] || fail "could not read the team ID from the certificate"

echo "==> Saving notary profile '$PROFILE' (use an app-specific password from account.apple.com)"
SAVED=0
for _ in 1 2 3; do
  if xcrun notarytool store-credentials "$PROFILE" --keychain "$KEYCHAIN" --apple-id "$APPLE_ID" --team-id "$TEAM"; then
    SAVED=1
    break
  fi
done
[ "$SAVED" = "1" ] || fail "could not save the notary credentials"
xcrun notarytool history --keychain-profile "$PROFILE" --keychain "$KEYCHAIN" >/dev/null \
  || fail "the saved notary profile doesn't work"

# codesign only finds identities in keychains on the search list.
LIST=()
while IFS= read -r line; do LIST+=("$line"); done < <(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')
security list-keychains -d user -s ${LIST[@]+"${LIST[@]}"} "$KEYCHAIN"

if [ -z "$(env_value BUILD_KEYCHAIN)" ]; then
  # .env may not end with a newline.
  [ ! -s "$ENV_FILE" ] || [ -z "$(tail -c 1 "$ENV_FILE")" ] || echo >> "$ENV_FILE"
  echo "BUILD_KEYCHAIN=\"$KEYCHAIN\"" >> "$ENV_FILE"
fi
DONE=1
security lock-keychain "$KEYCHAIN"

echo "==> Done. make dmg now works without a login session."
echo "    Delete $P12: it holds your private key."
