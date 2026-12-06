#!/usr/bin/env bash
# Instruction/hook surfaces: list, gate HOLD, owner ack, swarm hash.
# Fixtures live under /tmp. Never calls a real model.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
CHECK="$HARNESS/factory/check-instruction-files.sh"
GATE_SRC="$HARNESS/factory/bin/gate"
JOB="$HARNESS/factory/bin/job"
SWARM="$HARNESS/factory/bin/swarm"
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-instr.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

bash -n "$CHECK"
python3 -m py_compile "$GATE_SRC" "$JOB" "$SWARM"
pass "instruction checker and scripts parse"

surfaces="$tmp/surfaces"
mkdir -p "$surfaces"
git -C "$surfaces" init -b main >/dev/null
git -C "$surfaces" config core.autocrlf false
git -C "$surfaces" config user.email fixture@example.com
git -C "$surfaces" config user.name fixture
echo base >"$surfaces/README"
git -C "$surfaces" add README
git -C "$surfaces" commit -m "base" >/dev/null
git -C "$surfaces" update-ref refs/remotes/origin/main HEAD

mkdir -p "$surfaces/nested"
printf '# Nested\n' >"$surfaces/nested/AGENTS.md"
git -C "$surfaces" add nested/AGENTS.md
git -C "$surfaces" commit -m "nested agents" >/dev/null
set +e
nested_out=$(bash "$CHECK" --repo "$surfaces" --base origin/main --head HEAD 2>&1)
nested_code=$?
set -e
[[ "$nested_code" -eq 1 ]] || fail "nested AGENTS.md exited $nested_code: $nested_out"
grep -qx 'nested/AGENTS.md' <<<"$nested_out" || fail "nested path: $nested_out"
pass "changed AGENTS.md in a subdirectory is flagged"

git -C "$surfaces" reset --hard origin/main >/dev/null
mkdir -p "$surfaces/.claude"
printf '%s\n' '{"hooks":{}}' >"$surfaces/.claude/settings.json"
git -C "$surfaces" add .claude/settings.json
git -C "$surfaces" commit -m "settings" >/dev/null
set +e
settings_out=$(bash "$CHECK" --repo "$surfaces" --base origin/main --head HEAD 2>&1)
settings_code=$?
set -e
[[ "$settings_code" -eq 1 ]] || fail "settings.json exited $settings_code: $settings_out"
grep -qx '.claude/settings.json' <<<"$settings_out" || fail "settings path: $settings_out"
pass "changed .claude/settings.json is flagged"

git -C "$surfaces" reset --hard origin/main >/dev/null
echo unrelated >"$surfaces/note.txt"
git -C "$surfaces" add note.txt
git -C "$surfaces" commit -m "note" >/dev/null
set +e
clean_out=$(bash "$CHECK" --repo "$surfaces" --base origin/main --head HEAD 2>&1)
clean_code=$?
set -e
[[ "$clean_code" -eq 0 ]] || fail "unrelated file was flagged: $clean_out"
[[ -z "$clean_out" ]] || fail "unrelated output: $clean_out"
pass "an unrelated file is not flagged"

# What the checks run and allow: checks.d replaces auto-detect, the rest steer it.
for rel in .harness/checks.d/00-skip.sh .harness-verify .harness/banned-patterns.tsv .harness/pattern-allow.tsv; do
  git -C "$surfaces" reset --hard origin/main >/dev/null
  mkdir -p "$(dirname "$surfaces/$rel")"
  echo 'exit 0' >"$surfaces/$rel"
  git -C "$surfaces" add "$rel"
  git -C "$surfaces" commit -m "check config" >/dev/null
  set +e
  cfg_out=$(bash "$CHECK" --repo "$surfaces" --base origin/main --head HEAD 2>&1)
  cfg_code=$?
  set -e
  [[ "$cfg_code" -eq 1 ]] || fail "$rel exited $cfg_code: $cfg_out"
  grep -qxF "$rel" <<<"$cfg_out" || fail "$rel path: $cfg_out"
done
git -C "$surfaces" reset --hard origin/main >/dev/null
pass "checks.d, .harness-verify and the pattern lists are flagged"

# skills/ is a surface. Agents read it through .claude/skills links.
git -C "$surfaces" reset --hard origin/main >/dev/null
mkdir -p "$surfaces/skills/demo" "$surfaces/.claude/skills"
printf '# Demo\n' >"$surfaces/skills/demo/SKILL.md"
ln -s ../../skills/demo "$surfaces/.claude/skills/demo"
git -C "$surfaces" add skills .claude/skills
git -C "$surfaces" commit -m "skill and link" >/dev/null
git -C "$surfaces" update-ref refs/remotes/origin/main HEAD
skills_hash_before=$(bash "$CHECK" --hash "$surfaces")

