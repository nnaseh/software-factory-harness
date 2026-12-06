#!/usr/bin/env bash
# Old removed names stay absent. Tracked files other than NOTICE omit outside names.
# Tracked files also omit home paths, the local username and git user.name, and any
# term in .harness/reference-denylist.txt or the file named by HARNESS_REFERENCE_DENYLIST.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

old=$(printf '%s%s|%s%s|%s%s|%s%s' \
  'zazen' 'codes' \
  'software-factory-' 'claude-code-v2' \
  'cjdel' '101' \
  'AI-Project-Harness-' 'Engineering-Manager')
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

scanner=$(cat <<'PY'
import getpass
import os
import re
import subprocess
import sys
from pathlib import Path

# Placeholder user names fixtures may use in a home path. Keep short.
GENERIC = {"foo", "bar", "someuser", "you", "username", "runner"}
# Never auto-deny these as the local username or git user.name.
# A common word as the login would flag every file that uses the word.
GENERIC_SELF = GENERIC | {"user", "users", "admin", "root", "test", "tests", "tools", "ubuntu", "owner", "guest",
                          "home", "default", "nobody", "build", "agent", "claude", "codex", "docker", "developer",
                          "dev", "ci", "worker", "jenkins", "vagrant", "pi", "student"}


def self_names(root):
    names = []
    try:
        names.append(getpass.getuser())
    except Exception:
        pass
    try:
        names.append(subprocess.run(["git", "-C", str(root), "config", "user.name"],
                                    capture_output=True, text=True).stdout.strip())
    except OSError:
        pass
    return [n for n in names if len(n) >= 4 and n.lower() not in GENERIC_SELF]


if sys.argv[1] == "--denies":
    # Exit 0 when the scan would deny this name as the local user. Prints nothing.
    raise SystemExit(0 if sys.argv[2] in self_names(".") else 1)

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


def denylist():
    sources = [root / ".harness" / "reference-denylist.txt"]
    extra = os.environ.get("HARNESS_REFERENCE_DENYLIST")
    if extra:
        sources.append(Path(extra))
    out = []
    for src in sources:
        try:
            lines = src.read_text(encoding="utf-8").splitlines()
        except FileNotFoundError:
            if src != sources[0]:
                print(f"HARNESS_REFERENCE_DENYLIST file not found: {src}", file=sys.stderr)
                raise SystemExit(1)
            continue
        out += [ln.strip() for ln in lines if ln.strip() and not ln.strip().startswith("#")]
    return out


names = [re.compile(r"(?<![A-Za-z0-9])" + re.escape(n) + r"(?![A-Za-z0-9])", re.I)
         for n in denylist() + self_names(root)]
# An absolute home path: starts a token, optionally after C:, /c or /cygdrive/c.
home_re = re.compile(
    r"(?:^|(?<=[\s\"'\x60(=,:\[]))(?:[A-Za-z]:|/cygdrive/[A-Za-z]|/[A-Za-z](?=[\\/]))?"
    r"[\\/]+(?:users|home)[\\/]+([A-Za-z0-9][A-Za-z0-9._~-]*)", re.I)


def generic_home(name):
    # someuser.name counts as someuser; an 8.3 short name SOMEUS~1 as any generic it abbreviates.
    base = name.lower().split(".")[0]
    if "~" in base:
        base = base.split("~")[0]
        return any(g.startswith(base) for g in GENERIC)
    return base in GENERIC
tilde_re = re.compile(r"~[\\/][A-Za-z0-9_]")

# -z keeps non-ASCII paths unquoted. Mode 120000 entries are symlinks
# (text files on Windows): skip content, keep path check.
staged = subprocess.check_output(["git", "-C", str(root), "ls-files", "-s", "-z"]).split(b"\0")
entries = [(e.split(b"\t", 1)[0], os.fsdecode(e.split(b"\t", 1)[1])) for e in staged if e]
files = [rel for _, rel in entries]
links = {rel for mode, rel in entries if mode.startswith(b"120000")}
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
    if any(rx.search(rel) for rx in names):
        hits.append(f"name in path: {rel}")
    path = root / rel
    if rel in links or not path.is_file():
        continue
    data = path.read_bytes()
    if b"\0" in data:
        continue
    text = data.decode("utf-8", errors="replace")
    for number, line in enumerate(text.splitlines(), 1):
        low = line.lower()
        if rel != "NOTICE":
            for term in terms:
                if term.lower() in low:
                    hits.append(f"term {term}: {rel}:{number}: {line.strip()}")
        for match in home_re.finditer(line):
            if not generic_home(match.group(1)):
                hits.append(f"home path: {rel}:{number}")
        if tilde_re.search(line):
            hits.append(f"home path: {rel}:{number}")
        if any(rx.search(line) for rx in names):
            # Do not echo the line: it holds the name.
            hits.append(f"denied name: {rel}:{number}")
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
)

scan() { python3 -c "$scanner" "$1" "${terms[@]}" -- "${prefixes[@]}"; }

