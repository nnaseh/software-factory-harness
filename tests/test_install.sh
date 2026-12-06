#!/usr/bin/env bash
# install.sh on real fixture repos: backup contents, re-install, hooks, rollback,
# linked worktrees, python stubs, the mintty terminal mismatch, and .gitattributes.
# Fixtures live in a temp dir removed on exit. Nothing is pushed.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
INSTALL="$HARNESS/install.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/factory-harness-install.XXXXXX")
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
clean() { [[ -z "$(git -C "$1" status --porcelain --untracked-files=all)" ]]; }

# A fixed clock, so two installs land in the same second. It also records MSYS.
fake="$tmp/fakebin"
mkdir -p "$fake"
printf '#!/bin/sh\nprintf "%%s\\n" "${MSYS:-}" >"%s/msys.log"\necho 20260101000000\n' "$tmp" >"$fake/date"
chmod +x "$fake/date"
stamp=20260101000000

# 1. Backup keeps the tracked files the install replaced (and only those), never ignored ones, job
#    folders or local settings, and never follows a link outside the repo. A same-second re-install gets its own folder.
r1="$tmp/r1"
mkrepo "$r1"
mkdir -p "$tmp/outside" "$r1/factory/jobs/001" "$r1/.claude" "$r1/tools" "$r1/guards"
echo secret >"$tmp/outside/secret.txt"
printf '/factory/jobs/\n/.claude/settings.local.json\n/tools/*.log\n' >"$r1/.gitignore"
echo notes >"$r1/factory/notes.md"
echo user-checks >"$r1/factory/checks.sh"
echo job >"$r1/factory/jobs/001/x.md"
echo '{"env":{}}' >"$r1/.claude/settings.local.json"
echo log >"$r1/tools/run.log"
ln -s "$tmp/outside" "$r1/tools/outside"
ln -s "$tmp/outside/secret.txt" "$r1/guards/pre-push"
commit_all "$r1"
echo tracked >"$r1/factory/jobs/tracked.md"
git -C "$r1" add -f factory/jobs/tracked.md
git -C "$r1" commit -q -m "tracked job file"
PATH="$fake:$PATH" bash "$INSTALL" --skip-token-setup "$r1" </dev/null >/dev/null
echo local-edit >>"$r1/factory/HARNESS.md"
git -C "$r1" commit -q -am "edit an installed file"
echo job2 >"$r1/factory/jobs/001/y.md"
PATH="$fake:$PATH" bash "$INSTALL" --skip-token-setup "$r1" </dev/null >/dev/null
tree=$(git -C "$r1" ls-tree -r --name-only HEAD -- factory-harness-backup)
grep -q "^factory-harness-backup/$stamp/factory/checks.sh$" <<<"$tree" || fail "replaced tracked file not backed up: $tree"
if grep -q "/factory/notes.md$" <<<"$tree"; then fail "backup holds a file the install did not change: $tree"; fi
grep -q "^factory-harness-backup/$stamp-2/factory/HARNESS.md$" <<<"$tree" || fail "same-second re-install did not get its own $stamp-2 folder"
if grep -E '/jobs/|settings\.local\.json|run\.log|secret\.txt' <<<"$tree"; then fail "backup committed ignored, job or outside files"; fi
[[ "$(git -C "$r1" ls-tree HEAD "factory-harness-backup/$stamp/guards/pre-push" | cut -c1-6)" == 120000 ]] || fail "link was not backed up as a link"
clean "$r1" || fail "re-install left a dirty tree: $(git -C "$r1" status --porcelain)"
[[ -f "$r1/factory/bin/portable.py" ]] && cmp -s "$r1/factory/bin/portable.py" "$HARNESS/factory/bin/portable.py" || fail "factory/bin/portable.py not installed next to factory/bin/gate"
pass "backup keeps only replaced files, skips ignored, job and outside files; same-second re-install gets $stamp-2; portable.py ships with gate"

