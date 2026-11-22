# Switching platforms and resuming chats

Use one active manager and the project's existing authoritative checkpoint.
Apply this workflow when switching Codex/Claude Code or entering a new/resumed
chat. Reuse a chat for the same milestone; start fresh for a major milestone,
scope change, or confusing context. Every receiving chat reconciles current state.

This procedure requires an explicit ownership handoff; it does not implement
automatic locking or transfer chat history, native workers, or tool sessions.
Use the same project checkout when available. Preserve deployed bundle/skill
provenance, records, acceptance criteria, uncommitted work, and retry history.
Use existing checkpoint fields and linked records; no parallel tracker or schema
migration is required. Follow [CORE.md](CORE.md) and [CONTRACTS.md](CONTRACTS.md).
If an older deployed bundle lacks this file, use the user-supplied/source handoff
instructions as a procedural supplement. Preserve that bundle's contracts and
provenance; the supplement does not upgrade or relabel it.

Before takeover, verify the outgoing manager and delegated writers are idle.
Record any retained service/job, its owner, process identity, command, ports,
logs, write scope, and observed state. Resolve conflicting or unknown ownership before writing;
read-only inspection may continue. A checkpoint alone does not prove idle writers.
Do not terminate unrelated processes, release occupied resources, or infer
publication permission from a switch. Missing tool access stays explicit.

## Recommend a fresh chat

At meaningful checkpoints, assess whether a new chat would help: a substantial
milestone is complete, the requested scope changes significantly, or repeated
context mistakes are observed (forgotten decisions, repeated completed work,
or mixed requirements). Recommend only with a concrete reason. Continue the
same chat while the current milestone progresses accurately; no fixed message
count or unobserved context limit determines a switch.

When recommending, refresh the authoritative checkpoint and linked records using
the outgoing prompt's inventory. Record the reason and current manager/writer
state in existing checkpoint decisions. In the same response, give a short
recommendation, the absolute checkpoint path, and the resume prompt below with
all placeholders resolved: absolute project/manager/checkpoint paths, the actual
platform adapter, selected skill paths, and the exact next action. Include the
snapshot time and branch/commit (or explain unavailable values), and require the
receiver to reconcile the latest checkpoint and confirm idle writers before edits.

Preparing a recommendation does not mark the project ready for takeover. Continue
authorized work until the user chooses to hand off; do not create a chat or stop
workers merely because a fresh chat was recommended. Avoid repeating the same
recommendation unless circumstances change. When the user chooses to switch,
follow the outgoing procedure, refresh the checkpoint, and regenerate the prompt
against the final state before waiting.

## Prepare in the outgoing chat

Fill the destination with Codex, Claude Code, or a new chat on this platform.

```text
Prepare this existing project for handoff to [destination].
Read the deployed manager's HANDOFF.md (or supplied handoff instructions if absent)
and current checkpoint. Stop assigning
new work and bring active workers to a safe boundary without losing their work.
Update the authoritative checkpoint and linked records with the absolute project
and manager paths, branch/commit, changed and untracked files, completed/unfinished
tasks, decisions, verification evidence, blockers, retry history, live processes,
resource owners, and exact next actions/commands. Identify unavailable facts.
Confirm which writers are idle; keep the handoff pending while competing or
unverified writers remain. Identify anything retained and how it will be owned.
Preserve all work, records, and package versions. Do not commit, stash, reset,
upgrade, or publish merely to hand off. Return the absolute checkpoint path and
a short receiving prompt containing the resolved project and manager paths.
Then wait; do not resume implementation until explicitly directed.
```

## Receive on Codex or Claude Code

Open the target project in the receiving platform. This prompt works in either
direction; use the adapter matching the actual client.

```text
Resume the existing project at [absolute project path] from [checkpoint path].
Read its applicable AGENTS.md/CLAUDE.md, deployed manager HARNESS.md, CORE.md,
CONTRACTS.md, HANDOFF.md (or supplied handoff instructions if absent), the adapter
for this platform, the profiles its project record lists, selected skills, and
canonical checkpoint. Keep the deployed versions and authoritative record paths.
Reconcile the checkpoint with current files, branch/commit, dirty changes, and
actual process/resource state. Confirm the previous manager and writers are idle;
resolve competing or unknown ownership before edits. Record this session as the
manager using existing records and preserve retained processes and reservations.
Verify required tools and native workers in this runtime before relying on them;
use the adapter's supported fallback and report unavailable capabilities.
Inspect relevant evidence and run the required scoped checks, keeping stale or
untested results explicit. Preserve decisions, acceptance criteria, and retries.
Continue the recorded next action. Do not reinitialize or upgrade the project.
```

## Resume in a new or existing chat

Use this within either platform, including a chat whose previous context is old.

```text
Continue the existing project at [absolute project path]. Read its applicable
AGENTS.md/CLAUDE.md, deployed manager instructions and current-platform adapter,
the profiles its project record lists, selected skills, and authoritative
checkpoint. Follow the deployed HANDOFF.md
or supplied handoff instructions if that file is absent.
Reconcile current files, Git changes, evidence, and process/resource state with
the checkpoint; earlier chat context may be outdated. Verify the previous manager
and writers are idle before taking ownership or editing. Resolve unknown owners
first, preserving existing work and reservations.
Check required capabilities when this session/runtime differs. Preserve package
versions, records, decisions, acceptance criteria, and retry history. Run required
scoped checks and continue the recorded next action without reinitialization.
```
