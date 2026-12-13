#!/usr/bin/env bash
# Runs both scripts in a temporary copy without touching the working tree.
set -uo pipefail
unset DEMO_DOCKER_PULL_FAIL_VERSION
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

report_matches_stdout() {
    tail -n +2 "$1" | cmp -s - "$2"
}

report_matches_expected() {
    sed "s#results/${1##*/}/#results/<run>/#g" "$1/report.txt" |
        cmp -s - "$ROOT/tests/expected-report.txt"
}

mkdir -p "$work/demo/container" || exit 1
cp -R "$ROOT/lib" "$ROOT/examples" "$work/demo/" || exit 1
tar -C "$ROOT/container" --exclude='./results' -cf - . |
    tar -C "$work/demo/container" -xf - || exit 1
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
    mkdir -p "$work/extracted-$version"
    check "$version archive extracts" tar -xzf "$output/debug/processed_xmls.tar.gz" -C "$work/extracted-$version"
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

diff_report="$work/container-1.2.4-release/report_diff.txt"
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
check "per-version TSV names the host diff" grep -Fxq \
    $'1.2.3-release\tTest_1.2.5_Fixed\tfail\treport_diff_1.2.3-release.txt' \
    "$run_dir/data/1.2.3-release.tsv"
check "summary TSV names the host diff" grep -Fxq \
    $'1.2.3-release\tTest_1.2.5_Fixed\tfail\treport_diff_1.2.3-release.txt' \
    "$run_dir/data/summary.tsv"
check "formatted diff names the host diff" grep -Eq \
    '^1.2.3-release +Test_1.2.5_Fixed +fail +report_diff_1\.2\.3-release\.txt$' \
    "$run_dir/report_diff_1.2.3-release.txt"
check "stdout matches saved report" report_matches_stdout "$work/stdout" "$run_dir/report.txt"
check "report matches expected output" report_matches_expected "$run_dir"
check "summary matches example" cmp -s "$ROOT/examples/summary.tsv" "$run_dir/data/summary.tsv"
for version in 1.2.3-release 1.2.4-release 1.2.5-release; do
    check "$version host TSV matches example" cmp -s "$ROOT/examples/$version.tsv" "$run_dir/data/$version.tsv"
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
        "$(head -n 1 "$demo/$path")" = "// report_diff_${version}.txt"
done

for version in 1.2.0-release 1.2.2-release 1.2.6-release 11.2.40-release; do
    CONTAINER_RESULTS="$work/version-$version" bash "$demo/container/run_testcases.sh" "$version"
    rc=$?
    check "$version run succeeds" test "$rc" -eq 0
    check "$version has no false regression or fixed-test failure" \
        test "$(grep -c $'\tfail\t' "$work/version-$version/data/test_result.tsv")" -eq 0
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
check "failing container run creates generic diff" test -f "$work/reused/report_diff.txt"
check "container TSV keeps generic diff name" grep -Fxq \
    $'1.2.4-release\tTest_1.2.5_Fixed\tfail\treport_diff.txt' "$work/reused/data/test_result.tsv"
printf 'keep\n' > "$work/reused/unrelated"
CONTAINER_RESULTS="$work/reused" bash "$demo/container/run_testcases.sh" 1.2.5-release
rc=$?
check "owned results directory can be reused" test "$rc" -eq 0
check "passing container run removes old generic diff" test ! -e "$work/reused/report_diff.txt"
check "old generated results are removed" test ! -e "$work/reused/data/1.2.4-release.tsv" \
    -a ! -e "$work/reused/report_diff_1.2.4-release_vs_baseline_1.2.0.txt"
check "unrelated file in owned directory is preserved" test -f "$work/reused/unrelated"
check "passing container run creates generic archive" test -f "$work/reused/debug/processed_xmls.tar.gz"
mv "$demo/container/testcases/Test_Success/input.xml" "$work/reused-input.xml"
CONTAINER_RESULTS="$work/reused" bash "$demo/container/run_testcases.sh" 1.2.5-release \
    > "$work/reused-failure.out" 2> "$work/reused-failure.err"
check "reused run with missing input fails" test "$?" -ne 0
check "failed reused run removes old generic archive" test ! -e "$work/reused/debug/processed_xmls.tar.gz"
mv "$work/reused-input.xml" "$demo/container/testcases/Test_Success/input.xml"
ln -s "$work/unrelated-target" "$work/reused/report_diff.txt"
CONTAINER_RESULTS="$work/reused" bash "$demo/container/run_testcases.sh" 1.2.5-release \
    > "$work/symlink.out" 2> "$work/symlink.err"
