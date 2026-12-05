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

has_text() { [[ "$1" =~ [^[:space:]] ]]; }

# Allowlist rows: pattern<TAB>path glob<TAB>reason. Pattern is a banned row's regex or message.
# Glob uses matches_glob: shell pattern against the repo-relative path or the file name; * crosses /.
allow_file="${HARNESS_PATTERN_ALLOW:-$script_dir/../.harness/pattern-allow.tsv}"
allow_rows=""
if [[ -f "$allow_file" ]]; then
  n=0
  while IFS= read -r arow || [[ -n "$arow" ]]; do
    n=$((n + 1))
    [[ -z "$arow" || "$arow" == \#* ]] && continue
    a_pat="${arow%%$'\t'*}"
    a_rest="${arow#*$'\t'}"
    a_glob="${a_rest%%$'\t'*}"
    a_reason="${a_rest#*$'\t'}"
    if [[ "$a_rest" == "$arow" || "$a_reason" == "$a_glob" ]] || ! has_text "$a_pat" || ! has_text "$a_glob"; then
      echo "check-patterns: bad allow row $n in $allow_file: need pattern, glob and reason: $arow" >&2
      exit 1
    fi
    if ! has_text "$a_reason"; then
      echo "check-patterns: allow row $n in $allow_file has no reason: $arow" >&2
      exit 1
    fi
    allow_rows="$allow_rows$arow"$'\n'
  done <"$allow_file"
fi

is_allowed() { # regex message path
  local arow a_pat a_rest a_glob
  [[ -n "$allow_rows" ]] || return 1
  while IFS= read -r arow; do
    [[ -n "$arow" ]] || continue
    a_pat="${arow%%$'\t'*}"
    a_rest="${arow#*$'\t'}"
    a_glob="${a_rest%%$'\t'*}"
    [[ "$a_pat" == "$1" || "$a_pat" == "$2" ]] && matches_glob "$3" "$a_glob" && return 0
  done <<<"$allow_rows"
  return 1
}

# Echo "ok" if the text has an inline marker with a reason, "noreason" if the marker has none.
marker_state() {
  local rest
  [[ "$1" == *harness-allow:* ]] || return 0
  rest="${1#*harness-allow:}"
  rest="${rest//\*\//}"
  rest="${rest//-->/}"
  if has_text "$rest"; then echo ok; else echo noreason; fi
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
    [[ -z "$path" || "$path" == ".harness/banned-patterns.tsv" || "$path" == ".harness/pattern-allow.tsv" ]] && continue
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
        is_allowed "$regex" "$message" "$path" && continue
        state=$(marker_state "${hit#*:}")
        if [[ -z "$state" && "$lineno" -gt 1 ]]; then
          state=$(marker_state "$(sed -n "$((lineno - 1))p" <"$path")")
        fi
        [[ "$state" == "ok" ]] && continue
        note=""
        [[ "$state" == "noreason" ]] && note=" (harness-allow marker ignored: it needs a reason after the colon)"
        if [[ "$mode" == "all" ]]; then
          printf 'pattern-debt: %s:%s: %s%s\n' "$path" "$lineno" "$message" "$note"
        else
          printf 'banned-pattern: %s:%s: %s%s\n' "$path" "$lineno" "$message" "$note"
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
