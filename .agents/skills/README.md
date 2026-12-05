# Project skills

The canonical tree is `skills/`, led by `skills/factory-mode`. Every folder
here is a relative symlink to `../../skills/<name>`. Tool dirs such as
`.claude/skills/<name>` point at this folder. See
[manager/SKILLS.md](../../manager/SKILLS.md) for routing, provenance,
installation, and adoption in running projects.

Codex reads `.agents/skills/`. Claude Code and Grok read `.claude/skills/`,
which resolves through this tree. Other projects must establish their own
discovery through the adapter. Keep portable frontmatter to `name` and
`description`.
