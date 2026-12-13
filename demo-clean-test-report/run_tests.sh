#!/usr/bin/env bash
# Starts the app, then per version: upgrade, run test cases, fetch results.
# The final report goes to stdout (and results/report.txt); step logs go to stderr.
# Artifacts (results/): report.txt, summary.tsv, report_diff_<version>_vs_baseline_<baseline>.txt.
# Exit code: 0 all passed, 1 test failure, 2 harness error.
#
# Usage: run_tests.sh [snapshot|release] <versions>...
#   run_tests.sh 1.2.3 1.2.4                → test 1.2.3-release, 1.2.4-release
#   run_tests.sh release 1.2.3 1.2.4        → test 1.2.3-release, 1.2.4-release
#   run_tests.sh snapshot 1.2.3 1.2.4       → test 1.2.3-snapshot, 1.2.4-snapshot
#
# -e is deliberately off: every step's status is checked explicitly so that one
# broken version is reported as an error and the remaining versions still run.
set -uo pipefail

BASE_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$BASE_DIR" || exit 2
RESULTS_DIR="$BASE_DIR/results"
export BASE_DIR RESULTS_DIR
CONTAINER_DIR=$(mktemp -d) || { echo "failed to create container directory" >&2; exit 2; }
trap 'rm -rf "$CONTAINER_DIR"' EXIT

# shellcheck source=lib/test_functions.sh
source lib/test_functions.sh

# Parse mode (snapshot|release, default release)
MODE=release
if [[ ${1:-} == @(snapshot|release) ]]; then
    MODE=$1
    shift
fi

# Build version list from remaining arguments, or use defaults
if (( $# == 0 )); then
    # Default versions for quick demo
    VERSIONS=("1.2.3-$MODE" "1.2.4-$MODE" "1.2.5-$MODE")
else
    VERSIONS=()
    while (( $# > 0 )); do
        # Don't double-suffix if the version already ends with -snapshot or -release
        if [[ $1 == *-@(snapshot|release) ]]; then
            VERSIONS+=("$1")
        else
            VERSIONS+=("$1-$MODE")
        fi
        shift
    done
fi

# Versions end up in file names; reject invalid or duplicate versions.
declare -A seen_versions=()
for version in "${VERSIONS[@]}"; do
    if [[ ! $version =~ ^[0-9]+(\.[0-9]+)+(-[A-Za-z0-9._-]+)?$ ]]; then
        echo "invalid version: '$version'" >&2
        exit 2
    fi
    if [[ ${seen_versions["$version"]:-} == 1 ]]; then
        echo "duplicate version: '$version'" >&2
        exit 2
    fi
    seen_versions["$version"]=1
done

# Determine run folder: on TeamCity use current results/, on local use timestamped folder
if [[ -n "${TEAMCITY_BUILD_ID:-}" ]]; then
    # TeamCity: retain unrelated files and remove only known generated artifacts.
    RUN_DIR="$RESULTS_DIR"
    mkdir -p "$RUN_DIR/data" "$RUN_DIR/debug" || exit 2
    if [[ -L $RUN_DIR/data || -L $RUN_DIR/debug ]]; then
        echo "refusing symlinked results subdirectory: $RUN_DIR" >&2
        exit 2
    fi
    shopt -s nullglob
    for old_file in "$RUN_DIR"/data/*.tsv "$RUN_DIR"/debug/processed_xmls_*.tar.gz \
        "$RUN_DIR"/report_diff_*.txt "$RUN_DIR"/report.txt; do
        [[ -e $old_file ]] || continue
        rm -- "$old_file" || exit 2
    done
    shopt -u nullglob
else
    mkdir -p "$RESULTS_DIR" || exit 2
    TIMESTAMP=$(date +%Y%m%d_%H%M%S) || exit 2
    RUN_DIR=$(mktemp -d "$RESULTS_DIR/run_${TIMESTAMP}_XXXXXX") || exit 2
    mkdir -p "$RUN_DIR/data" "$RUN_DIR/debug" || exit 2
fi

export RUN_DIR

f_start_app || exit 2
f_setup_app || exit 2
harness_error=0

for version in "${VERSIONS[@]}"; do
    if ! f_upgrade_app "$version"; then
        echo "error: upgrade failed for $version" >&2
        UPGRADE_FAILURES["$version"]=1
        harness_error=1
        continue
    fi
    if ! f_setup_container; then
        echo "error: container setup failed for $version" >&2
        VERSION_FAILURES["$version"]=1
        harness_error=1
        continue
    fi
    if ! f_run_testcases "$version"; then
        echo "error: f_run_testcases failed for $version" >&2
        VERSION_FAILURES["$version"]=1
        harness_error=1
        continue
    fi
    if ! f_report "$version"; then
        echo "error: f_report failed for $version" >&2
        VERSION_FAILURES["$version"]=1
        rm -f -- "$RUN_DIR/data/$version.tsv" || echo "failed to remove test results for $version" >&2
        harness_error=1
    fi
done

f_print_report
report_status=$?
find "$RUN_DIR" -type d -empty -delete

# On local runs, show where results were saved
if [[ -z "${TEAMCITY_BUILD_ID:-}" ]]; then
    echo "Results saved to: $RUN_DIR" >&2
fi

(( harness_error )) && exit 2
exit "$report_status"
