#!/usr/bin/env bash
# checks.sh runs project checks, then .harness/checks.d or auto-detect, and sends tests to
# pytest only on a real pytest signal. Shim cases: fake cargo/npm/pnpm/yarn/bun log their argv;
# a python3 shim answers `-m pytest` with a small pytest stand-in that, like real pytest, runs
# test_* functions and exits 5 when it collects nothing. Real cases: real cargo and real npm,
# offline, on fixtures with no dependencies; each is skipped with a note when the tool is absent.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d /tmp/factory-harness-detect.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

shims="$tmp/shims"
safe="$tmp/safe"
nopy="$tmp/nopy"
mkdir -p "$shims" "$safe" "$nopy"
for t in cargo npm pnpm yarn bun; do
  cat >"$shims/$t" <<'SH'
#!/bin/bash
echo "$(basename "$0") $*" >>"$SHIM_LOG"
[[ "${SHIM_FAIL:-}" == "$(basename "$0")" ]] && exit 1
exit 0
SH
  chmod +x "$shims/$t"
done
# Pytest stand-in: collects tests/**/test_*.py and *_test.py, runs their test_* functions,
# exits 1 on a failure and 5 when nothing is collected, as real pytest does.
cat >"$shims/fake_pytest.py" <<'PY'
import os, sys, traceback
from pathlib import Path
with open(os.environ["SHIM_LOG"], "a", newline="") as log:  # LF on Windows too
    log.write("python3 -m pytest " + " ".join(sys.argv[1:]) + "\n")
files = sorted(p for p in Path(".").rglob("*.py") if p.name.startswith("test_") or p.name.endswith("_test.py"))
collected = failed = 0
for path in files:
    ns = {"__name__": path.stem, "__file__": str(path)}
    exec(compile(path.read_text(), str(path), "exec"), ns)
    for name, fn in sorted(ns.items()):
        if name.startswith("test_") and callable(fn):
            collected += 1
            try:
                fn()
            except Exception:
                failed += 1
                traceback.print_exc()
if not collected:
    print("no tests ran")
    sys.exit(5)
print(f"{collected - failed} passed, {failed} failed")
sys.exit(1 if failed else 0)
PY
# python3 shim: `-m pytest` goes to the stand-in; everything else to the real interpreter.
# PYTEST_MISSING=1 makes pytest look uninstalled.
real_py=$(command -v python3)
cat >"$shims/python3" <<SH
#!/bin/bash
if [[ "\${1:-} \${2:-}" == "-m pytest" ]]; then
  [[ -n "\${PYTEST_MISSING:-}" ]] && { echo "No module named pytest" >&2; exit 1; }
  [[ "\${3:-}" == "--version" ]] && exit 0
  shift 2
  exec "$real_py" "$shims/fake_pytest.py" "\$@"
fi
exec "$real_py" "\$@"
SH
chmod +x "$shims/python3"
# A PATH with the basics but no cargo/npm/pnpm/yarn/bun. Wrapper scripts, not links or copies:
# Git Bash's ln -s copies, and a copied MSYS .exe cannot find its DLLs outside /usr/bin.
for t in bash python3 git env dirname find cat grep sed head tr wc rm mkdir; do
  printf '#!/bin/bash\nexec "%s" "$@"\n' "$(command -v "$t")" >"$safe/$t"
  chmod +x "$safe/$t"
  [[ "$t" == python3 ]] || cp "$safe/$t" "$nopy/$t"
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
# run_checks [PATH]: runs the fixture's checks.sh from inside the fixture; sets $out and $code.
run_checks() {
  set +e
  out=$(cd "$fx" && PATH="${1:-$shims:$PATH}" SHIM_LOG="$tmp/log" bash factory/checks.sh 2>&1)
  code=$?
  set -e
}
log() { cat "$tmp/log"; }
# Test files built at runtime. PASSING/FAILING are pytest-style; SCRIPT has its own runner.
PASSING=$'import os\ndef test_ok():\n    open(os.environ["SHIM_LOG"], "a", newline="").write("test_ok called\\n")\n'
FAILING=$'def test_bad():\n    assert False\n'
SCRIPT=$'import os, sys\ndef test_s():\n    return True\nif __name__ == "__main__":\n    open(os.environ["SHIM_LOG"], "a", newline="").write("script\\n")\n    sys.exit(0 if test_s() else 1)\n'