check "symlinked generic diff is rejected" test "$?" -ne 0
check "symlinked generic diff is reported" grep -q 'refusing unexpected results entry:' "$work/symlink.err"
rm "$work/reused/report_diff.txt"
ln -s "$work/unrelated-target" "$work/reused/debug/processed_xmls.tar.gz"
CONTAINER_RESULTS="$work/reused" bash "$demo/container/run_testcases.sh" 1.2.5-release \
    > "$work/symlink-archive.out" 2> "$work/symlink-archive.err"
check "symlinked generic archive is rejected" test "$?" -ne 0
check "symlinked generic archive is reported" grep -q 'refusing unexpected results entry:' "$work/symlink-archive.err"

env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.5 1.2.5-release \
    > "$work/duplicate.out" 2> "$work/duplicate.err"
check "duplicate normalized versions return harness error" test "$?" -eq 2
check "duplicate version is reported" grep -Fxq \
    "duplicate version: '1.2.5-release'" "$work/duplicate.err"
check "duplicate versions are rejected before running" test \
    "$(grep -c 'f_start_app:' "$work/duplicate.err" || :)" -eq 0
env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.5-release 1.2.5-snapshot \
    > "$work/distinct.out" 2> "$work/distinct.err"
check "distinct release and snapshot versions run" test "$?" -eq 0

(
    # shellcheck disable=SC2329 # The child script invokes this exported function.
    printf() {
        if [[ ${1:-} == '%s\n' && ${2:-} == *$'\tTest_1.2.5_Fixed\tfail\t'* ]]; then
            echo "simulated TSV write failure" >&2
            return 1
        fi
        # shellcheck disable=SC2059 # Preserve the intercepted printf arguments.
        builtin printf "$@"
    }
    export -f printf
    env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.3 1.2.5
) > "$work/write-failure.out" 2> "$work/write-failure.err"
check "TSV write failure returns harness error" test "$?" -eq 2
check "TSV write failure identifies test" grep -Fxq \
    'failed to write result for Test_1.2.5_Fixed' "$work/write-failure.err"
check "TSV write failure does not report version as passed" grep -q \
    '^1.2.3-release  error' "$work/write-failure.out"
check "later version runs after TSV write failure" grep -q \
    '^1.2.5-release  passed' "$work/write-failure.out"

for tsv_fail_mode in write publish; do
    (
        TSV_FAIL_MODE=$tsv_fail_mode
        export TSV_FAIL_MODE
        # shellcheck disable=SC2329 # The child script invokes these exported functions.
        printf() {
            if [[ $TSV_FAIL_MODE == write && ${1:-} == '%s\n' &&
                  ${2:-} == *$'\tTest_1.2.5_Fixed\tfail\treport_diff_1.2.3-release.txt' ]]; then
                echo "simulated host TSV write failure" >&2
                return 1
            fi
            # shellcheck disable=SC2059 # Preserve the intercepted printf arguments.
            builtin printf "$@"
        }
        # shellcheck disable=SC2329
        mv() {
            if [[ $TSV_FAIL_MODE == publish && ${1:-} == */data/1.2.3-release.tsv.tmp ]]; then
                echo "simulated host TSV publish failure" >&2
                return 1
            fi
            command mv "$@"
        }
        export -f printf mv
        env -u TEAMCITY_VERSION TEAMCITY_BUILD_ID=selftest bash "$demo/run_tests.sh" 1.2.3 1.2.5
    ) > "$work/host-tsv-$tsv_fail_mode.out" 2> "$work/host-tsv-$tsv_fail_mode.err"
    check "host TSV $tsv_fail_mode failure returns harness error" test "$?" -eq 2
    host_tsv_run_dir="$demo/results"
    check "host TSV $tsv_fail_mode failure is reported" grep -q \
        'failed to .* test results for 1.2.3-release' "$work/host-tsv-$tsv_fail_mode.err"
    check "host TSV $tsv_fail_mode leaves no final or temporary TSV" test \
        ! -e "$host_tsv_run_dir/data/1.2.3-release.tsv" -a \
        ! -e "$host_tsv_run_dir/data/1.2.3-release.tsv.tmp"
    check "later version runs after host TSV $tsv_fail_mode failure" grep -q \
        '^1.2.5-release  passed' "$work/host-tsv-$tsv_fail_mode.out"
