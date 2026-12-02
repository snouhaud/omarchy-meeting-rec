#!/bin/bash
# Static checks for the meeting-rec plugin (no recording, no network).
#   tests/run.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
ko() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [[ -n ${2:-} ]] && printf '       %s\n' "$2"; }

# Manifest
if jq -e '.id == "io.github.snouhaud.meeting-rec" and .entryPoints.barWidget == "BarWidget.qml"' \
  "$ROOT/manifest.json" >/dev/null; then ok "manifest id and entry point"; else ko "manifest id and entry point"; fi

# Catalogs: valid JSON, same keys as English
en_keys=$(jq -r 'keys[]' "$ROOT/i18n/en.json" | sort)
for f in "$ROOT"/i18n/*.json; do
  name=$(basename "$f")
  if ! jq -e . "$f" >/dev/null 2>&1; then ko "$name is valid JSON"; continue; fi
  diff_keys=$(diff <(echo "$en_keys") <(jq -r 'keys[]' "$f" | sort))
  if [[ -z $diff_keys ]]; then ok "$name has the same keys as en.json"; else ko "$name keys" "$diff_keys"; fi
done

# Every key used in the QML exists in en.json
missing=""
for key in $(grep -oE 'strings\.t\("[^"]+"' "$ROOT/BarWidget.qml" | sed 's/strings.t("//; s/"$//' | sort -u); do
  jq -e --arg k "$key" 'has($k)' "$ROOT/i18n/en.json" >/dev/null || missing+=" $key"
done
if [[ -z $missing ]]; then ok "every translation key exists"; else ko "unknown translation keys" "$missing"; fi

# Untrusted text is never rendered as rich text
texts=$(grep -c '^\s*Text {' "$ROOT/BarWidget.qml")
plain=$(grep -c 'textFormat: Text.PlainText' "$ROOT/BarWidget.qml")
if [[ $texts -eq $plain ]]; then ok "all $texts Text items are PlainText"; else ko "PlainText" "$plain of $texts Text items"; fi

# Commands are argv lists; runInTerminal only receives fixed strings
if grep -nE 'runInTerminal\([^")]*(lastNote|notesDir|meetingName|lastError|warnings)' "$ROOT/BarWidget.qml"; then
  ko "no state value interpolated into a terminal command"
else
  ok "no state value interpolated into a terminal command"
fi

# Omarchy's own validation, when available
if command -v omarchy >/dev/null; then
  if out=$(omarchy plugin validate "$ROOT" 2>&1); then ok "omarchy plugin validate"; else ko "omarchy plugin validate" "$out"; fi
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]
