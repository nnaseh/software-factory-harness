#!/usr/bin/env python3
"""CODE_MAP.md covers every mapped language, ignores, determinism, and --check."""

import importlib.util
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
MAP = ROOT / "factory" / "templates" / "map_repo.py"
RULE = (
    "Always check CODE_MAP.md first to locate files and symbols "
    "before searching or reading full files."
)


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def run_map(root, *args):
    return subprocess.run(
        [sys.executable, str(MAP), "--root", str(root), *args],
        capture_output=True,
        text=True,
    )


class MapRepoTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.add_fixtures()

    def tearDown(self):
        self.tmp.cleanup()

    def add_fixtures(self):
        write(self.root / "src" / "box.py", '''"""Module doc."""

class Box:
    """A box."""

    def open(self, key):
        """Open it."""
        return key

async def run(n: int) -> int:
    """Run it."""
    return n
''')
        write(self.root / "src" / "tool.sh", """# says hi
hello() {
  echo hi
}

function world() {
  echo w
}
""")
        write(self.root / "src" / "Gate.swift", """/// A view.
public class Gate {
    func open() {}
}
struct Box {}
func run(x: Int) -> Int { return x }
""")
        write(self.root / "src" / "widget.ts", """/** Widget. */
export class Widget {}
export async function load(id: string): Promise<void> {}
function local(a, b) { return a; }
""")
        write(self.root / "src" / "app.js", """export class App {}
function main(argv) { return argv; }
""")
        write(self.root / "src" / "Service.cs", """/// Service.
public class Service {
    public int Add(int a, int b) { return a + b; }
}
""")
        write(self.root / "src" / "adder.cpp", """/// Adder.
class Adder {
 public:
  int add(int a, int b);
};
int free_fn(int x);
""")
        write(self.root / "src" / "lib.rs", """//! crate docs

/// A point.
pub struct Point {
    x: i32,
}

/// Colors.
pub enum Color { Red }

/// Drawable.
pub trait Draw {
    fn draw(&self);
}

impl Point {}

impl Draw for Point {
    fn draw(&self) {}
}

fn hidden() {}

pub fn open() {}

/// Runs.
pub(crate) async fn run() {}

const fn stable() {}

unsafe fn raw() {}
""")
        write(self.root / "notes" / "readme.md", """# Title

## Section

### Skip me
""")
        write(self.root / "node_modules" / "pkg" / "skip.py", "def hidden():\n    return 1\n")
        write(self.root / ".hidden" / "skip.py", "def hidden():\n    return 1\n")
        write(self.root / "skipme" / "nope.py", "def nope():\n    return 1\n")
        write(self.root / "keep" / "yes.py", "def yes():\n    return 1\n")
        write(self.root / ".harness" / "ignore-paths.txt", "skipme/\n")
        write(self.root / "CODE_MAP.md", "not the map\n")

    def render(self):
        out = self.root / "CODE_MAP.md"
        result = run_map(self.root, "--out", str(out))
        self.assertEqual(result.returncode, 0, result.stderr)
        return out.read_text(encoding="utf-8")

    def test_languages_ignores_and_rule(self):
        text = self.render()
        self.assertTrue(text.startswith(RULE + "\n"))
        self.assertIn("## Nested instruction files\n- (none)\n", text)
        self.assertNotIn("2026-", text)
        for needle in (
            "## src/box.py",
            "- doc: Module doc.",
            "- class Box",
            "  doc: A box.",
            "- def open(self, key)",
            "  doc: Open it.",
            "- async def run(n: int) -> int",
            "  doc: Run it.",
            "## src/tool.sh",
            "- hello()",
            "  doc: says hi",
            "- world()",
            "## src/Gate.swift",
            "- class Gate",
            "  doc: A view.",
            "- func open()",
            "- struct Box",
            "- func run(x: Int) -> Int",
            "## src/widget.ts",
            "- class Widget",
            "  doc: Widget.",
            "- function load(id: string)",
            "- function local(a, b)",
            "## src/app.js",
            "- class App",
            "- function main(argv)",
            "## src/Service.cs",
            "- class Service",
            "  doc: Service.",
            "- Add(int a, int b)",
            "## src/adder.cpp",
            "- class Adder",
            "  doc: Adder.",
            "- add(int a, int b)",
            "- free_fn(int x)",
            "## src/lib.rs",
            "- doc: crate docs",
            "- pub struct Point",
            "  doc: A point.",
            "- pub enum Color",
            "  doc: Colors.",
            "- pub trait Draw",
            "  doc: Drawable.",
            "- impl Point",
            "- impl Draw for Point",
            "- fn hidden()",
            "- pub fn open()",
            "- pub(crate) async fn run()",
            "  doc: Runs.",
            "- const fn stable()",
            "- unsafe fn raw()",
            "## notes/readme.md",
            "- # Title",
            "- ## Section",
            "## keep/yes.py",
            "- def yes()",
        ):
            self.assertIn(needle, text, needle)
        self.assertNotIn("### Skip me", text)
        self.assertNotIn("node_modules", text)
        self.assertNotIn(".hidden", text)
        self.assertNotIn("skipme/nope.py", text)
        self.assertNotIn("def nope", text)
        # The map does not list itself.
        self.assertNotIn("## CODE_MAP.md", text)

    def test_determinism_and_check(self):
        out = self.root / "CODE_MAP.md"
        first = run_map(self.root, "--out", str(out))
        self.assertEqual(first.returncode, 0, first.stderr)
        body = out.read_text(encoding="utf-8")
        second = run_map(self.root, "--out", str(out))
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(body, out.read_text(encoding="utf-8"))
        fresh = run_map(self.root, "--check", "--out", str(out))
        self.assertEqual(fresh.returncode, 0, fresh.stderr)
        self.assertEqual(body, out.read_text(encoding="utf-8"))
        out.write_text(body + "\nextra\n", encoding="utf-8")
        stale = run_map(self.root, "--check", "--out", str(out))
        self.assertEqual(stale.returncode, 1)
        self.assertIn("stale", stale.stderr)
        self.assertTrue(out.read_text(encoding="utf-8").endswith("extra\n"))

    def test_builtin_ignore_without_file(self):
        (self.root / ".harness" / "ignore-paths.txt").unlink()
        text = self.render()
        self.assertNotIn("node_modules", text)
        self.assertIn("## skipme/nope.py", text)

    def test_nested_agents_section(self):
        write(self.root / "docs" / "AGENTS.md", "# Docs harness\n\nLocal rules.\n")
        text = self.render()
        self.assertIn("## Nested instruction files\n- docs/AGENTS.md — Docs harness\n", text)
        self.assertIn("## docs/AGENTS.md", text)


