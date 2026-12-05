---
name: blast-radius
description: Use when you need the diff risk of a change and what it can break.
---

# Blast radius

1. List the files and the callers the diff touches.
2. Name the shared state, the public surface, and the data that moves.
3. Say what a wrong change would do to each caller.
4. Name the check that would catch that failure.

Keep the change inside the smallest set of files that meets the bar.
