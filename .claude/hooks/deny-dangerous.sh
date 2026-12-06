#!/bin/bash
# PreToolUse hook: deny destructive shell commands and the harness guardrails.
# Reads the hook event on stdin (camelCase and snake_case keys).
# Fail closed when Python 3 is missing or the event is not JSON. A deny is JSON on stdout and exit 0.
PY=""
for python_candidate in python3 python; do
  if command -v "$python_candidate" >/dev/null 2>&1 && "$python_candidate" -c 'import sys; sys.exit(sys.version_info.major != 3)' >/dev/null 2>&1; then
    PY="$(command -v "$python_candidate")"
    break
  fi
done
if [ -z "$PY" ]; then
  printf '%s\n' '{"decision":"deny","reason":"deny-dangerous: python3 is required."}'
  exit 0
fi
read -r -d '' PROGRAM <<'PYEOF' || true
import json, os, re, shlex, sys
cmd = ""

def deny(why):
    reason = f"deny-dangerous: {why}. Ask the user to run this themselves: {cmd[:200]}"
    print(json.dumps({
        "decision": "deny",
        "reason": reason,
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        },
    }))
    sys.exit(0)

try:
    ev = json.load(sys.stdin)
except Exception:
    deny("hook event is not valid JSON")
if not isinstance(ev, dict):
    deny("hook event is not a JSON object")
inp = ev.get("toolInput")
if inp is None:
    inp = ev.get("tool_input", {})
if not isinstance(inp, dict):
    deny("tool input is not a JSON object")
cmd = inp.get("command")
if cmd is None:
    cmd = ""
    sys.exit(0)
if not isinstance(cmd, str):
    cmd = ""
    deny("command is not a string")

rules = [
    (r"--yolo\b", "--yolo"),
    (r"--always-approve\b", "--always-approve"),
    (r"--dangerously-", "--dangerously-*"),
    (r"\bbypassPermissions\b", "bypassPermissions"),
    (r"(?<![\w])\.grok/auth\.json(?![\w])", "read of ~/.grok/auth.json"),
    (r"\bsecurity\s+find-", "keychain read (security find-*)"),
    (r"(?<![\w])\.env(?![\w])", "read of a .env file"),
    (r"\brm\s+(-[a-zA-Z]*r[a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*r|-r\s+-f|-f\s+-r)\s+(/|~|\$HOME|\.\.)/?\*?(\s|$)", "recursive delete of root, home, or parent"),
    (r"\bgit\s+push\b.*(\s--force(?!-with-lease)\b|\s-f\b)", "force push"),
    (r"\bgit\s+(reset\s+--hard|clean\s+-[a-zA-Z]*f|checkout\s+--\s+\.)", "discards uncommitted work"),
    (r"\bmkfs(\.|\s)", "filesystem format"),
    (r"\bdd\s+if=", "raw disk write"),
    (r">\s*/dev/sd[a-z]", "raw disk write"),
    (r"\bchmod\s+(-R\s+)?777\s+/(\s|$)", "world-writable root"),
    (r"(curl|wget)\s+[^|]*\|\s*(sudo\s+)?(ba)?sh\b", "pipe from network to shell"),
    (r":\(\)\s*\{\s*:\|:&\s*\};:", "fork bomb"),
]
for pat, why in rules:
    if re.search(pat, cmd):
        deny(why)

# Git rules read the command as shell words. Any word in a segment that names git ("git",
# g'i't, $'git', \git, /usr/bin/git, "C:\...\git.exe", git-commit) is checked with the words
# after it, so prefixes, wrappers, keywords and find -exec all count, and so do sh -c '...',
# eval and $(...). A quoted string such as echo "git push" or a commit message is one word
# and does not count; an unquoted echo git push or # git push comment is denied (accepted cost).
# shortcut: a git name hidden in a variable, alias or script file is not seen; the pre-push guard still runs.
# Push override: HARNESS_ALLOW_PUSH=1 counts only as a leading VAR=value word of a top-level simple
# command whose next word is git (or git-push) running push: HARNESS_ALLOW_PUSH=1 git push origin x.
# This hook's own environment is ignored. Any other HARNESS_ALLOW_PUSH= word (another value, after env,
# before bash -c, eval or another git command, a bare assignment, inside sh -c) and export of it is denied.
GIT_NAMES = {"git", "git.exe"}
DASHED = re.compile(r"^git-([a-z][a-z-]*?)(?:\.exe)?$")
SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "sh.exe", "bash.exe"}
GIT_CONFIG_ENV = re.compile(r"^GIT_CONFIG\w*=")
# A config file named by env can set core.hooksPath where this hook cannot read it.
CONFIG_FILE_ENV = re.compile(r"^GIT_CONFIG(_GLOBAL|_SYSTEM)?=")
ROUTE_ENV = re.compile(r"^(GIT_DIR|GIT_WORK_TREE|GIT_EXEC_PATH)=")
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
OVERRIDE = "HARNESS_ALLOW_PUSH=1"
DECLARE = {"export", "declare", "typeset", "readonly", "local"}
MAIN_REFS = {"main", "master", "refs/heads/main", "refs/heads/master"}
HOOKS = re.compile(r"core\.hookspath", re.I)
PUNCT = "();<>|&`\n"
STATE = {"push": False, "route": False}