# Self-test: each class is caught in a temp git repo.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/factory-harness-refs.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# fixture LABEL REL CONTENT: a temp repo with one staged file.
fixture() {
  local d="$tmp/$1"
  git init -q "$d"
  git -C "$d" config core.autocrlf false
  git -C "$d" config user.name "Fixture Person"
  mkdir -p "$(dirname "$d/$2")"
  printf '%s\n' "$3" > "$d/$2"
  git -C "$d" add -- "$2"
}
expect_caught() {
  if scan "$tmp/$1" >/dev/null 2>&1; then
    fail "self-test: $1 was not caught"
  fi
}

# Home-path fixtures are split by a variable so this file does not match its own scan.
U=Users H=home T='~'
fixture clean docs/a.md "Paths: /$U/someuser/x /$H/runner/work C:\\$U\\USERNAME\\x $T/.config/tool
C:\\$U\\SOMEUS~1\\x C:\\$U\\someuser.name\\x /c/$U/foo proof/baseline/$H/desktop.png"
scan "$tmp/clean" || fail "self-test: generic placeholders were flagged"

fixture mac docs/a.md "cd /$U/fixtureperson/projects/x"
expect_caught mac
fixture linux docs/a.md "cd /$H/fixtureperson/x"
expect_caught linux
fixture windows docs/a.py "temp = \"C:\\\\$U\\\\fixtureperson\\\\AppData\""
expect_caught windows
fixture shortname docs/a.md "temp=C:\\$U\\FIXTUR~1\\AppData"
expect_caught shortname
fixture gitbash docs/a.sh "cd /c/$U/fixtureperson/x"
expect_caught gitbash
fixture tilde docs/a.md "run $T/FixtureProjects/tool/install.sh"
expect_caught tilde
fixture gitname docs/a.md 'Reviewed by Fixture Person.'
expect_caught gitname

me=$(id -un 2>/dev/null || true)
if [[ -n "$me" ]] && python3 -c "$scanner" --denies "$me"; then
  fixture osuser docs/a.md "owner: $me"
  expect_caught osuser
  pass "self-test: local username caught"
else
  pass "self-test: local username is generic or short; not auto-denied"
fi
# getpass reads the login from these variables first.
for word in tools tests Claude docker; do
  if LOGNAME=$word USER=$word LNAME=$word USERNAME=$word python3 -c "$scanner" --denies "$word"; then
    fail "self-test: common-word login $word would be auto-denied"
  fi
done
LOGNAME=fixtureperson USER=fixtureperson LNAME=fixtureperson USERNAME=fixtureperson python3 -c "$scanner" --denies fixtureperson \
  || fail "self-test: a real-looking login was not auto-denied"
pass "self-test: a common-word login is not auto-denied; a real one is"

fixture tracked docs/a.md 'Thanks to Quuxley Zorbington.'
mkdir -p "$tmp/tracked/.harness"
printf '# one term per line\nQuuxley Zorbington\n' > "$tmp/tracked/.harness/reference-denylist.txt"
expect_caught tracked
# A first name in an agent file under .claude/ is caught through the tracked template.
fixture claudeagent .claude/agents/approver.md 'Quuxley harness override: you never merge.'
scan "$tmp/claudeagent" || fail "self-test: claudeagent flagged without a denylist"
mkdir -p "$tmp/claudeagent/.harness"
printf 'Quuxley\n' > "$tmp/claudeagent/.harness/reference-denylist.txt"
expect_caught claudeagent
fixture envlist docs/a.md 'Thanks to Quuxley Zorbington.'
scan "$tmp/envlist" || fail "self-test: envlist flagged without a denylist"
printf 'Quuxley Zorbington\n' > "$tmp/deny.txt"
HARNESS_REFERENCE_DENYLIST="$tmp/deny.txt" expect_caught envlist
if HARNESS_REFERENCE_DENYLIST="$tmp/missing.txt" scan "$tmp/clean" >/dev/null 2>&1; then
  fail "self-test: a missing HARNESS_REFERENCE_DENYLIST file was ignored"
fi

fixture nonascii "docs/notes-caf$(printf '\303\251').md" "cd /$H/fixtureperson/x"
expect_caught nonascii
pass "self-test: home paths, git user.name, denylist and non-ASCII paths caught"

if ! scan "$HARNESS"; then
  fail "outside names, home paths, denied names, foreign https hosts, or removed skill paths"
fi
pass "tracked files omit outside names, home paths, denied names and foreign https hosts"

[[ -f "$HARNESS/NOTICE" ]] || fail "NOTICE is missing"
grep -q -F 'MIT License' "$HARNESS/NOTICE" || fail "NOTICE is missing the MIT License line"
first_line=$(printf '%s%s%s' 'Copyright (c) 2026 Addy ' 'Os' 'mani')
second_line=$(printf '%s%s%s' 'Copyright (c) 2026 ' 'Fu' 'bak')
grep -q -F -e "$first_line" "$HARNESS/NOTICE" || fail "NOTICE is missing the first copyright line"
grep -q -F -e "$second_line" "$HARNESS/NOTICE" || fail "NOTICE is missing the second copyright line"
[[ ! -e "$HARNESS/skills/CREDITS.md" ]] || fail "skills/CREDITS.md must not exist"
pass "NOTICE has the MIT license and both copyright lines"

echo "ALL PASS"
