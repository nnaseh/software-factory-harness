# Project skills

The canonical tree is `skills/`, led by `skills/factory-mode`. The four manager
skills, `project-memory`, `engineering-evidence`, `engineering-reporting`, and
`engineering-change`, live there. Each folder here is a symlink to
`../../skills/<name>`. See [manager/SKILLS.md](../../manager/SKILLS.md) for
routing, provenance, installation, and adoption in running projects.

Codex reads `.agents/skills/`. Claude Code and Grok read `.claude/skills/`,
which is the same tree. Other projects must establish their own discovery
through the adapter. Keep portable frontmatter to `name` and `description`.
