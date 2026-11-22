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

`factory/checks.sh` is the shared gate. `factory/bin/gate` runs it before review and again before the handoff. The Stop hook (`.claude/hooks/stop-verify.sh`) runs the same command from `.harness-verify`. Fill in `factory/checks.sh` with this repo's test, lint, typecheck, and build. Done means those checks passed.

## Guardrails

Repos stay private. There is no force-push, no amending a pushed commit, and no direct push to `main` or `master`. `guards/push-guard.sh` and `.claude/hooks/deny-dangerous.sh` block `git push` unless `HARNESS_ALLOW_PUSH=1`, and that variable is set only after the owner approves the push. They also block `--yolo`, `--always-approve`, `--dangerously-*`, `bypassPermissions`, and reads of `~/.grok/auth.json`, Keychain (`security find-*`), and `.env` files. Logins are subscription logins. No API keys. Back up an installed app before replacing it. Delete nothing without the owner's OK.

## Install

When the owner asks, one target:

`/Users/zmac/Documents/AI_Projects/factory-harness/install.sh /absolute/path/to/repo`

The script refuses a dirty worktree, refuses a public GitHub repo, creates the local branch `factory/baseline`, copies the harness onto it, installs the pre-push hook, and makes one local commit. It does not add a remote and it does not push.