fixture
touch "$fx/Cargo.toml"
run_checks
[[ "$code" -eq 0 ]] || fail "cargo fixture exited $code: $out"
want=$'cargo fmt --check\ncargo clippy --all-targets -- -D warnings\ncargo test'
[[ "$(log)" == "$want" ]] || fail "cargo calls were: $(log)"
grep -q '^+ cargo test$' <<<"$out" || fail "cargo command not printed: $out"
pass "Cargo.toml runs fmt, clippy, test in order and prints each"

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

for lock in yarn.lock bun.lockb bun.lock; do
  fixture
  printf '{"scripts":{"test":"x","lint":"y"}}\n' >"$fx/package.json"
  touch "$fx/$lock"
  pm=${lock%%.*}
  run_checks
  [[ "$code" -eq 0 && "$(log)" == "$pm run test"$'\n'"$pm run lint" ]] || fail "$lock: $code $(log) $out"
  run_checks "$safe"
  [[ "$code" -ne 0 ]] && grep -q "'$pm' is not installed" <<<"$out" || fail "$lock: missing $pm not reported: $out"
done
pass "yarn.lock selects yarn, bun.lockb or bun.lock selects bun; a missing one fails loudly"

fixture
printf '{"scripts":{"test":"x"}}\n' >"$fx/package.json"
run_checks
[[ "$(log)" == "npm test" ]] || fail "lint ran without a lint script: $(log)"
pass "undefined lint script is not run"

run_checks "$nopy"
[[ "$code" -ne 0 ]] && grep -q "'python3' is not installed" <<<"$out" || fail "missing python3 not named: $code $out"
pass "missing python3 is named as missing"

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

# Project tests do not switch off the detected stack: both run, project tests first.
fixture
touch "$fx/Cargo.toml"
mkdir -p "$fx/tests"
printf '#!/bin/bash\necho project >>"$SHIM_LOG"\n' >"$fx/tests/foo.sh"
run_checks
[[ "$code" -eq 0 && "$(log)" == "project"$'\n'"$want" ]] || fail "project checks plus cargo: $code $(log)"
grep -q '^+ bash .*tests/foo.sh$' <<<"$out" || fail "project command not printed: $out"
SHIM_FAIL=cargo run_checks
[[ "$code" -ne 0 ]] || fail "failing cargo was hidden by project tests"
pass "project checks and auto-detected cargo both run; a cargo failure still fails"

mkdir -p "$fx/.harness/checks.d"
printf '#!/bin/bash\necho hook >>"$SHIM_LOG"\n' >"$fx/.harness/checks.d/a.sh"
: >"$tmp/log"
run_checks
[[ "$code" -eq 0 && "$(log)" == $'project\nhook' ]] || fail "project checks plus checks.d: $code $(log)"
pass "project checks and checks.d both run"

# Real pytest signals, each with a passing pytest-style test.
signal() { # file content
  fixture
  mkdir -p "$fx/tests"
  printf '%s\n' "$2" >"$fx/$1"
  printf '%s' "$PASSING" >"$fx/tests/test_ok.py"
  run_checks
  [[ "$code" -eq 0 && "$(log)" == $'python3 -m pytest -q\ntest_ok called' ]] || fail "$1 [$2]: $code $(log) $out"
}
signal pytest.ini ''
signal pyproject.toml '[tool.pytest.ini_options]'
signal setup.cfg '[tool:pytest]'
signal tox.ini '[pytest]'
signal conftest.py ''
signal tests/conftest.py ''
pass "pytest.ini, [tool.pytest] pyproject.toml, [tool:pytest] setup.cfg, [pytest] tox.ini and conftest.py each route tests to pytest"

# Native Windows Python writes "\n" as "\r\n" in text mode; this sitecustomize makes any Python do so.
# The stand-ins must still log plain LF lines.
winnl="$tmp/winnl"
mkdir -p "$winnl"
cat >"$winnl/sitecustomize.py" <<'PY'
import builtins
_open = builtins.open
def _crlf_open(file, mode="r", buffering=-1, encoding=None, errors=None, newline=None, *args, **kwargs):
    if newline is None and "b" not in mode and any(c in mode for c in "wax+"):
        newline = "\r\n"
    return _open(file, mode, buffering, encoding, errors, newline, *args, **kwargs)
