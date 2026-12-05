"""Validate the portable manager package or one populated record, list record citations of paths, or render a feature map (Python 3.11+)."""

import argparse
from datetime import datetime
import json
from pathlib import Path, PureWindowsPath
import re
import sys
import tomllib
from urllib.parse import unquote

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "factory" / "bin"))
from portable import follow, symlinks_off  # git core.symlinks=false: links are text files or copies


RESULTS = {"PASS", "PARTIAL", "FAIL", "BLOCKED", "NOT_RUN"}
TASK_STATES = {"planned", "ready", "running", "blocked", "in_review", "accepted", "accepted_with_gaps", "failed", "cancelled"}
PHASES = {"map", "foundation", "scaffold", "depth", "polish", "harden"}
ROW_STATES = {"missing", "stub", "partial", "real", "retired"}
ROW_LABELS = {"real": "Done", "partial": "Partial", "stub": "Stub", "missing": "Missing", "retired": "Out of scope"}
COMMIT_POLICIES = {"user", "local"}
GATE_NAMES = ("map", "foundation", "scaffold")
MARKDOWN_SPECIAL = re.compile(r"([\\`*_<\[\]|&~$])")
VIEW_MARK = "Edit the record, then regenerate this view."
GATES = {"tool_qualification", "product_validation", "acceptance"}
CATEGORIES = {"SOURCE", "CALCULATION", "SIMULATION", "MEASUREMENT", "ASSUMPTION"}
SKILLS = ("project-memory", "engineering-evidence", "engineering-reporting", "engineering-change")
FIELDS = {
    "project": "id status root objective platform authority roles concurrency_limit retry_policy acceptance_criteria capability_proofs budgets source_bundle",
    "task": "id goal role owner status dependencies inputs owned_paths acceptance_criteria resource_limits attempts evidence review next_action",
    "handoff": "id task_id worker status input_revisions outputs checks assumptions blockers next_action",
    "evidence": "id task_id gate status kind_categories input_revisions outputs checks metrics created_at method limitations",
    "checkpoint": "id project_id updated_at authority active_tasks failure_episodes decisions blockers next_actions",
    "feature_map": "id project_id updated_at source gates rows",
    "signoff": "request_id requested_by summary risk evidence options decision decided_by decided_at notes",
}
LIST_FIELDS = set("roles acceptance_criteria capability_proofs dependencies inputs owned_paths attempts evidence input_revisions outputs checks assumptions blockers kind_categories metrics limitations active_tasks failure_episodes decisions next_actions rows options".split())
OBJECT_FIELDS = set("authority retry_policy budgets source_bundle resource_limits review worker gates".split())
PATH_BOUNDARY = frozenset(" \t\r\n\"'`=,;:()[]<>")


def nonempty(value):
    return isinstance(value, str) and bool(value.strip())


def oneof(value, choices):
    return isinstance(value, str) and value in choices


def timestamp(value):
    try:
        return isinstance(value, str) and datetime.fromisoformat(value.replace("Z", "+00:00")).tzinfo is not None
    except ValueError:
        return False


