#!/usr/bin/env bash
# UI review routing, the greenfield playbook, non_dev routing, and unpriced models.
# Fixtures live under /tmp. Never calls a real model or the network.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-uireview.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# --- config values ----------------------------------------------------------
python3 - "$HARNESS/factory/config.json" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1]))
s = cfg["surface_reviewers"]
assert s["ui"]["ui"] == "sonnet", s["ui"]
assert s["ui"]["ux"] == "sonnet", s["ui"]
assert s["ui"]["final"] == "opus", s["ui"]
assert s["security"] == {"security": "opus"}, s["security"]
assert cfg["routing"] == {"low": {"code": "haiku"}, "medium": {"code": "sonnet"}, "high": {"code": "sonnet"}}
assert cfg["models"] == {"fable": "claude-fable-5-2"}
assert cfg["non_dev"] == {"test_plan": "fable", "review": "fable"}
assert "claude-fable-5-2" not in cfg["prices_usd_per_mtok"]
assert "claude-fable-5-2" in cfg["_todo_prices"]
PY
pass "config: ui.ui sonnet, ux and security unchanged, final opus, non_dev and models set, fable-5-2 unpriced"

# --- fixture repo: real route, job and pick-skill ---------------------------
repo="$tmp/repo"
mkdir -p "$repo/factory/bin" "$repo/factory/jobs"
for f in route job pick-skill portable.py; do cp "$HARNESS/factory/bin/$f" "$repo/factory/bin/$f"; done
cp "$HARNESS/factory/config.json" "$repo/factory/config.json"
ln -s "$HARNESS/skills" "$repo/skills"
ln -s "$HARNESS/.harness" "$repo/.harness"
export CLAUDE_CONFIG_DIR="$tmp/claude"   # keeps cost lookups off the real transcripts
export HARNESS_FACTORY_ROOT="$repo"

new_job() {  # id surfaces
  mkdir -p "$repo/factory/jobs/$1"
  printf 'DECISION: ACCEPT\nRISK: low\nSURFACES: %s\n' "$2" >"$repo/factory/jobs/$1/intake.md"
  python3 - "$repo/factory/jobs/$1/job.json" "$1" <<'PY'
import json, sys
json.dump({"id": sys.argv[2], "issue": 1, "title": "restyle the settings page", "pr": None,
           "stage": "intake", "round": 0, "intake": None, "agents": None, "gate": None,
           "reviews": {}, "cost_usd": 0.0, "started": "2026-01-01T00:00:00Z", "ended": None},
          open(sys.argv[1], "w"))
PY
}
route() { python3 "$repo/factory/bin/route" "$@"; }

new_job 001-ui ui
out=$(route 001-ui)
grep -q '^001-ui: reviewers code haiku, ux sonnet, ui sonnet; final opus; skill ' <<<"$out" || fail "ui route output: $out"
python3 - "$repo/factory/jobs/001-ui/job.json" <<'PY'
import json, sys
a = json.load(open(sys.argv[1]))["agents"]
assert list(a["reviewers"]) == ["code", "ux", "ui"], a["reviewers"]  # final is not a lens
assert a["final"] == "opus", a
PY
pass "route: ui job gets ux sonnet, ui sonnet, final opus, and no reviewer-final lens"

new_job 002-sec security
out=$(route 002-sec)
grep -q '^002-sec: reviewers code haiku, security opus; skill ' <<<"$out" || fail "security route output: $out"
grep -q 'final' <<<"$out" && fail "security job grew a final model: $out"
pass "route: security surface output is unchanged"

