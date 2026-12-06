#!/usr/bin/env bash
# The repo's checks. Exit 0 only when the branch is fit to review.
#
# The tree under check is the caller's: the git toplevel of the working
# directory, or the working directory itself outside git. The gate runs this
# script from the main checkout with the job's worktree as the working
# directory, so the branch's own tests run, judged by the main checkout's
# copy of this script and its pattern rules. It runs before reviewers and again
# before a job is labeled factory:needs-human. Keep it fast, deterministic and
# non-interactive: no watch modes, no prompts, nothing that rewrites files.
#
# The banned-pattern gate always runs. Then, in this order, each that applies runs:
#   1. Project checks: tests/*.sh, tests/*.py, tools/verify_*.py, tools/test_*.py
#      other than the harness verifiers. Those verifiers run after them: the
#      checked tree's own copy when it carries one (it is a harness checkout),
#      else the copy shipped beside this script, if any.
#   2. .harness/checks.d/*.sh, each run with bash in sorted order from the tree
#      root. When present, this replaces auto-detect.
#   3. Otherwise auto-detect from the tree root, every match runs: Cargo.toml
#      (fmt, clippy, test) and package.json (its test and lint scripts, via
#      pnpm, yarn or bun when their lockfile exists, else npm).
#   Pytest runs once, after project checks, when the tree shows a real pytest
#   signal: pytest.ini, [tool.pytest...] in pyproject.toml, [tool:pytest] in
#   setup.cfg, [pytest] in tox.ini, conftest.py at the root or in tests/, or a
#   pytest-style tests/**/test_*.py or *_test.py (test functions or an import of
#   pytest, and no __main__ or unittest.main runner). With a pytest config every
#   tests/*.py goes to pytest; without one only pytest-style files do, and the
#   rest run as scripts.
#   Nothing applies: print what was looked for and exit 1.
# Each command is printed before it runs. A detected tool that is not installed
# fails the run. The harness verifiers only run with project checks: they
# inspect a harness source tree, which an installed project does not carry.
# Local eval cases run in every case.
set -euo pipefail

