# Local eval cases

Each file in `cases/` is one JSON object described by `schema.json`: `id`, `description`, `command`, and `expect` (`exit_code`, `stdout_contains`).

`run-evals.sh` runs those commands from the repo root. The first word must be `bash`, `python3`, `rg`, or `test`. A path argument must stay inside the repo. The runner rejects a command that uses a shell operator, a URL, or a network client. It does not open a network connection of its own.

`bash factory/evals/run-evals.sh --count` prints `eval_cases`, `eval_pass`, and `eval_fail` and does not write a file. With no case files it prints zeros. `factory/metrics.sh` reads that mode. `factory/checks.sh` runs the runner after the project checks when `factory/evals/cases/*.json` exists, and a failing case fails the check.

The runner in this repo loads each case file, runs its command, and compares the exit code and stdout with `expect`.
