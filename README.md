# Factory harness

Local template whose operating system is the bundled skill tree in `skills/`. `skills/factory-mode` leads that tree. The issue loop, the manager roles, and the guardrails plug onto it. Nothing here installs itself. Rollout is one repo at a time, by hand, and only with the owner's OK.

## Base

Start with `skills/factory-mode/SKILL.md` and `skills/factory-mode/worker.md`. Match the task to a playbook in `skills/factory-mode/playbooks/`. Read each `skills/principle-*` skill you apply. Use `skills/correct` when the same correction repeats. Use `skills/create-verification-skill` when a change needs a runtime proof.

`skills/` is the only copy of the skill tree. `.claude/skills/<name>` is a symlink to `../../skills/<name>`, so Claude Code and Grok discover that same tree. Codex discovers the four manager skills through `.agents/skills/<name>`, also symlinks into `skills/`. `install.sh` copies this one tree into the target and keeps those relative links. It does not write a second copy.

## Where a rule goes

Put a rule in the first place that can enforce it. This is the order `skills/factory-mode` and `skills/correct` already use.

1. Remove the mistake with an API, structure, or refactor. For example, separate folders that a dependency check forbids importing between.
2. Catch it with a deterministic check: a lint rule, a type check, a test, or a gate pattern in `.harness/banned-patterns.tsv`.
3. Verify behavior at runtime: run the feature and save proof. `.harness/feature-map.md` names how a user reaches it, the command to exercise it, and the proof file. `skills/create-verification-skill` turns that row into a project-local check.
4. Prose rules or skills, only for judgment calls nothing else can catch.

A repeated review correction must become a check, not another line in AGENTS.md or CLAUDE.md. Reviewers tag each finding with an id and append it to `.harness/findings.log`. `factory/promote-lessons.sh` prints `make this a check` when an id has been seen twice. The approver adds a `factory:needs-human` note that proposes a banned-pattern row or a test. It does not edit the rules and it does not merge.

## Issue loop

GitHub issues labeled `factory` are the queue. The plug-in is `skills/factory` (discovered at `.claude/skills/factory`). It runs factory-mode playbooks through `factory/bin/job`, `factory/bin/route`, `factory/bin/gate`, `factory/config.json`, a job worktree, and a draft pull request. After a hand install, in the target repo:

- `/factory run` drains the queue
- `/factory run <n>` runs one issue
- `/factory <anything>` asks about jobs, sends feedback, or files a feature

The build pipeline is intake, route (`factory/config.json`), spec-writer, builder, gate (`factory/checks.sh`), reviewers (code, plus UX/UI or security when route says so), then the approver. Each agent reads `skills/factory-mode/worker.md` and the playbook that matches its job. State lives in `factory/jobs/`. Each builder has its own git worktree and branch, and opens a draft pull request that says `Closes #<n>`. A builder is Grok (`~/.grok/bin/grok -p "<task>" --cwd <worktree>`) or Claude Code, where Opus manages and delegates to Sonnet and Haiku with `--agents`.

The approver never merges. Every job ends as a draft pull request labeled `factory:needs-human`. The owner merges. `factory/bin/job flow` is the same loop as issue, plan, implement, verify, and draft. `factory/bin/swarm` runs the grok and claude workers in `factory/config.json` (Opus manages, Sonnet implements, Haiku reviews), one git worktree per task, and stops for a human plan approval and again for a human merge approval. Neither step merges.

`factory/checks.sh` is the shared gate. It runs `factory/check-patterns.sh` on the diff against the base branch, then this repo's own test, lint, typecheck, and build. `factory/bin/gate` runs it before review and again before the handoff. The Stop hook (`.claude/hooks/stop-verify.sh`) runs the same command from `.harness-verify`. Fill in the project-check section of `factory/checks.sh`. Done means those checks passed.

## Manager

Explorer, implementer, and reviewer (`manager/roles/`) are the coordination layer. They inherit `skills/factory-mode/worker.md` and delegate to the matching playbook. Contracts, adapters, and record templates live under `manager/`. They do not merge and they do not replace the issue loop.

## Guardrails

Repos stay private. There is no force-push, no amending a pushed commit, and no direct push to `main` or `master`. Merges that land on `main` or `master` are merge commits (`git merge --no-ff`). `guards/push-guard.sh` and `.claude/hooks/deny-dangerous.sh` block `git push` unless `HARNESS_ALLOW_PUSH=1`, and that variable is set only after the owner approves the push. They also block `--yolo`, `--always-approve`, `--dangerously-*`, `bypassPermissions`, and reads of `~/.grok/auth.json`, Keychain (`security find-*`), and `.env` files. Logins are subscription logins. No API keys. Back up an installed app before replacing it. Delete nothing without the owner's OK.

## Swarm health

`factory/swarm-health.sh` reads `factory/jobs/` and `.harness/findings.log` and prints five rules. Each line has a value and `ok` or `warn`: entropy, error propagation, hypothesis diversity, selection pressure, and replication. Thresholds are the `swarm_health` object in `factory/config.json`. The script does not write.

`exploration` in that config is a number from 0 to 1. Arena and swarm take N parallel attempts and require `factory/swarm-health.sh --require-hypotheses N` distinct hypotheses. 0 keeps one hypothesis. 1 requires a different hypothesis on every attempt.

When `replication_gate` is true (the default), `factory/bin/gate` runs `factory/checks.sh` again on a clean checkout of the job commit before handoff. A pass that does not come back the same way is `GATE: FAIL` and is not handed off.

`factory/replay.sh` is manual, or a routine can start it. It writes `.harness/replay/<date>.md` from that day's job logs and findings, then runs `factory/promote-lessons.sh`. The file is a `factory:needs-human` proposal. It does not merge.

`.harness/packs.json` groups `skills/` into domain packs. A pack names skills, checks, and feature-map entries. `factory/bin/pick-skill` prefers the active pack.

## Install

When the owner asks, one target:

`/Users/zmac/Documents/AI_Projects/factory-harness/install.sh /absolute/path/to/repo`

The script refuses a dirty worktree, refuses a public GitHub repo, creates the local branch `factory/baseline`, copies the harness onto it, installs the pre-push hook, and makes one local commit. It does not add a remote and it does not push. It backs up an existing harness, including `skills/`, before replacing it.

Bundled skills in `skills/` come from Lauren Tan's pstack (cursor/plugins).
Swarm health ideas inspired by ArkenOS Optimus-1.2 (Iacon Autonomics).
Issue, plan, implement, verify, and draft pull request flow adapted from Addy Osmani's Factory, https://github.com/addyosmani/factory, MIT license.
Per-task worktrees and separate plan and merge approvals adapted from Ultraswarm, https://github.com/fubak/ultraswarm, MIT license.
