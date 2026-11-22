### Autopilot-full

Do not merge. Do not push. Cloud agents are skipped outside Cursor. Use a Claude Code subagent (`--agents`) or a Grok subagent in its own worktree.

1. The operator's grant covers only the queue's items. Stop at ready-for-owner.
2. One owner per change, in its own worktree. It builds, proves the change, and stops. It does not merge and it does not push.
3. Run owners in parallel on separate worktrees.
4. A verifier that did not write the code reruns the checks and the user-visible proof.
5. Do not merge. Hand the owner a ready branch. The label is `factory:needs-human`.
6. Anything that loosens a gate needs a verifier's proof and a fresh countersign. Never bypass an approval.
7. `/loop` is skipped outside Cursor. On the operator's stop, stand down.

**Reply:** each change's state and verdict. Say that nothing was merged and nothing was pushed.
