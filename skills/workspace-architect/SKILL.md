---
name: workspace-architect
description: Use when designing a workspace, a stage contract, or a CONTEXT.md.
---

# Workspace architect

Design a staged workspace as folders a person can walk in order.

- The root `AGENTS.md` is at most 50 lines. It names each stage and links to it.
- One folder per stage. Start the folder name with the stage order.
- Each stage has a `CONTEXT.md`. That file is the stage contract. It has three sections: Inputs, Process, Outputs.
- Copy [templates/CONTEXT.md](templates/CONTEXT.md) into the stage and fill it in.
- Inputs lists what the stage reads. Process lists the steps. Outputs lists what it writes.
- Run `factory/check-walk.sh` after every step you add, and fix links before moving on.

A link, an `@path` pointer, and a backticked input must name a file or folder that exists. An output directory may appear only after the stage runs. The checker warns until that directory exists.
