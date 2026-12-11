#!/usr/bin/env bash
# Runs both scripts in a temporary copy without touching the working tree.
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
fails=0

check() {
    local description=$1
    shift
    if "$@"; then
        printf 'ok    %s\n' "$description"
    else
        printf 'FAIL  %s\n' "$description"
        fails=$((fails + 1))
    fi
}

mkdir -p "$work/demo"
cp -R "$ROOT/container" "$ROOT/lib" "$ROOT/examples" "$work/demo/" || exit 1
cp "$ROOT/run_tests.sh" "$work/demo/" || exit 1
demo="$work/demo"

# The container runner reports test failures in its TSV, not its exit status.
for version in 1.2.3-release 1.2.4-release 1.2.5-release; do
    output="$work/container-$version"
    CONTAINER_RESULTS="$output" bash "$demo/container/run_testcases.sh" "$version"
    rc=$?
    check "$version container run succeeds" test "$rc" -eq 0
    check "$version TSV matches example" cmp -s "$ROOT/examples/$version.tsv" "$output/data/$version.tsv"
    mkdir -p "$work/extracted-$version"
    check "$version archive extracts" tar -xzf "$output/debug/processed_xmls_$version.tar.gz" -C "$work/extracted-$version"
    for name in Test_1.2.5_Fixed Test_1.2.4_Regression Test_Success; do
        check "$version archive contains $name output" cmp -s \
            "$demo/container/testcases/$name/reference_output.xml" \
            "$work/extracted-$version/testcases/$name/reference_output.xml"
    done
done

diff_tests=$(sed -n 's/^TEST:     //p' "$work/container-1.2.4-release/report_diff_1.2.0_to_1.2.4-release.txt")
check "diff blocks follow test-name order" test "$diff_tests" = \
    $'Test_1.2.4_Regression\nTest_1.2.5_Fixed'

env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" > "$work/stdout" 2> "$work/stderr"
rc=$?
check "failing versions return exit code 1" test "$rc" -eq 1
run_dir=$(sed -n 's/^Results saved to: //p' "$work/stderr")
check "stdout matches saved report" cmp -s "$work/stdout" "$run_dir/report.txt"
check "summary matches example" cmp -s "$ROOT/examples/summary.tsv" "$run_dir/data/summary.tsv"
for version in 1.2.3-release 1.2.4-release 1.2.5-release; do
    mkdir -p "$work/host-$version"
    check "$version host archive extracts" tar -xzf \
        "$run_dir/debug/processed_xmls_$version.tar.gz" -C "$work/host-$version"
    for name in Test_1.2.5_Fixed Test_1.2.4_Regression Test_Success; do
        check "$version host archive contains $name output" cmp -s \
            "$demo/container/testcases/$name/reference_output.xml" \
            "$work/host-$version/testcases/$name/reference_output.xml"
    done
done
for version in 1.2.3-release 1.2.4-release; do
    path=$(awk -v v="$version" '$1 == v {print $3}' "$work/stdout")
    check "$version report path exists" test -f "$demo/$path"
    check "$version diff header contains only filename" test \
        "$(head -n 1 "$demo/$path")" = "// report_diff_1.2.0_to_$version.txt"
done
TEAMCITY_BUILD_ID=selftest bash "$demo/run_tests.sh" 1.2.5 > "$work/stdout" 2> "$work/stderr"
rc=$?
check "passing version returns exit code 0" test "$rc" -eq 0
check "passing report is correct" grep -q '^Summary: 1 passed, 0 failed$' "$work/stdout"

rm "$demo/container/testcases/Test_Success/reference_output.xml"
TEAMCITY_BUILD_ID=selftest bash "$demo/run_tests.sh" 1.2.5 > "$work/stdout" 2> "$work/stderr"
rc=$?
check "harness error returns exit code 2" test "$rc" -eq 2
check "harness error appears in report" grep -q '^1.2.5-release  error' "$work/stdout"

source "$ROOT/lib/tsv.sh"
f="$work/t.tsv"
{ tsv_header; tsv_row "" "a"$'\t'"b" 'c\d'$'\n'"e" ""; } > "$f"
if tsv_read "$f" && tsv_split "${TSV_LINES[0]}" \
    && [[ -z ${TSV_FIELDS[0]} && ${TSV_FIELDS[1]} == "a"$'\t'"b" && ${TSV_FIELDS[2]} == 'c\d'$'\n'"e" && -z ${TSV_FIELDS[3]} ]]; then
    check "TSV round-trip" true
else
    check "TSV round-trip" false
fi
tsv_row a b > /dev/null 2>&1
check "TSV writer rejects wrong field count" test "$?" -eq 1
{ tsv_header; printf 'a\tb\tc\n'; } > "$f"
tsv_read "$f"
check "TSV reader rejects short record" test "$?" -eq 1
printf 'version\ttest\tstatus\tartifact' > "$f"
tsv_read "$f"
check "TSV reader rejects missing final newline" test "$?" -eq 1

printf '\n'
if (( fails )); then
    printf 'selftest: %s failed\n' "$fails"
    exit 1
fi
echo "selftest: all passed"