def validate_record(data, allow_template=False):
    """Return structural errors. This does not authenticate evidence or run tools."""
    errors = []
    def need(condition, message):
        if not condition:
            errors.append(message)
    def references(value, field):
        need(isinstance(value, list), f"{field} must be an array")
        if isinstance(value, list):
            need(all(nonempty(item) for item in value), f"{field} references must be nonempty strings")
    if not isinstance(data, dict):
        return ["record must be an object"]
    kind = data.get("kind")
    if not isinstance(kind, str) or kind not in FIELDS:
        return ["unknown or missing record kind"]
    need(type(data.get("schema_version")) is int and data["schema_version"] == 1, "schema_version must be 1")
    need(type(data.get("template")) is bool, "template must be a boolean")
    template = data.get("template") is True
    need(allow_template or not template, "template must be false for a populated record")
    for key in FIELDS[kind].split():
        need(key in data, f"missing {key}")
        if key in LIST_FIELDS:
            need(isinstance(data.get(key), list), f"{key} must be an array")
        if key in OBJECT_FIELDS:
            need(isinstance(data.get(key), dict), f"{key} must be an object")
    need(nonempty(data.get("id")), "id must be nonempty")
    if not template:
        for key in ("id", "task_id", "project_id"):
            if key in data:
                need(nonempty(data[key]) and not data[key].endswith("_ID"), f"replace placeholder {key}")
    if errors:
        return errors

    for field in ("capability_proofs", "dependencies", "owned_paths", "evidence", "active_tasks", "feature_rows", "named_gaps", "archive", "profiles"):
        if field in data:
            references(data[field], field)
    for field in ("inputs", "input_revisions", "outputs"):
        for entry in data.get(field, []):
            need(isinstance(entry, dict) and nonempty(entry.get("path")), f"{field}: revision requires a path")
            if isinstance(entry, dict):
                need(nonempty(entry.get("revision")), f"{field}: revision is required")
                digest = entry.get("sha256")
                need(digest is None or isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest), f"{field}: invalid SHA-256")
    checks = data.get("checks", [])
    for check in checks:
        if not isinstance(check, dict):
            errors.append("check must be an object")
            continue
        need(oneof(check.get("status"), RESULTS), "invalid check status")
        for key in ("name", "command", "expected"):
            need(nonempty(check.get(key)), f"check requires {key}")
        if check.get("status") == "PASS":
            need(nonempty(check.get("observed")) and nonempty(check.get("artifact")), "passing check needs observation and artifact")
    for criterion in data.get("acceptance_criteria", []):
        if not isinstance(criterion, dict):
            errors.append("acceptance criterion must be an object")
            continue
        for key in ("id", "requirement", "method", "threshold"):
            need(nonempty(criterion.get(key)), f"criterion requires {key}")
        need(oneof(criterion.get("gate"), GATES), "criterion requires a valid gate")

    if kind == "project":
        need(oneof(data["status"], {"UNCONFIGURED", "ACTIVE", "BLOCKED", "COMPLETE"}), "invalid project status")
        need(data["platform"] in (None, "codex", "claude-code"), "invalid platform")
        limit = data["concurrency_limit"]
        need(limit is None or type(limit) is int and limit > 0, "concurrency_limit must be null or a positive integer")
        attempts = data["retry_policy"].get("max_attempts_per_episode")
        need(type(attempts) is int and attempts > 0, "retry policy needs a positive total attempt limit")
        need(nonempty(data["retry_policy"].get("source")), "retry policy needs its source")
        if "commit_policy" in data:
            policy = data["commit_policy"]
            need(isinstance(policy, dict) and oneof(policy.get("checkpoint_commits"), COMMIT_POLICIES), "commit_policy needs checkpoint_commits of user or local")
            source = policy.get("source") if isinstance(policy, dict) else None
            need(nonempty(source), "commit_policy needs its source")
            if isinstance(policy, dict) and policy.get("checkpoint_commits") == "local":
                need(nonempty(source) and not source.lower().startswith("default"), "local checkpoint commits need the user's recorded decision or the project's rule")
        if not template and oneof(data["status"], {"ACTIVE", "COMPLETE"}):
            root = data["root"]
            need(nonempty(root) and (Path(root).is_absolute() or PureWindowsPath(root).is_absolute()), "active project requires an absolute root")
            need(nonempty(data["objective"]), "active project requires an objective")
            need(data["platform"] is not None, "active project requires a platform")
            for key in ("instructions", "requirements", "tasks", "evidence", "checkpoint"):
                need(nonempty(data["authority"].get(key)), f"active project requires authority.{key}")
    elif kind == "task":
        need(oneof(data["status"], TASK_STATES), "invalid task status")
        need(data.get("phase") is None or oneof(data.get("phase"), PHASES), "invalid task phase")
        review = data["review"]
        need(oneof(review.get("verdict"), RESULTS), "invalid review verdict")
        need(type(review.get("required_independent")) is bool, "review.required_independent must be boolean")
        need(type(review.get("independent")) is bool, "review.independent must be boolean")
        references(review.get("evidence"), "review.evidence")
        closed = oneof(data["status"], {"accepted", "accepted_with_gaps"})
        if not template and (closed or oneof(data["status"], {"ready", "running", "in_review"})):
            need(nonempty(data["goal"]) and nonempty(data["role"]), "scoped task requires goal and role")
            need(bool(data["acceptance_criteria"]), "scoped task requires acceptance criteria")
        if not template and (closed or oneof(data["status"], {"running", "in_review"})):
            need(nonempty(data["owner"]), "executed task requires its actual owner")
        if data["status"] == "accepted":
            need(review.get("verdict") == "PASS", "accepted task requires passing review")
        if data["status"] == "accepted_with_gaps":
            need(review.get("verdict") in ("PASS", "PARTIAL"), "task accepted with gaps requires a PASS or PARTIAL review")
            need(isinstance(data.get("named_gaps"), list) and bool(data.get("named_gaps")), "task accepted with gaps requires named_gaps")
            need(nonempty(data.get("gap_decision")), "task accepted with gaps requires the user's gap_decision")
        if closed:
            need(nonempty(review.get("reviewer_id")), "accepted task requires an identified reviewer")
            need(nonempty(review.get("policy_source")), "accepted task requires its review policy source")
            if review.get("required_independent") is True:
                need(review.get("independent") is True, "project review policy requires independent review")
            elif review.get("required_independent") is False:
                source = review.get("policy_source")
                need(nonempty(source) and not source.lower().startswith("default"), "relaxed review requires explicit project policy or task-risk rationale")
            if review.get("independent") is True:
                need(review.get("reviewer_id") != data["owner"], "independent reviewer must differ from implementer")
            need(bool(data["evidence"]) and bool(review.get("evidence")), "accepted task requires task and review evidence")
        for number, attempt in enumerate(data["attempts"], 1):
            if not isinstance(attempt, dict):
                errors.append("attempt must be an object")
                continue
            need(type(attempt.get("number")) is int and attempt["number"] == number, "attempt numbers must be consecutive from 1")
            need(nonempty(attempt.get("episode_id")), "attempt requires episode_id")
            need(timestamp(attempt.get("started_at")), "attempt requires started_at with timezone")
            need(oneof(attempt.get("outcome"), RESULTS), "attempt requires an outcome")
            references(attempt.get("evidence"), "attempt.evidence")
            need(attempt.get("ended_at") is None or timestamp(attempt["ended_at"]), "invalid attempt ended_at")
    elif kind in {"handoff", "evidence"}:
        need(oneof(data["status"], RESULTS), "invalid result status")
        if data["status"] == "PASS":
            need(bool(checks) and all(isinstance(c, dict) and c.get("status") == "PASS" for c in checks), "PASS requires observed passing checks")
        if kind == "handoff" and not template and data["status"] != "NOT_RUN":
            for key in ("id", "platform", "invocation_ref"):
                need(nonempty(data["worker"].get(key)), f"handoff worker requires {key}")
        if kind == "handoff" and "shared_requests" in data:
            requests = data["shared_requests"]
            need(isinstance(requests, list) and all(isinstance(r, dict) and nonempty(r.get("path")) and nonempty(r.get("change")) for r in requests), "shared_requests entries need a path and a change")
        if kind == "evidence":
            need(oneof(data["gate"], GATES), "invalid evidence gate")
            need(all(isinstance(c, str) and c in CATEGORIES for c in data["kind_categories"]), "invalid evidence category")
            if data["status"] == "PASS":
                need(nonempty(data["method"]) and timestamp(data["created_at"]), "PASS requires method and timestamp with timezone")
                need(bool(data["kind_categories"]), "PASS requires an evidence category")
            for metric in data["metrics"]:
                need(isinstance(metric, dict) and nonempty(metric.get("name")) and "value" in metric and nonempty(metric.get("unit")) and nonempty(metric.get("criterion_id")), "metric requires name, value, unit, and criterion_id")
    elif kind == "feature_map":
        if not template:
            need(timestamp(data["updated_at"]), "feature map requires updated_at with timezone")
            need(nonempty(data["source"]), "feature map requires its source")
        rows = [row for row in data["rows"] if isinstance(row, dict)]
        need(len(rows) == len(data["rows"]), "feature row must be an object")
        ids = [row.get("id") for row in rows]
        need(all(nonempty(i) for i in ids) and len(set(ids)) == len(ids), "feature rows require unique nonempty ids")
        for row in rows:
            need(nonempty(row.get("family")), "feature row requires family")
            need(oneof(row.get("status"), ROW_STATES), "invalid feature row status")
            references(row.get("receipts"), "feature row receipts")
            if row.get("status") in ("stub", "partial", "real"):
                need(nonempty(row.get("route")), "reachable feature row requires route")
            if row.get("status") in ("stub", "partial", "retired"):
                need(nonempty(row.get("reason")), "stub, partial, or retired feature row requires reason")
            if row.get("status") == "real":
                need(bool(row.get("receipts")), "real feature row requires a receipt")
        need("scaffold" in data["gates"], "feature map requires gates.scaffold")
        for name in GATE_NAMES:
            if name not in data["gates"]:
                continue
            gate = data["gates"][name]
            need(isinstance(gate, dict) and oneof(gate.get("status"), RESULTS), f"feature map requires gates.{name} with a result status")
            if isinstance(gate, dict):
                references(gate.get("evidence"), f"gates.{name}.evidence")
                if gate.get("status") == "PASS":
                    need(bool(gate.get("evidence")), f"passing {name} gate requires evidence")
                    if name == "map":
                        need(bool(rows), "passing map gate requires at least one row")
                    if name == "scaffold":
                        need(bool(rows) and all(row.get("status") != "missing" for row in rows), "passing scaffold gate requires every row to exist")
    elif kind == "checkpoint" and not template:
        need(timestamp(data["updated_at"]), "checkpoint requires updated_at with timezone")
        for episode in data["failure_episodes"]:
            if not isinstance(episode, dict):
                errors.append("failure episode must be an object")
                continue
            need(nonempty(episode.get("id")) and nonempty(episode.get("task_id")), "failure episode requires id and task_id")
            count = episode.get("attempt_count")
            need(type(count) is int and count >= 0, "failure episode requires a nonnegative attempt_count")
            need(oneof(episode.get("status"), {"open", "resolved"}), "invalid failure episode status")
            references(episode.get("evidence"), "failure_episode.evidence")
    if kind == "signoff" and template:
        need(data.get("decided_by") == "", "signoff template decided_by must stay empty for a human decision")
    return errors


