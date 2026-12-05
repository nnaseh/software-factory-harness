#!/usr/bin/env bash
# Child env from swarm: telemetry opt-outs override the parent, and provider
# API keys do not reach the worker. Stubs only. Never calls a real model.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
SWARM="$HARNESS/factory/bin/swarm"
export PYTHONDONTWRITEBYTECODE=1

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

python3 - "$HARNESS" <<'PY'
import json, sys
from pathlib import Path

root = Path(sys.argv[1])
settings = json.loads((root / ".claude/settings.json").read_text(encoding="utf-8"))
env = settings.get("env")
assert isinstance(env, dict), "shipped .claude/settings.json needs an env object"
claude = {
    "DISABLE_TELEMETRY": "1",
    "DISABLE_ERROR_REPORTING": "1",
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY": "1",
    "DO_NOT_TRACK": "1",
}
for key, want in claude.items():
    assert env.get(key) == want, (key, env.get(key))
assert "hooks" in settings and "permissions" in settings

text = (root / "factory/GUARDRAILS.md").read_text(encoding="utf-8")
start = text.find("## Telemetry")
assert start != -1, "GUARDRAILS.md has no Telemetry section"
section = text[start:]
for name in ("Claude Code", "Grok CLI", "Codex", "agy", "RTK", "Ollama", "langextract", "Serena"):
    assert name in section, name
assert "Env vars are what is effective" in section
assert "~/.grok/config.toml" in section
ignore = text.find("## Ignore rules for Grok and Codex")
assert ignore != -1, "GUARDRAILS.md has no Ignore rules for Grok and Codex section"
ignore_section = text[ignore:]
assert "GROK_RESPECT_GITIGNORE=1" in ignore_section
assert ".grokignore" in ignore_section
assert "not written" in ignore_section
assert "permission-profile deny" in ignore_section
print("shipped opt-outs and the Telemetry section")
PY
pass "shipped settings and GUARDRAILS name the opt-outs"

tmp=$(mktemp -d /tmp/factory-harness-telemetry.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

repo="$tmp/repo"
mkdir -p "$repo"
git -C "$repo" init -b main >/dev/null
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

bins="$tmp/bins"
mkdir -p "$bins"
cat >"$bins/grok" <<'EOF'
#!/bin/sh
python3 -c 'import json, os; from pathlib import Path; Path("child-env.json").write_text(json.dumps(dict(os.environ)))'
EOF
cp "$bins/grok" "$bins/claude"
chmod +x "$bins/grok" "$bins/claude"

export DISABLE_TELEMETRY=0
export DISABLE_ERROR_REPORTING=0
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=0
export CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=0
export DO_NOT_TRACK=0
export GROK_TELEMETRY_ENABLED=1
export GROK_TELEMETRY_TRACE_UPLOAD=1
export GROK_TELEMETRY_MIXPANEL_ENABLED=1
export GROK_EXTERNAL_OTEL=1
export RTK_TELEMETRY_DISABLED=0
export OLLAMA_NO_CLOUD=0
export ANTHROPIC_API_KEY=parent-leak
export OPENAI_API_KEY=parent-leak
export XAI_API_KEY=parent-leak
export CLAUDE_API_KEY=parent-leak
export GOOGLE_API_KEY=parent-leak
export GEMINI_API_KEY=parent-leak

run="$tmp/run"
python3 "$SWARM" plan --repo "$repo" --tasks "$tmp/tasks.json" --out "$run" --config "$tmp/config.json" >/dev/null
printf 'APPROVED\n' | python3 "$SWARM" approve-plan --run "$run" >/dev/null
set +e
run_out=$(python3 "$SWARM" run --run "$run" --bin-dir "$bins" 2>&1)
run_code=$?
set -e
[[ "$run_code" -eq 0 ]] || fail "swarm run exited $run_code: $run_out"

python3 - "$run" <<'PY'
import json, sys
from pathlib import Path

run = Path(sys.argv[1])
state = json.loads((run / "state.json").read_text(encoding="utf-8"))
expected = {
    "DISABLE_TELEMETRY": "1",
    "DISABLE_ERROR_REPORTING": "1",
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY": "1",
    "DO_NOT_TRACK": "1",
    "GROK_TELEMETRY_ENABLED": "0",
    "GROK_TELEMETRY_TRACE_UPLOAD": "0",
    "GROK_TELEMETRY_MIXPANEL_ENABLED": "0",
    "GROK_EXTERNAL_OTEL": "0",
    "RTK_TELEMETRY_DISABLED": "1",
    "OLLAMA_NO_CLOUD": "1",
    "GROK_RESPECT_GITIGNORE": "1",
}
stripped = (
    "ANTHROPIC_API_KEY",
    "OPENAI_API_KEY",
    "XAI_API_KEY",
    "CLAUDE_API_KEY",
    "GOOGLE_API_KEY",
    "GEMINI_API_KEY",
)
seen = []
for task in state["tasks"]:
    env = json.loads((Path(task["worktree"]) / "child-env.json").read_text(encoding="utf-8"))
    seen.append(task["cli"])
    for key, want in expected.items():
        assert env.get(key) == want, (task["cli"], key, env.get(key))
    for key in stripped:
        assert key not in env, (task["cli"], key)
assert seen == ["grok", "claude"], seen
print("child env overrides telemetry and strips provider keys")
PY
pass "swarm child env overrides telemetry and strips provider keys"

echo "ALL PASS"
