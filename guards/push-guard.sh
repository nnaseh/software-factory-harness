#!/usr/bin/env bash
# Pre-push guard. Exit 0 only when this push is allowed. Never pushes.
# Git's pre-push hook calls this with the remote name and URL as arguments
# and the ref list on stdin:
#   <local ref> <local sha> <remote ref> <remote sha>
# The same deny rules as .claude/hooks/deny-dangerous.sh apply to this input.
set -euo pipefail

say() { printf '%s\n' "$*" >&2; }

block() {
  say "harness: $*"
  exit 1
}

payload=""
if [[ ! -t 0 ]]; then
  payload=$(cat || true)
fi

args="${*:-}"
scan="${args}
${payload}"
if printf '%s\n' "$scan" | grep -E -q -- '--yolo|--always-approve|--dangerously-|bypassPermissions|\.grok/auth\.json|(^|[^[:alnum:]_])security[[:space:]]+find-|(^|[^[:alnum:]_])\.env([^[:alnum:]_]|$)'; then
  block "blocked because the command includes a disallowed flag or a credential read."
fi

# git -c k=v exports GIT_CONFIG_PARAMETERS to this hook, so a core.hooksPath set on the command line shows here.
for name in $(compgen -e); do
  case "$name" in
    GIT_CONFIG_PARAMETERS|GIT_CONFIG_KEY_*)
      if grep -i -q 'core\.hookspath' <<<"${!name}"; then
        block "push blocked because ${name} sets core.hooksPath."
      fi
      ;;
  esac
done

# Scoping limit: a command prefix reaches this hook as plain env, so it cannot tell HARNESS_ALLOW_PUSH=1 git push
# from an export; .claude/hooks/deny-dangerous.sh enforces the one-command prefix rule.
if [[ "${HARNESS_ALLOW_PUSH:-}" != "1" ]]; then
  block "push blocked because HARNESS_ALLOW_PUSH is unset. A push is allowed only when HARNESS_ALLOW_PUSH=1 and the owner approved that push."
fi

zero=0000000000000000000000000000000000000000

if [[ -n "$payload" ]]; then
  while read -r local_ref local_sha remote_ref remote_sha; do
    [[ -z "${local_ref:-}" ]] && continue
    case "${remote_ref:-}" in
      refs/heads/main|refs/heads/master)
        block "direct push to ${remote_ref} is blocked."
        ;;
    esac
    case "$local_ref" in
      refs/heads/main|refs/heads/master)
        block "direct push to ${local_ref} is blocked."
        ;;
    esac
    if [[ "${local_sha:-}" == "$zero" ]]; then
      block "deleting ${remote_ref:-$local_ref} is blocked. Delete nothing without the owner's OK."
    fi
    if [[ -n "${remote_sha:-}" && "$remote_sha" != "$zero" ]]; then
      if ! git merge-base --is-ancestor "$remote_sha" "$local_sha"; then
        block "non-fast-forward push to ${remote_ref} is blocked. No force-push and no amending a pushed commit."
      fi
    fi
  done <<<"$payload"
fi

say "harness: push would be allowed (HARNESS_ALLOW_PUSH=1). This guard does not push."
exit 0
