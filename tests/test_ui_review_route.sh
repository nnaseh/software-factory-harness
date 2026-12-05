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
  grep -qF 'visual-parity.md` when `proof/baseline/` is present and non-empty, otherwise only `skills/factory-mode/playbooks/greenfield-ui-review.md`' "$HARNESS/$f" \
    || fail "$f opens visual-parity without the baseline condition"
  grep -qF 'Open only `skills/factory-mode/playbooks/visual-parity.md`.' "$HARNESS/$f" && fail "$f still opens visual-parity unconditionally"
done
pass "reviewer-ui is sonnet; docs gate visual parity on proof/baseline/ and name the greenfield playbook"

echo "ALL PASS"
