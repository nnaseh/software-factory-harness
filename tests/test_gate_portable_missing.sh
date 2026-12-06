#!/usr/bin/env bash
# gate and job without portable.py next to them: exit non-zero with one stderr line
# naming portable.py, never pass paths through unconverted, never a traceback.
# GATE_SRC_DIR (optional) points at another factory/bin to test; GATE_SRC_REF=<git ref>
# (optional) tests that commit's gate, job and portable.py, e.g. to show the old gate fails.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
. "$HARNESS/tests/lib.sh"
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d /tmp/factory-harness-portable-missing.XXXXXX)
tmp=$(cd -P "$tmp" && pwd)
trap 'rm -rf "$tmp"' EXIT
if [[ -n "${GATE_SRC_REF:-}" ]]; then
  mkdir "$tmp/src"
  for f in gate job portable.py; do git -C "$HARNESS" show "$GATE_SRC_REF:factory/bin/$f" >"$tmp/src/$f"; done
  export GATE_SRC_DIR="$tmp/src"
fi
SRC="${GATE_SRC_DIR:-$HARNESS/factory/bin}"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# setup ROOT: a git repo whose gate passes (checks.sh exits 0, no replay) with a hook transcript.
setup() {
  local root="$1"
  mkdir -p "$root/factory/jobs/001-job/round-1"
  copy_gate "$root/factory/bin"
  cp "$SRC/job" "$root/factory/bin/job"
  printf '#!/usr/bin/env bash\necho checks ok\nexit 0\n' >"$root/factory/checks.sh"
  python3 - "$root" "$HARNESS/factory/config.json" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
cfg = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
cfg["replication_gate"] = False
cfg["protected_paths"] = []
(root / "factory/config.json").write_text(json.dumps(cfg), encoding="utf-8")
(root / "factory/jobs/001-job/job.json").write_text(json.dumps({"worktree": str(root), "round": 1}))
(root / "transcript.jsonl").write_text(json.dumps({"message": {"content": "Job: 001-job. Build."}}) + "\n")
PY
  git -C "$root" init -q -b main
  git -C "$root" config core.autocrlf false
  git -C "$root" config user.email fixture@example.com
  git -C "$root" config user.name fixture
  git -C "$root" add factory/checks.sh
  git -C "$root" commit -q -m base
  git -C "$root" update-ref refs/remotes/origin/main HEAD
}

# run NAME ROOT ARGS...: run a factory/bin script; sets out (stdout+stderr), err (stderr), code.
run() {
  local name="$1" root="$2"
  shift 2
  set +e
  out=$(python3 "$root/factory/bin/$name" "$@" <"$tmp/stdin" 2>"$tmp/err")
  code=$?
  set -e
  err=$(cat "$tmp/err")
  out="$out$err"
}

msg='portable.py is missing'

ok="$tmp/ok"
setup "$ok"
printf '{"agent_transcript_path": "%s/transcript.jsonl"}\n' "$ok" >"$tmp/stdin"

# Positive: with portable.py present no such message, and the gate runs normally.
run gate "$ok" 001-job
[[ "$code" -eq 0 ]] && grep -q 'GATE: PASS' <<<"$out" || fail "fixture gate did not pass with portable.py: $code $out"
grep -q "$msg" <<<"$out" && fail "gate named portable.py although it is present: $out"
run gate "$ok" --hook
[[ "$code" -eq 0 ]] || fail "fixture gate --hook did not pass with portable.py: $code $out"
grep -q "$msg" <<<"$out" && fail "gate --hook named portable.py although it is present: $out"
HARNESS_FACTORY_ROOT="$ok" run job "$ok" flow --help
[[ "$code" -eq 0 ]] || fail "fixture job did not run with portable.py: $code $out"
grep -q "$msg" <<<"$out" && fail "job named portable.py although it is present: $out"
pass "with portable.py present gate, gate --hook and job run without the message"

rm "$ok/factory/bin/portable.py"
expect="$ok/factory/bin/portable.py"

# True when TEXT names WANT. Git Bash pwd and Windows Python spell one file as
# /tmp/..., C:\Users\...\Temp\..., or C:/Users/.../Temp/...
names_path() {
  local text=$1 want=$2 alt
  grep -qF -- "$want" <<<"$text" && return 0
  if command -v cygpath >/dev/null 2>&1; then
    alt=$(cygpath -w "$want" 2>/dev/null || true)
    alt=${alt%$'\r'}
    [[ -n "$alt" ]] && grep -qF -- "$alt" <<<"$text" && return 0
    alt=$(cygpath -m "$want" 2>/dev/null || true)
    alt=${alt%$'\r'}
    [[ -n "$alt" ]] && grep -qF -- "$alt" <<<"$text" && return 0
  fi
  # Separators and drive-letter case only. The path itself must still be the one we removed.
  local folded wantfold
  folded=$(printf '%s' "$text" | tr '\\' '/' | tr '[:upper:]' '[:lower:]')
  wantfold=$(printf '%s' "$want" | tr '\\' '/' | tr '[:upper:]' '[:lower:]')
  grep -qF -- "$wantfold" <<<"$folded"
}

# check WHAT: missing-portable failure in $code/$err/$out.
check() {
  [[ "$code" -ne 0 ]] || fail "$1 exited 0 without portable.py: $out"
  grep -q "$msg" <<<"$err" || fail "$1 stderr does not name portable.py: $err"
  names_path "$err" "$expect" || fail "$1 stderr does not say where portable.py was expected: $err"
  [[ "$(printf '%s\n' "$err" | grep -c .)" -eq 1 ]] || fail "$1 stderr is not one line: $err"
  grep -q 'Traceback' <<<"$out" && fail "$1 printed a traceback: $out"
  grep -q 'GATE:' <<<"$out" && fail "$1 gave a verdict without portable.py: $out"
  return 0
}

run gate "$ok" 001-job
check "gate"
pass "gate without portable.py fails loudly (exit $code)"

run gate "$ok" --hook
check "gate --hook"
[[ "$code" -eq 2 ]] || fail "gate --hook without portable.py exited $code, not 2 (block): $out"
pass "gate --hook without portable.py blocks with exit 2"

HARNESS_FACTORY_ROOT="$ok" run job "$ok" flow --help
check "job"
pass "job without portable.py fails loudly (exit $code)"

# Every test copies the gate through copy_gate, so portable.py always travels with it.
bare=$(grep -nE '(^|[^[:alnum:]_])cp[[:space:]].*(factory/bin/gate|GATE_SRC)' "$HARNESS"/tests/*.sh || true)
[[ -z "$bare" ]] || fail "tests copy the gate without copy_gate: $bare"
pass "no test copies factory/bin/gate with a bare cp"

echo "ALL PASS"
