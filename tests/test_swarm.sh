#!/usr/bin/env bash
# Swarm health, replication gate, exploration count, replay, and domain packs.
# Fixtures live under /tmp. Does not push or merge.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
HEALTH="$HARNESS/factory/swarm-health.sh"
REPLAY="$HARNESS/factory/replay.sh"
PICK="$HARNESS/factory/bin/pick-skill"
. "$HARNESS/tests/lib.sh"
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-swarm.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

[[ -z "${HARNESS_ALLOW_PUSH:-}" ]] || fail "HARNESS_ALLOW_PUSH is set"
bash -n "$HEALTH"
bash -n "$REPLAY"
bash "$HEALTH" --help >/dev/null
bash "$REPLAY" --help >/dev/null
pass "swarm-health.sh and replay.sh parse"

if grep -n -E 'git merge|git push|gh pr merge' "$HEALTH" "$REPLAY"; then
  fail "health or replay contains a merge or push"
fi
pass "health and replay do not merge or push"

cat >"$tmp/mild.json" <<'EOF'
{
  "exploration": 0.5,
  "swarm_health": {
    "entropy_min": 0.5,
    "error_propagation_max": 0.0,
    "hypothesis_diversity_min": 0.5,
    "selection_pressure_max": 0.6,
    "replication_min": 1.0
  }
}
EOF

empty_jobs="$tmp/empty-jobs"
mkdir -p "$empty_jobs"
: >"$tmp/empty-findings.log"
empty_out=$(bash "$HEALTH" --jobs "$empty_jobs" --findings "$tmp/empty-findings.log" --config "$tmp/mild.json" | tr -d '\r')
cat >"$tmp/empty-expect.txt" <<'EOF'
entropy: 1.000 ok
error propagation: 0.000 ok
hypothesis diversity: 1.000 ok
selection pressure: 0.000 ok
replication: 1.000 ok
EOF
[[ "$empty_out" == "$(cat "$tmp/empty-expect.txt")" ]] || fail "empty health: $empty_out"
pass "empty jobs and findings are ok"

python3 - "$tmp/jobs" "$tmp/findings.log" <<'PY'
import json, sys
from pathlib import Path
jobs, findings = Path(sys.argv[1]), Path(sys.argv[2])

def write(job_id, payload):
    dest = jobs / job_id
    dest.mkdir(parents=True)
    payload["id"] = job_id
    (dest / "job.json").write_text(json.dumps(payload, indent=2) + "\n")
    return dest

wave = write("001-wave", {
    "parallel": "wave-1",
    "workers": [
        {"approach": "a", "skill": "tdd", "hypothesis": "h1", "area": "routing"},
        {"approach": "a", "skill": "tdd", "hypothesis": "h1", "area": "routing"},
        {"approach": "b", "skill": "architect", "hypothesis": "h2", "area": "routing"},
        {"approach": "c", "skill": "interrogate", "hypothesis": "h3", "area": "storage"},
    ],
})
write("002-child", {
    "approach": "a", "skill": "tdd", "hypothesis": "h4", "area": "storage",
    "built_on": "006-ok", "gate": "PASS", "reproduced": True,
})
parent = write("003-parent", {
    "approach": "z", "skill": "tdd", "hypothesis": "h5", "area": "billing",
    "gate": "FAIL",
})
(parent / "round-1").mkdir()
(parent / "round-1" / "checks.md").write_text("GATE: PASS\n")
(parent / "round-2").mkdir()
(parent / "round-2" / "checks.md").write_text("GATE: FAIL\n")
write("004-flake", {
    "approach": "a", "skill": "tdd", "hypothesis": "h4", "area": "billing",
    "gate": "PASS", "reproduced": False,
})
write("005-orphan", {"title": "orphan"})
write("006-ok", {
    "approach": "a", "skill": "tdd", "hypothesis": "h6", "area": "api",
    "gate": "PASS", "reproduced": True,
})
findings.write_text(
    "propagated\t2026-11-22T00:00:02Z\t005-orphan\tbuilt_on=003-parent\n"
)
PY

cat >"$tmp/strict.json" <<'EOF'
{
  "exploration": 0.5,
  "swarm_health": {
    "entropy_min": 0.5,
    "error_propagation_max": 0.0,
    "hypothesis_diversity_min": 2.0,
    "selection_pressure_max": 0.5,
    "replication_min": 1.0
  }
}
EOF

