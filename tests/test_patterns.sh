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
  git -C "$1" config core.autocrlf false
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
# harness-allow: asserts the guidance message text, which holds the banned words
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

# Windows Python ends lines with \r\n. A python3 that does the same must not hide the base branch.
crlf="$tmp/crlf"
mkdir -p "$crlf"
cat >"$crlf/python3" <<SH
#!/bin/bash
set -o pipefail
"$(command -v python3)" "\$@" | awk '{ printf "%s\r\n", \$0 }'
SH
chmod +x "$crlf/python3"
mkdir -p "$bad/factory"
printf '{"base_branch": "main"}\n' >"$bad/factory/config.json"
set +e
crlf_out=$(cd "$bad" && env -u HARNESS_BASE_BRANCH PATH="$crlf:$PATH" bash "$CHECK" 2>&1)
crlf_code=$?
set -e
rm -rf "$bad/factory"
[[ "$crlf_code" -eq 1 ]] || fail "CRLF python3 output hid the base and passed: $crlf_code $crlf_out"
grep -q 'Do not use a sleep or a timer' <<<"$crlf_out" || fail "CRLF run missed the pattern: $crlf_out"
pass "base_branch read through a CRLF python3 still finds the banned pattern"

# A missing base fails loudly; HARNESS_BASE_BRANCH names another one; a lone root commit is scanned whole.
trunk="$tmp/trunk"
mkdir -p "$trunk"
git -C "$trunk" init -q -b trunk
git_id "$trunk"
printf 'x\n' >"$trunk/a.txt"
git -C "$trunk" add a.txt
git -C "$trunk" commit -q -m base
git -C "$trunk" checkout -q -b job
write_bad "$trunk/bad.py"
git -C "$trunk" add bad.py
git -C "$trunk" commit -q -m "add a match"
set +e
nobase_out=$(cd "$trunk" && env -u HARNESS_BASE_BRANCH bash "$CHECK" 2>&1)
nobase_code=$?
set -e
[[ "$nobase_code" -eq 1 ]] || fail "missing base was a pass: $nobase_code $nobase_out"
grep -q "base branch 'main' not found" <<<"$nobase_out" || fail "missing base message: $nobase_out"
grep -q 'HARNESS_BASE_BRANCH' <<<"$nobase_out" || fail "missing base message does not name the override: $nobase_out"
set +e
named_out=$(cd "$trunk" && HARNESS_BASE_BRANCH=trunk bash "$CHECK" 2>&1)
named_code=$?
set -e
[[ "$named_code" -eq 1 ]] && grep -q 'Do not use a sleep or a timer' <<<"$named_out" || fail "HARNESS_BASE_BRANCH=trunk: $named_code $named_out"
pass "no main and no origin/main fails clearly; HARNESS_BASE_BRANCH picks the base"

root1="$tmp/root1"
mkdir -p "$root1"
git -C "$root1" init -q -b trunk
git_id "$root1"
write_bad "$root1/bad.py"
git -C "$root1" add bad.py
git -C "$root1" commit -q -m "only commit"
set +e
root1_out=$(cd "$root1" && env -u HARNESS_BASE_BRANCH bash "$CHECK" 2>&1)
root1_code=$?
set -e
[[ "$root1_code" -eq 1 ]] && grep -q 'banned-pattern: bad.py' <<<"$root1_out" || fail "single root commit, no base: $root1_code $root1_out"
pass "with no base and one root commit, every tracked file is scanned"

# A shallow clone hides HEAD^: that is a missing base, not a one-commit repo.
git clone -q --depth 1 "file://$trunk" "$tmp/shallow" 2>/dev/null
set +e
shallow_out=$(cd "$tmp/shallow" && env -u HARNESS_BASE_BRANCH bash "$CHECK" 2>&1)
shallow_code=$?
set -e
[[ "$shallow_code" -eq 1 ]] || fail "shallow clone with no base exited $shallow_code: $shallow_out"
grep -q 'shallow clone' <<<"$shallow_out" && grep -q 'fetch' <<<"$shallow_out" || fail "shallow clone message: $shallow_out"
grep -q 'banned-pattern:' <<<"$shallow_out" && fail "shallow clone was scanned as a one-commit repo: $shallow_out"
pass "a shallow clone with no base fails with the fetch hint instead of scanning everything"

echo "ALL PASS"
