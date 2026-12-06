# Factory harness

Local template for a factory loop on one private repo at a time. Nothing here installs itself.

```
issue (label: factory)
   |
   v
factory/bin/job  --->  plan approved by a person
   |
   v
factory/bin/swarm  --->  one git worktree per worker (grok, claude, optional agy in plan mode)
   |
   v
factory/bin/gate  --->  factory/checks.sh, then the same checks on a clean checkout
   |
   v
independent verifier  --->  review  --->  person merges
```

## How a job flows

An issue labeled `factory` enters the queue. A person approves the plan before any worktree exists. [factory/bin/job](factory/bin/job) and [factory/bin/swarm](factory/bin/swarm) then give grok and claude one worktree each. [factory/bin/gate](factory/bin/gate) runs `factory/checks.sh` and, when replication is on, runs it again on a clean checkout. A pass is handed on only when that replay matches. A later approval records a draft pull request labeled `factory:needs-human`. The owner merges. `job merge` refuses.

## Quick start

`skills/` is the only copy of the skill tree. `.agents/skills/<name>` is the tool-neutral link into it. `.claude/skills/<name>` points through `.agents/skills`. Install into a target the owner names. The script refuses a dirty worktree or a public GitHub repo, backs up an existing harness, creates the local branch `factory/baseline`, copies this tree, installs the pre-push hook, and makes one local commit. It does not add a remote and it does not push.

`/path/to/factory-harness/install.sh /absolute/path/to/repo`

