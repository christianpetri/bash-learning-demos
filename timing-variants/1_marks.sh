#!/usr/bin/env bash
# Variant 1: place f_mark anywhere, do the math once at the end.
# Marks go to a file, so they also work inside $(...) subshells.
set -uo pipefail
# TIMING_FILE=$(mktemp); trap 'rm -f "$TIMING_FILE"' EXIT
out_dir=$(dirname "${BASH_SOURCE[0]}")/tsv; mkdir -p "$out_dir"
TIMING_FILE=$out_dir/1_marks.tsv; : > "$TIMING_FILE"

f_mark() { printf '%s\t%s\n' "${EPOCHREALTIME/[.,]/}" "$1" >> "$TIMING_FILE"; }   # microseconds

f_mark_report() {   # time between consecutive marks, in ms
    local t label prev_t="" prev_label=""
    while IFS=$'\t' read -r t label; do
        [[ -n $prev_t ]] && printf '%s\t%s ms\n' "$prev_label -> $label" $(( (t - prev_t) / 1000 ))
        prev_t=$t prev_label=$label
    done < "$TIMING_FILE"
}

f_mark start
sleep 0.2          # work A
f_mark after_upgrade
sleep 0.3          # work B
f_mark after_tests
f_mark_report