def verify_package(root):
    errors = []
    required = ["manager/HARNESS.md", "manager/CORE.md", "manager/CONTRACTS.md", "manager/SKILLS.md", "manager/HANDOFF.md", "manager/profiles/re-creation.md", "prompts/KICKOFF.md"]
    required += [f".agents/skills/{name}/SKILL.md" for name in SKILLS]
    required += [f"manager/roles/{role}.md" for role in ("explorer", "implementer", "reviewer")]
    required += [f"manager/adapters/{provider}.md" for provider in ("codex", "claude-code", "antigravity")]
    required += [f"manager/adapters/{provider}-agents/em-{role}.{extension}" for provider, extension in (("codex", "toml"), ("claude", "md")) for role in ("explorer", "implementer", "reviewer")]
    for relative in required:
        if not follow(root / relative).is_file():
            errors.append(f"missing package file: {relative}")
    for name in SKILLS:
        path = follow(root / ".agents" / "skills" / name / "SKILL.md")
        if not path.is_file():
            continue
        canonical = root / "skills" / name / "SKILL.md"
        # A copy counts only in a core.symlinks=false checkout (materialized links).
        if not canonical.is_file() or (path.resolve() != canonical.resolve()
                                       and not (symlinks_off(root) and path.read_bytes() == canonical.read_bytes())):
            errors.append(f"{name}: discovery path is not the canonical skills/{name} tree")
        content = path.read_text(encoding="utf-8")
        header = re.match(r"\A---\n(.*?)\n---(?:\n|$)", content, re.DOTALL)
        description = re.search(r"^description: *([^\n]*)$", header[1], re.MULTILINE) if header else None
        if not header or not re.search(rf"^name: {re.escape(name)}$", header[1], re.MULTILINE) or not description or not description[1].strip().strip("\"'").strip():
            errors.append(f"{name}: missing or mismatched skill name/description")
    for kind in FIELDS:
        path = root / "manager" / "templates" / f"{kind}.json"
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            errors.extend(f"{path.name}: {e}" for e in validate_record(data, allow_template=True))
            if not isinstance(data, dict) or data.get("template") is not True or data.get("kind") != kind:
                errors.append(f"{path.name}: must remain an unconfigured {kind} template")
            initial = {"project": "UNCONFIGURED", "task": "planned", "handoff": "NOT_RUN", "evidence": "NOT_RUN"}
            if isinstance(data, dict) and kind in initial and data.get("status") != initial[kind]:
                errors.append(f"{path.name}: template must not claim execution or acceptance")
            if isinstance(data, dict) and kind == "feature_map":
                gates = data.get("gates") if isinstance(data.get("gates"), dict) else {}
                states = [gates[name].get("status") if isinstance(gates.get(name), dict) else None for name in GATE_NAMES]
                if data.get("rows") or any(state != "NOT_RUN" for state in states):
                    errors.append(f"{path.name}: template must not claim rows or a passed gate")
        except (OSError, ValueError) as exc:
            errors.append(f"{path.name}: {exc}")
    for path in (root / "manager" / "adapters" / "claude-agents").glob("*.md"):
        frontmatter = path.read_text(encoding="utf-8").split("---", 2)
        if len(frontmatter) != 3 or frontmatter[0].strip() or not all(re.search(rf"^{key}:\s*\S", frontmatter[1], re.MULTILINE) for key in ("name", "description")):
            errors.append(f"{path.name}: missing Claude agent frontmatter")
        skills = re.search(r"^skills: *\[([^\]\n]*)\] *$", frontmatter[1], re.MULTILINE) if len(frontmatter) == 3 else None
        names = [name.strip().strip("\"'") for name in skills[1].split(",")] if skills else []
        if "engineering-evidence" not in names:
            errors.append(f"{path.name}: missing engineering-evidence preload in skills list")
        for name in names:
            if name not in SKILLS or not follow(root / ".agents" / "skills" / name / "SKILL.md").is_file():
                errors.append(f"{path.name}: unavailable bundled skill {name}")
    for path in (root / "manager" / "adapters" / "codex-agents").glob("*.toml"):
        try:
            config = tomllib.loads(path.read_text(encoding="utf-8"))
            if not all(nonempty(config.get(k)) for k in ("name", "description", "developer_instructions")):
                errors.append(f"{path.name}: missing native agent fields")
            if "skills" in config:
                errors.append(f"{path.name}: unsupported Codex skills field; use explicit instructions")
            if "project_root/.agents/skills/engineering-evidence/SKILL.md" not in str(config.get("developer_instructions", "")):
                errors.append(f"{path.name}: missing explicit engineering-evidence skill read")
        except (OSError, ValueError) as exc:
            errors.append(f"{path.name}: {exc}")
    for base in (root / "manager", root / "prompts", root / ".agents" / "skills"):
        for path in base.rglob("*.md"):
            content = path.read_text(encoding="utf-8")
            if re.search(r"^(<<<<<<< |=======|>>>>>>> )", content, re.MULTILINE):
                errors.append(f"{path.relative_to(root)}: unresolved conflict marker")
            for target in re.findall(r"\[[^\]]+\]\(([^)]+)\)", content):
                target = target.strip("<>").split("#", 1)[0]
                if target and not re.match(r"[a-zA-Z][a-zA-Z0-9+.-]*:", target):
                    if not (path.parent / unquote(target)).exists():
                        errors.append(f"{path.relative_to(root)}: missing Markdown target {target}")
    return errors


