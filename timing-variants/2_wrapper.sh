#!/usr/bin/env bash
# Variant 2: f_timed <command...> wraps one call; keeps stdout and exit code.
set -uo pipefail
# TIMING_FILE=$(mktemp); trap 'rm -f "$TIMING_FILE"' EXIT
out_dir=$(dirname "${BASH_SOURCE[0]}")/tsv; mkdir -p "$out_dir"
TIMING_FILE=$out_dir/2_wrapper.tsv; : > "$TIMING_FILE"

f_timed() {
    (( $# )) || { echo "f_timed: no command" >&2; return 2; }
    local start=${EPOCHREALTIME/[.,]/} rc
    "$@"; rc=$?
    printf '%s\t%s ms\n' "$1" $(( (${EPOCHREALTIME/[.,]/} - start) / 1000 )) >> "$TIMING_FILE"
    return "$rc"
}

f_work() { sleep 0.2; echo "result"; }

f_timed f_work >/dev/null
out=$(f_timed f_work)           # capturing output works, timing goes to the file only
echo "captured: $out"
cat "$TIMING_FILE"
