#!/usr/bin/env bash
# checks.sh checks the caller's tree: a job's linked worktree, not the checkout the
# script ships in. Real git repos and real `git worktree add` worktrees under /tmp.
# The gate, which runs the main checkout's checks.sh in the worktree, is run on them too.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d /tmp/factory-harness-wt.XXXXXX)
tmp=$(cd -P "$tmp" && pwd)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# make_main NAME EXIT: a main checkout with the check scripts, the gate, and tests/ok.sh exiting EXIT.
make_main() {
  local r="$tmp/$1"
  mkdir -p "$r/factory/bin" "$r/.harness" "$r/tests"
  cp "$HARNESS/factory/checks.sh" "$HARNESS/factory/check-patterns.sh" "$HARNESS/factory/check-proof.sh" "$HARNESS/factory/config.json" "$r/factory/"
  cp "$HARNESS/factory/bin/gate" "$HARNESS/factory/bin/portable.py" "$r/factory/bin/"
  cp "$HARNESS/.harness/banned-patterns.tsv" "$r/.harness/"
  printf '#!/bin/bash\necho "ok.sh from %s"\nexit %s\n' "$1" "$2" >"$r/tests/ok.sh"
  git -C "$r" init -q -b main
  git -C "$r" config core.autocrlf false
  git -C "$r" config user.email fixture@example.com
  git -C "$r" config user.name fixture
  git -C "$r" add factory .harness tests
  git -C "$r" commit -q -m base
  git -C "$r" update-ref refs/remotes/origin/main HEAD
}
# add_worktree NAME EXIT: a linked worktree on branch job whose tests/ok.sh exits EXIT; sets wt.
add_worktree() {
  wt="$tmp/$1-wt"
  git -C "$tmp/$1" worktree add -q -b job "$wt"
  printf '#!/bin/bash\necho "ok.sh from the worktree"\nexit %s\n' "$2" >"$wt/tests/ok.sh"
  git -C "$wt" commit -q -am "job change"
  mkdir -p "$tmp/$1/factory/jobs/001-wt/round-1"
  printf '{"id": "001-wt", "worktree": "%s", "round": 1}\n' "$wt" >"$tmp/$1/factory/jobs/001-wt/job.json"
}
# run_in DIR MAIN: run MAIN's checks.sh with DIR as the working directory; sets out and code.
run_in() {
  set +e
  out=$(cd "$1" && bash "$2/factory/checks.sh" 2>&1)
  code=$?
  set -e
}
gate() {
  set +e
  gate_out=$(python3 "$tmp/$1/factory/bin/gate" 001-wt 2>&1)
  gate_code=$?
  set -e
}

# A: main passes, the job's worktree fails.
make_main a 0
add_worktree a 1
run_in "$wt" "$tmp/a"
[[ "$code" -ne 0 ]] || fail "main's checks.sh passed a failing worktree: $out"
grep -q 'ok.sh from the worktree' <<<"$out" || fail "worktree's test did not run: $out"
grep -q 'ok.sh from a' <<<"$out" && fail "main's test ran instead of the worktree's: $out"
run_in "$wt/tests" "$tmp/a"
[[ "$code" -ne 0 ]] && grep -q 'ok.sh from the worktree' <<<"$out" || fail "from a subfolder the worktree was not checked: $code $out"
run_in "$tmp/a" "$tmp/a"
[[ "$code" -eq 0 ]] || fail "main's own checks failed on main: $out"
pass "main's checks.sh fails a failing worktree (and checks main when run in main)"

gate a
[[ "$gate_code" -ne 0 ]] && grep -q 'GATE: FAIL' <<<"$gate_out" || fail "gate passed a failing worktree: $gate_code $gate_out"
grep -q 'ok.sh from the worktree' "$tmp/a/factory/jobs/001-wt/round-1/checks.log" || fail "gate log lacks the worktree's test"
pass "gate fails a failing worktree"

# B: main fails, the job's worktree passes.
make_main b 1
add_worktree b 0
run_in "$wt" "$tmp/b"
[[ "$code" -eq 0 ]] || fail "main's checks.sh failed a passing worktree: $out"
grep -q 'ok.sh from the worktree' <<<"$out" || fail "worktree's test did not run: $out"
pass "main's checks.sh passes a passing worktree although main fails"

gate b
[[ "$gate_code" -eq 0 ]] && grep -q 'GATE: PASS' <<<"$gate_out" || fail "gate failed a passing worktree: $gate_code $gate_out"
grep -q 'Replication: reproduced' <<<"$gate_out" || fail "clean-checkout replay did not reproduce: $gate_out"
replay_log=$(sed -n '/## replay on clean checkout/,$p' "$tmp/b/factory/jobs/001-wt/round-1/checks.log")
grep -q 'ok.sh from the worktree' <<<"$replay_log" || fail "replay did not run the job commit's test: $replay_log"
pass "gate passes a passing worktree and the clean-checkout replay runs the job commit's tests"

# The nested-run guard keys on the checked tree: a test in the worktree that calls checks.sh again
# does not re-run the suite, while a run on another tree still happens.
make_main c 0
add_worktree c 0
cat >"$wt/tests/re.sh" <<EOF
#!/bin/bash
printf 'x\n' >>"$tmp/hits"
bash "$tmp/c/factory/checks.sh"
EOF
run_in "$wt" "$tmp/c"
[[ "$code" -eq 0 ]] || fail "re-entry fixture failed: $out"
[[ "$(wc -l <"$tmp/hits" | tr -d ' ')" == "1" ]] || fail "nested run in the same worktree re-ran the suite"
pass "nested checks.sh on the same worktree does not re-run"

echo "ALL PASS"
