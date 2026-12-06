#!/usr/bin/env bash
# install.sh rollback on real fixture repos: a failed install undoes only its own changes.
# The user's dirty tracked file, untracked file, ignored file and staged change survive byte for byte;
# files the install created are gone; files it replaced come back; HEAD, branch, hook and skills are restored.
# The user's edits are made while the install runs (a fake `date`, called after the dirty-tree check),
# because the installer refuses a tree that is dirty when it starts.
# HARNESS_OVERRIDE runs these tests against another harness tree (e.g. an export of an older commit).
# Fixtures live in a temp dir removed on exit. Nothing is pushed.
set -euo pipefail

HARNESS=$(cd -P "${HARNESS_OVERRIDE:-$(dirname "$0")/..}" && pwd)
INSTALL="$HARNESS/install.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/factory-harness-rollback.XXXXXX")
tmp=$(cd -P "$tmp" && pwd)
trap 'rm -rf "$tmp"' EXIT
export PYTHONDONTWRITEBYTECODE=1

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

mkrepo() { # mkrepo DIR: a git repo on main with one commit
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" config core.autocrlf false
  git -C "$1" config user.email fixture@example.com
  git -C "$1" config user.name fixture
  git -C "$1" commit -q --allow-empty -m init
}
commit_all() { git -C "$1" add -A; git -C "$1" commit -q -m fixture; }
is() { # is FILE EXPECTED-PRINTF-FORMAT: FILE holds exactly these bytes
  printf "$2" >"$tmp/want"
  cmp -s "$tmp/want" "$1" || fail "$1 changed: want $(od -c "$tmp/want" | head -n 3) got $(od -c "$1" 2>&1 | head -n 3)"
}

# fakedate DIR REPO: a `date` that makes the user's edits in REPO mid-install, then prints a fixed stamp.
fakedate() {
  mkdir -p "$1"
  cat >"$1/date" <<EOF
#!/bin/sh
printf 'readme dirty\n' >"$2/README.md"
printf 'untracked\n' >"$2/notes-untracked.txt"
printf 'staged v2\n' >"$2/staged.txt"
git -C "$2" add staged.txt
printf 'ignored.txt\nuser-dirty-line' >"$2/.gitignore"
echo 20260101000000
EOF
  chmod +x "$1/date"
}
user_state() { # user_state REPO: the user's own files, staged change and hook are as they left them
  local r=$1
  is "$r/README.md" 'readme dirty\n'
  is "$r/notes-untracked.txt" 'untracked\n'
  is "$r/ignored.txt" 'ignored\n'
  is "$r/staged.txt" 'staged v2\n'
  is "$r/.gitignore" 'ignored.txt\nuser-dirty-line'
  [[ "$(git -C "$r" diff --cached --name-only)" == staged.txt ]] || fail "staged entries changed: $(git -C "$r" diff --cached --name-only)"
  [[ "$(git -C "$r" show :staged.txt)" == "staged v2" ]] || fail "staged content changed: $(git -C "$r" show :staged.txt)"
  [[ "$(git -C "$r" diff --name-only | tr '\n' ' ')" == ".gitignore README.md " ]] || fail "unstaged changes differ: $(git -C "$r" diff --name-only)"
  [[ "$(git -C "$r" ls-files --others --exclude-standard)" == notes-untracked.txt ]] || fail "untracked files differ: $(git -C "$r" ls-files --others --exclude-standard)"
  [[ "$(git -C "$r" ls-files --others --ignored --exclude-standard)" == ignored.txt ]] || fail "ignored files differ: $(git -C "$r" ls-files --others --ignored --exclude-standard)"
  [[ ! -e "$r/.git/factory-install" ]] || fail "rollback left its work dir"
}

# 0. The rollback has no hard reset and no git clean.
if grep -nE -- '--hard|clean +-[a-zA-Z]*f' "$INSTALL"; then fail "install.sh still has a hard reset or git clean (above)"; fi
pass "install.sh has no reset --hard and no clean -f"

