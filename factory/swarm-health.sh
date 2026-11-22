#!/usr/bin/env bash
# Read-only swarm health. No network, no model calls, no merges, no writes.
#
# Reads factory/jobs/*/job.json and .harness/findings.log.
# Prints five lines, each a rule, a value, and ok or warn:
#   entropy, error propagation, hypothesis diversity, selection pressure, replication.
# Thresholds live in factory/config.json under swarm_health.
#
# Workers come from a job's workers array, or from the job itself when that
# array is absent. A findings line whose id is swarm-worker is one more worker.
# Summary tokens: approach= skill= hypothesis= area= parallel= built_on=.
# built_on= on any finding adds an edge when that child has no parent yet.
#
# entropy: distinct approach-or-skill labels / workers, mean of parallel groups
#   of size 2 or more. No such group scores 1.
# error propagation: share of built_on edges whose parent gate latest is FAIL.
#   Latest is the last round-*/checks.md GATE line, else job.json gate.
# hypothesis diversity: distinct hypotheses / distinct areas. No data scores 1.
# selection pressure: share of labeled workers on the single most common
#   approach (skill is the label when approach is empty). No labels score 0.
# replication: share of PASS results marked reproduced (job.json reproduced, or
#   Replication: reproduced / REPLAY: PASS in a round file). No passes score 1.
#
# --require-hypotheses N prints how many distinct hypotheses N parallel
# attempts must cover: max(1, min(N, ceil(exploration * N))). exploration in
# config.json is 0 (exploit) through 1 (explore).
set -euo pipefail

script_dir=$(cd -P "$(dirname "$0")" && pwd)
repo=$(cd -P "$script_dir/.." && pwd)
export SWARM_REPO="$repo"

python3 - "$@" <<'PY'
import argparse
import json
import math
import re
import sys
from pathlib import Path

REPO = Path(__import__("os").environ["SWARM_REPO"])
TOKEN = re.compile(r"\b(approach|skill|hypothesis|area|parallel|built_on)=([^\s]+)")
GATE_LINE = re.compile(r"^GATE:\s*(PASS|FAIL)\s*$", re.M)
DEFAULTS = {
    "entropy_min": 0.5,
    "error_propagation_max": 0.0,
    "hypothesis_diversity_min": 0.5,
    "selection_pressure_max": 0.6,
    "replication_min": 1.0,
}


def die(msg):
    print(f"swarm-health: {msg}", file=sys.stderr)
    sys.exit(2)


def load_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except FileNotFoundError:
        die(f"missing {path}")
    except json.JSONDecodeError as exc:
        die(f"invalid JSON in {path}: {exc}")


def thresholds(cfg):
    raw = cfg.get("swarm_health") or {}
    if not isinstance(raw, dict):
        die("swarm_health must be an object")
    out = dict(DEFAULTS)
    for key, default in DEFAULTS.items():
        if key not in raw:
            continue
        value = raw[key]
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            die(f"swarm_health.{key} must be a number")
        out[key] = float(value)
    return out


def exploration(cfg):
    if "exploration" not in cfg:
        return 0.5
    value = cfg["exploration"]
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        die("exploration must be a number from 0 to 1")
    if value < 0 or value > 1:
        die("exploration must be a number from 0 to 1")
    return float(value)


def require_hypotheses(explore, workers):
    try:
        n = int(workers)
    except (TypeError, ValueError):
        die("require-hypotheses needs an integer N >= 1")
    if str(workers).strip() != str(n) or n < 1:
        die("require-hypotheses needs an integer N >= 1")
    needed = math.ceil((explore * n) - 1e-9)
    if needed < 1:
        needed = 1
    if needed > n:
        needed = n
    return needed


def latest_gate(job_dir, job):
    verdicts = []
    if job_dir is not None and job_dir.is_dir():
        for path in sorted(job_dir.glob("round-*/checks.md")):
            found = GATE_LINE.findall(path.read_text(encoding="utf-8", errors="replace"))
            if found:
                verdicts.append(found[-1])
    if verdicts:
        return verdicts[-1]
    gate = str(job.get("gate") or "").strip().upper()
    if gate in {"PASS", "FAIL"}:
        return gate
    return ""


def reproduced_pass(job_dir, job, gate):
    if gate != "PASS":
        return None
    if "reproduced" in job:
        return bool(job["reproduced"])
    text = ""
    if job_dir is not None and job_dir.is_dir():
        for path in sorted(job_dir.glob("round-*/*")):
            if path.suffix in {".md", ".log"} and path.is_file():
                text += path.read_text(encoding="utf-8", errors="replace") + "\n"
    if re.search(r"Replication:\s*did not reproduce|REPLAY:\s*FAIL", text):
        return False
    if re.search(r"Replication:\s*reproduced|REPLAY:\s*PASS", text):
        return True
    return False


def blank_worker(parallel=""):
    return {
        "approach": "",
        "skill": "",
        "hypothesis": "",
        "area": "",
        "parallel": parallel,
    }


