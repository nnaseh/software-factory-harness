#!/usr/bin/env bash
# install.sh re-runs on real fixture repos: an identical re-run changes nothing, a re-run with
# other answers changes only what differs, and every append ends the last line first.
# HARNESS_OVERRIDE runs these tests against another harness tree (e.g. an export of an older commit).
# Fixtures live in a temp dir removed on exit. Nothing is pushed.
set -euo pipefail

HARNESS=$(cd -P "${HARNESS_OVERRIDE:-$(dirname "$0")/..}" && pwd)
INSTALL="$HARNESS/install.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/factory-harness-idem.XXXXXX")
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

py=""
for cand in python3 python; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' </dev/null >/dev/null 2>&1; then
    py=$cand
    break
  fi
done
[[ -n "$py" ]] || fail "python 3.9 or newer is needed for these tests"

# snap ROOT: one line per file or link in the worktree (and the pre-push hook): path, sha256, mtime_ns, mode.
cat >"$tmp/snap.py" <<'EOF'
import hashlib, os, stat, sys
root = sys.argv[1]
rows = []
def add(path):
    st = os.lstat(path)
    if stat.S_ISLNK(st.st_mode):
        digest = "link:" + os.readlink(path)
    else:
        with open(path, "rb") as fh:
            digest = hashlib.sha256(fh.read()).hexdigest()
    rel = os.path.relpath(path, root).replace(os.sep, "/")
    rows.append("%s\t%s\t%d\t%o" % (rel, digest, st.st_mtime_ns, st.st_mode))
for dirpath, dirnames, filenames in os.walk(root):
    for name in dirnames + filenames:
        p = os.path.join(dirpath, name)
        if name in filenames or os.path.islink(p):
            add(p)
    dirnames[:] = [d for d in dirnames if d not in (".git", "__pycache__") and not os.path.islink(os.path.join(dirpath, d))]
hook = os.path.join(root, ".git", "hooks", "pre-push")
if os.path.lexists(hook):
    add(hook)
for row in sorted(rows):
    print(row)
EOF
snap() { "$py" "$tmp/snap.py" "$1"; }

answers() { # answers FILE GOAL
  printf '{"goal":"%s","audience":"A gallery","constraints":"One week","dependencies":"A printer","milestone":"A draft"}\n' "$2" >"$1"
}
answers "$tmp/a1.json" "Ship a poster"
answers "$tmp/a2.json" "Ship a catalogue"

# 1. An identical re-run exits 0, says it is already installed, and changes nothing at all.
r1="$tmp/r1"
mkrepo "$r1"
mkdir -p "$r1/src"
echo "# app" >"$r1/README.md"
echo "print('hi')" >"$r1/src/app.py"
commit_all "$r1"
out=$(bash "$INSTALL" --answers "$tmp/a1.json" "$r1" </dev/null 2>&1) || fail "first install failed: $out"
clean "$r1" || fail "first install left a dirty tree: $(git -C "$r1" status --porcelain --untracked-files=all)"
head1=$(git -C "$r1" rev-parse HEAD)
status1=$(git -C "$r1" status --porcelain --untracked-files=all --ignored)
snap "$r1" >"$tmp/snap1"
sleep 1  # a rewrite in the next run must show as a new mtime even on a coarse clock
set +e
out=$(bash "$INSTALL" --answers "$tmp/a1.json" "$r1" </dev/null 2>&1)
code=$?
set -e
[[ "$code" -eq 0 ]] || fail "identical re-run exited $code: $out"
grep -q 'already installed' <<<"$out" || fail "identical re-run did not say it was already installed: $out"
[[ "$(git -C "$r1" rev-parse HEAD)" == "$head1" ]] || fail "identical re-run made a commit"
[[ "$(git -C "$r1" status --porcelain --untracked-files=all --ignored)" == "$status1" ]] || fail "identical re-run changed git status"
snap "$r1" >"$tmp/snap2"
diff "$tmp/snap1" "$tmp/snap2" >&2 || fail "identical re-run changed files, dates or modes (diff above)"
[[ ! -e "$r1/factory-harness-backup" ]] || fail "identical re-run left a backup folder"
for f in .gitignore .gitattributes; do
  [[ -z "$(sort "$r1/$f" | uniq -d | grep -v '^#' || true)" ]] || fail "$f has duplicate lines: $(sort "$r1/$f" | uniq -d)"