def abbrev(a, full, n):
    # git accepts an unambiguous prefix of a long option.
    return len(a) >= n and full.startswith(a)


def base(word):
    return word.replace("\\", "/").rsplit("/", 1)[-1].lower()


def words(text):
    lex = shlex.shlex(text, posix=True, punctuation_chars=PUNCT)
    lex.whitespace = " \t\r"
    lex.whitespace_split = True
    # shlex comments swallow the newline after them and start mid-word, so # is an ordinary word.
    lex.commenters = ""
    return list(lex)


def segments(toks):
    # Split on ; & | ( ) newline and backtick. A redirection drops its target word.
    seg, skip = [], False
    for t in toks:
        if skip:
            skip = False
            continue
        if t and all(c in PUNCT for c in t):
            if "(" in t or ")" in t or not ("<" in t or ">" in t):
                if seg:
                    yield seg
                seg = []
            else:
                skip = True
            continue
        seg.append(t)
    if seg:
        yield seg


def check_git(args, override=False):
    # Global options come before the subcommand: -C dir, -c k=v, --git-dir=x, --no-pager.
    configs, i, routes = [], 0, False
    while i < len(args) and args[i].startswith("-"):
        a = args[i]
        # These point git at another repo or another git, so this repo's pre-push guard may not run.
        if a.startswith(("-C", "--git-dir", "--work-tree", "--exec-path")):
            routes = True
        if a in ("-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env"):
            if a in ("-c", "--config-env") and i + 1 < len(args):
                configs.append(args[i + 1])
            i += 2
            continue
        if a.startswith("-c") or a.startswith("--config-env"):
            configs.append(a)
        i += 1
    if any(HOOKS.search(c) for c in configs):
        deny("changes core.hooksPath (skips the pre-push guard)")
    if any(re.search(r"(?i)alias\.", c) for c in configs):
        deny("a git alias set on the command line cannot be checked")
    if i >= len(args):
        return None
    sub, rest = args[i], args[i + 1:]
    opts = [a for a in rest if a.startswith("-") and a != "--"]
    shorts = "".join(a[1:] for a in opts if not a.startswith("--"))
    # git accepts an unambiguous prefix of a long option, so --no-veri is --no-verify.
    if any(len(a) >= 9 and "--no-verify".startswith(a) for a in opts):
        deny("--no-verify skips the git hooks")
    # In a short cluster a value-taking letter eats the rest: -mnote is a message, -vn is -n.
    if sub == "commit" and any("n" in re.split(r"[mFCctuS]", a[1:], maxsplit=1)[0] for a in opts if not a.startswith("--")):
        deny("git commit -n skips the git hooks")
    if sub == "push":
        STATE["push"] = True
        if "--force" in opts or "f" in shorts or any(a.startswith("+") for a in rest):
            deny("force push")
        if "d" in shorts or any(a.startswith(":") for a in rest) or any(
                abbrev(a, "--delete", 4) or abbrev(a, "--mirror", 4) or abbrev(a, "--prune", 5) for a in opts):
            deny("push that deletes remote branches (--delete, -d, :branch, --mirror, --prune)")
        if "n" in shorts:
            deny("git push -n (--dry-run) is blocked by the owner's rule")
        if routes:
            deny("git push with -C, --git-dir, --work-tree or --exec-path skips this repo's pre-push guard")
        if any(r.split(":")[-1] in MAIN_REFS for r in [a for a in rest if not a.startswith("-")][1:]):
            deny("direct push to main or master")
        if not override:
            deny("git push needs HARNESS_ALLOW_PUSH=1 as the prefix of that one git push command")
    if sub == "add" and ("--all" in opts or "A" in shorts or any(a in (".", "./", ":/") for a in rest)):
        deny("git add -A, --all or . (stage by path)")
    if sub == "config" and any(HOOKS.fullmatch(a) for a in rest):
        # Reading the key is fine; setting or unsetting it is not.
        values = [a for a in rest if not a.startswith("-") and a not in ("get", "set", "unset")]
        writes = any(a.startswith("--unset") or a in ("set", "unset", "--add", "--replace-all") for a in rest)
        if len(values) > 1 or writes:
            deny("changes core.hooksPath (skips the pre-push guard)")
    if (sub == "reset" and "--hard" in opts) or (sub == "clean" and ("--force" in opts or "f" in shorts)) \
            or (sub == "checkout" and "--" in rest and "." in rest[rest.index("--"):]):
        deny("discards uncommitted work")
    return sub


