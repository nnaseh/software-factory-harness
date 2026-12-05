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
filt=$(RTK_WRAP_UNAME=Linux PATH="$bare:/bin:/usr/bin" "$WRAP" "$bare/tool" one two)
filt_code=$?
set -e
[[ "$filt_code" -eq 5 ]] || fail "fake rtk exit $filt_code: $filt"
[[ "$filt" == "filtered:$bare/tool one two" ]] || fail "fake rtk argv: $filt"
pass "with rtk the wrapper execs rtk run"

# Simulated Windows: rtk cannot exec #! scripts, so those run directly; native programs still go through rtk.
cp "$bare/tool" "$bare/prog.EXE"
win() { RTK_WRAP_UNAME=MINGW64_NT-10.0 PATH="$bare:/bin:/usr/bin" "$WRAP" "$@"; }
set +e
direct=$(win "$bare/tool" one two); direct_code=$?
named=$(win tool one two); named_code=$?
native=$(win "$bare/prog.EXE" one); native_code=$?
# Git Bash: `command -v bash` prints /usr/bin/bash while the file on disk is bash.exe.
cp "$bare/tool" "$bare/natv"; cp "$bare/tool" "$bare/natv.exe"
sibling=$(win natv one); sibling_code=$?
set -e
[[ "$sibling_code" -eq 5 && "$sibling" == "filtered:natv one" ]] || fail "windows name with a .exe sibling skipped rtk: $sibling_code $sibling"
[[ "$direct_code" -eq 4 && "$direct" == "plain:one two" ]] || fail "windows script path went through rtk: $direct_code $direct"
[[ "$named_code" -eq 4 && "$named" == "plain:one two" ]] || fail "windows script on PATH went through rtk: $named_code $named"
[[ "$native_code" -eq 5 && "$native" == "filtered:$bare/prog.EXE one" ]] || fail "windows .exe skipped rtk: $native_code $native"
pass "on Windows scripts bypass rtk and native programs keep it"

echo "ALL PASS"
