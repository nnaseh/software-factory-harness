"""Every bundled skill has frontmatter, and skill links resolve."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILLS = ROOT / "skills"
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
    text = path.read_text(encoding="utf-8")
    for raw in LINK.findall(text):
        target = raw.split("#", 1)[0]
        if not target or re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", target):
            continue
        dest = (path.parent / target).resolve()
        if dest.exists():
            continue
        errors.append(f"{path.relative_to(ROOT)}: missing skill link {raw}")

print(f"skills: {count}")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("PASS: bundled skill frontmatter and links")
