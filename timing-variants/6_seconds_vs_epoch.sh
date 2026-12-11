#!/usr/bin/env bash
# SECONDS vs EPOCHREALTIME: precision, cost, and the edge cases that bite.
set -uo pipefail

# EPOCHREALTIME needs bash 5; unset on older bash (an error under set -u).
[[ -v EPOCHREALTIME ]] || { echo "needs bash 5+ (EPOCHREALTIME)" >&2; exit 1; }

now_us() { REPLY=${EPOCHREALTIME/[.,]/}; }          # microseconds as an integer

# Elapsed ms between two now_us readings; clamps at 0 if the wall clock jumped back.
f_elapsed_ms() { REPLY=$(( ($2 - $1) / 1000 )); (( REPLY < 0 )) && REPLY=0; }

section() { printf '\n--- %s ---\n' "$1"; }

section "1. precision: a 0.3 s job"
s0=$SECONDS; now_us; t0=$REPLY
sleep 0.3
now_us; t1=$REPLY
f_elapsed_ms "$t0" "$t1"
echo "SECONDS        : $(( SECONDS - s0 )) s"
echo "EPOCHREALTIME  : $REPLY ms"

section "2. what does reading the clock cost?"
now_us; t0=$REPLY
for (( i = 0; i < 1000; i++ )); do now_us; done
now_us; t1=$REPLY
echo "1000 x \${EPOCHREALTIME} (incl. function call): ~$(( (t1 - t0) / 1000 )) us per read, no fork"
now_us; t0=$REPLY
for (( i = 0; i < 100; i++ )); do date +%s%N >/dev/null; done
now_us; t1=$REPLY
echo "100 x date +%s%N (forks)                     : ~$(( (t1 - t0) / 100 )) us per read"

section "3a. edge case: SECONDS truncates, so the error depends on timing luck"
start=$SECONDS; while (( SECONDS == start )); do :; done      # wait for a second boundary
sleep 0.8; s0=$SECONDS; now_us; t0=$REPLY
sleep 0.3                                                     # job crosses the next boundary
s1=$SECONDS; now_us; f_elapsed_ms "$t0" "$REPLY"
echo "0.3 s job spanning a boundary: SECONDS says $(( s1 - s0 )) s, real $REPLY ms"
start=$SECONDS; while (( SECONDS == start )); do :; done
sleep 0.05; s0=$SECONDS; now_us; t0=$REPLY
sleep 0.9                                                     # job stays inside one second
s1=$SECONDS; now_us; f_elapsed_ms "$t0" "$REPLY"
echo "0.9 s job inside one second   : SECONDS says $(( s1 - s0 )) s, real $REPLY ms"

section "3b. edge case: SECONDS is per shell, EPOCHREALTIME is global"
sleep 1.1
echo "parent SECONDS         : $SECONDS"
echo "child bash SECONDS     : $(bash -c 'echo $SECONDS')   (restarts at 0)"
now_us; parent_us=$REPLY
child_us=$(bash -c 'echo ${EPOCHREALTIME/[.,]/}')
echo "child EPOCHREALTIME    : $(( child_us - parent_us )) us after the parent's reading (same clock)"

section "3c. edge case: locale decimal separator"
echo "default locale        : $EPOCHREALTIME -> ${EPOCHREALTIME/[.,]/}"
# Real comma locale without root: compile de_DE into a temp dir and point LOCPATH at it.
loc_dir=$(mktemp -d)
if localedef -i de_DE -f UTF-8 "$loc_dir/de_DE.UTF-8" 2>/dev/null; then
    de=$(LOCPATH=$loc_dir LC_ALL=de_DE.UTF-8 bash -c 'echo $EPOCHREALTIME')
    echo "de_DE.UTF-8 (real)    : $de -> ${de/[.,]/}"
    echo "naive \${x/./} on it    : ${de/./}   (comma left in: not an integer, \$(( )) fails)"
else
    echo "de_DE locale source not installed; skipping the real comma-locale demo"
fi
rm -rf "$loc_dir"

section "3d. edge case: leading zeros are octal in \$(( ))"
frac=${EPOCHREALTIME#*[.,]}                                   # microsecond part, may start with 0
echo "fraction part '080000': plain \$(( 080000 )) fails, 10# works:"
bash -c 'echo $(( 080000 ))' 2>&1 | sed 's/^/    /'
echo "    10#080000 = $(( 10#080000 ))   (current fraction: $frac -> $(( 10#$frac )))"

section "3e. edge case: format ms as seconds without bc"
for ms in 5 250 1500 61234; do
    printf '%6d ms -> %d.%03d s\n' "$ms" $(( ms / 1000 )) $(( ms % 1000 ))
done

section "3f. edge case: the wall clock can jump (NTP, manual change)"
now_us; t0=$REPLY
t1=$(( t0 - 5000000 ))                                        # pretend the clock went back 5 s
f_elapsed_ms "$t0" "$t1"
echo "negative duration clamped to: $REPLY ms (raw would be $(( (t1 - t0) / 1000 )) ms)"

cat <<'TXT'

--- 4. when to use which ---
SECONDS         whole seconds since the shell started (built in, no setup)
  use when:     the step takes many seconds or minutes (upgrade, boot, full run)
                and "about N s" is enough; quick one-off progress output
  avoid when:   steps under ~2 s (see 3a: error up to +/-1 s), or you compare
                across processes (see 3b: it resets per shell)

EPOCHREALTIME   Unix time with microseconds (bash 5+, no fork, ~10 us per read)
  use when:     you want ms precision, short steps (POST + diff), marks written
                to a file, or timings from different shells/subshells/containers
  avoid when:   bash < 5 (use SECONDS, or `date +%s%N` which forks)
  watch out:    locale separator (3c), octal fractions (3d), clock jumps (3f)

Rule of thumb: default to EPOCHREALTIME; SECONDS only for coarse "how long did
the whole thing take".
TXT
