#!/usr/bin/env bash
# The repo's checks. Exit 0 only when the branch is fit to review.
#
# The gate runs this script from the main checkout with the job's worktree as
# the working directory. It runs before reviewers and again before a job is
# labeled factory:needs-human. Keep it fast, deterministic and non-interactive:
# no watch modes, no prompts, nothing that rewrites files.
#
# The banned-pattern gate always runs. Project checks are tests/*.sh, tests/*.py,
# and tools/verify_*.py tools/test_*.py other than the harness verifiers shipped
# with this tree. A checkout that has none of those prints the placeholder and
# exits 1, which is what a fresh install does until the project adds its checks.
set -euo pipefail

script_dir=$(cd -P "$(dirname "$0")" && pwd)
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
shopt -s nullglob
project=()
for path in "$root"/tests/*.sh "$root"/tests/*.py "$root"/tools/verify_*.py "$root"/tools/test_*.py; do
  rel="${path#"$root"/}"
  case "$rel" in
    tools/verify_harness.py|tools/verify_manager.py|tools/test_verify_manager.py) continue ;;
  esac
  project+=("$path")
done
if [[ ${#project[@]} -eq 0 ]]; then
  echo "factory/checks.sh has no project checks yet. Add this repo's test, lint, typecheck and build commands." >&2
  exit 1
fi
for path in "$root"/tools/verify_harness.py "$root"/tools/verify_manager.py "$root"/tools/test_verify_manager.py; do
  [[ -f "$path" ]] && project+=("$path")
done

cd "$root"
for path in "${project[@]}"; do
  case "$path" in
    *.py) python3 "$path" ;;
    *.sh) bash "$path" ;;
  esac
done

# Local eval cases, when the tree has any. A failing case fails this script.
eval_cases=("$root"/factory/evals/cases/*.json)
if [[ ${#eval_cases[@]} -gt 0 ]]; then
  bash "$root/factory/evals/run-evals.sh" --root "$root"
fi
