#!/usr/bin/env bash
# Every tracked shell script must run under bash 3.2 (the macOS /bin/bash).
# (a) grep for bash 4+ features, (b) /bin/bash -n when /bin/bash is 3.x,
# (c) self-check that the matcher still catches planted bashisms.
# BASH32_ROOT points the test at another tree (for example a HEAD export).
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
ROOT="${BASH32_ROOT:-$HARNESS}"
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-bash32.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# list ROOT: tracked shell scripts, one relative path per line.
# scan ROOT FILE...: one "file:line: feature: text" per bash 4+ use; exit 1 on any.
matcher() {
  python3 - "$@" <<'PY'
import os, re, subprocess, sys

# The one pattern table. Comments and heredoc bodies are not scanned.
PATTERNS = [
    ("associative array or declare -g", r"\b(?:declare|local|typeset)\s+-[a-zA-Z]*[Ag]"),
    ("nameref", r"\b(?:declare|local|typeset)\s+-[a-zA-Z]*n\b"),
    ("mapfile/readarray", r"(?:^|[\s;&|(`])(?:mapfile|readarray)\b"),
    ("case modification", r"\$\{[#!]?\w+(?:\[[^]]*\])?(?:,,|\^\^|,|\^)"),
    ("parameter transform", r"\$\{[#!]?\w+(?:\[[^]]*\])?@[QEPAaKkUuL]\}"),
    ("negative array index", r"\$\{!?\w+\[\s*-\s*\d+\s*\]"),
    ("negative substring length", r"\$\{\w+:\s*\d+:\s*-\d+\}"),
    ("&>> redirect", r"&>>"),
    ("|& pipe", r"(?<!\|)\|&"),
    ("coproc", r"(?:^|[\s;&|(])coproc\b"),
    ("-v variable test", r"(?:\[\[?|\btest)\s+-v\s"),
    ("wait -n", r"\bwait\s+-n\b"),
    ("printf %(...)T", r"\bprintf\b.*%\([^)]*\)T"),
    ("globstar", r"\bshopt\s+-s\b.*\bglobstar\b"),
    ("bash 4+ variable", r"\$\{?(?:EPOCHSECONDS|EPOCHREALTIME|BASH_ARGV0)\b"),
    ("case ;;& or ;& terminator", r";;&|(?<!;);&\s*$"),
    ("read -t fraction", r"\bread\b[^|;&]*\s-t\s*\d*\.\d"),
    ("brace range step", r"\{-?\d+\.\.-?\d+\.\.-?\d+\}"),
]
COMPILED = [(name, re.compile(rx)) for name, rx in PATTERNS]
SHEBANG = re.compile(r"^#!.*(?:/|env\s+)(?:ba)?sh\b")
HEREDOC = re.compile(r"(?<!<)<<-?\s*(['\"]?)([A-Za-z_][A-Za-z_0-9]*)\1")


def clean_rel(rel):
    # git and Windows Python text mode leave a trailing CR on each path.
    return rel.rstrip("\r")


def tracked(root):
    try:
        out = subprocess.run(["git", "-C", root, "ls-files", "--cached", "--others", "--exclude-standard"], capture_output=True, text=True, check=True).stdout
        return [clean_rel(p) for p in out.splitlines() if clean_rel(p)]
    except (OSError, subprocess.CalledProcessError):
        found = []
        for base, dirs, files in os.walk(root):
            dirs[:] = [d for d in dirs if d != ".git"]
            found += [os.path.relpath(os.path.join(base, f), root).replace(os.sep, "/") for f in files]
        return sorted(clean_rel(p) for p in found if clean_rel(p))


def is_shell(path):
    if os.path.islink(path) or not os.path.isfile(path):
        return False
    if path.endswith(".sh"):
        return True
    with open(path, "rb") as fh:
        first = fh.readline(200).decode("utf-8", "replace")
    return bool(SHEBANG.match(first))


def scan(root, rel):
    hits = []
    end = None
    with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
        lines = fh.read().splitlines()
    for no, raw in enumerate(lines, 1):
        line = raw.rstrip("\r")
        if end is not None:
            if line.strip() == end:
                end = None
            continue
        if line.lstrip().startswith("#"):
            continue
        for name, rx in COMPILED:
            if rx.search(line):
                hits.append("%s:%d: %s: %s" % (rel, no, name, line.strip()))
        doc = HEREDOC.search(line)
        if doc:
            end = doc.group(2)
    return hits


mode, root = sys.argv[1], sys.argv[2]
if mode == "list":
    for rel in tracked(root):
        if is_shell(os.path.join(root, rel)):
            print(rel)
    sys.exit(0)
hits = []
for rel in sys.argv[3:]:
    rel = clean_rel(rel)
    if rel:
        hits += scan(root, rel)
for hit in hits:
    print(hit)
sys.exit(1 if hits else 0)
PY
}

