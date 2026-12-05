"""Focused contract and package regressions; no provider calls, and writes only under temporary folders."""

from contextlib import redirect_stderr, redirect_stdout
import copy
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
from verify_manager import find_citations, follow, main, render_feature_map, validate_record, verify_package


ROOT = Path(__file__).resolve().parents[1]


def record(kind):
    value = json.loads((ROOT / "manager" / "templates" / f"{kind}.json").read_text(encoding="utf-8"))
    value.update(template=False, id=f"{kind}-001")
    if "task_id" in value:
        value["task_id"] = "task-001"
    if "project_id" in value:
        value["project_id"] = "project-001"
    return value


CHECK = {"name": "example", "status": "PASS", "command": "documented test", "expected": "expected result", "observed": "observed result", "artifact": "evidence/result.txt"}
CRITERION = {"id": "criterion-001", "requirement": "example requirement", "method": "documented test", "threshold": "expected result", "gate": "acceptance"}
ROW = {"id": "HOME-01", "family": "home", "route": "Home > Library", "reference": "captures/home.png", "capability": None, "status": "real", "reason": None, "receipts": ["evidence/home-01.json"]}


class ContractTests(unittest.TestCase):
    def test_template_cannot_be_submitted_as_evidence(self):
        value = record("evidence")
        value["template"] = True
        self.assertTrue(validate_record(value))

    def test_empty_pass_is_rejected(self):
        value = record("evidence")
        value["status"] = "PASS"
        self.assertTrue(validate_record(value))

    def test_observed_pass_structure_is_valid(self):
        value = record("evidence")
        value.update(status="PASS", checks=[copy.deepcopy(CHECK)], method="documented method", created_at="2026-10-31T12:00:00Z", kind_categories=["MEASUREMENT"])
        self.assertEqual([], validate_record(value))
        value["checks"][0]["artifact"] = None
        self.assertTrue(validate_record(value))

    def test_failed_check_cannot_support_pass(self):
        value = record("handoff")
        value.update(status="PASS", checks=[dict(CHECK, status="FAIL")], worker={"id": "worker-1", "platform": "codex", "invocation_ref": "run-1"})
        self.assertTrue(validate_record(value))

    def test_self_review_cannot_accept_task(self):
        value = record("task")
        value.update(status="accepted", goal="example", owner="worker-1", acceptance_criteria=[CRITERION], evidence=["evidence/result.json"])
        value["review"].update(reviewer_id="worker-1", independent=True, verdict="PASS", evidence=["evidence/review.json"])
        self.assertTrue(validate_record(value))
        value["review"]["reviewer_id"] = "worker-2"
        self.assertEqual([], validate_record(value))

    def test_running_task_needs_criteria_and_owner(self):
        value = record("task")
        value.update(status="running", goal="example")
        self.assertTrue(validate_record(value))

    def test_proportional_review_requires_explicit_policy(self):
        value = record("task")
        value.update(status="accepted", goal="example", owner="manager", acceptance_criteria=[CRITERION], evidence=["evidence/result.json"])
        value["review"].update(required_independent=False, reviewer_id="manager", independent=False, verdict="PASS", evidence=["evidence/review.json"])
        self.assertTrue(validate_record(value))
        value["review"]["policy_source"] = "Task-risk decision: isolated reversible documentation edit with link validation."
        self.assertEqual([], validate_record(value))

    def test_accepted_with_gaps_needs_named_gaps_and_user_decision(self):
        value = record("task")
        value.update(status="accepted_with_gaps", goal="example", owner="worker-1", acceptance_criteria=[CRITERION], evidence=["evidence/result.json"])
        value["review"].update(reviewer_id="worker-2", independent=True, verdict="PARTIAL", evidence=["evidence/review.json"])
        self.assertTrue(validate_record(value))
        value["named_gaps"] = ["Collision sets are not built"]
        self.assertTrue(validate_record(value))
        value["gap_decision"] = "records/checkpoint.json: the user accepted the named gaps"
        self.assertEqual([], validate_record(value))
        value["review"]["verdict"] = "FAIL"
        self.assertTrue(validate_record(value))

    def test_partial_review_cannot_mark_task_accepted(self):
        value = record("task")
        value.update(status="accepted", goal="example", owner="worker-1", acceptance_criteria=[CRITERION], evidence=["evidence/result.json"], named_gaps=["gap"], gap_decision="user decision")
        value["review"].update(reviewer_id="worker-2", independent=True, verdict="PARTIAL", evidence=["evidence/review.json"])
        self.assertTrue(validate_record(value))

    def test_task_phase_must_be_known(self):
        value = record("task")
        value["phase"] = "deep"
        self.assertTrue(validate_record(value))
        for phase in ("foundation", "scaffold"):
            value["phase"] = phase
            self.assertEqual([], validate_record(value))

    def test_commit_policy_is_optional_and_local_needs_a_decision(self):
        value = record("project")
        self.assertEqual([], validate_record(value))
        del value["commit_policy"]
        self.assertEqual([], validate_record(value))
        value["commit_policy"] = {"checkpoint_commits": "local", "source": "default: each commit needs the user's instruction"}
        self.assertTrue(validate_record(value))
        value["commit_policy"]["source"] = "records/checkpoint.json: the user allowed local checkpoint commits on 2026-11-04"
        self.assertEqual([], validate_record(value))
        for invalid in ({"checkpoint_commits": "always", "source": "user decision"}, {"checkpoint_commits": "user"}, "local", None):
            with self.subTest(invalid=invalid):
                value["commit_policy"] = invalid
                self.assertTrue(validate_record(value))

    def test_shared_requests_need_path_and_change(self):
        value = record("handoff")
        value["shared_requests"] = [{"path": "src/core/contracts/motion.ts", "change": "Add stop() so the jog panel can halt motion."}]
        self.assertEqual([], validate_record(value))
        del value["shared_requests"]
        self.assertEqual([], validate_record(value))
        for invalid in ([{"path": "src/app/commands.ts"}], [{"path": "", "change": "rename"}], ["src/app/commands.ts"], {}):
            with self.subTest(invalid=invalid):
                value["shared_requests"] = invalid
                self.assertTrue(validate_record(value))

    def test_attempt_ledger_rejects_missing_history(self):
        value = record("task")
        value["attempts"] = [{"number": 2, "episode_id": "episode-1", "started_at": "2026-10-31T12:00:00Z", "ended_at": None, "outcome": "FAIL", "evidence": []}]
        self.assertTrue(validate_record(value))

    def test_checkpoint_requires_usable_time(self):
        value = record("checkpoint")
        value["updated_at"] = "2026-10-31T12:00:00"
        self.assertTrue(validate_record(value))
        value["updated_at"] = "2026-10-31T12:00:00Z"
        self.assertEqual([], validate_record(value))

    def test_malformed_hash_and_metric_are_rejected(self):
        value = record("evidence")
        value["input_revisions"] = [{"path": "input.txt", "revision": "r1", "sha256": "invalid"}]
        value["metrics"] = [{"name": "duration", "value": 1}]
        self.assertTrue(validate_record(value))

    def test_malformed_required_type_is_reported(self):
        value = record("task")
        value["review"] = []
        self.assertTrue(validate_record(value))

    def test_nonstring_status_and_kind_are_reported(self):
        value = record("task")
        value["status"] = []
        self.assertTrue(validate_record(value))
        value["kind"] = []
        self.assertTrue(validate_record(value))

    def test_reference_arrays_reject_null_objects_and_blank_strings(self):
        task = record("task")
        task.update(status="accepted", goal="example", owner="worker-1", acceptance_criteria=[CRITERION], evidence=["evidence/result.json"])
        task["review"].update(reviewer_id="worker-2", independent=True, verdict="PASS", evidence=["evidence/review.json"])
        task["attempts"] = [{"number": 1, "episode_id": "episode-1", "started_at": "2026-10-31T12:00:00Z", "ended_at": None, "outcome": "PASS", "evidence": ["evidence/run.json"]}]
        project = record("project")
        checkpoint = record("checkpoint")
        checkpoint["updated_at"] = "2026-10-31T12:00:00Z"
        checkpoint["failure_episodes"] = [{"id": "episode-1", "task_id": "task-001", "attempt_count": 1, "status": "resolved", "evidence": ["evidence/run.json"]}]
        cases = [(task, ("evidence",)), (task, ("review", "evidence")), (task, ("attempts", 0, "evidence")), (task, ("dependencies",)), (task, ("owned_paths",)), (project, ("capability_proofs",)), (checkpoint, ("active_tasks",)), (checkpoint, ("failure_episodes", 0, "evidence")), (task, ("feature_rows",)), (task, ("named_gaps",)), (checkpoint, ("archive",)), (project, ("profiles",))]
        for source, path in cases:
            self.assertEqual([], validate_record(source))
            for invalid in (None, {}, "", "   "):
                with self.subTest(path=path, invalid=invalid):
                    value = copy.deepcopy(source)
                    parent = value
                    for key in path[:-1]:
                        parent = parent[key]
                    parent[path[-1]] = [invalid]
                    self.assertTrue(validate_record(value))


