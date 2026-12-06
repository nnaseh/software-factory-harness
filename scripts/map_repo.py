#!/usr/bin/env python3
"""Write CODE_MAP.md from source files. Stdlib only. No timestamps.

Usage:
  map_repo.py [--root DIR] [--out FILE] [--check]
"""

import argparse
import ast
import os
import re
import subprocess
import sys
from pathlib import Path

RULE = (
    "Always check CODE_MAP.md first to locate files and symbols "
    "before searching or reading full files."
)

LANGS = {
    ".py": "python",
    ".sh": "shell",
    ".bash": "shell",
    ".swift": "swift",
    ".ts": "ts",
    ".tsx": "ts",
    ".js": "js",
    ".mjs": "js",
    ".cjs": "js",
    ".jsx": "js",
    ".cs": "cs",
    ".cpp": "cpp",
    ".cc": "cpp",
    ".cxx": "cpp",
    ".hpp": "cpp",
    ".hh": "cpp",
    ".h": "cpp",
    ".rs": "rust",
    ".md": "md",
    ".markdown": "md",
}

DEFAULT_IGNORES = (
    "node_modules/",
    ".venv/",
    "venv/",
    "__pycache__/",
    "dist/",
    "build/",
    "out/",
    "target/",
    "coverage/",
    ".coverage",
    "htmlcov/",
    ".cache/",
    ".pytest_cache/",
    ".mypy_cache/",
    ".next/",
    ".turbo/",
    "*.lock",
    "package-lock.json",
    "yarn.lock",
    "pnpm-lock.yaml",
    "Cargo.lock",
    "*.min.js",
    "*.min.css",
    "*.log",
    "*.png",
    "*.jpg",
    "*.jpeg",
    "*.gif",
    "*.webp",
    "*.ico",
    "*.pdf",
    "*.zip",
    "*.tar",
    "*.gz",
    "*.tgz",
    "*.woff",
    "*.woff2",
    "*.mp3",
    "*.mp4",
    "*.wav",
    "*.mov",
    "*.bin",
    "*.exe",
    "*.dll",
    "*.so",
    "*.dylib",
    "*.o",
    "*.a",
    "*.class",
    "*.jar",
    "*.pyc",
    "*.parquet",
    "*.sqlite",
    "*.db",
)

SHELL_FN = re.compile(
    r"^\s*(?:function\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*(?:\(\s*\))?\s*\{"
)
SWIFT_ITEM = re.compile(
    r"^\s*(?:(?:public|private|internal|open|fileprivate|final|override|static|mutating|nonmutating)\s+)*"
    r"(class|struct|enum|protocol|func|init)\b\s*([^{]*)"
)
JS_CLASS = re.compile(r"^\s*(?:export\s+)?(?:default\s+)?class\s+([A-Za-z0-9_$]+)")
JS_FN = re.compile(
    r"^\s*(?:export\s+)?(?:default\s+)?(?:async\s+)?function\s*(\*?)\s*([A-Za-z0-9_$]+)\s*\(([^)]*)\)"
)
CS_TYPE = re.compile(
    r"^\s*(?:(?:public|private|protected|internal|static|abstract|sealed|partial|new)\s+)*"
    r"(class|struct|interface|enum|record)\s+(\w+)"
)
CS_METHOD = re.compile(
    r"^\s*(?:(?:public|private|protected|internal|static|async|virtual|override|sealed|abstract|extern|new|unsafe|partial)\s+)+"
    r"[\w.<>,\[\]?]+\s+(\w+)\s*\(([^)]*)\)"
)
CPP_TYPE = re.compile(r"^\s*(?:template\s*<[^>]*>\s*)?(class|struct|enum)\s+(\w+)")
CPP_FN = re.compile(
    r"^\s*(?:[\w:<>,~*&]+\s+)+(\w+)\s*\(([^;{}]*)\)\s*(?:const\b)?\s*[{;]"
)
RUST_ITEM = re.compile(
    r"^\s*(?:pub(?:\([^)]*\))?\s+)?(?:(?:async|const|unsafe)\s+)*(struct|enum|trait|impl|fn)\b(.*)$"
)
MD_HEAD = re.compile(r"^(#{1,2})\s+(\S.*)$")


def one_line(text):
    if not text:
        return ""
    line = text.strip().splitlines()[0].strip()
    return re.sub(r"\s+", " ", line)


def load_patterns(root):
    """Built-in defaults always apply. .harness/ignore-paths.txt adds more."""
    rows = list(DEFAULT_IGNORES)
    path = root / ".harness" / "ignore-paths.txt"
    if not path.is_file():
        return rows
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line not in rows:
            rows.append(line)
    return rows


def ignored(rel, patterns):
    rel = rel.replace("\\", "/")
    parts = [p for p in rel.split("/") if p]
    if any(p.startswith(".") or p == ".git" for p in parts):
        return True
    name = parts[-1] if parts else rel
    for raw in patterns:
        pat = raw.strip().rstrip("/")
        if not pat:
            continue
        if rel == pat or rel.startswith(pat + "/"):
            return True
        if pat in parts:
            return True
        if fnmatch_path(rel, pat) or fnmatch_path(name, pat):
            return True
        if "/" not in pat and any(fnmatch_path(part, pat) for part in parts):
            return True
    return False