# (c) Self-check first, so a matcher that rots into matching nothing fails loudly.
plant="$tmp/plant"
mkdir -p "$plant"
i=0
while IFS= read -r snippet; do
  i=$((i + 1))
  printf '#!/usr/bin/env bash\n%s\n' "$snippet" >"$plant/bad$i.sh"
done <<'EOF'
declare -A seen=()
local -A map
typeset -A t
declare -g x=1
local -n ref=x
mapfile -t lines < f
readarray -t lines < f
echo "${name,,}"
echo "${name^^}"
echo "${name^}"
echo "${name,}"
echo "${name@Q}"
echo "${arr[-1]}"
echo "${s:0:-1}"
cmd &>> log
cmd |& tee log
coproc worker { cat; }
[[ -v name ]] && echo set
test -v name
wait -n
printf '%(%F)T\n' -1
shopt -s globstar
echo "$EPOCHSECONDS"
echo "$EPOCHREALTIME"
echo "$BASH_ARGV0"
  a) echo a ;;&
  b) echo b ;&
read -t 0.5 line
echo {1..9..2}
EOF
planted=$i
set +e
plant_out=$(matcher scan "$plant" $(cd "$plant" && ls) 2>&1)
set -e
n=1
while [[ "$n" -le "$planted" ]]; do
  grep -q "^bad$n.sh:2: " <<<"$plant_out" || fail "matcher missed planted snippet $n: $(sed -n 2p "$plant/bad$n.sh")"
  n=$((n + 1))
done
pass "matcher catches all $planted planted bash 4+ snippets"

cat >"$plant/clean.sh" <<'EOF'
#!/usr/bin/env bash
# declare -A in a comment is fine, so is mapfile here
python3 - <<'PY'
import sys
print("${x,,} mapfile declare -A |& &>>")
PY
out=$(grep -c x <<<"$1")
echo $((1 << 3)) "${#arr[@]}" "${arr[@]+"${arr[@]}"}" "${v:-a,b}" "${v//,/ }" "${v#^}"
case $1 in a) echo a ;; esac
read -r -t 5 line || true
EOF
set +e
clean_out=$(matcher scan "$plant" clean.sh 2>&1)
clean_code=$?
set -e
[[ "$clean_code" -eq 0 ]] || fail "matcher flagged bash 3.2 code: $clean_out"
pass "matcher ignores comments, heredoc bodies and bash 3.2 syntax"

# (a) Scan every tracked shell script.
# Windows Python writes the list with a trailing CR. Strip it before the scanner opens each path.
matcher list "$ROOT" | tr -d '\r' >"$tmp/scripts.txt"
scripts=0
while IFS= read -r rel; do scripts=$((scripts + 1)); done <"$tmp/scripts.txt"
[[ "$scripts" -gt 0 ]] || fail "no shell scripts found under $ROOT"
set +e
scan_out=$(matcher scan "$ROOT" $(cat "$tmp/scripts.txt") 2>&1)
scan_code=$?
set -e
if [[ "$scan_code" -ne 0 ]]; then
  printf '%s\n' "$scan_out" >&2
  fail "bash 4+ features in $(grep -c . <<<"$scan_out") place(s) across $scripts scripts"
fi
pass "no bash 4+ features in $scripts tracked or new shell scripts"

# (b) Syntax-check each one with /bin/bash when it is 3.x.
if [[ -x /bin/bash ]] && [[ "$(/bin/bash -c 'echo "${BASH_VERSINFO[0]}"')" == "3" ]]; then
  version=$(/bin/bash -c 'echo "$BASH_VERSION"')
  bad=0
  while IFS= read -r rel; do
    if ! err=$(/bin/bash -n "$ROOT/$rel" 2>&1); then
      printf '%s: %s\n' "$rel" "$err" >&2
      bad=$((bad + 1))
    fi
  done <"$tmp/scripts.txt"
  [[ "$bad" -eq 0 ]] || fail "$bad script(s) fail /bin/bash -n ($version)"
  pass "$scripts scripts pass /bin/bash -n ($version)"
else
  echo "SKIP: part (b) /bin/bash -n needs /bin/bash 3.x; found ${BASH_VERSION:-none} in this shell"
fi

echo "ALL PASS"
