#!/usr/bin/env bash
# Pattern exceptions: inline marker and .harness/pattern-allow.tsv. Fixtures live under /tmp.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
CHECK="$HARNESS/factory/check-patterns.sh"
DEBT="$HARNESS/factory/list-pattern-debt.sh"
tmp=$(mktemp -d /tmp/factory-harness-allow.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# Built at runtime so this file never matches the banned patterns itself.
USE="setTime""out(f, 10);"
MARK="harness-allow"":"
TAB=$'\t'

# make_repo NAME PATH CONTENT: base commit, then a job branch that adds PATH.
make_repo() {
  local r="$tmp/$1"
  mkdir -p "$r/$(dirname "$2")"
  git -C "$r" init -b main >/dev/null
  git -C "$r" config core.autocrlf false
  git -C "$r" config user.email fixture@example.com
  git -C "$r" config user.name fixture
  printf 'x\n' >"$r/base.txt"
  git -C "$r" add base.txt
  git -C "$r" commit -m base >/dev/null
  git -C "$r" checkout -q -b job
  printf '%s\n' "$3" >"$r/$2"
  git -C "$r" add "$2"
  git -C "$r" commit -m change >/dev/null
  echo "$r"
}

# run_check REPO [ALLOWFILE]: sets out and code.
run_check() {
  set +e
  out=$(cd "$1" && HARNESS_PATTERN_ALLOW="${2:-$tmp/none.tsv}" bash "$CHECK" 2>&1)
  code=$?
  set -e
}
# run_debt REPO [ALLOWFILE]: sets dout (matches counted in dcount).
run_debt() {
  set +e
  dout=$(cd "$1" && HARNESS_PATTERN_ALLOW="${2:-$tmp/none.tsv}" bash "$DEBT" 2>&1)
  set -e
  dcount=$(grep -c '^pattern-debt: [^ ]*:[0-9]' <<<"$dout" || true)
}

# 1. Banned use fails.
r=$(make_repo c1 a.js "$USE")
run_check "$r"
[[ "$code" -eq 1 ]] || fail "case 1 exited $code: $out"
grep -q 'banned-pattern: a.js:1:' <<<"$out" || fail "case 1 output: $out"
run_debt "$r"
[[ "$dcount" -eq 1 ]] || fail "case 1 debt count $dcount: $dout"
pass "banned use fails; debt list shows it"

# 2. Same-line marker with a reason passes.
r=$(make_repo c2 a.js "$USE // $MARK debounce for typing")
run_check "$r"
[[ "$code" -eq 0 && -z "$out" ]] || fail "case 2 exited $code: $out"
run_debt "$r"
[[ "$dcount" -eq 0 ]] || fail "case 2 debt count $dcount: $dout"
pass "same-line marker with a reason passes; not debt"

# 3. Previous-line marker exempts only the next line.
r=$(make_repo c3 a.js "// $MARK debounce for typing
$USE
x = 1;
$USE")
run_check "$r"
[[ "$code" -eq 1 ]] || fail "case 3 exited $code: $out"
grep -q 'a.js:4:' <<<"$out" || fail "case 3 missed the unmarked line: $out"
! grep -q 'a.js:2:' <<<"$out" || fail "case 3 flagged the marked line: $out"
err=$(cd "$r" && HARNESS_PATTERN_ALLOW="$tmp/none.tsv" bash "$CHECK" 2>&1 >/dev/null || true)
[[ -z "$err" ]] || fail "case 3 wrote to stderr: $err"
pass "previous-line marker exempts one line; later use still fails; no stderr"

# 4. Marker without a reason fails and says why (plain, whitespace, and comment terminators).
n=0
for tail in "" "   " "*/" " -->"; do
  n=$((n + 1))
  r=$(make_repo "c4$n" a.js "$USE /* $MARK$tail")
  run_check "$r"
  [[ "$code" -eq 1 ]] || fail "case 4 [$tail] exited $code: $out"
  grep -q 'needs a reason' <<<"$out" || fail "case 4 [$tail] gave no reason hint: $out"
done
pass "marker without a reason fails with a reason hint"

# 5. Allowlist row exempts a matching path only; matches by regex text or by message.
rx='(time\.sleep|asyncio\.sleep|Thread\.sleep|setTimeout|setInterval)[[:space:]]*\('
msg='Do not use a sleep or a timer as a timing workaround. Wait on the condition that is actually ready, or add a deterministic check.'
printf '# comment\n\n%s\tsrc/*.js\tdebounce\n' "$rx" >"$tmp/by-regex.tsv"
printf '%s\tsrc/*.js\tdebounce\n' "$msg" >"$tmp/by-msg.tsv"
r=$(make_repo c5 src/a.js "$USE")
r2=$(make_repo c5b lib/a.py "$USE")
for f in by-regex by-msg; do
  run_check "$r" "$tmp/$f.tsv"
  [[ "$code" -eq 0 && -z "$out" ]] || fail "case 5 $f exited $code: $out"
  run_debt "$r" "$tmp/$f.tsv"
  [[ "$dcount" -eq 0 ]] || fail "case 5 $f debt count $dcount: $dout"
  run_check "$r2" "$tmp/$f.tsv"
  [[ "$code" -eq 1 ]] || fail "case 5 $f let an unmatched path through: $out"
  run_debt "$r2" "$tmp/$f.tsv"
  [[ "$dcount" -eq 1 ]] || fail "case 5 $f debt count for unmatched path $dcount: $dout"
done
pass "allowlist row exempts matching path only (regex or message); debt list agrees"

# 6. Allowlist row with an empty reason is an error naming the row.
printf '%s\tsrc/*.js\t\n' "$msg" >"$tmp/empty.tsv"
run_check "$r" "$tmp/empty.tsv"
[[ "$code" -eq 1 ]] || fail "case 6 exited $code: $out"
grep -q 'allow row 1.*no reason' <<<"$out" || fail "case 6 message: $out"
printf '%s\tsrc/*.js\t   \n' "$msg" >"$tmp/blank.tsv"
run_check "$r" "$tmp/blank.tsv"
[[ "$code" -eq 1 ]] || fail "case 6 blank reason exited $code: $out"
pass "empty allowlist reason fails with a clear message"

# 7. With no override, the allowlist is read from .harness/pattern-allow.tsv beside the script.
h="$tmp/harness-copy"
mkdir -p "$h/factory" "$h/.harness"
cp "$CHECK" "$h/factory/check-patterns.sh"
cp "$HARNESS/.harness/banned-patterns.tsv" "$h/.harness/banned-patterns.tsv"
printf '%s\tsrc/*.js\tdebounce\n' "$msg" >"$h/.harness/pattern-allow.tsv"
set +e
out=$(cd "$r" && env -u HARNESS_PATTERN_ALLOW bash "$h/factory/check-patterns.sh" 2>&1); code=$?
set -e
[[ "$code" -eq 0 && -z "$out" ]] || fail "case 7 default allowlist exited $code: $out"
set +e
out=$(cd "$r2" && env -u HARNESS_PATTERN_ALLOW bash "$h/factory/check-patterns.sh" 2>&1); code=$?
set -e
[[ "$code" -eq 1 ]] || fail "case 7 default allowlist let an unmatched path through: $out"
pass "default .harness/pattern-allow.tsv is read when no override is set"

# 8. The marker counts only as a comment: not inside a string, an identifier or a URL.
n=0
for line in "$USE x = \"a # $MARK debounce\";" "$USE x = my$MARK debounce;" "$USE // see http://h/x#$MARK debounce"; do
  n=$((n + 1))
  r=$(make_repo "c8$n" a.js "$line")
  run_check "$r"
  [[ "$code" -eq 1 ]] || fail "case 8 [$line] was honoured: $out"
  grep -q 'must be a comment' <<<"$out" || fail "case 8 [$line] gave no comment hint: $out"
done
pass "a marker inside a string, identifier or URL is not honoured"

# 9. The reason must be words, not the banned code or the code after a closed comment.
n=0
for line in "/* $MARK */ $USE" "$USE // $MARK —" "$USE // $MARK $USE"; do
  n=$((n + 1))
  r=$(make_repo "c9$n" a.js "$line")
  run_check "$r"
  [[ "$code" -eq 1 ]] || fail "case 9 [$line] was honoured: $out"
done
grep -q 'reason is the banned code' <<<"$out" || fail "case 9 gave no banned-code hint: $out"
pass "an empty reason, punctuation, or the banned code as the reason is not honoured"

# 10. A marker covers one pattern: a line matching two still fails, on the same line or the next.
TODO="TO""DO hack"
r=$(make_repo c10 a.js "$USE /* $TODO */ // $MARK debounce for typing")
run_check "$r"
[[ "$code" -eq 1 ]] || fail "case 10 same line exited $code: $out"
[[ "$(grep -c 'covers one banned pattern' <<<"$out")" -eq 2 ]] || fail "case 10 same line: $out"
r=$(make_repo c10b a.js "// $MARK debounce for typing
$USE /* $TODO */")
run_check "$r"
[[ "$code" -eq 1 ]] && grep -q 'a.js:2:.*covers one banned pattern' <<<"$out" || fail "case 10 next line: $code $out"
pass "a marker does not exempt a second banned pattern on the same or the next line"

# 11. Comment styles that hold: # with an apostrophe in the reason, <!-- -->, and the
# form tests/test_portable.sh uses.
SLEEP="time.sl""eep(1)"
r=$(make_repo c11 a.py "    $SLEEP  # $MARK fixture hold time, the test asserts the second locker waited for it
x = 1  # it's fine
$USE  # $MARK it's a debounce
<!-- $MARK debounce for typing --> $USE")
run_check "$r"
[[ "$code" -eq 0 && -z "$out" ]] || fail "case 11 exited $code: $out"
pass "comment markers with #, <!-- --> and an apostrophe in the reason are honoured"

# 12. An escaped quote cannot balance the count and smuggle a marker out of a string; an odd
# apostrophe before the marker stays rejected and the note says to use the line before,
# which works for such lines.
n=0
for line in "$USE s = \"a\\\" # $MARK debounce\";" "$USE s = \"it's\" # $MARK debounce"; do
  n=$((n + 1))
  r=$(make_repo "c12$n" a.py "$line")
  run_check "$r"
  [[ "$code" -eq 1 ]] || fail "case 12 [$line] was honoured: $out"
  grep -q 'comment-only line before it' <<<"$out" || fail "case 12 [$line] gave no move hint: $out"
done
r=$(make_repo c12p a.py "# $MARK debounce for typing
$USE s = \"a\\\" # x\"")
run_check "$r"
[[ "$code" -eq 0 && -z "$out" ]] || fail "case 12 previous-line marker exited $code: $out"
pass "an escaped quote does not forge a comment; odd quotes point to the previous-line marker, which works"

echo "ALL PASS"
