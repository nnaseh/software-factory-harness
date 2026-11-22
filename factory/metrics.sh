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

commits=$(git rev-list --count "${since[@]}" HEAD)
merged_prs=$(git log --format='%s' "${since[@]}" HEAD | grep -c -E '^(Merge pull request |Merge branch )' || true)
reverts=$(git log --format='%s' "${since[@]}" HEAD | grep -c -E '^Revert ' || true)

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
