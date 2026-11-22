# Reusable skills

The four portable skill folders live at `<project_root>/.agents/skills/` after
installation. Load the relevant `SKILL.md` before using it; names alone do not
load procedures. Project instructions, deployed contracts, and existing records
remain authoritative. Skills add procedures without introducing another manager.

| Skill | Used by | Purpose |
| --- | --- | --- |
| `project-memory` | Manager at start, resume, and checkpoint | Preserve repository instructions and current state. Workers may read it; only the manager updates shared memory. |
| `engineering-evidence` | Manager and every worker | Trace requirements, revisions, checks, evidence, and handoffs. |
| `engineering-reporting` | Manager when reporting | Assemble observed outcomes and limits in the requested format. |
| `engineering-change` | Manager for an explicit baseline change | Preserve the baseline, assess impact, delegate, compare, and record acceptance. |

Load each skill from its `SKILL.md` in this harness.
FreeCAD, OpenFOAM, KiCad, Blender, and project-specific skills remain deferred.

The bundled skill pack lives in `skills/`. `install.sh` copies each folder into the target repo's `.claude/skills` by hand, one repo at a time. Credit for that pack is in `skills/CREDITS.md`.

## Install or adopt in an active project

1. Resolve source and target paths. Inspect existing skill directories and links
   before writes, including inherited or user-scoped skills with matching names.
   Never write through a link into another project or a global directory.
2. Copy the four source `.agents/skills/<name>/` folders as ordinary files into
   missing target locations. Reuse identical copies. Review differing copies;
   preserve local additions and merge only compatible changes within the request.
   Record any deferred conflict and the exact skill path actually selected.
3. Codex discovers project skills in `.agents/skills`. Claude Code uses
   `.claude/skills`: reuse a verified bridge to this project's canonical directory,
   or add links for only the missing skill folders. If links are unavailable, copy
   those folders and verify their hashes match. Preserve unrelated entries and
   existing bridges; never replace the entire directory. Record duplicate copies
   so later updates keep them consistent. Verify actual discovery in the client.
4. Record source repository, revision (or `UNAVAILABLE`), dirty state, selected
   paths, dispositions, and SHA-256 hashes in `manager_root/skills-manifest.json`.
   Preserve previous provenance when updating it; keep it separate from the core
   `bundle-manifest.json`. This inventory records installed procedures, not task
   state or runtime qualification.
5. At a safe checkpoint, have the current manager explicitly read the selected
   skills and pass `engineering-evidence` to subsequent workers. Running workers
   keep their current assignments until handoff. If discovery requires a reload,
   use explicit file reads now and record the pending discovery check.

A skill-only update preserves the deployed HARNESS, CORE, CONTRACTS, role files,
agent definitions, requirements, task/checkpoint records, live workers, resource
reservations, and retry counts. Do not relabel the core bundle or rerun kickoff.
Pass the selected absolute skill path or its contents in assignments when older
agent definitions lack skill bindings. Review actual contract conflicts before
using the affected procedure; compatible work can continue.

## Bindings and verification

New Claude worker templates preload `engineering-evidence` through `skills`.
New Codex worker templates explicitly read its project-local `SKILL.md` in
`developer_instructions`; no custom TOML skill field is needed. On either platform,
pass a different selected path explicitly when resolving an existing collision.
For generic-worker fallbacks, supply the procedure with the role and assignment.
If Claude's name-based preload resolves to different content, use a generic
worker with the selected procedure until the binding is resolved and verified.
Do not rely on a conflicting preload simply because its name matches.

During the adapter's bounded qualification, ask the worker to identify the skill
path and one applicable evidence rule alongside its observed file fact. Check the
actual result; successful parsing or copying alone does not prove loading.

Provider references checked 2026-10-31: [Codex skills](https://learn.chatgpt.com/docs/build-skills),
[Claude skills](https://code.claude.com/docs/en/skills), and
[Claude skill preloading](https://code.claude.com/docs/en/sub-agents#preload-skills-into-subagents).
