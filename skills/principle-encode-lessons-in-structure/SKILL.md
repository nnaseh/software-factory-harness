---
name: principle-encode-lessons-in-structure
description: "Apply when you catch yourself writing the same instruction a second time, or notice a recurring correction. Encode the rule as a lint, metadata flag, runtime check, or script instead of more text."
disable-model-invocation: true
---

Harness: do not merge, do not push, and do not pass auto-approve flags. Cursor subagents with per-role models, Custom Modes, Bugbot, Automations, /loop, and cloud agents are skipped outside Cursor. Claude Code delegates with `--agents`. Grok runs `~/.grok/bin/grok -p "<task>" --cwd <worktree>`.

# Encode Lessons in Structure

If the lesson needs judgment and cannot be encoded, make the instruction more prominent and add an example of the failure mode.

**Corollary:** If the fix is structural, only use the structural fix. The instruction is the symptom.
