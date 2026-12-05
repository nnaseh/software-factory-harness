---
name: repeated-mistakes
description: Use when the same mistake shows up again in this repo.
---

# Repeated mistakes

1. Find the earlier finding with the same cause.
2. Turn it into a check: a test, a lint, or a banned pattern. Prose is the last place.
3. Point the check's failure text at the fix.
4. Run the check once so the next repeat fails in the tool, not in review.

`factory/promote-lessons.sh` lists a finding id seen twice.