def _prefix(root):
    return root.replace("\\", "/").rstrip("/") + "/" if root else None


def _normal(text, prefix):
    text = text.replace("\\", "/")
    return re.sub(re.escape(prefix), "", text, flags=re.IGNORECASE) if prefix else text


def _target(target, prefix):
    path = _normal(target.strip(), prefix).strip("/")
    while path.startswith("./"):
        path = path[2:]
    return "" if path == "." else path


def _cites(text, target):
    """True when text names target, a path under it, or a folder that contains it."""
    parts = target.split("/")
    for size in range(len(parts), 1 if len(parts) > 1 else 0, -1):
        candidate = "/".join(parts[:size])
        under = size == len(parts)
        start = text.find(candidate)
        while start != -1:
            end = start + len(candidate)
            before, after = text[start - 1:start] if start else "", text[end:end + 1]
            dotted = text[max(0, start - 2):start] == "./" and (start == 2 or text[start - 3:start - 2] in PATH_BOUNDARY)
            if (not before or before in PATH_BOUNDARY or dotted) and (
                not after or after in PATH_BOUNDARY or (after == "/" and under) or (after == "." and text[end + 1:end + 2] in ("", " ", "\n"))
            ):
                return True
            start = text.find(candidate, start + 1)
    return False


def find_citations(records, targets, root=None):
    """Return (target, record, field) for every record string that cites a target path."""
    prefix = _prefix(root)
    wanted = [(target, _target(target, prefix)) for target in targets]
    hits = []
    def walk(value, name, field):
        if isinstance(value, dict):
            for key, item in value.items():
                walk(item, name, f"{field}.{key}" if field else str(key))
        elif isinstance(value, list):
            for index, item in enumerate(value):
                walk(item, name, f"{field}[{index}]")
        elif isinstance(value, str):
            text = _normal(value, prefix)
            hits.extend((target, name, field) for target, path in wanted if path and _cites(text, path))
    for name, data in records.items():
        walk(data, name, "")
    return hits