builtins.open = _crlf_open
PY
PYTHONPATH="$winnl" signal pytest.ini ''
pass "the pytest stand-ins log LF lines under Windows text-mode newlines"

fixture
touch "$fx/pytest.ini"
run_checks
[[ "$code" -ne 0 && "$(log)" == "python3 -m pytest -q" ]] || fail "pytest config with no tests: $code $(log) $out"
pass "pytest that collects nothing exits 5 and fails checks.sh"

# Tool settings alone are not a pytest signal.
fixture
touch "$fx/Cargo.toml"
printf '[tool.black]\nline-length = 100\n' >"$fx/pyproject.toml"
printf '[flake8]\nmax-line-length = 100\n' >"$fx/setup.cfg"
run_checks
[[ "$code" -eq 0 && "$(log)" == "$want" ]] || fail "tool-only pyproject/setup.cfg ran pytest: $code $(log) $out"
pass "a Rust repo with tool-only pyproject.toml and setup.cfg does not get pytest"

fixture
mkdir -p "$fx/tests/unit"
printf '%s' "$PASSING" >"$fx/tests/unit/test_x.py"
run_checks
[[ "$code" -eq 0 && "$(log)" == $'python3 -m pytest -q\ntest_ok called' ]] || fail "nested tests: $code $(log) $out"
pass "nested pytest-style tests/**/test_*.py runs pytest"

# A pytest-style file with no config goes to pytest, never runs as a script that exits 0.
fixture
mkdir -p "$fx/tests"
printf '%s' "$FAILING" >"$fx/tests/test_x.py"
printf '#!/bin/bash\necho sh >>"$SHIM_LOG"\n' >"$fx/tests/a.sh"
run_checks
[[ "$code" -ne 0 && "$(log)" == $'sh\npython3 -m pytest -q' ]] || fail "pytest-style file, no config: $code $(log) $out"
pass "a failing pytest-style tests/test_x.py with no config fails through pytest; tests/*.sh still run"

: >"$tmp/log"
PYTEST_MISSING=1 run_checks
[[ "$code" -eq 1 ]] || fail "missing pytest exited $code: $out"
grep -q "'pytest' is not installed" <<<"$out" || fail "missing pytest message: $out"
grep -qx 'sh' "$tmp/log" && fail "missing pytest is not caught before running checks: $(log)"
fixture
touch "$fx/pytest.ini"
PYTEST_MISSING=1 run_checks
[[ "$code" -eq 1 ]] && grep -q "'pytest' is not installed" <<<"$out" || fail "config only, missing pytest: $code $out"
pass "missing pytest fails with a clear message"

# Script-style tests/*.py (own __main__ runner) keep running as scripts.
fixture
mkdir -p "$fx/tests"
printf '%s' "$SCRIPT" >"$fx/tests/test_s.py"
run_checks
[[ "$code" -eq 0 && "$(log)" == "script" ]] || fail "script-style test: $code $(log) $out"
pass "script-style tests/test_*.py with a __main__ runner runs as a script, not pytest"

# A __main__ runner that calls pytest.main() exits 0 on failures when run as a script: pytest it.
fixture
mkdir -p "$fx/tests"
printf '%s' "$FAILING" $'if __name__ == "__main__":\n    import pytest\n    pytest.main([__file__])\n' >"$fx/tests/test_m.py"
run_checks
[[ "$code" -ne 0 && "$(log)" == "python3 -m pytest -q" ]] || fail "pytest.main runner: $code $(log) $out"
pass "a tests/test_*.py whose __main__ calls pytest.main runs through pytest and its failure fails checks.sh"

# Config plus only top-level tests/*.py leaves the project list empty; bash 3.2 under set -u
# must not abort on that empty array.
fixture
printf '[tool.pytest.ini_options]\n' >"$fx/pyproject.toml"
mkdir -p "$fx/tests"
printf '%s' "$PASSING" >"$fx/tests/test_x.py"
run_checks
[[ "$code" -eq 0 && "$(log)" == $'python3 -m pytest -q\ntest_ok called' ]] || fail "config + only tests/test_x.py: $code $(log) $out"
grep -q 'unbound variable' <<<"$out" && fail "empty project array aborted: $out"
pass "with a pytest config and only tests/*.py, pytest runs once and nothing runs as a script"

