"""tools/verify_harness.py: a copied skill dir must match in every file, and the
TOML check runs on Python older than 3.11. Temp fixtures only."""
import ast
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "tools" / "verify_harness.py"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "factory" / "bin"))
from portable import symlinks_off  # noqa: E402

# Load only the helper functions, not the checks that run on import.
tree = ast.parse(SCRIPT.read_text(encoding="utf-8"))
wanted = {"same_tree", "link_ok", "check_toml"}
funcs = [node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name in wanted]
assert {f.name for f in funcs} == wanted, [f.name for f in funcs]
import json, re  # noqa: E401,E402  used by the loaded helpers
ns = {"os": os, "platform": platform, "symlinks_off": symlinks_off, "json": json, "re": re}
exec(compile(ast.Module(body=funcs, type_ignores=[]), str(SCRIPT), "exec"), ns)

tmp = Path(tempfile.mkdtemp(prefix="factory-harness-verify."))
try:
    subprocess.run(["git", "init", "-q", str(tmp)], check=True)
    subprocess.run(["git", "-C", str(tmp), "config", "core.symlinks", "false"], check=True)
    canon = tmp / "skills" / "demo"
    canon.mkdir(parents=True)
    (canon / "SKILL.md").write_text("# Demo\n", encoding="utf-8")
    (canon / "notes.md").write_text("one\n", encoding="utf-8")
    copy = tmp / ".agents" / "skills" / "demo"
    shutil.copytree(canon, copy)
    (canon / "__pycache__").mkdir()
    (canon / "__pycache__" / "x.pyc").write_bytes(b"cache")
    assert ns["link_ok"](copy, "../../skills/demo", canon), "identical copy rejected"
    (copy / "notes.md").write_text("drifted\n", encoding="utf-8")
    assert not ns["link_ok"](copy, "../../skills/demo", canon), "drift in a non-SKILL.md file passed"
    (copy / "notes.md").write_text("one\n", encoding="utf-8")
    (copy / "extra.md").write_text("x\n", encoding="utf-8")
    assert not ns["link_ok"](copy, "../../skills/demo", canon), "an extra copied file passed"
    print("PASS: copied skill dir is compared file by file")
finally:
    shutil.rmtree(tmp, ignore_errors=True)

ns["check_toml"]((ROOT / ".grok" / "config.toml").read_text(encoding="utf-8"))
for bad in ("[t\n", "k = [\"a\"\n", "words only\n"):
    try:
        ns["check_toml"](bad)
        raise AssertionError(f"check_toml accepted {bad!r}")
    except ValueError:
        pass
print("PASS: TOML fallback accepts the repo file and rejects broken TOML")

# Run the whole script under an older system Python when one is present.
old = Path("/usr/bin/python3")
if old.is_file():
    # Test-run it first: a stub (e.g. no command line tools installed) is a file that does not run.
    try:
        ver = subprocess.run([str(old), "-c", "import sys; print(sys.version_info[:2] >= (3, 11))"],
                             capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        ver = None
    if ver is None or ver.returncode != 0 or ver.stdout.strip() not in ("True", "False"):
        print("SKIP: /usr/bin/python3 does not run")
    elif ver.stdout.strip() == "True":
        print("SKIP: /usr/bin/python3 is 3.11 or newer")
    else:
        res = subprocess.run([str(old), str(SCRIPT)], capture_output=True, text=True)
        assert res.returncode == 0, res.stderr
        print("PASS: verify_harness.py runs on Python < 3.11")
else:
    print("SKIP: no /usr/bin/python3")
print("ALL PASS")
