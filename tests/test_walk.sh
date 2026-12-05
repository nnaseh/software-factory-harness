#!/usr/bin/env bash
# Walk check: AGENTS.md and CONTEXT.md contracts in a staged workspace.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
WALK="$HARNESS/factory/check-walk.sh"
export PYTHONDONTWRITEBYTECODE=1

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

[[ -f "$WALK" ]] || fail "factory/check-walk.sh is missing"
bash -n "$WALK"

tmp=$(mktemp -d /tmp/factory-harness-walk.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

ok="$tmp/ok"
mkdir -p "$ok/01-plan" "$ok/_shared"
cat >"$ok/AGENTS.md" <<'MD'
# Walk ok

Start at [plan](01-plan/CONTEXT.md).

@01-plan/CONTEXT.md
MD
cat >"$ok/01-plan/CONTEXT.md" <<'MD'
# Plan

## Inputs

- Reference (every run): `../_shared/rules.md`

## Process

1. Read the rules.

## Outputs

- `later/`
MD
printf '# rules\n' >"$ok/_shared/rules.md"

set +e
ok_out=$(bash "$WALK" "$ok" 2>&1)
ok_code=$?
set -e
[[ "$ok_code" -eq 0 ]] || fail "good workspace failed: $ok_out"
printf '%s\n' "$ok_out" | grep -q 'later/' || fail "missing output dir was not a warning: $ok_out"
printf '%s\n' "$ok_out" | grep -q 'warning' || fail "missing output dir was not a warning: $ok_out"
if printf '%s\n' "$ok_out" | grep -q 'missing link'; then
  fail "good workspace reported a broken link: $ok_out"
fi
pass "good workspace passes and warns on a future output directory"

broken="$tmp/broken"
mkdir -p "$broken/01-plan"
cat >"$broken/AGENTS.md" <<'MD'
# Walk broken

Start at [plan](01-plan/CONTEXT.md).
MD
cat >"$broken/01-plan/CONTEXT.md" <<'MD'
# Plan

See [missing](../no-such.md).

## Inputs

- Reference (every run): `../rules.md`
MD
printf '# rules\n' >"$broken/rules.md"

set +e
bad_out=$(bash "$WALK" "$broken" 2>&1)
bad_code=$?
set -e
[[ "$bad_code" -ne 0 ]] || fail "broken link was accepted: $bad_out"
printf '%s\n' "$bad_out" | grep -q 'no-such.md' || fail "broken run did not name the missing path: $bad_out"
pass "broken link fails and names the path"

empty="$tmp/empty"
mkdir -p "$empty"
printf '# no agents file\n' >"$empty/README.md"
set +e
miss_out=$(bash "$WALK" "$empty" 2>&1)
miss_code=$?
set -e
[[ "$miss_code" -ne 0 ]] || fail "missing AGENTS.md was accepted: $miss_out"
printf '%s\n' "$miss_out" | grep -q 'AGENTS.md is missing' || fail "missing AGENTS.md message: $miss_out"
pass "missing AGENTS.md fails"

sample="$tmp/sample"
mkdir -p "$sample"
cp -R "$HARNESS/skills/workspace-architect/templates/." "$sample/"
set +e
sample_out=$(bash "$WALK" "$sample" 2>&1)
sample_code=$?
set -e
[[ "$sample_code" -eq 0 ]] || fail "template sample failed: $sample_out"
[[ -z "$sample_out" ]] || fail "template sample printed: $sample_out"
pass "workspace template sample passes"

echo "ALL PASS"
