#!/usr/bin/env bash
# Guardrail tests. Fixtures live under /tmp and are removed on exit.
# Does not push the harness and does not install into a real project repo.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
# An optional first argument (or GUARD_OVERRIDE) points the suite at another copy of the guard.
GUARD="${1:-${GUARD_OVERRIDE:-$HARNESS/guards/push-guard.sh}}"
tmp=$(mktemp -d /tmp/factory-harness-test.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# 1. Block when the allow variable is unset.
set +e
block_out=$(env -u HARNESS_ALLOW_PUSH "$GUARD" </dev/null 2>&1)
block_code=$?
set -e
[[ "$block_code" -ne 0 ]] || fail "unset guard exited 0"
grep -q 'push blocked' <<<"$block_out" || fail "unset guard did not say push blocked"
pass "1 push blocked when HARNESS_ALLOW_PUSH is unset ($block_out)"

# 2. Report that a push would be allowed. Do not push.
set +e
allow_out=$(HARNESS_ALLOW_PUSH=1 "$GUARD" </dev/null 2>&1)
allow_code=$?
set -e
[[ "$allow_code" -eq 0 ]] || fail "allow guard exited $allow_code: $allow_out"
grep -q 'would be allowed' <<<"$allow_out" || fail "allow guard did not report it would allow a push"
pass "2 push would be allowed when HARNESS_ALLOW_PUSH=1 ($allow_out)"

# Direct pushes to main stay blocked even when the variable is set.
set +e
main_out=$(printf 'refs/heads/main aaaa refs/heads/main bbbb\n' | HARNESS_ALLOW_PUSH=1 "$GUARD" origin nowhere 2>&1)
main_code=$?
set -e
[[ "$main_code" -ne 0 ]] || fail "push to main was allowed"
grep -q 'direct push' <<<"$main_out" || fail "main push was not named: $main_out"
pass "2b direct push to main stays blocked"

# 2c. A core.hooksPath that git -c hands to the hook through its env is refused even with the variable set.
for spec in "GIT_CONFIG_PARAMETERS='core.hooksPath'='/tmp/h'" "GIT_CONFIG_KEY_0=CORE.HOOKSPATH"; do
  set +e
  hp_out=$(env HARNESS_ALLOW_PUSH=1 GIT_CONFIG_COUNT=1 "$spec" "$GUARD" </dev/null 2>&1)
  hp_code=$?
  set -e
  [[ "$hp_code" -ne 0 ]] || fail "push allowed with $spec: $hp_out"
  grep -q 'core.hooksPath' <<<"$hp_out" || fail "hooksPath reason missing for $spec: $hp_out"
done
pass "2c push guard refuses core.hooksPath carried in GIT_CONFIG_PARAMETERS or GIT_CONFIG_KEY_n"

# 3. Approver config and instructions: no auto-merge, needs-human required.
python3 - "$HARNESS" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
cfg = json.loads((root / "factory/config.json").read_text())
assert cfg["auto_merge"] is False, cfg.get("auto_merge")
assert cfg["human_merge_required"] is True
assert cfg["labels"]["needs_human"] == "factory:needs-human"
assert "merge_method" not in cfg, cfg.get("merge_method")
sys.dont_write_bytecode = True
sys.path.insert(0, str(root / "factory/bin"))
from portable import follow  # core.symlinks=false leaves the skill links as text files
skill_path = follow(root / ".claude/skills/factory/SKILL.md")
files = [
    root / ".claude/agents/approver.md",
    skill_path,
    root / "factory/bin/job",
    root / "factory/GUARDRAILS.md",
    root / "factory/config.json",
]
banned = ("gh pr merge", 'gh("pr", "merge"', "merge_method")
for path in files:
    text = path.read_text()
    assert "factory:needs-human" in text, path
    for bad in banned:
        assert bad not in text, (path, bad)
approver = (root / ".claude/agents/approver.md").read_text()
assert "ESCALATE" in approver
assert "APPROVE" not in approver
skill = skill_path.read_text()
assert "never merges" in skill
print("approver has no auto-merge; factory:needs-human is required")
PY
pass "3 approver has no auto-merge and factory:needs-human is required"

# 4. This suite does not push the harness. A tracking origin may already exist.
[[ -z "${HARNESS_ALLOW_PUSH:-}" ]] || fail "HARNESS_ALLOW_PUSH is set"
if git -C "$HARNESS" remote | grep -qx origin; then
  pass "4 origin is configured and this suite does not push"
else
  pass "4 no origin remote and this suite does not push"
fi

# 5. Gate runs a placeholder checks.sh in a throwaway repo.
gate="$tmp/gate"
mkdir -p "$gate/factory/bin" "$gate/factory/jobs/001-placeholder/round-1"
. "$HARNESS/tests/lib.sh"
copy_gate "$gate/factory/bin"
cp "$HARNESS/factory/config.json" "$gate/factory/config.json"
cat > "$gate/factory/checks.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "placeholder checks ok"
exit 0
EOF
chmod +x "$gate/factory/checks.sh"
python3 - "$gate" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
job = {"worktree": str(root), "round": 1}
(root / "factory/jobs/001-placeholder/job.json").write_text(json.dumps(job))
PY
git -C "$gate" init -b main >/dev/null
git -C "$gate" config core.autocrlf false
git -C "$gate" config user.email fixture@example.com
git -C "$gate" config user.name fixture
git -C "$gate" add factory
git -C "$gate" commit -m "placeholder gate fixture" >/dev/null
git -C "$gate" update-ref refs/remotes/origin/main HEAD
[[ -z "$(git -C "$gate" remote)" ]] || fail "gate fixture grew a remote"
set +e
gate_out=$(python3 "$gate/factory/bin/gate" 001-placeholder 2>&1)
gate_code=$?
set -e
[[ "$gate_code" -eq 0 ]] || fail "gate exited $gate_code: $gate_out"
grep -q 'GATE: PASS' <<<"$gate_out" || fail "gate did not pass: $gate_out"
grep -q 'GATE: PASS' "$gate/factory/jobs/001-placeholder/round-1/checks.md" || fail "checks.md missing PASS"
pass "5 gate ran placeholder checks.sh ($gate_out)"

# An install with no project tests still fails closed on the placeholder.
plain="$tmp/plain"
mkdir -p "$plain/factory"
cp "$HARNESS/factory/checks.sh" "$plain/factory/checks.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$plain/factory/check-patterns.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$plain/factory/check-proof.sh"
chmod +x "$plain/factory/checks.sh" "$plain/factory/check-patterns.sh" "$plain/factory/check-proof.sh"
set +e
plain_out=$(cd "$plain" && bash "$plain/factory/checks.sh" 2>&1) # checks.sh checks the caller's tree
plain_code=$?
set -e
[[ "$plain_code" -eq 1 ]] || fail "unconfigured checks.sh exited $plain_code: $plain_out"
grep -q 'found nothing to run' <<<"$plain_out" || fail "placeholder message missing: $plain_out"
pass "5b unconfigured checks.sh exits 1 with the placeholder"

# Installer: dirty worktree is refused. Clean fixture gets factory/baseline and no push.
dirty="$tmp/dirty"
mkdir -p "$dirty"
git -C "$dirty" init -b main >/dev/null
git -C "$dirty" config core.autocrlf false
git -C "$dirty" config user.email fixture@example.com
git -C "$dirty" config user.name fixture
git -C "$dirty" commit --allow-empty -m "init" >/dev/null
echo "x" > "$dirty/untracked.txt"
set +e
dirty_out=$(bash "$HARNESS/install.sh" --skip-token-setup "$dirty" 2>&1)
dirty_code=$?
set -e
[[ "$dirty_code" -ne 0 ]] || fail "install ran on a dirty worktree: $dirty_out"
grep -q 'dirty worktree' <<<"$dirty_out" || fail "dirty refusal did not say why: $dirty_out"
[[ ! -e "$dirty/.claude" ]] || fail "dirty install copied .claude"
pass "install refused a dirty worktree"

clean="$tmp/clean"
bare="$tmp/bare.git"
mkdir -p "$clean"
git -C "$clean" init -b main >/dev/null
git -C "$clean" config core.autocrlf false
git -C "$clean" config user.email fixture@example.com
git -C "$clean" config user.name fixture
git -C "$clean" commit --allow-empty -m "init" >/dev/null
bash "$HARNESS/install.sh" --skip-token-setup "$clean" >/dev/null
[[ "$(git -C "$clean" branch --show-current)" == "factory/baseline" ]] || fail "branch is $(git -C "$clean" branch --show-current)"
[[ -f "$clean/.claude/agents/approver.md" ]] || fail "approver was not copied"
[[ -f "$clean/factory/config.json" ]] || fail "config was not copied"
[[ -x "$clean/.git/hooks/pre-push" ]] || fail "pre-push hook was not installed"
[[ -z "$(git -C "$clean" status --porcelain)" ]] || fail "install left a dirty tree"
[[ -z "$(git -C "$clean" remote)" ]] || fail "install added a remote"
grep -q 'factory:needs-human' "$clean/.claude/agents/approver.md" || fail "installed approver lost the label"
if grep -n -E 'git push|git remote add' "$HARNESS/install.sh"; then
  fail "install.sh contains a push or remote add"
fi
pass "install on a clean fixture committed factory/baseline and did not push"

# The installed hook blocks a real git push to a local bare repo.
git init --bare -b main "$bare" >/dev/null 2>&1
git -C "$clean" remote add origin "$bare"
set +e
push_out=$(env -u HARNESS_ALLOW_PUSH git -C "$clean" push -u origin HEAD 2>&1)
push_code=$?
set -e
[[ "$push_code" -ne 0 ]] || fail "git push was not blocked: $push_out"
[[ -z "$(git --git-dir="$bare" show-ref)" ]] || fail "blocked push still updated the bare repo"
grep -q 'push blocked' <<<"$push_out" || fail "git push output did not come from the guard: $push_out"
pass "installed pre-push hook blocked git push ($push_out)"

# A non-fast-forward update is blocked even when the variable is set.
new=$(git -C "$clean" rev-parse HEAD)
old=$(git -C "$clean" rev-parse HEAD~1)
set +e
ff_out=$(cd "$clean" && printf 'refs/heads/factory/job %s refs/heads/factory/job %s\n' "$old" "$new" | HARNESS_ALLOW_PUSH=1 "$clean/guards/push-guard.sh" origin nowhere 2>&1)
ff_code=$?
set -e
[[ "$ff_code" -ne 0 ]] || fail "non-fast-forward push was allowed: $ff_out"
grep -q 'non-fast-forward' <<<"$ff_out" || fail "non-fast-forward reason missing: $ff_out"
pass "non-fast-forward push blocked with HARNESS_ALLOW_PUSH=1"

# A new factory branch would be allowed, and this check does not push.
tip=$(git -C "$clean" rev-parse HEAD)
set +e
new_out=$(cd "$clean" && printf 'refs/heads/factory/job %s refs/heads/factory/job 0000000000000000000000000000000000000000\n' "$tip" | HARNESS_ALLOW_PUSH=1 "$clean/guards/push-guard.sh" origin nowhere 2>&1)
new_code=$?
set -e
[[ "$new_code" -eq 0 ]] || fail "new factory branch was blocked: $new_out"
grep -q 'would be allowed' <<<"$new_out" || fail "new branch did not report would be allowed: $new_out"
[[ -z "$(git --git-dir="$bare" show-ref)" ]] || fail "allow check updated the bare repo"
pass "new factory branch would be allowed and was not pushed"

python3 -m py_compile "$HARNESS/factory/bin/job" "$HARNESS/factory/bin/gate" "$HARNESS/factory/bin/route"
pass "factory python scripts compile"

echo "ALL PASS"
