#!/usr/bin/env bash
# Project checks run when present. An empty install prints the nothing-found message.
# A nested checks.sh does not run the suite again. checks.sh checks its working
# directory's tree, so each fixture runs from inside its own folder.
set -euo pipefail

HARNESS=$(cd -P "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d /tmp/factory-harness-checks.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

plant() {
  local dest="$1"
  mkdir -p "$dest/factory"
  cp "$HARNESS/factory/checks.sh" "$dest/factory/checks.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$dest/factory/check-patterns.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$dest/factory/check-proof.sh"
  chmod +x "$dest/factory/checks.sh" "$dest/factory/check-patterns.sh" "$dest/factory/check-proof.sh"
}

empty="$tmp/empty"
plant "$empty"
mkdir -p "$empty/tools"
printf 'import pathlib; pathlib.Path("ran-stock").write_text("yes")\n' >"$empty/tools/verify_harness.py"
set +e
empty_out=$(cd "$empty" && bash factory/checks.sh 2>&1)
empty_code=$?
set -e
[[ "$empty_code" -eq 1 ]] || fail "stock-only checkout exited $empty_code: $empty_out"
grep -q 'found nothing to run' <<<"$empty_out" || fail "placeholder missing: $empty_out"
[[ ! -e "$empty/ran-stock" ]] || fail "stock verifier ran in an unconfigured checkout"
pass "unconfigured checkout keeps the placeholder"

proj="$tmp/proj"
plant "$proj"
mkdir -p "$proj/tests" "$proj/tools"
printf 'print("py-ok")\n' >"$proj/tests/ok.py"
cat >"$proj/tests/re.sh" <<EOF
#!/bin/bash
printf 'x\n' >> "$proj/hits"
bash "$proj/factory/checks.sh"
EOF
chmod +x "$proj/tests/re.sh"
printf 'import pathlib; pathlib.Path("ran-stock").write_text("yes")\n' >"$proj/tools/verify_harness.py"
(cd "$proj" && bash factory/checks.sh >/dev/null)
[[ "$(wc -l <"$proj/hits" | tr -d ' ')" == "1" ]] || fail "nested checks re-ran the suite: $(cat "$proj/hits")"
[[ -f "$proj/ran-stock" ]] || fail "project checkout skipped the harness verifier"
pass "project checks run once and do not re-enter"

bad="$tmp/bad"
plant "$bad"
mkdir -p "$bad/tests"
printf '#!/bin/bash\nexit 1\n' >"$bad/tests/bad.sh"
chmod +x "$bad/tests/bad.sh"
set +e
bad_out=$(cd "$bad" && bash factory/checks.sh 2>&1)
bad_code=$?
set -e
[[ "$bad_code" -ne 0 ]] || fail "failing project test was a pass: $bad_out"
pass "a failing project test fails checks.sh"

echo "ALL PASS"
