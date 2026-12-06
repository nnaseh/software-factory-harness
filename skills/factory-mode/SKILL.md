---
name: factory-mode
description: Use when any task starts in this harness, before any other skill.
---

# Factory mode

Read `worker.md` in this folder first. Run `factory/bin/pick-skill` and read only the one skill it prints. Do not open the rest of `skills/`.

Do not merge. Do not push. Do not pass auto-approve flags.

The stated bar is the whole bar. Proof files under `proof/` are paths checked by `factory/check-proof.sh`. Use `factory/bin/slice-context` for `.harness/findings.log` and `.harness/feature-map.md`.

## Playbooks

- [feature.md](playbooks/feature.md) for a new behavior
- [bug-fix.md](playbooks/bug-fix.md) for a broken behavior
- [refactoring.md](playbooks/refactoring.md) for a structure change that keeps behavior
- [investigation.md](playbooks/investigation.md) for a question before a change
- [perf-issue.md](playbooks/perf-issue.md) for a speed or resource problem
- [opening-a-pr.md](playbooks/opening-a-pr.md) for the pull request
- [shipping.md](playbooks/shipping.md) for the handoff to a person
- [multi-phase-plan.md](playbooks/multi-phase-plan.md) for work that needs more than one step
- [visual-parity.md](playbooks/visual-parity.md) for a screen that must match a reference, only when `proof/baseline/` holds a real file (`bash factory/check-proof.sh --has-baseline` prints `baseline: yes`; dotfiles do not count)
- [greenfield-ui-review.md](playbooks/greenfield-ui-review.md) for a UI review with no baseline, checked against the spec or design brief
