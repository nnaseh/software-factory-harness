#!/usr/bin/env bash
# job cost: one message id counts once, across transcript files and across slug folders.
# Fixtures live under /tmp. Never reads the real transcripts.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d /tmp/factory-harness-jobcost.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

out=$(CLAUDE_CONFIG_DIR="$tmp/claude" python3 - "$HARNESS" "$tmp" <<'PY'
import importlib.util, json, sys
from importlib.machinery import SourceFileLoader
from pathlib import Path

harness, tmp = Path(sys.argv[1]), Path(sys.argv[2])
loader = SourceFileLoader("factory_job", str(harness / "factory/bin/job"))
job = importlib.util.module_from_spec(importlib.util.spec_from_loader("factory_job", loader))
loader.exec_module(job)
job.CONFIG["prices_usd_per_mtok"]["fixture-model"] = {
    "input": 1.0, "output": 0.0, "cache_write_5m": 0.0, "cache_write_1h": 0.0, "cache_read": 0.0}
folder = job.job_dir("001-cost")
first = {"message": {"content": f"Job folder: {folder}/ go"}}
turn = {"type": "assistant", "message": {"id": "m1", "model": "fixture-model",
                                         "usage": {"input_tokens": 1000000, "output_tokens": 0}}}
text = "\n".join(json.dumps(x) for x in (first, turn)) + "\n"

def write(slug_dir, session):
    d = slug_dir / session / "subagents"
    d.mkdir(parents=True, exist_ok=True)
    (d / "agent-1.jsonl").write_text(text)

slug_a, slug_b = tmp / "slug-a", tmp / "slug-b"
# One slug folder holding the same transcript in two sessions.
write(slug_a, "s1")
write(slug_a, "s2")
job.transcripts_dirs = lambda: [slug_a]
one_slug = job.cost_usd({"id": "001-cost"})[0]
# The same transcript under two slug folders (two spellings of the repo path on Windows).
write(slug_b, "s1")
job.transcripts_dirs = lambda: [slug_a, slug_b]
two_slugs = job.cost_usd({"id": "001-cost"})[0]
print(one_slug, two_slugs)
PY
) || fail "cost fixture crashed: $out"
[[ "$out" == "1.0 1.0" ]] || fail "duplicated message counted more than once (one slug, two slugs): $out"
pass "a message id copied across files and slug folders is counted once"

echo "ALL PASS"
