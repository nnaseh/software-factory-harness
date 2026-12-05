---
name: typescript-practices
description: Use when editing TypeScript, including a .ts or .tsx file.
---

# TypeScript practices

1. Parse outside data at the boundary. Do not cast it into a trusted type.
2. Make an illegal combination unrepresentable when the type can say it.
3. Keep public signatures small. Name the data the function owns.
4. Prefer a narrow type at the edge and a plain type inside.

Match the types already in the file. Do not add a wrapper that has one caller.
