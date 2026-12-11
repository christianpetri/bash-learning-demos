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

expected_output() {
    case "$1:$2" in
        1.2.3-release:Test_1.2.5_Fixed|1.2.4-release:Test_1.2.5_Fixed|1.2.4-release:Test_1.2.4_Regression)
            printf 'reference_broken.xml'
            ;;
        *) printf 'reference_output.xml' ;;
    esac
}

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
        file=$(expected_output "$version" "$name")
        check "$version archive contains $name output" cmp -s \
            "$demo/container/testcases/$name/$file" \
            "$work/extracted-$version/testcases/$name/$file"
        check "$version archive contains $name input" cmp -s \
            "$demo/container/testcases/$name/input.xml" \
            "$work/extracted-$version/testcases/$name/input.xml"
    done
done

diff_report="$work/container-1.2.4-release/report_diff_1.2.4-release_vs_baseline_1.2.0.txt"
check "diff removes baseline tax" grep -Fxq -- '-  <tax>9.60</tax>' "$diff_report"
check "diff adds simulated regression tax" grep -Fxq -- '+  <tax>12.00</tax>' "$diff_report"
check "diff legend describes context prefix" grep -Fxq '   leading space: unchanged line (context)' "$diff_report"
check "diff legend distinguishes file headers" grep -Fxq '   --- and +++ identify files; @@ identifies a diff hunk' "$diff_report"
diff_tests=$(sed -n 's/^TEST:     //p' "$diff_report")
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
        file=$(expected_output "$version" "$name")
        check "$version host archive contains $name output" cmp -s \
            "$demo/container/testcases/$name/$file" \
            "$work/host-$version/testcases/$name/$file"
        check "$version host archive contains $name input" cmp -s \
            "$demo/container/testcases/$name/input.xml" \
            "$work/host-$version/testcases/$name/input.xml"
    done
done
for version in 1.2.3-release 1.2.4-release; do
    path=$(awk -v v="$version" '$1 == v {print $3}' "$work/stdout")
    check "$version report path exists" test -f "$demo/$path"
    check "$version diff header contains only filename" test \
        "$(head -n 1 "$demo/$path")" = "// report_diff_${version}_vs_baseline_1.2.0.txt"
done

for version in 1.2.0-release 1.2.2-release 1.2.6-release 11.2.40-release; do
    CONTAINER_RESULTS="$work/version-$version" bash "$demo/container/run_testcases.sh" "$version"
    rc=$?
    check "$version run succeeds" test "$rc" -eq 0
    check "$version has no false regression or fixed-test failure" \
        test "$(grep -c $'\tfail\t' "$work/version-$version/data/$version.tsv")" -eq 0
done

mkdir -p "$work/unowned"
printf 'keep\n' > "$work/unowned/sentinel"
CONTAINER_RESULTS="$work/unowned" bash "$demo/container/run_testcases.sh" 1.2.5-release > /dev/null 2>&1
rc=$?
check "unowned nonempty results directory is refused" test "$rc" -ne 0
check "unowned results are preserved" test -f "$work/unowned/sentinel"
mkdir -p "$work/caller"
(cd "$work/caller" && CONTAINER_RESULTS=. bash "$demo/container/run_testcases.sh" 1.2.5-release > /dev/null 2>&1)
check "working directory cannot be used as results directory" test "$?" -ne 0
CONTAINER_RESULTS=/ bash "$demo/container/run_testcases.sh" 1.2.5-release > /dev/null 2>&1
check "filesystem root cannot be used as results directory" test "$?" -ne 0
(cd "$work/caller" && env -u CONTAINER_RESULTS bash "$demo/container/run_testcases.sh" 1.2.5-release > /dev/null 2>&1)
check "default output uses script directory" test "$?" -eq 0
check "default output does not create caller results" test ! -e "$work/caller/results"

CONTAINER_RESULTS="$work/reused" bash "$demo/container/run_testcases.sh" 1.2.4-release
printf 'keep\n' > "$work/reused/unrelated"
CONTAINER_RESULTS="$work/reused" bash "$demo/container/run_testcases.sh" 1.2.5-release
rc=$?
check "owned results directory can be reused" test "$rc" -eq 0
check "old generated results are removed" test ! -e "$work/reused/data/1.2.4-release.tsv" \
    -a ! -e "$work/reused/report_diff_1.2.4-release_vs_baseline_1.2.0.txt"
check "unrelated file in owned directory is preserved" test -f "$work/reused/unrelated"

for n in 1 2; do
    (
        # shellcheck disable=SC2329 # The child script invokes this exported function.
        date() { printf '20261211_200000\n'; }
        export -f date
        env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.5 \
            > "$work/collision-$n.out" 2> "$work/collision-$n.err"
    )
    check "same-second run $n succeeds" test "$?" -eq 0
done
first_dir=$(sed -n 's/^Results saved to: //p' "$work/collision-1.err")
second_dir=$(sed -n 's/^Results saved to: //p' "$work/collision-2.err")
check "same-second runs use different directories" test "$first_dir" != "$second_dir"

