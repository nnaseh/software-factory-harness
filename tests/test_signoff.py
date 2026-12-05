"""signoff.json parses, and decided_by stays empty until a person fills it."""
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
data = json.loads((ROOT / "manager" / "templates" / "signoff.json").read_text(encoding="utf-8"))
assert data["kind"] == "signoff"
assert data["template"] is True
assert data["decided_by"] == ""
assert data["decision"] == ""

spec = importlib.util.spec_from_file_location("verify_manager", ROOT / "tools" / "verify_manager.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
errors = mod.validate_record(data, allow_template=True)
assert errors == [], errors
print("PASS: signoff template parses and decided_by is empty")
