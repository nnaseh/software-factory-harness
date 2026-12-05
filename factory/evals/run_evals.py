#!/usr/bin/env python3
"""Run local eval cases. Stdlib only. No network and no shell."""

import argparse
import json
import shlex
import subprocess
import sys
from pathlib import Path

ALLOWED = {"bash", "python3", "rg", "test"}
BANNED_WORDS = {
    "curl", "wget", "ssh", "scp", "nc", "ncat", "telnet", "ftp",
    "pip", "npm", "agy", "ollama",
}
OPERATORS = {";", "|", "&", "&&", "||", ">", ">>", "<", "<<"}
HERE = Path(__file__).resolve().parent
DEFAULT_ROOT = HERE.parents[1]


def die(msg, code=1):
    print(f"eval: {msg}", file=sys.stderr)
    raise SystemExit(code)


def unquoted_operator(command):
    quote = ""
    i = 0
    while i < len(command):
        ch = command[i]
        if quote:
            if ch == quote:
                quote = ""
            i += 1
            continue
        if ch in {"'", '"'}:
            quote = ch
            i += 1
            continue
        if command.startswith("$(", i) or command.startswith("${", i) or ch == "`":
            return True
        if ch in {"|", "&", ";", ">", "<"}:
            return True
        i += 1
    return False


def path_inside(root, token):
    if token.startswith("-") or ("/" not in token and token not in {".", ".."}):
        return True
    candidate = Path(token)
    if not candidate.is_absolute():
        candidate = root / candidate
    try:
        resolved = candidate.resolve()
        base = root.resolve()
    except OSError:
        return False
    return resolved == base or base in resolved.parents


def command_error(root, command):
    if not isinstance(command, str) or not command.strip():
        return "command is empty"
    if "://" in command or unquoted_operator(command) or ".." in command.split():
        return "banned command"
    try:
        argv = shlex.split(command)
    except ValueError as exc:
        return f"command could not be parsed: {exc}"
    if not argv or argv[0] not in ALLOWED:
        return "banned command"
    if any(token in OPERATORS or token in BANNED_WORDS for token in argv):
        return "banned command"
    for token in argv:
        if "://" in token or ".." in token.split("/") or token.startswith("~"):
            return "banned command"
        if not path_inside(root, token):
            return "banned command"
    return None


def load_case(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return None, f"{path.name}: {exc}"
    if not isinstance(data, dict):
        return None, f"{path.name}: case must be an object"
    expect = data.get("expect")
    if not isinstance(data.get("id"), str) or not data["id"].strip():
        return None, f"{path.name}: id must be a string"
    if not isinstance(data.get("description"), str):
        return None, f"{path.name}: description must be a string"
    if not isinstance(expect, dict):
        return None, f"{path.name}: expect must be an object"
    code = expect.get("exit_code")
    contains = expect.get("stdout_contains")
    if isinstance(code, bool) or not isinstance(code, int):
        return None, f"{path.name}: exit_code must be an integer"
    if not isinstance(contains, list) or not all(isinstance(item, str) for item in contains):
        return None, f"{path.name}: stdout_contains must be an array of strings"
    return data, None


def run_case(root, case):
    reason = command_error(root, case["command"])
    if reason:
        return False, reason
    argv = shlex.split(case["command"])
    try:
        result = subprocess.run(
            argv,
            cwd=root,
            capture_output=True,
            text=True,
            timeout=30,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)
    expect = case["expect"]
    if result.returncode != expect["exit_code"]:
        return False, f"exit {result.returncode}, expected {expect['exit_code']}"
    for needle in expect["stdout_contains"]:
        if needle not in result.stdout:
            return False, f"stdout missing {needle!r}"
    return True, "ok"


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", action="store_true", help="print counts only and exit 0")
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    parser.add_argument("--cases", type=Path)
    args = parser.parse_args(argv)
    root = args.root.resolve()
    cases_dir = args.cases.resolve() if args.cases else root / "factory" / "evals" / "cases"
    paths = sorted(cases_dir.glob("*.json")) if cases_dir.is_dir() else []
    if not paths:
        if args.count:
            print("eval_cases: 0")
            print("eval_pass: 0")
            print("eval_fail: 0")
            return 0
        die(f"no cases in {cases_dir}")
    failed = 0
    for path in paths:
        case, err = load_case(path)
        if err:
            failed += 1
            if not args.count:
                print(f"FAIL {path.name}: {err}")
            continue
        ok, detail = run_case(root, case)
        if not ok:
            failed += 1
        if not args.count:
            state = "PASS" if ok else "FAIL"
            print(f"{state} {case['id']}: {detail}")
    if args.count:
        print(f"eval_cases: {len(paths)}")
        print(f"eval_pass: {len(paths) - failed}")
        print(f"eval_fail: {failed}")
        return 0
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
