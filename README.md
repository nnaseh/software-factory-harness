# Factory harness

Local template for running product work through a factory loop. The operating system is the skill tree in `skills/`, led by [factory-mode](skills/factory-mode/SKILL.md). Nothing here installs itself. Rollout is one private repo at a time, by hand, and only with the owner's OK.

Diagram: [Harness architecture](docs/architecture.html).

## Quick start

`skills/` is the only copy of the skill tree. `.claude/skills` and `.agents/skills` are symlinks into it. Install into a target the owner names. The script refuses a dirty worktree or a public GitHub repo, backs up an existing harness (including `skills/`), creates the local branch `factory/baseline`, copies this tree, installs the pre-push hook, and makes one local commit. It does not add a remote and it does not push.

`/Users/zmac/Documents/AI_Projects/factory-harness/install.sh /absolute/path/to/repo`

Fill in the project-check section of [factory/checks.sh](factory/checks.sh). The copy in this repo exits 1 until those commands are real. First job: label a GitHub issue `factory`, then in the target run `/factory run` (the queue) or `/factory run <n>` (one issue). `/factory <anything>` asks about jobs, sends feedback, or files a feature. See [skills/factory/SKILL.md](skills/factory/SKILL.md).

## Flow

An issue labeled `factory` is the queue. A person approves the plan before any worktree exists. [factory/bin/job](factory/bin/job) and [factory/bin/swarm](factory/bin/swarm) then give each task its own git worktree. Swarm starts Grok (`grok -p` with `--cwd`) and Claude (`claude -p` with `--agents`). Opus manages, Sonnet implements, Haiku reviews. [factory/bin/gate](factory/bin/gate) runs `factory/checks.sh` and, when `replication_gate` is on, runs it again on a clean checkout of that commit. A pass that does not reproduce is not handed off. The result is a draft pull request labeled `factory:needs-human`. The owner merges. The approver, `job merge`, and `swarm merge` do not.

The manager roles in [manager/CORE.md](manager/CORE.md) (explorer, implementer, reviewer) coordinate that loop. They do not replace it. Workers load factory-mode plus the one skill [factory/bin/pick-skill](factory/bin/pick-skill) prints, and they read findings through [factory/bin/slice-context](factory/bin/slice-context). Rule order, lesson promotion, and the feature map are in that same core doc.

[factory/swarm-health.sh](factory/swarm-health.sh) scores a run and does not write. `exploration` in [factory/config.json](factory/config.json) sets how many distinct hypotheses a parallel run must cover. [factory/replay.sh](factory/replay.sh) writes a `factory:needs-human` proposal and runs [factory/promote-lessons.sh](factory/promote-lessons.sh). Packs live in `.harness/packs.json`.

## Commands

| Command | Does |
| --- | --- |
| `install.sh /absolute/path/to/repo` | Copy this harness onto `factory/baseline`. No push. |
| `/factory run` | Drain issues labeled `factory`. |
| `/factory run <n>` | Run one issue. |
| `factory/bin/job flow` | Issue, plan, implement, verify, draft. |
| `factory/bin/swarm` | Grok and Claude, one worktree per task. |
| `factory/bin/gate` | `checks.sh`, then replication on a clean checkout. |
| `factory/bin/pick-skill` | Factory-mode plus one specialist skill. |
| `factory/bin/slice-context` | One issue's findings and feature-map slice. |

## Guardrails

- Repos stay private. No force-push, no amending a pushed commit, and no direct push to `main` or `master`.
- Merges that land on `main` or `master` are merge commits (`git merge --no-ff`).
- [guards/push-guard.sh](guards/push-guard.sh) and [.claude/hooks/deny-dangerous.sh](.claude/hooks/deny-dangerous.sh) block `git push` unless `HARNESS_ALLOW_PUSH=1`, and only after the owner approves that push.
- They also block `--yolo`, `--always-approve`, `--dangerously-*`, `bypassPermissions`, and reads of `~/.grok/auth.json`, Keychain (`security find-*`), and `.env` files.
- Logins are subscription logins. No API keys. Delete nothing without the owner's OK.
- Longer form: [factory/GUARDRAILS.md](factory/GUARDRAILS.md). The Stop hook [.claude/hooks/stop-verify.sh](.claude/hooks/stop-verify.sh) runs the same `factory/checks.sh` as the gate. It does not rerun replication.

## Credits

Bundled skills in `skills/` come from Lauren Tan's pstack (cursor/plugins).
Swarm health ideas inspired by ArkenOS Optimus-1.2 (Iacon Autonomics).
Issue, plan, implement, verify, and draft pull request flow adapted from Addy Osmani's Factory, https://github.com/addyosmani/factory, MIT license.
Per-task worktrees and separate plan and merge approvals adapted from Ultraswarm, https://github.com/fubak/ultraswarm, MIT license.
