### Autopilot-stack

Run the Autopilot-full playbook, but do not merge and do not push.

1. Stop when each change is verified at its current head, then hand it to the owner. The label is `factory:needs-human`. Nobody pushes.
2. Stack a branch only when it builds on another branch. Base it on that branch. Do not push the restack.

**Reply:** list each change with its verdict. Nothing was merged and nothing was pushed.
