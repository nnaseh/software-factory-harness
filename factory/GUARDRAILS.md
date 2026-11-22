# Guardrails

These rules apply to every factory job.

- The approver never merges. `factory/bin/job merge` refuses. Every finished job is a draft pull request labeled `factory:needs-human` on the issue and the PR. The owner merges. `factory/bin/job` does not mark a draft ready.
- Repos stay private.
- No force-push, no amending a commit that has already been pushed, and no direct push to `main` or `master`.
- `guards/push-guard.sh` is the pre-push hook. It blocks a push unless `HARNESS_ALLOW_PUSH=1`. Set that only after the owner approves that push. The guard never pushes by itself.
- Subscription logins only. No API keys. No `--yolo`, `--always-approve`, `--dangerously-*`, or `bypassPermissions`.
- Never read `~/.grok/auth.json`, Keychain, `.env` files, or tokens.
- A builder is Grok (`~/.grok/bin/grok -p "<task>" --cwd <worktree>`) or Claude Code (Opus manages and delegates to Sonnet and Haiku with `--agents`). Each builder uses its own git worktree.
- Done means tested. The gate runs `factory/checks.sh` before reviewers and again before the job is labeled `factory:needs-human`. That script runs `factory/check-patterns.sh` on the diff, then the repo's own checks. The Stop hook runs that same script. When `replication_gate` is true, the gate runs `checks.sh` a second time on a clean checkout of the job commit. A result that does not reproduce is not handed off.
- `factory/replay.sh` writes a proposal under `.harness/replay/` and does not merge.
- `factory/bin/job flow` walks issue, plan, implement, verify, and draft. Verify runs `factory/bin/gate`. The draft stays a draft labeled `factory:needs-human`.
- `factory/bin/swarm` dispatches tasks to the grok and claude workers in `factory/config.json`. Opus is the manager role, Sonnet implements, and Haiku reviews. Each task has its own git worktree. Logs are files. Plan approval and merge approval are separate human steps. Without that approval the step does not run. The swarm does not merge. It reads `exploration` through `factory/swarm-health.sh`.
- Back up an installed app before replacing it. Delete nothing without the owner's OK.