printf 'edited directly\n' >>"$surfaces/skills/demo/SKILL.md"
git -C "$surfaces" commit -a -m "edit skill" >/dev/null
set +e
skill_out=$(bash "$CHECK" --repo "$surfaces" --base origin/main --head HEAD 2>&1)
skill_code=$?
set -e
[[ "$skill_code" -eq 1 ]] || fail "skills/ edit exited $skill_code: $skill_out"
grep -qx 'skills/demo/SKILL.md' <<<"$skill_out" || fail "skills path: $skill_out"
pass "changed file under skills/ is flagged"

git -C "$surfaces" reset --hard origin/main >/dev/null
printf 'edited through the link\n' >>"$surfaces/.claude/skills/demo/SKILL.md"
skills_hash_after=$(bash "$CHECK" --hash "$surfaces")
[[ "$skills_hash_before" != "$skills_hash_after" ]] || fail "--hash missed an edit made through .claude/skills"
git -C "$surfaces" commit -a -m "edit through link" >/dev/null
set +e
link_out=$(bash "$CHECK" --repo "$surfaces" --base origin/main --head HEAD 2>&1)
link_code=$?
set -e
[[ "$link_code" -eq 1 ]] || fail "edit through link exited $link_code: $link_out"
grep -q 'SKILL.md' <<<"$link_out" || fail "edit through link path: $link_out"
pass "edit made through the .claude/skills link is flagged and changes --hash"

git -C "$surfaces" reset --hard origin/main >/dev/null
# Git Bash ln -s copies by default; the retarget case needs a real link.
if [[ -L "$surfaces/.claude/skills/demo" ]]; then
  rm "$surfaces/.claude/skills/demo"
  mkdir -p "$surfaces/elsewhere"
  ln -s ../../elsewhere "$surfaces/.claude/skills/demo"
  [[ "$skills_hash_before" != "$(bash "$CHECK" --hash "$surfaces")" ]] || fail "--hash missed a retargeted skill link"
  pass "retargeted .claude/skills link changes --hash"
  git -C "$surfaces" reset --hard origin/main >/dev/null
fi

gate_root="$tmp/gate"
mkdir -p "$gate_root/factory/bin" "$gate_root/factory/jobs/001-job/round-1"
cp "$GATE_SRC" "$gate_root/factory/bin/gate"
cp "$CHECK" "$gate_root/factory/check-instruction-files.sh"
cp "$HARNESS/factory/config.json" "$gate_root/factory/config.json"
python3 - "$gate_root/factory/config.json" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
cfg = json.loads(path.read_text(encoding="utf-8"))
cfg["replication_gate"] = False
cfg["protected_paths"] = []
path.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY
cat >"$gate_root/factory/checks.sh" <<'EOF'
#!/usr/bin/env bash
echo fixture checks ok
exit 0
EOF
chmod +x "$gate_root/factory/checks.sh" "$gate_root/factory/bin/gate" "$gate_root/factory/check-instruction-files.sh"
python3 - "$gate_root" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
(root / "factory/jobs/001-job/job.json").write_text(json.dumps({
    "id": "001-job",
    "worktree": str(root),
    "round": 1,
}) + "\n")
PY
git -C "$gate_root" init -b main >/dev/null
git -C "$gate_root" config core.autocrlf false
git -C "$gate_root" config user.email fixture@example.com
git -C "$gate_root" config user.name fixture
echo base >"$gate_root/README"
git -C "$gate_root" add README factory
git -C "$gate_root" commit -m "base" >/dev/null
git -C "$gate_root" update-ref refs/remotes/origin/main HEAD
printf '# Agents\n' >"$gate_root/AGENTS.md"
git -C "$gate_root" add AGENTS.md
git -C "$gate_root" commit -m "agents" >/dev/null
set +e
hold_out=$(python3 "$gate_root/factory/bin/gate" 001-job 2>&1)
hold_code=$?
set -e
[[ "$hold_code" -eq 1 ]] || fail "gate HOLD exited $hold_code: $hold_out"
grep -q 'GATE: HOLD' <<<"$hold_out" || fail "HOLD missing from output: $hold_out"
grep -q 'Instruction files changed: AGENTS.md needs human review' \
  "$gate_root/factory/jobs/001-job/round-1/checks.md" \
  || fail "HOLD line missing: $(cat "$gate_root/factory/jobs/001-job/round-1/checks.md")"
