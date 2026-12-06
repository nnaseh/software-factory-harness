#!/usr/bin/env bash
# Push spellings through the Bash-command hook. Each command is only fed to the hook as
# PreToolUse JSON; nothing here runs git push.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
# An optional first argument (or HOOK_OVERRIDE) points the suite at another copy of the hook.
HOOK="${1:-${HOOK_OVERRIDE:-$HARNESS/.claude/hooks/deny-dangerous.sh}}"

failures=0
fail() { printf 'FAIL: %s\n' "$*" >&2; failures=$((failures + 1)); }
pass() { printf 'PASS: %s\n' "$*"; }

# run_hook ENV_VALUE CMD: ENV_VALUE "-" runs the hook with HARNESS_ALLOW_PUSH unset.
run_hook() {
  local json
  json=$(python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":sys.argv[1]}}))' "$2")
  if [[ "$1" == "-" ]]; then
    env -u HARNESS_ALLOW_PUSH bash "$HOOK" <<<"$json" 2>&1
  else
    env HARNESS_ALLOW_PUSH="$1" bash "$HOOK" <<<"$json" 2>&1
  fi
}

expect() {
  local want="$1" envv="$2" cmd="$3" out
  out=$(run_hook "$envv" "$cmd") || { fail "hook exited non-zero (env=$envv): $cmd"; return 0; }
  if grep -q 'could not parse command' <<<"$out"; then
    fail "denied only by a parser crash (env=$envv): $cmd"
  elif grep -q '"decision": "deny"' <<<"$out"; then
    if [[ "$want" == deny ]]; then pass "denied (env=$envv): $cmd"; else fail "denied (env=$envv): $cmd ($out)"; fi
  else
    if [[ "$want" == allow ]]; then pass "allowed (env=$envv): $cmd"; else fail "allowed (env=$envv): $cmd"; fi
  fi
}

P="HARNESS_ALLOW_PUSH=1"
heredoc="cat <<EOF > f
don't
EOF
"

# Every spelling of a push without the prefix, and every misuse of the override.
DENY=(
  "git push origin HEAD" "git -c x=y push" "git --no-pager push" "command git push" "\\git push"
  "/usr/bin/git push" "env git push" "env -i PATH=/usr/bin git push" "true; git push" "true && git push"
  "false || git push" "true | git push" "true
git push" "(git push)" "{ git push; }" "echo \$(git push)" "echo \`git push\`" "bash -c 'git push'"
  "sh -c 'git push'" "eval \"git push\"" "echo x | xargs git push" "git-push origin HEAD" "time git push"
  "nohup git push" "exec git push"
  "$P true; git push" "$P git status && git push" "export $P" "export $P; git push" "export $P && $P git push origin x"
  "declare -x $P" "typeset -x $P" "export HARNESS_ALLOW_PUSH" "$P
git push" "$P bash -c 'git push'" "$P eval 'git push'" "$P env git push" "env $P git push"
  "$P git push origin a; git push origin b" "git push origin a && $P git push origin b"
  "HARNESS_ALLOW_PUSH=0 git push" "HARNESS_ALLOW_PUSH= git push" "HARNESS_ALLOW_PUSH=yes git push"
  "bash -c '$P git push origin x'" "echo \"\$($P git push origin x)\"" "time $P git push origin x"
  # 1. Hook skipping and other-repo routing, with the prefix.
  "$P git push --no-verify origin x" "$P git push --no-veri origin x" "git commit --no-verify -m x"
  "$P git push -n origin x" "$P git -c core.hooksPath=/dev/null push origin x"
  "$P git --config-env=core.hooksPath=H push origin x" "git config core.hooksPath /tmp/h"
  "git config --global core.hooksPath h" "git config --system core.hooksPath h" "git config --file x core.hooksPath h"
  "git config --worktree core.hooksPath h" "git config set core.hooksPath h"
  "$P GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null git push origin x"
  "env GIT_CONFIG_KEY_0=core.hooksPath git push" "export GIT_CONFIG_KEY_0=core.hooksPath"
  "$P GIT_CONFIG_PARAMETERS=\"'core.hooksPath=x'\" git push origin x" "$P GIT_CONFIG_GLOBAL=/tmp/g git push origin x"
  "export GIT_CONFIG_SYSTEM=/tmp/s" "$P GIT_DIR=/tmp/o/.git git push origin x"
  "export GIT_WORK_TREE=/tmp/o; $P git push origin x" "$P git --git-dir=/tmp/o/.git push origin x"
  "$P git --work-tree=/tmp/o push origin x" "$P git -C /tmp/o push origin x" "$P git --exec-path=/tmp/x push origin x"
  # 4. Force, delete and main/master stay blocked with the prefix.
  "$P git push --force origin x" "$P git push -f origin x" "$P git push origin +x" "$P git push --delete origin x"
  "$P git push --del origin x" "$P git push -d origin x" "$P git push origin :x" "$P git push --mirror origin"
  "$P git push --prune origin" "$P git push origin main" "$P git push origin HEAD:main"
  "$P git push origin refs/heads/master" "$P git push origin x:refs/heads/main"
  # 5. No reliable parse: no push.
  "${heredoc}$P git push origin x" "${heredoc}git status; git push origin x"
)

ALLOW=(
  "$P git push origin HEAD" "$P git push -u origin factory/job" "$P git push --force-with-lease origin feature"
  "$P FOO=bar git push origin HEAD" "FOO=bar $P git push origin HEAD" "$P git -c user.name=x push origin HEAD"
  "$P git --no-pager push origin HEAD" "git status && $P git push origin HEAD" "$P git-push origin HEAD"
  "git config --get core.hooksPath" "echo \"git push\"" "grep -n HARNESS_ALLOW_PUSH README.md" "git status"
)

# The hook's own environment must not matter: each deny holds with HARNESS_ALLOW_PUSH=1 exported to it.
for c in "${DENY[@]}"; do
  expect deny - "$c"
  expect deny 1 "$c"
done
for c in "${ALLOW[@]}"; do
  expect allow - "$c"
done

[[ "$failures" -eq 0 ]] || { printf '%s failure(s)\n' "$failures" >&2; exit 1; }
echo "ALL PASS"