class FeatureMapTests(unittest.TestCase):
    def feature_map(self, *rows):
        value = record("feature_map")
        value.update(updated_at="2026-11-02T12:00:00Z", source="reference captures", rows=[dict(ROW, **row) for row in rows])
        return value

    def test_rows_need_receipts_reasons_and_unique_ids(self):
        self.assertEqual([], validate_record(self.feature_map({}, {"id": "SIM-02", "status": "stub", "reason": "Scheduler not built", "receipts": []})))
        self.assertTrue(validate_record(self.feature_map({"receipts": []})))
        self.assertTrue(validate_record(self.feature_map({"status": "stub"})))
        self.assertTrue(validate_record(self.feature_map({"status": "done"})))
        self.assertTrue(validate_record(self.feature_map({}, {})))

    def test_scaffold_gate_needs_evidence_and_every_row(self):
        value = self.feature_map({}, {"id": "SIM-02", "status": "missing", "receipts": []})
        value["gates"]["scaffold"] = {"status": "PASS", "evidence": ["evidence/scaffold-gate.json"]}
        self.assertTrue(validate_record(value))
        value["rows"][1].update(status="stub", reason="Scheduler not built")
        self.assertEqual([], validate_record(value))
        value["gates"]["scaffold"]["evidence"] = []
        self.assertTrue(validate_record(value))

    def test_gates_are_checked_when_present(self):
        value = self.feature_map({})
        value["gates"]["foundation"] = {"status": "PASS", "evidence": []}
        self.assertTrue(validate_record(value))
        value["gates"]["foundation"]["evidence"] = ["evidence/foundation-gate.json"]
        value["gates"]["map"] = {"status": "PASS", "evidence": ["evidence/map-approval.json"]}
        self.assertEqual([], validate_record(value))
        value["gates"]["map"]["status"] = "done"
        self.assertTrue(validate_record(value))
        value["gates"]["map"]["status"] = "PASS"
        value["rows"] = []
        self.assertTrue(validate_record(value))
        older = self.feature_map({})
        older["gates"] = {"scaffold": {"status": "NOT_RUN", "evidence": []}}
        self.assertEqual([], validate_record(older))
        del older["gates"]["scaffold"]
        self.assertTrue(validate_record(older))

    def test_render_groups_rows_by_family_and_escapes_cells(self):
        value = self.feature_map(
            {"reference": "Ribbon > Home > <Group>"},
            {"id": "SIM-02", "family": "simulation", "route": "Simulation > Play", "status": "stub", "reason": "Scheduler | events not built", "capability": {"needs": "scheduler"}, "receipts": []},
            {"id": "HOME-02", "status": "retired", "route": None, "reason": "Out of scope:\nuses __init__ and *star* text", "receipts": []},
        )
        self.assertEqual([], validate_record(value))
        text = render_feature_map(value, "records/feature_map.json")
        self.assertIn("_Generated from `records/feature_map.json`", text)
        self.assertIn("- Map gate: NOT_RUN", text)
        self.assertIn("- Scaffold gate: NOT_RUN", text)
        self.assertIn("| Done | 1 |", text)
        self.assertIn("| Out of scope | 1 |", text)
        self.assertIn("| Total | 3 |", text)
        self.assertLess(text.index("## home"), text.index("| HOME-02 |"))
        self.assertLess(text.index("| HOME-02 |"), text.index("## simulation"))
        self.assertIn("Ribbon > Home > \\<Group>", text)
        self.assertIn("Scheduler \\| events not built", text)
        self.assertIn('{"needs": "scheduler"}', text)
        self.assertIn("Out of scope: uses \\_\\_init\\_\\_ and \\*star\\* text", text)
        self.assertTrue(text.endswith("\n") and "\r" not in text)

    def test_render_command_rejects_templates_and_other_kinds(self):
        task = record("task")
        template = (ROOT / "manager" / "templates" / "feature_map.json").read_text(encoding="utf-8")
        for text, message in ((json.dumps(task), "expected a feature_map record"), (template, "template must be false")):
            with self.subTest(message=message), patch.object(Path, "read_text", lambda path, *args, **kwargs: text), patch.object(sys, "argv", ["verify_manager.py", "--render-feature-map", "records/feature_map.json"]), redirect_stdout(io.StringIO()) as output:
                self.assertEqual(1, main())
            self.assertIn(message, output.getvalue())


