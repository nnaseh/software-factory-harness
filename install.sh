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

# --untracked-files=normal: the install stages whole folders, so no untracked file may be swept into its commit.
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
installed=""   # the install's own commit, once made
idx=""         # git's index file, copied to $work/index before the install first stages anything
idx_state=""
seen=$'\n'
# record REL: before the install first changes REL (a path in the target), note in $work/manifest
# whether it existed, and keep a copy of it, so a rollback undoes this install and nothing else.
record() {
  local rel=$1
  [[ "$seen" == *$'\n'"$rel"$'\n'* ]] && return 0
  seen="$seen$rel"$'\n'
  if [[ -e "$TARGET/$rel" || -L "$TARGET/$rel" ]]; then
    mkdir -p "$(dirname "$work/orig/$rel")"
    cp -pR "$TARGET/$rel" "$work/orig/$rel"
    printf 'modified %s\n' "$rel" >>"$work/manifest"
  else
    case "$rel" in */*) [[ -e "$TARGET/${rel%/*}" ]] || record "${rel%/*}" ;; esac  # missing parents first
    printf 'created %s\n' "$rel" >>"$work/manifest"
  fi
}
# standin PATH: symlink target, or the text of a core.symlinks=false stand-in file.
# CR and a trailing newline do not count; backslashes are slashes. Empty if PATH is neither.
standin() {
  local t
  if [[ -L "$1" ]]; then
    t=$(readlink "$1" 2>/dev/null) || true
  elif [[ -f "$1" ]]; then
    t=$(tr -d '\r' <"$1") || true
  else
    return 0
  fi
  printf '%s' "$t" | tr -d '\r' | tr '\\' '/'
}
# same A B: two links to the same place (a stand-in file counts as its target), or two
# files with the same exec bit and the same bytes. CRLF and LF are the same text, so a
# core.autocrlf checkout is not a change.
same() {
  if [[ -L "$1" || -L "$2" ]]; then
    [[ "$(standin "$1")" == "$(standin "$2")" ]]
    return
  fi
  [[ -f "$1" && -f "$2" ]] || return 1
  { [[ -x "$1" && -x "$2" ]] || [[ ! -x "$1" && ! -x "$2" ]]; } || return 1
  cmp -s "$1" "$2" && return 0
  cmp -s <(tr -d '\r' <"$1") <(tr -d '\r' <"$2")
}
# copy_tree SRC REL: like cp -R SRC TARGET/REL, but files already identical are left alone (dates kept)
# and every change is recorded first. A link is copied as a link (cp -R does not follow it).
copy_tree() {
  local src=$1 f rel
  while IFS= read -r -d '' f; do
    rel=$2${f#"$src"}
    # token-setup owns these once it has backed them up: copying the harness copy over its output made it refuse.
    case "$rel" in .claude/settings.json|.harness/ignore-paths.txt) [[ -e "$TARGET/$rel.bak" ]] && continue ;; esac
    if [[ -d "$f" && ! -L "$f" ]]; then
      [[ -d "$TARGET/$rel" && ! -L "$TARGET/$rel" ]] && continue
      record "$rel"
      rm -f "$TARGET/$rel"
      mkdir -p "$TARGET/$rel"
      continue
    fi
    same "$f" "$TARGET/$rel" && continue
    # Same bytes and already executable (the chmod below may have made it so): leave it.
    if [[ -f "$TARGET/$rel" && -x "$TARGET/$rel" && ! -L "$TARGET/$rel" && ! -L "$f" ]] && cmp -s "$f" "$TARGET/$rel"; then continue; fi
    record "$rel"
    if [[ -e "$TARGET/$rel" || -L "$TARGET/$rel" ]]; then rm -rf "${TARGET:?}/$rel"; fi
    cp -R "$f" "$TARGET/$rel"
  done < <(find "$src" -name __pycache__ -prune -o -print0)
}
# append_lines FILE LINE...: add lines at the end of FILE (created if missing). An unterminated last
# line is ended first, so nothing is merged into it; a CRLF file gets CRLF lines; existing bytes stay.
append_lines() {
  local f=$1 eol=$'\n' last first
  shift
  # Read the file itself. A pipe (head, command substitution) drops CR on Git Bash, and the
  # CRLF file would then be extended with LF-only lines.
  if [[ -s "$f" ]]; then
    IFS= read -r first <"$f" || true
    case "$first" in *$'\r') eol=$'\r\n' ;; esac
    last=$(tail -c 1 "$f" || true)
    if [[ "$last" == $'\r' ]]; then printf '\n' >>"$f"; elif [[ -n "$last" ]]; then printf '%s' "$eol" >>"$f"; fi
  fi
  printf "%s$eol" "$@" >>"$f"
}
# On any failure from here on, undo exactly what this install changed, from its manifest, so a re-run works.
# No hard reset and no git clean: files the install did not touch (dirty, untracked, ignored) are left alone.
rollback() {
  set +e
  echo "install: failed; restoring $TARGET" >&2
  local line rel i lines
  lines=()
  [[ -n "$backup" ]] && rm -rf "$backup"
  if [[ -f "$work/manifest" ]]; then
    while IFS= read -r line; do lines+=("$line"); done <"$work/manifest"
  fi
  for ((i = ${#lines[@]} - 1; i >= 0; i--)); do  # newest first: files before the folders that hold them
    rel=${lines[i]#* }
    case "${lines[i]}" in
      modified\ *) rm -rf "${TARGET:?}/$rel"; cp -pR "$work/orig/$rel" "$TARGET/$rel" ;;
      created\ *)
        if [[ -d "$TARGET/$rel" && ! -L "$TARGET/$rel" ]]; then rmdir "$TARGET/$rel" 2>/dev/null; else rm -f "$TARGET/$rel"; fi
        ;;
    esac
  done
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
  # HEAD moves back without touching the worktree; the index file is put back as it was before the first git add.
  if [[ "$created" -eq 1 ]]; then
    if [[ -n "$branch" ]]; then
      git -C "$TARGET" symbolic-ref HEAD "refs/heads/$branch"
    else
      git -C "$TARGET" update-ref --no-deref HEAD "$orig_head"
    fi
    git -C "$TARGET" branch -q -D factory/baseline 2>/dev/null
  elif [[ -n "$installed" ]]; then
    # Only while HEAD is still the install's own commit (update-ref checks the old value).
    if [[ -n "$orig_head" ]]; then
      git -C "$TARGET" update-ref -m "install: rollback" HEAD "$orig_head" "$installed"
    else
      git -C "$TARGET" update-ref -d HEAD "$installed"
    fi
  fi
  case "$idx_state" in
    saved) cp -p "$work/index" "$idx" ;;
    absent) rm -f "$idx" ;;
  esac
}
# After a successful install: files from the old skill trees that the backup lacks (git ignores
# them) are kept under the git dir, never committed, instead of being deleted with $work.
keep_moved() {
  local f rel kept
  [[ -d "$work/moved" && -n "$backup" ]] || return 0
  # Old files the new trees hold unchanged go back in place, so their dates stay as they were.
  while IFS= read -r -d '' f; do
    rel=${f#"$work/moved/"}
    if same "$f" "$TARGET/$rel"; then rm -f "$TARGET/$rel"; mv "$f" "$TARGET/$rel"; fi
  done < <(find "$work/moved" \( -type f -o -type l \) -print0)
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
# Built under the git dir and moved into the tree at the end: token-setup must not see it as project content.
backup="$work/backup"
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

copy_tree "$HARNESS/skills" skills
for rel in factory guards manager tools prompts .grok .harness; do copy_tree "$HARNESS/$rel" "$rel"; done
if [[ "$rebuild" -eq 0 ]]; then
  copy_tree "$HARNESS/.claude" .claude
  copy_tree "$HARNESS/.agents" .agents
else
  # Copy everything but the skills link trees, then rebuild them: a real link if
  # the OS allows it, else a copy of skills/<name>.
  for rel in .claude .agents .claude/skills .agents/skills; do
    [[ -d "$TARGET/$rel" ]] || { record "$rel"; mkdir -p "$TARGET/$rel"; }
  done
  shopt -s nullglob dotglob
  for src in .claude .agents; do
    for entry in "$HARNESS/$src"/*; do
      [[ "$(basename "$entry")" == skills ]] || copy_tree "$entry" "$src/$(basename "$entry")"
    done
  done
  shopt -u nullglob dotglob
  [[ -f "$HARNESS/.agents/skills/README.md" ]] && copy_tree "$HARNESS/.agents/skills/README.md" .agents/skills/README.md
  link_or_copy() { # link_or_copy <link target> <link path>
    record "${2#"$TARGET/"}"
    ln -s "$1" "$2" 2>/dev/null || true
    if [[ -L "$2" && "$(readlink "$2" | tr '\\' '/')" == "$1" ]]; then return; fi
    rm -rf "$2"
    copy_tree "$TARGET/skills/$name" "${2#"$TARGET/"}"
  }
  for dir in "$TARGET"/skills/*/; do
    name=$(basename "$dir")
    [[ -f "$dir/SKILL.md" ]] || continue
    link_or_copy "../../skills/$name" "$TARGET/.agents/skills/$name"
    link_or_copy "../../.agents/skills/$name" "$TARGET/.claude/skills/$name"
  done
fi
copy_tree "$HARNESS/.harness-verify" .harness-verify
copy_tree "$HARNESS/README.md" factory/HARNESS.md
for f in "$TARGET/factory/checks.sh" "$TARGET/factory/check-patterns.sh" "$TARGET/factory/check-proof.sh" "$TARGET/factory/check-walk.sh" "$TARGET/factory/list-pattern-debt.sh" "$TARGET/factory/promote-lessons.sh" "$TARGET/factory/metrics.sh" "$TARGET/factory/swarm-health.sh" "$TARGET/factory/replay.sh" "$TARGET/factory/bin/pick-skill" "$TARGET/factory/bin/slice-context" "$TARGET/factory/bin/"* "$TARGET/guards/push-guard.sh" "$TARGET/guards/pre-push" "$TARGET/.claude/hooks/"*.sh; do
  [[ -x "$f" ]] || { record "${f#"$TARGET/"}"; chmod +x "$f"; }
done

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
# Keep the index as it is now: a rollback puts it back, so the user's staged entries survive.
idx=$(gitpath index)
if [[ -e "$idx" ]]; then cp -p "$idx" "$work/index"; idx_state=saved; else idx_state=absent; fi
if [[ -n "$hooks_in" ]]; then
  hookfile="$hooks/pre-push"
  if [[ "$hooks_in" == tree && -n "$hook_rel" && ! -e "$hooks" ]]; then record "$hook_rel"; fi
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
  if ! cmp -s "$HARNESS/guards/pre-push" "$hookfile" || [[ ! -x "$hookfile" ]]; then
    rm -f "$hookfile"
    cp "$HARNESS/guards/pre-push" "$hookfile"
    chmod +x "$hookfile"
  fi
  # A hooks dir inside the worktree (core.hooksPath=.githooks) is tracked content: commit the hook too.
  if [[ "$hooks_in" == tree ]]; then
    hook_rel="${hook_rel:+$hook_rel/}pre-push"
    if ! git -C "$TARGET" check-ignore -q -- "$hook_rel"; then git -C "$TARGET" add -- "$hook_rel"; fi
  fi
fi

ignore="$TARGET/.gitignore"
# has_line FILE LINE: true when LINE is a whole line of FILE. CR is stripped first, because a
# core.autocrlf checkout is CRLF and a CR in grep's pattern is dropped on Git Bash.
has_line() {
  local f=$1 line=$2
  [[ -f "$f" ]] || return 1
  tr -d '\r' <"$f" | grep -Fxq -e "$line"
}
for line in '/factory/jobs/' '/.worktrees/' '__pycache__/'; do
  if ! has_line "$ignore" "$line"; then
    record .gitignore
    append_lines "$ignore" "$line"
  fi
done

# Keep the installed scripts LF on Windows checkouts (core.autocrlf=true breaks bash). Append once; keep the user's lines.
attrs="$TARGET/.gitattributes"
if ! has_line "$attrs" '# factory-harness: begin'; then
  record .gitattributes
  append_lines "$attrs" '# factory-harness: begin' '# The harness scripts need LF line endings.' \
    '/.claude/** text=auto eol=lf' '/.agents/** text=auto eol=lf' '/.grok/** text=auto eol=lf' \
    '/.harness/** text=auto eol=lf' '/.harness-verify text eol=lf' '/factory/** text=auto eol=lf' \
    '/factory/bin/* text eol=lf' '/guards/** text eol=lf' '/manager/** text=auto eol=lf' \
    '/prompts/** text=auto eol=lf' '/skills/** text=auto eol=lf' '/tools/** text=auto eol=lf' \
    '/scripts/map_repo.py text eol=lf' '# factory-harness: end'
fi

# token-setup writes these (and a CLAUDE.md beside each nested AGENTS.md): record them before it runs.
if [[ "$skip_token" -eq 0 ]]; then
  for rel in AGENTS.md CLAUDE.md GEMINI.md .geminiignore CODE_MAP.md scripts/map_repo.py .harness/ignore-paths.txt .claude/settings.json; do
    record "$rel"
    record "$rel.bak"
  done
  record .agents/skills/README.md
  record .claude/skills
  while IFS= read -r -d '' f; do
    rel=${f#"$TARGET/"}
    [[ "$rel" == AGENTS.md ]] || record "${rel%AGENTS.md}CLAUDE.md"
  done < <(find "$TARGET" -mindepth 1 -name '.*' -prune -o -name AGENTS.md -print0)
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
# The .bak files are token-setup's copies of the versions it replaced.
for rel in AGENTS.md CLAUDE.md GEMINI.md CODE_MAP.md scripts .geminiignore AGENTS.md.bak CLAUDE.md.bak GEMINI.md.bak CODE_MAP.md.bak .geminiignore.bak; do
  if [[ -e "$TARGET/$rel" ]]; then
    git -C "$TARGET" add -- "$rel"
  fi
done
# token-setup writes a CLAUDE.md pointer beside each nested AGENTS.md.
git -C "$TARGET" ls-files -z --others --exclude-standard -- ':(glob)**/CLAUDE.md' >"$work/pointers"
while IFS= read -r -d '' rel; do
  git -C "$TARGET" add -- "$rel"
done <"$work/pointers"
# The backup keeps only what this install changed; a re-install that changes nothing leaves none.
if [[ -d "$backup" ]]; then
  while IFS= read -r -d '' f; do
    rel=${f#"$backup/"}
    if [[ "$rel" != git-hooks/* ]] && same "$f" "$TARGET/$rel"; then rm -f "$f"; fi
  done < <(find "$backup" \( -type f -o -type l \) -print0)
  find "$backup" -depth -type d -empty -exec rmdir {} \;
fi
if [[ -d "$backup" ]]; then
  [[ -e "$TARGET/factory-harness-backup" ]] || record factory-harness-backup
  mkdir -p "$TARGET/factory-harness-backup"
  mv "$backup" "$TARGET/factory-harness-backup/$stamp"
fi
backup="$TARGET/factory-harness-backup/$stamp"
if [[ -d "$backup" ]] && ! git -C "$TARGET" check-ignore -q -- "factory-harness-backup/$stamp"; then
  git -C "$TARGET" add "factory-harness-backup/$stamp"
fi

if git -C "$TARGET" diff --cached --quiet; then
  echo "install: already installed: factory/baseline already matches this harness. No commit made. No push."
  exit 0
fi

git -C "$TARGET" commit -m "Install factory harness on factory/baseline.

Local commit only. The approver does not merge. No push."
installed=$(git -C "$TARGET" rev-parse HEAD)
# Test-only: tests/test_install_rollback.sh sets this to prove the rollback undoes a commit already made.
if [[ -n "${FACTORY_INSTALL_TEST_FAIL_AFTER_COMMIT:-}" ]]; then
  echo "install: test-only failure after the commit (FACTORY_INSTALL_TEST_FAIL_AFTER_COMMIT)" >&2
  exit 1
fi

echo "install: committed on factory/baseline in $TARGET. No push."
