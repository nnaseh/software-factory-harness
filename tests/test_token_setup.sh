#!/usr/bin/env bash
# token-setup asks five domain-neutral questions and writes one context file.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
SETUP="$HARNESS/factory/bin/token-setup"
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-token-setup.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

python3 -m py_compile "$SETUP" "$HARNESS/factory/templates/map_repo.py" "$HARNESS/scripts/map_repo.py"
cmp -s "$HARNESS/factory/templates/map_repo.py" "$HARNESS/scripts/map_repo.py" || fail "scripts/map_repo.py drifted from the template"
pass "token-setup and map_repo compile; template and scripts copy match"

empty="$tmp/empty"
mkdir -p "$empty"
set +e
q_out=$(python3 "$SETUP" --project "$empty" --non-interactive </dev/null 2>"$tmp/q.err")
q_code=$?
set -e
[[ "$q_code" -ne 0 ]] || fail "no-tty token-setup exited 0"
[[ ! -e "$empty/AGENTS.md" ]] || fail "no-tty token-setup wrote AGENTS.md"
for question in \
  "What is the goal?" \
  "Who is it for, and what platform or medium?" \
  "What constraints apply?" \
  "What does it depend on outside this project?" \
  "What is the first milestone?"
do
  grep -F -q "$question" <<<"$q_out" || fail "missing question: $question"
done
[[ $(grep -c '?' <<<"$q_out") -eq 5 ]] || fail "expected exactly 5 questions: $q_out"
# Plain </dev/null with no flag or env. Off Windows only: Git Bash can report it as a tty.
case "$(uname -s)" in
  MSYS*|MINGW*|CYGWIN*) ;;
  *)
    set +e
    plain_out=$(HARNESS_NONINTERACTIVE= python3 "$SETUP" --project "$empty" </dev/null 2>/dev/null)
    plain_code=$?
    set -e
    [[ "$plain_code" -eq 2 ]] || fail "plain no-tty token-setup exit $plain_code"
    [[ ! -e "$empty/AGENTS.md" ]] || fail "plain no-tty token-setup wrote AGENTS.md"
    [[ "$plain_out" == "$q_out" ]] || fail "plain no-tty output differs from --non-interactive: $plain_out"
    ;;
esac
pass "no TTY and no answers prints 5 questions and writes nothing"

proj="$tmp/poster"
mkdir -p "$proj/poster" "$proj/.claude" "$proj/.grok"
printf '# Prints\n\nA sheet.\n' >"$proj/poster/README.md"
printf 'old rules\n' >"$proj/CLAUDE.md"
printf 'marker = true\n' >"$proj/.grok/config.toml"
printf '%s\n' '{"hooks":{"Stop":[{"matcher":""}]},"permissions":{"deny":["Read(keep-me)"]}}' >"$proj/.claude/settings.json"
cat >"$tmp/answers.json" <<'EOF'
{
  "goal": "Ship a poster",
  "audience": "A gallery, on paper",
  "constraints": "One week, no outside fonts",
  "dependencies": "A printer",
  "milestone": "A draft layout"
}
EOF
python3 "$SETUP" --project "$proj" --answers "$tmp/answers.json" >"$tmp/run1.out" 2>"$tmp/run1.err"
[[ -f "$proj/AGENTS.md" ]] || fail "AGENTS.md missing"
lines=$(wc -l <"$proj/AGENTS.md" | tr -d ' ')
[[ "$lines" -le 50 ]] || fail "AGENTS.md is $lines lines"
grep -q 'Ship a poster' "$proj/AGENTS.md" || fail "goal missing"
grep -q 'A gallery, on paper' "$proj/AGENTS.md" || fail "audience missing"
grep -q 'A printer' "$proj/AGENTS.md" || fail "dependencies missing"
grep -q 'A draft layout' "$proj/AGENTS.md" || fail "milestone missing"
grep -q 'poster — Prints' "$proj/AGENTS.md" || fail "folder map missed the README heading"
grep -q 'Always check CODE_MAP.md first' "$proj/AGENTS.md" || fail "context rule missing"
if grep -E -q 'Claude|Gemini|Grok|Codex|npm|app store' "$proj/AGENTS.md"; then
  fail "AGENTS.md names a tool or assumes software"