class RenderCommandTests(unittest.TestCase):
    def run_main(self, *args):
        with patch.object(sys, "argv", ["verify_manager.py", *args]), redirect_stdout(io.StringIO()) as output:
            code = main()
        return code, output.getvalue()

    def write_map(self, folder):
        value = record("feature_map")
        value.update(updated_at="2026-11-04T12:00:00Z", source="reference captures", rows=[dict(ROW, route="Home → Library")])
        path = folder / "feature_map.json"
        path.write_text(json.dumps(value), encoding="utf-8")
        return path

    def test_out_writes_utf8_lf_and_protects_other_files(self):
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            source = self.write_map(folder)
            view = folder / "FEATURE_MAP.md"
            for _ in range(2):
                self.assertEqual(0, self.run_main("--render-feature-map", str(source), "--out", str(view))[0])
            data = view.read_bytes()
            self.assertNotIn(b"\r", data)
            self.assertIn("Home → Library", data.decode("utf-8"))
            original = source.read_bytes()
            self.assertEqual(1, self.run_main("--render-feature-map", str(source), "--out", str(source))[0])
            self.assertEqual(original, source.read_bytes())
            notes = folder / "NOTES.md"
            notes.write_bytes(b"hand-written\n")
            self.assertEqual(1, self.run_main("--render-feature-map", str(source), "--out", str(notes))[0])
            self.assertEqual(b"hand-written\n", notes.read_bytes())
            code, output = self.run_main("--render-feature-map", str(source), "--out", str(folder / "missing" / "view.md"))
            self.assertEqual(1, code)
            self.assertIn("FAIL", output)

    def test_standard_output_gets_utf8_lf_bytes(self):
        with tempfile.TemporaryDirectory() as name:
            source = self.write_map(Path(name))
            stream = io.TextIOWrapper(io.BytesIO(), encoding="cp1252", newline="\r\n")
            with patch.object(sys, "argv", ["verify_manager.py", "--render-feature-map", str(source)]), patch.object(sys, "stdout", stream):
                self.assertEqual(0, main())
            data = stream.buffer.getvalue()
        self.assertNotIn(b"\r", data)
        self.assertIn("Home → Library", data.decode("utf-8"))

    def test_modes_cannot_be_combined(self):
        for args in (("--record", "a.json", "--render-feature-map", "b.json"), ("--cited", "records", "--render-feature-map", "b.json"), ("--out", "view.md"), ("--render-feature-map", "b.json", "extra/path")):
            with self.subTest(args=args), patch.object(sys, "argv", ["verify_manager.py", *args]), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                main()


