#!/usr/bin/env bash
# Scan files against .harness/banned-patterns.tsv.
# Default: changed files in the diff against the base branch. Exit 1 on a match.
# HARNESS_PATTERN_SCAN=all: every tracked file, list only, exit 0. Read-only.
set -euo pipefail

mode="${HARNESS_PATTERN_SCAN:-diff}"
script_dir=$(cd -P "$(dirname "$0")" && pwd)
patterns="${HARNESS_PATTERNS:-$script_dir/../.harness/banned-patterns.tsv}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if [[ "$mode" == "all" ]]; then
    echo "pattern-debt: not a git checkout" >&2
    exit 1
  fi
  exit 0
fi

root=$(git rev-parse --show-toplevel)
cd "$root"

if [[ ! -f "$patterns" ]]; then
  echo "check-patterns: missing $patterns" >&2
  exit 1
fi

filelist=$(mktemp)
trap 'rm -f "$filelist"' EXIT

if [[ "$mode" == "all" ]]; then
  git ls-files >"$filelist"
else
  base="${HARNESS_BASE_BRANCH:-}"
  if [[ -z "$base" && -f factory/config.json ]]; then
    base=$(python3 -c 'import json; print(json.load(open("factory/config.json")).get("base_branch") or "main")')
  fi
  [[ -n "$base" ]] || base=main
  if git rev-parse --verify --quiet "$base" >/dev/null; then
    diffbase="$base"
  elif git rev-parse --verify --quiet "origin/$base" >/dev/null; then
    diffbase="origin/$base"
  else
    exit 0
  fi
  git diff --name-only --diff-filter=ACMR "${diffbase}...HEAD" >"$filelist" || true
fi

matches_glob() {
  local path="$1" glob="$2" name
  name="${path##*/}"
  [[ "$glob" == "*" ]] && return 0
  # The glob is a shell pattern from the TSV, not a command.
  [[ "$name" == $glob || "$path" == $glob ]]
}

fail=0
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -z "$line" || "$line" == \#* ]] && continue
  regex="${line%%$'\t'*}"
  rest="${line#*$'\t'}"
  glob="${rest%%$'\t'*}"
  message="${rest#*$'\t'}"
  if [[ -z "$regex" || -z "$glob" || -z "$message" || "$message" == "$glob" ]]; then
    echo "check-patterns: bad row: $line" >&2
    exit 1
  fi
  while IFS= read -r path; do
    [[ -z "$path" || "$path" == ".harness/banned-patterns.tsv" ]] && continue
    [[ -f "$path" ]] || continue
    matches_glob "$path" "$glob" || continue
    hitfile=$(mktemp)
    set +e
    grep -n -E -I -e "$regex" -- "$path" >"$hitfile"
    status=$?
    set -e
    if [[ "$status" -gt 1 ]]; then
      rm -f "$hitfile"
      echo "check-patterns: bad regex: $regex" >&2
      exit 1
    fi
    if [[ "$status" -eq 0 ]]; then
      while IFS= read -r hit; do
        lineno="${hit%%:*}"
        if [[ "$mode" == "all" ]]; then
          printf 'pattern-debt: %s:%s: %s\n' "$path" "$lineno" "$message"
        else
          printf 'banned-pattern: %s:%s: %s\n' "$path" "$lineno" "$message"
          fail=1
        fi
      done <"$hitfile"
    fi
    rm -f "$hitfile"
  done <"$filelist"
done <"$patterns"

if [[ "$mode" == "all" ]]; then
  echo "pattern-debt: list only, no files edited"
  exit 0
fi
exit "$fail"
