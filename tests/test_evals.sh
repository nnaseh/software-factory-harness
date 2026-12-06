#!/usr/bin/env bash
# Local eval runner: pass, fail, banned command, and metrics counts.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
RUNNER="$HARNESS/factory/evals/run-evals.sh"
METRICS="$HARNESS/factory/metrics.sh"
tmp=$(mktemp -d /tmp/factory-harness-evals.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

python3 - "$HARNESS/factory/evals/schema.json" <<'PY'
import json, sys
schema = json.load(open(sys.argv[1]))
assert schema["required"] == ["id", "description", "command", "expect"]
expect = schema["properties"]["expect"]
assert expect["required"] == ["exit_code", "stdout_contains"]
print("schema fields")
PY
pass "schema.json describes an eval case"

mkdir -p "$tmp/ok/factory/evals/cases" "$tmp/bad/factory/evals/cases" "$tmp/ban/factory/evals/cases"
echo present >"$tmp/ok/README.md"
cat >"$tmp/ok/factory/evals/cases/one.json" <<'EOF'
{
  "id": "present",
  "description": "README exists",
  "command": "test -f README.md",
  "expect": {"exit_code": 0, "stdout_contains": []}
}
EOF
ok_out=$(bash "$RUNNER" --root "$tmp/ok")
grep -q 'PASS present' <<<"$ok_out" || fail "pass case: $ok_out"
pass "a local test command can pass"

cat >"$tmp/bad/factory/evals/cases/miss.json" <<'EOF'
{
  "id": "missing",
  "description": "file is absent",
  "command": "test -f missing-eval-file",
  "expect": {"exit_code": 0, "stdout_contains": []}
}
EOF
set +e
bad_out=$(bash "$RUNNER" --root "$tmp/bad" 2>&1)
bad_code=$?
set -e
[[ "$bad_code" -ne 0 ]] || fail "failing case exited 0: $bad_out"
grep -q 'FAIL missing' <<<"$bad_out" || fail "fail case output: $bad_out"
pass "a command that misses its expect fails the runner"

cat >"$tmp/ban/factory/evals/cases/net.json" <<'EOF'
{
  "id": "net",
  "description": "network client",
  "command": "curl http://127.0.0.1/nope",
  "expect": {"exit_code": 0, "stdout_contains": []}
}
EOF
cat >"$tmp/outside.sh" <<EOF
#!/bin/sh
echo ran > "$tmp/ran-outside"
EOF
chmod +x "$tmp/outside.sh"
cat >"$tmp/ban/factory/evals/cases/out.json" <<EOF
{
  "id": "outside",
  "description": "path leaves the repo",
  "command": "bash $tmp/outside.sh",
  "expect": {"exit_code": 0, "stdout_contains": []}
}
EOF
set +e
ban_out=$(bash "$RUNNER" --root "$tmp/ban" 2>&1)
ban_code=$?
set -e
[[ "$ban_code" -ne 0 ]] || fail "banned commands exited 0: $ban_out"
grep -q 'FAIL net: banned command' <<<"$ban_out" || fail "curl was not banned: $ban_out"
grep -q 'FAIL outside: banned command' <<<"$ban_out" || fail "outside path was not banned: $ban_out"
[[ ! -e "$tmp/ran-outside" ]] || fail "banned script ran"
pass "network and outside-repo commands are banned"

count_out=$(bash "$RUNNER" --count --root "$HARNESS")
grep -q 'eval_cases: 2' <<<"$count_out" || fail "harness count: $count_out"
grep -q 'eval_pass: 2' <<<"$count_out" || fail "harness pass count: $count_out"
grep -q 'eval_fail: 0' <<<"$count_out" || fail "harness fail count: $count_out"
pass "harness cases pass in --count"

repo="$tmp/repo"
mkdir -p "$repo"
git -C "$repo" init -b main >/dev/null
git -C "$repo" config core.autocrlf false
git -C "$repo" config user.email fixture@example.com
git -C "$repo" config user.name fixture
echo one >"$repo/a.txt"
git -C "$repo" add a.txt
git -C "$repo" commit -m "add one" >/dev/null
metrics_out=$(cd "$repo" && bash "$METRICS" "30 days")
grep -q 'eval_cases: 0' <<<"$metrics_out" || fail "empty metrics cases: $metrics_out"
grep -q 'eval_pass: 0' <<<"$metrics_out" || fail "empty metrics pass: $metrics_out"
grep -q 'eval_fail: 0' <<<"$metrics_out" || fail "empty metrics fail: $metrics_out"
pass "metrics prints zero eval counts when the repo has no cases"

echo "ALL PASS"
