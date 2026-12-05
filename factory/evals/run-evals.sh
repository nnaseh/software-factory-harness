#!/usr/bin/env bash
# Run factory/evals/cases. Stdlib python. No network.
set -euo pipefail
here=$(cd -P "$(dirname "$0")" && pwd)
exec python3 "$here/run_evals.py" "$@"
