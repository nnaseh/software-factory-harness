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
    "architect", "archify", "icm-architect", "arena", "automate-me", "benchmark-checklist", "blast-radius", "bro",
    "correct", "create-formal-verification-skill", "create-verification-skill",
    "factory-help", "factory-mode", "factory-setup", "figure-it-out", "how",
    "in-your-own-words", "interrogate", "ketchup-video", "ketchup",
    "maintain-formal-verification-skill", "maintain-verification-skill", "make-bot-ui",
    "no-comments", "principle-attack-the-premise", "principle-boundary-discipline",
    "principle-build-the-lever", "principle-encode-lessons-in-structure",
    "principle-exhaust-the-design-space", "principle-experience-first",
    "principle-explain-the-number", "principle-fix-root-causes",
    "principle-foundational-thinking", "principle-guard-the-context-window",
    "principle-laziness-protocol", "principle-make-operations-idempotent",
    "principle-migrate-callers-then-delete-legacy-apis", "principle-minimize-reader-load",
    "principle-model-the-domain", "principle-never-block-on-the-human",
    "principle-outcome-oriented-execution", "principle-prove-it-works",
    "principle-redesign-from-first-principles",
    "principle-separate-before-serializing-shared-state",
    "principle-sequence-verifiable-units", "principle-subtract-before-you-add",
    "principle-test-behavior-not-implementation", "principle-type-system-discipline",
    "recall", "reflect", "sharpen", "show-me-your-work", "statechart", "structured-extract", "swarm", "tdd",
    "teach", "technical-writing", "typescript-best-practices", "unslop", "why",
}
HARNESS_SKILLS = {
    "factory", "project-memory", "engineering-evidence", "engineering-reporting",
    "engineering-change",
}
found = {path.parent.name for path in SKILLS.glob("*/SKILL.md")}
if found != BASE | HARNESS_SKILLS:
    errors.append(
        "skill tree mismatch: missing "
        + ", ".join(sorted((BASE | HARNESS_SKILLS) - found))
        + "; unexpected "
        + ", ".join(sorted(found - BASE - HARNESS_SKILLS))
    )

def same_tree(link, canonical):
    return link.is_symlink() and link.resolve() == canonical.resolve()

agents = ROOT / ".agents" / "skills"
claude = ROOT / ".claude" / "skills"
for name in sorted(found):
    agent_link = agents / name
    if not same_tree(agent_link, SKILLS / name):
        errors.append(f".agents/skills/{name} is not a symlink to skills/{name}")
    else:
        target = agent_link.readlink()
        if str(target) != f"../../skills/{name}":
            errors.append(f".agents/skills/{name} target is {target}")
    claude_link = claude / name
    if not claude_link.is_symlink():
        errors.append(f".claude/skills/{name} is not a symlink")
        continue
    if str(claude_link.readlink()) != f"../../.agents/skills/{name}":
        errors.append(f".claude/skills/{name} does not point through .agents/skills")
    if not same_tree(claude_link, SKILLS / name):
        errors.append(f".claude/skills/{name} does not resolve to skills/{name}")

print(f"skills: {count}")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("PASS: bundled skill frontmatter, links, and one skill tree")
