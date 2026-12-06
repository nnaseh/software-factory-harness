# Project instructions

Read `skills/factory-mode/SKILL.md` and `skills/factory-mode/worker.md` first. If `skills/` is not in this repo, read the same files at `.claude/skills/factory-mode/`. Match the task to a playbook in `skills/factory-mode/playbooks/`. Run `factory/bin/pick-skill` and read only that skill.

## Where a rule goes

1. Remove the mistake with an API, structure, or refactor.
2. Catch it with a deterministic check: lint, types, a test, or `.harness/banned-patterns.tsv`. The shared gate is `factory/checks.sh`.
3. Verify behavior at runtime. `.harness/feature-map.md` names how a user reaches the feature, the command that exercises it, and the proof file. `skills/runtime-proof` turns that row into a durable check.
4. Prose in this file last. Use `skills/repeated-mistakes` when the same correction repeats.

## Issue loop

GitHub issues labeled `factory` run through `skills/factory`. The scripts are `factory/bin/job`, `factory/bin/route`, and `factory/bin/gate`, with routing in `factory/config.json`. The approver never merges. The owner merges a pull request labeled `factory:needs-human`.

## Manager

Explorer, implementer, and reviewer coordinate the work from `manager/roles/`. They read `skills/factory-mode/worker.md` and the playbook the role names. They do not merge and they do not replace the issue loop.

## Guardrails

No force-push. No direct push to `main` or `master`. Merges use `git merge --no-ff`. Push only for a push the owner approved, with `HARNESS_ALLOW_PUSH=1` as the prefix on that one push command (`HARNESS_ALLOW_PUSH=1 git push origin <branch>`); an exported value does not count. Do not pass `--yolo`, `--always-approve`, `--dangerously-*`, or `bypassPermissions`. Do not read `~/.grok/auth.json`, Keychain, or `.env` files.

Preserve every instruction that was already in this file. Add project facts under the sections above.
