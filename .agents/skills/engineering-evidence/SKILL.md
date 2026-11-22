---
name: engineering-evidence
description: Capture and review traceable engineering checks and worker handoffs. Use when any manager, explorer, implementer, or reviewer must substantiate a requirement, tool capability, or acceptance claim.
---

# Engineering evidence

Use the project's existing requirements, evidence records, and assignment format.
When supplied, read `manager_root/CONTRACTS.md` and the relevant rules in
`manager_root/CORE.md`. Keep one authoritative record for each concern.
The manager updates canonical tasks, acceptance, and checkpoints; workers return
evidence through their assigned outputs and handoff destination.

## Capture

1. Identify the task and requirement/criterion IDs, expected result, threshold,
   and gate before checking: tool qualification, product validation, or acceptance.
2. Record exact input/output revisions and SHA-256 hashes of relevant files.
   Include configuration, interfaces, datasets, and tool versions that affect
   reproducibility. For external inputs, cite an immutable version and explain
   an unavailable hash. Record source provenance and license where applicable.
3. Run the actual command or tool operation. Retain its raw result and record
   method, environment, timestamp, expected versus observed result, and paths.
   A declared tool, agent definition, or successful parse proves only that scope.
4. Label claims as SOURCE, CALCULATION, SIMULATION, MEASUREMENT, or ASSUMPTION
   where applicable. Give numerical metrics units, criterion IDs, and relevant
   uncertainty; preserve assumptions and explain unavailable measurements.
5. Assign the observed outcome: PASS, PARTIAL, FAIL, BLOCKED, or NOT_RUN.
   Explain incomplete coverage and blockers. Never infer passing product behavior
   from an exit code, screenshot, configuration, or worker assertion alone.

## Review and handoff

Compare recorded dependencies with current inputs. Mark affected evidence stale
when inputs change; retain the original record and rerun the affected check or
record the manager's justified applicability decision before reuse.

Reviewers inspect raw evidence and actual outputs against the criteria. Record
their actual identity and independence from implementation. Required independent
review remains pending if unavailable; apply an existing proportional review
policy only with its rationale recorded. Evidence labels do not grant acceptance.

Return consumed revisions, output paths/hashes, checks, assumptions, failures,
blockers, and the next action. Include real worker invocation proof or identify
sequential manager execution. Respect existing ownership/resource reservations
and persistent retry counts; a handoff does not reset a failed attempt.
