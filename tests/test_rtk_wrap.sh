#!/usr/bin/env bash
# rtk-wrap runs the command as given, or through `rtk run` when rtk is on PATH.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
WRAP="$HARNESS/factory/bin/rtk-wrap"
tmp=$(mktemp -d /tmp/factory-harness-rtk.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

bare="$tmp/bare"
mkdir -p "$bare"
cat >"$bare/tool" <<'EOF'
#!/bin/sh
printf 'plain:%s\n' "$*"
exit 4
EOF
chmod +x "$bare/tool" "$WRAP"

set +e
plain=$(PATH="$bare:/bin:/usr/bin" "$WRAP" "$bare/tool" one two)
plain_code=$?
set -e
[[ "$plain_code" -eq 4 ]] || fail "absent rtk exit $plain_code: $plain"
[[ "$plain" == "plain:one two" ]] || fail "absent rtk changed output: $plain"
pass "without rtk the command runs unchanged"

cat >"$bare/rtk" <<'EOF'
#!/bin/sh
if [ "$1" != "run" ]; then
  printf 'rtk saw %s\n' "$1" >&2
  exit 9
fi
shift
printf 'filtered:%s\n' "$*"
exit 5
EOF
chmod +x "$bare/rtk"
set +e
filt=$(PATH="$bare:/bin:/usr/bin" "$WRAP" "$bare/tool" one two)
filt_code=$?
set -e
[[ "$filt_code" -eq 5 ]] || fail "fake rtk exit $filt_code: $filt"
[[ "$filt" == "filtered:$bare/tool one two" ]] || fail "fake rtk argv: $filt"
pass "with rtk the wrapper execs rtk run"

echo "ALL PASS"
