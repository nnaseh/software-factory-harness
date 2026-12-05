#!/usr/bin/env bash
# checks.sh falls back to .harness/checks.d, then to auto-detect, when a repo has
# no project checks, and routes tests/*.py through pytest when a pytest marker exists.
# Fake cargo/npm/pnpm/python3 shims log their argv; no real cargo, npm or pytest runs.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d /tmp/factory-harness-detect.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

shims="$tmp/shims"
safe="$tmp/safe"
mkdir -p "$shims" "$safe"
for t in cargo npm pnpm; do
  cat >"$shims/$t" <<'SH'
#!/bin/bash
echo "$(basename "$0") $*" >>"$SHIM_LOG"
[[ "${SHIM_FAIL:-}" == "$(basename "$0")" ]] && exit 1
exit 0
SH
  chmod +x "$shims/$t"
done
# python3 shim: logs `-m pytest` runs and never starts real pytest; everything else
# goes to the real interpreter. PYTEST_MISSING=1 makes pytest look uninstalled.
real_py=$(command -v python3)
cat >"$shims/python3" <<SH
#!/bin/bash
if [[ "\${1:-} \${2:-}" == "-m pytest" ]]; then
  [[ -n "\${PYTEST_MISSING:-}" ]] && { echo "No module named pytest" >&2; exit 1; }
  [[ "\${3:-}" == "--version" ]] && exit 0
  echo "python3 \$*" >>"\$SHIM_LOG"
  exit 0
fi
exec "$real_py" "\$@"
SH
chmod +x "$shims/python3"
# A PATH with the basics but no cargo/npm/pnpm. Wrapper scripts, not links or copies:
# Git Bash's ln -s copies, and a copied MSYS .exe cannot find its DLLs outside /usr/bin.
for t in bash python3 git env dirname find cat grep sed head tr wc rm mkdir; do
  printf '#!/bin/bash\nexec "%s" "$@"\n' "$(command -v "$t")" >"$safe/$t"
  chmod +x "$safe/$t"
done

n=0
# fixture: a fresh tree with stubbed pattern/proof gates; sets $fx.
fixture() {
  n=$((n + 1))
  fx="$tmp/fx$n"
  mkdir -p "$fx/factory"
  cp "$HARNESS/factory/checks.sh" "$fx/factory/checks.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$fx/factory/check-patterns.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$fx/factory/check-proof.sh"
  : >"$tmp/log"
}
# run_checks [PATH]: sets $out and $code.
run_checks() {
  set +e
  out=$(PATH="${1:-$shims:$PATH}" SHIM_LOG="$tmp/log" bash "$fx/factory/checks.sh" 2>&1)
  code=$?
  set -e
}
log() { cat "$tmp/log"; }

fixture
touch "$fx/Cargo.toml"
run_checks
[[ "$code" -eq 0 ]] || fail "cargo fixture exited $code: $out"
want=$'cargo fmt --check\ncargo clippy --all-targets -- -D warnings\ncargo test'
[[ "$(log)" == "$want" ]] || fail "cargo calls were: $(log)"
pass "Cargo.toml runs fmt, clippy, test in order"

SHIM_FAIL=cargo run_checks
[[ "$code" -ne 0 ]] || fail "failing cargo was a pass"
pass "a failing cargo fails checks.sh"

run_checks "$safe"
[[ "$code" -ne 0 ]] || fail "missing cargo was a pass"
grep -q "'cargo' is not installed" <<<"$out" || fail "message does not name cargo: $out"
pass "missing cargo fails loudly"

fixture
printf '{"scripts":{"test":"x","lint":"y"}}\n' >"$fx/package.json"
run_checks
[[ "$code" -eq 0 ]] || fail "npm fixture exited $code: $out"
[[ "$(log)" == $'npm test\nnpm run lint --if-present' ]] || fail "npm calls were: $(log)"
pass "package.json without lockfile uses npm"

touch "$fx/pnpm-lock.yaml"
: >"$tmp/log"
run_checks
[[ "$(log)" == $'pnpm test\npnpm run lint' ]] || fail "pnpm calls were: $(log)"
pass "pnpm-lock.yaml selects pnpm"

run_checks "$safe"
[[ "$code" -ne 0 ]] && grep -q "'pnpm' is not installed" <<<"$out" || fail "missing pnpm not reported: $out"
pass "missing pnpm fails loudly"

fixture
printf '{"scripts":{"test":"x"}}\n' >"$fx/package.json"
run_checks
[[ "$(log)" == "npm test" ]] || fail "lint ran without a lint script: $(log)"
pass "undefined lint script is not run"

