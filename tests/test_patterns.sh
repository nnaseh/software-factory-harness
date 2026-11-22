#!/usr/bin/env bash
# Banned-pattern gate. Fixtures live under /tmp. Does not edit the harness.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
CHECK="$HARNESS/factory/check-patterns.sh"
DEBT="$HARNESS/factory/list-pattern-debt.sh"
tmp=$(mktemp -d /tmp/factory-harness-patterns.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

git_id() {
  git -C "$1" config user.email fixture@example.com
  git -C "$1" config user.name fixture
}

write_bad() {
  python3 - "$1" <<'PY'
import sys
path = sys.argv[1]
sleep = "time." + "sleep" + "(1)"
todo = "TODO" + " hack"
skip = "it.skip" + "("
text = "import time\ndef f():\n    " + sleep + "\n# " + todo + "\n" + skip + "function() {})\n"
open(path, "w").write(text)
PY
}

# A clean diff passes, including when the base already has a match.
good="$tmp/good"
mkdir -p "$good"
git -C "$good" init -b main >/dev/null
git_id "$good"
write_bad "$good/legacy.py"
git -C "$good" add legacy.py
git -C "$good" commit -m "base already has a match" >/dev/null
git -C "$good" checkout -b job >/dev/null
printf 'def ready():\n    return True\n' >"$good/ok.py"
git -C "$good" add ok.py
git -C "$good" commit -m "clean change" >/dev/null
before=$(cksum "$good/ok.py" "$good/legacy.py")
set +e
good_out=$(cd "$good" && bash "$CHECK" 2>&1)
good_code=$?
set -e
[[ "$good_code" -eq 0 ]] || fail "clean diff failed: $good_out"
[[ -z "$good_out" ]] || fail "clean diff printed: $good_out"
after=$(cksum "$good/ok.py" "$good/legacy.py")
[[ "$before" == "$after" ]] || fail "clean scan edited files"
pass "clean diff passes and does not edit files"

# A diff that adds a match fails and prints the guidance.
bad="$tmp/bad"
mkdir -p "$bad"
git -C "$bad" init -b main >/dev/null
git_id "$bad"
printf 'def ready():\n    return True\n' >"$bad/ok.py"
git -C "$bad" add ok.py
git -C "$bad" commit -m "base" >/dev/null
git -C "$bad" checkout -b job >/dev/null
write_bad "$bad/bad.py"
git -C "$bad" add bad.py
git -C "$bad" commit -m "add a match" >/dev/null
sum_before=$(cksum "$bad/bad.py")
set +e
bad_out=$(cd "$bad" && bash "$CHECK" 2>&1)
bad_code=$?
set -e
[[ "$bad_code" -eq 1 ]] || fail "bad diff exited $bad_code: $bad_out"
grep -q 'Do not use a sleep or a timer' <<<"$bad_out" || fail "missing sleep guidance: $bad_out"
grep -q 'Do not leave a TODO hack' <<<"$bad_out" || fail "missing TODO guidance: $bad_out"
grep -q 'Do not disable a test' <<<"$bad_out" || fail "missing skip guidance: $bad_out"
sum_after=$(cksum "$bad/bad.py")
[[ "$sum_before" == "$sum_after" ]] || fail "failing scan edited bad.py"
pass "bad diff fails with each guidance message"

set +e
debt_out=$(cd "$bad" && bash "$DEBT" 2>&1)
debt_code=$?
set -e
[[ "$debt_code" -eq 0 ]] || fail "debt list exited $debt_code: $debt_out"
grep -q 'pattern-debt:' <<<"$debt_out" || fail "debt list missed the match: $debt_out"
grep -q 'list only, no files edited' <<<"$debt_out" || fail "debt list did not say it is read-only"
[[ -z "$(git -C "$bad" status --porcelain)" ]] || fail "debt list dirtied the repo"
pass "debt list is read-only and reports existing matches"

set +e
gate_out=$(cd "$bad" && bash "$HARNESS/factory/checks.sh" 2>&1)
gate_code=$?
set -e
[[ "$gate_code" -ne 0 ]] || fail "checks.sh passed a banned diff"
grep -q 'banned-pattern:' <<<"$gate_out" || fail "checks.sh hid the pattern failure: $gate_out"
pass "checks.sh runs the pattern gate"

echo "ALL PASS"
