# Claude Code adapter

Use the current Claude Code conversation as the manager. Read [worker.md](../../skills/factory-mode/worker.md) and [factory-mode](../../skills/factory-mode/SKILL.md) first, then `../CORE.md`, the project's instruction files, and its canonical checkpoint. Workers inherit that same worker file and the playbook their role names. Keep common workflow and project evidence in the same locations used by the Codex adapter.

For platform switches and chat resumes, follow [HANDOFF.md](../HANDOFF.md) before
dispatching work. Load shared project instructions through the existing
`CLAUDE.md`/`@AGENTS.md` setup and explicitly read the deployed bundle/checkpoint.
Recheck changed capabilities here; preserve old worker IDs as evidence and use
saved assignments for replacements when native resume is unavailable.

## Activate

1. Identify the target project root and the absolute `manager_root`: the directory containing `CORE.md`, `roles/`, and `templates/`. Its default deployed location is `<project-root>/.engineering-manager`; this source repository stores it at `manager/`. Inspect the installed client and its supported agent configuration before changing project files.
2. Preserve existing `CLAUDE.md` instructions and harness imports. Add a short reference to the common manager through the kickoff's reviewed setup procedure. Inspect `.claude/agents/` for existing files, symlinks, or junctions before writing; never accidentally write into a shared user directory through a link.
3. Install the bundled skills and project-local Claude discovery paths through [SKILLS.md](../SKILLS.md) for authorized onboarding. Copy the three definitions from `claude-agents/` into the target project's `.claude/agents/` after checking destination conflicts. Confirm discovery through the running client's agent interface. Claude Code loads project agents from `.claude/agents/` only when a session starts in the project's own folder: a session started in a parent folder does not list them, and moving a running session into the project folder re-scans skills but not agents (observed on 2026-11-04). If reload is required, save a checkpoint and report the precise reload action; continue independent work that does not require those definitions.
4. If custom definitions cannot be loaded but native delegation works, supply the common role text to an available general-purpose subagent and record that binding. If delegation is unavailable, do safe serial work, report the limitation, and leave required independent review pending.

Do not create another manager process, an agent team, an external orchestrator, or a model API dependency. Do not change global settings or permission modes through this adapter.

## Native bindings

| Common role | Custom definition | Responsibility |
| --- | --- | --- |
| Explorer | `claude-agents/em-explorer.md` | Inspect the assigned scope and return evidence without product edits. |
| Implementer | `claude-agents/em-implementer.md` | Change assigned outputs and run scoped verification. |
| Reviewer | `claude-agents/em-reviewer.md` | Independently examine another worker's output and evidence. |

Claude project agents use Markdown files with YAML frontmatter under `.claude/agents/`. These definitions use `model: inherit`, omit a tool allowlist, and deny `Agent` to keep delegation with the manager. Explorer and reviewer also deny the file-edit tools. MCP access can still include writes, so the role's read-only scope must also govern shell and connector use. These definitions do not create a separate security sandbox. [Official subagent documentation](https://code.claude.com/docs/en/sub-agents)

## Delegate and collect

Pass the absolute project and manager paths, task record, role, file ownership, input revisions, resource reservation, acceptance criteria, relevant skill paths, and handoff format. Required procedures must reach the worker through its assignment or readable files; do not assume it inherited the main conversation. Keep skill content canonical in the harness's shared location and preserve existing bridges.

All three templates preload `engineering-evidence` with the supported `skills` frontmatter field and provide an explicit file-read fallback. Confirm the selected path and an applicable rule in the worker's qualification result; missing or disabled preloads can be skipped by the client. Supply the selected skill file or contents with older definitions and generic workers. Memory, reporting, and change remain manager procedures under [SKILLS.md](../SKILLS.md).

Invoke the selected native agent and keep the returned runtime ID. Verify completion and actual tool access. Background and foreground workers can have different available tools, so inspect failures and use the supported execution mode needed by the task. Return unresolved permission requests to the manager without changing permission settings.

Collect raw evidence and inspect outputs before reconciling the canonical task record. A reviewer must be separate from the implementer and must receive the exact revisions under review. The manager owns integration and acceptance. Workers do not publish, send external messages, or modify shared management records without an explicit assignment.

Resume through the running client's native mechanism when available; otherwise provide a replacement worker with the saved assignment and handoff. Preserve failed-attempt accounting across replacements. Model labels or written roleplay do not prove that independent workers ran.

## Preflight

Run the preflight from [CORE.md](../CORE.md) with this client's tools before planning:

- **Landing.** Check `gh --version` and `gh auth status`. Without both, the session cannot open or merge a pull request. Record that the user lands milestones, or ask the user to install the CLI and sign in first.
- **Browsers.** Check whether the built-in browser is signed in to the Git host and whether Claude in Chrome is connected. Signing in is the user's step.
- **Shells.** Check the shells that project scripts need, such as `pwsh` for PowerShell 7 scripts. Windows PowerShell 5 can stop on a native command's stderr output when `$ErrorActionPreference` is `Stop`.
- **Classifier limits.** Auto mode's classifier is one of the approval checks that CORE's preflight describes. It has refused operating-system input injection, force-stopping processes, and sweeps of shared temporary folders.
- **Disk.** Compare free space with the storage budget.

Heredocs sent through the Bash tool can lose backslashes or fail to parse quotes, so follow CORE's rule to write longer Windows scripts to files.

## Qualification

Invoke an explorer on a harmless existing project file and check its observation. Qualify implementation access with the first small authorized task, then invoke a separate reviewer on that result. Record client/version when observable, discovered agent names, runtime IDs, tool checks, evidence paths, and limitations. Test each required MCP route from the worker that uses it. Mark untested routes `NOT_RUN`, and retain `PARTIAL`, `FAIL`, or `BLOCKED` outcomes honestly. Package syntax checks alone do not qualify a live client.

Keep durable project state in the shared checkpoint and task records. Existing `CLAUDE.md` imports can point to shared instructions; avoid creating competing state in provider-specific memory. [Official memory documentation](https://code.claude.com/docs/en/memory)

Official references checked 2026-10-31: [Subagents](https://code.claude.com/docs/en/sub-agents), [Memory and imports](https://code.claude.com/docs/en/memory). Recheck relevant documentation when a client update changes behavior.
