#!/usr/bin/env bash
# Walk test: AGENTS.md and CONTEXT.md contracts must resolve in an ICM workspace.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
WALK="$HARNESS/factory/check-walk.sh"
export PYTHONDONTWRITEBYTECODE=1

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

[[ -x "$WALK" ]] || fail "factory/check-walk.sh is missing or not executable"
[[ -f "$HARNESS/skills/icm-architect/scripts/links.py" ]] || fail "vendored links.py is missing"
[[ -f "$HARNESS/skills/icm-architect/LICENSE" ]] || fail "vendored LICENSE is missing"
grep -q 'MIT License' "$HARNESS/skills/icm-architect/LICENSE" || fail "LICENSE is not MIT"
grep -q '8bc2f5610d3843b3ffa31a142effe6b6337fef3c' "$HARNESS/skills/CREDITS.md" || fail "CREDITS.md missing pin SHA"
grep -q 'github.com/RinDig/icm-architect' "$HARNESS/skills/CREDITS.md" || fail "CREDITS.md missing upstream URL"
grep -q 'pending' "$HARNESS/skills/CREDITS.md" || fail "CREDITS.md should note the pending fork"

tmp=$(mktemp -d /tmp/factory-harness-walk.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

ok="$tmp/ok"
mkdir -p "$ok/01_plan" "$ok/_shared"
cat >"$ok/AGENTS.md" <<'MD'
# walk-ok

Start at [plan](01_plan/CONTEXT.md).
MD
cat >"$ok/01_plan/CONTEXT.md" <<'MD'
# plan

## Inputs
- Reference (every run): `_shared/rules.md`

## Outputs
- `note.md` -> `output/`
MD
printf '# rules\n' >"$ok/_shared/rules.md"

set +e
ok_out=$(bash "$WALK" "$ok" 2>&1)
ok_code=$?
set -e
[[ "$ok_code" -eq 0 ]] || fail "good workspace failed: $ok_out"
pass "good AGENTS.md and CONTEXT.md contracts pass"

broken="$tmp/broken"
mkdir -p "$broken/01_plan"
cat >"$broken/AGENTS.md" <<'MD'
# walk-broken

Start at [plan](01_plan/CONTEXT.md).
MD
cat >"$broken/01_plan/CONTEXT.md" <<'MD'
# plan

See also [missing](../no-such.md).

## Inputs
- Reference (every run): `_shared/rules.md`
MD

set +e
bad_out=$(bash "$WALK" "$broken" 2>&1)
bad_code=$?
set -e
[[ "$bad_code" -ne 0 ]] || fail "broken link was accepted: $bad_out"
printf '%s\n' "$bad_out" | grep -q 'no-such.md' || fail "broken run did not name the missing path: $bad_out"
pass "broken CONTEXT.md link fails"

empty="$tmp/empty"
mkdir -p "$empty"
printf '# no agents file\n' >"$empty/README.md"
set +e
miss_out=$(bash "$WALK" "$empty" 2>&1)
miss_code=$?
set -e
[[ "$miss_code" -ne 0 ]] || fail "missing AGENTS.md was accepted: $miss_out"
printf '%s\n' "$miss_out" | grep -q 'AGENTS.md is missing' || fail "missing AGENTS.md message wrong: $miss_out"
pass "missing AGENTS.md fails"

echo "ALL PASS"
