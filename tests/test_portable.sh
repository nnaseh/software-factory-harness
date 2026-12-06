#!/usr/bin/env bash
# portable.py locking, and check-instruction-files.sh hashing without shasum.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d "${TMPDIR:-/tmp}/factory-harness-portable.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# (a) a second lock_exclusive waits until the first holder exits.
cat >"$tmp/hold.py" <<'PY'
import sys, time
sys.path.insert(0, sys.argv[1])
from portable import lock_exclusive
f = open(sys.argv[2], "a+")
lock_exclusive(f)
t = time.monotonic()
if sys.argv[3] == "hold":
    open(sys.argv[2] + ".held", "w").close()
    time.sleep(1)  # harness-allow: fixture hold time, the test asserts the second locker waited for it
print(f"{sys.argv[3]} {t:.3f}", flush=True)
PY
lockf="$tmp/.lock"
python3 "$tmp/hold.py" "$HARNESS/factory/bin" "$lockf" hold >"$tmp/a.out" &
for _ in $(seq 100); do [[ -e "$lockf.held" ]] && break; sleep 0.05; done
[[ -e "$lockf.held" ]] || fail "first holder never locked"
start=$(python3 -c 'import time; print(time.monotonic())')
python3 "$tmp/hold.py" "$HARNESS/factory/bin" "$lockf" wait >"$tmp/b.out"
wait
python3 - "$start" "$tmp/b.out" <<'PY' || fail "second lock did not wait for the first"
import sys
start = float(sys.argv[1]); got = float(open(sys.argv[2]).read().split()[1])
assert got - start >= 0.5, (start, got)
PY
pass "lock_exclusive excludes a second process"

# (b) the tree digest matches an independent computation.
fix="$tmp/fix"
mkdir -p "$fix/.claude"
printf 'agents\n' >"$fix/AGENTS.md"
printf '{}\n' >"$fix/.claude/settings.json"
printf 'x\n' >"$fix/other.txt"
want=$(python3 - "$fix" <<'PY'
import hashlib, sys
d = sys.argv[1]
rows = ""
for rel in sorted([".claude/settings.json", "AGENTS.md"]):
    h = hashlib.sha256(open(f"{d}/{rel}", "rb").read()).hexdigest()
    rows += f"{rel} {h}  {rel}\n"
print(hashlib.sha256(rows.encode()).hexdigest())
PY
)
want=${want//$'\r'/}
got=$(bash "$HARNESS/factory/check-instruction-files.sh" --hash "$fix")
[[ "$got" == "$want" ]] || fail "digest $got != $want"
pass "--hash matches an independent digest"

# (c) same digest when shasum is hidden from PATH.
# Git Bash: a linked bash.exe cannot find its DLLs under a bare PATH, so stop here.
case "$(uname -s)" in MSYS*|MINGW*|CYGWIN*) echo "ALL PASS"; exit 0 ;; esac
bare() { # bare <dir> <cmd>...: a PATH dir linking only the named commands
  local d=$1 c p; shift
  mkdir "$d"
  for c in bash sh find sed sort awk cat dirname env printf "$@"; do
    p=$(command -v "$c" 2>/dev/null || true)
    [[ "$p" == /* ]] && ln -s "$p" "$d/$c"
  done
  return 0
}
bare "$tmp/nb" sha256sum
if [[ -e "$tmp/nb/sha256sum" ]]; then
  got2=$(PATH="$tmp/nb" "$tmp/nb/bash" "$HARNESS/factory/check-instruction-files.sh" --hash "$fix")
  [[ "$got2" == "$want" ]] || fail "sha256sum digest $got2 != $want"
  pass "--hash works with sha256sum and no shasum"
else
  echo "SKIP: no sha256sum on this machine; the sha256sum branch is not exercised"
fi

bare "$tmp/np" python3 python
got3=$(PATH="$tmp/np" "$tmp/np/bash" "$HARNESS/factory/check-instruction-files.sh" --hash "$fix")
[[ "$got3" == "$want" ]] || fail "python digest $got3 != $want"
pass "--hash falls back to python without shasum or sha256sum"

# (d) no hasher at all: fail, and print no digest.
bare "$tmp/nh"
if got4=$(PATH="$tmp/nh" "$tmp/nh/bash" "$HARNESS/factory/check-instruction-files.sh" --hash "$fix" 2>/dev/null); then
  fail "--hash succeeded with no hasher: $got4"
fi
[[ -z "$got4" ]] || fail "--hash printed a digest with no hasher: $got4"
pass "--hash fails closed with no hasher"

# (e) link_ok in verify_harness.py accepts only a real symlink off Windows.
# Exec just the function: importing the module runs every harness check.
python3 - "$HARNESS/tools/verify_harness.py" "$tmp/lk" <<'PY' || fail "link_ok is not strict on POSIX"
import ast, os, platform, shutil, subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]).parents[1] / "factory" / "bin"))
from portable import symlinks_off
tree = ast.parse(open(sys.argv[1]).read())
fn = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == "link_ok")
ns = {"os": os, "platform": platform, "symlinks_off": symlinks_off}
exec(compile(ast.Module(body=[fn], type_ignores=[]), sys.argv[1], "exec"), ns)
link_ok = ns["link_ok"]
d = Path(sys.argv[2]); canon = d / "skills" / "x"; canon.mkdir(parents=True)
(canon / "SKILL.md").write_text("x\n")
(d / "links").mkdir()
good = d / "links" / "good"; good.symlink_to("../skills/x")
assert link_ok(good, "../skills/x", canon)
copied = d / "links" / "copied"; shutil.copytree(canon, copied)
assert not link_ok(copied, "../skills/x", canon)
text = d / "links" / "text"; text.write_text("../skills/x\n")
assert not link_ok(text, "../skills/x", canon)
# A checkout with core.symlinks=false is the one exception.
subprocess.run(["git", "init", "-q", str(d)], check=True)
subprocess.run(["git", "-C", str(d), "config", "core.symlinks", "false"], check=True)
assert link_ok(text, "../skills/x", canon)
assert not link_ok(text, "../skills/y", canon)
PY
pass "link_ok rejects copies and text stand-ins off Windows unless core.symlinks=false"

echo "ALL PASS"
