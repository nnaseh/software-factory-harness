"""Windows portability checks that run on every OS: token-setup batch mode, git text links, path spellings."""
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path, PureWindowsPath
from unittest import mock

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "factory" / "bin"))
import portable  # noqa: E402

QUESTIONS = 5


def load_bin(name):
    """factory/bin/<name> as a fresh module."""
    path = str(ROOT / "factory" / "bin" / name)
    mod = "factory_" + name.replace("-", "_")
    loader = importlib.machinery.SourceFileLoader(mod, path)
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(mod, loader))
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
    ts = load_bin("token-setup")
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
        (repo / "big").write_text("a" * 5000)  # too big to be a stand-in: never read as a link
        assert portable.follow(repo / "big" / "x") == repo / "big" / "x"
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


def win_paths():
    """Git Bash spellings, checked in Windows mode on any OS. Drive spellings never reach cygpath."""
    real_run = portable.subprocess.run

    def no_cygpath(*args, **kwargs):
        raise AssertionError(f"cygpath called: {args}")

    portable.subprocess.run = no_cygpath
    try:
        assert portable.native_path("/c/Users/foo", windows=True) == "C:\\Users\\foo"
        assert portable.native_path("/cygdrive/c/Users/foo", windows=True) == "C:\\Users\\foo"
        assert portable.same_path("/c/Users/foo", "C:\\Users\\foo", windows=True)
    finally:
        portable.subprocess.run = real_run

    def fake_cygpath(argv, **kwargs):
        assert argv == ["cygpath", "-w", "/tmp/x"], argv
        return subprocess.CompletedProcess(argv, 0, "C:\\Users\\foo\\Temp\\x\n", "")

    def missing_cygpath(*args, **kwargs):
        raise OSError("no cygpath")

    for fake, want in ((fake_cygpath, "C:\\Users\\foo\\Temp\\x"), (missing_cygpath, "/tmp/x")):
        portable.subprocess.run = fake
        try:
            assert portable.native_path("/tmp/x", windows=True) == want, fake
        finally:
            portable.subprocess.run = real_run

    for msys in ("/c/Users/foo", "/C/Users/foo", "/cygdrive/c/Users/foo"):
        got = portable.native_path(msys, windows=True, cygpath=False)
        assert got == "C:\\Users\\foo", (msys, got)
        assert portable.native_path(msys, windows=False) == msys
        assert portable.same_path(msys, "C:\\Users\\foo", windows=True), msys
    for native in ("C:\\Users\\foo", "C:/Users/foo", "docs/x", "docs\\x"):
        assert portable.native_path(native, windows=True, cygpath=False) == native
    assert portable.native_path("/c", windows=True, cygpath=False) == "C:\\"
    assert portable.native_path("/cfoo/x", windows=True, cygpath=False) == "/cfoo/x"
    for a, b in (("/c/Users/foo", "C:\\Users\\foo"), ("C:/Users/foo", "c:\\users\\FOO\\"), ("/c/Users/foo", "C:/Users/foo")):
        assert portable.same_path(a, b, windows=True), (a, b)
    for a, b in (("/c/Users/foo", "C:\\Users\\bar"), ("/c/Users/foo", "D:\\Users\\foo"), ("C:\\a", "C:\\a\\b")):
        assert not portable.same_path(a, b, windows=True), (a, b)
    assert not portable.same_path("/c/Users/foo", "C:\\Users\\foo", windows=False)
    assert portable.same_path("/x/y/", "/x/y", windows=False)
    # Path("/c/x") on Windows is current-drive \c\x; the C:\c\ form must never appear.
    for msys in ("/c/Users/foo", "/cygdrive/c/Users/foo"):
        for windows in (True, False):
            got = portable.native_path(msys, windows=windows, cygpath=False).replace("\\", "/").lower()
            assert not got.startswith("c:/c/") and not got.startswith("c:/cygdrive"), got
        want = "C:/Users/foo" if os.name == "nt" else msys
        assert portable.follow(msys).as_posix() == want, (msys, portable.follow(msys))
    print("PASS: native_path and same_path read /c/x, /cygdrive/c/x and C:\\x as one path in Windows mode only")