# 2. .gitattributes: installed scripts are LF; the user's own lines stay; the block is added once.
[[ "$(git -C "$r1" check-attr eol -- factory/bin/job)" == "factory/bin/job: eol: lf" ]] || fail "factory/bin/job is not eol=lf in the target"
[[ "$(git -C "$r1" check-attr eol -- guards/pre-push)" == "guards/pre-push: eol: lf" ]] || fail "guards/pre-push is not eol=lf in the target"
[[ "$(grep -c '^# factory-harness: begin' "$r1/.gitattributes")" -eq 1 ]] || fail "attribute block added twice"
r1b="$tmp/r1b"
mkrepo "$r1b"
printf '*.bin binary' >"$r1b/.gitattributes"
commit_all "$r1b"
bash "$INSTALL" --skip-token-setup "$r1b" </dev/null >/dev/null
[[ "$(head -n 1 "$r1b/.gitattributes")" == "*.bin binary" ]] || fail "user .gitattributes line lost"
[[ "$(git -C "$r1b" check-attr eol -- .claude/hooks/redact.sh)" == ".claude/hooks/redact.sh: eol: lf" ]] || fail "hook not eol=lf after appending to a file with no final newline"
pass "target .gitattributes gets one LF block and keeps the user's lines"

# 2b. core.autocrlf=true (the Git for Windows default): after a commit and a fresh checkout the
#     installed scripts have no CR and the tree is clean; a re-install then changes nothing.
r1c="$tmp/r1c"
mkrepo "$r1c"
git -C "$r1c" config core.autocrlf true
out1c=$(bash "$INSTALL" --skip-token-setup "$r1c" </dev/null 2>&1) || fail "install under core.autocrlf=true failed: $out1c"
installed=".claude .agents .grok .harness .harness-verify factory guards manager prompts skills tools"
for rel in $installed .gitignore .gitattributes; do rm -rf "${r1c:?}/$rel"; done
git -C "$r1c" checkout -q -- .
for rel in $installed; do
  if grep -rlI $'\r' "$r1c/$rel"; then fail "installed files above checked out with CR under core.autocrlf=true"; fi
done
clean "$r1c" || fail "autocrlf=true checkout left a dirty tree: $(git -C "$r1c" status --porcelain)"
head1c=$(git -C "$r1c" rev-parse HEAD)
out1c=$(bash "$INSTALL" --skip-token-setup "$r1c" </dev/null 2>&1) || fail "re-install under core.autocrlf=true failed: $out1c"
grep -q 'already installed' <<<"$out1c" || fail "re-install under core.autocrlf=true did not report already installed: $out1c"
[[ "$(git -C "$r1c" rev-parse HEAD)" == "$head1c" ]] || fail "re-install under core.autocrlf=true made a commit"
[[ ! -e "$r1c/factory-harness-backup" ]] || fail "re-install under core.autocrlf=true left a backup folder"
[[ "$(grep -c '^# factory-harness: begin' "$r1c/.gitattributes")" -eq 1 ]] || fail "re-install under core.autocrlf=true added the attribute block twice"
clean "$r1c" || fail "re-install under core.autocrlf=true left a dirty tree: $(git -C "$r1c" status --porcelain)"
pass "core.autocrlf=true: installed scripts stay LF after a fresh checkout; a re-install changes nothing"

