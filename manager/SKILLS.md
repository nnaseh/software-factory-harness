# Reusable skills

The canonical skill tree is [`skills/`](../skills/factory-mode/SKILL.md), led by [factory-mode](../skills/factory-mode/SKILL.md) and [worker.md](../skills/factory-mode/worker.md). Load that pair, then the one skill [`factory/bin/pick-skill`](../factory/bin/pick-skill) prints. Do not load the rest of the tree. Match work to one playbook. Rule order is architecture, then a deterministic check, then runtime verification and the feature map, then prose.

There is one copy of each skill. `.claude/skills/<name>` and, for the four manager skills, `.agents/skills/<name>` are relative symlinks into `skills/`. Load the relevant `SKILL.md` before using it; names alone do not load procedures. Project instructions, deployed contracts, and existing records remain authoritative. Skills add procedures without introducing another manager.

| Skill | Used by | Purpose |
| --- | --- | --- |
| `project-memory` | Manager at start, resume, and checkpoint | Preserve repository instructions and current state. Workers may read it; only the manager updates shared memory. |
| `engineering-evidence` | Manager and every worker | Trace requirements, revisions, checks, evidence, and handoffs. |
| `engineering-reporting` | Manager when reporting | Assemble observed outcomes and limits in the requested format. |
| `engineering-change` | Manager for an explicit baseline change | Preserve the baseline, assess impact, delegate, compare, and record acceptance. |

Load each skill from its `SKILL.md` in this harness.
FreeCAD, OpenFOAM, KiCad, Blender, and project-specific skills remain deferred.

`install.sh` copies the `skills/` tree into the target and keeps the relative symlinks, by hand, one repo at a time. It does not write a second copy of a skill. Credit for the bundled tree is in `skills/CREDITS.md`.

## Install or adopt in an active project

1. Resolve source and target paths. Inspect existing skill directories and links
   before writes, including inherited or user-scoped skills with matching names.
   Never write through a link into another project or a global directory.
2. The source of the four manager skills is `skills/<name>/`. `.agents/skills/<name>`
   is a symlink to that folder. Reuse the symlink when the target can keep a
   relative link to its own `skills/` tree. Review a target that already has a
   real directory at that name; preserve local additions and merge only compatible
   changes within the request. Record any deferred conflict and the exact skill
   path actually selected.
3. Codex discovers project skills in `.agents/skills`. Claude Code uses
   `.claude/skills`. Both are symlinks into `skills/` in this harness. Reuse that
   bridge. If links are unavailable, copy the `skills/<name>/` folder once and
   verify its hash. Preserve unrelated entries. Record any real duplicate so a
   later update keeps the copies consistent. Verify actual discovery in the client.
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
