#!/usr/bin/env bash
# gate --hook: a repeat stop after failed checks still blocks.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
GATE_SRC="$HARNESS/factory/bin/gate"
tmp=$(mktemp -d /tmp/factory-harness-gate-hook.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

setup() {
  local root="$1"
  local checks="$2"
  mkdir -p "$root/factory/bin" "$root/factory/jobs/001-job"
  cp "$GATE_SRC" "$HARNESS/factory/bin/portable.py" "$root/factory/bin/"
  cp "$HARNESS/factory/config.json" "$root/factory/config.json"
  chmod +x "$root/factory/bin/gate"
  printf '%s\n' "$checks" >"$root/factory/checks.sh"
  chmod +x "$root/factory/checks.sh"
  python3 - "$root" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
(root / "factory/jobs/001-job/job.json").write_text(json.dumps({
    "worktree": str(root),
    "round": 1,
}))
(root / "transcript.jsonl").write_text(json.dumps({
    "message": {"content": "Job: 001-job. Build the change."},
}) + "\n")
PY
}

run_hook() {
  local root="$1"
  local event="$2"
  python3 "$root/factory/bin/gate" --hook <<<"$event"
}

failing="$tmp/fail"
setup "$failing" $'#!/usr/bin/env bash\necho checks failed\nexit 7\n'
# Spelled by bash (/tmp/... in Git Bash), as a hook event may be; the gate must still open it.
event_first=$(printf '{"agent_transcript_path": "%s/transcript.jsonl"}' "$failing")
event_again=$(python3 - "$failing" <<'PY'
import json, sys
print(json.dumps({
    "agent_transcript_path": sys.argv[1] + "/transcript.jsonl",
    "stop_hook_active": True,
}))
PY
)

set +e
first_out=$(run_hook "$failing" "$event_first" 2>&1)
first_code=$?
set -e
[[ "$first_code" -eq 2 ]] || fail "first failing stop exited $first_code: $first_out"
grep -q 'factory/checks.sh fails' <<<"$first_out" || fail "first stop omitted the failure: $first_out"
grep -q 'exit 7' <<<"$first_out" || fail "first stop omitted the exit: $first_out"
pass "a failing first stop exits 2"

set +e
again_out=$(run_hook "$failing" "$event_again" 2>&1)
again_code=$?
set -e
[[ "$again_code" -eq 2 ]] || fail "repeat stop after failure exited $again_code: $again_out"
grep -q 'factory/checks.sh fails' <<<"$again_out" || fail "repeat stop omitted the failure: $again_out"
grep -q 'exit 7' <<<"$again_out" || fail "repeat stop omitted the exit: $again_out"
pass "a second stop after failed checks still exits 2 when stop_hook_active is set"

passing="$tmp/pass"
setup "$passing" $'#!/usr/bin/env bash\necho checks ok\nexit 0\n'
event_pass=$(python3 - "$passing" <<'PY'
import json, sys
print(json.dumps({
    "agent_transcript_path": sys.argv[1] + "/transcript.jsonl",
    "stop_hook_active": True,
}))
PY
)
set +e
pass_out=$(run_hook "$passing" "$event_pass" 2>&1)
pass_code=$?
set -e
[[ "$pass_code" -eq 0 ]] || fail "passing stop_hook_active exited $pass_code: $pass_out"
pass "a passing tree exits 0 even when stop_hook_active is set"

echo "ALL PASS"
