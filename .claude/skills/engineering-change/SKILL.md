---
name: engineering-change
description: Coordinate an explicitly requested change to an accepted engineering baseline, preserving traceability and comparing affected results. Use in the existing manager session; suggestions or hypothetical future changes do not start execution.
---

# Engineering change

This workflow belongs to the existing manager. Workers execute bounded assigned
tasks; do not create another manager. Start only when the user clearly requests
a baseline change. A review, proposal, discovered issue, or example alone is
input for discussion. Honor existing authorization for the requested work.

Use the project's current requirements, change ledger, tasks, and checkpoint.
When supplied, read `manager_root/CORE.md` and `manager_root/CONTRACTS.md`.
Keep their formats and authority mappings; do not introduce a parallel tracker.

## Coordinate the change

1. Identify the accepted baseline by revision and relevant artifact hashes.
   Preserve its records and outputs so the comparison is reproducible. If no
   accepted baseline exists, treat the request as normal scoped implementation.
2. Record the requested delta under the next numbered entry in the existing
   change ledger, or in the project's authoritative task record if no ledger
   exists. Include the request source, affected requirements, and intended result.
3. Trace impact through interfaces, dependencies, configuration, data, tooling,
   documentation, tests, and downstream outputs. Identify evidence that becomes
   stale and preserve evidence whose relevant dependencies remain unchanged.
4. Define the affected acceptance criteria and comparison method before edits.
   Preserve baseline criteria for regression checks; identify any user-requested
   criterion change explicitly. Resolve only unknowns that block useful work.
5. Delegate independent work with exact inputs, owned outputs, constraints,
   checks, and handoff destinations. Adopt current ownership, resource limits,
   and retry counters. Continue already authorized routine steps without
   adding approval gates between them.
6. Inspect outputs and raw evidence, compare baseline and changed behavior,
   and complete the required review. Record PASS, PARTIAL, FAIL, BLOCKED, or
   NOT_RUN honestly, including regressions, stale results, and remaining limits.
7. Update canonical requirements, dependency links, change status, and checkpoint
   with the acceptance decision and next action. Preserve the earlier baseline;
   identify the new accepted revision only after its required checks and review.

Prepare release artifacts when requested. Publication, deployment, hardware
operation, and messages to others require their applicable authorization;
baseline acceptance alone supplies none. Reuse any approval already covering
the action and ask only when a necessary action lacks that authorization.