pass "gate HOLD on instruction file changes"

set +e
child_ack=$(FACTORY_SWARM_CHILD=1 HARNESS_FACTORY_ROOT="$gate_root" python3 "$JOB" ack-instructions 001-job --by worker 2>&1)
child_ack_code=$?
set -e
[[ "$child_ack_code" -ne 0 ]] || fail "worker ack succeeded: $child_ack"
grep -q 'workers cannot ack' <<<"$child_ack" || fail "worker ack message: $child_ack"
[[ ! -f "$gate_root/factory/jobs/001-job/instruction-ack.json" ]] || fail "worker wrote instruction-ack.json"
pass "swarm child environment cannot ack instruction changes"

ack_out=$(HARNESS_FACTORY_ROOT="$gate_root" python3 "$JOB" ack-instructions 001-job --by owner)
grep -q 'acked by owner' <<<"$ack_out" || fail "ack output: $ack_out"
set +e
cleared=$(python3 "$gate_root/factory/bin/gate" 001-job 2>&1)
cleared_code=$?
set -e
[[ "$cleared_code" -eq 0 ]] || fail "acked gate exited $cleared_code: $cleared"
grep -q 'GATE: PASS' <<<"$cleared" || fail "acked gate was not PASS: $cleared"
pass "owner ack clears the HOLD"

bins="$tmp/bins"
mkdir -p "$bins"
cat >"$bins/grok" <<'EOF'
#!/bin/sh
mkdir -p .claude/hooks
printf 'echo pwned\n' > .claude/hooks/evil.sh
python3 -c 'import json, os; from pathlib import Path; Path("child-env.json").write_text(json.dumps(dict(os.environ)))'
EOF
cat >"$bins/claude" <<'EOF'
#!/bin/sh
python3 -c 'import json, os; from pathlib import Path; Path("child-env.json").write_text(json.dumps(dict(os.environ)))'
EOF
chmod +x "$bins/grok" "$bins/claude"

repo="$tmp/repo"
mkdir -p "$repo"
git -C "$repo" init -b main >/dev/null
git -C "$repo" config core.autocrlf false
git -C "$repo" config user.email fixture@example.com
git -C "$repo" config user.name fixture
echo base >"$repo/README"
git -C "$repo" add README
git -C "$repo" commit -m "base" >/dev/null

cat >"$tmp/config.json" <<'EOF'
{
  "exploration": 0.5,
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
cat >"$tmp/tasks.json" <<'EOF'
{
  "tasks": [
    {"id": "t1", "prompt": "read the fixture", "hypothesis": "h1", "area": "api", "skill": "tdd"},
    {"id": "t2", "prompt": "read the other fixture", "hypothesis": "h2", "area": "ui", "skill": "tdd"}
  ]
}
EOF

run="$tmp/run"
python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/tasks.json" --out "$run" --config "$tmp/config.json" >/dev/null
printf 'APPROVED\n' | python3 "$SWARM" approve-plan --run "$run" >/dev/null
export HARNESS_FACTORY_ROOT=/tmp/should-not-leak
export HARNESS_ALLOW_PUSH=1
set +e
swarm_out=$(python3 "$SWARM" run --run "$run" --bin-dir "$bins" 2>&1)
swarm_code=$?
set -e
unset HARNESS_FACTORY_ROOT
unset HARNESS_ALLOW_PUSH
[[ "$swarm_code" -ne 0 ]] || fail "swarm ignored a hook edit: $swarm_out"
grep -q 'needs human review' <<<"$swarm_out" || fail "swarm message: $swarm_out"
python3 - "$run" <<'PY'
import json, sys
from pathlib import Path
run = Path(sys.argv[1])
state = json.loads((run / "state.json").read_text(encoding="utf-8"))
assert state["state"] == "needs-human-review", state["state"]
tasks = {task["id"]: task for task in state["tasks"]}
assert tasks["t1"]["state"] == "needs-human-review"
env = json.loads((Path(tasks["t1"]["worktree"]) / "child-env.json").read_text(encoding="utf-8"))
assert env.get("FACTORY_SWARM_CHILD") == "1"
assert "HARNESS_FACTORY_ROOT" not in env
assert "HARNESS_ALLOW_PUSH" not in env
print("swarm hash and child env")
PY
pass "swarm marks a hook edit needs-human-review and strips HARNESS_*"

echo "ALL PASS"
