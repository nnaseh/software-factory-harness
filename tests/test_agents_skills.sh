#!/usr/bin/env bash
# .agents/skills is the tool-neutral skill link tree.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

python3 - "$HARNESS" <<'PY'
import os
import platform
import sys
from pathlib import Path

root = Path(sys.argv[1])
sys.dont_write_bytecode = True
sys.path.insert(0, str(root / "factory" / "bin"))
from portable import symlinks_off
skills = root / "skills"
agents = root / ".agents" / "skills"
claude = root / ".claude" / "skills"
names = sorted(
    path.name for path in skills.iterdir()
    if path.is_dir() and (path / "SKILL.md").is_file()
)
assert names, "no skills"
def link_ok(link, target, canon):
    # symlink, or git's text-file stand-in, or a copied dir (Windows without symlinks)
    if link.is_symlink():
        return os.readlink(link).replace("\\", "/") == target and link.resolve() == canon.resolve()
    if not (os.name == "nt" or platform.system().startswith(("MINGW", "MSYS", "CYGWIN")) or symlinks_off(link.parent)):
        return False  # off Windows only a real symlink counts, unless git has core.symlinks=false
    if link.is_file():
        return link.read_text().strip().replace("\\", "/") == target
    return link.is_dir() and (link / "SKILL.md").is_file() and (link / "SKILL.md").read_bytes() == (canon / "SKILL.md").read_bytes()
for name in names:
    if not link_ok(agents / name, f"../../skills/{name}", skills / name):
        raise SystemExit(f".agents/skills/{name} is not a link or copy of skills/{name}")
    if not link_ok(claude / name, f"../../.agents/skills/{name}", skills / name):
        raise SystemExit(f".claude/skills/{name} is not a link or copy of skills/{name}")
print(f"{len(names)} skill links")
PY
pass "every skills/<name> has an .agents/skills link that resolves"
pass ".claude/skills resolves through .agents"

echo "ALL PASS"