def worker_from(mapping, fallback_parallel=""):
    worker = blank_worker(str(mapping.get("parallel") or fallback_parallel or "").strip())
    for key in ("approach", "skill", "hypothesis", "area"):
        worker[key] = str(mapping.get(key) or "").strip()
    if mapping.get("parallel"):
        worker["parallel"] = str(mapping.get("parallel") or "").strip()
    return worker


def job_workers(job):
    raw = job.get("workers")
    if isinstance(raw, list) and raw:
        found = []
        for item in raw:
            if isinstance(item, dict):
                found.append(worker_from(item, str(job.get("parallel") or "")))
        if found:
            return found
    return [worker_from(job)]


def label_of(worker):
    return worker["approach"] or worker["skill"]


def read_findings(path):
    if path is None or not Path(path).is_file():
        return []
    rows = []
    for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 4:
            continue
        rows.append({
            "id": parts[0].strip(),
            "source": parts[2].strip(),
            "summary": "\t".join(parts[3:]).strip(),
        })
    return rows


def collect(jobs_dir, findings_path):
    workers = []
    edges = {}
    gates = {}
    reproduced = []
    root = Path(jobs_dir)
    job_dirs = []
    if root.is_dir():
        job_dirs = sorted(path for path in root.iterdir() if path.is_dir() and (path / "job.json").is_file())
    for job_dir in job_dirs:
        job = load_json(job_dir / "job.json")
        if not isinstance(job, dict):
            die(f"{job_dir / 'job.json'} must be an object")
        job_id = str(job.get("id") or job_dir.name).strip()
        job["id"] = job_id
        gates[job_id] = latest_gate(job_dir, job)
        flag = reproduced_pass(job_dir, job, gates[job_id])
        if flag is not None:
            reproduced.append(flag)
        parent = str(job.get("built_on") or "").strip()
        if parent:
            edges[job_id] = parent
        workers.extend(job_workers(job))
    for row in read_findings(findings_path):
        tokens = dict(TOKEN.findall(row["summary"]))
        parent = tokens.get("built_on", "").strip()
        child = row["source"]
        if parent and child and child not in edges:
            edges[child] = parent
        if row["id"] == "swarm-worker":
            workers.append(worker_from(tokens))
    return workers, edges, gates, reproduced


def mean_entropy(workers):
    groups = {}
    for worker in workers:
        name = label_of(worker)
        key = worker["parallel"]
        if not key or not name:
            continue
        groups.setdefault(key, []).append(name)
    spreads = []
    for labels in groups.values():
        if len(labels) < 2:
            continue
        spreads.append(len(set(labels)) / len(labels))
    if not spreads:
        return 1.0
    return sum(spreads) / len(spreads)


def diversity(workers):
    hypotheses = {worker["hypothesis"] for worker in workers if worker["hypothesis"]}
    areas = {worker["area"] for worker in workers if worker["area"]}
    if not hypotheses and not areas:
        return 1.0
    return len(hypotheses) / max(len(areas), 1)


def pressure(workers):
    labels = [label_of(worker) for worker in workers if label_of(worker)]
    if not labels:
        return 0.0
    lead = max(set(labels), key=lambda name: (labels.count(name), name))
    return labels.count(lead) / len(labels)


def propagation(edges, gates):
    if not edges:
        return 0.0
    bad = sum(1 for parent in edges.values() if gates.get(parent) == "FAIL")
    return bad / len(edges)


def replication(flags):
    if not flags:
        return 1.0
    return sum(1 for flag in flags if flag) / len(flags)


def fmt(value):
    return f"{value:.3f}"


def judge(value, bound, higher_is_ok):
    if higher_is_ok:
        return "ok" if value + 1e-12 >= bound else "warn"
    return "ok" if value <= bound + 1e-12 else "warn"


def report(jobs_dir, findings_path, cfg):
    limits = thresholds(cfg)
    workers, edges, gates, flags = collect(jobs_dir, findings_path)
    rows = (
        ("entropy", mean_entropy(workers), limits["entropy_min"], True),
        ("error propagation", propagation(edges, gates), limits["error_propagation_max"], False),
        ("hypothesis diversity", diversity(workers), limits["hypothesis_diversity_min"], True),
        ("selection pressure", pressure(workers), limits["selection_pressure_max"], False),
        ("replication", replication(flags), limits["replication_min"], True),
    )
    for name, value, bound, higher in rows:
        print(f"{name}: {fmt(value)} {judge(value, bound, higher)}")


def main(argv):
    parser = argparse.ArgumentParser(prog="swarm-health", add_help=True)
    parser.add_argument("--jobs", default=str(REPO / "factory" / "jobs"))
    parser.add_argument("--findings", default=str(REPO / ".harness" / "findings.log"))
    parser.add_argument("--config", default=str(REPO / "factory" / "config.json"))
    parser.add_argument("--require-hypotheses", default="")
    args = parser.parse_args(argv)
    cfg = load_json(args.config) if Path(args.config).is_file() else {}
    if not isinstance(cfg, dict):
        die("config must be an object")
    if args.require_hypotheses != "":
        print(require_hypotheses(exploration(cfg), args.require_hypotheses))
        return
    report(args.jobs, args.findings, cfg)


if __name__ == "__main__":
    main(sys.argv[1:])
PY
