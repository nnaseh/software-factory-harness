#!/usr/bin/env bash
# Read local git history and print commit, merged-PR, and revert counts.
# Read-only. Does not fetch, merge, or push.
# Usage: metrics.sh [window]
# window defaults to "30 days". Use "all" for the whole history.
set -euo pipefail

window="${1:-${HARNESS_METRICS_WINDOW:-30 days}}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "metrics: not a git checkout" >&2
  exit 1
fi

if [[ "$window" == "all" ]]; then
  since=()
  label="all"
else
  since=(--since="$window")
  label="$window"
fi

commits=$(git rev-list --count ${since[@]+"${since[@]}"} HEAD)
merged_prs=$(git log --format='%s' ${since[@]+"${since[@]}"} HEAD | grep -c -E '^(Merge pull request |Merge branch )' || true)
reverts=$(git log --format='%s' ${since[@]+"${since[@]}"} HEAD | grep -c -E '^Revert ' || true)

if [[ "$commits" -eq 0 ]]; then
  rate="n/a"
else
  rate=$(awk -v r="$reverts" -v c="$commits" 'BEGIN { printf "%.3f", r / c }')
fi

if [[ "$merged_prs" -gt 0 ]]; then
  merged_or_commits="$merged_prs"
  merged_or_label="merged PRs"
else
  merged_or_commits="$commits"
  merged_or_label="commits"
fi

printf 'window: %s\n' "$label"
printf 'commits: %s\n' "$commits"
printf 'merged_prs: %s\n' "$merged_prs"
printf 'reverts: %s\n' "$reverts"
printf 'revert_rate: %s\n' "$rate"
printf 'merged_pr_or_commits: %s %s\n' "$merged_or_commits" "$merged_or_label"

# Eval counts come from the runner's read-only --count mode. No cases prints zeros.
eval_dir=$(cd -P "$(dirname "$0")" && pwd)
eval_root=$(git rev-parse --show-toplevel)
bash "$eval_dir/evals/run-evals.sh" --count --root "$eval_root"

# Token counts come only from integer fields in factory/jobs logs.
# A result event wins when a log has one. Nothing here is estimated.
python3 - <<'PY'
import json
from pathlib import Path

IN_KEYS = ("input_tokens", "inputTokens")
OUT_KEYS = ("output_tokens", "outputTokens")


def as_int(value):
    if isinstance(value, bool) or not isinstance(value, int):
        return None
    return value


def pair(obj):
    if not isinstance(obj, dict):
        return None
    src = obj["usage"] if isinstance(obj.get("usage"), dict) else obj
    def pick(keys):
        for key in keys:
            if key in src:
                got = as_int(src[key])
                if got is not None:
                    return got
        return None
    inn, out = pick(IN_KEYS), pick(OUT_KEYS)
    if inn is None and out is None:
        return None
    return (0 if inn is None else inn, 0 if out is None else out)


def harvest(obj, acc, result=False):
    if isinstance(obj, list):
        for item in obj:
            harvest(item, acc, result)
        return
    if not isinstance(obj, dict):
        return
    is_result = result or obj.get("type") == "result"
    found = pair(obj)
    own = "usage" in obj or any(key in obj for key in IN_KEYS + OUT_KEYS)
    if found is not None and own:
        acc.append((is_result, found[0], found[1]))
        for key, value in obj.items():
            if key != "usage":
                harvest(value, acc, is_result)
        return
    for value in obj.values():
        harvest(value, acc, is_result)


def from_text(text):
    acc = []
    saw = False
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped or stripped[0] not in "{[":
            continue
        try:
            obj = json.loads(stripped)
        except json.JSONDecodeError:
            continue
        saw = True
        harvest(obj, acc)
    if not saw:
        try:
            obj = json.loads(text)
        except json.JSONDecodeError:
            return None
        harvest(obj, acc)
    if not acc:
        return None
    chosen = [row for row in acc if row[0]] or acc
    return sum(row[1] for row in chosen), sum(row[2] for row in chosen)


def main():
    root = Path("factory/jobs")
    rows = []
    if root.is_dir():
        for job_dir in sorted(path for path in root.iterdir() if path.is_dir()):
            total = None
            for path in sorted(job_dir.rglob("*")):
                if not path.is_file() or path.name == "job.json":
                    continue
                if path.suffix.lower() not in {".log", ".txt", ".json"}:
                    continue
                got = from_text(path.read_text(encoding="utf-8", errors="replace"))
                if got is None:
                    continue
                if total is None:
                    total = [0, 0]
                total[0] += got[0]
                total[1] += got[1]
            if total is not None:
                rows.append((job_dir.name, total[0], total[1]))
    if not rows:
        print("tokens: unavailable (not reported by CLI)")
        return
    for name, inn, out in rows:
        print(f"tokens: {name} input={inn} output={out}")


main()
PY
