#!/bin/bash
# PreToolUse hook: deny destructive shell commands and the harness guardrails.
# Reads the hook event on stdin (camelCase and snake_case keys).
# Fail closed when Python 3 is missing. A deny is JSON on stdout and exit 0.
PY=""
for python_candidate in python3 python; do
  if command -v "$python_candidate" >/dev/null 2>&1 && "$python_candidate" -c 'import sys; sys.exit(sys.version_info.major != 3)' >/dev/null 2>&1; then
    PY="$(command -v "$python_candidate")"
    break
  fi
done
if [ -z "$PY" ]; then
  printf '%s\n' '{"decision":"deny","reason":"deny-dangerous: python3 is required."}'
  exit 0
fi
read -r -d '' PROGRAM <<'PYEOF' || true
import json, os, re, sys
try:
    ev = json.load(sys.stdin)
except Exception:
    sys.exit(0)
inp = ev.get("toolInput") or ev.get("tool_input") or {}
cmd = inp.get("command") if isinstance(inp, dict) else None
if not isinstance(cmd, str):
    sys.exit(0)

def deny(why):
    reason = f"deny-dangerous: {why}. Ask the user to run this themselves: {cmd[:200]}"
    print(json.dumps({
        "decision": "deny",
        "reason": reason,
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        },
    }))
    sys.exit(0)

rules = [
    (r"--yolo\b", "--yolo"),
    (r"--always-approve\b", "--always-approve"),
    (r"--dangerously-", "--dangerously-*"),
    (r"\bbypassPermissions\b", "bypassPermissions"),
    (r"(?<![\w])\.grok/auth\.json(?![\w])", "read of ~/.grok/auth.json"),
    (r"\bsecurity\s+find-", "keychain read (security find-*)"),
    (r"(?<![\w])\.env(?![\w])", "read of a .env file"),
    (r"\brm\s+(-[a-zA-Z]*r[a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*r|-r\s+-f|-f\s+-r)\s+(/|~|\$HOME|\.\.)/?\*?(\s|$)", "recursive delete of root, home, or parent"),
    (r"\bgit\s+push\b.*(\s--force(?!-with-lease)\b|\s-f\b)", "force push"),
    (r"\bgit\s+(reset\s+--hard|clean\s+-[a-zA-Z]*f|checkout\s+--\s+\.)", "discards uncommitted work"),
    (r"\bmkfs(\.|\s)", "filesystem format"),
    (r"\bdd\s+if=", "raw disk write"),
    (r">\s*/dev/sd[a-z]", "raw disk write"),
    (r"\bchmod\s+(-R\s+)?777\s+/(\s|$)", "world-writable root"),
    (r"(curl|wget)\s+[^|]*\|\s*(sudo\s+)?(ba)?sh\b", "pipe from network to shell"),
    (r":\(\)\s*\{\s*:\|:&\s*\};:", "fork bomb"),
]
for pat, why in rules:
    if re.search(pat, cmd):
        deny(why)
if re.search(r"\bgit\b[^\n;&|]*\bpush\b", cmd) and os.environ.get("HARNESS_ALLOW_PUSH") != "1":
    deny("git push while HARNESS_ALLOW_PUSH is unset")
sys.exit(0)
PYEOF
exec "$PY" -c "$PROGRAM"
