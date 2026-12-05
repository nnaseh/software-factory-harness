#!/usr/bin/env bash
# The repo's checks. Exit 0 only when the branch is fit to review.
#
# The gate runs this script from the main checkout with the job's worktree as
# the working directory. It runs before reviewers and again before a job is
# labeled factory:needs-human. Keep it fast, deterministic and non-interactive:
# no watch modes, no prompts, nothing that rewrites files.
#
# The banned-pattern gate always runs. After it, the first of these that applies
# decides what runs:
#   1. Project checks: tests/*.sh, tests/*.py, tools/verify_*.py, tools/test_*.py
#      other than the harness verifiers shipped with this tree. Those verifiers
#      run after them. When pyproject.toml, pytest.ini or setup.cfg is present,
#      tests/*.py run once through `python3 -m pytest -q` instead of as scripts.
#   2. .harness/checks.d/*.sh, each run with bash in sorted order from the repo
#      root. This replaces auto-detect.
#   3. Auto-detect from the repo root, every match runs: Cargo.toml (fmt, clippy,
#      test), package.json (its test and lint scripts, via pnpm when
#      pnpm-lock.yaml exists, else npm), and pytest when pyproject.toml,
#      pytest.ini, setup.cfg or a tests dir with test_*.py is present.
#   4. Nothing applies: print what was looked for and exit 1.
# A detected tool that is not installed fails the run. The shipped harness
# verifiers only run in case 1: they inspect the harness source tree, which an
# installed project does not carry. Local eval cases run in every case.
set -euo pipefail

# Finds its own folder without an external dirname, so a bare PATH still reaches the missing-tool messages.
case "$0" in */*) script_dir=${0%/*} ;; *\\*) script_dir=${0%\\*} ;; *) script_dir=. ;; esac
script_dir=$(cd -P "${script_dir:-/}" && pwd)
bash "$script_dir/check-patterns.sh"
# Proof files stay on disk. check-proof.sh checks path, existence, and size.
bash "$script_dir/check-proof.sh"

# A project test that calls this same script again must not start another full run.
# A different checkout, such as a fixture copy, is its own run.
if [[ "${HARNESS_CHECKS_RUNNING:-}" == "1" && "${HARNESS_CHECKS_ROOT:-}" == "$script_dir" ]]; then
  exit 0
fi
export HARNESS_CHECKS_RUNNING=1
export HARNESS_CHECKS_ROOT="$script_dir"

root=$(cd -P "$script_dir/.." && pwd)
cd "$root"
# Warn only: with git core.symlinks=false links are text files; it prints the command that makes them real.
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
need_pytest() {
  if ! python3 -m pytest --version >/dev/null 2>&1; then
    echo "factory/checks.sh: $1 found but 'pytest' is not installed for python3" >&2
    exit 1
  fi
}
# With a pytest marker, tests/*.py are pytest files: run as scripts they define functions and exit 0.
pytest_marker=0
[[ -f pyproject.toml || -f pytest.ini || -f setup.cfg ]] && pytest_marker=1
shopt -s nullglob
project=()
pytest_tests=0
for path in "$root"/tests/*.sh "$root"/tests/*.py "$root"/tools/verify_*.py "$root"/tools/test_*.py; do
  rel="${path#"$root"/}"
  case "$rel" in
    tools/verify_harness.py|tools/verify_manager.py|tools/test_verify_manager.py) continue ;;
    tests/*.py) [[ "$pytest_marker" -eq 1 ]] && { pytest_tests=1; continue; } ;;
  esac
  project+=("$path")
done
if [[ ${#project[@]} -gt 0 || "$pytest_tests" -eq 1 ]]; then
  [[ "$pytest_tests" -eq 1 ]] && need_pytest "pytest config with tests/*.py"
  for path in "$root"/tools/verify_harness.py "$root"/tools/verify_manager.py "$root"/tools/test_verify_manager.py; do
    [[ -f "$path" ]] && project+=("$path")
  done
  for path in ${project[@]+"${project[@]}"}; do
    case "$path" in
      *.py) python3 "$path" ;;
      *.sh) bash "$path" ;;
    esac
  done
  [[ "$pytest_tests" -eq 1 ]] && run pytest python3 -m pytest -q
else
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
      scripts=$(python3 -c 'import json; s = json.load(open("package.json")).get("scripts") or {}; print(" ".join(k for k in ("test", "lint") if k in s))')
      if [[ -f pnpm-lock.yaml ]]; then pm=pnpm; else pm=npm; fi
      for name in $scripts; do
        case "$pm:$name" in
          pnpm:test) run package.json pnpm test ;;
          pnpm:lint) run package.json pnpm run lint ;;
          npm:test) run package.json npm test ;;
          npm:lint) run package.json npm run lint --if-present ;;
        esac
      done
    fi
    if [[ "$pytest_marker" -eq 1 || -n "$(find tests -name 'test_*.py' -print -quit 2>/dev/null)" ]]; then
      need_pytest "pytest config or tests"
      run pytest python3 -m pytest -q
    fi
  fi
  if [[ "$ran" -eq 0 ]]; then
    cat >&2 <<'MSG'
factory/checks.sh found nothing to run. It looked for, in order:
  - project checks: tests/*.sh, tests/*.py, tools/verify_*.py, tools/test_*.py
  - .harness/checks.d/*.sh
  - Cargo.toml
  - package.json with a "test" or "lint" script
  - pyproject.toml, pytest.ini, setup.cfg, or tests/**/test_*.py
Add a script under .harness/checks.d/ (one command per file) or a tests/*.sh file.
MSG
    exit 1
  fi
fi

# Local eval cases, when the tree has any. A failing case fails this script.
eval_cases=("$root"/factory/evals/cases/*.json)
if [[ ${#eval_cases[@]} -gt 0 ]]; then
  bash "$root/factory/evals/run-evals.sh" --root "$root"
fi