fp() {
  find "$1" -type f -print | sort | while IFS= read -r file; do cksum "$file"; done
}
before=$(fp "$tmp/jobs"; cksum "$tmp/findings.log")
health=$(bash "$HEALTH" --jobs "$tmp/jobs" --findings "$tmp/findings.log" --config "$tmp/strict.json" | tr -d '\r')
again=$(bash "$HEALTH" --jobs "$tmp/jobs" --findings "$tmp/findings.log" --config "$tmp/strict.json" | tr -d '\r')
after=$(fp "$tmp/jobs"; cksum "$tmp/findings.log")
[[ "$before" == "$after" ]] || fail "swarm-health wrote the fixture"
[[ "$health" == "$again" ]] || fail "swarm-health is not deterministic"
cat >"$tmp/health-expect.txt" <<'EOF'
entropy: 0.750 ok
error propagation: 0.500 warn
hypothesis diversity: 1.500 warn
selection pressure: 0.625 warn
replication: 0.667 warn
EOF
[[ "$health" == "$(cat "$tmp/health-expect.txt")" ]] || fail "health lines: $health"
pass "five swarm rules match the fixture"

: >"$tmp/no-findings.log"
no_findings=$(bash "$HEALTH" --jobs "$tmp/jobs" --findings "$tmp/no-findings.log" --config "$tmp/strict.json")
grep -q 'error propagation: 0.000 ok' <<<"$no_findings" || fail "findings edge was ignored: $no_findings"
grep -q 'entropy: 0.750 ok' <<<"$no_findings" || fail "entropy changed without findings: $no_findings"
pass "findings.log supplies a built_on edge"

mkdir -p "$tmp/finding-jobs"
cat >"$tmp/workers.log" <<'EOF'
swarm-worker	2026-11-22T00:00:00Z	w1	approach=alpha skill=tdd hypothesis=hA area=routing parallel=wave
swarm-worker	2026-11-22T00:00:01Z	w2	approach=beta skill=architect hypothesis=hB area=routing parallel=wave
EOF
worker_health=$(bash "$HEALTH" --jobs "$tmp/finding-jobs" --findings "$tmp/workers.log" --config "$tmp/mild.json")
grep -q 'entropy: 1.000 ok' <<<"$worker_health" || fail "finding workers entropy: $worker_health"
grep -q 'hypothesis diversity: 2.000 ok' <<<"$worker_health" || fail "finding workers diversity: $worker_health"
grep -q 'selection pressure: 0.500 ok' <<<"$worker_health" || fail "finding workers pressure: $worker_health"
pass "swarm-worker findings count as parallel workers"

cat >"$tmp/explore.json" <<'EOF'
{"exploration": 0}
EOF
hyp() { bash "$HEALTH" --config "$tmp/explore.json" --require-hypotheses "$1" | tr -d '\r'; }
[[ "$(hyp 5)" == "1" ]] || fail "exploration 0"
python3 - "$tmp/explore.json" '1' <<'PY'
import json, sys
json.dump({"exploration": float(sys.argv[2])}, open(sys.argv[1], "w"))
PY
[[ "$(hyp 5)" == "5" ]] || fail "exploration 1"
python3 - "$tmp/explore.json" <<'PY'
import json, sys
json.dump({"exploration": 0.5}, open(sys.argv[1], "w"))
PY
[[ "$(hyp 5)" == "3" ]] || fail "exploration 0.5 of 5"
[[ "$(hyp 1)" == "1" ]] || fail "exploration 0.5 of 1"
python3 - "$tmp/explore.json" <<'PY'
import json, sys
json.dump({"exploration": 1.1}, open(sys.argv[1], "w"))
PY
set +e
bad_explore=$(bash "$HEALTH" --config "$tmp/explore.json" --require-hypotheses 4 2>&1)
bad_code=$?
set -e
[[ "$bad_code" -eq 2 ]] || fail "exploration 1.1 exited $bad_code: $bad_explore"
grep -q '0 to 1' <<<"$bad_explore" || fail "exploration range message: $bad_explore"
pass "exploration sets the hypothesis count"

