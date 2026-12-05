---
name: interrogate
description: Use when an adversarial review should stress-test a change.
---

# Stress the change

1. State the claim the change makes.
2. Name the input, the state, and the order of calls that would break it.
3. Try that case. Record the command and the result.
4. A claim with no failing attempt is unfinished.

Look for races, empty input, repeated calls, and the path that skips the check.
