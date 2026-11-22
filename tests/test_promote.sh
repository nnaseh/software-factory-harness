#!/usr/bin/env bash
# Lesson promotion. An id seen twice is printed. An id seen once is not.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
PROMOTE="$HARNESS/factory/promote-lessons.sh"
tmp=$(mktemp -d /tmp/factory-harness-promote.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

log="$tmp/findings.log"
cat >"$log" <<'EOF'
# id	timestamp	source	summary
once-only	2026-11-22T00:00:00Z	review-code.md	seen one time
repeated	2026-11-22T00:00:01Z	review-code.md	first time
repeated	2026-11-22T00:00:02Z	review-ui.md	second time
EOF
sum_before=$(cksum "$log")
out=$(bash "$PROMOTE" "$log")
sum_after=$(cksum "$log")
[[ "$sum_before" == "$sum_after" ]] || fail "promote edited the log"
grep -q $'repeated\t2\tmake this a check' <<<"$out" || fail "repeated id was not promoted: $out"
if grep -q 'once-only' <<<"$out"; then
  fail "id seen once was promoted: $out"
fi
pass "id seen twice is promoted and id seen once is not"

echo "ALL PASS"
