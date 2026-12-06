"""Check this harness template: hook syntax, in-repo redaction, and the shared gate."""
from pathlib import Path
import json
import os
import platform
import re
import shutil
import subprocess
import sys

try:
    import tomllib
except ImportError:  # Python < 3.11 (macOS system Python is 3.9)
    tomllib = None


def check_toml(text):
    """Tiny TOML check: comments, [tables], and key = value where value is JSON-shaped.
    shortcut: no single-quoted strings, inline comments, or multi-line values; use tomllib on 3.11+."""
    for number, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#") or re.fullmatch(r"\[[A-Za-z0-9_.-]+\]", line):
            continue
        key, sep, value = line.partition("=")
        if not sep or not re.fullmatch(r"[A-Za-z0-9_-]+", key.strip()):
            raise ValueError(f"line {number}: not key = value")
        try:
            json.loads(value.strip())
        except ValueError:
            raise ValueError(f"line {number}: value is not a plain TOML string, number, bool or array")


check_toml('# c\n[t]\nk = ["a", "b"]\nflag = true\n')
for bad in ("[t\n", "k = [\"a\"\n", "just words\n"):
    try:
        check_toml(bad)
        raise AssertionError(f"check_toml accepted {bad!r}")
    except ValueError:
        pass

ROOT = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "factory" / "bin"))
from portable import symlinks_off
bash = shutil.which("bash")
assert bash, "Bash is required"

scripts = [
    ROOT / ".claude/hooks/deny-dangerous.sh",
    ROOT / ".claude/hooks/stop-verify.sh",
    ROOT / ".claude/hooks/redact.sh",
    ROOT / "guards/push-guard.sh",
    ROOT / "guards/pre-push",
    ROOT / "factory/checks.sh",
    ROOT / "factory/check-instruction-files.sh",
    ROOT / "factory/check-patterns.sh",
    ROOT / "factory/check-proof.sh",
    ROOT / "factory/list-pattern-debt.sh",
    ROOT / "factory/promote-lessons.sh",
    ROOT / "factory/metrics.sh",
    ROOT / "factory/swarm-health.sh",
    ROOT / "factory/replay.sh",
    ROOT / "install.sh",
]
for script in scripts:
    subprocess.run([bash, "-n", str(script)], check=True, capture_output=True, text=True)

settings_path = ROOT / ".claude/settings.json"
settings = json.loads(settings_path.read_text(encoding="utf-8"))
settings_text = settings_path.read_text(encoding="utf-8")
assert ".claude/hooks/redact.sh" in settings_text, "PostToolUse must call the in-repo redactor"
assert ".grok/hooks/redact.sh" not in settings_text, "settings must not call a redactor outside the repo"
assert "deny-dangerous.sh" in settings_text
assert "stop-verify.sh" in settings_text
assert "hooks" in settings

grok_toml = (ROOT / ".grok/config.toml").read_text(encoding="utf-8")
if tomllib:
    tomllib.loads(grok_toml)
else:
    check_toml(grok_toml)

verify_lines = [
    line.strip() for line in (ROOT / ".harness-verify").read_text(encoding="utf-8").splitlines()
    if line.strip() and not line.strip().startswith("#")
]
assert verify_lines == ["bash factory/checks.sh"], verify_lines
stop = (ROOT / ".claude/hooks/stop-verify.sh").read_text(encoding="utf-8")
gate = (ROOT / "factory/bin/gate").read_text(encoding="utf-8")
assert "factory/checks.sh" in stop, "stop-verify must run factory/checks.sh"
assert 'FACTORY / "checks.sh"' in gate, "gate must run factory/checks.sh"

deny = (ROOT / ".claude/hooks/deny-dangerous.sh").read_text(encoding="utf-8")
for needle in ("HARNESS_ALLOW_PUSH", "--yolo", "--always-approve", "--dangerously-", "bypassPermissions", "auth.json", "find-", ".env"):
    assert needle in deny, needle

mode = ROOT / "skills" / "factory-mode"
assert (mode / "SKILL.md").is_file() and (mode / "worker.md").is_file()
assert (mode / "playbooks").is_dir()
found = {path.parent.name for path in (ROOT / "skills").glob("*/SKILL.md")}
assert "factory-mode" in found and "factory" in found and len(found) == 21
def same_tree(a, b):
    # every file, not just SKILL.md: a copied skill dir must match the canonical one
    def files(d):  # ignore caches that tests or the OS write into one side only
        return sorted(p.relative_to(d) for p in d.rglob("*")
                      if p.is_file() and "__pycache__" not in p.parts and p.name != ".DS_Store")
    files_a, files_b = files(a), files(b)
    return files_a == files_b and all((a / r).read_bytes() == (b / r).read_bytes() for r in files_a)
def link_ok(link, target, canon):
    # symlink, or git's text-file stand-in, or a copied dir (Windows without symlinks)
    if link.is_symlink():
        return os.readlink(link).replace("\\", "/") == target and link.resolve() == canon.resolve()
    if not (os.name == "nt" or platform.system().startswith(("MINGW", "MSYS", "CYGWIN")) or symlinks_off(link.parent)):
        return False  # off Windows only a real symlink counts, unless git has core.symlinks=false
    if link.is_file():
        return link.read_text().strip().replace("\\", "/") == target
    return link.is_dir() and (link / "SKILL.md").is_file() and same_tree(link, canon)
for name in sorted(found):
    assert link_ok(ROOT / ".agents" / "skills" / name, f"../../skills/{name}", ROOT / "skills" / name), f".agents/skills/{name}"
    assert link_ok(ROOT / ".claude" / "skills" / name, f"../../.agents/skills/{name}", ROOT / "skills" / name), f".claude/skills/{name}"
discovered = ROOT / ".claude" / "skills" / "factory" / "SKILL.md"
canonical = ROOT / "skills" / "factory" / "SKILL.md"
# a text-file link has no SKILL.md under it; link_ok above already checked it
assert not discovered.exists() or discovered.resolve() == canonical.resolve() or discovered.read_bytes() == canonical.read_bytes()
assert "factory-mode/worker.md" in (ROOT / ".claude" / "agents" / "builder.md").read_text(encoding="utf-8")

print("PASS: hook syntax, in-repo redact hook, shared factory/checks.sh gate, and one skill tree.")
