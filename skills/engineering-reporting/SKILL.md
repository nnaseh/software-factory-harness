---
name: engineering-reporting
description: Produce concise engineering progress, acceptance, and release reports from observed evidence. Use when the manager consolidates worker results or explains verified outcomes and remaining limits.
---

# Engineering reporting

The current manager assembles the report from the project's authoritative
requirements, tasks, evidence, and checkpoint. Workers supply their assigned
handoffs. When supplied, use `manager_root/CONTRACTS.md` for record meanings.
Adopt the requested or existing format; otherwise use Markdown. A simple task
needs a short outcome and verification summary, not a full report template.

## Assemble

1. Resolve the exact output revision and acceptance scope. Open referenced
   evidence and compare its dependencies with current files before citing it.
   Distinguish worker claims, observed checks, review, and manager acceptance.
2. Lead with the result and what changed. Explain why the change matters,
   its verified behavior, and any required next action.
3. Map material requirements to criteria, expected/observed results, outcome,
   and evidence references. Use PASS, PARTIAL, FAIL, BLOCKED, or NOT_RUN as
   observed. Mark stale evidence, unknowns, failed checks, and untested scope
   visibly; retain their history even when a later attempt passes.
4. Include relevant units, assumptions, uncertainty, and whether a claim is
   sourced, calculated, simulated, or measured. Report tool qualification,
   product validation, and acceptance separately where their difference matters.
5. Record how to reproduce the result: commands or tool operations, environment
   and versions, input/output revisions or hashes, and required public resources.
   Link the canonical records instead of duplicating detailed logs or state.
6. State the actual review status and reviewer independence. Report unavailable
   tools or evidence directly; do not convert them into success claims.

For a requested release report, add the artifact/hash manifest, known limits,
and reproduction instructions. Preparing a report does not authorize publication.
Use PDF, LaTeX, or presentation tooling only when the deliverable calls for it;
verify any rendered artifact that is produced. Keep credentials and private
inputs out of reports intended for sharing.
