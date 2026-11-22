---
name: architect
description: "Sketch types, signatures, and module structure before code, then stay in the loop while implementation fills in. Use for /architect, 'architect this', 'design this', or non-trivial work where jumping to code would lock in the wrong shape."
disable-model-invocation: true
---

Harness: do not merge, do not push, and do not pass auto-approve flags. Cursor subagents with per-role models, Custom Modes, Bugbot, Automations, /loop, and cloud agents are skipped outside Cursor. Claude Code delegates with `--agents`. Grok runs `~/.grok/bin/grok -p "<task>" --cwd <worktree>`.

# Architect

Before writing code, trace every system the change touches, then sketch two different shapes for it (types, signatures, module boundaries) and pick the one where each piece of state has one owner, each task has one way to do it, and callers need to know least. Redesign instead of patching if workarounds repeat.

For a large or contested design, run the **arena** skill instead of sketching alone.
