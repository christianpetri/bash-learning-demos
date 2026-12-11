#!/usr/bin/env bash
# Self-test: ./tests/selftest.sh   (exit 0 = all good)
# Runs the demo in temp copies, so the working tree is not touched.
# The sed expressions below match literal "$" in the mocked scripts.
# shellcheck disable=SC2016
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fails=0
check() { # check <description> <status: 0 = ok>
    if (( $2 == 0 )); then echo "ok    $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}
# check_cmd <description> <command...>: ok if the command succeeds
check_cmd() { local d=$1; shift; "$@"; check "$d" $?; }
# expect_rc <actual> <wanted>
expect_rc() { (( $1 == $2 )); }

# fresh_copy: prints the path of a temp copy of the repo
fresh_copy() { local d; d=$(mktemp -d); cp -r "$ROOT"/. "$d"; echo "$d"; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# 1. normal run: stdout is exactly the expected report, exit code 1 (failures present)
copy=$(fresh_copy)
"$copy/run_tests.sh" > "$work/stdout" 2> "$work/stderr"; rc=$?
expect_rc "$rc" 1; check "exit code 1 when tests fail" $?
diff -u "$ROOT/expected-report.txt" "$work/stdout" > /dev/null; check "stdout equals expected-report.txt" $?
diff -u "$work/stdout" "$copy/results/report.txt" > /dev/null; check "results/report.txt equals stdout" $?
check_cmd "diff files for failing versions" test -f "$copy/results/report_diff_1.2.3.txt" -a -f "$copy/results/report_diff_1.2.4.txt"
check_cmd "no file for the passing version" test ! -e "$copy/results/report_diff_1.2.5.txt"
check_cmd "summary.tsv header" test "$(head -1 "$copy/results/summary.tsv")" = "$(printf 'version\ttest\tstatus\tartifact')"
rm -rf "$copy"

# 2. harness error: POST crashes -> exit 2, versions shown as error
copy=$(fresh_copy)
sed -i 's|^xml=\$(cat)|exit 3|' "$copy/container/mock_app.sh"
"$copy/run_tests.sh" > "$work/stdout" 2> /dev/null; rc=$?
expect_rc "$rc" 2; check "exit code 2 on harness error" $?
grep -q '^1.2.5 *error' "$work/stdout"; check "crashed POST reported as error, not test failures" $?
rm -rf "$copy"

# 3. results never copied out of the container -> error, not a false green
copy=$(fresh_copy)
sed -i 's|^    cp "\$CONTAINER_DIR/results/\$version.tsv".*|    true|' "$copy/lib/test_functions.sh"
"$copy/run_tests.sh" > "$work/stdout" 2> /dev/null; rc=$?
expect_rc "$rc" 2; check "missing results tsv fails the run" $?
rm -rf "$copy"

# 4. no test cases -> error
copy=$(fresh_copy)
rm -rf "$copy"/container/testcases/*
"$copy/run_tests.sh" > "$work/stdout" 2> /dev/null; rc=$?
expect_rc "$rc" 2; check "no test cases is an error" $?
rm -rf "$copy"

# 5. TSV helpers
# shellcheck source=../lib/tsv.sh
source "$ROOT/lib/tsv.sh"
f="$work/t.tsv"
{ tsv_header; tsv_row "" "a"$'\t'"b" 'c\d'$'\n'"e" ""; } > "$f"
tsv_read "$f" && tsv_split "${TSV_LINES[0]}" \
    && [[ -z ${TSV_FIELDS[0]} && ${TSV_FIELDS[1]} == "a"$'\t'"b" && ${TSV_FIELDS[2]} == 'c\d'$'\n'"e" && -z ${TSV_FIELDS[3]} ]]
check "tsv round-trip with tab/newline/backslash/empty fields" $?
tsv_row a b > /dev/null 2>&1; expect_rc $? 1; check "tsv_row rejects wrong field count" $?
{ tsv_header; printf 'a\tb\tc\n'; } > "$f"
tsv_read "$f"; expect_rc $? 1; check "tsv_read rejects short record" $?
printf 'version\ttest\tstatus\tartifact' > "$f"
tsv_read "$f"; expect_rc $? 1; check "tsv_read rejects missing final newline" $?

echo
if (( fails == 0 )); then echo "selftest: all passed"; else echo "selftest: $fails failed"; fi
(( fails == 0 ))
