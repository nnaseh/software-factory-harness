#!/usr/bin/env bash
# Factory flow states, per-task worktrees, and both human approval gates.
# Fixtures and stub CLIs live under /tmp. Never calls a real model.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
JOB="$HARNESS/factory/bin/job"
SWARM="$HARNESS/factory/bin/swarm"
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-flow.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

[[ -z "${HARNESS_ALLOW_PUSH:-}" ]] || fail "HARNESS_ALLOW_PUSH is set"
python3 -m py_compile "$JOB" "$SWARM"
python3 "$SWARM" --help >/dev/null
HARNESS_FACTORY_ROOT="$HARNESS" python3 "$JOB" flow --help >/dev/null
pass "job flow and swarm parse"

if grep -n -E 'git merge|git push|gh pr merge' "$JOB" "$SWARM"; then
  fail "job or swarm contains a merge or push command"
fi
if grep -n 'gh pr ready' "$JOB"; then
  fail "job marks a draft ready"
fi
pass "job and swarm do not merge, push, or mark a draft ready"

python3 - "$HARNESS/factory/config.json" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1]))
assert cfg["auto_merge"] is False
assert cfg["human_merge_required"] is True
assert list(cfg["workers"]) == ["grok", "claude"]
for name in ("grok", "claude"):
    roles = cfg["workers"][name]["roles"]
    assert roles == {"manager": "opus", "implement": "sonnet", "review": "haiku"}, roles
print("workers are grok and claude with opus, sonnet, haiku")
PY
pass "config workers and roles"

repo="$tmp/repo"
mkdir -p "$repo/factory/bin" "$repo/factory/jobs"
cp "$HARNESS/factory/bin/gate" "$repo/factory/bin/gate"
chmod +x "$repo/factory/bin/gate" "$SWARM" "$JOB"
cat >"$repo/factory/checks.sh" <<'EOF'
#!/usr/bin/env bash
echo "fixture checks ok"
exit 0
EOF
chmod +x "$repo/factory/checks.sh"
cat >"$repo/factory/config.json" <<'EOF'
{
  "base_branch": "main",
  "concurrency": 3,
  "auto_merge": false,
  "human_merge_required": true,
  "exploration": 0.5,
  "replication_gate": false,
  "protected_paths": [],
  "labels": {
    "queue": "factory",
    "needs_info": "factory:needs-info",
    "needs_human": "factory:needs-human"
  },
  "max_rounds": 3,
  "workers": {
    "grok": {"roles": {"manager": "opus", "implement": "sonnet", "review": "haiku"}},
    "claude": {"roles": {"manager": "opus", "implement": "sonnet", "review": "haiku"}}
  },
  "swarm_health": {
    "entropy_min": 0.5,
    "error_propagation_max": 0.0,
    "hypothesis_diversity_min": 0.5,
    "selection_pressure_max": 0.6,
    "replication_min": 1.0
  }
}
EOF

git -C "$repo" init -b main >/dev/null
git -C "$repo" config core.autocrlf false
git -C "$repo" config user.email fixture@example.com
git -C "$repo" config user.name fixture
echo base >"$repo/README"
git -C "$repo" add README
git -C "$repo" commit -m "base" >/dev/null
git -C "$repo" update-ref refs/remotes/origin/main HEAD
[[ -z "$(git -C "$repo" remote)" ]] || fail "fixture grew a remote"
base_head=$(git -C "$repo" rev-parse HEAD)
main_ref=$(git -C "$repo" rev-parse main)

flow() {
  HARNESS_FACTORY_ROOT="$repo" python3 "$JOB" flow "$@"
}

job_id=$(flow init --issue 12 --title "expired token")
[[ "$job_id" == "001-expired-token" ]] || fail "job id: $job_id"
[[ "$(flow show "$job_id")" == "$job_id: issue" ]] || fail "init flow is not issue"
pass "flow starts at issue"

