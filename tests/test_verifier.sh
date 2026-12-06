#!/usr/bin/env bash
# Independent verifier: allowlisted bundle, and the approver hand-off.
# Fixtures live under /tmp. Never calls a real model.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
JOB="$HARNESS/factory/bin/job"
BUNDLE="$HARNESS/factory/bin/verify-bundle"
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-verifier.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

python3 -m py_compile "$JOB" "$BUNDLE"
pass "job and verify-bundle compile"

repo="$tmp/repo"
mkdir -p "$repo/factory/jobs/001-job/round-1" "$repo/factory/bin"
cp "$HARNESS/factory/config.json" "$repo/factory/config.json"
python3 - "$repo/factory/config.json" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
cfg = json.loads(path.read_text(encoding="utf-8"))
cfg["replication_gate"] = False
path.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY

git -C "$repo" init -b main >/dev/null
git -C "$repo" config core.autocrlf false
git -C "$repo" config user.email fixture@example.com
git -C "$repo" config user.name fixture
echo base >"$repo/README"
git -C "$repo" add README
git -C "$repo" commit -m "base" >/dev/null
git -C "$repo" update-ref refs/remotes/origin/main HEAD
git -C "$repo" checkout -b factory/001-job >/dev/null
echo change >"$repo/note.txt"
git -C "$repo" add note.txt
git -C "$repo" commit -m "implement" >/dev/null
head=$(git -C "$repo" rev-parse HEAD)

printf 'SPEC: return 401 for an expired token.\n' >"$repo/factory/jobs/001-job/spec.md"
printf 'STATUS: READY\n\nBuilder notes that the verifier must not see.\n' >"$repo/factory/jobs/001-job/build.md"
printf 'PLAN that the verifier must not see.\n' >"$repo/factory/jobs/001-job/plan.md"
printf 'fixture checks ok\n' >"$repo/factory/jobs/001-job/round-1/checks.log"
printf 'VERDICT: PASS\n\nLooks good.\n' >"$repo/factory/jobs/001-job/round-1/review-code.md"

python3 - "$repo" "$head" <<'PY'
import json, sys
from pathlib import Path
root, head = Path(sys.argv[1]), sys.argv[2]
job = {
    "id": "001-job",
    "issue": 1,
    "title": "expired token",
    "pr": None,
    "pr_url": None,
    "branch": "factory/001-job",
    "worktree": str(root),
    "stage": "review",
    "round": 1,
    "round_limit": 3,
    "intake": None,
    "agents": {"reviewers": {"code": "haiku"}, "builder": "builder-alice"},
    "gate": "PASS",
    "reviews": {"code": "PASS"},
    "cost_usd": 0.0,
    "started": "2026-01-01T00:00:00Z",
    "ended": None,
}
(root / "factory/jobs/001-job/job.json").write_text(json.dumps(job, indent=2) + "\n")
PY

job() {
  HARNESS_FACTORY_ROOT="$repo" python3 "$JOB" "$@"
}

bundle() {
  HARNESS_FACTORY_ROOT="$repo" python3 "$BUNDLE" "$@"
}

mkdir -p "$repo/factory/jobs/001-job/round-1/verifier-input"
printf 'leaked builder notes\n' >"$repo/factory/jobs/001-job/round-1/verifier-input/build.md"
printf 'also leaked\n' >"$repo/factory/jobs/001-job/round-1/verifier-input/notes.txt"
bundle_out=$(bundle 001-job)
grep -q 'verifier-input' <<<"$bundle_out" || fail "bundle output: $bundle_out"
input="$repo/factory/jobs/001-job/round-1/verifier-input"
python3 - "$input" <<'PY'
import sys
from pathlib import Path
dest = Path(sys.argv[1])
names = sorted(p.name for p in dest.iterdir())
assert names == ["checks.log", "diff.patch", "spec.md"], names
text = (dest / "spec.md").read_text(encoding="utf-8")
assert "return 401" in text
assert "Builder notes" not in text
log = (dest / "checks.log").read_text(encoding="utf-8")
assert "fixture checks ok" in log
diff = (dest / "diff.patch").read_text(encoding="utf-8")
assert "note.txt" in diff
assert not (dest / "build.md").exists()
assert not (dest / "notes.txt").exists()
print("allowlist")
PY
pass "verify-bundle writes spec, diff, and checks.log, and excludes build.md"

set +e
missing=$(job advance 001-job approve 2>&1)
missing_code=$?
set -e
[[ "$missing_code" -ne 0 ]] || fail "missing verifier.md was accepted: $missing"
grep -q 'verifier.md is missing' <<<"$missing" || fail "missing message: $missing"
python3 - "$repo/factory/jobs/001-job/job.json" <<'PY'
import json, sys
job = json.load(open(sys.argv[1]))
assert job["stage"] == "review", job["stage"]
PY
pass "missing verifier.md blocks the approver"

printf 'VERIFIER: FAIL\nCOMMIT: %s\nVERIFIER_BY: verifier-1\n\n## Findings\n- no\n' "$head" \
  >"$repo/factory/jobs/001-job/round-1/verifier.md"
set +e
failing=$(job advance 001-job approve 2>&1)
failing_code=$?
set -e
[[ "$failing_code" -ne 0 ]] || fail "FAIL verifier was accepted: $failing"
grep -q 'not PASS' <<<"$failing" || fail "FAIL message: $failing"
pass "VERIFIER: FAIL blocks the approver"

printf 'VERIFIER: PASS\nCOMMIT: deadbeefdeadbeefdeadbeefdeadbeefdeadbeef\nVERIFIER_BY: verifier-1\n' \
  >"$repo/factory/jobs/001-job/round-1/verifier.md"
set +e
stale=$(job advance 001-job approve 2>&1)
stale_code=$?
set -e
[[ "$stale_code" -ne 0 ]] || fail "stale COMMIT was accepted: $stale"
grep -q 'does not match HEAD' <<<"$stale" || fail "stale message: $stale"
pass "stale COMMIT blocks the approver"

printf 'VERIFIER: PASS\nCOMMIT: %s\nVERIFIER_BY: builder-alice\n' "$head" \
  >"$repo/factory/jobs/001-job/round-1/verifier.md"
set +e
same=$(job advance 001-job approve 2>&1)
same_code=$?
set -e
[[ "$same_code" -ne 0 ]] || fail "builder-written verifier was accepted: $same"
grep -q 'builder-written' <<<"$same" || fail "builder message: $same"
pass "builder-written verifier.md does not count"

printf 'VERIFIER: PASS\nCOMMIT: %s\nVERIFIER_BY: verifier-1\n\n## Findings\nnone\n' "$head" \
  >"$repo/factory/jobs/001-job/round-1/verifier.md"
ok=$(job advance 001-job approve)
grep -q '001-job: approve' <<<"$ok" || fail "PASS advance: $ok"
python3 - "$repo/factory/jobs/001-job/job.json" <<'PY'
import json, sys
job = json.load(open(sys.argv[1]))
assert job["stage"] == "approve", job["stage"]
PY
pass "PASS with matching COMMIT allows the approver"

echo "ALL PASS"
