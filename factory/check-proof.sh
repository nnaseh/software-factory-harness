#!/usr/bin/env bash
# Check proof files by path. Prints path and byte size only, never file contents.
#
# Usage:
#   factory/check-proof.sh [--root DIR] [--map FILE] [path...]
#
# With no paths, read `Proof file:` paths from the feature map. The template
# placeholder proof/feature-name.txt is skipped while the map still says it is
# a template. A required path must exist, be a file, and be non-empty.
# Exit 0 when every required path passes, or when none are required.
set -euo pipefail

root="."
map=""
paths=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --root)
      root="${2:-}"
      shift 2
      ;;
    --map)
      map="${2:-}"
      shift 2
      ;;
    -h|--help)
      echo "usage: check-proof.sh [--root DIR] [--map FILE] [path...]" >&2
      exit 2
      ;;
    --)
      shift
      paths+=("$@")
      break
      ;;
    -*)
      echo "check-proof: unknown option $1" >&2
      exit 2
      ;;
    *)
      paths+=("$1")
      shift
      ;;
  esac
done

if [[ -z "$root" || ! -d "$root" ]]; then
  echo "check-proof: missing root $root" >&2
  exit 2
fi
root=$(cd -P "$root" && pwd)

if [[ ${#paths[@]} -eq 0 ]]; then
  if [[ -z "$map" ]]; then
    map="$root/.harness/feature-map.md"
  fi
  if [[ ! -f "$map" ]]; then
    exit 0
  fi
  template=0
  if grep -q 'Template. No product is targeted.' "$map"; then
    template=1
  fi
  while IFS= read -r line; do
    [[ "$line" == *"Proof file:"* ]] || continue
    path="${line#*Proof file:}"
    path="${path#"${path%%[![:space:]]*}"}"
    path="${path%\`*}"
    path="${path#\`}"
    path="${path%%\`*}"
    path="${path%% *}"
    [[ -n "$path" ]] || continue
    if [[ "$template" -eq 1 && "$path" == "proof/feature-name.txt" ]]; then
      continue
    fi
    paths+=("$path")
  done <"$map"
fi

if [[ ${#paths[@]} -eq 0 ]]; then
  exit 0
fi

fail=0
for rel in "${paths[@]}"; do
  case "$rel" in
    *".."*)
      echo "proof: reject $rel" >&2
      fail=1
      continue
      ;;
  esac
  if [[ "$rel" == /* ]]; then
    file="$rel"
  else
    file="$root/$rel"
  fi
  case "$file" in
    "$root"/*) ;;
    *)
      echo "proof: reject $rel" >&2
      fail=1
      continue
      ;;
  esac
  if [[ ! -f "$file" ]]; then
    echo "proof: missing $rel" >&2
    fail=1
    continue
  fi
  if [[ ! -s "$file" ]]; then
    echo "proof: empty $rel" >&2
    fail=1
    continue
  fi
  bytes=$(wc -c <"$file" | tr -d '[:space:]')
  echo "proof: ok $rel $bytes"
done

exit "$fail"