# --- non_dev role -----------------------------------------------------------
out=$(route --role non_dev)
[[ "$out" == "role non_dev: test_plan fable (claude-fable-5-2), review fable (claude-fable-5-2)" ]] || fail "non_dev output: $out"
set +e
bad=$(route --role nobody 2>&1)
code=$?
set -e
[[ "$code" -ne 0 ]] || fail "unknown role was accepted: $bad"
grep -q "route: role 'nobody' isn't a known role" <<<"$bad" || fail "unknown role message: $bad"
set +e
routing=$(route --role routing 2>&1)
code=$?
set -e
[[ "$code" -ne 0 ]] || fail "routing was accepted as a role: $routing"
pass "route --role: non_dev maps to fable / claude-fable-5-2; unknown role fails clearly"

for risk in low medium high; do
  want=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['routing'][sys.argv[2]]['code'])" "$HARNESS/factory/config.json" "$risk")
  mkdir -p "$repo/factory/jobs/r-$risk"
  printf 'DECISION: ACCEPT\nRISK: %s\nSURFACES: none\n' "$risk" >"$repo/factory/jobs/r-$risk/intake.md"
  python3 - "$repo/factory/jobs/r-$risk/job.json" "r-$risk" <<'PY'
import json, sys
json.dump({"id": sys.argv[2], "issue": 1, "title": "tidy", "pr": None, "stage": "intake", "round": 0,
           "intake": None, "agents": None, "gate": None, "reviews": {}, "cost_usd": 0.0,
           "started": "2026-01-01T00:00:00Z", "ended": None}, open(sys.argv[1], "w"))
PY
  out=$(route "r-$risk")
  grep -q "^r-$risk: reviewers code $want; skill " <<<"$out" || fail "$risk code routing: $out"
done
pass "route: low, medium and high code routing unchanged"

# --- unpriced model ---------------------------------------------------------
python3 - "$repo" "$CLAUDE_CONFIG_DIR" <<'PY'
import json, re, sys
from pathlib import Path
repo, cfg = Path(sys.argv[1]).resolve(), Path(sys.argv[2])
d = cfg / "projects" / re.sub(r"[^A-Za-z0-9]", "-", str(repo)) / "s1" / "subagents"
d.mkdir(parents=True)
first = {"message": {"content": f"Job folder: {repo}/factory/jobs/001-ui/ go"}}
def turn(i, model, usage):
    return {"type": "assistant", "message": {"id": i, "model": model, "usage": usage}}
lines = [first,
         turn("m1", "claude-sonnet-5-5", {"input_tokens": 1000000, "output_tokens": 0}),
         turn("m2", "claude-fable-5-2", {"input_tokens": 1000, "output_tokens": 1000})]
(d / "agent-1.jsonl").write_text("\n".join(json.dumps(x) for x in lines) + "\n")
PY
sync_out=$(python3 "$repo/factory/bin/job" sync 001-ui 2>&1) || fail "sync crashed on an unpriced model: $sync_out"
python3 - "$repo/factory/jobs/001-ui/job.json" <<'PY'
import json, sys
j = json.load(open(sys.argv[1]))
assert j["cost_usd"] == 2.0, j["cost_usd"]  # sonnet only; fable-5-2 adds nothing
assert j["unpriced_models"] == ["claude-fable-5-2"], j["unpriced_models"]
PY
summary=$(python3 "$repo/factory/bin/job" summary 001-ui 2>&1) || fail "summary crashed: $summary"
grep -q 'unpriced' <<<"$summary" || fail "summary does not say unpriced: $summary"
grep -q 'PARTIAL, unpriced models: claude-fable-5-2' <<<"$summary" || fail "total is not marked partial: $summary"
grep -qF '$2.00 + unpriced' <<<"$summary" || fail "summary cost cell is not '\$2.00 + unpriced': $summary"
pass "price reader: unpriced model does not crash, is named, and marks the total partial"