done

(
    # shellcheck disable=SC2329 # The child script invokes this exported function.
    cp() {
        if [[ ${1:-} == */results/debug/processed_xmls.tar.gz ]]; then
            if [[ ${2:-} != */debug/processed_xmls_1.2.5-release.tar.gz ]]; then
                echo "unexpected archive destination" >&2
                return 1
            fi
            printf 'partial\n' > "$2"
            echo "simulated archive copy failure" >&2
            return 1
        fi
        command cp "$@"
    }
    export -f cp
    env -u TEAMCITY_VERSION TEAMCITY_BUILD_ID=selftest bash "$demo/run_tests.sh" 1.2.5
) > "$work/archive-copy.out" 2> "$work/archive-copy.err"
check "archive copy failure returns harness error" test "$?" -eq 2
archive_run_dir="$demo/results"
check "archive copy failure writes directly to the destination" grep -q \
    'simulated archive copy failure' "$work/archive-copy.err"
check "archive copy failure is reported" grep -q \
    'failed to copy debug archive for 1.2.5-release' "$work/archive-copy.err"
check "archive copy failure removes partial archive" test \
    ! -e "$archive_run_dir/debug/processed_xmls_1.2.5-release.tar.gz"

(
    # shellcheck disable=SC2329 # The child script invokes these exported functions.
    cp() {
        if [[ ${1:-} == */results/debug/processed_xmls.tar.gz ]]; then
            echo "simulated archive copy failure" >&2
            return 1
        fi
        command cp "$@"
    }
    # shellcheck disable=SC2329
    rm() {
        if [[ ${1:-} == -f && ${2:-} == -- && ${3:-} == */data/1.2.5-release.tsv ]]; then
            echo "simulated TSV cleanup failure" >&2
            return 1
        fi
        command rm "$@"
    }
    export -f cp rm
    env -u TEAMCITY_VERSION TEAMCITY_BUILD_ID=selftest bash "$demo/run_tests.sh" 1.2.5
) > "$work/archive-cleanup.out" 2> "$work/archive-cleanup.err"
check "failed TSV cleanup returns harness error" test "$?" -eq 2
check "failed TSV cleanup is reported" grep -Fxq \
    'failed to remove test results for 1.2.5-release' "$work/archive-cleanup.err"
check "failed collection is not reported as passed" grep -q \
    '^1.2.5-release  error$' "$work/archive-cleanup.out"
check "failed collection is excluded from summary TSV" test \
    "$(wc -l < "$demo/results/data/summary.tsv")" -eq 1

for summary_fail_mode in write publish; do
    (
        SUMMARY_FAIL_MODE=$summary_fail_mode
        export SUMMARY_FAIL_MODE
        # shellcheck disable=SC2329 # The child script invokes these exported functions.
        tail() {
            if [[ $SUMMARY_FAIL_MODE == write && ${1:-} == -n && ${2:-} == +2 &&
                  ${3:-} == */data/1.2.5-release.tsv ]]; then
                printf 'partial record\n'
                echo "simulated summary write failure" >&2
                return 1
            fi
            command tail "$@"
        }
        # shellcheck disable=SC2329
        mv() {
            if [[ $SUMMARY_FAIL_MODE == publish && ${1:-} == */data/summary.tsv.tmp ]]; then
                echo "simulated summary publish failure" >&2
                return 1
            fi
            command mv "$@"
        }
        export -f tail mv
        env -u TEAMCITY_VERSION TEAMCITY_BUILD_ID=selftest bash "$demo/run_tests.sh" 1.2.5
    ) > "$work/summary-$summary_fail_mode.out" 2> "$work/summary-$summary_fail_mode.err"
    check "summary $summary_fail_mode failure returns harness error" test "$?" -eq 2
    check "summary $summary_fail_mode failure is reported" grep -q \
        'failed to .* summary' "$work/summary-$summary_fail_mode.err"
    check "summary $summary_fail_mode leaves no final or temporary summary" test \
        ! -e "$demo/results/data/summary.tsv" -a ! -e "$demo/results/data/summary.tsv.tmp"
done