fi
[[ "$(cat "$proj/CLAUDE.md")" == "@AGENTS.md" ]] || fail "CLAUDE.md is not the one-line pointer: $(cat "$proj/CLAUDE.md")"
[[ "$(cat "$proj/GEMINI.md")" == "Read AGENTS.md; it is the only context file." ]] || fail "GEMINI.md pointer: $(cat "$proj/GEMINI.md")"
[[ -f "$proj/CLAUDE.md.bak" ]] || fail "existing CLAUDE.md was not backed up"
grep -q 'old rules' "$proj/CLAUDE.md.bak" || fail "backup lost the old CLAUDE.md"
grep -q 'backed up CLAUDE.md' "$tmp/run1.err" || fail "did not report the CLAUDE.md backup"
[[ "$(cat "$proj/.grok/config.toml")" == "marker = true" ]] || fail "grok config changed"
[[ ! -e "$proj/.codexignore" ]] || fail "wrote an unconfirmed codex ignore file"
grep -q 'node_modules/' "$proj/.geminiignore" || fail "geminiignore missing"
grep -q 'node_modules/' "$proj/.harness/ignore-paths.txt" || fail "harness ignore list missing"
python3 - "$proj/.claude/settings.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert data["hooks"]["Stop"][0]["matcher"] == ""
deny = data["permissions"]["deny"]
assert deny[0] == "Read(keep-me)"
assert "Read(node_modules/**)" in deny
assert deny.count("Read(node_modules/**)") == 1
print("settings merged")
PY
grep -q 'Always check CODE_MAP.md first' "$proj/CODE_MAP.md" || fail "CODE_MAP missing the rule"
[[ -x "$proj/scripts/map_repo.py" ]] || fail "map_repo.py was not installed executable"
grep -q 'not verified locally' "$tmp/run1.err" || fail "gemini was not marked unverified"
grep -q 'grok \[permission\] deny syntax not confirmed' "$tmp/run1.err" || fail "grok skip not reported"
grep -q 'codex ignore mechanism not confirmed' "$tmp/run1.err" || fail "codex skip not reported"
[[ -f "$proj/.agents/skills/README.md" ]] || fail "missing .agents/skills README"
if [[ -L "$proj/.claude/skills" ]]; then
  link=$(python3 -c 'import os,sys; print(os.readlink(sys.argv[1]))' "$proj/.claude/skills")
  link=${link//$'\r'/}
  [[ "${link//\\//}" == "../.agents/skills" ]] || fail ".claude/skills does not point at .agents/skills"
else
  # No symlink privilege (Windows): token-setup copies the folder instead.
  case "$(uname -s)" in MSYS*|MINGW*|CYGWIN*) ;; *) fail ".claude/skills is not a link" ;; esac
  [[ -f "$proj/.claude/skills/README.md" ]] || fail ".claude/skills is neither a link nor a copy"
fi
pass "answers render one context file, pointers, ignores, and a map"

python3 "$SETUP" --project "$proj" --answers "$tmp/answers.json" >"$tmp/run2.out" 2>"$tmp/run2.err"
grep -q 'unchanged' "$tmp/run2.err" || fail "second run was not a no-op: $(cat "$tmp/run2.err")"
python3 - "$proj/.claude/settings.json" <<'PY'
import json, sys
deny = json.load(open(sys.argv[1]))["permissions"]["deny"]
assert deny.count("Read(node_modules/**)") == 1
PY
pass "second run is idempotent and does not duplicate deny rules"