def load_map():
    spec = importlib.util.spec_from_file_location("map_repo_under_test", MAP)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def git(*args):
    subprocess.run(
        ["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
        check=True,
        capture_output=True,
    )


class CrossOsTests(unittest.TestCase):
    """The map must be byte-identical on macOS, Linux and Windows."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def tree(self, name, newline="\n"):
        root = self.base / name
        # Codepoint order: "A" < "a-b" < "a/b" < "a/z" < "b". A backslash
        # (0x5C) separator or a case-insensitive sort gives a different order.
        for rel in ("A.py", "a-b/y.py", "a/b/c.py", "a/z.py", "b.py"):
            stem = Path(rel).stem
            body = '"""Doc {0}."""\n\n\ndef f_{0}():\n    """Fn."""\n    return 1\n'.format(stem)
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (root / rel).write_bytes(body.replace("\n", newline).encode("utf-8"))
        return root

    def map_bytes(self, root):
        out = root / "CODE_MAP.md"
        result = run_map(root, "--out", str(out))
        self.assertEqual(result.returncode, 0, result.stderr)
        return out.read_bytes()

    def test_section_order_with_windows_separators(self):
        root = self.tree("repo")
        mod = load_map()
        real_relpath = os.path.relpath

        def win_relpath(path, start=os.curdir):
            return real_relpath(path, start).replace("/", "\\")

        with mock.patch.object(os, "sep", "\\"), mock.patch.object(os.path, "relpath", win_relpath):
            text = mod.render(root, list(mod.DEFAULT_IGNORES))
        heads = [line for line in text.splitlines() if line.startswith("## ") and line != "## Nested instruction files"]
        self.assertEqual(heads, ["## A.py", "## a-b/y.py", "## a/b/c.py", "## a/z.py", "## b.py"])
        self.assertEqual(text.encode("utf-8"), self.map_bytes(root))

    def test_crlf_sources_match_lf(self):
        lf = self.map_bytes(self.tree("lf"))
        crlf = self.map_bytes(self.tree("crlf", "\r\n"))
        self.assertIn(b"- def f_c()\n  doc: Fn.\n", lf)
        self.assertEqual(lf, crlf)

    def test_output_is_lf_and_check_accepts_crlf_checkout(self):
        root = self.tree("repo")
        mod = load_map()
        real_open = io.open

        def windows_open(file, mode="r", buffering=-1, encoding=None, errors=None, newline=None, *rest, **kw):
            # Text writes with newline=None become CRLF on Windows.
            if "w" in mode and "b" not in mode and newline is None:
                newline = "\r\n"
            return real_open(file, mode, buffering, encoding, errors, newline, *rest, **kw)

        out = root / "CODE_MAP.md"
        with mock.patch("io.open", windows_open), mock.patch("builtins.open", windows_open):
            self.assertEqual(mod.main(["--root", str(root)]), 0)
        data = out.read_bytes()
        self.assertNotIn(b"\r", data)
        out.write_bytes(data.replace(b"\n", b"\r\n"))
        self.assertEqual(run_map(root, "--check").returncode, 0)
        out.write_bytes(data + b"extra\r\n")
        self.assertEqual(run_map(root, "--check").returncode, 1)

    def test_symlink_text_pointer_matches_real_link(self):
        src = self.base / "src"
        (src / "docs").mkdir(parents=True)
        (src / "docs" / "real.md").write_text("# Real\n\n## Part\n", encoding="utf-8")
        (src / "docs" / "AGENTS.md").write_text("# Docs rules\n", encoding="utf-8")
        (src / "team").mkdir()
        try:
            os.symlink(os.path.join("docs", "real.md"), str(src / "link.md"))
            os.symlink(os.path.join("..", "docs", "AGENTS.md"), str(src / "team" / "AGENTS.md"))
            os.symlink("docs", str(src / "linkdir"), target_is_directory=True)
        except (OSError, NotImplementedError) as exc:
            self.skipTest("cannot make symlinks here: {}".format(exc))
        git("init", "-q", str(src))
        git("-C", str(src), "add", "docs", "team", "link.md", "linkdir")
        git("-C", str(src), "commit", "-q", "-m", "fixture")
        flat = self.base / "flat"
        git("clone", "-q", "-c", "core.symlinks=false", str(src), str(flat))
        self.assertFalse((flat / "link.md").is_symlink())
        self.assertTrue((flat / "link.md").is_file())
        real = self.map_bytes(src)
        self.assertIn(b"## link.md\n- # Real\n- ## Part\n", real)
        self.assertIn(b"- team/AGENTS.md \xe2\x80\x94 Docs rules\n", real)
        self.assertEqual(real, self.map_bytes(flat))

    def test_materialized_link_is_read_as_itself(self):
        mod = load_map()
        copy = self.base / "copy.md"
        copy.write_text("# Copy\n\n## Part\n", encoding="utf-8")
        self.assertEqual(mod.source_path(self.base, "copy.md", {"copy.md"}), copy)
        # One long line is not a usable target name; it must not raise (ENAMETOOLONG).
        long = self.base / "long.md"
        long.write_text("x" * 5000, encoding="utf-8")
        self.assertEqual(mod.source_path(self.base, "long.md", {"long.md"}), long)
        long.write_text("x" * 300, encoding="utf-8")
        self.assertIsNone(mod.source_path(self.base, "long.md", {"long.md"}))


if __name__ == "__main__":
    unittest.main()
