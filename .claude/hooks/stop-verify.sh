#!/bin/bash
# Stop hook: same checks as factory/bin/gate. Both run factory/checks.sh.
# factory/checks.sh also runs factory/check-patterns.sh. When the verify
# command is not checks.sh, this hook runs the pattern gate itself.
# The command comes from HARNESS_VERIFY_CMD, then .harness-verify, then factory/checks.sh.
# The `stop_hook_active` flag prevents an endless loop.
SELF_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"  # <repo>/.claude/hooks -> <repo>
ROOT="${CLAUDE_PROJECT_DIR:-$SELF_ROOT}"
EVENT="$(cat)"
case "$EVENT" in
  *'"stop_hook_active": true'*|*'"stop_hook_active":true'*|*'"stopHookActive": true'*|*'"stopHookActive":true'*) exit 0 ;;
esac
CMD="${HARNESS_VERIFY_CMD:-}"
if [ -z "$CMD" ] && [ -f "$ROOT/.harness-verify" ]; then
  CMD="$(grep -v '^\s*#' "$ROOT/.harness-verify" | grep -v '^\s*$' | head -1)"
fi
if [ -z "$CMD" ] && [ -f "$ROOT/factory/checks.sh" ]; then
  CMD="bash factory/checks.sh"
fi
[ -n "$CMD" ] || exit 0
case "$CMD" in
  *factory/checks.sh*) ;;
  *)
    if [ -f "$ROOT/factory/check-patterns.sh" ]; then
      POUT="$(cd "$ROOT" && bash factory/check-patterns.sh 2>&1)" || PSTATUS=$?
      PSTATUS="${PSTATUS:-0}"
      if [ "$PSTATUS" -ne 0 ]; then
        TAIL="$(printf '%s' "$POUT" | tail -n 40)"
        PY=""
        for python_candidate in python3 python; do
          if command -v "$python_candidate" >/dev/null 2>&1 && "$python_candidate" -c 'import sys; sys.exit(sys.version_info.major != 3)' >/dev/null 2>&1; then
            PY="$(command -v "$python_candidate")"
            break
          fi
        done
        if [ -n "$PY" ]; then
          "$PY" -c 'import json,sys; print(json.dumps({"decision":"block","reason":"stop-verify: factory/check-patterns.sh exited "+sys.argv[1]+". Fix it before finishing.\n\n"+sys.stdin.read()}))' "$PSTATUS" <<<"$TAIL"
        else
          printf '{"decision":"block","reason":"stop-verify: banned-pattern gate failed (exit %s)."}\n' "$PSTATUS"
        fi
        exit 0
      fi
    fi
    ;;
esac
OUT="$(cd "$ROOT" && bash -c "$CMD" 2>&1)"
STATUS=$?
if [ "$STATUS" -ne 0 ]; then
  TAIL="$(printf '%s' "$OUT" | tail -n 40)"
  # Local compatibility fix: test Python aliases before selecting one.
  PY=""
  for python_candidate in python3 python; do
    if command -v "$python_candidate" >/dev/null 2>&1 && "$python_candidate" -c 'import sys; sys.exit(sys.version_info.major != 3)' >/dev/null 2>&1; then
      PY="$(command -v "$python_candidate")"
      break
    fi
  done
  if [ -n "$PY" ]; then
    "$PY" -c 'import json,sys; print(json.dumps({"decision":"block","reason":"stop-verify: "+sys.argv[1]+" exited "+sys.argv[2]+". Fix it before finishing.\n\n"+sys.stdin.read()}))' "$CMD" "$STATUS" <<<"$TAIL"
  else
    printf '{"decision":"block","reason":"stop-verify: verification command failed (exit %s)."}\n' "$STATUS"
  fi
fi
exit 0
