"""Small cross-platform helpers for the factory scripts.

  portable.py check [--root DIR]        list git text-file link stand-ins; exit 1 if any
  portable.py materialize [--root DIR]  replace each stand-in with a copy of its target
  portable.py follow PATH               print PATH with stand-ins followed, with / separators
"""

import errno
import hashlib
import ntpath
import os
import posixpath
import re
import shutil
import subprocess
import sys
from pathlib import Path

try:
    import fcntl
except ImportError:  # Windows
    fcntl = None
    import msvcrt


def lock_exclusive(f):
    """Block until this process holds an exclusive lock on open file `f`.

    Held until `f` is closed or the process exits.
    """
    if fcntl:
        fcntl.flock(f, fcntl.LOCK_EX)
        return
    while True:
        f.seek(0)
        try:
            # LK_LOCK itself waits ~1s between its 10 tries, so retrying is not a busy loop.
            msvcrt.locking(f.fileno(), msvcrt.LK_LOCK, 1)
            return
        except OSError as e:
            if e.errno not in (errno.EACCES, errno.EDEADLK):
                raise


# Git Bash hands Python paths like /c/Users/foo or /tmp/x; Windows Python reads
# /c/Users/foo as \c\Users\foo on the current drive. `windows` defaults to this OS
# and is a parameter so the Windows branch can be tested anywhere.

def native_path(path, windows=None, cygpath=True):
    """`path` as a str this OS can open: on Windows, /c/foo and /cygdrive/c/foo become C:\\foo.

    Drive spellings use the string rule and never reach cygpath: another cygpath on
    PATH maps /c/x under its own root, and Git Bash's mishandles /cygdrive/c. Other
    absolute paths, such as Git Bash's /tmp, go through `cygpath -w` when `cygpath`
    is true and it succeeds; otherwise they come back unchanged. Native and relative
    paths pass through. Elsewhere the input is returned unchanged.
    """
    text = os.fspath(path)
    if windows is None:
        windows = os.name == "nt"
    if not windows or not text.startswith("/"):
        return text
    m = re.match(r"(?:/cygdrive)?/([A-Za-z])(?=/|$)(.*)$", text, re.S)
    if m:
        return m.group(1).upper() + ":" + (m.group(2) or "/").replace("/", "\\")
    return (cygpath and _cygpath("-w", text)) or text


def _cygpath(flag, text):
    """`cygpath flag text`, stripped; "" when cygpath is missing or fails."""
    try:
        res = subprocess.run(["cygpath", flag, text], capture_output=True,
                             encoding="utf-8", errors="replace")
    except OSError:
        return ""
    return res.stdout.strip() if res.returncode == 0 else ""


def _long_path(path):
    """`path` with Windows 8.3 short names expanded; unchanged elsewhere or when it does not exist."""
    if os.name != "nt" or not path:
        return path
    try:
        import ctypes
        buf = ctypes.create_unicode_buffer(32768)
        n = ctypes.windll.kernel32.GetLongPathNameW(path, buf, len(buf))
    except (OSError, AttributeError, ValueError):
        return path
    return buf.value if 0 < n < len(buf) else path


def _posix_spellings(native):
    """Git Bash spellings of native Windows path `native`: `cygpath -u`, and /tmp/... under /tmp's folder."""
    if not re.match(r"[A-Za-z]:[/\\]", native):
        return []
    # A bare root ("/", when the folder is cygpath's own root) would match every path.
    out = [s for s in (_cygpath("-u", native),) if s.startswith("/") and s.strip("/\\")]
    # TEMP is often an 8.3 name (C:\Users\SOMEUS~1\...) while the other side is long: compare long forms.
    tmp = _long_path(_cygpath("-w", "/tmp")).replace("\\", "/").rstrip("/")
    fwd = _long_path(native).replace("\\", "/")
    if tmp and (fwd.lower() + "/").startswith(tmp.lower() + "/"):
        out.append("/tmp" + fwd[len(tmp):])
    return out


def same_path(a, b, windows=None):
    """True when `a` and `b` name the same path, whatever Windows or Git Bash spelling each uses."""
    if windows is None:
        windows = os.name == "nt"
    a, b = native_path(a, windows), native_path(b, windows)
    try:
        if os.path.exists(a) and os.path.exists(b):
            return os.path.samefile(a, b)
    except OSError:
        pass
    if windows:
        return ntpath.normcase(ntpath.normpath(a)) == ntpath.normcase(ntpath.normpath(b))
    return posixpath.normpath(a) == posixpath.normpath(b)


