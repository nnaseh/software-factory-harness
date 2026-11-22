# Factory harness

Local template for an issue-driven software factory and its engineering manager. Nothing here installs itself. Rollout is one repo at a time, by hand, and only with the owner's OK.

## Use

GitHub issues labeled `factory` are the queue. After a hand install, in the target repo:

- `/factory run` drains the queue
- `/factory run <n>` runs one issue
- `/factory <anything>` asks about jobs, sends feedback, or files a feature

The build pipeline is intake, route (`factory/config.json`), spec-writer, builder, gate (`factory/checks.sh`), reviewers (code, plus UX/UI or security when route says so), then the approver. State lives in `factory/jobs/`. Each builder has its own git worktree and branch, and opens a draft pull request that says `Closes #<n>`. A builder is Grok (`~/.grok/bin/grok -p "<task>" --cwd <worktree>`) or Claude Code, where Opus manages and delegates to Sonnet and Haiku with `--agents`.

Explorer, implementer, and reviewer (`manager/roles/`) are the coordination layer. Contracts, adapters, and record templates live under `manager/`. They do not merge and they do not replace the pipeline.

The approver never merges. Every job ends as a ready pull request labeled `factory:needs-human`. The owner merges.

`factory/checks.sh` is the shared gate. It runs `factory/check-patterns.sh` on the diff against the base branch, then this repo's own test, lint, typecheck, and build. `factory/bin/gate` runs it before review and again before the handoff. The Stop hook (`.claude/hooks/stop-verify.sh`) runs the same command from `.harness-verify`. Fill in the project-check section of `factory/checks.sh`. Done means those checks passed.

## Where a rule goes

Put a rule in the first place that can enforce it.

1. Remove the mistake with an API, structure, or refactor. For example, separate folders that a dependency check forbids importing between.
2. Catch it with a deterministic check: a lint rule, a type check, a test, or a gate pattern in `.harness/banned-patterns.tsv`.
3. Verify behavior at runtime: run the feature and save proof. `.harness/feature-map.md` names how a user reaches it, the command to exercise it, and the proof file.
4. Prose rules or skills, only for judgment calls nothing else can catch.

A repeated review correction must become a check, not another line in AGENTS.md or CLAUDE.md. Reviewers tag each finding with an id and append it to `.harness/findings.log`. `factory/promote-lessons.sh` prints `make this a check` when an id has been seen twice. The approver adds a `factory:needs-human` note that proposes a banned-pattern row or a test. It does not edit the rules and it does not merge.

## Guardrails

Repos stay private. There is no force-push, no amending a pushed commit, and no direct push to `main` or `master`. `guards/push-guard.sh` and `.claude/hooks/deny-dangerous.sh` block `git push` unless `HARNESS_ALLOW_PUSH=1`, and that variable is set only after the owner approves the push. They also block `--yolo`, `--always-approve`, `--dangerously-*`, `bypassPermissions`, and reads of `~/.grok/auth.json`, Keychain (`security find-*`), and `.env` files. Logins are subscription logins. No API keys. Back up an installed app before replacing it. Delete nothing without the owner's OK.

## Install

When the owner asks, one target:

`/Users/zmac/Documents/AI_Projects/factory-harness/install.sh /absolute/path/to/repo`

The script refuses a dirty worktree, refuses a public GitHub repo, creates the local branch `factory/baseline`, copies the harness onto it, installs the pre-push hook, and makes one local commit. It does not add a remote and it does not push. Skills in `skills/` are copied into that repo's `.claude/skills`.

Bundled skills in `skills/` come from Lauren Tan's pstack (cursor/plugins).
