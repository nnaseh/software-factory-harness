# Guardrails

These rules apply to every factory job.

- The approver never merges. `factory/bin/job merge` refuses. Every finished job is a draft pull request labeled `factory:needs-human` on the issue and the PR. The owner merges. `factory/bin/job` does not mark a draft ready.
- Repos stay private.
- No force-push, no amending a commit that has already been pushed, and no direct push to `main` or `master`.
- `guards/push-guard.sh` is the pre-push hook. It blocks a push unless `HARNESS_ALLOW_PUSH=1`. Give it only as the prefix on that one push command (`HARNESS_ALLOW_PUSH=1 git push origin <branch>`), and only after the owner approves that push. An exported or earlier-set value, or one set for another command in a chained line, does not allow a push. A push to `main` or `master`, a force push, and a delete stay blocked even with it. The guard never pushes by itself.
- Subscription logins only. No API keys. `factory/bin/swarm` `child_env` drops every `HARNESS_*` name and every name `CREDENTIAL_NAME` matches from each worker's environment: names ending in `_KEY`, `_KEY_ID`, `_APIKEY`, `_PAT`, `_TOKEN`, `_SECRET`, `_PASSWORD`, `_PASSWD`, `_CREDENTIAL(S)` or `_HEADERS`; names containing `AUTH` (except `GIT_AUTHOR_*`, `GIT_COMMITTER_*` and `SSH_AUTH_SOCK`); and names starting `AWS_`, `OPENROUTER_`, `OPENAI_`, `GEMINI_`, `XAI_`, `AZURE_OPENAI_`, `ANTHROPIC_BEDROCK_`, `ANTHROPIC_VERTEX_`, `ANTHROPIC_FOUNDRY_` or `CLAUDE_CODE_USE_`. That includes `CLAUDE_CODE_OAUTH_TOKEN` and `ANTHROPIC_API_KEY`, on purpose, so each CLI uses its own subscription login. No token is read or logged: only the names are matched and dropped; values are never read, printed or written. Each CLI must already be logged in on its own; one that only had an env token has no login in the worker.
- No `--yolo`, `--always-approve`, `--dangerously-*`, or `bypassPermissions`.
- Never read `~/.grok/auth.json`, Keychain (`security find-*`), `.env` files, or tokens.
- A builder is Grok (`~/.grok/bin/grok -p "<task>" --cwd <worktree>`) or Claude Code (Opus manages and delegates to Sonnet and Haiku with `--agents`). Each builder uses its own git worktree.
- Done means tested. The gate runs `factory/checks.sh` before reviewers and again before the job is labeled `factory:needs-human`. That script checks the tree it is run in (the job's worktree, not the main checkout it ships in): it runs `factory/check-patterns.sh` on the diff, then the project tests, then `.harness/checks.d` or the auto-detected stacks (Cargo.toml, package.json), and pytest when the tree shows a real pytest signal. A missing base branch fails the pattern check instead of skipping it. An inline `harness-allow: <reason>` exception counts only as a comment, needs a reason in words, and covers one banned pattern. The Stop hook runs that same script. When `replication_gate` is true, the gate runs `checks.sh` a second time on a clean checkout of the job commit. A result that does not reproduce is not handed off.
- `factory/replay.sh` writes a proposal under `.harness/replay/` and does not merge.
- `factory/bin/job flow` walks issue, plan, implement, verify, and draft. Verify runs `factory/bin/gate`. The draft stays a draft labeled `factory:needs-human`.
- `factory/bin/swarm` dispatches tasks to the grok and claude workers in `factory/config.json`. Opus is the manager role, Sonnet implements, and Haiku reviews. Each task has its own git worktree. Logs are files. Plan approval and merge approval are separate human steps. Without that approval the step does not run. The swarm does not merge. It reads `exploration` through `factory/swarm-health.sh`.
- Back up an installed app before replacing it. Delete nothing without the owner's OK.
- A merge onto `main` or `master` uses `git merge --no-ff`.
- `install.sh` is manual, one private repo at a time, and it does not push.
- Rule order: remove the mistake with an API, structure, or refactor first; catch it with lint, types, a test, or `.harness/banned-patterns.tsv`. `factory/checks.sh` runs `factory/check-patterns.sh` and is the shared gate. Verify it at runtime. `.harness/feature-map.md` names the user path, the command, and the proof file. `skills/runtime-proof` makes that check durable. Prose last. `skills/repeated-mistakes` and `factory/promote-lessons.sh` turn a repeated finding into a check.
- `.claude/hooks/stop-verify.sh` runs the same command as the gate. It skips a turn with no tracked changes and no untracked files against HEAD. A failed check still blocks on the next stop.
- `manager/roles/explorer.md`, `manager/roles/implementer.md`, `manager/roles/reviewer.md`, and `manager/roles/verifier.md` coordinate work. They do not merge and they do not replace the issue loop. `manager/HARNESS.md` holds the shared permission rules. The verifier sees only `round-N/verifier-input/` (spec, diff, test output). `factory/bin/job` refuses the approver unless `round-N/verifier.md` is `VERIFIER: PASS` for this HEAD. `VERIFIER_BY` must differ from the builder name when that name is on the job; the field is a label, not authentication.
- `skills/factory` is the plug-in for GitHub issues labeled `factory`. It routes through `factory/bin/job`, `factory/bin/route`, `factory/bin/gate`, and `factory/config.json`. Agents read `skills/factory-mode/worker.md` and the playbook for their step. The owner merges a pull request labeled `factory:needs-human`.
- Read first when resuming: `skills/factory-mode/SKILL.md`, `skills/factory-mode/worker.md`, `README.md`, `factory/GUARDRAILS.md`, `manager/CORE.md`.

## Telemetry

Usage stats are off for every worker `factory/bin/swarm` launches. `child_env` assigns `TELEMETRY_OFF` (it does not use `setdefault`), so those values replace anything inherited. Nothing here was live-tested against network traffic. DOCUMENTED means the opt-out is from the tool's official docs and was not live-tested. A row that says "asserted by test_telemetry_env" has a test checking the exported variable or the shipped project file. VERIFIED is not used. UNVERIFIED/FLAG means there is no documented opt-out, or an owner has to act.

The shipped project template `.claude/settings.json` has a Claude Code `env` block. Official Grok CLI docs say a project `.grok/config.toml` only contributes `[mcp_servers]`, `[plugins]`, and `[permission]`; `[features]` and `[telemetry]` in that project file are ignored. Swarm workers get Grok opt-outs from env vars. The inert `[features]` and `[telemetry]` keys were removed from the project `.grok/config.toml`.

| Tool | Opt-out used | Where set | Status |
| --- | --- | --- | --- |
| Claude Code | `DISABLE_TELEMETRY=1`, `DISABLE_ERROR_REPORTING=1`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1`, `DO_NOT_TRACK=1` | `TELEMETRY_OFF` in `factory/bin/swarm` `child_env`, for every worker. Shipped project template `.claude/settings.json` `env` block. | DOCUMENTED; asserted by test_telemetry_env |
| Grok CLI | `GROK_TELEMETRY_ENABLED=0`, `GROK_TELEMETRY_TRACE_UPLOAD=0`, `GROK_TELEMETRY_MIXPANEL_ENABLED=0`, `GROK_EXTERNAL_OTEL=0`. Env vars are what is effective. Project `.grok/config.toml` `[features]` and `[telemetry]` are ignored. For a grok the owner launches by hand, set `[features] telemetry = false` and `[telemetry] trace_upload = false` in `~/.grok/config.toml` (owner action, unverified). | `TELEMETRY_OFF` in swarm `child_env` for workers. | DOCUMENTED; asserted by test_telemetry_env |
| Codex | `-c analytics.enabled=false -c otel.exporter="none" -c otel.trace_exporter="none" -c otel.metrics_exporter="none"` | `manager/adapters/codex.md` and `manager/templates/codex-telemetry.md`. Swarm does not launch Codex, so it does not add these flags. Project-level `.codex/config.toml` cannot set `otel`; a user-level config or the `-c` flags are required. This package does not write user-level config. | DOCUMENTED |
| agy | Owner turns Enable Telemetry off once in interactive `agy /config`. No settings file is written. `--disable_telemetry` is not used. | Google account, owner action. `factory/config.json` has no agy worker. | UNVERIFIED. agy stays off by default until the owner confirms the toggle. |
| RTK | `RTK_TELEMETRY_DISABLED=1` | `TELEMETRY_OFF` in swarm `child_env`. | DOCUMENTED; asserted by test_telemetry_env. RTK telemetry is opt-in and off by default. |
| Ollama | `OLLAMA_NO_CLOUD=1` | `TELEMETRY_OFF` in swarm `child_env`. | DOCUMENTED; asserted by test_telemetry_env. This disables cloud features only. Ollama has no documented telemetry switch. `OLLAMA_NO_CLOUD` does not disable update checks of the desktop app. |

`install.sh` has no settings handling. It does not open `.claude/settings.json` or `.grok/config.toml`, and it does not merge telemetry keys into an existing file. It copies the harness `.claude` and `.grok` trees into the target after a backup, which replaces same-named files. This repo has no install.sh test harness, so this pass does not add one.

## Ignore rules for Grok and Codex

Grok CLI official docs do not read `.cursorignore` or `.cursorindexingignore`. The documented control is `[tools] respect_gitignore = true` in the user config (`~/.grok/config.toml`) or env `GROK_RESPECT_GITIGNORE=1`. A project `.grok/config.toml` only contributes `[mcp_servers]`, `[plugins]`, and `[permission]`. A `.grokignore` file appears in a third-party blog and is not documented, so this harness does not write one. Swarm sets `GROK_RESPECT_GITIGNORE=1` in `WORKER_ENV` for every worker.

Codex `.codexignore` is described only by third-party blogs. The official mechanism is permission-profile deny rules (beta). That is not confirmed enough to write a Codex ignore file.

Grok and Codex ignore files are not written because the syntax is not officially documented or not applicable. Documented alternatives: Grok gitignore via env/`~/.grok/config.toml`; Codex permission-profile deny rules. The owner can approve a later file if official docs land.

## Untrusted instruction files and hooks

A factory job must not silently change the instructions the next worker will obey.

`factory/check-instruction-files.sh` lists added, changed, or deleted instruction surfaces against the same base as the gate (`origin/<base_branch>...HEAD`): `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` at any directory depth; `.claude/settings.json`; `.claude/hooks/**`; `.claude/agents/**`; `.grok/**`; `.codex/**`; `.agents/**`; `skills/**` and `.claude/skills/**` (a link counts by its target text); `.github/workflows/**`; hook files under `guards/`; and what the checks run and allow: `.harness/checks.d/**` (it replaces the auto-detected checks), `.harness-verify`, `.harness/banned-patterns.tsv` and `.harness/pattern-allow.tsv`. An unrelated file is not listed.

When that list is non-empty, `factory/bin/gate` writes `GATE: HOLD` (exit 1) and a distinct line `Instruction files changed: ... needs human review`. HOLD never auto-passes. The owner clears it by running `factory/bin/job ack-instructions <id> --by <name>`, which writes `factory/jobs/<id>/instruction-ack.json` with this HEAD and `acked_by`. Then re-run the gate. A stale ack (wrong commit) does not clear a later HOLD.

`job ack-instructions` is for the owner. Swarm workers get `FACTORY_SWARM_CHILD=1` and have every `HARNESS_*` variable stripped, so they cannot point `HARNESS_FACTORY_ROOT` at the parent jobs dir through the inherited environment. A worker that unsets the marker and invokes the parent `job` binary can still write the file; that is a documented limit, not authentication.

`factory/bin/swarm` hashes those same files in each worker worktree at launch and compares after the worker exits. A change marks that task `needs-human-review` and no further task starts in that worktree. Swarm does not enable new or changed hooks. The shipped `.claude/hooks` stay as they are; new hook files do not run until the owner reviews and acks them.
