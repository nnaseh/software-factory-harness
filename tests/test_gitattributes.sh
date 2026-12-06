#!/usr/bin/env bash
# .gitattributes keeps scripts LF, even where core.autocrlf=true (Git for Windows default).
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/factory-harness-attrs.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

[[ -f "$HARNESS/.gitattributes" ]] || fail "no .gitattributes in the harness"
for rel in install.sh factory/bin/token-setup factory/bin/job guards/pre-push .claude/hooks/deny-dangerous.sh \
  factory/bin/portable.py README.md factory/config.json .grok/config.toml .harness/ignore-paths.txt .harness-verify; do
  got=$(git -C "$HARNESS" check-attr eol -- "$rel")
  [[ "$got" == "$rel: eol: lf" ]] || fail "$got"
done
pass "scripts, hooks and text files are eol=lf"

# A checkout with core.autocrlf=true still writes LF, extensionless scripts included.
repo="$tmp/repo"
mkdir -p "$repo/factory/bin" "$repo/guards"
git -C "$repo" init -q
cp "$HARNESS/.gitattributes" "$repo/.gitattributes"
printf '#!/usr/bin/env bash\necho a\n' >"$repo/factory/bin/tool"
printf '#!/bin/sh\necho b\n' >"$repo/guards/pre-push"
printf 'echo c\n' >"$repo/x.sh"
printf '# d\n' >"$repo/notes.md"
git -C "$repo" add .gitattributes factory/bin/tool guards/pre-push x.sh notes.md
git -C "$repo" -c user.email=fixture@example.com -c user.name=fixture commit -q -m fixture
rm "$repo/factory/bin/tool" "$repo/guards/pre-push" "$repo/x.sh" "$repo/notes.md"
git -C "$repo" -c core.autocrlf=true checkout -q -- .
for rel in factory/bin/tool guards/pre-push x.sh notes.md; do
  if grep -q $'\r' "$repo/$rel"; then fail "$rel checked out with CRLF under core.autocrlf=true"; fi
done
pass "core.autocrlf=true checkout keeps LF"

echo "ALL PASS"
