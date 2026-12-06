# Shared test helpers. Source it: . "$HARNESS/tests/lib.sh". Defines functions only.

# copy_gate DEST_BIN_DIR: the gate and the portable.py it imports, gate executable.
# Source dir: $GATE_SRC_DIR, else $HARNESS/factory/bin, else this file's ../factory/bin.
copy_gate() {
  local src="${GATE_SRC_DIR:-}"
  if [[ -z "$src" ]]; then
    if [[ -n "${HARNESS:-}" ]]; then
      src="$HARNESS/factory/bin"
    else
      src="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/factory/bin"
    fi
  fi
  mkdir -p "$1"
  cp "$src/gate" "$src/portable.py" "$1/"
  chmod +x "$1/gate"
}
