#!/usr/bin/env bash
# Copy this harness into one target git repo on branch factory/baseline.
# Run it by hand. It does not push and it does not add a remote.
set -euo pipefail

skip_token=0
answers=""
target=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      echo "usage: install.sh [--skip-token-setup] [--answers FILE] /absolute/path/to/target-repo" >&2
      echo "Run this by hand, one repo at a time, only with the owner's OK." >&2
      echo "Refuses a dirty worktree. Does not push." >&2
      exit 2
      ;;
    --skip-token-setup)
      skip_token=1
      shift
      ;;
    --answers)
      answers="${2:-}"
      if [[ -z "$answers" ]]; then
        echo "install: --answers needs a file" >&2
        exit 2
      fi
      shift 2
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "install: unknown option $1" >&2
      exit 2
      ;;
    *)
      if [[ -n "$target" ]]; then
        echo "usage: install.sh [--skip-token-setup] [--answers FILE] /absolute/path/to/target-repo" >&2
        exit 2
      fi
      target="$1"
      shift
      ;;
  esac
done
if [[ -z "$target" ]]; then
  echo "usage: install.sh [--skip-token-setup] [--answers FILE] /absolute/path/to/target-repo" >&2
  echo "Run this by hand, one repo at a time, only with the owner's OK." >&2
  echo "Refuses a dirty worktree. Does not push." >&2
  exit 2
fi

# Git Bash on Windows: ask for real symlinks (added to the user's own MSYS/CYGWIN
# settings); the skill link trees fall back to copies below.
case "$(uname -s)" in
  MSYS*|MINGW*|CYGWIN*)
    win=1
    export MSYS="${MSYS:+$MSYS }winsymlinks:nativestrict" CYGWIN="${CYGWIN:+$CYGWIN }winsymlinks:nativestrict"
    ;;
  *) win=0 ;;
esac
# Test-run each candidate: the Windows Store and macOS Command Line Tools stubs are on PATH but do not run.
py=""
for cand in python3 python; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' </dev/null >/dev/null 2>&1; then
    py=$cand
    break
  fi
done
if [[ -z "$py" && "$skip_token" -eq 0 && ( -n "$answers" || -t 0 ) ]]; then
  echo "install: python 3.9 or newer is required; python3 and python on PATH are missing, too old, or stubs that do not run" >&2
  exit 1
fi

HARNESS=$(cd -P "$(dirname "$0")" && pwd)
TARGET=$(cd -P "$target" && pwd)
# A harness checkout with core.symlinks=false holds its links as text files: rebuild the link trees as on Windows.
rebuild=$win
if [[ "$win" -eq 0 && -n "$py" ]] && ! "$py" "$HARNESS/factory/bin/portable.py" check --root "$HARNESS" 2>/dev/null; then rebuild=1; fi