printf 'STATUS: PLAN\n\nReturn 401 for an expired token.\n' >"$repo/factory/jobs/$job_id/plan.md"
[[ "$(flow advance "$job_id" plan)" == "$job_id: plan" ]] || fail "did not enter plan"
set +e
early=$(flow advance "$job_id" implement 2>&1)
early_code=$?
set -e
[[ "$early_code" -eq 3 ]] || fail "implement without plan approval exited $early_code: $early"
grep -q 'plan approval required' <<<"$early" || fail "missing plan approval message: $early"
[[ ! -d "$repo/.worktrees/$job_id" ]] || fail "worktree was created without plan approval"
printf 'APPROVED\n' >"$repo/factory/jobs/$job_id/plan-approval"
set +e
forged=$(flow advance "$job_id" implement 2>&1)
forged_code=$?
set -e
[[ "$forged_code" -eq 3 ]] || fail "forged plan approval exited $forged_code: $forged"
grep -q 'plan approval required' <<<"$forged" || fail "forged approval was accepted: $forged"
rm -f "$repo/factory/jobs/$job_id/plan-approval"
printf 'APPROVED\n' | flow approve-plan "$job_id" >/dev/null
[[ "$(flow advance "$job_id" implement)" == "$job_id: implement" ]] || fail "implement did not start"
[[ -d "$repo/.worktrees/$job_id" ]] || fail "implement did not create a worktree"
wt_main=$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)
wt_job=$(git -C "$repo/.worktrees/$job_id" rev-parse --path-format=absolute --git-common-dir)
[[ "$wt_main" == "$wt_job" ]] || fail "job worktree is not attached to the fixture repo"
[[ "$(git -C "$repo/.worktrees/$job_id" rev-parse --abbrev-ref HEAD)" == "factory/$job_id" ]] || fail "job branch"
pass "plan approval gates implement and the worktree is isolated"

echo change >"$repo/.worktrees/$job_id/note.txt"
git -C "$repo/.worktrees/$job_id" add note.txt
git -C "$repo/.worktrees/$job_id" commit -m "implement" >/dev/null
verify_out=$(flow advance "$job_id" verify)
grep -q 'GATE: PASS' <<<"$verify_out" || fail "verify did not pass the gate: $verify_out"
grep -q "$job_id: verify" <<<"$verify_out" || fail "flow did not enter verify: $verify_out"
grep -q 'factory:needs-human' "$repo/factory/jobs/$job_id/round-1/checks.md" || fail "gate handoff line missing"
[[ "$(flow show "$job_id")" == "$job_id: verify" ]] || fail "show is not verify"
set +e
no_merge=$(flow advance "$job_id" draft 2>&1)
no_merge_code=$?
set -e
[[ "$no_merge_code" -eq 4 ]] || fail "draft without merge approval exited $no_merge_code: $no_merge"
grep -q 'merge approval required' <<<"$no_merge" || fail "missing merge approval message: $no_merge"
[[ "$(flow show "$job_id")" == "$job_id: verify" ]] || fail "draft advanced without merge approval"
[[ "$(git -C "$repo" rev-parse main)" == "$main_ref" ]] || fail "main moved before draft"
pass "verify passes the gate and merge approval blocks the draft"

set +e
reapprove=$(printf 'APPROVED\n' | flow approve-plan "$job_id" 2>&1)
reapprove_code=$?
set -e
[[ "$reapprove_code" -ne 0 ]] || fail "second plan approval should fail"
printf 'APPROVED\n' | flow approve-merge "$job_id" >/dev/null
draft_out=$(flow advance "$job_id" draft)
[[ "$draft_out" == "$job_id: draft" ]] || fail "draft output: $draft_out"
grep -q '^DRAFT$' "$repo/factory/jobs/$job_id/draft.md" || fail "draft.md is not a draft"
grep -q 'factory:needs-human' "$repo/factory/jobs/$job_id/draft.md" || fail "draft.md missing label"
python3 - "$repo/factory/jobs/$job_id/job.json" <<'PY'
import json, sys
job = json.load(open(sys.argv[1]))
assert job["flow"] == "draft"
assert job["pr_draft"] is True
assert job["merged"] is False
assert "factory:needs-human" in job["labels"]
print("draft state kept")
PY
[[ "$(git -C "$repo" rev-parse main)" == "$main_ref" ]] || fail "draft moved main"
[[ "$(git -C "$repo" rev-parse HEAD)" == "$base_head" ]] || fail "draft moved the base checkout HEAD"
[[ -z "$(git -C "$repo" log main --merges --format=%H)" ]] || fail "flow created a merge commit"
set +e
merge_out=$(HARNESS_FACTORY_ROOT="$repo" python3 "$JOB" merge "$job_id" 2>&1)
merge_code=$?
set -e
[[ "$merge_code" -ne 0 ]] || fail "job merge succeeded"
grep -q 'auto-merge is disabled' <<<"$merge_out" || fail "job merge message: $merge_out"
grep -q 'factory:needs-human' <<<"$merge_out" || fail "job merge forgot the label: $merge_out"
[[ "$(git -C "$repo" rev-parse main)" == "$main_ref" ]] || fail "job merge moved main"
[[ -z "$(git -C "$repo" remote)" ]] || fail "flow added a remote"
pass "draft is labeled factory:needs-human and nothing merges"

