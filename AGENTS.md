# Factory harness

Read `skills/factory-mode/SKILL.md` and `skills/factory-mode/worker.md` before other instructions in this repo. Match the work to one playbook in `skills/factory-mode/playbooks/`. Run `factory/bin/pick-skill` and read only that one other skill. The issue loop, the manager roles, and the guardrails sit on that base.

## Where a rule goes

1. Remove the mistake with an API, structure, or refactor.
2. Catch it with a deterministic check: lint, types, a test, or `.harness/banned-patterns.tsv`. `factory/checks.sh` runs `factory/check-patterns.sh` and is the shared gate. `.claude/hooks/stop-verify.sh` runs that same command.
3. Verify behavior at runtime and record the proof. `.harness/feature-map.md` names the user path, the command, and the proof file. `skills/create-verification-skill` makes that check durable.
4. Prose in this file last. When the same correction repeats, use `skills/correct` and `factory/promote-lessons.sh`. A repeated finding becomes a check.

## Issue loop

`skills/factory` is the plug-in for GitHub issues labeled `factory`. It routes through `factory/bin/job`, `factory/bin/route`, `factory/bin/gate`, and `factory/config.json`. Agents read `skills/factory-mode/worker.md` and the playbook for their step. The approver never merges. The owner merges a pull request labeled `factory:needs-human`.

## Manager

`manager/roles/explorer.md`, `manager/roles/implementer.md`, and `manager/roles/reviewer.md` coordinate work. They do not merge and they do not replace the issue loop. `manager/HARNESS.md` holds the shared permission rules.

## Guardrails

No force-push. No direct push to `main` or `master`. A merge onto `main` or `master` uses `git merge --no-ff`. `guards/push-guard.sh` blocks `git push` unless `HARNESS_ALLOW_PUSH=1` is already set for a push the owner approved. Do not pass `--yolo`, `--always-approve`, `--dangerously-*`, or `bypassPermissions`. Do not read `~/.grok/auth.json`, Keychain (`security find-*`), or `.env` files. `install.sh` is manual, one private repo at a time, and it does not push.

## Read first when resuming

`skills/factory-mode/SKILL.md`, `skills/factory-mode/worker.md`, `README.md`, `factory/GUARDRAILS.md`, `manager/CORE.md`.