# Compare folders, not spellings: macOS and Windows filesystems ignore case.
inside=0
case "$TARGET" in "$HARNESS"|"$HARNESS"/*) inside=1 ;; esac
dir=$TARGET
while [[ "$inside" -eq 0 ]]; do
  if [[ "$dir" -ef "$HARNESS" ]]; then inside=1; fi
  up=$(dirname "$dir")
  if [[ "$up" == "$dir" ]]; then break; fi
  dir=$up
done
if [[ "$inside" -eq 1 ]]; then
  echo "install: refusing because the target is inside the harness template" >&2
  exit 1
fi

git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null

# --untracked-files=normal: a rollback below cleans untracked files, so none may exist, whatever the user's config hides.
if [[ -n "$(git -C "$TARGET" status --porcelain --untracked-files=normal)" ]]; then
  echo "install: refusing because $TARGET has a dirty worktree" >&2
  exit 1
fi

if git -C "$TARGET" remote get-url origin >/dev/null 2>&1; then
  if ! command -v gh >/dev/null 2>&1; then
    echo "install: refusing because origin exists and gh is not available to confirm the repo is private" >&2
    exit 1
  fi
  if ! vis=$(cd "$TARGET" && gh repo view --json visibility --jq .visibility 2>/dev/null); then
    echo "install: refusing because the repo visibility could not be confirmed. Repos stay private." >&2
    exit 1
  fi
  if [[ "$vis" != "PRIVATE" && "$vis" != "INTERNAL" ]]; then
    echo "install: refusing because repo visibility is ${vis}. Repos stay private." >&2
    exit 1
  fi
fi

gitpath() { # gitpath NAME: git's own path NAME for the target; .git may be a file (linked worktree) or core.hooksPath set
  local p
  p=$(git -C "$TARGET" rev-parse --git-path "$1")
  case "$p" in /*|[A-Za-z]:*) printf '%s\n' "$p" ;; *) printf '%s\n' "$TARGET/$p" ;; esac
}
work=$(gitpath factory-install)
if [[ -e "$work" ]]; then
  echo "install: refusing because $work exists (left by an interrupted install; it may hold the old skill trees). Restore from it or remove it, then re-run." >&2
  exit 1
fi

branch=$(git -C "$TARGET" branch --show-current)
# Every refusal comes before the rollback trap below: a refusal changes nothing, so it restores nothing.
if [[ "$branch" != "factory/baseline" ]] && git -C "$TARGET" show-ref --verify --quiet refs/heads/factory/baseline; then
  echo "install: refusing because factory/baseline already exists and HEAD is $branch" >&2
  exit 1
fi
orig_head=$(git -C "$TARGET" rev-parse -q --verify HEAD || true)
created=0
hookfile=""
hook_saved=0
backup=""
# On any failure from here on, put the target back as it was so a re-run works.
rollback() {
  set +e
  echo "install: failed; restoring $TARGET" >&2
  git -C "$TARGET" reset -q --hard 2>/dev/null || git -C "$TARGET" read-tree --empty
  git -C "$TARGET" clean -fdq
  [[ -n "$backup" ]] && rm -rf "$backup"
  for rel in skills .claude/skills .agents/skills; do
    if [[ -e "$work/moved/$rel" || -L "$work/moved/$rel" ]]; then
      rm -rf "${TARGET:?}/$rel"
      mkdir -p "$(dirname "$TARGET/$rel")"
      mv "$work/moved/$rel" "$TARGET/$rel"
    fi
  done
  if [[ "$hook_saved" -eq 1 ]]; then
    rm -f "$hookfile"
    cp -p "$work/pre-push" "$hookfile"
  elif [[ -n "$hookfile" ]]; then
    rm -f "$hookfile"
  fi
  if [[ "$created" -eq 1 ]]; then
    if [[ -n "$branch" ]]; then
      git -C "$TARGET" symbolic-ref HEAD "refs/heads/$branch"
    else
      git -C "$TARGET" checkout -q --detach "$orig_head"
    fi
    git -C "$TARGET" branch -q -D factory/baseline 2>/dev/null
  fi
}
# After a successful install: files from the old skill trees that the backup lacks (git ignores
# them) are kept under the git dir, never committed, instead of being deleted with $work.
keep_moved() {
  local f rel kept
  [[ -d "$work/moved" && -n "$backup" ]] || return 0
  while IFS= read -r -d '' f; do
    rel=${f#"$work/moved/"}
    if [[ ! -e "$backup/$rel" && ! -L "$backup/$rel" ]]; then
      kept=$(gitpath "factory-harness-kept/$stamp")
      [[ -e "$kept" ]] && kept="$kept-$$"
      mkdir -p "$(dirname "$kept")"
      mv "$work/moved" "$kept"
      echo "install: files git ignores in the old skill trees were kept, not committed: $kept"
      return 0
    fi
  done < <(find "$work/moved" \( -type f -o -type l \) -print0)
}
on_exit() {
  local rc=$1
  trap - EXIT
  if [[ "$rc" -ne 0 ]]; then rollback; else keep_moved; fi
  rm -rf "$work"
  exit "$rc"
}
mkdir -p "$work/moved"
trap 'on_exit $?' EXIT
trap 'exit 130' INT TERM HUP

if [[ "$branch" != "factory/baseline" ]]; then
  created=1  # factory/baseline did not exist (checked above), so a rollback may delete it
  git -C "$TARGET" switch -c factory/baseline
fi

stamp=$(date +%Y%m%d%H%M%S)
if [[ -e "$TARGET/factory-harness-backup/$stamp" ]]; then
  n=2
  while [[ -e "$TARGET/factory-harness-backup/$stamp-$n" ]]; do n=$((n + 1)); done
  stamp="$stamp-$n"
fi
backup="$TARGET/factory-harness-backup/$stamp"
# Back up only what git would keep: tracked and non-ignored files, judged at their
# own path (root-anchored rules miss the copies). Job folders and local settings never.
# Links are copied as links (or as text holding the target), never followed.
git -C "$TARGET" ls-files -z --cached --others --exclude-standard -- \
  .claude factory guards manager tools prompts .agents .grok .harness skills .harness-verify >"$work/backup-list"
while IFS= read -r -d '' rel; do
  case "$rel" in factory/jobs/*|.claude/settings.local.json) continue ;; esac
  src="$TARGET/$rel"
  if [[ -d "$src" && ! -L "$src" ]]; then continue; fi  # a submodule or nested repo
  mkdir -p "$(dirname "$backup/$rel")"
  if [[ -L "$src" ]]; then
    ln -s "$(readlink "$src")" "$backup/$rel" 2>/dev/null || printf '%s' "$(readlink "$src")" >"$backup/$rel"
  else
    cp -p "$src" "$backup/$rel"
  fi
done <"$work/backup-list"

# One skill tree. skills/ is canonical. .agents/skills/<name> links into it.
# .claude/skills/<name> points through .agents/skills. Move any previous
# copies aside (kept for a rollback) so this install does not leave a second tree.
for rel in skills .claude/skills .agents/skills; do
  if [[ -e "$TARGET/$rel" || -L "$TARGET/$rel" ]]; then
    mkdir -p "$(dirname "$work/moved/$rel")"
    mv "$TARGET/$rel" "$work/moved/$rel"
  fi
done

mkdir -p "$TARGET/.claude" "$TARGET/factory" "$TARGET/guards" "$TARGET/manager" "$TARGET/tools" "$TARGET/prompts" "$TARGET/.agents" "$TARGET/.grok" "$TARGET/.harness"
cp -R "$HARNESS/skills" "$TARGET/skills"
if [[ "$rebuild" -eq 0 ]]; then
  cp -R "$HARNESS/.claude/." "$TARGET/.claude/"
fi
cp -R "$HARNESS/factory/." "$TARGET/factory/"
cp -R "$HARNESS/guards/." "$TARGET/guards/"
cp -R "$HARNESS/manager/." "$TARGET/manager/"
cp -R "$HARNESS/tools/." "$TARGET/tools/"
cp -R "$HARNESS/prompts/." "$TARGET/prompts/"
if [[ "$rebuild" -eq 0 ]]; then
  cp -R "$HARNESS/.agents/." "$TARGET/.agents/"
else
  # Copy everything but the skills link trees, then rebuild them: a real link if
  # the OS allows it, else a copy of skills/<name>.
  shopt -s nullglob dotglob
  for src in .claude .agents; do
    for entry in "$HARNESS/$src"/*; do
      [[ "$(basename "$entry")" == skills ]] || cp -R "$entry" "$TARGET/$src/"
    done
  done
  shopt -u nullglob dotglob
  mkdir -p "$TARGET/.agents/skills" "$TARGET/.claude/skills"
  [[ -f "$HARNESS/.agents/skills/README.md" ]] && cp "$HARNESS/.agents/skills/README.md" "$TARGET/.agents/skills/README.md"
  link_or_copy() { # link_or_copy <link target> <link path>
    ln -s "$1" "$2" 2>/dev/null || true
    if [[ -L "$2" && "$(readlink "$2" | tr '\\' '/')" == "$1" ]]; then return; fi
    rm -rf "$2"
    cp -R "$TARGET/skills/$name" "$2"
  }
  for dir in "$TARGET"/skills/*/; do
    name=$(basename "$dir")
    [[ -f "$dir/SKILL.md" ]] || continue
    link_or_copy "../../skills/$name" "$TARGET/.agents/skills/$name"
    link_or_copy "../../.agents/skills/$name" "$TARGET/.claude/skills/$name"
  done