Install asks five questions and writes the token workflow below, unless you pass `--skip-token-setup` or there is no terminal and no answers file. [factory/checks.sh](factory/checks.sh) checks the tree it is called from (the job's worktree), not its own checkout. It runs project checks (`tests/*.sh`, `tests/*.py`, verifier scripts under `tools/`; pytest-style `tests/*.py` go through pytest), and then also `.harness/checks.d/*.sh` in sorted order or, when there are none, every auto-detected stack (Cargo.toml, package.json, pytest). Pytest runs only on a real pytest signal (pytest.ini, a pytest section in pyproject.toml, setup.cfg or tox.ini, conftest.py, or pytest-style test files), and a detected tool that is not installed fails the run. When nothing applies it exits 1 and says how to add checks. First job: label a GitHub issue `factory`, then in the target run `/factory run` (the queue) or `/factory run <n>` (one issue). See [skills/factory/SKILL.md](skills/factory/SKILL.md).

To design a staged workspace, use [skills/workspace-architect](skills/workspace-architect/SKILL.md). To check that `AGENTS.md` and `CONTEXT.md` links resolve, run `bash factory/check-walk.sh /path/to/workspace`.

## Commands

| Command | Does |
| --- | --- |
| `install.sh /absolute/path/to/repo` | Copy this harness onto `factory/baseline`. No push. |
| `/factory run` | Drain issues labeled `factory`. |
| `/factory run <n>` | Run one issue. |
| `factory/bin/job flow` | Issue, plan, implement, verify, draft. |
| `factory/bin/swarm` | Grok and Claude, one worktree per task. |
| `factory/bin/gate` | `checks.sh`, then a clean replay. |
| `factory/bin/pick-skill` | Factory-mode plus one specialist skill. The step's role wins over title keywords. |
| `factory/bin/slice-context` | One issue's findings and feature-map slice. |
| `factory/bin/token-setup` | Write `AGENTS.md`, pointer files, ignore rules, and `CODE_MAP.md`. |
| `python3 scripts/map_repo.py --check` | Exit 1 when `CODE_MAP.md` is stale. |
| `factory/bin/rtk-wrap` | Optional output filter. The command runs unchanged when `rtk` is absent. |
| `factory/metrics.sh` | Commit counts, plus token counts when a job log reports them. |

## Token workflow

`factory/bin/token-setup --project DIR` asks five questions, one at a time: the goal, who it is for and what platform or medium, the constraints, what it depends on outside the project, and the first milestone. It writes one context file, `AGENTS.md` (at most 50 lines). `CLAUDE.md` and `GEMINI.md` are a single line that points at it. An existing file is backed up once.

`scripts/map_repo.py` writes `CODE_MAP.md`: each source file, then its symbols and a one-line doc, plus headings from Markdown. Check that file before searching or reading a file whole. `--check` exits 1 when the map is stale.

Ignore paths come from one list, `factory/templates/ignore-paths.txt`. Setup copies it to `.harness/ignore-paths.txt` for the map, and renders each tool's own ignore or deny file from that list. This repo also skips `skills/` in the map so the skill tree does not dominate it.

`factory/bin/rtk-wrap` runs a command as given. When `rtk` is already on `PATH`, worker and gate output goes through `rtk run`. The harness does not install or initialize it.

`factory/metrics.sh` prints commit, merge, and revert counts. When a job log under `factory/jobs/` contains integer input and output token fields, it prints those. Otherwise it prints `tokens: unavailable (not reported by CLI)`. It does not estimate.

## Guardrails

- Repos stay private. No force-push, no amending a pushed commit, and no direct push to `main` or `master`.
- Merges that land on `main` or `master` are merge commits (`git merge --no-ff`).
- [guards/push-guard.sh](guards/push-guard.sh) blocks `git push` unless `HARNESS_ALLOW_PUSH=1`, and only after the owner approves that push. Give it as the prefix on that one push command (`HARNESS_ALLOW_PUSH=1 git push origin <branch>`). The Bash hook ignores an exported or earlier-set value, and a push to `main` or `master`, a force push, or a delete stays blocked even with it.
- The Bash hook [.claude/hooks/deny-dangerous.sh](.claude/hooks/deny-dangerous.sh) blocks `--yolo`, `--always-approve`, `--dangerously-*`, `bypassPermissions`, and shell commands that read credentials or `.env` files. For the Read tool, `Read(**/.env)` and `Read(**/.env.*)` are in the `permissions.deny` list of [.claude/settings.json](.claude/settings.json).
- Logins are subscription logins. `factory/bin/swarm` drops credential variables from each worker's environment: every `HARNESS_*` name, names ending in `_KEY`, `_KEY_ID`, `_APIKEY`, `_PAT`, `_TOKEN`, `_SECRET`, `_PASSWORD`, `_PASSWD`, `_CREDENTIAL(S)` or `_HEADERS`, names containing `AUTH` (except `GIT_AUTHOR_*`, `GIT_COMMITTER_*` and `SSH_AUTH_SOCK`), and names starting `AWS_`, `OPENROUTER_`, `OPENAI_`, `GEMINI_`, `XAI_`, `AZURE_OPENAI_`, `ANTHROPIC_BEDROCK_`, `ANTHROPIC_VERTEX_`, `ANTHROPIC_FOUNDRY_` or `CLAUDE_CODE_USE_`. That includes `CLAUDE_CODE_OAUTH_TOKEN` and `ANTHROPIC_API_KEY`, so each CLI uses its own subscription login. No token is read or logged: only the names are matched and dropped. Log each CLI in on its own before a swarm run; a CLI that only had an env token has no login in the worker. Longer form: [factory/GUARDRAILS.md](factory/GUARDRAILS.md).

## Job states

```
intake -> spec -> build -> gate -> review -> approve -> needs-human -> merged
   |        |        ^       |        |
   |        |        +-------+--------+   (retry rounds)
   +--> needs-info / rejected
```

This is `job advance`. The top row is intake, spec, build, gate, review. The unlabeled intake arrow is ACCEPT, after route records agents. Approve only escalates to needs-human. Terminals are merged and rejected. needs-human waits for a person. The queue can mark a job merged from any unfinished stage once the pull request is MERGED. `merging` is leftover: nothing enters it, and advance sends it to needs-human. `job flow` is the other machine: issue, plan, implement, verify, draft.

## Skills

The skills under `skills/` are our own. Run `factory/bin/pick-skill` to choose one.

## Licence notices

See [NOTICE](NOTICE).
