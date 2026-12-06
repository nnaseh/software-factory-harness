#!/usr/bin/env bash
# Quality metric on a temp repo. Read-only.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
METRICS="$HARNESS/factory/metrics.sh"
tmp=$(mktemp -d /tmp/factory-harness-metrics.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

repo="$tmp/repo"
mkdir -p "$repo"
git -C "$repo" init -b main >/dev/null
git -C "$repo" config core.autocrlf false
git -C "$repo" config user.email fixture@example.com
git -C "$repo" config user.name fixture
echo one >"$repo/a.txt"
git -C "$repo" add a.txt
git -C "$repo" commit -m "add one" >/dev/null
echo two >"$repo/b.txt"
git -C "$repo" add b.txt
git -C "$repo" commit -m "add two" >/dev/null
echo three >"$repo/c.txt"
git -C "$repo" add c.txt
git -C "$repo" commit -m "Merge pull request #7 from local/feature" >/dev/null
echo four >"$repo/d.txt"
git -C "$repo" add d.txt
git -C "$repo" commit -m 'Revert "add two"' >/dev/null

before=$(git -C "$repo" status --porcelain)
before_head=$(git -C "$repo" rev-parse HEAD)
out=$(cd "$repo" && bash "$METRICS" "30 days")
after=$(git -C "$repo" status --porcelain)
after_head=$(git -C "$repo" rev-parse HEAD)
[[ "$before" == "$after" && "$before_head" == "$after_head" ]] || fail "metrics changed the repo"
grep -q 'commits: 4' <<<"$out" || fail "commit count: $out"
grep -q 'merged_prs: 1' <<<"$out" || fail "merged PR count: $out"
grep -q 'reverts: 1' <<<"$out" || fail "revert count: $out"
grep -q 'revert_rate: 0.250' <<<"$out" || fail "revert rate: $out"
grep -q 'merged_pr_or_commits: 1 merged PRs' <<<"$out" || fail "merged-or-commit line: $out"
grep -q 'tokens: unavailable (not reported by CLI)' <<<"$out" || fail "missing unavailable tokens: $out"
pass "metrics counted 4 commits, 1 merged PR, 1 revert, rate 0.250"

# "all" leaves the --since array empty; bash 3.2 (/bin/bash on macOS) under set -u must not abort on it.
sh_bin=/bin/bash
[[ -x "$sh_bin" ]] || sh_bin=bash
all_out=$(cd "$repo" && "$sh_bin" "$METRICS" all 2>&1) || fail "metrics all failed under $sh_bin: $all_out"
grep -q 'window: all' <<<"$all_out" && grep -q 'commits: 4' <<<"$all_out" || fail "metrics all output: $all_out"
pass "metrics all works with an empty --since list under $sh_bin"

mkdir -p "$repo/factory/jobs/001-demo" "$repo/factory/jobs/002-plain"
printf '%s\n' '{"ok":true}' >"$repo/factory/jobs/002-plain/worker.log"
none=$(cd "$repo" && bash "$METRICS" "30 days")
grep -q 'tokens: unavailable (not reported by CLI)' <<<"$none" || fail "log without token fields was counted: $none"
cat >"$repo/factory/jobs/001-demo/worker.log" <<'EOF'
{"type":"assistant","message":{"usage":{"input_tokens":100,"output_tokens":50}}}
{"type":"result","usage":{"input_tokens":11,"output_tokens":7}}
EOF
reported=$(cd "$repo" && bash "$METRICS" "30 days")
grep -q 'tokens: 001-demo input=11 output=7' <<<"$reported" || fail "result tokens not recorded: $reported"
grep -q 'input=100' <<<"$reported" && fail "message usage was added to the result: $reported"
grep -q 'tokens: unavailable' <<<"$reported" && fail "unavailable printed beside a real count: $reported"
pass "metrics records reported tokens and does not invent them"

echo "ALL PASS"
