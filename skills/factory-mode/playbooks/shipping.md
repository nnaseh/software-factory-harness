### Shipping

Verify each change independently. Do not merge. Do not push. The approver labels the pull request `factory:needs-human`. The owner merges.

1. **Verify each change independently before handoff.** One verifier per change, and that verifier did not write the code. Run the feature the way a user would and record `PASS`, `PASS+NOTES`, or `FAIL`. Green CI alone is not a verdict. Cloud agents are skipped outside Cursor. Use a Claude Code subagent (`--agents`) or a Grok subagent in its own worktree.
2. **Stop at the first change without `PASS` or `PASS+NOTES`.** A later change waits.
3. **Re-check that the verdict still describes the code.** Compare the verified patch with the current head. When they differ, rerun the checks.
4. **Hand off. Do not land the change.** `/loop` is skipped outside Cursor. Do not merge, do not arm auto-merge, and do not push.

**Reply:** each change's verdict, who produced it, and that the owner still has to merge.
