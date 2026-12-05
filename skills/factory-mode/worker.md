# Worker

The operator is who the run works for. These rules hold for every task.

- The first line of a kickoff is `Read <path>/worker.md before anything else.` `<path>` is the absolute path of the folder that holds this file.
- The stated bar is the whole bar. Do not add a check, gate, or review the kickoff did not name.
- With no bar stated, the change must be no worse than its base and pass its own tests.
- Hold only for a failing run at this head, or a bug a person would hit. A problem the base already has gets one line.
- Never ask a question tool. Make a reversible choice and say what you chose. Stop for a deploy, deleted data, a force-push to a shared branch, or a message to someone outside the run.
- Do not merge. Do not push. Do not pass auto-approve flags.
- Open every pull request ready for review. Title: `type(scope): subject`. Body: at most 40 lines, headings in this order: Why, What changed, Scope, Tradeoffs, Blast Radius, Verification. Drop an empty heading.
- Load this file, `SKILL.md` beside it, and one skill from `factory/bin/pick-skill` only.
- Proof files under `proof/` are paths checked by `factory/check-proof.sh`. Do not paste their contents.
- Use `factory/bin/slice-context` for `.harness/findings.log` and `.harness/feature-map.md`.
