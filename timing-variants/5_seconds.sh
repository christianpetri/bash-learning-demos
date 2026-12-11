#!/usr/bin/env bash
# Variant 5: simplest. $SECONDS counts whole seconds since the shell started.
# Shows its limits: truncation, ±1 second error, per-shell counter.
set -uo pipefail

echo "--- limit 1: truncated to whole seconds ---"
echo "0.3 second job:"
start=$SECONDS
sleep 0.3
echo "  \$SECONDS says: $(( SECONDS - start )) s (actual: 0.3 s)"

echo ""
echo "0.9 second job:"
start=$SECONDS
sleep 0.9
echo "  \$SECONDS says: $(( SECONDS - start )) s (actual: 0.9 s)"

echo ""
echo "1.5 second job:"
start=$SECONDS
sleep 1.5
echo "  \$SECONDS says: $(( SECONDS - start )) s (actual: 1.5 s)"

echo ""
echo "--- limit 2: error depends on timing luck (second boundary) ---"
echo "If you start near a boundary, the error gets worse:"
# Wait until the next second boundary
start=$SECONDS
while (( SECONDS == start )); do sleep 0.01; done
start=$SECONDS
echo "  starting at second $start"
sleep 0.3
echo "  \$SECONDS says: $(( SECONDS - start )) s (0.3 s job, could read as 0 or 1)"

echo ""
echo "--- limit 3: per-shell counter (resets in subshells) ---"
echo "Parent shell \$SECONDS: $SECONDS"
echo "Child bash \$SECONDS:   $(bash -c 'echo $SECONDS')  (started over at 0)"

echo ""
echo "--- conclusion ---"
echo "\$SECONDS is only useful for jobs >~2 seconds. For anything shorter,"
echo "use EPOCHREALTIME (bash 5+) instead, which has ms precision."
