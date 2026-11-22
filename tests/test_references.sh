#!/usr/bin/env bash
# Old removed names stay absent. The bundled-skill credit is the only match for her name.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

old=$(printf '%s%s|%s%s|%s%s|%s%s|%s%s|%s%s' \
  'zazen' 'codes' \
  'software-factory-' 'claude-code-v2' \
  'cjdel' '101' \
  'AI-Project-Harness-' 'Engineering-Manager' \
  'github.com/zazen' 'codes' \
  'github.com/cjdel' '101')
if grep -R -n -E "$old" "$HARNESS" --exclude-dir=.git; then
  fail "old names are still present"
fi
pass "old names: zero matches"

credit=$(printf '%s%s|%s%s|\\b%s%s\\b' 'Lauren' ' Tan' 'cursor' '/plugins' 'ps' 'tack')
hits=$(grep -R -n -E "$credit" "$HARNESS" --exclude-dir=.git || true)
if [[ -z "$hits" ]]; then
  fail "credit line is missing"
fi
bad=""
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  path="${line%%:*}"
  case "$path" in
    "$HARNESS/README.md"|"$HARNESS/skills/CREDITS.md") ;;
    *) bad="${bad}${line}"$'\n' ;;
  esac
done <<<"$hits"
if [[ -n "$bad" ]]; then
  printf '%s' "$bad" >&2
  fail "her name or the pack credit appears outside README.md and skills/CREDITS.md"
fi
printf '%s\n' "$hits"
pass "credit lines are the only matches"

swarm_credit=$(printf '%s%s%s' 'Swarm health ideas inspired by Arken' 'OS Optimus-1.2 (Iacon ' 'Autonomics)')
swarm_hits=$(grep -R -n -F -e "$swarm_credit" "$HARNESS" --exclude-dir=.git || true)
if [[ -z "$swarm_hits" ]]; then
  fail "swarm health credit line is missing"
fi
bad=""
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  path="${line%%:*}"
  case "$path" in
    "$HARNESS/README.md") ;;
    *) bad="${bad}${line}"$'\n' ;;
  esac
done <<<"$swarm_hits"
if [[ -n "$bad" ]]; then
  printf '%s' "$bad" >&2
  fail "swarm health credit appears outside README.md"
fi
printf '%s\n' "$swarm_hits"
pass "swarm health credit is only in README.md"

echo "ALL PASS"
