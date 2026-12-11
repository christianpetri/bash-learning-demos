#!/usr/bin/env bash
# Variant 3: one line inside a function; name comes from FUNCNAME, end from trap RETURN.
set -uo pipefail
# TIMING_FILE=$(mktemp); trap 'rm -f "$TIMING_FILE"' EXIT
out_dir=$(dirname "${BASH_SOURCE[0]}")/tsv; mkdir -p "$out_dir"
TIMING_FILE=$out_dir/3_auto_name.tsv; : > "$TIMING_FILE"

f_time_end() { printf '%s\t%s ms\n' "$2" $(( (${EPOCHREALTIME/[.,]/} - $1) / 1000 )) >> "$TIMING_FILE"; trap - RETURN; }

f_work() {
    # shellcheck disable=SC2064  # expand start time and name now, on purpose
    trap "f_time_end ${EPOCHREALTIME/[.,]/} ${FUNCNAME[0]}" RETURN
    sleep 0.2
    return 3                    # early return / failure still gets timed
}

f_work
echo "rc=$?"
cat "$TIMING_FILE"
