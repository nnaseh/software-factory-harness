"""Windows portability that runs on every OS: token-setup batch detection and git text-file links."""
import contextlib
import importlib.machinery
import importlib.util
import io
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "factory" / "bin"))
import portable  # noqa: E402

QUESTIONS = 5


def load_token_setup():
    path = str(ROOT / "factory" / "bin" / "token-setup")
    loader = importlib.machinery.SourceFileLoader("token_setup", path)
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader("token_setup", loader))
    loader.exec_module(module)
    return module


class FakeTTY(io.StringIO):
    """stdin that claims to be a terminal, as Git Bash reports for </dev/null."""

    def isatty(self):
        return True


def run_ask(ts, feed, batch=False):
    old = sys.stdin
    sys.stdin = FakeTTY(feed)
    out = io.StringIO()
    try:
        with contextlib.redirect_stdout(out):
            try:
                return ts.ask(batch), out.getvalue(), sys.stdin.tell()
            except SystemExit as exc:
                return exc.code, out.getvalue(), sys.stdin.tell()
    finally:
        sys.stdin = old


def token_setup_batch():
    os.environ.pop("HARNESS_NONINTERACTIVE", None)
    ts = load_token_setup()
    full = "a\nb\nc\nd\ne\n"
    answers, _, _ = run_ask(ts, full)
    assert isinstance(answers, dict) and len(answers) == QUESTIONS, answers
    for label, kwargs, env in (("flag", {"batch": True}, None), ("env", {}, "1")):
        if env:
            os.environ["HARNESS_NONINTERACTIVE"] = env
        try:
            code, out, pos = run_ask(ts, full, **kwargs)
        finally:
            os.environ.pop("HARNESS_NONINTERACTIVE", None)
        assert code == 2, (label, code)
        assert out.count("?") == QUESTIONS, (label, out)
        assert pos == 0, f"{label}: read stdin"
    code, out, _ = run_ask(ts, "goal only\n")
    assert code == 2, ("eof", code)
    assert out.count("?") == QUESTIONS, ("eof", out)
    with tempfile.TemporaryDirectory() as tmp:
        sys.stdin, old = FakeTTY(full), sys.stdin
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                try:
                    ts.main(["--project", tmp, "--non-interactive"])
                    code = 0
                except SystemExit as exc:
                    code = exc.code
        finally:
            sys.stdin = old
        assert code == 2 and not (Path(tmp) / "AGENTS.md").exists(), code
    print("PASS: token-setup batch path via --non-interactive, HARNESS_NONINTERACTIVE=1, and EOF")


def git(repo, *args, data=None):
    return subprocess.run(["git", "-C", str(repo), *args], input=data, capture_output=True, check=True).stdout


def text_link(repo, rel, target):
    """Track `rel` as a link (mode 120000) and check it out the way core.symlinks=false does."""
    sha = git(repo, "hash-object", "-w", "--stdin", data=target.encode()).decode().strip()
    git(repo, "update-index", "--add", "--cacheinfo", f"120000,{sha},{rel}")
    path = repo / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(target.encode())


def new_repo(tmp, name):
    repo = Path(tmp) / name
    repo.mkdir()
    git(repo, "init", "-q")
    git(repo, "config", "core.symlinks", "false")
    return repo.resolve()


def quiet_main(argv):
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        return portable.main(argv)


def materializer():
    with tempfile.TemporaryDirectory() as tmp:
        repo = new_repo(tmp, "links")
        assert portable.symlinks_off(repo)
        (repo / "skills" / "x").mkdir(parents=True)
        (repo / "skills" / "x" / "SKILL.md").write_text("x\n")
        text_link(repo, ".agents/skills/x", "../../skills/x")
        text_link(repo, ".claude/skills/x", "../../.agents/skills/x")
        text_link(repo, ".claude/all", "../.agents/skills")
        text_link(repo, "notes/skill", "../skills/x/SKILL.md")
        assert portable.follow(repo / ".claude/skills/x/SKILL.md") == repo / "skills/x/SKILL.md"
        assert quiet_main(["check", "--root", str(repo)]) == 1
        done = portable.materialize(repo)
        assert len(done) == 4, done
        for rel in (".claude/skills/x/SKILL.md", ".agents/skills/x/SKILL.md", ".claude/all/x/SKILL.md", "notes/skill"):
            path = repo / rel
            assert path.is_file() and not path.is_symlink() and path.read_text() == "x\n", rel
        assert portable.materialize(repo) == [], "second run changed something"
        assert quiet_main(["check", "--root", str(repo)]) == 0

        for name, target in (("escape", "../../outside"), ("dotgit", "../.git"), ("absolute", "/etc"),
                             ("root", ".."), ("self", ".")):
            bad = new_repo(tmp, name)
            (bad / "d").mkdir()
            text_link(bad, "d/link", target)
            try:
                portable.materialize(bad)
            except ValueError:
                pass
            else:
                raise AssertionError(f"{name}: materialized {target}")
            assert (bad / "d/link").read_text() == target, f"{name}: changed the link file"
            assert quiet_main(["check", "--root", str(bad)]) == 2

        plain = Path(tmp) / "plain"
        plain.mkdir()
        assert portable.text_links(plain) == [], "not a repo"
        real = new_repo(tmp, "real")
        git(real, "config", "core.symlinks", "true")
        assert not portable.symlinks_off(real)
        (real / "skills" / "x").mkdir(parents=True)
        try:
            os.symlink("skills/x", str(real / "x"), target_is_directory=True)
        except OSError:  # Windows without symlink privilege
            print("SKIP: real-link no-op (cannot create symlinks here)")
        else:
            git(real, "add", "x")
            assert portable.text_links(real) == [] and portable.materialize(real) == []
            assert (real / "x").is_symlink()
    print("PASS: text-file links materialize, idempotent, refuse escapes, no-op for real links")


token_setup_batch()
materializer()
print("ALL PASS")