def job_folder():
    """The `Job folder:` match in factory/bin/job, for any spelling of the folder."""
    folder = "C:\\repo\\factory\\jobs\\001-ui"
    needle = re.compile("Job folder: " + portable.path_regex(folder, windows=True))
    for text in ("Job folder: C:\\repo\\factory\\jobs\\001-ui\\ go",
                 "Job folder: C:\\repo/factory/jobs/001-ui/ go",
                 "Job folder: C:/repo/factory/jobs/001-ui/",
                 "Job folder: c:\\Repo\\factory\\jobs\\001-UI\\",
                 "Job folder: /c/repo/factory/jobs/001-ui/",
                 "Job folder: /cygdrive/c/repo/factory/jobs/001-ui/",
                 json.dumps({"content": "Job folder: C:\\repo\\factory\\jobs\\001-ui\\ go"})):
        assert needle.search(text), text
    for text in ("Job folder: C:\\repo\\factory\\jobs\\001-ui-2\\ go",
                 "Job folder: C:/repo/factory/jobs/001-ui-2/",
                 "Job folder: D:\\repo\\factory\\jobs\\001-ui\\",
                 "Job folder: C:\\repo\\factory\\jobs\\001-ui"):
        assert not needle.search(text), text
    posix = re.compile("Job folder: " + portable.path_regex("/tmp/repo/factory/jobs/001-ui", windows=False))
    assert posix.search("Job folder: /tmp/repo/factory/jobs/001-ui/ go")
    assert not posix.search("Job folder: /tmp/repo/factory/jobs/001-ui-2/ go")

    slug = lambda s: re.sub(r"[^A-Za-z0-9]", "-", s)  # noqa: E731
    slugs = {slug(s) for s in portable.path_spellings("C:\\repo", windows=True)}
    assert {"C--repo", "-c-repo"} <= slugs, slugs
    assert {slug(s) for s in portable.path_spellings("/c/repo", windows=True)} >= {"C--repo", "-c-repo"}
    assert portable.path_spellings("/tmp/repo", windows=False) == ["/tmp/repo"]
    print("PASS: Job folder match takes mixed separators, JSON escapes, /c/ and C:\\, and rejects 001-ui-2")


def token_setup_posix_paths():
    assert PureWindowsPath("C:\\p\\docs\\AGENTS.md").relative_to("C:\\p").as_posix() == "docs/AGENTS.md"
    ts = load_bin("token-setup")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        (root / "docs" / "a").mkdir(parents=True)
        (root / "docs" / "a" / "AGENTS.md").write_text("x\n")
        notes = []
        ts.list_nested_agents(root, notes)
        assert notes == ["nested AGENTS.md docs/a/AGENTS.md"], notes
    print("PASS: token-setup prints relative paths with /")