class CitationTests(unittest.TestCase):
    RECORDS = {
        "checkpoint.json": {"failure_episodes": [{"evidence": ["releases/0.1.0-development.4/BUILD-QUALIFICATION.json"]}]},
        "handoffs/I36.json": {"checks": [{"command": "pytest --basetemp=build/I36-attempt2 -q"}]},
        "tasks/I87.json": {"owned_paths": [".build/I87"]},
        "tasks/I90.json": {"inputs": [{"path": "C:\\Projects\\Robox Designer\\releases\\0.1.0-development.6\\sbom.json"}]},
        "tasks/I91.json": {"outputs": [{"path": "releases/0.1.0-development.10/notes.txt"}]},
    }

    def cited(self, *targets, root=None):
        return {target for target, _, _ in find_citations(self.RECORDS, targets, root)}

    def test_folder_is_cited_by_a_file_inside_it(self):
        self.assertEqual({"releases/0.1.0-development.4"}, self.cited("releases/0.1.0-development.4"))

    def test_similar_names_are_not_citations(self):
        self.assertEqual(set(), self.cited("releases/0.1.0-development.1", "build/I36", ".build/I8"))

    def test_command_text_and_paths_inside_a_cited_folder_are_cited(self):
        self.assertEqual({"build/I36-attempt2", ".build/I87/source/main.py"}, self.cited("build/I36-attempt2", ".build/I87/source/main.py"))

    def test_absolute_paths_need_the_project_root(self):
        self.assertEqual(set(), self.cited("releases/0.1.0-development.6"))
        self.assertEqual({"releases/0.1.0-development.6"}, self.cited("releases/0.1.0-development.6", root="c:/projects/robox designer"))


