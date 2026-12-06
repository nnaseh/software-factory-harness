#!/usr/bin/env bash
# Token budget: one picked skill, one issue slice, proof paths checked on disk.
# Fixtures live under /tmp. Does not push.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
PICK="$HARNESS/factory/bin/pick-skill"
SLICE="$HARNESS/factory/bin/slice-context"
PROOF="$HARNESS/factory/check-proof.sh"
export PYTHONDONTWRITEBYTECODE=1

tmp=$(mktemp -d /tmp/factory-harness-token.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

python3 -m py_compile "$PICK" "$SLICE" "$HARNESS/factory/bin/route" "$HARNESS/factory/bin/gate"
pass "python scripts compile"

pick_text() {
  python3 "$PICK" --text "$@"
}

expect_skill() {
  local want="$1"
  shift
  local out
  out=$(pick_text "$@")
  grep -q '^base: factory-mode$' <<<"$out" || fail "base missing for $want: $out"
  grep -q "^selected: ${want}$" <<<"$out" || fail "wanted $want, got: $out"
  grep -q "^path: skills/${want}/SKILL.md$" <<<"$out" || fail "path missing for $want: $out"
  [[ $(grep -c '^path: skills/' <<<"$out") -eq 1 ]] || fail "more than one skill path: $out"
  python3 - "$HARNESS" "$out" "$want" "$*" <<'PY'
import re, sys
from pathlib import Path
root, text, selected, query = Path(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4].lower()
names = [p.name for p in (root / "skills").iterdir() if (p / "SKILL.md").is_file()]
if len(names) != 21:
    raise SystemExit(f"expected 21 skills, found {len(names)}")
mentioned = [name for name in names if re.search(rf"(?<![A-Za-z0-9-]){re.escape(name)}(?![A-Za-z0-9-])", text)]
allowed = {"factory-mode", selected}
extra = [
    name for name in mentioned
    if name not in allowed and name not in query and name.replace("-", " ") not in query
]
if extra:
    raise SystemExit(f"dumped extra skills {extra} in:\n{text}")
if "factory-mode" not in mentioned or selected not in mentioned:
    raise SystemExit(f"missing base or selected in:\n{text}")
if text.count("skills/") != 1:
    raise SystemExit(f"skill path dumped more than once:\n{text}")
PY
}

expect_skill tdd "test-first bugfix with a failing test"
expect_skill blast-radius "diff risk of this change"
expect_skill runtime-proof "runtime proof for the screen"
expect_skill interrogate "adversarial review of the change"
expect_skill architect "module and API boundaries"
expect_skill architect "draw an architecture diagram"
expect_skill architect "document the approval workflow"
expect_skill typescript-practices "edit src/Button.tsx"
expect_skill rust-practices "fix the clippy warnings in the cargo crate"
expect_skill design-review "ui design review of the settings screenshot against the brief"
expect_skill design-review --step reviewer-ui "design review of the change"
expect_skill repeated-mistakes "repeated mistakes in this repo"
expect_skill workspace-architect "design a workspace stage contract in CONTEXT.md"
expect_skill boundary-review --step reviewer-security "review the change"
expect_skill boundary-review --step reviewer-security "Fix bug in login.ts token check"
expect_skill tdd --step builder "Fix the CI workflow cache key"
expect_skill tdd --step builder "draw an architecture diagram"
expect_skill boundary-review --step reviewer-security "use the tdd skill"
expect_skill attack-the-premise --step intake "review the change"
expect_skill design-review --step reviewer-ui "review the change"
expect_skill experience-review --step reviewer-ux "review the change"
expect_skill prove-it-works --step approver "review the change"
pass "pick-skill selects factory-mode plus one specialist"

out=$(pick_text --pack rust "change in the rust crate")
grep -q '^selected: rust-practices$' <<<"$out" && grep -q '^reason: .*active pack' <<<"$out" || fail "--pack rust: $out"
out=$(pick_text --pack design "ui design review of the page")
grep -q '^selected: design-review$' <<<"$out" && grep -q '^reason: .*active pack' <<<"$out" || fail "--pack design: $out"
pass "--pack rust and --pack design resolve to their skills"

generic=$(python3 "$PICK" --json "add a settings page")
python3 - "$generic" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
assert set(data) == {"base", "selected", "path", "reason"}, data
assert data["base"] == "factory-mode"
assert data["selected"] != "factory-mode", data
assert data["path"] == f"skills/{data['selected']}/SKILL.md"
assert data["path"].count("skills/") == 1
PY
again=$(python3 "$PICK" --json "add a settings page")
[[ "$generic" == "$again" ]] || fail "pick-skill is not deterministic"
pass "pick-skill stays off the meta skills unless named, and is deterministic"

grep -q 'pick-skill' "$HARNESS/factory/bin/route" || fail "route does not call pick-skill"
# core.symlinks=false leaves the skill links as text files; follow them.
factory_skill=$(python3 "$HARNESS/factory/bin/portable.py" follow "$HARNESS/.claude/skills/factory/SKILL.md")
grep -q 'slice-context' "${factory_skill%$'\r'}" || fail "factory skill missing slice-context"
grep -q 'pick-skill' "$HARNESS/skills/factory-mode/SKILL.md" || fail "factory-mode missing pick-skill"
grep -q 'pick-skill' "$HARNESS/install.sh" || fail "install.sh missing pick-skill"
grep -q 'slice-context' "$HARNESS/install.sh" || fail "install.sh missing slice-context"
grep -q 'check-proof.sh' "$HARNESS/install.sh" || fail "install.sh missing check-proof.sh"
pass "pick-skill is wired into route, factory skills, and install.sh"

for agent in builder intake spec-writer approver verifier reviewer-code reviewer-security reviewer-ui reviewer-ux; do
  file="$HARNESS/.claude/agents/$agent.md"
  grep -q 'factory-mode/worker.md' "$file" || fail "$agent missing worker.md"
  grep -q 'pick-skill' "$file" || fail "$agent missing pick-skill"
  grep -q 'slice-context' "$file" || fail "$agent missing slice-context"
  grep -q 'Do not load any other skill' "$file" || fail "$agent can still load every skill"
done
for role in explorer implementer reviewer verifier; do
  file="$HARNESS/manager/roles/$role.md"
  grep -q 'pick-skill' "$file" || fail "$role missing pick-skill"
  grep -q 'slice-context' "$file" || fail "$role missing slice-context"
done
pass "roles load factory-mode plus the picker, not the whole tree"

mkdir -p "$tmp/proof"
printf 'PROOFBODY-SENTINEL-do-not-paste\n' >"$tmp/proof/dark-mode.txt"
: >"$tmp/proof/empty.txt"
set +e
ok_out=$(bash "$PROOF" --root "$tmp" proof/dark-mode.txt 2>&1)
ok_code=$?
empty_out=$(bash "$PROOF" --root "$tmp" proof/empty.txt 2>&1)
empty_code=$?
miss_out=$(bash "$PROOF" --root "$tmp" proof/missing.txt 2>&1)
miss_code=$?
set -e
[[ "$ok_code" -eq 0 ]] || fail "present proof failed: $ok_out"
grep -q 'proof: ok proof/dark-mode.txt' <<<"$ok_out" || fail "missing ok line: $ok_out"
grep -q 'PROOFBODY-SENTINEL' <<<"$ok_out" && fail "proof contents leaked: $ok_out"
[[ "$empty_code" -ne 0 ]] || fail "empty proof was accepted: $empty_out"
grep -q 'proof: empty proof/empty.txt' <<<"$empty_out" || fail "empty proof not named: $empty_out"
[[ "$miss_code" -ne 0 ]] || fail "missing proof was accepted: $miss_out"
grep -q 'proof: missing proof/missing.txt' <<<"$miss_out" || fail "missing proof not named: $miss_out"
set +e
template_out=$(bash "$PROOF" --root "$HARNESS" 2>&1)
template_code=$?
set -e
[[ "$template_code" -eq 0 ]] || fail "template feature map required a placeholder proof: $template_out"
[[ -z "$template_out" ]] || fail "template proof check printed: $template_out"

cat >"$tmp/feature-map.md" <<'EOF'
# Feature map

## Dark mode

- Proof file: `proof/dark-mode.txt`
- Issue: 12

## Billing

- Proof file: `proof/billing.txt`
- Issue: 99
EOF
mkdir -p "$tmp/maproot/proof"
printf 'x\n' >"$tmp/maproot/proof/dark-mode.txt"
printf 'y\n' >"$tmp/maproot/proof/billing.txt"
set +e
map_out=$(bash "$PROOF" --root "$tmp/maproot" --map "$tmp/feature-map.md" 2>&1)
map_code=$?
set -e
[[ "$map_code" -eq 0 ]] || fail "mapped proofs failed: $map_out"
grep -q 'proof/dark-mode.txt' <<<"$map_out" || fail "map check skipped dark mode: $map_out"
grep -q 'proof/billing.txt' <<<"$map_out" || fail "map check skipped billing: $map_out"
grep -q 'PROOFBODY-SENTINEL' <<<"$map_out" && fail "map check pasted proof contents"

for file in \
  "$HARNESS/.claude/agents/builder.md" \
  "$HARNESS/.claude/agents/reviewer-code.md" \
  "$HARNESS/.claude/agents/reviewer-security.md" \
  "$HARNESS/.claude/agents/reviewer-ui.md" \
  "$HARNESS/.claude/agents/reviewer-ux.md" \
  "$HARNESS/manager/roles/implementer.md" \
  "$HARNESS/manager/roles/reviewer.md" \
  "$HARNESS/manager/templates/evidence.json" \
  "$HARNESS/.harness/feature-map.md"
do
  grep -q 'check-proof.sh' "$file" || fail "$file does not name check-proof.sh"
  grep -qi 'do not paste\|do not embed' "$file" || fail "$file does not forbid pasting proof contents"
  grep -q 'PROOFBODY-SENTINEL' "$file" && fail "$file embeds a proof body"
done
pass "proof checks use paths and do not embed file contents"

cat >"$tmp/findings.log" <<'EOF'
# Findings log
# id	timestamp	source	summary
proof-gap	2026-11-22T00:00:00Z	review-code.md	issue 12 dark mode missing proof
typo	2026-11-22T00:00:01Z	review-ui.md	issue 99 unrelated copy
other	2026-11-22T00:00:02Z	review-code.md	issue 120 not this one
EOF
slice=$(python3 "$SLICE" --issue 12 --findings "$tmp/findings.log" --map "$tmp/feature-map.md" --max-lines 40)
grep -q 'issue 12 dark mode' <<<"$slice" || fail "slice missed issue 12: $slice"
grep -q 'Dark mode' <<<"$slice" || fail "slice missed the dark mode section: $slice"
grep -q 'issue 99' <<<"$slice" && fail "slice included issue 99: $slice"
grep -q 'Billing' <<<"$slice" && fail "slice included Billing: $slice"
grep -q 'issue 120' <<<"$slice" && fail "slice included issue 120: $slice"
path_slice=$(python3 "$SLICE" --query 'proof/billing.txt' --findings "$tmp/findings.log" --map "$tmp/feature-map.md")
grep -q 'Billing' <<<"$path_slice" || fail "path query missed Billing: $path_slice"
grep -q 'Dark mode' <<<"$path_slice" && fail "path query included Dark mode: $path_slice"

long="$tmp/long-map.md"
{
  echo "## Wide feature"
  echo "- Issue: 7"
  i=1
  while [[ "$i" -le 30 ]]; do
    printf 'line-%s unique-tail-%s\n' "$i" "$i"
    i=$((i + 1))
  done
} >"$long"
capped=$(python3 "$SLICE" --issue 7 --findings "$tmp/findings.log" --map "$long" --max-lines 5)
grep -q '# truncated' <<<"$capped" || fail "slice did not cap lines: $capped"
grep -q 'unique-tail-30' <<<"$capped" && fail "slice kept a line past the cap: $capped"
pass "slice-context returns only the matching issue and caps lines"

echo "ALL PASS"
