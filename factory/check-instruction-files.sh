#!/usr/bin/env bash
# Instruction and hook surfaces. List a diff, or hash a tree.
#
# Usage:
#   check-instruction-files.sh --repo DIR [--base REF] [--head REF]
#   check-instruction-files.sh --hash DIR
#
# Default diff is origin/main...HEAD (gate passes the config base_branch).
# Exit 1 when the diff lists any matching path; exit 0 when none.
set -euo pipefail

die() { printf 'check-instruction-files: %s\n' "$*" >&2; exit 2; }

is_surface() {
  local p="${1#./}"
  case "$p" in
    AGENTS.md|*/AGENTS.md) return 0 ;;
    CLAUDE.md|*/CLAUDE.md) return 0 ;;
    GEMINI.md|*/GEMINI.md) return 0 ;;
    .claude/settings.json) return 0 ;;
    .claude/hooks|.claude/hooks/*) return 0 ;;
    .claude/agents|.claude/agents/*) return 0 ;;
    .claude/skills|.claude/skills/*) return 0 ;;
    skills|skills/*) return 0 ;;
    .grok|.grok/*) return 0 ;;
    .codex|.codex/*) return 0 ;;
    .agents|.agents/*) return 0 ;;
    .github/workflows|.github/workflows/*) return 0 ;;
    guards|guards/*) return 0 ;;
    # checks.d replaces the auto-detected checks; the others decide what the checks run and allow.
    .harness/checks.d|.harness/checks.d/*) return 0 ;;
    .harness-verify|.harness/banned-patterns.tsv|.harness/pattern-allow.tsv) return 0 ;;
  esac
  return 1
}

# Hex sha256 of a file (or stdin when no arg), on macOS, Linux and Git Bash.
sha256_of() {
  local out
  if command -v shasum >/dev/null 2>&1; then out=$(shasum -a 256 "$@") || return 1
  elif command -v sha256sum >/dev/null 2>&1; then out=$(sha256sum "$@") || return 1
  else
    local py=python3
    command -v python3 >/dev/null 2>&1 || py=python
    out=$("$py" -c 'import hashlib,sys
d=open(sys.argv[1],"rb") if len(sys.argv)>1 else sys.stdin.buffer
print(hashlib.sha256(d.read()).hexdigest())' "$@") || return 1
  fi
  out=${out//$'\r'/}
  printf '%s\n' "${out%% *}"
}

hash_tree() {
  local root="$1"
  [[ -d "$root" ]] || die "missing tree $root"
  local digest h
  digest=$(
    cd "$root"
    # Links are hashed by their target text, the same bytes a Windows text-pointer
    # checkout stores. Edits made through a link land in skills/, hashed as files.
    find . -name .git -prune -o \( -type f -o -type l \) -print | sed 's|^\./||' | sort | while IFS= read -r rel; do
      if is_surface "$rel"; then
        if [[ -L "$rel" ]]; then
          h=$(printf '%s' "$(readlink "$rel")" | sha256_of) || exit 1
        else
          h=$(sha256_of "$rel") || exit 1  # errexit is off in here; fail closed by hand
        fi
        printf '%s %s  %s\n' "$rel" "$h" "$rel"
      fi
    done
  ) || die "could not hash a file under $root"
  printf '%s\n' "$digest" | sha256_of
}

list_diff() {
  local repo="$1"
  local base="$2"
  local head="$3"
  local line rest old new diff
  [[ -d "$repo" ]] || die "missing repo $repo"
  diff=$(git -C "$repo" diff --name-status "$base...$head") || die "git diff failed"
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    rest="${line#*$'\t'}"
    old="${rest%%$'\t'*}"
    new=""
    if [[ "$rest" == *$'\t'* ]]; then
      new="${rest#*$'\t'}"
    fi
    if is_surface "$old"; then
      printf '%s\n' "$old"
    fi
    if [[ -n "$new" ]] && is_surface "$new"; then
      printf '%s\n' "$new"
    fi
  done <<<"$diff"
}

repo=""
base=""
head=""
hash_dir=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      [[ $# -ge 2 ]] || die "missing value for --repo"
      repo=$2
      shift 2
      ;;
    --base)
      [[ $# -ge 2 ]] || die "missing value for --base"
      base=$2
      shift 2
      ;;
    --head)
      [[ $# -ge 2 ]] || die "missing value for --head"
      head=$2
      shift 2
      ;;
    --hash)
      [[ $# -ge 2 ]] || die "missing value for --hash"
      hash_dir=$2
      shift 2
      ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *)
      die "bad argument: $1"
      ;;
  esac
done

if [[ -n "$hash_dir" ]]; then
  hash_tree "$hash_dir"
  exit 0
fi
[[ -n "$repo" ]] || die "usage: check-instruction-files.sh --repo DIR [--base REF] [--head REF]"
base=${base:-origin/main}
head=${head:-HEAD}
hits=$(list_diff "$repo" "$base" "$head" | sort -u)
if [[ -n "$hits" ]]; then
  printf '%s\n' "$hits"
  exit 1
fi
exit 0