def check_cited(records_dir, paths, root):
    """Print the record citations of paths; fail when any path is cited."""
    errors = [] if paths else ["--cited needs at least one path"]
    for target in paths:
        path = _target(target, _prefix(root))
        if not path or path.startswith("../") or Path(path).is_absolute() or PureWindowsPath(path).is_absolute():
            errors.append(f"{target}: give a path inside the project root")
    records = {}
    if not records_dir.is_dir():
        errors.append(f"{records_dir}: not a records directory")
    for path in sorted(records_dir.rglob("*.json")):
        try:
            records[path.relative_to(records_dir).as_posix()] = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            errors.append(f"{path}: {exc}")
    if not records and not errors:
        errors.append(f"no JSON records under {records_dir}")
    hits = find_citations(records, paths, root)
    for target, name, field in hits:
        print(f"CITED {target}: {name} {field}")
    errors += [f"{target} is cited by records; removing it needs the user's approval and a record update" for target in dict.fromkeys(t for t, _, _ in hits)]
    if errors:
        print("FAIL:\n" + "\n".join(f"- {error}" for error in errors))
        return 1
    print(f"PASS: no record under {records_dir} cites the given paths; text matching only.")
    return 0


def _cell(value):
    """Return one Markdown table cell that shows the value as written: whitespace collapsed, Markdown escaped."""
    if value is None:
        return ""
    if isinstance(value, list):
        value = ", ".join(item if isinstance(item, str) else json.dumps(item, ensure_ascii=False) for item in value)
    elif not isinstance(value, str):
        value = json.dumps(value, ensure_ascii=False)
    return MARKDOWN_SPECIAL.sub(r"\\\1", " ".join(value.split()))


