#!/usr/bin/env bash
# Scan files against .harness/banned-patterns.tsv.
# Default: changed files in the diff against the base branch. Exit 1 on a match.
# The base is HARNESS_BASE_BRANCH, else factory/config.json base_branch, else main;
# <base> or origin/<base> must resolve. With neither and at most one commit, every
# tracked file is scanned; with neither and more history, it fails and says so.
# HARNESS_PATTERN_SCAN=all: every tracked file, list only, exit 0. Read-only.
# Inline exception: a comment `harness-allow: <reason>` on the line or the line before
# (see marker_state). It covers one banned pattern; a line matching several still fails.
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
cd "${root%$'\r'}"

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
    # Windows Python ends lines with \r\n; command substitution keeps the \r.
    base=${base//$'\r'/}
  fi
  [[ -n "$base" ]] || base=main
  if git rev-parse --verify --quiet "$base" >/dev/null; then
    git diff --name-only --diff-filter=ACMR "${base}...HEAD" >"$filelist" || true
  elif git rev-parse --verify --quiet "origin/$base" >/dev/null; then
    git diff --name-only --diff-filter=ACMR "origin/${base}...HEAD" >"$filelist" || true
  elif [[ "$(git rev-parse --is-shallow-repository 2>/dev/null)" == true* ]]; then
    # A shallow clone hides HEAD^, so "one commit" cannot be told from "history cut off".
    echo "check-patterns: base branch '$base' not found in this shallow clone (neither $base nor origin/$base resolves)." >&2
    echo "check-patterns: fetch the base, e.g. git fetch --deepen=50 origin $base, or set HARNESS_BASE_BRANCH." >&2
    exit 1
  elif ! git rev-parse --verify --quiet "HEAD^" >/dev/null; then
    # No base and at most one commit: everything tracked is new, so scan it all.
    git ls-files >"$filelist"
  else
    echo "check-patterns: base branch '$base' not found (neither $base nor origin/$base resolves)." >&2
    echo "check-patterns: set HARNESS_BASE_BRANCH or base_branch in factory/config.json to the branch this one is compared with." >&2
    exit 1
  fi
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
    arow=${arow%$'\r'}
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

# Inline exception: a comment `harness-allow: <reason>` on the matching line or the line before.
# marker_state TEXT REGEX echoes "ok" when TEXT holds a valid marker for REGEX, nothing when it
# has no marker, else why the marker is void: notcomment, noreason or codereason.
# A marker counts only as a comment: its leader (#, //, /*, <!-- or --) starts the line or follows
# a space, and the code before it has balanced quotes, so a marker inside a string, identifier or
# URL is not one. The reason ends at the comment's closer and must not be the banned code.
marker_state() {
  local before after pre leader="" l q n reason
  [[ "$1" == *harness-allow:* ]] || return 0
  before="${1%%harness-allow:*}"
  after="${1#*harness-allow:}"
  before="${before%"${before##*[![:space:]]}"}"
  for l in '<!--' '/*' '//' '#' '--'; do
    if [[ "$before" == *"$l" ]]; then leader="$l"; break; fi
  done
  pre="${before%"$leader"}"
  if [[ -z "$leader" ]] || [[ -n "$pre" && "$pre" != *[[:space:]] ]]; then echo notcomment; return 0; fi
  pre="${pre//\\?/}"  # an escaped quote (\") does not open or close a string
  for q in '"' "'" '`'; do
    n=${pre//[!$q]/}
    [[ $(( ${#n} % 2 )) -eq 0 ]] || { echo notcomment; return 0; }
  done
  reason="$after"
  case "$leader" in
    '/*') reason="${after%%\*/*}" ;;
    '<!--') reason="${after%%-->*}" ;;
  esac
  reason="${reason//\*\//}"
  reason="${reason//-->/}"
  # The reason needs an ASCII letter. [[:alpha:]] is locale-dependent: Git Bash without a UTF-8
  # locale counts the bytes of a dash (U+2014) as letters, so punctuation passed as a reason.
  [[ "$reason" =~ [abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ] ]] || { echo noreason; return 0; }
  grep -qE -e "$2" <<<"$reason" && { echo codereason; return 0; }
  echo ok
}

# How many banned rows match TEXT. A marker covers one pattern, so a line matching several fails.
regexes=""
while IFS= read -r line || [[ -n "$line" ]]; do
  line=${line%$'\r'}
  [[ -z "$line" || "$line" == \#* ]] && continue
  regexes="$regexes${line%%$'\t'*}"$'\n'
done <"$patterns"
pattern_hits() {
  local r c=0
  while IFS= read -r r; do
    [[ -n "$r" ]] && grep -qE -e "$r" <<<"$1" && c=$((c + 1))
  done <<<"$regexes"
  echo "$c"
}

fail=0
while IFS= read -r line || [[ -n "$line" ]]; do
  line=${line%$'\r'}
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
    path=${path%$'\r'}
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
        state=$(marker_state "${hit#*:}" "$regex")
        if [[ "$state" != "ok" && "$lineno" -gt 1 ]]; then
          prev=$(marker_state "$(sed -n "$((lineno - 1))p" <"$path")" "$regex")
          [[ "$prev" == "ok" || -z "$state" ]] && state="$prev"
        fi
        [[ "$state" == "ok" && "$(pattern_hits "${hit#*:}")" -gt 1 ]] && state=many
        [[ "$state" == "ok" ]] && continue
        case "$state" in
          noreason) note=" (harness-allow marker ignored: it needs a reason after the colon)" ;;
          codereason) note=" (harness-allow marker ignored: its reason is the banned code, not a reason)" ;;
          notcomment) note=" (harness-allow marker ignored: it must be a comment, after #, //, /*, <!-- or --, outside any string; if the line has an odd quote or apostrophe, put the marker on a comment-only line before it)" ;;
          many) note=" (harness-allow marker ignored: it covers one banned pattern and this line matches several; split the line)" ;;
          *) note="" ;;
        esac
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