fixture
printf '{"scripts":{"build":"x"}}\n' >"$fx/package.json"
run_checks
[[ "$code" -eq 1 ]] || fail "scriptless package.json exited $code"
grep -q 'found nothing to run' <<<"$out" || fail "nothing-found message missing: $out"
[[ ! -s "$tmp/log" ]] || fail "tool ran: $(log)"
pass "package.json with no test/lint script contributes nothing"

fixture
touch "$fx/Cargo.toml"
mkdir -p "$fx/.harness/checks.d"
for f in b a; do
  printf '#!/bin/bash\necho %s >>"$SHIM_LOG"\n' "$f" >"$fx/.harness/checks.d/$f.sh"
done
run_checks
[[ "$code" -eq 0 ]] || fail "checks.d exited $code: $out"
[[ "$(log)" == $'a\nb' ]] || fail "checks.d order or cargo skip wrong: $(log)"
printf '#!/bin/bash\nexit 3\n' >"$fx/.harness/checks.d/c.sh"
run_checks
[[ "$code" -ne 0 ]] || fail "failing checks.d script was a pass"
pass "checks.d runs sorted, replaces auto-detect, and a failure fails"

fixture
touch "$fx/Cargo.toml"
mkdir -p "$fx/tests"
printf '#!/bin/bash\necho project >>"$SHIM_LOG"\n' >"$fx/tests/foo.sh"
run_checks
[[ "$code" -eq 0 && "$(log)" == "project" ]] || fail "project check did not win: $code $(log)"
pass "project checks win over auto-detect"

for marker in pyproject.toml pytest.ini setup.cfg; do
  fixture
  touch "$fx/$marker"
  run_checks
  [[ "$code" -eq 0 && "$(log)" == "python3 -m pytest -q" ]] || fail "$marker: $code $(log) $out"
done
pass "pyproject.toml, pytest.ini and setup.cfg each run pytest"

fixture
mkdir -p "$fx/tests/unit"
printf 'def test_x():\n    pass\n' >"$fx/tests/unit/test_x.py"
run_checks
[[ "$code" -eq 0 && "$(log)" == "python3 -m pytest -q" ]] || fail "nested tests: $code $(log) $out"
pass "nested tests/**/test_*.py runs pytest"

# A pytest-style file run as a plain script only defines functions and exits 0.
fixture
touch "$fx/pyproject.toml"
mkdir -p "$fx/tests"
printf 'import os\nopen(os.environ["SHIM_LOG"], "a").write("script\\n")\ndef test_x():\n    assert False\n' >"$fx/tests/test_x.py"
printf '#!/bin/bash\necho sh >>"$SHIM_LOG"\n' >"$fx/tests/a.sh"
run_checks
[[ "$code" -eq 0 && "$(log)" == $'sh\npython3 -m pytest -q' ]] || fail "marker + tests/test_x.py: $code $(log) $out"
pass "with a pytest marker, tests/*.py go through pytest once, not as scripts; tests/*.sh still run"

: >"$tmp/log"
PYTEST_MISSING=1 run_checks
[[ "$code" -eq 1 ]] || fail "missing pytest exited $code: $out"
grep -q "'pytest' is not installed" <<<"$out" || fail "missing pytest message: $out"
grep -qx 'sh' "$tmp/log" && fail "missing pytest is not caught before running checks: $(log)"
fixture
touch "$fx/pytest.ini"
PYTEST_MISSING=1 run_checks
[[ "$code" -eq 1 ]] && grep -q "'pytest' is not installed" <<<"$out" || fail "auto-detect missing pytest: $code $out"
pass "missing pytest fails with a clear message"

# Marker plus only top-level tests/*.py leaves the project list empty; bash 3.2 under set -u
# must not abort on that empty array.
fixture
touch "$fx/pyproject.toml"
mkdir -p "$fx/tests"
printf 'import os\nopen(os.environ["SHIM_LOG"], "a").write("script\\n")\ndef test_x():\n    assert False\n' >"$fx/tests/test_x.py"
run_checks
[[ "$code" -eq 0 ]] || fail "marker + only tests/test_x.py exited $code: $out"
[[ "$(log)" == "python3 -m pytest -q" ]] || fail "marker + only tests/test_x.py calls were: $(log)"
grep -q 'unbound variable' <<<"$out" && fail "empty project array aborted: $out"
pass "with a pytest marker and only tests/*.py, pytest runs once and nothing runs as a script"

fixture
run_checks
[[ "$code" -eq 1 ]] || fail "empty fixture exited $code"
for want in 'tests/\*.sh' 'checks.d' 'Cargo.toml' 'package.json' 'pytest.ini'; do
  grep -q "$want" <<<"$out" || fail "message lacks $want: $out"
done
pass "empty tree exits 1 and names what was looked for"

echo "ALL PASS"
