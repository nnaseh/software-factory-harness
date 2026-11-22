#!/usr/bin/env bash
# The repo's checks. Exit 0 only when the branch is fit to review.
#
# The gate runs this script from the main checkout with the job's worktree as
# the working directory. It runs before reviewers and again before a job is
# labeled factory:needs-human. Keep it fast, deterministic and non-interactive:
# no watch modes, no prompts, nothing that rewrites files.
#
# The banned-pattern gate always runs. INSTALL.md replaces the project-check
# line below with this project's real commands, e.g.:
#
#   npm ci --prefer-offline
#   npm run lint
#   npm run typecheck
#   npm test -- --run
#   npm run build
set -euo pipefail

script_dir=$(cd -P "$(dirname "$0")" && pwd)
bash "$script_dir/check-patterns.sh"
# Proof files stay on disk. check-proof.sh checks path, existence, and size.
bash "$script_dir/check-proof.sh"

echo "factory/checks.sh has no project checks yet. Add this repo's test, lint, typecheck and build commands." >&2
exit 1