done
pass "identical re-run: exit 0, already installed, same HEAD, status, bytes and dates, no backup"

# 2. A re-run with other answers changes only the files whose content changes.
set +e
out=$(bash "$INSTALL" --answers "$tmp/a2.json" "$r1" </dev/null 2>&1)
code=$?
set -e
[[ "$code" -eq 0 ]] || fail "re-run with other answers exited $code: $out"
[[ "$(git -C "$r1" rev-parse HEAD~1)" == "$head1" ]] || fail "re-run with other answers did not make exactly one commit"
changed=$(git -C "$r1" diff --name-only "$head1" HEAD | tr '\n' ' ')
[[ "$changed" == "AGENTS.md AGENTS.md.bak " ]] || fail "re-run with other answers changed unexpected paths: $changed"
grep -q 'Ship a catalogue' "$r1/AGENTS.md" || fail "AGENTS.md lacks the new answer"
clean "$r1" || fail "re-run with other answers left a dirty tree: $(git -C "$r1" status --porcelain --untracked-files=all)"
snap "$r1" >"$tmp/snap3"
diff <(grep -v -E '^AGENTS\.md(\.bak)?	' "$tmp/snap1") <(grep -v -E '^AGENTS\.md(\.bak)?	' "$tmp/snap3") >&2 \
  || fail "re-run with other answers touched files it did not need to (diff above)"
pass "re-run with other answers: only AGENTS.md (and token-setup's AGENTS.md.bak) change; all else byte- and date-identical"

# 3. Appends never merge into an unterminated last line; CRLF files get CRLF; a re-run adds nothing.
block=('# factory-harness: begin' '# The harness scripts need LF line endings.'
  '/.claude/** text=auto eol=lf' '/.agents/** text=auto eol=lf' '/.grok/** text=auto eol=lf'
  '/.harness/** text=auto eol=lf' '/.harness-verify text eol=lf' '/factory/** text=auto eol=lf'
  '/factory/bin/* text eol=lf' '/guards/** text eol=lf' '/manager/** text=auto eol=lf'
  '/prompts/** text=auto eol=lf' '/skills/** text=auto eol=lf' '/tools/** text=auto eol=lf'
  '/scripts/map_repo.py text eol=lf' '# factory-harness: end')
ignores=('/factory/jobs/' '/.worktrees/' '__pycache__/')
n=0
# case: NAME  EXISTING-BYTES (printf format; "missing" = no file)  SEPARATOR  EOL
while IFS='|' read -r name existing sep eol; do
  n=$((n + 1))
  r="$tmp/nl$n"
  mkrepo "$r"
  if [[ "$existing" != missing ]]; then
    printf "$existing" >"$r/.gitignore"
    printf "$existing" >"$r/.gitattributes"
    commit_all "$r"
  fi
  printf -v e "$eol"
  { [[ "$existing" == missing ]] || printf "$existing$sep"; printf "%s$e" "${ignores[@]}"; } >"$tmp/want-ignore"
  { [[ "$existing" == missing ]] || printf "$existing$sep"; printf "%s$e" "${block[@]}"; } >"$tmp/want-attrs"
  out=$(bash "$INSTALL" --skip-token-setup "$r" </dev/null 2>&1) || fail "$name: install failed: $out"
  cmp "$tmp/want-ignore" "$r/.gitignore" || fail "$name: .gitignore bytes differ: $(od -c "$r/.gitignore" | head -n 5)"
  cmp "$tmp/want-attrs" "$r/.gitattributes" || fail "$name: .gitattributes bytes differ: $(od -c "$r/.gitattributes" | head -n 5)"
  out=$(bash "$INSTALL" --skip-token-setup "$r" </dev/null 2>&1) || fail "$name: re-run failed: $out"
  cmp -s "$tmp/want-ignore" "$r/.gitignore" && cmp -s "$tmp/want-attrs" "$r/.gitattributes" || fail "$name: re-run appended again"
  pass "append to $name: exact bytes, nothing merged, re-run adds nothing"
done <<'EOF'
a file with no final newline|keep-me|\n|\n
an empty file|||\n
a CRLF file|a\r\nfoo\r\n||\r\n
a CRLF file ending in a bare CR|a\r\nfoo\r|\n|\r\n
a missing file|missing||\n
EOF

echo "ALL PASS"
