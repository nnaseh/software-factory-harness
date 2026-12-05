# Codex adapter

Use the current Codex conversation as the manager. Read [worker.md](../../skills/factory-mode/worker.md) and [factory-mode](../../skills/factory-mode/SKILL.md) first, then `../CORE.md` and the target project's instruction files before assigning work. Workers inherit that same worker file and the playbook their role names. This adapter supplies execution bindings; the common manager owns workflow and acceptance rules.

For platform switches and chat resumes, follow [HANDOFF.md](../HANDOFF.md) before
dispatching work. Explicitly read the deployed bundle and current checkpoint;
recheck changed capabilities in this Codex session. Retain old worker IDs as
evidence; use saved assignments for replacements when native resume is unavailable.

## Activate

1. Identify the target project root and the absolute `manager_root`: the directory containing `CORE.md`, `roles/`, and `templates/`. Its default deployed location is `<project-root>/.engineering-manager`; this source repository stores it at `manager/`. Preserve the project's existing `AGENTS.md` and its canonical state records. Add a short pointer to this manager only through the kickoff's reviewed setup procedure.
2. Inspect the running client's available delegation tools, project trust, permissions, and resource limits. Use its actual tool schemas. Do not infer that a CLI option or custom-agent feature is supported merely because another Codex surface supports it.
3. Install the bundled skills through [SKILLS.md](../SKILLS.md) for authorized onboarding. Where the installed client supports standalone custom agents, copy the three files from `codex-agents/` into the target project's `.codex/agents/` after checking destination conflicts. The `em-` names avoid replacing built-in roles. Confirm the client discovers them before relying on their instructions.
4. If native custom definitions are unavailable but delegation tools work, invoke the available worker type with the applicable role file's contents and the full assignment. Record this binding. If delegation itself is unavailable, continue safe serial work, record the limitation, and leave required independent review pending.

Do not edit user-wide configuration, enable elevated permissions, add external agent services, or launch a second manager as part of this adapter. A definition file does not activate a missing tool.

## Native bindings

| Common role | Custom definition | Responsibility |
| --- | --- | --- |
| Explorer | `codex-agents/em-explorer.toml` | Inspect the assigned scope and return evidence without product edits. |
| Implementer | `codex-agents/em-implementer.toml` | Change only assigned outputs and run scoped verification. |
| Reviewer | `codex-agents/em-reviewer.toml` | Independently examine another worker's output and acceptance evidence. |

The templates omit model and reasoning settings, leaving existing session/default selection in effect. They also omit sandbox, approval, provider, and MCP configuration. Current custom-agent documentation defines `name`, `description`, and `developer_instructions` as required fields, with project definitions in `.codex/agents/`. Parent permissions remain authoritative; an instruction to avoid edits is not an operating-system sandbox. [Official subagent documentation](https://learn.chatgpt.com/docs/agent-configuration/subagents)

## Delegate and collect

Every assignment includes the absolute project and manager paths, task record, role, allowed files, prohibited/shared files, input revisions, resource reservation, acceptance checks, handoff format, and retry budget. Supply the actual role text if the worker cannot read the common bundle. Do not assume it has the manager's conversation.

The worker templates explicitly read `project_root/.agents/skills/engineering-evidence/SKILL.md`. Pass the selected absolute skill path or its contents with generic-worker fallbacks and older definitions. Verify the worker identifies the selected skill and an applicable rule during qualification. The manager loads memory, reporting, and change skills as directed by [SKILLS.md](../SKILLS.md); no extra TOML skill field or global installation is required.

Use separate workers for independent tasks when beneficial. Serialize overlapping edits and shared application sessions. Workers do not recursively delegate under this workflow. The manager records runtime agent IDs and waits for completion; successful spawn alone is not completion. Collect tool evidence, inspect outputs, and reconcile the canonical task record before reporting acceptance. A reviewer must have a different runtime identity from the implementer. Serial self-checking does not satisfy independent review.

Use the client's native resume/follow-up mechanism when available. If the worker cannot resume, create a replacement with the saved assignment and handoff. Preserve failure counts and input revisions. Do not create user-owned sidebar conversations for internal work.

## Telemetry

Codex has no environment-variable opt-out. `factory/bin/swarm` does not launch Codex, so the swarm does not add Codex flags to a worker argv.

Documented CLI overrides, not live-tested:

`-c analytics.enabled=false -c otel.exporter="none" -c otel.trace_exporter="none" -c otel.metrics_exporter="none"`

Project-level `.codex/config.toml` cannot set `otel` (documented). A user-level config or those `-c` flags are required. This adapter does not write user-level config. The same snippet is in [templates/codex-telemetry.md](../templates/codex-telemetry.md). Status: documented, not live-tested.

## Qualification

Before planning, run the preflight from [CORE.md](../CORE.md) with this client's tools, including the Git host CLI and sign-in that landing needs. Codex's approval review is one of the approval checks that the preflight describes; it has refused removals during cleanup.

Before claiming this adapter operational in a target environment, actually invoke an explorer to read a harmless project file and return its path and a verified observation. Verify implementation access through the first small authorized task, and invoke a separate reviewer on that task's result. Record the client/version when observable, binding used, agent IDs, available/blocked tools, result paths, and limitations in the project's evidence records. Test an MCP route inside the worker that needs it. Do not treat parent tool access as proof of worker access.

Use `PASS`, `PARTIAL`, `FAIL`, `BLOCKED`, or `NOT_RUN` according to observed evidence. Missing independent review blocks only acceptance that requires it. Package syntax checks do not qualify a live client.

Official references checked 2026-10-31: [Subagents](https://learn.chatgpt.com/docs/agent-configuration/subagents), [AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md). Recheck relevant documentation when a client update changes behavior.
