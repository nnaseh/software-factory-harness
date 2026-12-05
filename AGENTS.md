# factory-harness

## Goal and scope
- Goal: a repeatable loop that plans work, checks it, and hands it to a person
- For: a person directing workers, on any kind of project
- Constraints: private repos; the loop does not merge; the installer does not push
- Depends on: git, and the project's own check command
- First milestone: one checked job handed to a person

## Tools and stack
- bash, python3

## Verify commands
- bash factory/checks.sh
- python3 scripts/map_repo.py --check

## Folder map
- docs, guards, scripts, tests, tools — -
- factory — Guardrails
- manager — Manager record contracts (interop/a2a/README.md)
- prompts — Reusable project kickoff prompt
- skills — Credits; icm-architect for ICM workspace design (see that skill)

## Entry points
- README.md
- install.sh
- factory/checks.sh
- factory/GUARDRAILS.md
- factory/bin/token-setup
- scripts/map_repo.py
- skills/factory-mode/SKILL.md
- skills/icm-architect/SKILL.md

## Context rules
- Always check CODE_MAP.md first to locate files and symbols before searching or reading full files.
- Read skills/factory-mode/SKILL.md and skills/factory-mode/worker.md before other instructions here.
- Match the work to one playbook in skills/factory-mode/playbooks/. Run factory/bin/pick-skill and read only that one other skill.
- The issue loop, the manager roles, and the guardrails sit on that base. Guardrails live in factory/GUARDRAILS.md.

## Operating rules
- Plan first for multi-file changes (short plan, wait for approval when a human is present).
- Offload deterministic work to quick scripts instead of doing it by hand in-context.
- Targeted line-range reads, minimal diffs.
- Brief explanations.
- Remove a mistake in structure, then catch it with a check, then prove it at runtime, then write prose.
- A repeated finding becomes a check. The approver never merges.
- install.sh is manual, one private repo at a time, and it does not push.
