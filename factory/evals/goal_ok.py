"""Eval helper: AGENTS.md still has its goal heading and stays within 50 lines."""
import pathlib
import sys

text = pathlib.Path("AGENTS.md").read_text(encoding="utf-8")
ok = "## Goal and scope" in text and len(text.splitlines()) <= 50
print("goal-ok" if ok else "goal-bad")
sys.exit(0 if ok else 1)