fixture
run_checks
[[ "$code" -eq 1 ]] || fail "empty fixture exited $code"
for want_msg in 'tests/\*.sh' 'checks.d' 'Cargo.toml' 'package.json' 'pytest.ini' 'conftest.py'; do
  grep -q "$want_msg" <<<"$out" || fail "message lacks $want_msg: $out"
done
pass "empty tree exits 1 and names what was looked for"

# --- real tools, offline ----------------------------------------------------
# A python3 that ends every output line with \r, as Windows Python does.
crlf="$tmp/crlf"
mkdir -p "$crlf"
cat >"$crlf/python3" <<SH
#!/bin/bash
set -o pipefail
"$real_py" "\$@" | awk '{ printf "%s\r\n", \$0 }'
SH
chmod +x "$crlf/python3"
export npm_config_update_notifier=false npm_config_fund=false npm_config_audit=false
if command -v npm >/dev/null 2>&1 && command -v node >/dev/null 2>&1; then
  fixture
  cat >"$fx/package.json" <<'JSON'
{"name": "fx", "version": "1.0.0", "private": true,
 "scripts": {"test": "node -e \"require('fs').writeFileSync('npm-test-ran', 'yes')\"",
             "lint": "node -e \"require('fs').writeFileSync('npm-lint-ran', 'yes')\""}}
JSON
  run_checks "$PATH"
  [[ "$code" -eq 0 && -f "$fx/npm-test-ran" && -f "$fx/npm-lint-ran" ]] || fail "real npm: $code $out"
  rm -f "$fx/npm-test-ran" "$fx/npm-lint-ran"
  run_checks "$crlf:$PATH"
  [[ "$code" -eq 0 && -f "$fx/npm-test-ran" && -f "$fx/npm-lint-ran" ]] || fail "real npm with CRLF python3 output: $code $out"
  pass "real npm runs the test and lint scripts, also when python3 prints CRLF"
  sed -i.bak 's/writeFileSync(.npm-lint-ran., .yes.)/process.exit(3)/' "$fx/package.json"
  run_checks "$PATH"
  [[ "$code" -ne 0 ]] || fail "a failing real npm lint script was a pass: $out"
  pass "a failing real npm script fails checks.sh"
else
  echo "SKIP: real npm cases (npm or node not installed)"
fi

if command -v cargo >/dev/null 2>&1 && cargo clippy --version >/dev/null 2>&1 && cargo fmt --version >/dev/null 2>&1; then
  fixture
  mkdir -p "$fx/src"
  printf '[package]\nname = "fx"\nversion = "0.1.0"\nedition = "2021"\n\n[dependencies]\n' >"$fx/Cargo.toml"
  printf '[tool.black]\nline-length = 100\n' >"$fx/pyproject.toml"
  printf 'pub fn two() -> u32 {\n    2\n}\n\n#[cfg(test)]\nmod tests {\n    #[test]\n    fn two_is_two() {\n        assert_eq!(super::two(), 2);\n    }\n}\n' >"$fx/src/lib.rs"
  export CARGO_TARGET_DIR="$tmp/target" CARGO_NET_OFFLINE=true
  run_checks "$PATH"
  [[ "$code" -eq 0 ]] || fail "real cargo on a passing crate: $code $out"
  grep -q 'test tests::two_is_two ... ok' <<<"$out" || fail "real cargo test did not run the crate's test: $out"
  grep -q 'pytest' <<<"$out" && fail "tool-only pyproject.toml ran pytest beside real cargo: $out"
  sed -i.bak 's/assert_eq!(super::two(), 2)/assert_eq!(super::two(), 3)/' "$fx/src/lib.rs"
  run_checks "$PATH"
  [[ "$code" -ne 0 ]] || fail "real cargo passed a failing test: $out"
  pass "real cargo fmt, clippy and test run on a crate; pyproject tool settings add no pytest; a failing test fails"
else
  echo "SKIP: real cargo cases (cargo, clippy or rustfmt not installed)"
fi

echo "ALL PASS"