def path_spellings(path, windows=None):
    """Distinct spellings of `path`: as given, and on Windows also C:\\x, C:/x, /c/x and Git Bash's /tmp/x."""
    if windows is None:
        windows = os.name == "nt"
    text = os.fspath(path)
    if not windows:
        return [text]
    native = native_path(text, windows)
    fwd = native.replace("\\", "/")
    out = [text, native, fwd]
    m = re.match(r"([A-Za-z]):/(.*)$", fwd, re.S)
    if m:
        out.append("/" + m.group(1).lower() + "/" + m.group(2))
    return list(dict.fromkeys(out + _posix_spellings(native)))


def path_regex(path, windows=None):
    """Regex source for `path` plus a trailing separator, in any separator spelling.

    `/` and `\\` (also JSON-escaped `\\\\`) match each other. On Windows the drive may be
    C:, /c or /cygdrive/c, or the whole path a `cygpath -u` or /tmp spelling, and the
    match ignores case. The trailing separator keeps `jobs/001-ui` from matching
    `jobs/001-ui-2`.
    """
    if windows is None:
        windows = os.name == "nt"
    text = native_path(path, windows)
    sep = r"[/\\]+"
    parts = [p for p in re.split(r"[/\\]+", text) if p]
    lead = sep if text[:1] in ("/", "\\") else ""
    if windows and parts and re.match(r"[A-Za-z]:$", parts[0]):
        d = parts.pop(0)[0]
        lead = "(?:%s:|/cygdrive/%s|/%s)%s" % (d, d, d, sep)
    body = lead + "".join(re.escape(p) + sep for p in parts)
    if not windows:
        return body
    # Git Bash may log the folder as /tmp/... or another cygpath -u spelling.
    bodies = [body] + [sep + "".join(re.escape(p) + sep for p in re.split(r"[/\\]+", s) if p)
                       for s in _posix_spellings(text)]
    bodies = list(dict.fromkeys(bodies))
    return "(?i:%s)" % (bodies[0] if len(bodies) == 1 else "(?:%s)" % "|".join(bodies))


# With core.symlinks=false (Windows default) git checks out each link as a plain
# file whose content is the link target, e.g. `../../skills/factory`.

def follow(path):
    """`path` with git's text-file link stand-ins followed.

    A regular file with more path after it can only be a stand-in; its content
    is the relative target. The last component is returned as is.
    """
    parts = list(Path(native_path(path)).parts)
    cur = Path(parts.pop(0))
    hops = 0
    while parts:
        cur = cur / parts.pop(0)
        # A stand-in holds only a short relative path; a bigger file is a real file, not a link.
        while parts and cur.is_file() and cur.stat().st_size <= 4096:
            hops += 1
            if hops > 40:
                raise OSError(errno.ELOOP, "too many text links", str(cur))
            text = cur.read_text(encoding="utf-8").strip().replace("\\", "/")
            cur = Path(os.path.normpath(str(cur.parent / text)))
    return cur


def symlinks_off(path):
    """True when the git checkout holding `path` has core.symlinks=false."""
    try:
        res = subprocess.run(["git", "-C", str(path), "config", "--bool", "core.symlinks"],
                             capture_output=True, text=True)
    except OSError:
        return False
    return res.stdout.strip() == "false"


