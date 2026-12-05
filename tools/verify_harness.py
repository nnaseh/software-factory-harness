"""Check this harness template: hook syntax, in-repo redaction, and the shared gate."""
from pathlib import Path
import json
import shutil
import subprocess
import tomllib

ROOT = Path(__file__).resolve().parent.parent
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

tomllib.loads((ROOT / ".grok/config.toml").read_text(encoding="utf-8"))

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
assert "factory-mode" in found and "factory" in found and "archify" not in found and len(found) == 19
for name in sorted(found):
    agent_link = ROOT / ".agents" / "skills" / name
    assert agent_link.is_symlink(), f".agents/skills/{name} must be a symlink"
    assert str(agent_link.readlink()) == f"../../skills/{name}", name
    assert agent_link.resolve() == (ROOT / "skills" / name).resolve(), name
    claude_link = ROOT / ".claude" / "skills" / name
    assert claude_link.is_symlink(), f".claude/skills/{name} must be a symlink"
    assert str(claude_link.readlink()) == f"../../.agents/skills/{name}", name
    assert claude_link.resolve() == (ROOT / "skills" / name).resolve(), name
discovered = ROOT / ".claude" / "skills" / "factory" / "SKILL.md"
canonical = ROOT / "skills" / "factory" / "SKILL.md"
assert discovered.resolve() == canonical.resolve()
assert "factory-mode/worker.md" in (ROOT / ".claude" / "agents" / "builder.md").read_text(encoding="utf-8")

print("PASS: hook syntax, in-repo redact hook, shared factory/checks.sh gate, and one skill tree.")
