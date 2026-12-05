#!/usr/bin/env bash
# Check a staged workspace. Usage: factory/check-walk.sh [ROOT]
# ROOT defaults to the current directory. Standard library only.
# Fails when ROOT/AGENTS.md is missing, or when a relative link, an @path
# pointer, an Inputs path, or an Outputs file does not exist.
# An Outputs directory that is not created yet is a warning, not a failure.
set -euo pipefail

if [[ $# -gt 1 ]]; then
  printf 'usage: factory/check-walk.sh [ROOT]\n' >&2
  exit 2
fi

root=$(cd -P "${1:-.}" && pwd)
exec python3 -I - "$root" <<'PY'
import re
import sys
import urllib.parse
from pathlib import Path

root = Path(sys.argv[1])
agents = root / "AGENTS.md"
if not agents.is_file():
    print(f"check-walk: AGENTS.md is missing in {root}")
    sys.exit(1)

LINK = re.compile(r"\[[^\]]*\]\((<[^>]+>|[^)\s]+)\)")
TICK = re.compile(r"`([^`]+)`")
HEADING = re.compile(r"^#{1,6}\s+(.*?)\s*#*\s*$")
AT = re.compile(r"^@(\S+)\s*$")
SKIP_DIRS = {"node_modules"}


def outside_fences(text):
    fence = None
    for line in text.splitlines():
        stripped = line.lstrip()
        if stripped.startswith("```") or stripped.startswith("~~~"):
            mark = stripped[:3]
            fence = None if fence == mark else (fence or mark)
            continue
        if fence is None:
            yield line


def skip_target(target):
    if not target or target.startswith("#") or "{" in target:
        return True
    if re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", target):
        return True
    return False


def clean(raw):
    target = raw.strip()
    if target.startswith("<") and target.endswith(">"):
        target = target[1:-1].strip()
    return urllib.parse.unquote(target.split("#", 1)[0].strip())


def places(md_file, target, from_root):
    found = []
    for base in ((md_file.parent, root) if from_root else (md_file.parent,)):
        path = (base / target).resolve()
        if path not in found:
            found.append(path)
    return found


def is_dir_target(target):
    name = target.rstrip("/").split("/")[-1]
    return target.endswith("/") or "." not in name


def wanted(path):
    if path.name not in {"AGENTS.md", "CONTEXT.md"}:
        return False
    parts = path.relative_to(root).parts[:-1]
    return not any(part.startswith(".") or part in SKIP_DIRS for part in parts)


files = [agents]
files.extend(sorted(path for path in root.rglob("CONTEXT.md") if wanted(path)))
errors = []
warnings = []
seen = set()


def add(bucket, line):
    if line not in seen:
        seen.add(line)
        bucket.append(line)


for path in files:
    rel = path.relative_to(root).as_posix()
    text = path.read_text(encoding="utf-8-sig", errors="replace")
    section = ""
    for line in outside_fences(text):
        heading = HEADING.match(line)
        if heading:
            section = heading.group(1).strip().lower()
            continue
        pointer = AT.match(line.strip())
        if pointer and not re.match(r"^(~|/|[A-Za-z]:)", pointer.group(1)):
            target = clean(pointer.group(1))
            if not skip_target(target):
                if not any(item.exists() for item in places(path, target, False)):
                    add(errors, f"{rel}: missing pointer {target}")
        for match in LINK.finditer(line):
            target = clean(match.group(1))
            if skip_target(target):
                continue
            if not any(item.exists() for item in places(path, target, False)):
                add(errors, f"{rel}: missing link {target}")
        if section not in {"inputs", "outputs"} or not re.match(r"\s*(?:[-*+]|\d+\.)\s", line):
            continue
        for match in TICK.finditer(line):
            target = clean(match.group(1))
            if skip_target(target) or not target:
                continue
            hits = places(path, target, True)
            if any(item.exists() for item in hits):
                continue
            if section == "outputs" and is_dir_target(target):
                add(warnings, f"{rel}: warning: output directory not created yet: {target}")
            elif section == "outputs":
                add(errors, f"{rel}: missing output {target}")
            else:
                add(errors, f"{rel}: missing input {target}")

for line in errors + warnings:
    print(line)
sys.exit(1 if errors else 0)
PY