# A null entry, or a null price inside an entry, counts as unpriced, not a crash.
python3 - "$repo/factory/config.json" "$repo" "$CLAUDE_CONFIG_DIR" <<'PY'
import json, re, sys
from pathlib import Path
cfg_path, repo, cfg_dir = Path(sys.argv[1]), Path(sys.argv[2]).resolve(), Path(sys.argv[3])
cfg = json.loads(cfg_path.read_text())
prices = cfg["prices_usd_per_mtok"]
prices["claude-null-1"] = None
prices["claude-halfnull-1"] = dict(prices["claude-sonnet-5-5"], input=None)
cfg_path.write_text(json.dumps(cfg))
d = cfg_dir / "projects" / re.sub(r"[^A-Za-z0-9]", "-", str(repo)) / "s1" / "subagents"
first = {"message": {"content": f"Job folder: {repo}/factory/jobs/001-ui/ go"}}
lines = [first] + [{"type": "assistant", "message": {"id": f"n{i}", "model": m, "usage": {"input_tokens": 1000, "output_tokens": 0}}}
                   for i, m in enumerate(["claude-null-1", "claude-halfnull-1"])]
(d / "agent-2.jsonl").write_text("\n".join(json.dumps(x) for x in lines) + "\n")
PY
sync_out=$(python3 "$repo/factory/bin/job" sync 001-ui 2>&1) || fail "sync crashed on a null price: $sync_out"
python3 - "$repo/factory/jobs/001-ui/job.json" <<'PY'
import json, sys
j = json.load(open(sys.argv[1]))
assert j["cost_usd"] == 2.0, j["cost_usd"]
assert j["unpriced_models"] == ["claude-fable-5-2", "claude-halfnull-1", "claude-null-1"], j["unpriced_models"]
PY
pass "price reader: null entry and null price value are reported unpriced"

