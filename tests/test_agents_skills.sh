#!/usr/bin/env bash
# .agents/skills is the tool-neutral skill link tree.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

python3 - "$HARNESS" <<'PY'
import os
import sys
from pathlib import Path

root = Path(sys.argv[1])
skills = root / "skills"
agents = root / ".agents" / "skills"
claude = root / ".claude" / "skills"
names = sorted(
    path.name for path in skills.iterdir()
    if path.is_dir() and (path / "SKILL.md").is_file()
)
assert names, "no skills"
for name in names:
    agent_link = agents / name
    if not agent_link.is_symlink():
        raise SystemExit(f"missing .agents/skills/{name}")
    if os.readlink(agent_link) != f"../../skills/{name}":
        raise SystemExit(f".agents/skills/{name} -> {os.readlink(agent_link)}")
    if agent_link.resolve() != (skills / name).resolve():
        raise SystemExit(f".agents/skills/{name} does not resolve")
    claude_link = claude / name
    if not claude_link.is_symlink():
        raise SystemExit(f"missing .claude/skills/{name}")
    if os.readlink(claude_link) != f"../../.agents/skills/{name}":
        raise SystemExit(f".claude/skills/{name} -> {os.readlink(claude_link)}")
    if claude_link.resolve() != (skills / name).resolve():
        raise SystemExit(f".claude/skills/{name} does not resolve through .agents")
print(f"{len(names)} skill links")
PY
pass "every skills/<name> has an .agents/skills link that resolves"
pass ".claude/skills resolves through .agents"

echo "ALL PASS"