(
    # shellcheck disable=SC2329 # The child script invokes this exported function.
    printf() {
        if [[ ${1:-} == 'TEST:     %s\n' ]]; then
            echo "simulated diff write failure" >&2
            return 1
        fi
        # shellcheck disable=SC2059 # Preserve the intercepted printf arguments.
        builtin printf "$@"
    }
    export -f printf
    CONTAINER_RESULTS="$work/diff-write-failure" bash "$demo/container/run_testcases.sh" 1.2.3-release
) > "$work/diff-write.out" 2> "$work/diff-write.err"
check "diff write failure returns an error" test "$?" -ne 0
check "diff write failure is reported" grep -Fxq \
    'failed to write diff for Test_1.2.5_Fixed' "$work/diff-write.err"
check "diff write failure leaves no final TSV" test ! -e "$work/diff-write-failure/data/test_result.tsv"

(
    # shellcheck disable=SC2329 # The child script invokes this exported function.
    printf() {
        if [[ ${1:-} == '%s%*s  %s%*s  %s%*s  %s\n' && ${5:-} == Test_1.2.5_Fixed ]]; then
            echo "simulated diff table write failure" >&2
            return 1
        fi
        # shellcheck disable=SC2059 # Preserve the intercepted printf arguments.
        builtin printf "$@"
    }
    export -f printf
    env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.3 1.2.5
) > "$work/table-write.out" 2> "$work/table-write.err"
check "diff table write failure returns harness error" test "$?" -eq 2
check "diff table write failure is reported" grep -Fxq \
    'failed to format diff report for 1.2.3-release' "$work/table-write.err"
check "diff table write failure appears in summary" grep -Fxq \
    'Summary: 1 passed, 1 error' "$work/table-write.out"
check "run error appears in status legend" grep -Fxq \
    '  error          Test run or result collection error; see logs.' "$work/table-write.out"
check "passed appears in legend when an error also occurred" grep -Fxq \
    '  passed         All tests for this version passed.' "$work/table-write.out"
check "absent statuses are omitted from run error legend" test \
    "$(grep -cE '^  (failed|upgrade error) ' "$work/table-write.out" || :)" -eq 0
table_run_dir=$(sed -n 's/^Results saved to: //p' "$work/table-write.err")
check "incomplete diff report is not published" test ! -e "$table_run_dir/report_diff_1.2.3-release.txt"
check "temporary incomplete diff is removed" test ! -e "$table_run_dir/report_diff_1.2.3-release.txt.tmp"

for report_version in 1.2.3 1.2.5; do
    (
        TARGET_VERSION="$report_version-release"
        export TARGET_VERSION
        # shellcheck disable=SC2329 # The child script invokes this exported function.
        printf() {
            if [[ ${3:-} == "$TARGET_VERSION" ]] &&
                [[ ${1:-} == '%-*s  %s' || ${1:-} == '%-*s  %-*s  %s' ]]; then
                echo "simulated final report formatting failure" >&2
                return 1
            fi
            # shellcheck disable=SC2059 # Preserve the intercepted printf arguments.
            builtin printf "$@"
        }
        export -f printf
        env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" "$report_version"
    ) > "$work/final-format.out" 2> "$work/final-format.err"
    check "$report_version report formatting failure returns harness error" test "$?" -eq 2
    check "$report_version report formatting failure is reported" grep -Fxq \
        "failed to format final report for $report_version-release" "$work/final-format.err"
    check "$report_version incomplete final report is not printed" test ! -s "$work/final-format.out"
done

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
check "malformed results return internal harness error" test "$rc" -eq 2
check "malformed results are not reported as passed" grep -q '^1.2.5-release  error' "$work/malformed.out"
check "harness errors are counted separately" grep -Fxq 'Summary: 0 passed, 1 error' "$work/malformed.out"

for bad_case in unknown missing-diff wrong-artifact; do
    {
        printf 'version\ttest\tstatus\tartifact\n'
        if [[ $bad_case == unknown ]]; then
            printf '1.2.5-release\tTest_Success\tunexpected\t\n'
        elif [[ $bad_case == missing-diff ]]; then
            printf '1.2.5-release\tTest_Success\tfail\treport_diff_1.2.5-release.txt\n'
        else
            printf '1.2.5-release\tTest_Success\tfail\treport_diff.txt\n'
        fi
    } > "$work/malformed/data/1.2.5-release.tsv"
    if [[ $bad_case == wrong-artifact ]]; then
        : > "$work/malformed/report_diff_1.2.5-release.txt"
    fi
    (
        BASE_DIR=$demo
        RUN_DIR=$work/malformed
        VERSIONS=(1.2.5-release)
        source "$demo/lib/test_functions.sh"
        f_print_report
    ) > "$work/malformed.out" 2> "$work/malformed.err"
    check "$bad_case results return internal harness error" test "$?" -eq 2