def _display_path(path):
    """Return path relative to the current directory when it is inside it, otherwise its file name."""
    try:
        return path.resolve().relative_to(Path.cwd().resolve()).as_posix()
    except ValueError:
        return path.name


def render_feature_map(data, source_name):
    """Return the Markdown view of a feature-map record that passed validate_record."""
    rows = data["rows"]
    lines = [
        "# Feature map",
        "",
        f"_Generated from `{source_name}` by the harness source's `tools/verify_manager.py --render-feature-map`. {VIEW_MARK}_",
        "",
        f"- Source: {_cell(data['source'])}",
        f"- Updated: {_cell(data['updated_at'])}",
    ]
    for name in GATE_NAMES:
        gate = data["gates"].get(name)
        if isinstance(gate, dict):
            lines.append(f"- {name.capitalize()} gate: {gate['status']}" + (f" ({_cell(gate['evidence'])})" if gate["evidence"] else ""))
    lines += ["", "| Status | Rows |", "| --- | --- |"]
    lines += [f"| {label} | {sum(row['status'] == state for row in rows)} |" for state, label in ROW_LABELS.items()]
    lines.append(f"| Total | {len(rows)} |")
    for family in dict.fromkeys(row["family"] for row in rows):
        lines += ["", f"## {_cell(family)}", "", "| ID | Route | Reference | Capability | Status | Reason | Receipts |", "| --- | --- | --- | --- | --- | --- | --- |"]
        lines += ["| " + " | ".join(_cell(value) for value in (row["id"], row.get("route"), row.get("reference"), row.get("capability"), ROW_LABELS[row["status"]], row.get("reason"), row.get("receipts"))) + " |" for row in rows if row["family"] == family]
    return "\n".join(lines) + "\n"


