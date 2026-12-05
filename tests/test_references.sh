#!/usr/bin/env bash
# Old removed names stay absent. Tracked files other than NOTICE omit outside names.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

old=$(printf '%s%s|%s%s|%s%s|%s%s|%s%s|%s%s' \
  'zazen' 'codes' \
  'software-factory-' 'claude-code-v2' \
  'cjdel' '101' \
  'AI-Project-Harness-' 'Engineering-Manager' \
  'github.com/zazen' 'codes' \
  'github.com/cjdel' '101')
if grep -R -n -E "$old" "$HARNESS" --exclude-dir=.git; then
  fail "old names are still present"
fi
pass "old names: zero matches"

# Each needle is built from fragments so this file does not contain it.
terms=()
terms+=("$(printf '%s%s' 'icm-' 'architect')")
terms+=("$(printf '%s%s' 'Rin' 'Dig')")
terms+=("$(printf '%s%s' 'Cli' 'ef')")
terms+=("$(printf '%s%s' 'Lauren ' 'Tan')")
terms+=("$(printf '%s%s' 'cursor' '/plugins')")
terms+=("$(printf '%s%s' 'ps' 'tack')")
terms+=("$(printf '%s%s' 'Os' 'mani')")
terms+=("$(printf '%s%s' 'addyos' 'mani')")
terms+=("$(printf '%s%s' 'Ultra' 'swarm')")
terms+=("$(printf '%s%s' 'fu' 'bak')")
terms+=("$(printf '%s%s' 'tt-' 'a1i')")
terms+=("$(printf '%s%s' 'arch' 'ify')")
terms+=("$(printf '%s%s' 'lang' 'extract')")
terms+=("$(printf '%s%s' 'agents-' 'cli')")
terms+=("$(printf '%s%s' 'Opti' 'mus')")
terms+=("$(printf '%s%s' 'Ia' 'con')")
terms+=("$(printf '%s%s' 'Arken' 'OS')")
terms+=("$(printf '%s%s' 'Ser' 'ena')")
terms+=("$(printf '%s%s' 'Open' 'Spec')")
terms+=("$(printf '%s%s' 'state' 'chart')")
terms+=("$(printf '%s%s' 'ICM ' 'workspace')")
terms+=("$(printf '%s%s' 'antigravity.' 'google')")
terms+=("$(printf '%s%s' 'code.claude' '.com')")
terms+=("$(printf '%s%s' 'learn.chatgpt' '.com')")

prefixes=()
prefixes+=("$(printf '%s%s%s' 'skills/' 'arch' 'ify')")
prefixes+=("$(printf '%s%s%s' 'skills/' 'icm-' 'architect')")
prefixes+=("$(printf '%s%s%s' 'skills/' 'state' 'chart')")

if ! python3 - "$HARNESS" "${terms[@]}" -- "${prefixes[@]}" <<'PY'
import re
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
argv = sys.argv[2:]
try:
    split = argv.index("--")
except ValueError:
    print("missing -- between terms and prefixes", file=sys.stderr)
    raise SystemExit(1)
terms = argv[:split]
prefixes = argv[split + 1:]
if len(terms) != 24 or len(prefixes) != 3 or any(not item for item in terms + prefixes):
    print(f"expected 24 terms and 3 prefixes, got {len(terms)} and {len(prefixes)}", file=sys.stderr)
    raise SystemExit(1)

# Mode 120000 entries are symlinks (text files on Windows): skip content, keep path check.
staged = subprocess.check_output(["git", "-C", str(root), "ls-files", "-s"], text=True).splitlines()
files = [line.split("\t", 1)[1] for line in staged]
links = {line.split("\t", 1)[1] for line in staged if line.startswith("120000")}
scheme = "https" + "://"
host_re = re.compile(
    re.escape(scheme) + r"(?:[^/\s@]+@)?(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9.-]+)"
)
allowed_hosts = {"w3.org", "json-schema.org", "localhost", "127.0.0.1"}
# Tracked fixtures whose https URLs are example.com or github.com/owner/repo
# placeholders. Empty: the scan found none.
allow_files = set()

def placeholder(host, tail):
    if host in {"example.com", "www.example.com"}:
        return True
    if host == "github.com":
        parts = [part for part in tail.split("/") if part]
        return len(parts) >= 2
    return False

hits = []
for rel in files:
    rel = rel.replace("\\", "/")
    low_rel = rel.lower()
    for prefix in prefixes:
        low_prefix = prefix.lower()
        if low_rel == low_prefix or low_rel.startswith(low_prefix + "/"):
            hits.append(f"path: {rel}")
    path = root / rel
    if rel in links or not path.is_file():
        continue
    data = path.read_bytes()
    if b"\0" in data:
        continue
    text = data.decode("utf-8", errors="replace")
    if rel != "NOTICE":
        for number, line in enumerate(text.splitlines(), 1):
            low = line.lower()
            for term in terms:
                if term.lower() in low:
                    hits.append(f"term {term}: {rel}:{number}: {line.strip()}")
    for match in host_re.finditer(text):
        host = match.group(1).strip("[]").lower().rstrip(".")
        if host in allowed_hosts:
            continue
        end = match.end()
        stop = end
        while stop < len(text) and text[stop] not in " \t\r\n\"'<>)":
            stop += 1
        tail = text[end:stop]
        if rel in allow_files and placeholder(host, tail):
            continue
        hits.append(f"https {host}: {rel}: {match.group(0)}")

if hits:
    print("\n".join(hits), file=sys.stderr)
    raise SystemExit(1)
PY
then
  fail "outside names, foreign https hosts, or removed skill paths"
fi
pass "tracked files omit outside names and foreign https hosts"

[[ -f "$HARNESS/NOTICE" ]] || fail "NOTICE is missing"
grep -q -F 'MIT License' "$HARNESS/NOTICE" || fail "NOTICE is missing the MIT License line"
first_line=$(printf '%s%s%s' 'Copyright (c) 2026 Addy ' 'Os' 'mani')
second_line=$(printf '%s%s%s' 'Copyright (c) 2026 ' 'Fu' 'bak')
grep -q -F -e "$first_line" "$HARNESS/NOTICE" || fail "NOTICE is missing the first copyright line"
grep -q -F -e "$second_line" "$HARNESS/NOTICE" || fail "NOTICE is missing the second copyright line"
[[ ! -e "$HARNESS/skills/CREDITS.md" ]] || fail "skills/CREDITS.md must not exist"
pass "NOTICE has the MIT license and both copyright lines"

echo "ALL PASS"
