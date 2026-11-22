#!/usr/bin/env bash
# List banned-pattern matches already in the repo. Read-only. Does not edit files.
set -euo pipefail
script_dir=$(cd -P "$(dirname "$0")" && pwd)
HARNESS_PATTERN_SCAN=all bash "$script_dir/check-patterns.sh"