def text_links(root):
    """[(link, real target)] for tracked links (mode 120000) checked out as plain files.

    Raises ValueError, before anything changes, when a target is missing, is the
    repo itself, escapes the repo, enters .git, or contains its own link.
    """
    root = Path(root).resolve()
    try:
        res = subprocess.run(["git", "-C", str(root), "ls-files", "-s", "-z"], capture_output=True)
    except OSError:
        return []
    if res.returncode != 0:
        return []
    links = {}
    for entry in res.stdout.split(b"\0"):
        meta, _, rel = entry.partition(b"\t")
        fields = meta.split()
        if len(fields) != 3 or fields[0] != b"120000":
            continue
        link = root / os.fsdecode(rel)
        if link.is_symlink() or not link.is_file() or link.stat().st_size > 4096:
            continue  # a real link, a materialized dir, or deleted
        # A stand-in holds exactly the tracked link blob; a materialized or edited file does not.
        data = link.read_bytes()
        algo = hashlib.sha256 if len(fields[1]) == 64 else hashlib.sha1
        if algo(b"blob %d\0" % len(data) + data).hexdigest().encode() == fields[1]:
            links[link] = data.decode("utf-8", "replace").replace("\\", "/")
    pairs = []
    for link in sorted(links):
        cur, text = link, links[link]
        for _ in range(40):
            if text.startswith("/") or text[1:2] == ":":
                raise ValueError(f"{link.relative_to(root)}: absolute target {text}")
            cur = follow(Path(os.path.normpath(str(cur.parent / text))))
            try:
                inside = cur.relative_to(root).parts
            except ValueError:
                raise ValueError(f"{link.relative_to(root)}: target {text} escapes the repo")
            if not inside or inside[0].lower() == ".git":
                raise ValueError(f"{link.relative_to(root)}: target {text} is the repo or .git")
            if cur not in links:
                break
            text = links[cur]
        else:
            raise ValueError(f"{link.relative_to(root)}: too many text links")
        if not cur.exists():
            raise ValueError(f"{link.relative_to(root)}: target {text} is missing")
        if cur in link.parents:
            raise ValueError(f"{link.relative_to(root)}: target {text} contains the link")
        pairs.append((link, cur))
    return pairs


def materialize(root):
    """Replace each text stand-in under `root` with a real copy of its target.

    Idempotent: a materialized link is a real dir or file and is not listed again.
    Mutates tracked files, so git shows them as changed. Raises ValueError before
    anything changes. Returns [(link, target)].
    """
    pairs = text_links(root)
    pending = dict(pairs)
    order = []
    while pending:
        # Copy a dir only after the stand-ins inside it are real.
        ready = [link for link, target in pending.items()
                 if not any(other != link and (other == target or target in other.parents) for other in pending)]
        if not ready:
            raise ValueError("text links form a cycle")
        order += [(link, pending.pop(link)) for link in ready]
    for link, target in order:
        # Copy beside the link, then swap it in: a failed copy never looks complete.
        tmp = link.with_name(link.name + ".materializing")
        if tmp.is_dir() and not tmp.is_symlink():
            shutil.rmtree(str(tmp))
        elif tmp.exists() or tmp.is_symlink():
            tmp.unlink()
        if target.is_dir():
            shutil.copytree(str(target), str(tmp))
        else:
            shutil.copy2(str(target), str(tmp))
        link.unlink()
        os.rename(str(tmp), str(link))
    return pairs


def main(argv):
    import argparse
    parser = argparse.ArgumentParser(prog="portable.py")
    parser.add_argument("cmd", choices=("check", "materialize", "follow"))
    parser.add_argument("path", nargs="?", default="", help="path for follow")
    parser.add_argument("--root", default=".", help="repo root for check and materialize")
    args = parser.parse_args(argv)
    if args.cmd == "follow":
        # Forward slashes: Git Bash tools open C:/x but not every tool takes C:\x.
        print(follow(Path(native_path(args.path)).absolute()).as_posix())
        return 0
    root = Path(args.root).resolve()
    try:
        if args.cmd == "materialize":
            for link, target in materialize(root):
                print(f"portable: copied {target.relative_to(root)} to {link.relative_to(root)}")
            return 0
        pairs = text_links(root)
    except ValueError as exc:
        print(f"portable: {exc}", file=sys.stderr)
        return 2
    if not pairs:
        return 0
    print(f"portable: warning: {len(pairs)} links are plain text files (git core.symlinks=false), e.g. "
          f"{pairs[0][0].relative_to(root)}. Tests follow them; tools that read through them will not.\n"
          f"portable: fix: clone again with real symlinks (git clone -c core.symlinks=true; on Windows this "
          f"needs symlink permission, e.g. Developer Mode).\n"
          f"portable: or, for local use only: python3 {Path(__file__).resolve()} materialize --root {root}\n"
          f"portable: that leaves tracked paths modified. Never commit those copies; the factory verify step "
          f"refuses a dirty worktree.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
