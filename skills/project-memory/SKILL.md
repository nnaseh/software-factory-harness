---
name: project-memory
description: Maintain a repository's AGENTS.md as agent memory. Use when starting work in a repo, when resuming after a break, or when the user asks to update project notes, status, or working rules.
---

# Project memory in AGENTS.md

The repository's `AGENTS.md` is the agent's memory across sessions. Keep it accurate and short.

## On resume

1. Read `AGENTS.md`, then every file its "Read first when resuming" section names (typically `docs/STATUS.md`, `docs/ARCHITECTURE.md`, and the `NOTES.md` in each module directory).
2. Run any environment setup the "Sandbox quirks" section lists before anything else.
3. Run the verification commands it lists to confirm the recorded state is the real state. Report any drift before starting new work.

## Sections to maintain

- **State (dated)**: what is done, what is released, where the artifacts are. Update the date every time you change it.
- **Read first when resuming**: the ordered list of files that restore context fastest.
- **Working rules**: ownership boundaries (which directories which team or agent may edit; which shared files only the orchestrator edits), module layout conventions, units and coordinate conventions, and anything that proved important the hard way.
- **Verification**: the exact commands that define "done" (typecheck, unit tests, e2e, packaging).
- **Sandbox quirks**: environment facts that cost time when forgotten (wiped temp dirs, proxies, mirrors, watchers that do not fire, pinned dependency majors).

## Rules

- Record a fact only after tool output confirmed it.
- Prefer a pointer to a doc over duplicating the doc.
- Write requests for shared-file changes into the module's `NOTES.md`; do not edit shared files from a team subagent.
- When a parallel-subagent recipe worked (private build output dirs, per-team ports, scoped test paths), write it down so the next orchestrator reuses it.
