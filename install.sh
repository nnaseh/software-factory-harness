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

HARNESS=$(cd -P "$(dirname "$0")" && pwd)
TARGET=$(cd -P "$target" && pwd)

case "$TARGET" in
  "$HARNESS"|"$HARNESS"/*)
    echo "install: refusing because the target is inside the harness template" >&2
    exit 1
    ;;
esac

git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null

if [[ -n "$(git -C "$TARGET" status --porcelain)" ]]; then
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

branch=$(git -C "$TARGET" branch --show-current)
if [[ "$branch" != "factory/baseline" ]]; then
  if git -C "$TARGET" show-ref --verify --quiet refs/heads/factory/baseline; then
    echo "install: refusing because factory/baseline already exists and HEAD is $branch" >&2
    exit 1
  fi
  git -C "$TARGET" switch -c factory/baseline
fi

stamp=$(date +%Y%m%d%H%M%S)
backup="$TARGET/factory-harness-backup/$stamp"
for rel in .claude factory guards manager tools prompts .agents .grok .harness skills; do
  if [[ -e "$TARGET/$rel" || -L "$TARGET/$rel" ]]; then
    mkdir -p "$backup/$rel"
    cp -R "$TARGET/$rel/." "$backup/$rel/"
  fi
done
if [[ -f "$TARGET/.harness-verify" ]]; then
  mkdir -p "$backup"
  cp "$TARGET/.harness-verify" "$backup/.harness-verify"
fi

# One skill tree. skills/ is canonical. .claude/skills and the four
# .agents/skills entries are relative symlinks into it. Remove any previous
# copies after the backup above so this install does not leave a second tree.
if [[ -e "$TARGET/skills" || -L "$TARGET/skills" ]]; then
  rm -rf "$TARGET/skills"
fi
if [[ -e "$TARGET/.claude/skills" || -L "$TARGET/.claude/skills" ]]; then
  rm -rf "$TARGET/.claude/skills"
fi
if [[ -d "$TARGET/.agents/skills" ]]; then
  for name in project-memory engineering-evidence engineering-reporting engineering-change; do
    if [[ -e "$TARGET/.agents/skills/$name" || -L "$TARGET/.agents/skills/$name" ]]; then
      rm -rf "$TARGET/.agents/skills/$name"
    fi
  done
fi

mkdir -p "$TARGET/.claude" "$TARGET/factory" "$TARGET/guards" "$TARGET/manager" "$TARGET/tools" "$TARGET/prompts" "$TARGET/.agents" "$TARGET/.grok" "$TARGET/.harness"
cp -R "$HARNESS/skills" "$TARGET/skills"
cp -R "$HARNESS/.claude/." "$TARGET/.claude/"
cp -R "$HARNESS/factory/." "$TARGET/factory/"
cp -R "$HARNESS/guards/." "$TARGET/guards/"
cp -R "$HARNESS/manager/." "$TARGET/manager/"
cp -R "$HARNESS/tools/." "$TARGET/tools/"
cp -R "$HARNESS/prompts/." "$TARGET/prompts/"
cp -R "$HARNESS/.agents/." "$TARGET/.agents/"
cp -R "$HARNESS/.grok/." "$TARGET/.grok/"
cp -R "$HARNESS/.harness/." "$TARGET/.harness/"
cp "$HARNESS/.harness-verify" "$TARGET/.harness-verify"
cp "$HARNESS/README.md" "$TARGET/factory/HARNESS.md"
chmod +x "$TARGET/factory/checks.sh" "$TARGET/factory/check-patterns.sh" "$TARGET/factory/check-proof.sh" "$TARGET/factory/list-pattern-debt.sh" "$TARGET/factory/promote-lessons.sh" "$TARGET/factory/metrics.sh" "$TARGET/factory/swarm-health.sh" "$TARGET/factory/replay.sh" "$TARGET/factory/bin/pick-skill" "$TARGET/factory/bin/slice-context" "$TARGET/factory/bin/"* "$TARGET/guards/push-guard.sh" "$TARGET/guards/pre-push" "$TARGET/.claude/hooks/"*.sh

mkdir -p "$TARGET/.git/hooks"
cp "$HARNESS/guards/pre-push" "$TARGET/.git/hooks/pre-push"
chmod +x "$TARGET/.git/hooks/pre-push"

ignore="$TARGET/.gitignore"
touch "$ignore"
for line in '/factory/jobs/' '/.worktrees/'; do
  if ! grep -Fxq "$line" "$ignore"; then
    printf '%s\n' "$line" >> "$ignore"
  fi
done

if [[ "$skip_token" -eq 1 ]]; then
  echo "install: skipped token-setup (--skip-token-setup)"
elif [[ -n "$answers" ]]; then
  python3 "$TARGET/factory/bin/token-setup" --project "$TARGET" --answers "$answers"
elif [[ -t 0 ]]; then
  python3 "$TARGET/factory/bin/token-setup" --project "$TARGET"
else
  echo "install: skipped token-setup (no TTY and no --answers file). Re-run factory/bin/token-setup --project $TARGET --answers FILE."
fi

git -C "$TARGET" add .claude factory guards .gitignore manager tools prompts .agents .grok .harness .harness-verify skills
for rel in AGENTS.md CLAUDE.md GEMINI.md CODE_MAP.md scripts .geminiignore; do
  if [[ -e "$TARGET/$rel" ]]; then
    git -C "$TARGET" add -- "$rel"
  fi
done
if [[ -d "$TARGET/factory-harness-backup/$stamp" ]]; then
  git -C "$TARGET" add "factory-harness-backup/$stamp"
fi

if git -C "$TARGET" diff --cached --quiet; then
  echo "install: factory/baseline already matches this harness. No commit made. No push."
  exit 0
fi

git -C "$TARGET" commit -m "Install factory harness on factory/baseline.

Local commit only. The approver does not merge. No push."

echo "install: committed on factory/baseline in $TARGET. No push."