# Swarm: two tasks, two CLIs, two worktrees. Stubs only.
bins="$tmp/bins"
mkdir -p "$bins"
cat >"$bins/grok" <<'EOF'
#!/bin/sh
printf '%s\n' "$0" >> "$(dirname "$0")/calls"
printf 'pwd=%s\n' "$PWD"
printf 'argv=%s\n' "$*"
printf '%s\n' "$PWD" > "$PWD/stamp-dir"
printf '%s\n' "$(basename "$0")" > "$PWD/stamp-cli"
EOF
cp "$bins/grok" "$bins/claude"
chmod +x "$bins/grok" "$bins/claude"

cat >"$tmp/tasks.json" <<'EOF'
{
  "tasks": [
    {"id": "t1", "prompt": "handle the expired token", "hypothesis": "h1", "area": "api", "skill": "tdd"},
    {"id": "t2", "prompt": "show the login error", "hypothesis": "h2", "area": "ui", "skill": "tdd"}
  ]
}
EOF
trees_before=$(git -C "$repo" worktree list | wc -l | tr -d ' ')
run="$tmp/run1"
python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/tasks.json" --out "$run" --config "$repo/factory/config.json" >/dev/null
[[ "$(python3 "$SWARM" status --run "$run")" == "awaiting-plan-approval" ]] || fail "plan state"
[[ "$(git -C "$repo" worktree list | wc -l | tr -d ' ')" == "$trees_before" ]] || fail "plan created a worktree"
set +e
blocked=$(python3 "$SWARM" run --run "$run" --bin-dir "$bins" 2>&1)
blocked_code=$?
set -e
[[ "$blocked_code" -eq 3 ]] || fail "swarm run without plan approval exited $blocked_code: $blocked"
grep -q 'plan approval required' <<<"$blocked" || fail "swarm missing plan approval message: $blocked"
[[ ! -e "$bins/calls" ]] || fail "stub CLI ran without plan approval"
[[ "$(git -C "$repo" worktree list | wc -l | tr -d ' ')" == "$trees_before" ]] || fail "run created a worktree without approval"
printf 'APPROVED\n' >"$run/plan-approval"
set +e
forged_run=$(python3 "$SWARM" run --run "$run" --bin-dir "$bins" 2>&1)
forged_run_code=$?
set -e
[[ "$forged_run_code" -eq 3 ]] || fail "forged swarm plan approval exited $forged_run_code: $forged_run"
rm -f "$run/plan-approval"
printf 'APPROVED\n' | python3 "$SWARM" approve-plan --run "$run" >/dev/null
python3 "$SWARM" run --run "$run" --bin-dir "$bins" >/dev/null
[[ "$(python3 "$SWARM" status --run "$run")" == "awaiting-merge-approval" ]] || fail "run state"
[[ "$(wc -l < "$bins/calls" | tr -d ' ')" == "2" ]] || fail "expected two stub calls: $(cat "$bins/calls")"
# Windows writes C:\...\grok, maybe with CR.
tr -d '\r' <"$bins/calls" | grep -Eq '[/\\]grok$' || fail "grok stub did not run: $(cat "$bins/calls")"
tr -d '\r' <"$bins/calls" | grep -Eq '[/\\]claude$' || fail "claude stub did not run: $(cat "$bins/calls")"
python3 - "$run" "$repo" "$HARNESS/factory/bin" <<'PY'
import json, sys
from pathlib import Path
run, repo = Path(sys.argv[1]), Path(sys.argv[2])
sys.path.insert(0, sys.argv[3])
import os
from portable import same_path  # the stub's $PWD is a Git Bash path on Windows
state = json.loads((run / "state.json").read_text())
assert [task["cli"] for task in state["tasks"]] == ["grok", "claude"]
cwds = []
banned = ("--yolo", "--always-approve", "--dangerously", "bypassPermissions", "bypasspermissions")
for task in state["tasks"]:
    record = json.loads((run / "logs" / f"{task['id']}.json").read_text())
    argv = record["argv"]
    cwd = record["cwd"]
    cwds.append(cwd)
    assert cwd == task["worktree"]
    assert Path(cwd).resolve() != repo.resolve()
    blob = "\n".join(argv)
    for bad in banned:
        assert bad not in blob, blob
    assert "--cwd" in argv
    if task["cli"] == "grok":
        assert argv[1:4] == ["-p", argv[2], "--cwd"]
        assert "manager: opus" in argv[2]
        assert "implement: sonnet" in argv[2]
        assert "review: haiku" in argv[2]
    else:
        assert "--model" in argv and argv[argv.index("--model") + 1] == "sonnet"
        agents = argv[argv.index("--agents") + 1]
        assert "opus" in agents and "sonnet" in agents and "haiku" in agents
    assert (Path(cwd) / "stamp-cli").read_text().strip() == task["cli"]
    stamp = (Path(cwd) / "stamp-dir").read_text().strip()
    assert (stamp == cwd) if os.name != "nt" else same_path(stamp, cwd), (stamp, cwd)