# Replication gate. A clean checkout must not see an untracked dirty marker.
make_gate() {
  local root="$1"
  local flag="$2"
  local body="$3"
  mkdir -p "$root/factory/bin" "$root/factory/jobs/001-job/round-1"
  copy_gate "$root/factory/bin"
  python3 - "$root" "$flag" <<'PY'
import json, sys
root, flag = sys.argv[1], sys.argv[2] == "on"
cfg = {"base_branch": "main", "protected_paths": [], "replication_gate": flag}
open(root + "/factory/config.json", "w").write(json.dumps(cfg))
job = {"worktree": root, "round": 1}
open(root + "/factory/jobs/001-job/job.json", "w").write(json.dumps(job))
PY
  printf '%s\n' "$body" >"$root/factory/checks.sh"
  chmod +x "$root/factory/checks.sh" "$root/factory/bin/gate"
  git -C "$root" init -b main >/dev/null
  git -C "$root" config core.autocrlf false
  git -C "$root" config user.email fixture@example.com
  git -C "$root" config user.name fixture
  git -C "$root" add factory
  git -C "$root" commit -m "fixture" >/dev/null
  git -C "$root" update-ref refs/remotes/origin/main HEAD
  [[ -z "$(git -C "$root" remote)" ]] || fail "gate fixture grew a remote"
}

always_ok="$tmp/always.sh"
cat >"$always_ok" <<EOF
#!/usr/bin/env bash
n=0
if [[ -f "$tmp/count-ok" ]]; then n=\$(cat "$tmp/count-ok"); fi
n=\$((n + 1))
printf '%s\n' "\$n" > "$tmp/count-ok"
echo "run \$n"
exit 0
EOF

dirty_body="$tmp/dirty.sh"
cat >"$dirty_body" <<EOF
#!/usr/bin/env bash
n=0
if [[ -f "$tmp/count-dirty" ]]; then n=\$(cat "$tmp/count-dirty"); fi
n=\$((n + 1))
printf '%s\n' "\$n" > "$tmp/count-dirty"
if [[ -f dirty-marker ]]; then
  echo "dirty run \$n"
  exit 0
fi
echo "clean run \$n"
exit 1
EOF

fail_body="$tmp/fail.sh"
cat >"$fail_body" <<EOF
#!/usr/bin/env bash
n=0
if [[ -f "$tmp/count-fail" ]]; then n=\$(cat "$tmp/count-fail"); fi
n=\$((n + 1))
printf '%s\n' "\$n" > "$tmp/count-fail"
echo "fail run \$n"
exit 1
EOF

ok_root="$tmp/gate-ok"
make_gate "$ok_root" on "$(cat "$always_ok")"
before_n=$(git -C "$ok_root" rev-list --count HEAD)
set +e
ok_out=$(python3 "$ok_root/factory/bin/gate" 001-job 2>&1)
ok_code=$?
set -e
[[ "$ok_code" -eq 0 ]] || fail "reproduced gate exited $ok_code: $ok_out"
grep -q 'GATE: PASS' <<<"$ok_out" || fail "reproduced gate did not pass: $ok_out"
grep -q 'Replication: reproduced' <<<"$ok_out" || fail "missing reproduced note: $ok_out"
grep -q 'GATE: PASS' "$ok_root/factory/jobs/001-job/round-1/checks.md" || fail "checks.md missing PASS"
[[ "$(cat "$tmp/count-ok")" == "2" ]] || fail "expected two checks runs, got $(cat "$tmp/count-ok")"
[[ "$(git -C "$ok_root" rev-list --count HEAD)" == "$before_n" ]] || fail "gate made a commit"
[[ -z "$(git -C "$ok_root" remote)" ]] || fail "gate added a remote"
pass "gate replays checks.sh on a clean checkout and hands off a reproduced pass"

dirty_root="$tmp/gate-dirty"
make_gate "$dirty_root" on "$(cat "$dirty_body")"
echo marker >"$dirty_root/dirty-marker"
set +e
dirty_out=$(python3 "$dirty_root/factory/bin/gate" 001-job 2>&1)
dirty_code=$?
set -e
[[ "$dirty_code" -eq 1 ]] || fail "dirty-only pass exited $dirty_code: $dirty_out"
grep -q 'GATE: FAIL' <<<"$dirty_out" || fail "dirty-only pass was handed off: $dirty_out"
grep -q 'not handed off' <<<"$dirty_out" || fail "missing not handed off: $dirty_out"
grep -q 'did not reproduce' <<<"$dirty_out" || fail "missing did not reproduce: $dirty_out"
grep -q 'GATE: FAIL' "$dirty_root/factory/jobs/001-job/round-1/checks.md" || fail "checks.md is not FAIL"
[[ "$(cat "$tmp/count-dirty")" == "2" ]] || fail "clean replay did not run: $(cat "$tmp/count-dirty" 2>/dev/null || echo missing)"
pass "a pass that the clean checkout does not reproduce is not handed off"