def job_cost_lookup():
    """job's transcript lookup: slug from one spelling of the repo, Job folder line in another."""
    with tempfile.TemporaryDirectory() as tmp:
        repo = Path(tmp).resolve() / "repo"
        (repo / "factory" / "jobs" / "001-ui").mkdir(parents=True)
        (repo / "factory" / "jobs" / "001-ui-2").mkdir()
        (repo / "factory" / "config.json").write_text((ROOT / "factory" / "config.json").read_text())
        cfg = Path(tmp) / "claude"
        old = {k: os.environ.get(k) for k in ("HARNESS_FACTORY_ROOT", "CLAUDE_CONFIG_DIR")}
        os.environ.update(HARNESS_FACTORY_ROOT=str(repo), CLAUDE_CONFIG_DIR=str(cfg))
        try:
            job = load_bin("job")
            slug = re.sub(r"[^A-Za-z0-9]", "-", portable.path_spellings(str(repo))[-1])
            d = cfg / "projects" / slug / "s1" / "subagents"
            d.mkdir(parents=True)
            mixed = str(repo) + "\\factory/jobs\\001-ui\\"  # separators the job's own spelling does not use
            usage = {"input_tokens": 1000000, "output_tokens": 0}
            for name, folder in (("agent-1", mixed), ("agent-2", str(repo) + "/factory/jobs/001-ui-2/")):
                lines = [{"message": {"content": f"Job folder: {folder} go"}},
                         {"type": "assistant", "message": {"id": name, "model": "claude-sonnet-5-5", "usage": usage}}]
                (d / f"{name}.jsonl").write_text("\n".join(json.dumps(x) for x in lines) + "\n")
            total, unpriced = job.cost_usd({"id": "001-ui"})
            assert (total, unpriced) == (2.0, []), (total, unpriced)

            # Windows: repo and job folder known as C:\...\Temp\..., transcript logged by Git Bash as /tmp/....
            # The repo is the fake Temp one too, so the stub cygpath below also maps it, whatever the real Temp is.
            temp = "C:\\Users\\someuser\\AppData\\Local\\Temp"
            d = cfg / "projects" / "-tmp-harness-r3-jobc-repo" / "s1" / "subagents"
            d.mkdir(parents=True)
            for name, job_id in (("agent-1", "001-ui"), ("agent-2", "001-ui-2")):
                lines = [{"message": {"content": f"Job folder: /tmp/harness-r3-jobc/repo/factory/jobs/{job_id}/ go"}},
                         {"type": "assistant", "message": {"id": name, "model": "claude-sonnet-5-5", "usage": usage}}]
                (d / f"{name}.jsonl").write_text("\n".join(json.dumps(x) for x in lines) + "\n")

            def cygpath(argv, **kwargs):
                flag, arg = argv[1:]
                out = temp + arg[4:].replace("/", "\\") if flag == "-w" else "/tmp" + arg[len(temp):].replace("\\", "/")
                return subprocess.CompletedProcess(argv, 0, out + "\n", "")

            real = (portable.subprocess.run, job.job_dir, job.path_regex, job.path_spellings, job.REPO)
            portable.subprocess.run = cygpath
            job.REPO = temp + "\\harness-r3-jobc\\repo"
            job.job_dir = lambda i: job.REPO + "\\factory\\jobs\\" + i
            job.path_regex = lambda p: portable.path_regex(p, windows=True)
            job.path_spellings = lambda p: portable.path_spellings(p, windows=True)
            try:
                got = job.cost_usd({"id": "001-ui"})
                assert got == (2.0, []), got
            finally:
                portable.subprocess.run, job.job_dir, job.path_regex, job.path_spellings, job.REPO = real
        finally:
            for k, v in old.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
    print("PASS: job cost lookup finds a mixed-separator Job folder line and skips 001-ui-2")


