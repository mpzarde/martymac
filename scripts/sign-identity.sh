#!/usr/bin/env bash
# Prints the code signing identity for `make project`, and reports it on stderr.
#
# A real certificate (e.g. "Apple Development: Name (TEAMID)") keeps Screen
# Recording / Accessibility grants across rebuilds. The identity comes from, in
# order: $CODESIGN_IDENTITY, CODESIGN_IDENTITY in .env (gitignored), or a prompt
# listing your certificates (in a terminal), which can save the choice to .env.
# Without any of those it prints "-" (ad-hoc): that works, but macOS may ask for
# permissions again after each rebuild.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT/.env"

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

ID="${CODESIGN_IDENTITY:-$(env_value CODESIGN_IDENTITY)}"
if [ -z "$ID" ]; then
  # stdout is captured by make, so check stdin and stderr for a terminal.
  if [ -t 0 ] && [ -t 2 ]; then
    ID="$(choose_identity)"
  else
    ID="-"
  fi
fi
if [ "$ID" = "-" ]; then
  echo "==> Signing ad-hoc (macOS may ask for permissions again)" >&2
else
  echo "==> Signing with: $ID" >&2
fi
echo "$ID"
