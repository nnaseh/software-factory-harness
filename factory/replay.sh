#!/usr/bin/env bash
# Summarize one day's job logs and findings into .harness/replay/<date>.md.
# Then run promote-lessons. Proposals only, labeled factory:needs-human.
# Manual, or invoked by a routine with --routine. Never merges, pushes, or edits rules.
#
# Usage:
#   replay.sh [--date YYYY-MM-DD] [--jobs DIR] [--findings FILE] [--out DIR] [--promote PATH] [--routine]
set -euo pipefail

script_dir=$(cd -P "$(dirname "$0")" && pwd)
repo=$(cd -P "$script_dir/.." && pwd)
export REPLAY_REPO="$repo"
export REPLAY_FACTORY="$script_dir"

python3 - "$@" <<'PY'
import argparse
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(os.environ["REPLAY_REPO"])
FACTORY = Path(os.environ["REPLAY_FACTORY"])
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def die(msg):
    print(f"replay: {msg}", file=sys.stderr)
    sys.exit(2)


def read_job(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        die(f"invalid JSON in {path}: {exc}")
    if not isinstance(data, dict):
        die(f"{path} must be an object")
    return data


def mentions_day(job_dir, day):
    for path in job_dir.rglob("*"):
        if not path.is_file() or path.is_symlink() or path.name == "job.json":
            continue
        if path.suffix not in {".md", ".log", ".txt", ".json"}:
            continue
        if day in path.read_text(encoding="utf-8", errors="replace"):
            return True
    return False


def gate_lines(job_dir):
    lines = []
    for path in sorted(job_dir.glob("round-*/*")):
        if not path.is_file() or path.is_symlink() or path.suffix not in {".md", ".log"}:
            continue
        rel = path.relative_to(job_dir).as_posix()
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            stripped = line.strip()
            if stripped.startswith(("GATE:", "Replication:", "REPLAY:")):
                lines.append(f"  - {rel}: {stripped}")
    return lines


def job_on_day(job_dir, job, day):
    for key in ("started", "ended"):
        if str(job.get(key) or "").startswith(day):
            return True
    return mentions_day(job_dir, day)


def findings_on_day(path, day):
    if not path.is_file():
        return []
    rows = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) >= 2 and parts[1].startswith(day):
            rows.append(line)
    return rows


def summarize_jobs(jobs_dir, day):
    blocks = []
    root = Path(jobs_dir)
    if not root.is_dir():
        return blocks
    for job_dir in sorted(path for path in root.iterdir() if path.is_dir() and (path / "job.json").is_file()):
        job = read_job(job_dir / "job.json")
        if not job_on_day(job_dir, job, day):
            continue
        job_id = str(job.get("id") or job_dir.name)
        stage = str(job.get("stage") or "")
        title = str(job.get("title") or "")
        lines = [f"- {job_id} stage {stage} title {title}".rstrip()]
        lines.extend(gate_lines(job_dir))
        blocks.append("\n".join(lines))
    return blocks


def promote(script, findings):
    res = subprocess.run(["bash", str(script), str(findings)], capture_output=True, text=True)
    if res.returncode != 0:
        die((res.stderr or res.stdout).strip() or f"promote-lessons exited {res.returncode}")
    return (res.stdout or "").rstrip() or "promoted: 0"


def main(argv):
    parser = argparse.ArgumentParser(prog="replay", add_help=True)
    parser.add_argument("--date", default=datetime.now(timezone.utc).strftime("%Y-%m-%d"))
    parser.add_argument("--jobs", default=str(REPO / "factory" / "jobs"))
    parser.add_argument("--findings", default=str(REPO / ".harness" / "findings.log"))
    parser.add_argument("--out", default=str(REPO / ".harness" / "replay"))
    parser.add_argument("--promote", default=str(FACTORY / "promote-lessons.sh"))
    parser.add_argument("--routine", action="store_true")
    args = parser.parse_args(argv)
    if not DATE.match(args.date):
        die("date must be YYYY-MM-DD")
    promote_path = Path(args.promote)
    if not promote_path.is_file():
        die(f"missing {promote_path}")
    findings = Path(args.findings)
    jobs = summarize_jobs(args.jobs, args.date)
    found = findings_on_day(findings, args.date)
    lessons = promote(promote_path, findings)
    invoked = "routine" if args.routine else "manual"
    body = [
        f"# Replay {args.date}",
        "",
        "Proposals only. This file is a factory:needs-human proposal. It does not merge, push, or edit rules.",
        "",
        f"Invoked: {invoked}",
        "",
        "## Jobs",
        "",
        f"jobs: {len(jobs)}",
        "",
    ]
    if jobs:
        body.append("\n\n".join(jobs))
        body.append("")
    body.extend([
        "## Findings",
        "",
        f"findings: {len(found)}",
        "",
    ])
    if found:
        body.extend(f"- {line}" for line in found)
        body.append("")
    body.extend([
        "## Promoted lessons",
        "",
        lessons,
        "",
        "Make a check only as a factory:needs-human proposal. Do not merge.",
        "",
    ])
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    dest = out_dir / f"{args.date}.md"
    tmp = out_dir / f".{args.date}.md.tmp"
    tmp.write_text("\n".join(body), encoding="utf-8")
    tmp.replace(dest)
    print(dest)


if __name__ == "__main__":
    main(sys.argv[1:])
PY
