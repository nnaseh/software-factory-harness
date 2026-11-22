### Opening a PR

Work from a git worktree. Keep unrelated work out of it. Rebase into small commits only on a branch the owner has not shared. Run the **unslop** skill and **no-comments** over the diff before commit.

Title: `type(scope): subject`. Body under 40 lines with these headings, dropping empty ones: `## Why`, `## What changed`, `## Scope`, `## Tradeoffs`, `## Blast Radius`, `## Verification`.

Do not push. Do not merge. The factory builder opens a draft pull request only when the owner has already allowed that push. This playbook does not push and does not mark a pull request ready.
