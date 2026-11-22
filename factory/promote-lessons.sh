#!/usr/bin/env bash
# Print finding ids seen 2 or more times. Read-only. Does not edit rules or merge.
# A repeated id is printed as "make this a check". The approver proposes a
# banned-pattern row or a test in a factory:needs-human note.
set -euo pipefail

log="${1:-}"
if [[ -z "$log" ]]; then
  if git rev-parse --show-toplevel >/dev/null 2>&1; then
    log="$(git rev-parse --show-toplevel)/.harness/findings.log"
  else
    log=".harness/findings.log"
  fi
fi

if [[ ! -f "$log" ]]; then
  echo "promoted: 0"
  exit 0
fi

tmp=$(mktemp)
awk -F '\t' '
  /^[[:space:]]*$/ || /^#/ { next }
  {
    id = $1
    if (id ~ /^[A-Za-z0-9][A-Za-z0-9_.-]*$/) count[id]++
  }
  END {
    for (id in count) if (count[id] >= 2) printf "%s\t%d\tmake this a check\n", id, count[id]
  }
' "$log" | sort >"$tmp"

if [[ ! -s "$tmp" ]]; then
  echo "promoted: 0"
else
  cat "$tmp"
fi
rm -f "$tmp"
exit 0
