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

# These two adapted projects may be named only in the credit lines.
factory_url=$(printf '%s%s%s' 'https://github.com/' 'addyosmani/' 'factory')
ultra_url=$(printf '%s%s%s' 'https://github.com/' 'fubak/' 'ultraswarm')
addy=$(printf '%s %s' 'Addy' 'Osmani')
ultra_name=$(printf '%s%s' 'Ultra' 'swarm')

credit_only() {
  local needle="$1"
  local label="$2"
  local hits
  hits=$(grep -R -n -F -e "$needle" "$HARNESS" --exclude-dir=.git || true)
  if [[ -z "$hits" ]]; then
    fail "$label credit line is missing"
  fi
  local bad=""
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    local path="${line%%:*}"
    case "$path" in
      "$HARNESS/README.md"|"$HARNESS/skills/CREDITS.md") ;;
      *) bad="${bad}${line}"$'\n' ;;
    esac
  done <<<"$hits"
  if [[ -n "$bad" ]]; then
    printf '%s' "$bad" >&2
    fail "$label credit appears outside README.md and skills/CREDITS.md"
  fi
  local readme_hits
  readme_hits=$(grep -c -F -e "$needle" "$HARNESS/README.md")
  [[ "$readme_hits" == "1" ]] || fail "$label should have one README line, found $readme_hits"
  local credit_hits
  credit_hits=$(grep -c -F -e "$needle" "$HARNESS/skills/CREDITS.md")
  [[ "$credit_hits" == "1" ]] || fail "$label should have one CREDITS line, found $credit_hits"
  local readme_line
  readme_line=$(grep -F -e "$needle" "$HARNESS/README.md")
  grep -q 'MIT' <<<"$readme_line" || fail "$label README line is missing the MIT license"
  printf '%s\n' "$hits"
  pass "$label credit is only in README.md and skills/CREDITS.md"
}

credit_only "$factory_url" "factory"
credit_only "$ultra_url" "ultraswarm"
credit_only "$addy" "addy"
credit_only "$ultra_name" "ultraswarm name"

# Vendored Archify may name its repository inside the skill tree.
# The pin line lives only in skills/CREDITS.md.
archify_url=$(printf '%s%s%s' 'https://github.com/' 'tt-a1i/' 'archify')
archify_sha=$(printf '%s%s' '3ca198d867ce4b616332f846ff66e5c8' 'e5e60f95')
# Tracked files only. The published diagrams embed this same link.
archify_hits=$(git -C "$HARNESS" grep -n -I -F -e "$archify_url" || true)
if [[ -z "$archify_hits" ]]; then
  fail "archify credit line is missing"
fi
bad=""
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  path="${line%%:*}"
  case "$path" in
    skills/CREDITS.md) ;;
    skills/archify/*) ;;
    docs/architecture.html) ;;
    docs/job-flow.html) ;;
    docs/job-states.html) ;;
    *) bad="${bad}${line}"$'\n' ;;
  esac
done <<<"$archify_hits"
if [[ -n "$bad" ]]; then
  printf '%s' "$bad" >&2
  fail "archify credit appears outside skills/CREDITS.md and skills/archify"
fi
archify_credit_hits=$(grep -c -F -e "$archify_url" "$HARNESS/skills/CREDITS.md")
[[ "$archify_credit_hits" == "1" ]] || fail "archify should have one CREDITS line, found $archify_credit_hits"
archify_line=$(grep -F -e "$archify_url" "$HARNESS/skills/CREDITS.md")
grep -q 'Apache-2.0' <<<"$archify_line" || fail "archify CREDITS line is missing the Apache-2.0 license"
grep -q -F -e "$archify_sha" <<<"$archify_line" || fail "archify CREDITS line is missing the pinned SHA"
grep -q -F -e "$archify_sha" "$HARNESS/skills/archify/SKILL.md" || fail "archify SKILL.md is missing the pinned SHA"
grep -q 'Never auto-update' "$HARNESS/skills/archify/SKILL.md" || fail "archify SKILL.md is missing the pin line"
pass "archify credit is pinned in skills/CREDITS.md and vendored under skills/archify"

echo "ALL PASS"
