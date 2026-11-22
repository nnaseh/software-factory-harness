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
pass "metrics counted 4 commits, 1 merged PR, 1 revert, rate 0.250"

echo "ALL PASS"
