---
name: runtime-proof
description: Use when a user-visible behavior needs a runtime proof file under proof/.
---

# Runtime proof

1. Name the path a person takes and the command that exercises it.
2. Save the proof as a non-empty file under `proof/`.
3. Record that path in `.harness/feature-map.md`. Read the map through `factory/bin/slice-context`.
4. Run `factory/check-proof.sh` on the path. Do not paste the file into a prompt or a review.

The path is the proof. The contents stay on disk.