def win_tmp_alias():
    """Git Bash's /tmp maps to a Windows Temp folder; a Job folder logged as /tmp/... still matches."""
    temp = "C:\\Users\\someuser\\AppData\\Local\\Temp"
    rest = "\\harness-r3-jobc\\repo\\factory\\jobs\\001-ui"
    win = temp + rest
    tmp_line = "Job folder: /tmp" + rest.replace("\\", "/") + "/"
    real_run = portable.subprocess.run

    def fake(u_to_tmp):
        def run(argv, **kwargs):
            assert argv[0] == "cygpath", argv
            flag, arg = argv[1:]
            if flag == "-w":
                assert arg.startswith("/tmp"), argv
                out = temp + arg[4:].replace("/", "\\")
            else:
                fwd = arg.replace("\\", "/")[len(temp):]
                out = ("/tmp" if u_to_tmp else "/c/Users/someuser/AppData/Local/Temp") + fwd
            return subprocess.CompletedProcess(argv, 0, out + "\n", "")
        return run

    for u_to_tmp in (True, False):
        portable.subprocess.run = fake(u_to_tmp)
        try:
            needle = re.compile("Job folder: " + portable.path_regex(win, windows=True))
            assert needle.search(tmp_line + " go"), u_to_tmp
            assert needle.search(json.dumps({"c": tmp_line.replace("/", "\\")})), u_to_tmp
            assert needle.search(tmp_line.upper().replace("JOB FOLDER", "Job folder")), u_to_tmp
            assert not needle.search(tmp_line.replace("001-ui/", "001-ui-2/")), u_to_tmp
            assert not needle.search(tmp_line.rstrip("/")), u_to_tmp
            for spelled in (win + "\\", win.replace("\\", "/") + "/", "/c" + win[2:].replace("\\", "/") + "/"):
                assert needle.search("Job folder: " + spelled), spelled
            assert "/tmp" + rest.replace("\\", "/") in portable.path_spellings(win, windows=True)
            assert portable.same_path("/tmp" + rest.replace("\\", "/"), win, windows=True)
        finally:
            portable.subprocess.run = real_run
    # Not under /tmp's folder: no /tmp alias, and a mere name prefix (Temp2) is not a component prefix.
    portable.subprocess.run = fake(False)
    try:
        assert not any(s.startswith("/tmp") for s in portable.path_spellings(temp + "2\\x", windows=True))
    finally:
        portable.subprocess.run = real_run

    # cygpath -u answering a bare root must not add a match-everything alternative.
    def root(argv, **kwargs):
        return subprocess.CompletedProcess(argv, 0, "/\n" if argv[1] == "-u" else "X:\\none\n", "")

    portable.subprocess.run = root
    try:
        needle = re.compile("Job folder: " + portable.path_regex(win, windows=True))
        assert needle.search("Job folder: " + win + "\\")
        assert not needle.search("Job folder: /etc/x/") and not needle.search(tmp_line)
        assert "/" not in portable.path_spellings(win, windows=True)
    finally:
        portable.subprocess.run = real_run

    def missing(*args, **kwargs):
        raise OSError("no cygpath")

    sep = r"[/\\]+"
    fwd = win.replace("\\", "/")
    portable.subprocess.run = missing
    try:
        assert portable.path_spellings(win, windows=True) == [win, fwd, "/c" + fwd[2:]]
        assert portable.path_regex(win, windows=True) == "(?i:(?:C:|/cygdrive/C|/C)%s%s)" % (
            sep, "".join(re.escape(p) + sep for p in win[3:].split("\\")))
    finally:
        portable.subprocess.run = real_run

    def no_cygpath(*args, **kwargs):
        raise AssertionError(f"cygpath called: {args}")

    portable.subprocess.run = no_cygpath
    try:
        assert portable.path_spellings("/tmp/x", windows=False) == ["/tmp/x"]
        assert portable.path_regex("/tmp/x", windows=False) == sep + "tmp" + sep + "x" + sep
    finally:
        portable.subprocess.run = real_run
    print("PASS: Windows Temp folder also matches its Git Bash /tmp spelling; POSIX never calls cygpath")


def win_short_temp():
    """TEMP given as an 8.3 short name (SOMEUS~1) still yields the /tmp alias for the long path, and back."""
    short = "C:\\Users\\SOMEUS~1\\AppData\\Local\\Temp"
    long = "C:\\Users\\someuser.name\\AppData\\Local\\Temp"
    rest = "\\harness-r3-jobc\\repo\\factory\\jobs\\001-ui"
    real = (portable.subprocess.run, getattr(portable, "_long_path", None))

    def run_for(tmp_native):
        def run(argv, **kwargs):
            flag, arg = argv[1:]
            out = tmp_native if (flag, arg) == ("-w", "/tmp") else "/c/" + arg[3:].replace("\\", "/")
            return subprocess.CompletedProcess(argv, 0, out + "\n", "")
        return run

    portable._long_path = lambda p: p.replace("SOMEUS~1", "someuser.name")
    try:
        for tmp_native, job in ((short, long + rest), (long, short + rest)):
            portable.subprocess.run = run_for(tmp_native)
            assert "/tmp" + rest.replace("\\", "/") in portable.path_spellings(job, windows=True), (tmp_native, job)
            needle = re.compile("Job folder: " + portable.path_regex(job, windows=True))
            assert needle.search("Job folder: /tmp" + rest.replace("\\", "/") + "/ go"), (tmp_native, job)
    finally:
        portable.subprocess.run, portable._long_path = real
    assert portable._long_path(short) == short or os.name == "nt"  # identity off Windows
    print("PASS: 8.3 short Temp name still matches the /tmp spelling")