fi
cp -R "$HARNESS/.grok/." "$TARGET/.grok/"
cp -R "$HARNESS/.harness/." "$TARGET/.harness/"
cp "$HARNESS/.harness-verify" "$TARGET/.harness-verify"
cp "$HARNESS/README.md" "$TARGET/factory/HARNESS.md"
chmod +x "$TARGET/factory/checks.sh" "$TARGET/factory/check-patterns.sh" "$TARGET/factory/check-proof.sh" "$TARGET/factory/check-walk.sh" "$TARGET/factory/list-pattern-debt.sh" "$TARGET/factory/promote-lessons.sh" "$TARGET/factory/metrics.sh" "$TARGET/factory/swarm-health.sh" "$TARGET/factory/replay.sh" "$TARGET/factory/bin/pick-skill" "$TARGET/factory/bin/slice-context" "$TARGET/factory/bin/"* "$TARGET/guards/push-guard.sh" "$TARGET/guards/pre-push" "$TARGET/.claude/hooks/"*.sh

# rel_in PATH DIR: print PATH relative to DIR and succeed when PATH is DIR or inside it.
# Compares folders, not spellings (/tmp and /private/tmp, C:/ and /c/, case); links are resolved first.
rel_in() {
  local d=$1 rest="" up
  while [[ ! -d "$d" ]]; do rest="/$(basename "$d")$rest"; d=$(dirname "$d"); done
  d=$(cd -P "$d" && pwd -P)
  while :; do
    if [[ "$d" -ef "$2" ]]; then printf '%s\n' "${rest#/}"; return 0; fi
    up=$(dirname "$d")
    if [[ "$up" == "$d" ]]; then return 1; fi
    rest="/$(basename "$d")$rest"
    d=$up
  done
}
# The hook goes where git runs it: core.hooksPath, or the common hooks dir of a linked worktree.
# Only inside this repo (its git dir or its worktree): a shared hooks folder serves other repos too.
hooks=$(gitpath hooks)
common=$(git -C "$TARGET" rev-parse --git-common-dir)
case "$common" in /*|[A-Za-z]:*) ;; *) common="$TARGET/$common" ;; esac
hook_rel=""
if rel_in "$hooks" "$common" >/dev/null; then
  hooks_in=gitdir
elif hook_rel=$(rel_in "$hooks" "$TARGET"); then
  hooks_in=tree
else
  hooks_in=""
  echo "install: did not install the pre-push hook: core.hooksPath is $hooks, outside this repo, and other repos may use that folder." >&2
  echo "install: to add it by hand, copy $TARGET/guards/pre-push to $hooks/pre-push (it then runs for every repo using that folder), or give this repo its own: git -C $TARGET config core.hooksPath .githooks and re-run." >&2
fi
if [[ -n "$hooks_in" ]]; then
  hookfile="$hooks/pre-push"
  mkdir -p "$hooks"
  if [[ -e "$hooks/pre-push" || -L "$hooks/pre-push" ]]; then
    cp -p "$hooks/pre-push" "$work/pre-push"
    hook_saved=1
    if ! cmp -s "$hooks/pre-push" "$HARNESS/guards/pre-push"; then
      mkdir -p "$backup/git-hooks"
      cp -p "$hooks/pre-push" "$backup/git-hooks/pre-push"
      echo "install: backed up the existing pre-push hook to factory-harness-backup/$stamp/git-hooks/pre-push"
    fi
  fi
  rm -f "$hookfile"
  cp "$HARNESS/guards/pre-push" "$hookfile"
  chmod +x "$hookfile"
  # A hooks dir inside the worktree (core.hooksPath=.githooks) is tracked content: commit the hook too.
  if [[ "$hooks_in" == tree ]]; then
    hook_rel="${hook_rel:+$hook_rel/}pre-push"
    if ! git -C "$TARGET" check-ignore -q -- "$hook_rel"; then git -C "$TARGET" add -- "$hook_rel"; fi
  fi
fi

ignore="$TARGET/.gitignore"
touch "$ignore"
# The $'\r' forms match a CRLF file (a core.autocrlf=true checkout), so a re-install adds nothing twice.
for line in '/factory/jobs/' '/.worktrees/' '__pycache__/'; do
  if ! grep -Fxq -e "$line" -e "$line"$'\r' "$ignore"; then
    printf '%s\n' "$line" >> "$ignore"
  fi
done

# Keep the installed scripts LF on Windows checkouts (core.autocrlf=true breaks bash). Append once; keep the user's lines.
attrs="$TARGET/.gitattributes"
if ! grep -Fxq -e '# factory-harness: begin' -e $'# factory-harness: begin\r' "$attrs" 2>/dev/null; then
  if [[ -s "$attrs" && -n "$(tail -c 1 "$attrs")" ]]; then echo >>"$attrs"; fi
  printf '%s\n' '# factory-harness: begin' '# The harness scripts need LF line endings.' \
    '/.claude/** text=auto eol=lf' '/.agents/** text=auto eol=lf' '/.grok/** text=auto eol=lf' \
    '/.harness/** text=auto eol=lf' '/.harness-verify text eol=lf' '/factory/** text=auto eol=lf' \
    '/factory/bin/* text eol=lf' '/guards/** text eol=lf' '/manager/** text=auto eol=lf' \
    '/prompts/** text=auto eol=lf' '/skills/** text=auto eol=lf' '/tools/** text=auto eol=lf' \
    '/scripts/map_repo.py text eol=lf' '# factory-harness: end' >>"$attrs"
fi

if [[ "$skip_token" -eq 1 ]]; then
  echo "install: skipped token-setup (--skip-token-setup)"
elif [[ -n "$answers" ]]; then
  "$py" "$TARGET/factory/bin/token-setup" --project "$TARGET" --answers "$answers"
elif [[ -t 0 ]]; then
  # Under mintty bash sees a terminal but native Python sees a pipe; token-setup then asks nothing and exits 2.
  if "$py" "$TARGET/factory/bin/token-setup" --project "$TARGET"; then rc=0; else rc=$?; fi
  if [[ "$rc" -eq 2 ]]; then
    echo "install: token-setup did not finish (exit 2: Python found no terminal to ask in, or it stopped with the message above). Skipped; the install continues. Re-run $py factory/bin/token-setup --project $TARGET --answers FILE."
  elif [[ "$rc" -ne 0 ]]; then
    exit "$rc"
  fi
else
  echo "install: skipped token-setup (no TTY and no --answers file). Re-run factory/bin/token-setup --project $TARGET --answers FILE."
fi

git -C "$TARGET" add .claude factory guards .gitignore .gitattributes manager tools prompts .agents .grok .harness .harness-verify skills
for rel in AGENTS.md CLAUDE.md GEMINI.md CODE_MAP.md scripts .geminiignore; do
  if [[ -e "$TARGET/$rel" ]]; then
    git -C "$TARGET" add -- "$rel"
  fi
done
# token-setup writes a CLAUDE.md pointer beside each nested AGENTS.md.
git -C "$TARGET" ls-files -z --others --exclude-standard -- ':(glob)**/CLAUDE.md' >"$work/pointers"
while IFS= read -r -d '' rel; do
  git -C "$TARGET" add -- "$rel"
done <"$work/pointers"
if [[ -d "$backup" ]] && ! git -C "$TARGET" check-ignore -q -- "factory-harness-backup/$stamp"; then
  git -C "$TARGET" add "factory-harness-backup/$stamp"
fi

if git -C "$TARGET" diff --cached --quiet; then
  echo "install: factory/baseline already matches this harness. No commit made. No push."
  exit 0
fi

git -C "$TARGET" commit -m "Install factory harness on factory/baseline.

Local commit only. The approver does not merge. No push."

echo "install: committed on factory/baseline in $TARGET. No push."