class SkillPackageTests(unittest.TestCase):
    def changed_text_errors(self, relative, change):
        original = Path.read_text
        # The path and its text-pointer target (core.symlinks=false) are the same file.
        targets = {ROOT / relative, follow(ROOT / relative)}
        def read(path, *args, **kwargs):
            text = original(path, *args, **kwargs)
            return change(text) if path in targets else text
        with patch.object(Path, "read_text", read):
            return verify_package(ROOT)

    def test_missing_skill_cannot_pass_as_complete_package(self):
        original = Path.is_file
        missing = ROOT / ".agents/skills/engineering-evidence/SKILL.md"
        missing = {missing, follow(missing)}  # same file via a text pointer (core.symlinks=false)
        with patch.object(Path, "is_file", lambda path: False if path in missing else original(path)):
            errors = verify_package(ROOT)
        self.assertIn("missing package file: .agents/skills/engineering-evidence/SKILL.md", errors)
        self.assertTrue(any("unavailable bundled skill engineering-evidence" in error for error in errors))

    def test_missing_profile_cannot_pass_as_complete_package(self):
        original = Path.is_file
        missing = ROOT / "manager/profiles/re-creation.md"
        with patch.object(Path, "is_file", lambda path: False if path == missing else original(path)):
            errors = verify_package(ROOT)
        self.assertIn("missing package file: manager/profiles/re-creation.md", errors)

    def test_modified_source_skill_is_detected(self):
        errors = self.changed_text_errors(".agents/skills/project-memory/SKILL.md", lambda text: text.replace("name: project-memory", "name: renamed-skill", 1))
        self.assertIn("project-memory: missing or mismatched skill name/description", errors)

    def test_claude_preload_must_resolve_to_bundled_skill(self):
        errors = self.changed_text_errors("manager/adapters/claude-agents/em-explorer.md", lambda text: text.replace("skills: [engineering-evidence]", "skills: [missing-skill]"))
        self.assertIn("em-explorer.md: missing engineering-evidence preload in skills list", errors)
        self.assertIn("em-explorer.md: unavailable bundled skill missing-skill", errors)

    def test_codex_requires_read_instruction_without_invented_field(self):
        errors = self.changed_text_errors("manager/adapters/codex-agents/em-explorer.toml", lambda text: 'skills = ["engineering-evidence"]\n' + text.replace("project_root/.agents/skills/engineering-evidence/SKILL.md", "unavailable/SKILL.md"))
        self.assertIn("em-explorer.toml: unsupported Codex skills field; use explicit instructions", errors)
        self.assertIn("em-explorer.toml: missing explicit engineering-evidence skill read", errors)

    def test_text_link_and_materialized_checkouts_pass(self):
        # git core.symlinks=false: links are text files, and after `portable.py materialize` copies.
        import shutil
        import subprocess
        from portable import materialize

        def git(repo, *args):
            return subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True).stdout

        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "harness"
            shutil.copytree(ROOT, repo, symlinks=True, ignore=shutil.ignore_patterns(".git", "__pycache__"))
            git(repo, "init", "-q")
            git(repo, "config", "core.symlinks", "false")
            for entry in git(ROOT, "ls-files", "-s", "-z", "--", ".agents/skills", ".claude/skills").split(b"\0"):
                meta, _, rel = entry.decode().partition("\t")
                if not meta.startswith("120000 "):
                    continue
                sha = meta.split()[1]
                git(repo, "update-index", "--add", "--cacheinfo", f"120000,{sha},{rel}")
                link = repo / rel
                if link.is_dir() and not link.is_symlink():
                    shutil.rmtree(link)
                else:
                    link.unlink()
                link.write_bytes(git(ROOT, "cat-file", "blob", sha))
            self.assertEqual(verify_package(repo), [])
            self.assertTrue(materialize(repo))
            self.assertEqual(verify_package(repo), [])
            git(repo, "config", "core.symlinks", "true")  # a real-symlink checkout still rejects copies
            self.assertIn("project-memory: discovery path is not the canonical skills/project-memory tree", verify_package(repo))


if __name__ == "__main__":
    unittest.main()
