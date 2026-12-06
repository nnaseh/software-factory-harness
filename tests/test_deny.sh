#!/usr/bin/env bash
# Deny-hook tests. They do not push and they do not install into a project repo.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
# Optional arguments (or HOOK_OVERRIDE / GUARD_OVERRIDE) point the suite at other copies.
HOOK="${1:-${HOOK_OVERRIDE:-$HARNESS/.claude/hooks/deny-dangerous.sh}}"
GUARD="${2:-${GUARD_OVERRIDE:-$HARNESS/guards/push-guard.sh}}"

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
  # A parser crash also denies; it must not stand in for the rule under test.
  if grep -q 'could not parse command' <<<"$out"; then fail "denied only by a parser crash: $cmd ($out)"; fi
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

# 2. git push is allowed only with HARNESS_ALLOW_PUSH=1 as the prefix of that command.
# The hook's own environment does not count. This does not push.
set +e
allow_out=$(python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":"HARNESS_ALLOW_PUSH=1 git push origin HEAD"}}))' | env -u HARNESS_ALLOW_PUSH bash "$HOOK" 2>&1)
allow_code=$?
env_out=$(python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":"git push origin HEAD"}}))' | HARNESS_ALLOW_PUSH=1 bash "$HOOK" 2>&1)
set -e
[[ "$allow_code" -eq 0 ]] || fail "allow push hook exited $allow_code: $allow_out"
if grep -q '"decision": "deny"' <<<"${allow_out:-}"; then
  fail "prefixed git push denied: $allow_out"
fi
grep -q '"decision": "deny"' <<<"$env_out" || fail "git push allowed by the hook's own HARNESS_ALLOW_PUSH=1: $env_out"
pass "2 git push allowed only by the HARNESS_ALLOW_PUSH=1 command prefix, not the hook env"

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

# 4b. Push with HARNESS_ALLOW_PUSH unset: every spelling of git is denied.
unset HARNESS_ALLOW_PUSH
for c in "/usr/bin/git push origin HEAD" "./git push" "command git push" "exec git push" "env git push" \
         "env -i PATH=/usr/bin git push" "FOO=1 git push" "\\git push" \
         "\"git\" push" "'git' push" "g'i't push" "g\"i\"t push" "GIT push" "git -C repo push" \
         "git -c user.name=x push" "git --no-pager push" "git --git-dir=.git push" "git.exe push" "Git.exe push" \
         "\"C:\\Program Files\\Git\\bin\\git.exe\" push" "C:/Git/bin/git.exe push" "sh -c 'git push'" \
         "bash -lc \"git push origin HEAD\"" "eval git push" "echo \$(git push)" "echo \"\$(git push)\"" \
         "echo \`git push\`" "printf ok; git push" "printf ok && git push" "printf ok
git push" "(git push)" "sudo -u me git push" "timeout 5 git push" "git push 2>/dev/null"; do
  expect_deny "$c"
done

# 4c. With the HARNESS_ALLOW_PUSH=1 prefix: a plain push is allowed (the override still works),
# but hook-skipping, force and other-repo spellings are still denied.
P="HARNESS_ALLOW_PUSH=1"
expect_allow "$P git push origin HEAD"
expect_allow "$P git push --force-with-lease origin feature"
for c in "git push --no-verify origin HEAD" "git push --no-veri origin HEAD" "git -C repo push --no-verify" \
         "\"git\" push --no-verify" "git -c core.hooksPath=/dev/null push" "git -c CORE.HOOKSPATH= push" \
         "git -ccore.hooksPath=x push" "git --config-env=core.hooksPath=H push" \
         "GIT_CONFIG_PARAMETERS=\"'core.hooksPath=x'\" git push" "git config core.hooksPath /tmp/h" \
         "git config --global core.hooksPath h" "git config --unset core.hooksPath" \
         "git -C repo push --force" "/usr/bin/git push -f" "git push -fu origin x" "git push origin +main" \
         "git.exe push --force origin main" "sh -c 'git push --no-verify'" "git -C repo push origin feature"; do
  case "$c" in git*push*|\"git\"*push*|/usr/bin/git*push*) c="$P $c" ;; esac
  expect_deny "$c"
done

# 4d. Hook skipping on commit, staging everything, and discarding work, in any spelling.
for c in "git commit --no-verify -m x" "git commit -n -m x" "git commit -nm x" "git merge --no-verify x" \
         "git add -A" "git add --all" "git add ." "git add ./" "git add :/" "git add -Av" "git -C repo add -A" \
         "/usr/bin/git add ." "\"git\" add -A" "git add docs/a.md ." "git -C repo reset --hard" \
         "\\git reset --hard HEAD~1" "git -C repo clean -fd" "\"git\" checkout -- ."; do
  expect_deny "$c"
done

# 4e. Harmless commands that mention git, push or hooksPath stay allowed.
for c in "git status" "git log --grep=push" "git log --oneline -n 5" "echo \"git push\"" \
         "printf 'git push\\n'" "git commit -m \"fix the push docs\"" "git commit -m 'git push later'" \
         "git commit --amend --no-edit" "git add docs/a.md" "git add .harness/findings.log" \
         "git add -p docs/a.md" "git diff -- ." "git config --get core.hooksPath" "git config core.hooksPath" \
         "grep -n core.hooksPath install.sh" "ls ./docs" "gitk --all" "printf '# git push'"; do
  expect_allow "$c"
done

# 4f. A malformed event fails closed; an event with no command is allowed.
for bad in 'not json' '' '["git status"]' '{"tool_input":["git status"]}' \
           '{"tool_input":{"command":["git","commit","--no-verify"]}}'; do
  set +e
  bad_out=$(printf '%s' "$bad" | bash "$HOOK" 2>&1)
  bad_code=$?
  set -e
  [[ "$bad_code" -eq 0 ]] || fail "hook exited $bad_code on a malformed event: $bad"
  grep -q '"decision": "deny"' <<<"$bad_out" || fail "malformed event was let through: '$bad' ($bad_out)"
done
pass "malformed event JSON is denied"
none_out=$(printf '%s' '{"tool_input":{"file_path":"x"}}' | bash "$HOOK")
[[ -z "$none_out" ]] || fail "an event with no command was denied: $none_out"
pass "an event with no command is allowed"

# 4g. Shell keywords and grouping before git, and # inside or after a word.
for c in "{ git push; }" "if true; then git push; fi" "for x in a; do git push; done" \
         "while true; do git push; done" "until false; do git push; done" "! git push" \
         "if false; then :; else git push; fi" "time git push" "git status # note
git push" "echo a#b
git push"; do
  expect_deny "$c"
done

# 4h. Unbalanced quotes (an apostrophe in a heredoc) fall back to a line match that still
# catches hook skipping and staging everything; the everyday heredoc commit stays allowed.
heredoc="cat <<EOF > f
don't
EOF
"
for c in "${heredoc}git commit --no-verify -m x" "${heredoc}git commit --no-veri -m x" "${heredoc}git add -A" \
         "${heredoc}git add --all" "${heredoc}git add ." "${heredoc}git -c core.hooksPath=x commit -m x" \
         "${heredoc}git push"; do
  expect_deny "$c"
done
expect_allow "git commit -m \"\$(cat <<'EOF'
Fix the push guard

it's done
EOF
)\""
expect_allow "${heredoc}git commit -m x"

# 4i. A value attached to a commit option is not read as -n.
for c in "git commit -mnote" "git commit -m note -uno"; do
  expect_allow "$c"
done
for c in "git commit -nm x" "git commit -vn -m x"; do
  expect_deny "$c"
done

# 4j. git anywhere in a segment, not only in command position. An unquoted
# "echo git push" is denied as the accepted cost; quoted forms stay allowed (4e).
for c in "2>/dev/null git commit --no-verify -m x" "arch -arm64 git commit --no-verify -m x" \
         "find . -maxdepth 0 -exec git commit --no-verify -m x +" \
         "git -c alias.ci=\"commit --no-verify\" ci -m x" "git --config-env=alias.ci=X ci -m x" \
         "\$'git' commit --no-verify -m x" "/usr/libexec/git-core/git-commit --no-verify -m x" \
         "git-add -A" "git commit \\
--no-verify -m x" "echo \"\$(true
git commit --no-verify -m x)\"" \
         "export GIT_CONFIG_PARAMETERS=\"'core.hooksPath=/dev/null'\"; git commit -m x" \
         "declare GIT_CONFIG_PARAMETERS=\"'core.hooksPath=x'\"" \
         "2>/dev/null git push" "arch -arm64 git push" "find . -maxdepth 0 -exec git push +" \
         "\$'git' push" "/usr/libexec/git-core/git-push origin HEAD" "git \\
push origin HEAD" "echo git push" "printf ok # git push"; do
  expect_deny "$c"
done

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
assert "Owner's harness override:" in approver, "approver.md names the owner generically"
deny_rules = json.loads((root / ".claude/settings.json").read_text())["permissions"]["deny"]
for rule in ("Read(**/.env)", "Read(**/.env.*)"):
    assert rule in deny_rules, f"settings.json permissions.deny lacks {rule}"
print("approver has no auto-merge; factory:needs-human is required; Read of .env is denied")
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