def scan(text, depth=0):
    if depth > 5:
        deny("command nests too deep to check")
    # A backslash-newline joins two lines into one command.
    for seg in segments(words(re.sub(r"\\\r?\n", "", text))):
        n = 0
        while n < len(seg) and ASSIGN.match(seg[n]):
            n += 1
        override, used = depth == 0 and OVERRIDE in seg[:n], False
        for i, t in enumerate(seg):
            # $(...) and `...` run even inside double quotes.
            for inner in re.findall(r"\$\((.*)", t, re.S) + t.split("`")[1::2]:
                scan(inner, depth + 1)
            if GIT_CONFIG_ENV.match(t) and HOOKS.search(t):
                deny("changes core.hooksPath (skips the pre-push guard)")
            if CONFIG_FILE_ENV.match(t):
                deny("GIT_CONFIG, GIT_CONFIG_GLOBAL or GIT_CONFIG_SYSTEM can load a core.hooksPath this hook cannot see")
            if ROUTE_ENV.match(t):
                STATE["route"] = True
            if t.startswith("HARNESS_ALLOW_PUSH=") and not (override and i < n and t == OVERRIDE):
                deny("HARNESS_ALLOW_PUSH counts only as HARNESS_ALLOW_PUSH=1 directly before git push")
            if t == "HARNESS_ALLOW_PUSH" and any(base(w) in DECLARE for w in seg[:i]):
                deny("an exported HARNESS_ALLOW_PUSH does not allow a push")
            name = base(t.lstrip("$"))
            dashed = DASHED.match(name)
            sub = None
            if name in GIT_NAMES:
                sub = check_git(seg[i + 1:], override and i == n)
            elif dashed:
                sub = check_git([dashed.group(1)] + seg[i + 1:], override and i == n)
            elif name == "eval":
                scan(" ".join(seg[i + 1:]), depth + 1)
            elif name in SHELLS:
                for j in range(i + 1, len(seg) - 1):
                    if re.match(r"^-[a-zA-Z]*c[a-zA-Z]*$", seg[j]):
                        scan(seg[j + 1], depth + 1)
                        break
            used = used or (i == n and sub == "push")
        if override and not used:
            deny("HARNESS_ALLOW_PUSH=1 counts only directly before git push")


try:
    scan(cmd)
    if STATE["push"] and STATE["route"]:
        deny("GIT_DIR, GIT_WORK_TREE or GIT_EXEC_PATH on a push skips this repo's pre-push guard")
except ValueError:
    # Unbalanced quotes (an apostrophe in a heredoc): fall back to a per-line text match
    # with quotes removed. Over-blocking here is accepted; with no reliable parse no push is allowed.
    for line in re.sub(r"[\"'\\]", "", cmd).splitlines():
        if "HARNESS_ALLOW_PUSH" in line:
            deny("HARNESS_ALLOW_PUSH in a command that could not be parsed")
        git = re.search(r"(?i)(?<![\w.-])git(\.exe)?\b(.*)", line)
        if not git:
            continue
        tail = git.group(2)
        if re.search(r"(?i)core\.hookspath", tail):
            deny("changes core.hooksPath (skips the pre-push guard)")
        if re.search(r"(?<!\S)--no-veri", tail):
            deny("--no-verify skips the git hooks")
        if re.search(r"\badd\b.*(?<!\S)(-[a-zA-Z]*A[a-zA-Z]*|--all|\./?)(?!\S)", tail):
            deny("git add -A, --all or . (stage by path)")
        if re.search(r"\bpush\b", tail):
            deny("git push in a command that could not be parsed")
except Exception:
    # Anything else must not fail open with a traceback.
    deny("could not parse command")
sys.exit(0)
PYEOF
exec "$PY" -c "$PROGRAM"