done

mkdir -p "$work/bin"
for cmd in bash basename cat chmod cp date diff dirname gzip mkdir mktemp mv realpath rm sort tail tar wc; do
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
check "setup failure is counted separately" grep -Fxq 'Summary: 1 passed, 1 error' "$work/setup.out"
setup_run_dir=$(sed -n 's/^Results saved to: //p' "$work/setup.err")
check "setup failure report is saved" report_matches_stdout "$work/setup.out" "$setup_run_dir/report.txt"

(
    CLEANUP_FAILURE_MARKER="$work/cleanup-failed"
    export CLEANUP_FAILURE_MARKER
    # shellcheck disable=SC2329 # The child script invokes this exported function.
    rm() {
        if [[ ${1:-} == -rf && ${2:-} == */opt && ${3:-} == */results &&
              ! -e $CLEANUP_FAILURE_MARKER ]]; then
            : > "$CLEANUP_FAILURE_MARKER"
            echo "simulated container cleanup failure" >&2
            return 1
        fi
        command rm "$@"
    }
    export -f rm
    env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.4 1.2.5
) > "$work/cleanup.out" 2> "$work/cleanup.err"
check "container cleanup failure returns harness error" test "$?" -eq 2
check "container cleanup failure is reported" grep -Fxq \
    'failed to clean container directories' "$work/cleanup.err"
check "container cleanup failure appears in report" grep -q '^1.2.4-release  error' "$work/cleanup.out"
check "container cleanup failure skips tests" test \
    "$(grep -c 'f_run_testcases:.*1.2.4-release' "$work/cleanup.err" || :)" -eq 0
check "later version runs after cleanup failure" grep -q '^1.2.5-release  passed' "$work/cleanup.out"

DEMO_DOCKER_PULL_FAIL_VERSION=1.2.4-release \
    env -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION bash "$demo/run_tests.sh" 1.2.4 1.2.5 \
    > "$work/upgrade.out" 2> "$work/upgrade.err"
rc=$?
check "upgrade failure returns harness error" test "$rc" -eq 2
check "docker pull failure is reported" grep -Fxq \
    'error: docker pull failed for app:1.2.4-release' "$work/upgrade.err"
check "upgrade failure reason appears in report" grep -Fxq '1.2.4-release  upgrade error' "$work/upgrade.out"
check "failed upgrade skips its tests" test "$(grep -c 'f_run_testcases:.*1.2.4-release' "$work/upgrade.err" || :)" -eq 0
check "later version runs after upgrade failure" grep -q '^1.2.5-release  passed' "$work/upgrade.out"
check "upgrade failure is counted separately" grep -Fxq 'Summary: 1 passed, 1 error' "$work/upgrade.out"
upgrade_run_dir=$(sed -n 's/^Results saved to: //p' "$work/upgrade.err")
check "upgrade failure report is saved" report_matches_stdout "$work/upgrade.out" "$upgrade_run_dir/report.txt"

env -u DEMO_DOCKER_PULL_FAIL_VERSION -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION \
    bash "$demo/run_tests.sh" 1.2.6 1.2.5 > "$work/default-upgrade.out" 2> "$work/default-upgrade.err"
rc=$?
check "1.2.6 image pull failure returns harness error" test "$rc" -eq 2
check "1.2.6 image pull failure is reported" grep -Fxq \
    'error: docker pull failed for app:1.2.6-release' "$work/default-upgrade.err"
check "1.2.6 failed upgrade is reported" grep -Fxq \
    '1.2.6-release  upgrade error' "$work/default-upgrade.out"
check "later version runs after 1.2.6 image pull failure" \
    grep -q '^1.2.5-release  passed' "$work/default-upgrade.out"

env -u DEMO_DOCKER_PULL_FAIL_VERSION -u TEAMCITY_BUILD_ID -u TEAMCITY_VERSION \
    bash "$demo/run_tests.sh" 1.2.3 1.2.6 > "$work/mixed.out" 2> "$work/mixed.err"
check "harness error takes precedence over test failure" test "$?" -eq 2
check "mixed failures appear in summary" grep -Fxq \
    'Summary: 0 passed, 1 failed, 1 error' "$work/mixed.out"
check "status legend explains test failures" grep -Fxq \
    '  failed         One or more tests for this version failed; see diff report.' "$work/mixed.out"