# 1. Fresh install, commit refused by a pre-commit hook: everything the install did is undone, nothing else.
r="$tmp/ra"
mkrepo "$r"
mkdir -p "$r/guards" "$r/skills/x"
printf 'readme v1\n' >"$r/README.md"
printf 'staged v1\n' >"$r/staged.txt"
printf 'ignored.txt' >"$r/.gitignore"   # no final newline
printf 'user guard\n' >"$r/guards/push-guard.sh"
printf 'skill\n' >"$r/skills/x/SKILL.md"
commit_all "$r"
printf 'ignored\n' >"$r/ignored.txt"
printf '#!/bin/sh\necho user-hook\n' >"$r/.git/hooks/pre-push"
printf '#!/bin/sh\nexit 1\n' >"$r/.git/hooks/pre-commit"
chmod +x "$r/.git/hooks/pre-commit"
head_a=$(git -C "$r" rev-parse HEAD)
fakedate "$tmp/binA" "$r"
set +e
out=$(PATH="$tmp/binA:$PATH" bash "$INSTALL" --skip-token-setup "$r" </dev/null 2>&1)
code=$?
set -e
[[ "$code" -ne 0 ]] || fail "install with a failing commit exited 0: $out"
grep -q 'restoring' <<<"$out" || fail "no rollback message: $out"
user_state "$r"
[[ "$(git -C "$r" branch --show-current)" == main && "$(git -C "$r" rev-parse HEAD)" == "$head_a" ]] || fail "HEAD or branch changed"
if git -C "$r" show-ref --verify --quiet refs/heads/factory/baseline; then fail "factory/baseline left behind"; fi
for rel in factory .claude .agents .grok .harness .harness-verify manager tools prompts .gitattributes factory-harness-backup; do
  [[ ! -e "$r/$rel" && ! -L "$r/$rel" ]] || fail "created path left behind: $rel"
done
is "$r/guards/push-guard.sh" 'user guard\n'
[[ "$(ls -A "$r/guards")" == push-guard.sh ]] || fail "created files left in guards: $(ls -A "$r/guards")"
is "$r/skills/x/SKILL.md" 'skill\n'
[[ "$(ls -A "$r/skills")" == x ]] || fail "skills tree not restored: $(ls -A "$r/skills")"
is "$r/.git/hooks/pre-push" '#!/bin/sh\necho user-hook\n'
pass "failed commit: user's dirty, untracked, ignored and staged files kept; created files gone; replaced files, skills and hook restored; HEAD unchanged"

# 2. Re-install on factory/baseline that fails after its commit: the commit is undone without a hard reset.
r="$tmp/rb"
mkrepo "$r"
printf 'readme v1\n' >"$r/README.md"
printf 'staged v1\n' >"$r/staged.txt"
printf 'ignored.txt' >"$r/.gitignore"
commit_all "$r"
git -C "$r" config core.hooksPath .githooks
bash "$INSTALL" --skip-token-setup "$r" </dev/null >/dev/null 2>&1 || fail "first install failed"
printf 'local edit\n' >>"$r/factory/HARNESS.md"
git -C "$r" commit -q -am "edit an installed file"
cp "$r/factory/HARNESS.md" "$tmp/harness-md"
printf 'ignored\n' >"$r/ignored.txt"
head_b=$(git -C "$r" rev-parse HEAD)
fakedate "$tmp/binB" "$r"
set +e
out=$(PATH="$tmp/binB:$PATH" FACTORY_INSTALL_TEST_FAIL_AFTER_COMMIT=1 bash "$INSTALL" --skip-token-setup "$r" </dev/null 2>&1)
code=$?
set -e
[[ "$code" -ne 0 ]] || fail "install with a failure after the commit exited 0: $out"
grep -q 'restoring' <<<"$out" || fail "no rollback message: $out"
[[ "$(git -C "$r" branch --show-current)" == factory/baseline && "$(git -C "$r" rev-parse HEAD)" == "$head_b" ]] || fail "install commit not undone: HEAD $(git -C "$r" rev-parse HEAD), want $head_b"
user_state "$r"
cmp -s "$tmp/harness-md" "$r/factory/HARNESS.md" || fail "replaced installed file not restored"
[[ ! -e "$r/factory-harness-backup" ]] || fail "backup folder left behind"
[[ "$(git -C "$r" config core.hooksPath)" == .githooks ]] && cmp -s "$r/.githooks/pre-push" "$HARNESS/guards/pre-push" || fail "in-tree hook or core.hooksPath not restored"
pass "failure after the commit: commit undone, HEAD back, user's files and staged change kept, replaced file and hook restored"

echo "ALL PASS"