# The dashboard marks a partial cost the way `job summary` does.
dash="$HARNESS/factory/dashboard.html"
grep -qF 'PARTIAL, unpriced models: ' "$dash" || fail "dashboard total is never marked partial"
if command -v node >/dev/null 2>&1; then
  fn=$(python3 -c 'import re,sys; print(re.search(r"^function costText\(job\) \{.*?^\}", open(sys.argv[1]).read(), re.S | re.M).group(0))' "$dash")
  got=$(node -e "$fn
console.log(costText({cost_usd: 2, unpriced_models: ['claude-fable-5-2']}) + '|' + costText({cost_usd: 2}))")
  [[ "$got" == '$2.00 + unpriced|$2.00' ]] || fail "dashboard cost text: $got"
  pass "dashboard: card and drawer cost read '\$2.00 + unpriced' when a model is unpriced; total says PARTIAL"
else
  echo "SKIP: dashboard costText run (node not installed); static check passed"
fi

# --- docs, agent definition, playbook ---------------------------------------
[[ -f "$HARNESS/skills/factory-mode/playbooks/greenfield-ui-review.md" ]] || fail "greenfield playbook is missing"
grep -q 'skills/.*SKILL.md' "$HARNESS/skills/factory-mode/playbooks/greenfield-ui-review.md" && fail "playbook tells the reviewer to load another skill"
grep -q 'proof/baseline/' "$HARNESS/skills/factory-mode/playbooks/greenfield-ui-review.md" || fail "playbook does not state the baseline condition"
grep -q '^model: sonnet$' "$HARNESS/.claude/agents/reviewer-ui.md" || fail "reviewer-ui.md model is not sonnet"
for f in .claude/agents/reviewer-ui.md .claude/agents/reviewer-ux.md manager/roles/reviewer.md \
         skills/factory/SKILL.md skills/factory-mode/SKILL.md skills/factory-mode/playbooks/visual-parity.md; do
  grep -q 'proof/baseline/' "$HARNESS/$f" || fail "$f does not gate visual parity on proof/baseline/"
  grep -q 'greenfield-ui-review.md' "$HARNESS/$f" || fail "$f does not name the greenfield playbook"
done
for f in .claude/agents/reviewer-ui.md .claude/agents/reviewer-ux.md; do
  grep -qF 'Run `bash factory/check-proof.sh --root <worktree> --has-baseline`. Open only `skills/factory-mode/playbooks/visual-parity.md` when it prints `baseline: yes`' "$HARNESS/$f" \
    || fail "$f does not gate visual-parity on check-proof.sh --has-baseline"
  grep -qF 'otherwise only `skills/factory-mode/playbooks/greenfield-ui-review.md`' "$HARNESS/$f" \
    || fail "$f does not fall back to the greenfield playbook"
  grep -qF 'is present and non-empty' "$HARNESS/$f" && fail "$f still carries the prose baseline rule"
  grep -qF 'Open only `skills/factory-mode/playbooks/visual-parity.md`.' "$HARNESS/$f" && fail "$f still opens visual-parity unconditionally"
done
pass "reviewer-ui is sonnet; docs gate visual parity on proof/baseline/ and name the greenfield playbook"

# --- reviewer steps get their review skill ----------------------------------
pick() { python3 "$HARNESS/factory/bin/pick-skill" --text "$@" | sed -n 's/^selected: //p'; }
[[ "$(pick --step reviewer-ui "restyle the settings page")" == "design-review" ]] || fail "reviewer-ui did not get design-review"
[[ "$(pick --step reviewer-ux "restyle the settings page")" == "experience-review" ]] || fail "reviewer-ux did not get experience-review"
pass "pick-skill: reviewer-ui gets design-review, reviewer-ux gets experience-review"

# --- baseline detection ignores dotfiles ------------------------------------
proof="$HARNESS/factory/check-proof.sh"
base="$tmp/base"
mkdir -p "$base"
has_baseline() { set +e; bl_out=$(bash "$proof" --root "$base" --has-baseline 2>&1); bl_code=$?; set -e; }
has_baseline
[[ "$bl_code" -eq 1 && "$bl_out" == "baseline: no" ]] || fail "missing proof/baseline: $bl_code $bl_out"
mkdir -p "$base/proof/baseline/.cache"
: >"$base/proof/baseline/.gitkeep"
printf 'x' >"$base/proof/baseline/.DS_Store"
printf 'x' >"$base/proof/baseline/.cache/shot.png"
has_baseline
[[ "$bl_code" -eq 1 && "$bl_out" == "baseline: no" ]] || fail "dotfiles counted as a baseline: $bl_code $bl_out"
mkdir -p "$base/proof/baseline/home"
printf 'png' >"$base/proof/baseline/home/desktop.png"
has_baseline
[[ "$bl_code" -eq 0 && "$bl_out" == "baseline: yes" ]] || fail "real baseline file not seen: $bl_code $bl_out"
# A worktree under a dot folder (.worktrees/<job>) still sees its baseline.
mkdir -p "$tmp/.worktrees/job/proof/baseline"
printf 'png' >"$tmp/.worktrees/job/proof/baseline/a.png"
base="$tmp/.worktrees/job"
has_baseline
[[ "$bl_code" -eq 0 ]] || fail "baseline under a dot-folder worktree not seen: $bl_out"
for f in skills/factory-mode/playbooks/visual-parity.md skills/factory-mode/playbooks/greenfield-ui-review.md; do
  grep -q -- '--has-baseline' "$HARNESS/$f" || fail "$f does not point at check-proof.sh --has-baseline"
  grep -q '\.gitkeep' "$HARNESS/$f" || fail "$f does not state the dotfile rule"
done
pass "check-proof.sh --has-baseline ignores .gitkeep, .DS_Store and dot folders; playbooks point at it"

# --- reviewers save nothing under proof/ ------------------------------------
grep -q 'Save them under `proof/`' "$HARNESS/skills/factory-mode/playbooks/greenfield-ui-review.md" \
  && fail "greenfield playbook still tells the reviewer to save under proof/"
grep -q 'never under `proof/`' "$HARNESS/skills/factory-mode/playbooks/greenfield-ui-review.md" \
  || fail "greenfield playbook does not keep reviewer screenshots out of proof/"
pass "greenfield playbook agrees with reviewer-ui.md: the reviewer writes only its review file"

echo "ALL PASS"