def gate_native_paths():
    """gate uses job.json's worktree and the hook's transcript path natively, though Git Bash wrote /c/..."""
    gate = load_bin("gate")
    cwds, opened = [], []

    def run(argv, **kwargs):
        cwds.append(kwargs.get("cwd"))
        return subprocess.CompletedProcess(argv, 1, "", "stop")

    def fake_open(path, *args, **kwargs):
        opened.append(str(path))
        return io.StringIO(json.dumps({"message": {"content": "Job: 001-wt. go"}}) + "\n")

    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "jobs" / "001-wt").mkdir(parents=True)
        (Path(tmp) / "jobs" / "001-wt" / "job.json").write_text(json.dumps({"worktree": "/c/Users/foo/wt", "round": 1}))
        real = (subprocess.run, sys.stdin)
        gate.FACTORY = Path(tmp)
        gate.native_path = lambda p: portable.native_path(p, windows=True, cygpath=False)
        gate.open = fake_open
        subprocess.run = run
        sys.stdin = io.StringIO(json.dumps({"agent_transcript_path": "/c/Users/foo/t.jsonl"}))
        try:
            for call in (lambda: gate.gate("001-wt", merge=False), gate.hook):
                try:
                    with contextlib.redirect_stderr(io.StringIO()):
                        call()
                except SystemExit:
                    pass
        finally:
            subprocess.run, sys.stdin = real
    assert cwds == ["C:\\Users\\foo\\wt"] * 2, cwds
    assert opened == ["C:\\Users\\foo\\t.jsonl"], opened
    print("PASS: gate turns a Git Bash worktree and transcript path into native ones")


def job_flow_repo():
    """job flow init --repo /c/... records repo and worktree natively, not as \\c\\... on the current drive."""
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        (root / "factory").mkdir()
        (root / "factory" / "config.json").write_text((ROOT / "factory" / "config.json").read_text())
        with mock.patch.dict(os.environ, {"HARNESS_FACTORY_ROOT": str(root)}):
            job = load_bin("job")
        job.native_path = lambda p: portable.native_path(p, windows=True, cygpath=False)
        with contextlib.redirect_stdout(io.StringIO()):
            job.cmd_flow_init([], {"issue": "1", "title": "x", "repo": "/c/Users/foo/r"})
        data = json.loads(next((root / "factory" / "jobs").glob("*/job.json")).read_text())
        # A job.json written elsewhere with a Git Bash spelling is converted when job reads it.
        path = root / "factory" / "jobs" / "009-x" / "job.json"
        path.parent.mkdir()
        path.write_text(json.dumps({"id": "009-x", "worktree": "/c/Users/foo/wt", "repo": "/c/Users/foo/r"}))
        got = job.load("009-x")
        # job holds each job lock until exit; Windows cannot delete the folder while one is open.
        for held in job._locks.values():
            held.close()
        job._locks.clear()
    want = "C:\\Users\\foo\\r"
    assert data["repo"].endswith(want) and want in data["worktree"], data
    assert (got["worktree"], got["repo"]) == ("C:\\Users\\foo\\wt", want), got
    print("PASS: job flow init stores a Git Bash --repo in native spelling")


token_setup_batch()
materializer()
win_paths()
job_folder()
token_setup_posix_paths()
job_cost_lookup()
win_tmp_alias()
win_short_temp()
gate_native_paths()
job_flow_repo()
print("ALL PASS")
