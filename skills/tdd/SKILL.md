---
name: tdd
description: Use when a change needs a failing test before the fix.
---

# Tests first

1. Name the behavior a caller can see.
2. Write one test that fails for that behavior.
3. Change the code until that test passes.
4. Re-run the test and the repo's check command.

A useful test fails when the behavior breaks and stays green when only the structure changes.