check "status legend explains upgrade errors" grep -Fxq \
    '  upgrade error  Upgrade failed; tests for this version were not run. See logs.' "$work/mixed.out"
check "absent run error is omitted from status legend" test \
    "$(grep -c '^  error ' "$work/mixed.out" || :)" -eq 0
check "absent passed status is omitted from legend" test \
    "$(grep -c '^  passed ' "$work/mixed.out" || :)" -eq 0
mixed_header=$(grep '^version ' "$work/mixed.out")
mixed_failed=$(grep '^1.2.3-release ' "$work/mixed.out")
mixed_error=$(grep '^1.2.6-release ' "$work/mixed.out")
header_prefix=${mixed_header%%report}
failed_prefix=${mixed_failed%%results/*}
check "report path aligns after longest status" test "${#header_prefix}" -eq "${#failed_prefix}"
check "long status fits before report column" test "${#mixed_error}" -le "$(( ${#header_prefix} - 2 ))"

TEAMCITY_BUILD_ID=selftest TEAMCITY_VERSION=local bash "$demo/run_tests.sh" 1.2.5 > "$work/stdout" 2> "$work/stderr"
rc=$?
check "passing version returns exit code 0" test "$rc" -eq 0
check "passing report is correct" grep -Fxq 'Summary: 1 passed' "$work/stdout"
check "passing report omits status legend" test "$(grep -c '^Status:$' "$work/stdout" || :)" -eq 0
check "TeamCity simulation prints build status" grep -Fxq \
    "##teamcity[buildStatus text='1 passed']" "$work/stdout"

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

printf 'version\ttest\tstatus\tartifact\n1.2.5-release\tpassing\tpass\t\n1.2.5-release\tfailing\tfail\treport_diff_1.2.5-release.txt' > "$f"
(
    tail() { echo "simulated tail failure" >&2; return 1; }
    if tsv_read "$f"; then
        exit 1
    fi
    [[ $TSV_ERROR == "failed to read last byte" ]]
) > "$work/tail-failure.out" 2> "$work/tail-failure.err"
check "failed newline check rejects truncated results" test "$?" -eq 0

if LC_ALL=C.UTF-8 bash -c '[[ ${#1} -eq 1 ]]' _ '界' 2>/dev/null; then
    { tsv_header; tsv_row 1.2.5-release 'éé' pass ''; tsv_row 1.2.5-release '界' pass ''; \
      tsv_row 1.2.5-release abcdefghijkl pass ''; } > "$f"
    LC_ALL=C.UTF-8 bash -c 'source "$1"; f_format_tsv "$2"' _ \
        "$ROOT/lib/test_functions.sh" "$f" > "$work/unicode-table.out"
    check "Unicode TSV formatting succeeds" test "$?" -eq 0
    unicode_accent=$(grep 'éé' "$work/unicode-table.out")
    unicode_wide=$(grep '界' "$work/unicode-table.out")
    unicode_ascii=$(grep 'abcdefghijkl' "$work/unicode-table.out")
    accent_prefix=${unicode_accent%%pass*}
    wide_prefix=${unicode_wide%%pass*}
    ascii_prefix=${unicode_ascii%%pass*}
    accent_width=$(LC_ALL=C.UTF-8 wc -L <<< "$accent_prefix")
    wide_width=$(LC_ALL=C.UTF-8 wc -L <<< "$wide_prefix")
    ascii_width=$(LC_ALL=C.UTF-8 wc -L <<< "$ascii_prefix")
    check "accented test name aligns with ASCII name" test "$accent_width" -eq "$ascii_width"
    check "wide test name aligns with ASCII name" test "$wide_width" -eq "$ascii_width"
    LC_ALL=C.UTF-8 bash -c 'source "$1"; wc() { return 1; }; f_format_tsv "$2"' _ \
        "$ROOT/lib/test_functions.sh" "$f" > "$work/width-failure.out" 2> "$work/width-failure.err"
    check "failed width measurement returns an error" test "$?" -ne 0
    check "failed width measurement is reported" grep -Fxq \
        'failed to measure TSV field width' "$work/width-failure.err"
    check "failed width measurement does not produce a table" test ! -s "$work/width-failure.out"
else
    echo "skip  Unicode alignment test (C.UTF-8 locale unavailable)"
fi

printf '\n'
if (( fails )); then
    printf 'selftest: %s failed\n' "$fails"
    exit 1
fi
echo "selftest: all passed"