assert cwds[0] != cwds[1]
print("worktrees isolated; argv has no bypass flag")
PY
health=$(cat "$run/health.txt")
grep -q 'entropy:' <<<"$health" || fail "swarm did not record swarm-health: $health"
grep -q 'hypothesis diversity:' <<<"$health" || fail "swarm health missing diversity: $health"
[[ "$(git -C "$repo" rev-parse HEAD)" == "$base_head" ]] || fail "swarm run moved the base HEAD"
pass "swarm dispatches both CLIs into separate worktrees"

set +e
held=$(python3 "$SWARM" merge --run "$run" 2>&1)
held_code=$?
set -e
[[ "$held_code" -eq 4 ]] || fail "swarm merge without approval exited $held_code: $held"
grep -q 'merge approval required' <<<"$held" || fail "swarm missing merge approval message: $held"
[[ ! -f "$run/draft.md" ]] || fail "draft written without merge approval"
[[ -z "$(git -C "$repo" log --merges --format=%H)" ]] || fail "swarm merge created a merge commit"
set +e
reuse=$(printf 'APPROVED\n' | python3 "$SWARM" approve-plan --run "$run" 2>&1)
reuse_code=$?
set -e
[[ "$reuse_code" -ne 0 ]] || fail "plan approval should not count after the run"
printf 'APPROVED\n' | python3 "$SWARM" approve-merge --run "$run" >/dev/null
python3 "$SWARM" merge --run "$run" >/dev/null
[[ "$(python3 "$SWARM" status --run "$run")" == "draft" ]] || fail "swarm did not stop at draft"
grep -q '^DRAFT$' "$run/draft.md" || fail "swarm draft.md"
grep -q 'factory:needs-human' "$run/draft.md" || fail "swarm draft missing label"
python3 - "$run/state.json" <<'PY'
import json, sys
state = json.load(open(sys.argv[1]))
assert state["merged"] is False
assert state["draft"] is True
assert state["label"] == "factory:needs-human"
print("swarm draft did not merge")
PY
[[ "$(git -C "$repo" rev-parse HEAD)" == "$base_head" ]] || fail "swarm draft moved HEAD"
[[ "$(git -C "$repo" rev-parse main)" == "$main_ref" ]] || fail "swarm draft moved main"
[[ -z "$(git -C "$repo" log --merges --format=%H)" ]] || fail "approved swarm merge still merged"
[[ -z "$(git -C "$repo" remote)" ]] || fail "swarm added a remote"
pass "merge approval is separate and still does not merge"

