"""Local A2A cards match the schema subset and name no public URL."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
A2A = ROOT / "interop" / "a2a"
CARDS = A2A / "cards"
WORKERS = {"grok", "claude", "codex", "agy"}
errors = []


def type_ok(value, expected):
    if expected == "object":
        return isinstance(value, dict)
    if expected == "array":
        return isinstance(value, list)
    if expected == "string":
        return isinstance(value, str)
    if expected == "boolean":
        return isinstance(value, bool)
    if expected == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if expected == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    return False


def validate(instance, schema, path="$"):
    found = []
    expected = schema.get("type")
    if expected and not type_ok(instance, expected):
        return [f"{path}: expected {expected}"]
    if "enum" in schema and instance not in schema["enum"]:
        found.append(f"{path}: {instance!r} is not in {schema['enum']}")
    if expected == "object" and isinstance(instance, dict):
        for key in schema.get("required") or []:
            if key not in instance:
                found.append(f"{path}: missing {key}")
        props = schema.get("properties") or {}
        for key, sub in props.items():
            if key in instance:
                found.extend(validate(instance[key], sub, f"{path}.{key}"))
    if expected == "array" and isinstance(instance, list) and "items" in schema:
        for index, item in enumerate(instance):
            found.extend(validate(item, schema["items"], f"{path}[{index}]"))
    return found


def walk_strings(value, path, hits):
    if isinstance(value, str):
        low = value.lower()
        if low.startswith("http://") or low.startswith("https://") or "http://" in low or "https://" in low:
            hits.append(path)
    elif isinstance(value, dict):
        for key, item in value.items():
            walk_strings(item, f"{path}.{key}", hits)
    elif isinstance(value, list):
        for index, item in enumerate(value):
            walk_strings(item, f"{path}[{index}]", hits)


schema = json.loads((A2A / "agent-card.schema.json").read_text(encoding="utf-8"))
assert schema.get("$schema") == "https://json-schema.org/draft/2020-12/schema"

roles = {path.stem for path in (ROOT / "manager" / "roles").glob("*.md")}
cards = {path.stem for path in CARDS.glob("*.json")}
if cards != roles | WORKERS:
    errors.append(f"card set {sorted(cards)} != roles {sorted(roles)} plus workers {sorted(WORKERS)}")

for path in sorted(CARDS.glob("*.json")):
    data = json.loads(path.read_text(encoding="utf-8"))
    errors.extend(f"{path.name}: {item}" for item in validate(data, schema))
    hits = []
    walk_strings(data, path.name, hits)
    errors.extend(f"{item}: http URL" for item in hits)
    url = data.get("url")
    if not isinstance(url, str) or not (url.startswith("file:") or url.startswith("stdio:")):
        errors.append(f"{path.name}: url must be file: or stdio:")
    skills = data.get("skills")
    if not isinstance(skills, list) or not skills:
        errors.append(f"{path.name}: skills must be a non-empty array")
    adapter = (data.get("x-harness") or {}).get("adapter")
    if isinstance(adapter, str) and adapter and not (ROOT / adapter).exists():
        errors.append(f"{path.name}: adapter path missing: {adapter}")

agy = json.loads((CARDS / "agy.json").read_text(encoding="utf-8"))
if agy["x-harness"]["permissions"] != "plan":
    errors.append("agy permissions must be plan")

mapping = (A2A / "MAPPING.md").read_text(encoding="utf-8")
readme = (A2A / "README.md").read_text(encoding="utf-8")
for needle in ("task.json", "handoff.json", "evidence.json", "checkpoint.json", "HANDOFF.md", "CONTRACTS.md"):
    if needle not in mapping:
        errors.append(f"MAPPING.md does not name {needle}")
if "/.well-known/agent-card.json" not in readme or "not served" not in readme.lower():
    errors.append("README must say the well-known path is not served")
if "Nothing here is served" not in readme and "nothing here is served" not in readme.lower():
    errors.append("README must say nothing is served")

if errors:
    raise SystemExit("FAIL:\n" + "\n".join(errors))
print(f"PASS: {len(cards)} local agent cards")
