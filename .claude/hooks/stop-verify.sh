#!/bin/bash
# Stop hook: same checks as factory/bin/gate. Both run factory/checks.sh.
# factory/checks.sh also runs factory/check-patterns.sh. When the verify
# command is not checks.sh, this hook runs the pattern gate itself.
# The command comes from HARNESS_VERIFY_CMD, then .harness-verify, then factory/checks.sh.
# In a git repo .harness-verify is read from HEAD, so an uncommitted edit cannot weaken it.
# A second stop after a failure still blocks. stop_hook_active is not a pass.
# HARNESS_STOP_VERIFY stops the hook from running again inside the check it started.
SELF_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"  # <repo>/.claude/hooks -> <repo>
ROOT="${CLAUDE_PROJECT_DIR:-$SELF_ROOT}"
EVENT="$(cat)"
if [ -n "${HARNESS_STOP_VERIFY:-}" ]; then
  exit 0
fi
export HARNESS_STOP_VERIFY=1
IN_GIT=0
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  IN_GIT=1
  status_out=$(git -C "$ROOT" status --porcelain --untracked-files=normal) || status_out="dirty"
  # No tracked changes and no untracked files against HEAD: nothing to check.
  if [ -z "$status_out" ]; then
    exit 0
  fi
fi
: "${EVENT:-}"
CMD="${HARNESS_VERIFY_CMD:-}"
if [ -z "$CMD" ]; then
  VERIFY_TEXT=""
  if [ "$IN_GIT" -eq 1 ]; then
    # Committed copy only. No .harness-verify in HEAD falls through to factory/checks.sh.
    VERIFY_TEXT="$(git -C "$ROOT" show HEAD:./.harness-verify 2>/dev/null)" || VERIFY_TEXT=""
  elif [ -f "$ROOT/.harness-verify" ]; then
    VERIFY_TEXT="$(cat "$ROOT/.harness-verify")"
  fi
  CMD="$(printf '%s\n' "$VERIFY_TEXT" | tr -d '\r' | grep -v '^\s*#' | grep -v '^\s*$' | head -1)"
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