# Finds its own folder without an external dirname, so a bare PATH still reaches the missing-tool messages.
case "$0" in */*) script_dir=${0%/*} ;; *\\*) script_dir=${0%\\*} ;; *) script_dir=. ;; esac
script_dir=$(cd -P "${script_dir:-/}" && pwd)
harness_root=$(cd -P "$script_dir/.." && pwd)
# The checked tree: the caller's git toplevel, else the caller's folder.
top=$(git rev-parse --show-toplevel 2>/dev/null) || top=.
top=${top%$'\r'}
root=$(cd -P "${top:-.}" && pwd)

bash "$script_dir/check-patterns.sh"
# Proof files stay on disk. check-proof.sh checks path, existence, and size.
bash "$script_dir/check-proof.sh" --root "$root"

# A project test that calls this script again on the same tree must not start another full run.
# A different tree, such as a fixture copy, is its own run.
if [[ "${HARNESS_CHECKS_RUNNING:-}" == "1" && "${HARNESS_CHECKS_ROOT:-}" == "$root" ]]; then
  exit 0
fi
export HARNESS_CHECKS_RUNNING=1
export HARNESS_CHECKS_ROOT="$root"

cd "$root"
# Warn only: with git core.symlinks=false links are text files; it prints the command that makes them real.
# Skipped quietly without portable.py: an optional warning, and gate/job fail loudly on their own when it is missing.
if [[ -f "$script_dir/bin/portable.py" ]] && command -v python3 >/dev/null 2>&1; then
  python3 "$script_dir/bin/portable.py" check --root "$root" || echo "factory/checks.sh: the link warning above is a warning only; checks continue." >&2
fi
# Print the command, then run it; a missing tool fails the whole run.
ran=0
run() {
  local why="$1"
  shift
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "factory/checks.sh: $why found but '$1' is not installed" >&2
    exit 1
  fi
  echo "+ $*"
  "$@"
  ran=1
}
need_python() {
  if ! command -v python3 >/dev/null 2>&1; then
    echo "factory/checks.sh: $1 found but 'python3' is not installed" >&2
    exit 1
  fi
}
need_pytest() {
  need_python "$1"
  if ! python3 -m pytest --version >/dev/null 2>&1; then
    echo "factory/checks.sh: $1 found but 'pytest' is not installed for python3" >&2
    exit 1
  fi
}
# A pytest-style file imports pytest (whatever its runner: pytest.main() exits 0 unless its result is
# passed to sys.exit), or defines test functions with no runner: as a plain script it would exit 0.
is_pytest_file() {
  grep -qE '^[[:space:]]*(import pytest|from pytest |.*pytest\.main)' "$1" && return 0
  grep -qE '^[[:space:]]*(def test_|async def test_|class Test)' "$1" \
    && ! grep -qE '__name__[[:space:]]*==|unittest\.main' "$1"
}
pytest_config=0
[[ -f pytest.ini || -f conftest.py || -f tests/conftest.py ]] && pytest_config=1
grep -qs '^\[tool\.pytest' pyproject.toml && pytest_config=1
grep -qs '^\[tool:pytest\]' setup.cfg && pytest_config=1
grep -qs '^\[pytest\]' tox.ini && pytest_config=1
want_pytest=$pytest_config
if [[ "$want_pytest" -eq 0 && -d tests ]]; then
  while IFS= read -r path; do
    is_pytest_file "$path" && { want_pytest=1; break; }
  done < <(find tests -type f \( -name 'test_*.py' -o -name '*_test.py' \) 2>/dev/null)
fi

shopt -s nullglob
project=()
for path in "$root"/tests/*.sh "$root"/tests/*.py "$root"/tools/verify_*.py "$root"/tools/test_*.py; do
  rel="${path#"$root"/}"
  case "$rel" in
    tools/verify_harness.py|tools/verify_manager.py|tools/test_verify_manager.py) continue ;;
    tests/*.py) [[ "$pytest_config" -eq 1 ]] || is_pytest_file "$path" && continue ;;
  esac
  project+=("$path")
done
if [[ ${#project[@]} -gt 0 ]]; then
  [[ "$want_pytest" -eq 1 ]] && need_pytest "pytest config or pytest-style tests"
  # The checked tree's own verifiers when it carries them; else the ones shipped beside this script.
  for name in verify_harness.py verify_manager.py test_verify_manager.py; do
    if [[ -f "$root/tools/$name" ]]; then
      project+=("$root/tools/$name")
    elif [[ -f "$harness_root/tools/$name" ]]; then
      project+=("$harness_root/tools/$name")
    fi
  done
  for path in "${project[@]}"; do
    rel="${path#"$root"/}"
    case "$path" in
      *.py) run "$rel" python3 "$path" ;;
      *.sh) run "$rel" bash "$path" ;;
    esac
  done
fi
if [[ "$want_pytest" -eq 1 ]]; then
  need_pytest "pytest config or pytest-style tests"
  run pytest python3 -m pytest -q
fi

hooks=("$root"/.harness/checks.d/*.sh)
if [[ ${#hooks[@]} -gt 0 ]]; then
  for path in "${hooks[@]}"; do
    echo "+ bash ${path#"$root"/}"
    bash "$path"
  done
  ran=1
else
  if [[ -f Cargo.toml ]]; then
    run Cargo.toml cargo fmt --check
    run Cargo.toml cargo clippy --all-targets -- -D warnings
    run Cargo.toml cargo test
  fi
  if [[ -f package.json ]]; then
    need_python package.json
    scripts=$(python3 -c 'import json; s = json.load(open("package.json")).get("scripts") or {}; print(" ".join(k for k in ("test", "lint") if k in s))')
    scripts=${scripts//$'\r'/}
    if [[ -f pnpm-lock.yaml ]]; then pm=pnpm
    elif [[ -f yarn.lock ]]; then pm=yarn
    elif [[ -f bun.lockb || -f bun.lock ]]; then pm=bun
    else pm=npm
    fi
    for name in $scripts; do
      case "$pm:$name" in
        pnpm:test) run package.json pnpm test ;;
        pnpm:lint) run package.json pnpm run lint ;;
        npm:test) run package.json npm test ;;
        npm:lint) run package.json npm run lint --if-present ;;
        # `bun test` is bun's own runner, not the script; `run` works for yarn and bun alike.
        *) run package.json "$pm" run "$name" ;;
      esac
    done
  fi
fi
if [[ "$ran" -eq 0 ]]; then
  cat >&2 <<'MSG'
factory/checks.sh found nothing to run. It looked for:
  - project checks: tests/*.sh, tests/*.py, tools/verify_*.py, tools/test_*.py
  - .harness/checks.d/*.sh
  - Cargo.toml
  - package.json with a "test" or "lint" script
  - pytest: pytest.ini, [tool.pytest] in pyproject.toml, [tool:pytest] in setup.cfg,
    [pytest] in tox.ini, conftest.py, or a pytest-style tests/**/test_*.py
Add a script under .harness/checks.d/ (one command per file) or a tests/*.sh file.
MSG
  exit 1
fi

# Local eval cases of the checked tree, when it has any. A failing case fails this script.
# The runner is the one beside this script, so a branch cannot change how it is judged.
eval_cases=("$root"/factory/evals/cases/*.json)
if [[ ${#eval_cases[@]} -gt 0 ]]; then
  runner="$script_dir/evals/run-evals.sh"
  [[ -f "$runner" ]] || runner="$root/factory/evals/run-evals.sh"
  bash "$runner" --root "$root"
fi
