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
    .grok|.grok/*) return 0 ;;
    .codex|.codex/*) return 0 ;;
    .agents|.agents/*) return 0 ;;
    .github/workflows|.github/workflows/*) return 0 ;;
    guards|guards/*) return 0 ;;
  esac
  return 1
}

hash_tree() {
  local root="$1"
  [[ -d "$root" ]] || die "missing tree $root"
  local digest
  digest=$(
    cd "$root"
    find . -name .git -prune -o -type f -print | sed 's|^\./||' | sort | while IFS= read -r rel; do
      if is_surface "$rel"; then
        printf '%s ' "$rel"
        shasum -a 256 "$rel"
      fi
    done
  )
  printf '%s\n' "$digest" | shasum -a 256 | awk '{print $1}'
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