printf '%s\n' '{"goal":"Ship a poster","audience":"A gallery, on paper","constraints":"One week, no outside fonts","dependencies":"A printer","milestone":"A second draft"}' >"$tmp/answers2.json"
python3 "$SETUP" --project "$proj" --answers "$tmp/answers2.json" >/dev/null 2>"$tmp/run3.err"
[[ -f "$proj/AGENTS.md.bak" ]] || fail "changed AGENTS.md was not backed up"
grep -q 'Ship a poster' "$proj/AGENTS.md.bak" || fail "backup is not the previous AGENTS.md"
grep -q 'A second draft' "$proj/AGENTS.md" || fail "AGENTS.md did not take the new milestone"
printf '%s\n' '{"goal":"Ship a poster","audience":"A gallery, on paper","constraints":"One week, no outside fonts","dependencies":"A printer","milestone":"A third draft"}' >"$tmp/answers3.json"
set +e
refuse=$(python3 "$SETUP" --project "$proj" --answers "$tmp/answers3.json" 2>&1)
refuse_code=$?
set -e
[[ "$refuse_code" -ne 0 ]] || fail "overwrite with an existing bak succeeded"
grep -q 'refusing to overwrite' <<<"$refuse" || fail "refuse message: $refuse"
grep -q 'A second draft' "$proj/AGENTS.md" || fail "refused run still changed AGENTS.md"
python3 "$SETUP" --project "$proj" --answers "$tmp/answers3.json" --force >/dev/null
grep -q 'A third draft' "$proj/AGENTS.md" || fail "force did not update AGENTS.md"
grep -q 'Ship a poster' "$proj/AGENTS.md.bak" || fail "force clobbered the original backup"
pass "backup once, refuse a second overwrite, allow --force"

dry="$tmp/dry"
mkdir -p "$dry/docs"
printf '# Nested docs\n' >"$dry/docs/AGENTS.md"
python3 "$SETUP" --project "$dry" --answers "$tmp/answers.json" --dry-run >"$tmp/dry.out" 2>"$tmp/dry.err"
[[ ! -e "$dry/AGENTS.md" ]] || fail "dry-run wrote AGENTS.md"
[[ ! -e "$dry/CLAUDE.md" ]] || fail "dry-run wrote CLAUDE.md"
[[ ! -e "$dry/.geminiignore" ]] || fail "dry-run wrote .geminiignore"
[[ ! -e "$dry/docs/CLAUDE.md" ]] || fail "dry-run wrote nested CLAUDE.md"
grep -q 'would write' "$tmp/dry.err" || fail "dry-run did not say what it would write"
grep -q 'nested AGENTS.md docs/AGENTS.md' "$tmp/dry.err" || fail "dry-run missed nested AGENTS.md"
pass "dry-run writes nothing and lists nested AGENTS.md"

python3 "$SETUP" --project "$dry" --check >"$tmp/check.out" 2>"$tmp/check.err"
[[ ! -e "$dry/AGENTS.md" ]] || fail "--check wrote AGENTS.md"
grep -q 'nested AGENTS.md docs/AGENTS.md' "$tmp/check.err" || fail "--check missed nested AGENTS.md"
pass "--check lists nested AGENTS.md and writes nothing"

wide="$tmp/wide"
mkdir -p "$wide"
i=1
while [[ "$i" -le 40 ]]; do
  mkdir "$wide/dir$i"
  i=$((i + 1))
done
set +e
wide_out=$(python3 "$SETUP" --project "$wide" --answers "$tmp/answers.json" 2>&1)
wide_code=$?
set -e
[[ "$wide_code" -ne 0 ]] || fail "overlong AGENTS.md was accepted: $wide_out"
grep -q 'max 50' <<<"$wide_out" || fail "overlong message: $wide_out"
[[ ! -e "$wide/AGENTS.md" ]] || fail "overlong run wrote AGENTS.md"
pass "AGENTS.md over 50 lines fails before writing"

nested="$tmp/nested"
mkdir -p "$nested/docs"
printf '# Nested docs\nkeep me\n' >"$nested/docs/AGENTS.md"
python3 "$SETUP" --project "$nested" --answers "$tmp/answers.json" >/dev/null 2>"$tmp/nested.err"
grep -q 'keep me' "$nested/docs/AGENTS.md" || fail "nested AGENTS.md was changed"
[[ "$(cat "$nested/docs/CLAUDE.md")" == "@AGENTS.md" ]] || fail "nested CLAUDE.md pointer missing"
grep -q 'nested AGENTS.md docs/AGENTS.md' "$tmp/nested.err" || fail "did not list nested AGENTS.md"
python3 "$SETUP" --project "$nested" --answers "$tmp/answers.json" >/dev/null 2>"$tmp/nested2.err"
[[ "$(cat "$nested/docs/CLAUDE.md")" == "@AGENTS.md" ]] || fail "second run changed nested CLAUDE.md"
pass "nested AGENTS.md stays put and gets a CLAUDE.md pointer only if absent"

echo "ALL PASS"