# 3. An existing pre-push hook is backed up; core.hooksPath is honoured.
r2="$tmp/r2"
mkrepo "$r2"
printf '#!/bin/sh\necho user-hook\n' >"$r2/.git/hooks/pre-push"
PATH="$fake:$PATH" bash "$INSTALL" --skip-token-setup "$r2" </dev/null >/dev/null
cmp -s "$r2/.git/hooks/pre-push" "$HARNESS/guards/pre-push" || fail "hook not installed"
[[ "$(git -C "$r2" show "HEAD:factory-harness-backup/$stamp/git-hooks/pre-push")" == *user-hook* ]] || fail "user hook not backed up"
r3="$tmp/r3"
mkrepo "$r3"
mkdir -p "$tmp/r3hooks"
printf '#!/bin/sh\necho shared-hook\n' >"$tmp/r3hooks/pre-push"
# Spelled with /./ : the warning names the folder as git reports it (Git for Windows reports a C:/ spelling).
git -C "$r3" config core.hooksPath "$tmp/./r3hooks"
hp3=$(git -C "$r3" rev-parse --git-path hooks)
[[ "$hp3" -ef "$tmp/r3hooks" ]] || fail "git reports a hooks folder other than the configured one: $hp3"
out3=$(PATH="$fake:$PATH" bash "$INSTALL" --skip-token-setup "$r3" </dev/null 2>&1) || fail "install with a shared hooks folder failed: $out3"
[[ "$(cat "$tmp/r3hooks/pre-push")" == *shared-hook* && "$(ls -A "$tmp/r3hooks")" == pre-push ]] || fail "shared hooks folder outside the repo was changed"
grep -qF "did not install the pre-push hook: core.hooksPath is $hp3," <<<"$out3" || fail "no warning naming the shared folder: $out3"
grep -qF "copy $r3/guards/pre-push to $hp3/pre-push" <<<"$out3" || fail "warning lacks the manual step: $out3"
[[ ! -e "$r3/.git/hooks/pre-push" ]] || fail "hook went to .git/hooks, which git does not run with core.hooksPath"
[[ "$(git -C "$r3" branch --show-current)" == factory/baseline ]] && clean "$r3" || fail "install did not complete after the hook warning"
mkdir -p "$tmp/r3hooks-new"
r3n="$tmp/r3n"
mkrepo "$r3n"
git -C "$r3n" config core.hooksPath "$tmp/r3hooks-new/sub"
bash "$INSTALL" --skip-token-setup "$r3n" </dev/null >/dev/null 2>&1 || fail "install with a missing outside hooks folder failed"
[[ ! -e "$tmp/r3hooks-new/sub" ]] || fail "missing outside hooks folder was created"
r3b="$tmp/r3b"
mkrepo "$r3b"
git -C "$r3b" config core.hooksPath .githooks
bash "$INSTALL" --skip-token-setup "$r3b" </dev/null >/dev/null
[[ -x "$r3b/.githooks/pre-push" ]] || fail "hook not installed in relative core.hooksPath"
clean "$r3b" || fail "relative core.hooksPath left a dirty tree: $(git -C "$r3b" status --porcelain)"
# An absolute in-tree hooksPath spelled through a link to the repo is still in-tree: written and staged.
r3c="$tmp/r3c"
mkrepo "$r3c"
ln -s "$r3c" "$tmp/r3c-link" 2>/dev/null || true
if [[ -L "$tmp/r3c-link" ]]; then  # Git Bash ln -s may copy instead
  git -C "$r3c" config core.hooksPath "$tmp/r3c-link/.githooks"
  bash "$INSTALL" --skip-token-setup "$r3c" </dev/null >/dev/null 2>&1 || fail "install with a linked in-tree hooksPath failed"
  git -C "$r3c" cat-file -e HEAD:.githooks/pre-push || fail "in-tree hook spelled through a link was not committed"
  clean "$r3c" || fail "linked in-tree hooksPath left a dirty tree: $(git -C "$r3c" status --porcelain)"
else
  echo "SKIP: no real symlinks; linked hooksPath spelling not exercised"
fi
pass "existing pre-push backed up; in-repo core.hooksPath honoured (relative, linked spelling); a shared outside folder is untouched with a warning"

# 4. A failure after changes begin rolls everything back, and a re-run then works.
r4="$tmp/r4"
mkrepo "$r4"
mkdir -p "$r4/skills/x"
echo skill >"$r4/skills/x/SKILL.md"
printf '/skills/x/local.tmp\n' >"$r4/.gitignore"
commit_all "$r4"
echo local >"$r4/skills/x/local.tmp"
printf '#!/bin/sh\necho user-hook\n' >"$r4/.git/hooks/pre-push"
printf '#!/bin/sh\nexit 1\n' >"$r4/.git/hooks/pre-commit"
chmod +x "$r4/.git/hooks/pre-commit"
set +e
out4=$(bash "$INSTALL" --skip-token-setup "$r4" </dev/null 2>&1)
code4=$?
set -e
[[ "$code4" -ne 0 ]] || fail "install with a failing commit exited 0: $out4"
grep -q 'restoring' <<<"$out4" || fail "no rollback message: $out4"
[[ "$(git -C "$r4" branch --show-current)" == main ]] || fail "branch not restored: $(git -C "$r4" branch --show-current)"
if git -C "$r4" show-ref --verify --quiet refs/heads/factory/baseline; then fail "factory/baseline left behind"; fi
clean "$r4" || fail "rollback left a dirty tree: $(git -C "$r4" status --porcelain --untracked-files=all)"
[[ "$(cat "$r4/skills/x/local.tmp")" == local ]] || fail "ignored file in the removed skill tree not restored"
[[ "$(cat "$r4/.git/hooks/pre-push")" == *user-hook* ]] || fail "user pre-push hook not restored"
[[ ! -e "$r4/.git/factory-install" ]] || fail "rollback left its work dir"
rm "$r4/.git/hooks/pre-commit"
out4b=$(bash "$INSTALL" --skip-token-setup "$r4" </dev/null 2>&1) || fail "re-run after rollback failed: $out4b"
[[ "$(git -C "$r4" branch --show-current)" == factory/baseline ]] || fail "re-run did not reach factory/baseline"
clean "$r4" || fail "re-run left a dirty tree"
pass "failed install rolled back (branch, tree, ignored files, hook) and a re-run worked"

