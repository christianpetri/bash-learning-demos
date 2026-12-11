#!/usr/bin/env bash
# The shared server paradox: to know the "real" time you must measure many times,
# but each measurement adds load. The variance tells you more than the mean.
set -uo pipefail

now_ms() { REPLY=$(( ${EPOCHREALTIME/[.,]/} / 1000 )); }

section() { printf '\n--- %s ---\n' "$1"; }

section "1. The paradox"
cat <<'TXT'
On a shared server:
  - One run: 30 s
  - Next run: 90 s
  - Which is "correct"?

The answer: neither. Both are correct. The load was different each time. If you
want to know the "true" speed of your code alone, you need to:
  1. Run it many times and take the minimum (best case, least contention)
  2. Take the median or mean (what you usually get)
  3. Report the range (min-max), quartiles, or stddev (the spread)

But running it many times adds load, which changes the variance. It's circular.

Best practice:
  - Run once and report the actual time (don't fake a "best case").
  - Run several times and report median + min/max (shows the spread).
  - Note external factors: queue depth, other jobs, network, NTP updates, etc.
TXT

section "2a. Simulate load: random sleep between runs (queue backlog)"
echo "Simulating 5 test runs with queue delays (0–60 ms per run):"
declare -a times
for (( i = 1; i <= 5; i++ )); do
    queue_delay=$(( RANDOM % 60 ))  # 0–59 ms of queue wait
    jitter=$(( RANDOM % 50 ))       # 0–49 ms of additional jitter
    printf -v queue_sleep '0.%03d' "$queue_delay"
    printf -v jitter_sleep '0.%03d' "$jitter"
    now_ms; t0=$REPLY
    sleep "$queue_sleep" || exit 1
    sleep 0.1 || exit 1              # 100 ms of actual work
    sleep "$jitter_sleep" || exit 1
    now_ms; t1=$REPLY
    elapsed=$(( t1 - t0 ))
    times[i]=$elapsed
    printf '  run %d: %3d ms (work ~100 ms + queue %2d ms + jitter %2d ms)\n' \
        "$i" "$elapsed" "$queue_delay" "$jitter"
done

section "2b. Stats: min, median, mean, max"
mapfile -t sorted < <(printf '%s\n' "${times[@]}" | sort -n)
min=${sorted[0]}
max=${sorted[-1]}
median=${sorted[$(( 5 / 2 ))]}
mean=$(( (times[1] + times[2] + times[3] + times[4] + times[5]) / 5 ))
printf 'min %3d ms  median %3d ms  mean %3d ms  max %3d ms  spread %d ms\n' \
    "$min" "$median" "$mean" "$max" $(( max - min ))

cat <<'TXT'

If you report only the mean, you lose the fact that some runs were 2x faster
than others. The spread is the story: on a shared server, timing variance is
often larger than the variance in your code alone.
TXT

section "3. Simulate load: container startup + queue + network jitter"
cat <<'TXT'
In the real world, a test step does many things in series:
  1. start the container        (~0–100 ms, container cache state)
  2. POST to the queue          (~10–30 ms, queue depth + network)
  3. queue processes the XML    (~50–200 ms, queue load)
  4. read the response          (~5–20 ms, network)
  5. diff the XML               (~1–5 ms, XML size)

The sum is 66–355 ms, a 5x range. If you run once and get 150 ms, that's not
"the" time; it's one sample from that distribution. Run 10 times:
TXT
echo "Simulating 10 test runs with realistic load breakdown:"
declare -a full_times
for (( i = 1; i <= 10; i++ )); do
    startup=$(( 10 + RANDOM % 90 ))      # 10–99 ms (cache state)
    post=$(( 15 + RANDOM % 15 ))         # 15–29 ms (network + queue)
    process=$(( 50 + RANDOM % 150 ))     # 50–199 ms (queue processor load)
    read=$(( 8 + RANDOM % 12 ))          # 8–19 ms (network response)
    diff=$(( 1 + RANDOM % 4 ))           # 1–4 ms (XML diff)
    total=$(( startup + post + process + read + diff ))
    full_times[i]=$total
    printf '  run %d: %3d ms (start %2d + post %2d + process %3d + read %2d + diff %d)\n' \
        "$i" "$total" "$startup" "$post" "$process" "$read" "$diff"
done

mapfile -t full_sorted < <(printf '%s\n' "${full_times[@]}" | sort -n)
full_min=${full_sorted[0]}
full_max=${full_sorted[-1]}
full_middle_sum=$(( full_sorted[4] + full_sorted[5] ))
printf -v full_median '%d.%d' "$(( full_middle_sum / 2 ))" "$(( full_middle_sum % 2 * 5 ))"
full_mean=$(( ($(printf '+%s' "${full_times[@]}")) / 10 ))
printf '\nmin %3d ms  median %5s ms  mean %3d ms  max %3d ms  spread %d ms (%.1fx variance)\n' \
    "$full_min" "$full_median" "$full_mean" "$full_max" $(( full_max - full_min )) \
    "$(awk "BEGIN { printf \"%.1f\", $full_max / $full_min }")"

cat <<'TXT'

Notice: the process step dominates (50–199 ms). The other steps are noise.
If queue load changes (from 1 job to 10 jobs), the spread goes from ~300 ms to
~1000 ms. That's not code slowness; that's contention.

Conclusion: report the median and the range. The median is resistant to outliers
(a slow server startup). The range shows variability. Don't report only the mean,
especially on shared infrastructure.
TXT

section "4. Takeaway"
cat <<'TXT'
Single run: 30 s (complete guess; could be 20–80 s next time)
5 runs:     median 45 s, min 32 s, max 68 s (the spread is real)
20 runs:    median 47 s, min 30 s, max 95 s (more data, same message)

The timing file documents what you measured. If you run once and get 30 s, write
down "30 s, single run". If you run 5 times and get 32–68 s, write that down
too. Both are facts. The variance is the useful information.
TXT
