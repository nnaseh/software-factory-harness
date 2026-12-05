#!/usr/bin/env bash
# Stop hook: skip a clean tree, keep blocking after a failed stop, do not re-enter.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
HOOK="$HARNESS/.claude/hooks/stop-verify.sh"
tmp=$(mktemp -d /tmp/factory-harness-stop.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

repo="$tmp/repo"
mkdir -p "$repo"
git -C "$repo" init -b main >/dev/null
git -C "$repo" config user.email fixture@example.com
git -C "$repo" config user.name fixture
git -C "$repo" commit --allow-empty -m init >/dev/null

run_hook() {
  # $1 is "guard" to simulate re-entry. Remaining env is set by the caller.
  local mode="$1"
  shift
  if [[ "$mode" == "guard" ]]; then
    HARNESS_STOP_VERIFY=1 bash "$HOOK"
  else
    env -u HARNESS_STOP_VERIFY bash "$HOOK"
  fi
}

clean_out=$(printf '%s' '{"stop_hook_active":true}' | CLAUDE_PROJECT_DIR="$repo" HARNESS_VERIFY_CMD="false" run_hook open)
[[ -z "$clean_out" ]] || fail "clean tree ran checks: $clean_out"
pass "clean tree skips checks even when stop_hook_active is set"

echo x >"$repo/untracked.txt"
dirty_out=$(printf '%s' '{"stop_hook_active":true}' | CLAUDE_PROJECT_DIR="$repo" HARNESS_VERIFY_CMD="false" run_hook open)
grep -q '"decision": "block"' <<<"$dirty_out" || fail "dirty second stop did not block: $dirty_out"
grep -q 'false' <<<"$dirty_out" || fail "block summary omitted the command: $dirty_out"
again=$(printf '%s' '{"stop_hook_active": true}' | CLAUDE_PROJECT_DIR="$repo" HARNESS_VERIFY_CMD="false" run_hook open)
grep -q '"decision": "block"' <<<"$again" || fail "another stop passed after failure: $again"
pass "a failed check still blocks on the next stop"

guard_out=$(printf '%s' '{}' | CLAUDE_PROJECT_DIR="$repo" HARNESS_VERIFY_CMD="false" run_hook guard)
[[ -z "$guard_out" ]] || fail "re-entered hook ran checks: $guard_out"
pass "stop-verify does not re-enter itself"

echo "ALL PASS"