# 4b. On success, an ignored file from the replaced skill tree is kept under the git dir, not committed.
kept=$(grep 'were kept, not committed: ' <<<"$out4b" || true)
kept=${kept##*: }
[[ -n "$kept" && "$kept" == "$r4/.git/"* ]] || fail "no kept path under the git dir printed: $out4b"
[[ "$(cat "$kept/skills/x/local.tmp" 2>/dev/null)" == local ]] || fail "ignored file in the old skill tree was deleted: $out4b"
if git -C "$r4" ls-tree -r --name-only HEAD | grep -q 'local\.tmp'; then fail "kept ignored file was committed"; fi
[[ ! -e "$r4/.git/factory-install" ]] || fail "success left its work dir"
pass "successful re-install keeps ignored files from the old skill trees at the printed path, uncommitted"

# 4c. A refusal (factory/baseline exists, HEAD elsewhere) changes nothing and restores nothing.
r4c="$tmp/r4c"
mkrepo "$r4c"
git -C "$r4c" branch factory/baseline
base_sha=$(git -C "$r4c" rev-parse factory/baseline)
set +e
out4c=$(bash "$INSTALL" --skip-token-setup "$r4c" </dev/null 2>&1)
code4c=$?
set -e
[[ "$code4c" -eq 1 ]] && grep -q 'factory/baseline already exists' <<<"$out4c" || fail "pre-existing factory/baseline not refused: $code4c $out4c"
if grep -q 'restoring' <<<"$out4c"; then fail "a plain refusal ran the rollback: $out4c"; fi
[[ "$(git -C "$r4c" rev-parse factory/baseline 2>/dev/null)" == "$base_sha" ]] || fail "pre-existing factory/baseline was changed or deleted"
[[ "$(git -C "$r4c" branch --show-current)" == main ]] && clean "$r4c" || fail "refusal changed the branch or tree"
pass "pre-existing factory/baseline is refused without a rollback; branch and tree untouched"

# 5. Install into a real linked worktree (.git is a file).
r5="$tmp/r5"
mkrepo "$r5"
git -C "$r5" worktree add -q -b work "$tmp/r5wt"
bash "$INSTALL" --skip-token-setup "$tmp/r5wt" </dev/null >/dev/null || fail "install into a linked worktree failed"
[[ "$(git -C "$tmp/r5wt" branch --show-current)" == factory/baseline ]] || fail "linked worktree not on factory/baseline"
cmp -s "$r5/.git/hooks/pre-push" "$HARNESS/guards/pre-push" || fail "hook not in the common hooks dir"
clean "$tmp/r5wt" || fail "linked worktree install left a dirty tree"
pass "install into a linked worktree"

# 6. A python3 stub that does not run is skipped for the next candidate; none left is a clear error.
real_py=$(command -v python3)
stub="$tmp/stub"
mkdir -p "$stub"
printf '#!/bin/sh\necho "stub: install python from the store" >&2\nexit 9009\n' >"$stub/python3"
chmod +x "$stub/python3"
# A wrapper, not a symlink: on Windows python3 may be a Store alias that cannot be linked.
printf '#!/bin/sh\nexec "%s" "$@"\n' "$real_py" >"$stub/python"
chmod +x "$stub/python"
printf '%s\n' '{"goal":"Ship a poster","audience":"A gallery","constraints":"One week","dependencies":"A printer","milestone":"A draft"}' >"$tmp/answers.json"
r6="$tmp/r6"
mkrepo "$r6"
mkdir -p "$r6/sub"
echo "# sub" >"$r6/sub/AGENTS.md"
commit_all "$r6"
PATH="$stub:$PATH" bash "$INSTALL" --answers "$tmp/answers.json" "$r6" </dev/null >/dev/null 2>&1 || fail "install with a python3 stub failed"
git -C "$r6" cat-file -e HEAD:AGENTS.md || fail "token-setup did not run with the fallback python"
git -C "$r6" cat-file -e HEAD:sub/CLAUDE.md || fail "nested CLAUDE.md pointer not committed"
clean "$r6" || fail "token-setup install left a dirty tree: $(git -C "$r6" status --porcelain)"
rm "$stub/python"
printf '#!/bin/sh\nexit 9009\n' >"$stub/python"
chmod +x "$stub/python"
r6b="$tmp/r6b"
mkrepo "$r6b"
set +e
out6=$(PATH="$stub:$PATH" bash "$INSTALL" --answers "$tmp/answers.json" "$r6b" </dev/null 2>&1)
code6=$?
set -e
[[ "$code6" -eq 1 ]] || fail "install with only stubs exited $code6: $out6"
grep -q 'python 3.9 or newer is required' <<<"$out6" || fail "stub error unclear: $out6"
[[ "$(git -C "$r6b" branch --show-current)" == main ]] && clean "$r6b" || fail "stub refusal changed the repo"
pass "python stubs are test-run and skipped; nested CLAUDE.md pointers are committed"

# 7. Target inside the harness, spelled in another case, is refused on a case-insensitive filesystem.
mkdir -p "$tmp/hx/sub"
if [[ -d "$tmp/HX/sub" ]]; then
  cp "$INSTALL" "$tmp/hx/install.sh"
  mkrepo "$tmp/HX/sub"
  set +e
  out7=$(bash "$tmp/hx/install.sh" --skip-token-setup "$tmp/HX/sub" </dev/null 2>&1)
  set -e
  grep -q 'inside the harness template' <<<"$out7" || fail "case-changed target inside the harness not refused: $out7"
  pass "target inside the harness refused whatever its case"
else
  echo "SKIP: case-sensitive filesystem; case check not exercised"
fi

# 8. Windows (Git Bash) branch, simulated by uname: MSYS is appended to, links are not followed.
cp "$fake/date" "$tmp/winbin-date"
mkdir -p "$tmp/winbin"
mv "$tmp/winbin-date" "$tmp/winbin/date"
printf '#!/bin/sh\necho MINGW64_NT-10.0\n' >"$tmp/winbin/uname"
chmod +x "$tmp/winbin/uname" "$tmp/winbin/date"
r8="$tmp/r8"
mkrepo "$r8"
mkdir -p "$r8/tools"
ln -s "$tmp/outside" "$r8/tools/outside"
commit_all "$r8"
PATH="$tmp/winbin:$PATH" MSYS=keep bash "$INSTALL" --skip-token-setup "$r8" </dev/null >/dev/null || fail "simulated Windows install failed"
[[ "$(cat "$tmp/msys.log")" == "keep winsymlinks:nativestrict" ]] || fail "MSYS replaced, not appended: $(cat "$tmp/msys.log")"
if git -C "$r8" ls-tree -r --name-only HEAD | grep -q secret.txt; then fail "Windows backup followed a link outside the repo"; fi
clean "$r8" || fail "simulated Windows install left a dirty tree"
pass "simulated Git Bash install appends MSYS and does not follow links"

# 9. mintty: bash sees a terminal, Python does not (forced here with HARNESS_NONINTERACTIVE=1).
case "$(uname -s)" in
  Darwin) tty_run() { script -q /dev/null "$@"; } ;;
  Linux) tty_run() { script -qec "$(printf '%q ' "$@")" /dev/null; } ;;
  *) tty_run() { return 99; } ;;
esac
r9="$tmp/r9"
mkrepo "$r9"
set +e
out9=$(tty_run env HARNESS_NONINTERACTIVE=1 bash "$INSTALL" "$r9" </dev/null 2>&1)
code9=$?
set -e
if [[ "$code9" -eq 99 ]] || ! command -v script >/dev/null 2>&1; then
  echo "SKIP: no script(1) to fake a terminal"
else
  [[ "$code9" -eq 0 ]] || fail "install aborted when token-setup found no terminal ($code9): $out9"
  grep -q 'token-setup did not finish' <<<"$out9" || fail "no skip message: $out9"
  [[ "$(git -C "$r9" branch --show-current)" == factory/baseline ]] || fail "install did not complete"
  git -C "$r9" cat-file -e HEAD:factory/checks.sh || fail "install did not commit"
  clean "$r9" || fail "tty mismatch install left a dirty tree"
  pass "token-setup with no usable terminal is skipped and the install completes"
fi

echo "ALL PASS"
