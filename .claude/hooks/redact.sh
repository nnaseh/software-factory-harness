#!/bin/bash
# PostToolUse hook: redact secret-shaped text from the hook event.
# This script lives in the repo. It does not read auth files, the keychain, or .env files.
# No secret-shaped text: print nothing and exit 0. Otherwise print the scrubbed event.
PY=""
for python_candidate in python3 python; do
  if command -v "$python_candidate" >/dev/null 2>&1 && "$python_candidate" -c 'import sys; sys.exit(sys.version_info.major != 3)' >/dev/null 2>&1; then
    PY="$(command -v "$python_candidate")"
    break
  fi
done
[ -n "$PY" ] || exit 0
read -r -d '' PROGRAM <<'PYEOF' || true
import re, sys
raw = sys.stdin.read()
patterns = [
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"(?i)\b(?:sk-[A-Za-z0-9]{10,}|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16})\b"),
    re.compile(r"(?i)(authorization:\s*bearer\s+)\S+"),
    re.compile(r"(?i)\b((?:api[_-]?key|secret|token|password)\s*[=:]\s*)\S+"),
]
def scrub(text):
    for pattern in patterns:
        text = pattern.sub(lambda m: "[REDACTED]" if m.lastindex is None else m.group(1) + "[REDACTED]", text)
    return text
cleaned = scrub(raw)
if cleaned != raw:
    sys.stdout.write(cleaned)
    if not cleaned.endswith("\n"):
        sys.stdout.write("\n")
PYEOF
exec "$PY" -c "$PROGRAM"
