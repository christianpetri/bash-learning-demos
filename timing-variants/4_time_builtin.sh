#!/usr/bin/env bash
# Variant 4: bash's own `time` keyword, no helper. Prints to stderr, so redirect it.
set -uo pipefail
out_dir=$(dirname "${BASH_SOURCE[0]}")/tsv; mkdir -p "$out_dir"
TIMING_FILE=$out_dir/4_time_builtin.tsv; : > "$TIMING_FILE"
TIMEFORMAT='%R s'

echo "--- example 1: simple case ---"
f_work() { sleep 0.2; }

# `time` prints to stderr; redirect stderr to file captures only the timing
{ time f_work; } 2>> "$TIMING_FILE"
echo "file contains: $(cat "$TIMING_FILE")"

echo ""
echo "--- example 2: f_work writes to stdout (not mixed with timing) ---"
: > "$TIMING_FILE"
f_work_verbose() { 
    echo "Processing item 1"
    echo "Processing item 2"
    sleep 0.15
}

# f_work's stdout goes to terminal, time's stderr goes to file (clean separation)
{ time f_work_verbose; } 2>> "$TIMING_FILE"
echo "file contains: $(cat "$TIMING_FILE")"

echo ""
echo "--- example 3: if you need to suppress f_work output entirely ---"
: > "$TIMING_FILE"
f_work_quiet() {
    sleep 0.12
    echo "Done" >/dev/null  # output goes nowhere
}

{ time f_work_quiet; } 2>> "$TIMING_FILE"
echo "file contains: $(cat "$TIMING_FILE")"