def fnmatch_path(text, pat):
    # Small fnmatch: * and ? only, so the script stays obvious.
    regex = "^" + re.escape(pat).replace(r"\*", ".*").replace(r"\?", ".") + "$"
    return re.match(regex, text) is not None


def git_links(root):
    """Paths git records as symlinks (mode 120000), whatever is on disk."""
    try:
        out = subprocess.run(
            ["git", "-C", str(root), "ls-files", "-s", "-z"],
            capture_output=True,
        ).stdout
    except OSError:
        return set()
    links = set()
    for row in out.decode("utf-8", "replace").split("\0"):
        meta, _, rel = row.partition("\t")
        if meta.startswith("120000 "):
            links.add(rel)
    return links


def source_path(root, rel, links):
    """The file to read for rel, or None; a git symlink reads its target."""
    # With core.symlinks=false the link is a text file holding the target.
    path = root / rel
    try:
        if rel in links and not path.is_symlink():
            target = path.read_text(encoding="utf-8").strip()
            # A link materialized into a full copy is read as itself, not as a target name.
            if len(target) <= 4096 and "\n" not in target:
                path = path.parent / target
        return path if path.is_file() else None
    except (OSError, UnicodeDecodeError, ValueError):
        return None


def iter_files(root, patterns):
    """Sorted (rel, path) pairs; rel always uses / so order and output match on every OS."""
    found = []
    links = git_links(root)
    for dirpath, dirnames, filenames in os.walk(root):
        rel_dir = os.path.relpath(dirpath, root).replace(os.sep, "/")
        if rel_dir == ".":
            rel_dir = ""
        kept = []
        for name in sorted(dirnames):
            if name.startswith(".") or name == ".git":
                continue
            rel = f"{rel_dir}/{name}" if rel_dir else name
            if not ignored(rel, patterns):
                kept.append(name)
        dirnames[:] = kept
        for name in sorted(filenames):
            if name == "CODE_MAP.md" or name.startswith("."):
                continue
            rel = f"{rel_dir}/{name}" if rel_dir else name
            if ignored(rel, patterns):
                continue
            ext = os.path.splitext(name)[1].lower()
            path = source_path(root, rel, links) if ext in LANGS else None
            if path is not None:
                found.append((rel, path))
    found.sort()
    return found


def emit(symbols, kind, sig, doc):
    symbols.append((kind, one_line(sig), one_line(doc)))


class Pending:
    def __init__(self):
        self.docs = []
        self.file_doc = ""

    def add_doc(self, text, inner=False):
        text = text.strip()
        if text.startswith("/*") or text.startswith("/**") or text.startswith("*") or text.startswith("*/"):
            text = text.strip("/* ").strip()
        if not text:
            return
        if inner and not self.docs and not self.file_doc:
            self.file_doc = one_line(text)
        else:
            self.docs.append(text)

    def take(self):
        doc = one_line(" ".join(self.docs))
        self.docs = []
        return doc

    def clear(self):
        self.docs = []


def strip_body(line):
    line = re.sub(r"\s*\{.*$", "", line.strip())
    return re.sub(r"\s+", " ", line).strip()


def parse_python(text):
    symbols = []
    try:
        tree = ast.parse(text)
    except SyntaxError:
        return symbols
    doc = ast.get_docstring(tree)
    if doc:
        emit(symbols, "doc", doc, "")
    for node in tree.body:
        if isinstance(node, ast.ClassDef):
            emit(symbols, "sym", f"class {node.name}", ast.get_docstring(node) or "")
            for child in node.body:
                if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)):
                    emit(symbols, "sym", format_fn(child), ast.get_docstring(child) or "")
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            emit(symbols, "sym", format_fn(node), ast.get_docstring(node) or "")
    return symbols


def format_fn(node):
    prefix = "async def" if isinstance(node, ast.AsyncFunctionDef) else "def"
    args = ast.unparse(node.args)
    ret = ""
    if node.returns is not None:
        ret = " -> " + ast.unparse(node.returns)
    return f"{prefix} {node.name}({args}){ret}"


def doc_prefix(line):
    stripped = line.strip()
    if stripped.startswith("///"):
        return stripped[3:], False
    if stripped.startswith("//!"):
        return stripped[3:], True
    if stripped.startswith("#") and not stripped.startswith("#!"):
        return stripped[1:], False
    if stripped.startswith("///"):
        return stripped[3:], False
    return None


