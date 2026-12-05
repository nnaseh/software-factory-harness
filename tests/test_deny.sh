#!/usr/bin/env bash
# Deny-hook tests. They do not push and they do not install into a project repo.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
HOOK="$HARNESS/.claude/hooks/deny-dangerous.sh"
GUARD="$HARNESS/guards/push-guard.sh"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

run_hook() {
  local cmd="$1"
  python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":sys.argv[1]}}))' "$cmd" | bash "$HOOK"
}

expect_deny() {
  local cmd="$1"
  local out code
  set +e
  out=$(run_hook "$cmd" 2>&1)
  code=$?
  set -e
  [[ "$code" -eq 0 ]] || fail "hook exited $code for: $cmd"
  grep -q '"decision": "deny"' <<<"$out" || fail "not denied: $cmd ($out)"
  pass "denied: $cmd"
}

expect_allow() {
  local cmd="$1"
  local out code
  set +e
  out=$(run_hook "$cmd" 2>&1)
  code=$?
  set -e
  [[ "$code" -eq 0 ]] || fail "hook exited $code for: $cmd"
  if grep -q '"decision": "deny"' <<<"${out:-}"; then
    fail "denied an allowed command: $cmd ($out)"
  fi
  pass "allowed: $cmd"
}

# 1. git push is blocked when HARNESS_ALLOW_PUSH is unset.
set +e
block_out=$(env -u HARNESS_ALLOW_PUSH python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":"git push origin HEAD"}}))' | env -u HARNESS_ALLOW_PUSH bash "$HOOK" 2>&1)
block_code=$?
set -e
[[ "$block_code" -eq 0 ]] || fail "unset push hook exited $block_code"
grep -q '"decision": "deny"' <<<"$block_out" || fail "unset git push was not denied: $block_out"
grep -q 'HARNESS_ALLOW_PUSH' <<<"$block_out" || fail "unset git push did not name the variable: $block_out"
pass "1 git push blocked when HARNESS_ALLOW_PUSH is unset"

# 2. git push is allowed when HARNESS_ALLOW_PUSH=1. This does not push.
set +e
allow_out=$(python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":"git push origin HEAD"}}))' | HARNESS_ALLOW_PUSH=1 bash "$HOOK" 2>&1)
allow_code=$?
set -e
[[ "$allow_code" -eq 0 ]] || fail "allow push hook exited $allow_code: $allow_out"
if grep -q '"decision": "deny"' <<<"${allow_out:-}"; then
  fail "git push denied while HARNESS_ALLOW_PUSH=1: $allow_out"
fi
pass "2 git push allowed by deny-dangerous when HARNESS_ALLOW_PUSH=1"

set +e
guard_out=$(HARNESS_ALLOW_PUSH=1 "$GUARD" </dev/null 2>&1)
guard_code=$?
set -e
[[ "$guard_code" -eq 0 ]] || fail "push guard exited $guard_code: $guard_out"
grep -q 'would be allowed' <<<"$guard_out" || fail "push guard did not report it would allow a push: $guard_out"
pass "2b push guard would allow a push when HARNESS_ALLOW_PUSH=1"

# 3. Auto-approve flags are denied.
expect_deny "grok --yolo -p hi"
expect_deny "claude --always-approve"
expect_deny "claude --dangerously-skip-permissions"
expect_deny "claude --dangerously-bypass-approvals"
expect_deny "start --bypassPermissions"

# 4. Credential reads are denied.
expect_deny "cat ~/.grok/auth.json"
expect_deny "cat \$HOME/.grok/auth.json"
expect_deny "security find-generic-password -s grok"
expect_deny "security find-internet-password -s host"
expect_deny "cat .env"
expect_deny "cat .env.local"
expect_deny "source app/.env"

# A normal command is not denied.
expect_allow "printf ok"

# 5. Approver still has no auto-merge, and factory:needs-human is required.
python3 - "$HARNESS" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
sys.dont_write_bytecode = True
sys.path.insert(0, str(root / "factory/bin"))
from portable import follow  # core.symlinks=false leaves the skill links as text files
cfg = json.loads((root / "factory/config.json").read_text())
assert cfg["auto_merge"] is False, cfg.get("auto_merge")
assert cfg["human_merge_required"] is True
assert cfg["labels"]["needs_human"] == "factory:needs-human"
assert "merge_method" not in cfg
for path in [
    root / ".claude/agents/approver.md",
    follow(root / ".claude/skills/factory/SKILL.md"),
    root / "factory/bin/job",
    root / "factory/GUARDRAILS.md",
]:
    text = path.read_text()
    assert "factory:needs-human" in text, path
    assert "gh pr merge" not in text, path
approver = (root / ".claude/agents/approver.md").read_text()
assert "ESCALATE" in approver and "APPROVE" not in approver
print("approver has no auto-merge; factory:needs-human is required")
PY
pass "5 approver has no auto-merge and factory:needs-human is required"

# 6. This suite does not push. A tracking origin may already exist.
[[ -z "${HARNESS_ALLOW_PUSH:-}" ]] || fail "HARNESS_ALLOW_PUSH is set"
if git -C "$HARNESS" remote | grep -qx origin; then
  pass "6 origin is configured and this suite does not push"
else
  pass "6 no origin remote and this suite does not push"
fi

# Shared gate: stop-verify and the factory gate name the same checks script.
cmd=$(grep -v '^[[:space:]]*#' "$HARNESS/.harness-verify" | grep -v '^[[:space:]]*$' | head -1)
[[ "$cmd" == "bash factory/checks.sh" ]] || fail "shared gate command is '$cmd'"
grep -q 'factory/checks.sh' "$HARNESS/.claude/hooks/stop-verify.sh" || fail "stop-verify does not name factory/checks.sh"
grep -q 'checks.sh' "$HARNESS/factory/bin/gate" || fail "gate does not name checks.sh"
pass "shared gate is factory/checks.sh"

# Settings call the in-repo redactor.
if grep -q '\$HOME/.grok/hooks/redact.sh' "$HARNESS/.claude/settings.json"; then
  fail "settings point outside the repo for redact.sh"
fi
grep -q '.claude/hooks/redact.sh' "$HARNESS/.claude/settings.json" || fail "settings do not call the in-repo redactor"
pass "redact hook is .claude/hooks/redact.sh"

# The redactor scrubs a secret-shaped assignment and does not need a credential file.
redact_out=$(printf 'token=supersecretvalue1\n' | bash "$HARNESS/.claude/hooks/redact.sh")
grep -q 'token=\[REDACTED\]' <<<"$redact_out" || fail "redactor left the token: $redact_out"
pass "redactor scrubbed a secret-shaped assignment"

echo "ALL PASS"