def render_command(record_path, out):
    """Validate one feature-map record, then write its Markdown view to out or to standard output as UTF-8 with LF."""
    try:
        data = json.loads(record_path.read_text(encoding="utf-8"))
        errors = validate_record(data)
        if not errors and data["kind"] != "feature_map":
            errors = [f"{record_path}: expected a feature_map record, found {data['kind']}"]
        if not errors and out is not None:
            if out.resolve() == record_path.resolve():
                errors = ["--out must name a file other than the record"]
            elif out.exists() and VIEW_MARK not in out.read_text(encoding="utf-8", errors="replace"):
                errors = [f"{out} exists and is not a generated view; move it before rendering"]
    except (OSError, ValueError) as exc:
        errors = [str(exc)]
    if errors:
        print("FAIL:\n" + "\n".join(f"- {error}" for error in errors))
        return 1
    data_bytes = render_feature_map(data, _display_path(record_path)).encode("utf-8")
    if out is None:
        stream = getattr(sys.stdout, "buffer", None)
        if stream is None:
            sys.stdout.write(data_bytes.decode("utf-8"))
        else:
            sys.stdout.flush()
            stream.write(data_bytes)
            stream.flush()
        return 0
    try:
        out.write_bytes(data_bytes)
    except OSError as exc:
        print(f"FAIL:\n- {exc}")
        return 1
    print(f"PASS: wrote {out} from {record_path}; the record stays authoritative.")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--record", type=Path, help="validate one populated record instead of the package")
    parser.add_argument("--cited", type=Path, metavar="RECORDS_DIR", help="list records under RECORDS_DIR that cite the given paths; fail when any is cited")
    parser.add_argument("--root", default=str(Path.cwd()), help="absolute project root stripped from cited text (default: current directory)")
    parser.add_argument("--render-feature-map", type=Path, metavar="RECORD", help="validate one feature-map record and print its Markdown view")
    parser.add_argument("--out", type=Path, help="with --render-feature-map, write the view to this file with LF line endings")
    parser.add_argument("paths", nargs="*", help="project paths to check with --cited")
    args = parser.parse_args()
    if sum(option is not None for option in (args.record, args.cited, args.render_feature_map)) > 1:
        parser.error("--record, --cited, and --render-feature-map cannot be combined")
    if args.out is not None and args.render_feature_map is None:
        parser.error("--out requires --render-feature-map")
    if args.cited:
        return check_cited(args.cited, args.paths, args.root)
    if args.paths:
        parser.error("paths require --cited")
    if args.render_feature_map:
        return render_command(args.render_feature_map, args.out)
    try:
        errors = validate_record(json.loads(args.record.read_text(encoding="utf-8"))) if args.record else verify_package(Path(__file__).resolve().parents[1])
    except (OSError, ValueError) as exc:
        errors = [str(exc)]
    if errors:
        print("FAIL:\n" + "\n".join(f"- {error}" for error in errors))
        return 1
    print("PASS: record structure; evidence truth and referenced files require manager review." if args.record else "PASS: portable manager files, skills/bindings, templates, Markdown references, and Codex TOML; live provider execution not tested.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