def parse_lines(text, lang):
    symbols = []
    pending = Pending()
    for raw in text.splitlines():
        stripped = raw.strip()
        if not stripped:
            pending.clear()
            continue
        if lang == "md":
            match = MD_HEAD.match(stripped)
            if match and not stripped.startswith("###"):
                emit(symbols, "sym", f"{match.group(1)} {match.group(2).strip()}", "")
            continue
        if lang == "rust" and stripped.startswith(("///", "//!")):
            text_doc, inner = doc_prefix(raw)
            pending.add_doc(text_doc, inner=inner)
            continue
        if lang in {"swift", "cs", "cpp"} and stripped.startswith("///"):
            pending.add_doc(stripped[3:])
            continue
        if lang in {"shell", "swift", "ts", "js", "cs", "cpp"} and stripped.startswith("#") and not stripped.startswith("#!"):
            pending.add_doc(stripped[1:])
            continue
        if lang in {"swift", "ts", "js", "cs", "cpp"} and stripped.startswith("//") and not stripped.startswith("///"):
            pending.add_doc(stripped[2:])
            continue
        if lang in {"ts", "js", "cs", "cpp"} and (stripped.startswith("/*") or stripped.startswith("*") or stripped.startswith("/**")):
            chunk = stripped.strip("/* ").strip()
            if chunk and chunk != "/":
                pending.add_doc(chunk)
            continue
        matched = match_symbol(raw, lang)
        if matched:
            doc = pending.take()
            for sig in matched:
                emit(symbols, "sym", sig, doc)
                doc = ""
            continue
        pending.clear()
    if pending.file_doc:
        symbols.insert(0, ("doc", pending.file_doc, ""))
    return symbols


def match_symbol(raw, lang):
    line = raw.strip()
    if lang == "shell":
        match = SHELL_FN.match(raw)
        if match and match.group(1) not in {"if", "for", "while", "until", "switch"}:
            return [f"{match.group(1)}()"]
        return []
    if lang == "swift":
        match = SWIFT_ITEM.match(raw)
        if not match:
            return []
        rest = strip_body(match.group(2))
        return [f"{match.group(1)} {rest}".strip()]
    if lang in {"ts", "js"}:
        found = []
        match = JS_CLASS.match(raw)
        if match:
            found.append(f"class {match.group(1)}")
        match = JS_FN.match(raw)
        if match:
            star, name, args = match.groups()
            found.append(f"function {star}{name}({args.strip()})")
        return found
    if lang == "cs":
        match = CS_TYPE.match(raw)
        if match:
            return [f"{match.group(1)} {match.group(2)}"]
        match = CS_METHOD.match(raw)
        if match and match.group(1) not in {"if", "for", "while", "switch", "catch", "lock"}:
            return [f"{match.group(1)}({match.group(2).strip()})"]
        return []
    if lang == "cpp":
        match = CPP_TYPE.match(raw)
        if match:
            return [f"{match.group(1)} {match.group(2)}"]
        match = CPP_FN.match(raw)
        if match and match.group(1) not in {"if", "for", "while", "switch", "catch"}:
            return [f"{match.group(1)}({match.group(2).strip()})"]
        return []
    if lang == "rust":
        match = RUST_ITEM.match(raw)
        if not match:
            return []
        return [strip_body(raw)]
    return []


def first_heading(text):
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        if stripped.startswith("#"):
            return one_line(stripped.lstrip("#").strip())
        return one_line(stripped)
    return "-"


def nested_agents(root, patterns):
    rows = []
    for rel, path in iter_files(root, patterns):
        if Path(rel).name != "AGENTS.md" or rel == "AGENTS.md":
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        rows.append(f"- {rel} — {first_heading(text)}")
    return rows


def render_file(rel, symbols):
    lines = [f"## {rel}"]
    for kind, sig, doc in symbols:
        if kind == "doc":
            lines.append(f"- doc: {sig}")
            continue
        lines.append(f"- {sig}")
        if doc:
            lines.append(f"  doc: {doc}")
    return lines


def parse_file(rel, path):
    lang = LANGS.get(os.path.splitext(rel)[1].lower())
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    if lang == "python":
        return parse_python(text)
    return parse_lines(text, lang)


def render(root, patterns):
    chunks = [RULE, ""]
    chunks.append("## Nested instruction files")
    chunks.extend(nested_agents(root, patterns) or ["- (none)"])
    chunks.append("")
    for rel, path in iter_files(root, patterns):
        symbols = parse_file(rel, path)
        chunks.extend(render_file(rel, symbols))
        chunks.append("")
    text = "\n".join(chunks).rstrip() + "\n"
    return text


def main(argv):
    parser = argparse.ArgumentParser(prog="map_repo.py")
    parser.add_argument("--root", default=".", help="project root")
    parser.add_argument("--out", default="", help="output path (default: ROOT/CODE_MAP.md)")
    parser.add_argument("--check", action="store_true", help="exit 1 if CODE_MAP.md is stale")
    args = parser.parse_args(argv)
    root = Path(args.root).resolve()
    if not root.is_dir():
        print(f"map_repo: missing root {root}", file=sys.stderr)
        return 2
    out = Path(args.out) if args.out else root / "CODE_MAP.md"
    if not out.is_absolute():
        out = (Path.cwd() / out).resolve()
    text = render(root, load_patterns(root))
    if args.check:
        current = out.read_text(encoding="utf-8") if out.is_file() else ""
        if current != text:
            print(f"map_repo: {out.name} is stale", file=sys.stderr)
            return 1
        return 0
    out.parent.mkdir(parents=True, exist_ok=True)
    # newline="\n": LF bytes on Windows too (write_text has no newline arg on 3.9).
    with open(out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
