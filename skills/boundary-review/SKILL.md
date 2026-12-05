---
name: boundary-review
description: Use when a security review checks trust boundaries, input, and secrets.
---

# Boundary review

1. Find where outside data enters: requests, files, environment, and tool output.
2. Check that identity and ownership are decided at that edge.
3. Check that input is validated before it reaches a query, a shell, a path, or HTML.
4. Check that secrets, tokens, and private records stay out of logs and replies.

Trust a value only after that check. A comment that excuses a hole is a finding. Fix the hole.
