# Factory harness

Local template for a factory loop on one private repo at a time. Nothing here installs itself.

![Harness architecture](docs/img/architecture.svg)

[Open the interactive architecture diagram](docs/architecture.html).

## How a job flows

![How a job flows](docs/img/job-flow.svg)

[Open the interactive job-flow diagram](docs/job-flow.html).

An issue labeled `factory` enters the queue. A person approves the plan before any worktree exists. [factory/bin/job](factory/bin/job) and [factory/bin/swarm](factory/bin/swarm) then give grok and claude one worktree each. [factory/bin/gate](factory/bin/gate) runs `factory/checks.sh` and, when replication is on, runs it again on a clean checkout. A pass is handed on only when that replay matches. A later approval records a draft pull request labeled `factory:needs-human`. The owner merges. `job merge` refuses.

## Quick start

`skills/` is the only copy of the skill tree. `.claude/skills` and `.agents/skills` are symlinks into it. Install into a target the owner names. The script refuses a dirty worktree or a public GitHub repo, backs up an existing harness, creates the local branch `factory/baseline`, copies this tree, installs the pre-push hook, and makes one local commit. It does not add a remote and it does not push.

`/Users/zmac/Documents/AI_Projects/factory-harness/install.sh /absolute/path/to/repo`

Fill in the project-check section of [factory/checks.sh](factory/checks.sh). The copy in this repo exits 1 until those commands are real. First job: label a GitHub issue `factory`, then in the target run `/factory run` (the queue) or `/factory run <n>` (one issue). See [skills/factory/SKILL.md](skills/factory/SKILL.md).

## Commands

| Command | Does |
| --- | --- |
| `install.sh /absolute/path/to/repo` | Copy this harness onto `factory/baseline`. No push. |
| `/factory run` | Drain issues labeled `factory`. |
| `/factory run <n>` | Run one issue. |
| `factory/bin/job flow` | Issue, plan, implement, verify, draft. |
| `factory/bin/swarm` | Grok and Claude, one worktree per task. |
| `factory/bin/gate` | `checks.sh`, then a clean replay. |
| `factory/bin/pick-skill` | Factory-mode plus one specialist skill. |
| `factory/bin/slice-context` | One issue's findings and feature-map slice. |

## Guardrails

- Repos stay private. No force-push, no amending a pushed commit, and no direct push to `main` or `master`.
- Merges that land on `main` or `master` are merge commits (`git merge --no-ff`).
- [guards/push-guard.sh](guards/push-guard.sh) blocks `git push` unless `HARNESS_ALLOW_PUSH=1`, and only after the owner approves that push.
- The same guards block `--yolo`, `--always-approve`, `--dangerously-*`, `bypassPermissions`, and reads of credentials or `.env` files.
- Logins are subscription logins. Longer form: [factory/GUARDRAILS.md](factory/GUARDRAILS.md).

## Job states

![Job states](docs/img/job-states.svg)

[Open the interactive job-state diagram](docs/job-states.html).

This is `job advance`. The top row is intake, spec, build, gate, review. The unlabeled intake arrow is ACCEPT, after route records agents. Approve only escalates to needs-human. Terminals are merged and rejected. needs-human waits for a person. The queue can mark a job merged from any unfinished stage once the pull request is MERGED. `merging` is leftover: nothing enters it, and advance sends it to needs-human. `job flow` is the other machine: issue, plan, implement, verify, draft.

## Skills

64 skills live under `skills/`, counted as `SKILL.md` files one level down. Sources: [skills/CREDITS.md](skills/CREDITS.md).

## Credits

Bundled skills in `skills/` come from Lauren Tan's pstack (cursor/plugins).
Swarm health ideas inspired by ArkenOS Optimus-1.2 (Iacon Autonomics).
Issue, plan, implement, verify, and draft pull request flow adapted from Addy Osmani's Factory, https://github.com/addyosmani/factory, MIT license.
Per-task worktrees and separate plan and merge approvals adapted from Ultraswarm, https://github.com/fubak/ultraswarm, MIT license.