mkdir -p "$work/malformed/data"
printf 'not a valid TSV\n' > "$work/malformed/data/1.2.5-release.tsv"
(
    BASE_DIR=$demo
    RUN_DIR=$work/malformed
    VERSIONS=(1.2.5-release)
    source "$demo/lib/test_functions.sh"
    f_print_report
) > "$work/malformed.out" 2> "$work/malformed.err"
rc=$?
check "malformed results return harness error" test "$rc" -eq 2
check "malformed results are not reported as passed" grep -q '^1.2.5-release  error' "$work/malformed.out"
check "harness errors are counted separately" grep -Fxq 'Summary: 0 passed, 0 failed, 1 error' "$work/malformed.out"

for bad_case in unknown missing-diff; do
    {
        printf 'version\ttest\tstatus\tartifact\n'
        if [[ $bad_case == unknown ]]; then
            printf '1.2.5-release\tTest_Success\tunexpected\t\n'
        else
            printf '1.2.5-release\tTest_Success\tfail\treport_diff_1.2.5-release_vs_baseline_1.2.0.txt\n'
        fi
    } > "$work/malformed/data/1.2.5-release.tsv"
    (
        BASE_DIR=$demo
        RUN_DIR=$work/malformed
        VERSIONS=(1.2.5-release)
        source "$demo/lib/test_functions.sh"
        f_print_report
    ) > "$work/malformed.out" 2> "$work/malformed.err"
    check "$bad_case results return harness error" test "$?" -eq 2
done

mkdir -p "$work/bin"
for cmd in bash basename cat chmod cp date diff dirname gzip mkdir mktemp mv realpath rm sort tail tar; do
    ln -s "$(command -v "$cmd")" "$work/bin/$cmd" || exit 1
done
env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION PATH="$work/bin" bash "$demo/run_tests.sh" 1.2.4 \
    > "$work/minimal.out" 2> "$work/minimal.err"
rc=$?
check "failure report works without column" test "$rc" -eq 1
check "failure report is produced without column" grep -q '^1.2.4-release  failed' "$work/minimal.out"

(
    COPY_FAILURE_MARKER="$work/setup-failed"
    export COPY_FAILURE_MARKER
    # shellcheck disable=SC2329 # The child script invokes this exported function.
    cp() {
        if [[ ${1:-} == -r && ! -e $COPY_FAILURE_MARKER ]]; then
            : > "$COPY_FAILURE_MARKER"
            echo "simulated container copy failure" >&2
            return 1
        fi
        command cp "$@"
    }
    export -f cp
    env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.4 1.2.5
) > "$work/setup.out" 2> "$work/setup.err"
rc=$?
check "container setup failure returns harness error" test "$rc" -eq 2
check "container setup failure appears in report" grep -q '^1.2.4-release  error' "$work/setup.out"
check "later version runs after setup failure" grep -q '^1.2.5-release  passed' "$work/setup.out"
check "setup failure is counted separately" grep -Fxq 'Summary: 1 passed, 0 failed, 1 error' "$work/setup.out"
setup_run_dir=$(sed -n 's/^Results saved to: //p' "$work/setup.err")
check "setup failure report is saved" cmp -s "$work/setup.out" "$setup_run_dir/report.txt"

(
    # shellcheck disable=SC2329 # The child script invokes this exported function.
    printf() {
        if [[ ${1:-} == '==> %s\n' && ${2:-} == 'f_upgrade_app: upgrade the app to 1.2.4-release' ]]; then
            return 1
        fi
        # shellcheck disable=SC2059 # Preserve the intercepted printf arguments.
        builtin printf "$@"
    }
    export -f printf
    env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.4 1.2.5
) > "$work/upgrade.out" 2> "$work/upgrade.err"
rc=$?
check "upgrade failure returns harness error" test "$rc" -eq 2
check "upgrade failure reason appears in report" grep -Fxq '1.2.4-release  error (upgrade failed)' "$work/upgrade.out"
check "failed upgrade skips its tests" test "$(grep -c 'f_run_testcases:.*1.2.4-release' "$work/upgrade.err" || :)" -eq 0
check "later version runs after upgrade failure" grep -q '^1.2.5-release  passed' "$work/upgrade.out"
check "upgrade failure is counted separately" grep -Fxq 'Summary: 1 passed, 0 failed, 1 error' "$work/upgrade.out"
upgrade_run_dir=$(sed -n 's/^Results saved to: //p' "$work/upgrade.err")
check "upgrade failure report is saved" cmp -s "$work/upgrade.out" "$upgrade_run_dir/report.txt"

TEAMCITY_BUILD_ID=selftest bash "$demo/run_tests.sh" 1.2.5 > "$work/stdout" 2> "$work/stderr"
rc=$?
check "passing version returns exit code 0" test "$rc" -eq 0
check "passing report is correct" grep -q '^Summary: 1 passed, 0 failed$' "$work/stdout"

mv "$demo/container/testcases/Test_Success/input.xml" "$work/success-input.xml"
CONTAINER_RESULTS="$work/missing-input" bash "$demo/container/run_testcases.sh" 1.2.5-release \
    > "$work/missing-input.out" 2> "$work/missing-input.err"
check "missing archive input returns an error" test "$?" -ne 0
check "missing archive input is reported" grep -q 'missing input, baseline, or simulated output' "$work/missing-input.err"
mv "$work/success-input.xml" "$demo/container/testcases/Test_Success/input.xml"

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
