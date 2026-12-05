#!/usr/bin/env bash
# Walk test for an ICM workspace: AGENTS.md and CONTEXT.md contracts must resolve.
# Usage: factory/check-walk.sh [ROOT]
# ROOT defaults to the current directory. Standard library only.
# Wraps the vendored icm-architect links checker (scripts/links.py). This is not
# run against the harness tree itself; pass the workspace to check.
set -euo pipefail

script_dir=$(cd -P "$(dirname "$0")" && pwd)
root=$(cd -P "${1:-.}" && pwd)
links="$script_dir/../skills/icm-architect/scripts/links.py"

if [[ ! -f "$links" ]]; then
  printf 'check-walk: missing %s\n' "$links" >&2
  exit 2
fi
if [[ ! -f "$root/AGENTS.md" ]]; then
  printf 'check-walk: AGENTS.md is missing in %s\n' "$root" >&2
  exit 1
fi

# links.py checks markdown links, consumes/produces paths, @-pointers, and
# backticked paths under an Inputs heading, including CONTEXT.md contracts.
exec python3 -I "$links" "$root"