# exploration 1 requires a distinct hypothesis per task. Same hypothesis must stop before any CLI.
cat >"$tmp/same.json" <<'EOF'
{
  "tasks": [
    {"id": "a", "prompt": "one", "hypothesis": "same", "area": "api"},
    {"id": "b", "prompt": "two", "hypothesis": "same", "area": "ui"}
  ]
}
EOF
python3 - "$repo/factory/config.json" <<'PY'
import json, sys
path = sys.argv[1]
cfg = json.load(open(path))
cfg["exploration"] = 1
json.dump(cfg, open(path, "w"))
PY
: >"$bins/calls"
trees_mid=$(git -C "$repo" worktree list | wc -l | tr -d ' ')
set +e
explore=$(python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/same.json" --out "$tmp/run-same" --config "$repo/factory/config.json" 2>&1)
explore_code=$?
set -e
[[ "$explore_code" -ne 0 ]] || fail "exploration 1 accepted one hypothesis"
grep -q 'distinct hypotheses' <<<"$explore" || fail "exploration message: $explore"
[[ ! -f "$tmp/run-same/state.json" ]] || fail "rejected plan wrote state"
[[ "$(git -C "$repo" worktree list | wc -l | tr -d ' ')" == "$trees_mid" ]] || fail "rejected plan created a worktree"
[[ ! -s "$bins/calls" ]] || fail "rejected plan called a CLI"
pass "exploration blocks a plan that repeats one hypothesis"

# Optional agy worker. Two-worker configs stay grok then claude. Stubs only.
two="$tmp/run-two"
python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/tasks.json" --out "$two" --config "$HARNESS/factory/config.json" >/dev/null
python3 - "$two/state.json" <<'PY'
import json, sys
state = json.load(open(sys.argv[1]))
assert [task["cli"] for task in state["tasks"]] == ["grok", "claude"], state["tasks"]
print("two workers")
PY
pass "a two-worker config still plans grok then claude"

cat >"$tmp/tasks3.json" <<'EOF'
{
  "tasks": [
    {"id": "t1", "prompt": "one", "hypothesis": "h1"},
    {"id": "t2", "prompt": "two", "hypothesis": "h2"},
    {"id": "t3", "prompt": "three", "hypothesis": "h3"}
  ]
}
EOF
python3 - "$tmp/agy.json" "$tmp/bad-order.json" "$tmp/agy-middle.json" "$tmp/bad-role.json" <<'PY'
import json, sys
base_roles = {"manager": "opus", "implement": "sonnet", "review": "haiku"}
agy_roles = {"manager": "agy-plan", "implement": "agy-plan", "review": "agy-plan"}
def dump(path, names):
    workers = {}
    for name in names:
        roles = agy_roles if name == "agy" else base_roles
        workers[name] = {"roles": roles}
    json.dump({"exploration": 0.5, "workers": workers}, open(path, "w"))
dump(sys.argv[1], ["grok", "claude", "agy"])
dump(sys.argv[2], ["claude", "grok"])
dump(sys.argv[3], ["grok", "agy", "claude"])
bad = {"exploration": 0.5, "workers": {
    "grok": {"roles": base_roles},
    "claude": {"roles": base_roles},
    "agy": {"roles": {"manager": "Bad", "implement": "agy-plan", "review": "agy-plan"}},
}}
json.dump(bad, open(sys.argv[4], "w"))
PY
for cfg in "$tmp/bad-order.json" "$tmp/agy-middle.json" "$tmp/bad-role.json"; do
  set +e
  order_out=$(python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/tasks.json" --out "$tmp/rejected-$RANDOM" --config "$cfg" 2>&1)
  order_code=$?
  set -e
  [[ "$order_code" -ne 0 ]] || fail "bad workers were accepted: $cfg $order_out"
done
grep -q 'grok then claude' <<<"$(python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/tasks.json" --out "$tmp/rejected-order" --config "$tmp/bad-order.json" 2>&1 || true)" \
  || fail "order error did not name grok then claude"
pass "agy is rejected unless it is the third worker, and its roles stay safe tokens"

bins3="$tmp/bins3"
mkdir -p "$bins3"
cat >"$bins3/grok" <<'EOF'
#!/bin/sh
printf '%s\n' "$0" >> "$(dirname "$0")/calls"
printf 'pwd=%s\n' "$PWD"
printf '%s\n' "$PWD" > "$PWD/stamp-dir"
printf '%s\n' "$(basename "$0")" > "$PWD/stamp-cli"
EOF
cp "$bins3/grok" "$bins3/claude"
cp "$bins3/grok" "$bins3/agy"
chmod +x "$bins3/grok" "$bins3/claude" "$bins3/agy"
run3="$tmp/run-agy"
python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/tasks3.json" --out "$run3" --config "$tmp/agy.json" >/dev/null
printf 'APPROVED\n' | python3 "$SWARM" approve-plan --run "$run3" >/dev/null
python3 "$SWARM" run --run "$run3" --bin-dir "$bins3" >/dev/null
[[ "$(python3 "$SWARM" status --run "$run3")" == "awaiting-merge-approval" ]] || fail "agy run state"
python3 - "$run3" "$repo" "$HARNESS/factory/bin" <<'PY'
import json, sys
from pathlib import Path
run, repo = Path(sys.argv[1]), Path(sys.argv[2])
sys.path.insert(0, sys.argv[3])
import os
from portable import same_path  # the stub's $PWD is a Git Bash path on Windows
state = json.loads((run / "state.json").read_text())
assert [task["cli"] for task in state["tasks"]] == ["grok", "claude", "agy"]
for task in state["tasks"]:
    record = json.loads((run / "logs" / f"{task['id']}.json").read_text())
    argv = record["argv"]
    blob = "\n".join(argv)
    assert record["cwd"] == task["worktree"]
    assert Path(record["cwd"]).resolve() != repo.resolve()
    assert "--dangerously" not in blob
    assert "accept-edits" not in blob
    if task["cli"] == "agy":
        assert Path(argv[0]).name == "agy"
        assert argv[1] == "--print"
        assert argv[3:7] == ["--mode", "plan", "--output-format", "text"]
        assert "--cwd" not in argv
        assert "manager: agy-plan" in argv[2]
        assert argv[argv.index("--mode") + 1] == "plan"
        stamp = (Path(record["cwd"]) / "stamp-dir").read_text().strip()
        assert (stamp == record["cwd"]) if os.name != "nt" else same_path(stamp, record["cwd"]), (stamp, record["cwd"])
print("agy argv is plan mode in the worktree")
PY
pass "agy is an optional third worker and stays in plan mode"

python3 - "$SWARM" <<'PY'
import os, sys
from pathlib import Path
path = sys.argv[1]
ns = {"__name__": "swarm_mod", "__file__": path}
exec(compile(Path(path).read_text(encoding="utf-8"), path, "exec"), ns)
binary = "/tmp/agy"
prompt = "read the tree"
ok = [binary, "--print", prompt, "--mode", "plan", "--output-format", "text"]
ns["assert_safe"](ok)
ns["assert_safe"]([binary, "--print", "never pass --dangerously-skip-permissions", "--mode", "plan", "--output-format", "text"])

def rejected(argv):
    try:
        ns["assert_safe"](argv)
    except SystemExit:
        return True
    return False

assert rejected([binary, "--print", prompt, "--mode", "auto", "--output-format", "text"])
assert rejected([binary, "--print", prompt, "--mode", "accept-edits", "--output-format", "text"])
assert rejected([binary, "--print", prompt, "--mode=auto"])
assert rejected([binary, "--dangerously-skip-permissions", "--print", prompt])
os.environ["GOOGLE_API_KEY"] = "fixture"
os.environ["GEMINI_API_KEY"] = "fixture"
os.environ["ANTHROPIC_API_KEY"] = "fixture"
env = ns["child_env"](None)
assert "GOOGLE_API_KEY" not in env
assert "GEMINI_API_KEY" not in env
assert "ANTHROPIC_API_KEY" not in env
print("agy edit modes and provider keys are refused")
PY
pass "agy edit modes and provider API keys are refused"

echo "ALL PASS"
