"""Every bundled skill has frontmatter, and skill links resolve."""
import os
import platform
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILLS = ROOT / "skills"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "factory" / "bin"))
from portable import symlinks_off
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)\)")
errors = []
count = 0

def frontmatter(text):
    if not text.startswith("---\n"):
        return None
    end = text.find("\n---\n", 4)
    if end < 0:
        return None
    data = {}
    lines = text[4:end].splitlines()
    i = 0
    while i < len(lines):
        line = lines[i]
        if not line.strip() or line[:1] in " \t":
            i += 1
            continue
        if ":" not in line:
            i += 1
            continue
        key, val = line.split(":", 1)
        val = val.strip()
        if val in {">", ">-", "|", "|-"}:
            i += 1
            parts = []
            while i < len(lines) and (not lines[i].strip() or lines[i][:1] in " \t"):
                parts.append(lines[i].strip())
                i += 1
            data[key.strip()] = " ".join(part for part in parts if part)
            continue
        if len(val) >= 2 and val[0] == val[-1] and val[0] in "\"'":
            val = val[1:-1]
        data[key.strip()] = val
        i += 1
    return data

for path in sorted(SKILLS.rglob("SKILL.md")):
    count += 1
    data = frontmatter(path.read_text(encoding="utf-8"))
    folder = path.parent.name
    if not data:
        errors.append(f"{path.relative_to(ROOT)}: missing frontmatter")
        continue
    name = data.get("name", "").strip()
    description = data.get("description", "").strip()
    if not name:
        errors.append(f"{folder}: frontmatter name is empty")
    elif name != folder:
        errors.append(f"{folder}: frontmatter name is {name!r}")
    if not description:
        errors.append(f"{folder}: frontmatter description is empty")

for path in sorted(SKILLS.rglob("*.md")):
    # Starter templates contain workspace-relative paths that only exist after scaffolding.
    if "templates" in path.parts:
        continue
    text = path.read_text(encoding="utf-8")
    for raw in LINK.findall(text):
        target = raw.split("#", 1)[0]
        if not target or target in {"...", "…"} or target.startswith("/"):
            continue
        if re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", target):
            continue
        if "{" in target:
            continue
        dest = (path.parent / target).resolve()
        if dest.exists():
            continue
        errors.append(f"{path.relative_to(ROOT)}: missing skill link {raw}")

BASE = {
    "architect", "attack-the-premise", "blast-radius", "boundary-review",
    "design-review", "engineering-change", "engineering-evidence",
    "engineering-reporting", "experience-review", "factory", "factory-mode",
    "interrogate", "project-memory", "prove-it-works", "repeated-mistakes",
    "runtime-proof", "rust-practices", "structured-extract", "tdd",
    "typescript-practices", "workspace-architect",
}
found = {path.parent.name for path in SKILLS.glob("*/SKILL.md")}
if found != BASE:
    errors.append(
        "skill tree mismatch: missing "
        + ", ".join(sorted(BASE - found))
        + "; unexpected "
        + ", ".join(sorted(found - BASE))
    )

def link_ok(link, target, canon):
    # symlink, or git's text-file stand-in, or a copied dir (Windows without symlinks)
    if link.is_symlink():
        return os.readlink(link).replace("\\", "/") == target and link.resolve() == canon.resolve()
    if not (os.name == "nt" or platform.system().startswith(("MINGW", "MSYS", "CYGWIN")) or symlinks_off(link.parent)):
        return False  # off Windows only a real symlink counts, unless git has core.symlinks=false
    if link.is_file():
        return link.read_text().strip().replace("\\", "/") == target
    return link.is_dir() and (link / "SKILL.md").is_file() and (link / "SKILL.md").read_bytes() == (canon / "SKILL.md").read_bytes()

agents = ROOT / ".agents" / "skills"
claude = ROOT / ".claude" / "skills"
for name in sorted(found):
    if not link_ok(agents / name, f"../../skills/{name}", SKILLS / name):
        errors.append(f".agents/skills/{name} is not a link or copy of skills/{name}")
    if not link_ok(claude / name, f"../../.agents/skills/{name}", SKILLS / name):
        errors.append(f".claude/skills/{name} is not a link or copy of skills/{name}")

print(f"skills: {count}")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("PASS: bundled skill frontmatter, links, and one skill tree")