off_root="$tmp/gate-off"
make_gate "$off_root" off "$(cat "$dirty_body")"
echo marker >"$off_root/dirty-marker"
: >"$tmp/count-dirty"
set +e
off_out=$(python3 "$off_root/factory/bin/gate" 001-job 2>&1)
off_code=$?
set -e
[[ "$off_code" -eq 0 ]] || fail "replication off exited $off_code: $off_out"
grep -q 'Replication: off' <<<"$off_out" || fail "replication off note missing: $off_out"
[[ "$(cat "$tmp/count-dirty")" == "1" ]] || fail "replication off ran checks more than once"
pass "replication_gate false runs checks.sh once"

fail_root="$tmp/gate-fail"
make_gate "$fail_root" on "$(cat "$fail_body")"
set +e
fail_out=$(python3 "$fail_root/factory/bin/gate" 001-job 2>&1)
fail_code=$?
set -e
[[ "$fail_code" -eq 1 ]] || fail "failing checks exited $fail_code: $fail_out"
grep -q 'not handed off' <<<"$fail_out" || fail "failed checks were handed off: $fail_out"
[[ "$(cat "$tmp/count-fail")" == "1" ]] || fail "failed checks were replayed"
pass "a failed first run is not replayed and is not handed off"

# Replay writes a proposal and does not merge.
replay_repo="$tmp/replay-repo"
mkdir -p "$replay_repo/factory/jobs/001-alpha/round-1" "$replay_repo/factory/jobs/002-beta"
python3 - "$replay_repo" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
jobs = root / "factory" / "jobs"
(jobs / "001-alpha" / "job.json").write_text(json.dumps({
    "id": "001-alpha", "stage": "build", "title": "Alpha",
    "started": "2026-11-22T01:00:00Z",
}) + "\n")
(jobs / "001-alpha" / "round-1" / "checks.md").write_text("GATE: PASS\nReplication: reproduced in 0s\n")
(jobs / "002-beta" / "job.json").write_text(json.dumps({
    "id": "002-beta", "stage": "build", "title": "Beta",
    "started": "2026-11-21T01:00:00Z",
}) + "\n")
(jobs / "002-beta" / "round-1").mkdir()
(jobs / "002-beta" / "round-1" / "checks.md").write_text("GATE: FAIL\n")
PY
cat >"$replay_repo/findings.log" <<'EOF'
# id	timestamp	source	summary
once	2026-11-22T00:00:00Z	review	one time
repeated	2026-11-22T00:00:01Z	review	first
repeated	2026-11-22T00:00:02Z	review	second
EOF
sum_before=$(cksum "$replay_repo/findings.log")
git -C "$replay_repo" init -b main >/dev/null
git -C "$replay_repo" config core.autocrlf false
git -C "$replay_repo" config user.email fixture@example.com
git -C "$replay_repo" config user.name fixture
echo fixture >"$replay_repo/README"
git -C "$replay_repo" add README
git -C "$replay_repo" commit -m "fixture" >/dev/null
head_before=$(git -C "$replay_repo" rev-parse HEAD)
replay_path=$(bash "$REPLAY" --date 2026-11-22 --jobs "$replay_repo/factory/jobs" --findings "$replay_repo/findings.log" --out "$replay_repo/.harness/replay" --promote "$HARNESS/factory/promote-lessons.sh")
replay_path=${replay_path//$'\r'/}
replay_path=${replay_path//\\//}
if command -v cygpath >/dev/null 2>&1; then replay_path=$(cygpath -u "$replay_path"); fi
[[ "$replay_path" -ef "$replay_repo/.harness/replay/2026-11-22.md" ]] || fail "replay path: $replay_path"
report=$(cat "$replay_path")
grep -q 'Proposals only' <<<"$report" || fail "replay is not proposals only"
grep -q 'factory:needs-human' <<<"$report" || fail "replay missing factory:needs-human"
grep -q 'Invoked: manual' <<<"$report" || fail "replay should say manual"
grep -q '001-alpha' <<<"$report" || fail "replay missed the day's job"
grep -q 'GATE: PASS' <<<"$report" || fail "replay missed the gate line"
grep -q 'make this a check' <<<"$report" || fail "replay did not run promote-lessons: $report"
if grep -q '002-beta' <<<"$report"; then
  fail "replay included another day: $report"
fi
sum_after=$(cksum "$replay_repo/findings.log")
[[ "$sum_before" == "$sum_after" ]] || fail "replay edited findings"
[[ "$(git -C "$replay_repo" rev-parse HEAD)" == "$head_before" ]] || fail "replay made a commit"
[[ -z "$(git -C "$replay_repo" log --merges --format=%H)" ]] || fail "replay created a merge"
[[ -z "$(git -C "$replay_repo" remote)" ]] || fail "replay added a remote"
routine_path=$(bash "$REPLAY" --routine --date 2026-11-22 --jobs "$replay_repo/factory/jobs" --findings "$replay_repo/findings.log" --out "$tmp/routine-out" --promote "$HARNESS/factory/promote-lessons.sh")
routine_path=${routine_path//$'\r'/}
routine_path=${routine_path//\\//}
if command -v cygpath >/dev/null 2>&1; then routine_path=$(cygpath -u "$routine_path"); fi
grep -q 'Invoked: routine' "$routine_path" || fail "routine flag was ignored"
[[ "$(git -C "$replay_repo" rev-parse HEAD)" == "$head_before" ]] || fail "routine replay made a commit"
pass "replay writes a proposal and does not merge"

# Active pack wins a tie and a named domain. A strong signal still wins.
skill_dir="$tmp/skills"
mkdir -p "$skill_dir/alpha" "$skill_dir/zebra" "$skill_dir/tdd"
cat >"$skill_dir/alpha/SKILL.md" <<'EOF'
---
name: alpha
description: color the widget
---
# Alpha
EOF
cat >"$skill_dir/zebra/SKILL.md" <<'EOF'
---
name: zebra
description: color the widget
---
# Zebra
EOF
cat >"$skill_dir/tdd/SKILL.md" <<'EOF'
---
name: tdd
description: pottery notes
---
# Tdd
EOF
cat >"$tmp/packs.json" <<'EOF'
{
  "active": "demo",
  "packs": {
    "demo": {
      "domain": "color work",
      "skills": ["zebra"],
      "checks": ["factory/checks.sh"],
      "feature_map": ["Feature name"]
    }
  }
}
EOF
tie=$(python3 "$PICK" --text --skills-dir "$skill_dir" --packs "$tmp/packs.json" "color the widget" | tr -d '\r')
grep -q '^selected: zebra$' <<<"$tie" || fail "pack did not win the tie: $tie"
plain=$(python3 "$PICK" --text --skills-dir "$skill_dir" "color the widget" | tr -d '\r')
grep -q '^selected: alpha$' <<<"$plain" || fail "without a pack alpha should win the tie: $plain"
cat >"$skill_dir/alpha/SKILL.md" <<'EOF'
---
name: alpha
description: paint
---
# Alpha
EOF
cat >"$skill_dir/zebra/SKILL.md" <<'EOF'
---
name: zebra
description: notes
---
# Zebra
EOF
domain=$(python3 "$PICK" --text --skills-dir "$skill_dir" --packs "$tmp/packs.json" "color work paint" | tr -d '\r')
grep -q '^selected: zebra$' <<<"$domain" || fail "named domain did not prefer the pack: $domain"
bare=$(python3 "$PICK" --text --skills-dir "$skill_dir" --packs "$tmp/packs.json" "paint" | tr -d '\r')
grep -q '^selected: alpha$' <<<"$bare" || fail "pack overrode a better match: $bare"
signal=$(python3 "$PICK" --text --skills-dir "$skill_dir" --packs "$tmp/packs.json" "failing test" | tr -d '\r')
grep -q '^selected: tdd$' <<<"$signal" || fail "pack overrode the failing-test signal: $signal"
real=$(python3 "$PICK" --text "test-first bugfix with a failing test" | tr -d '\r')
grep -q '^selected: tdd$' <<<"$real" || fail "real tree no longer selects tdd: $real"
pass "pick-skill prefers the active pack and keeps strong matches"

# Swarm drops token and API-key variables from each child CLI's environment (by
# design: each CLI uses its own subscription login) and never writes the values.
SWARM="$HARNESS/factory/bin/swarm"
grep -q 'No token is read or logged' "$HARNESS/README.md" || fail "README does not document the swarm token strip"
grep -q 'CLAUDE_CODE_OAUTH_TOKEN' "$HARNESS/README.md" || fail "README does not name CLAUDE_CODE_OAUTH_TOKEN"
grep -q 'No token is read or logged' "$HARNESS/factory/GUARDRAILS.md" || fail "GUARDRAILS does not document the swarm token strip"
grep -q 'CLAUDE_CODE_OAUTH_TOKEN' "$HARNESS/factory/GUARDRAILS.md" || fail "GUARDRAILS does not name CLAUDE_CODE_OAUTH_TOKEN"
grep -A4 '^def child_env' "$SWARM" | grep -q 'No token is read or logged' || fail "child_env has no strip comment"
pass "token strip is documented in README, GUARDRAILS and at the strip site"

env_bins="$tmp/env-bins"
mkdir -p "$env_bins"
for cli in grok claude; do
  cat >"$env_bins/$cli" <<'EOF'
#!/bin/sh
python3 -c 'import json, os; from pathlib import Path; Path("child-env.json").write_text(json.dumps(dict(os.environ)))'
EOF
  chmod +x "$env_bins/$cli"
done
env_repo="$tmp/env-repo"
mkdir -p "$env_repo"
git -C "$env_repo" init -b main >/dev/null
git -C "$env_repo" config core.autocrlf false
git -C "$env_repo" config user.email fixture@example.com
git -C "$env_repo" config user.name fixture
echo base >"$env_repo/README"
git -C "$env_repo" add README
git -C "$env_repo" commit -m "base" >/dev/null
cat >"$tmp/env-config.json" <<'EOF'
{
  "exploration": 0.5,
  "workers": {
    "grok": {"roles": {"manager": "opus", "implement": "sonnet", "review": "haiku"}},
    "claude": {"roles": {"manager": "opus", "implement": "sonnet", "review": "haiku"}}
  },
  "swarm_health": {"entropy_min": 0.5, "error_propagation_max": 0.0, "hypothesis_diversity_min": 0.5, "selection_pressure_max": 0.6, "replication_min": 1.0}
}
EOF
cat >"$tmp/env-tasks.json" <<'EOF'
{"tasks": [
  {"id": "t1", "prompt": "read the fixture", "hypothesis": "h1", "area": "api", "skill": "tdd"},
  {"id": "t2", "prompt": "read the other fixture", "hypothesis": "h2", "area": "ui", "skill": "tdd"}
]}
EOF
env_run="$tmp/env-run"
python3 "$SWARM" plan --repo "$env_repo" --tasks "$tmp/env-tasks.json" --out "$env_run" --config "$tmp/env-config.json" >/dev/null
printf 'APPROVED\n' | python3 "$SWARM" approve-plan --run "$env_run" >/dev/null
dummy=DUMMY-NOT-A-SECRET-7f3a
set +e
env_out=$(CLAUDE_CODE_OAUTH_TOKEN="$dummy-oauth" ANTHROPIC_API_KEY="$dummy-anthropic" OPENAI_API_KEY="$dummy-openai" ANTHROPIC_AUTH_TOKEN="$dummy-auth" python3 "$SWARM" run --run "$env_run" --bin-dir "$env_bins" 2>&1)
env_code=$?
set -e
[[ "$env_code" -eq 0 ]] || fail "swarm env run exited $env_code: $env_out"
grep -q "$dummy" <<<"$env_out" && fail "swarm printed a dummy token value"
python3 - "$env_run" <<'PY'
import json, sys
from pathlib import Path
state = json.loads((Path(sys.argv[1]) / "state.json").read_text(encoding="utf-8"))
for task in state["tasks"]:
    env = json.loads((Path(task["worktree"]) / "child-env.json").read_text(encoding="utf-8"))
    for name in ("CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_API_KEY", "OPENAI_API_KEY", "ANTHROPIC_AUTH_TOKEN"):
        assert name not in env, (task["id"], name)
    assert env.get("FACTORY_SWARM_CHILD") == "1", task["id"]
PY
grep -r -l -F "$dummy" "$env_run" "$env_repo" && fail "a dummy token value was written under the run or repo"
pass "swarm strips token and API-key variables from the child env and never writes their values"

echo "ALL PASS"
