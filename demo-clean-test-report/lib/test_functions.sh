#!/usr/bin/env bash
# Mocked functions. Replace the bodies with the real docker/app logic.
# The mocks only print the step they stand for (to stderr, so stdout carries
# only the final report). CONTAINER_DIR simulates the container's filesystem
# (/opt = the docker cp'd container/ folder, /results = test output);
# PARTS_DIR holds what was copied out of it.
#
# Globals provided by run_tests.sh: BASE_DIR, RESULTS_DIR, RUN_DIR, CONTAINER_DIR,
# PARTS_DIR, VERSIONS.

# shellcheck source=lib/tsv.sh
source "$(dirname "${BASH_SOURCE[0]}")/tsv.sh"

baseline_version="1.2.0"

f_step() { printf '==> %s\n' "$*" >&2; }

f_start_app() {
    f_step "f_start_app: start the app container"
}

# Sets up the container by copying the test harness (run_testcases.sh, tsv_write.sh, testcases/).
f_setup_container() {
    f_step "f_setup_container: docker cp container/ into the app container"
    mkdir -p "$CONTAINER_DIR/opt" "$CONTAINER_DIR/results" || return 1
    cp -r "$BASE_DIR/container/." "$CONTAINER_DIR/opt/" || return 1
    chmod +x "$CONTAINER_DIR/opt"/*.sh || return 1
}

f_setup_app() {
    f_step "f_setup_app: load the app config into the DB"
}

f_upgrade_app() {
    local version=$1
    f_step "f_upgrade_app: upgrade the app to $version"
}

# Runs the test cases inside the docker container (mock of docker exec):
# /opt/run_testcases.sh generates <version>.tsv (and report_diff_<version>.txt
# on failures) in /results. Returns non-zero only for harness errors.
#
# Note: /results is cleaned at the start of each run. Only the latest version's
# results exist in the container at any time. The host (f_report) copies them out.
f_run_testcases() {
    local version=$1
    f_step "f_run_testcases: docker exec /opt/run_testcases.sh $version"
    # Demo: tell the script where /results points to
    CONTAINER_RESULTS="$CONTAINER_DIR/results" "$CONTAINER_DIR/opt/run_testcases.sh" "$version"
}

# Copies the results of one version out of the container (mock of docker cp).
# Also prepends the formatted TSV header and content to the diff report for complete view.
f_report() {
    local version=$1
    local diff_name="report_diff_${baseline_version}_to_${version}.txt"
    f_step "f_report: docker cp container:/results/{data/$version.tsv,$diff_name}"
    cp "$CONTAINER_DIR/results/data/$version.tsv" "$RUN_DIR/data/" || return 1
    cp "$CONTAINER_DIR/results/debug/processed_xmls_$version.tar.gz" "$RUN_DIR/debug/" || return 1
    
    # If there's a diff report, prepend file header and formatted TSV to the diff
    if [[ -f $CONTAINER_DIR/results/$diff_name ]]; then
        {
            printf '// %s\n' "$diff_name"
            echo
            # Add TSV header and results with nice formatting
            echo "Test Results:"
            echo "============="
            f_format_tsv "$RUN_DIR/data/$version.tsv" || return 1
            echo
            # Then add the full diff
            cat "$CONTAINER_DIR/results/$diff_name" || return 1
        } > "$RUN_DIR/$diff_name.tmp" || return 1
        mv "$RUN_DIR/$diff_name.tmp" "$RUN_DIR/$diff_name" || return 1
    fi
}

# Display-only: control characters would break the human report layout.
f_clean() { local v=${1//[$'\t\r\n']/ }; printf '%s' "$v"; }

# Format TSV file with aligned columns using column command
f_format_tsv() {
    column -t -s $'\t' "$1"
}

# Generates final report and summary from all per-version TSVs.
# All report generation happens on the host (locally), not in the container.
f_print_report() {
    local version vstatus vartifact width report="" rows=()
    local vpassed=0 vfailed=0
    local summary_tmp="$RUN_DIR/data/summary.tsv.tmp"

    # Create global summary atomically (write to temp, then move)
    {
        tsv_header
        for version in "${VERSIONS[@]}"; do
            if [[ -f $RUN_DIR/data/$version.tsv ]]; then
                tail -n +2 "$RUN_DIR/data/$version.tsv"
            fi
        done
    } > "$summary_tmp"
    mv "$summary_tmp" "$RUN_DIR/data/summary.tsv" || return 2

    # Build version status lines
    for version in "${VERSIONS[@]}"; do
        if [[ ! -f $RUN_DIR/data/$version.tsv ]]; then
            vstatus=error
            vartifact=""
        else
            # Determine version status: check if any test failed
            vstatus=passed
            if grep -qE $'\tfail(\t|$)' "$RUN_DIR/data/$version.tsv"; then
                vstatus=failed
                # Find the diff file for this version (new naming: baseline_to_version.txt)
                vartifact=$(find "$RUN_DIR" -name "report_diff_*_to_${version}.txt" -print -quit 2>/dev/null)
                vartifact=${vartifact##*/}
                if [[ -n $vartifact ]]; then
                    vartifact="${RUN_DIR#"$BASE_DIR"/}/$vartifact"
                fi
            else
                vartifact=""
            fi
        fi
        case $vstatus in
            passed) vpassed=$((vpassed + 1)) ;;
            *)      vfailed=$((vfailed + 1)) ;;
        esac
        rows+=("$version"$'\t'"$vstatus"$'\t'"$vartifact")
    done

    # Format final report
    width=7
    for version in "${VERSIONS[@]}"; do (( ${#version} > width )) && width=${#version}; done
    report=$(printf '%-*s  %-6s  %s' "$width" version status report)$'\n'
    for line in "${rows[@]}"; do
        IFS=$'\t' read -r version vstatus vartifact <<< "$line"
        if [[ -n $vartifact ]]; then
            report+=$(printf '%-*s  %-6s  %s' "$width" "$version" "$vstatus" "$vartifact")$'\n'
        else
            report+=$(printf '%-*s  %s' "$width" "$version" "$vstatus")$'\n'
        fi
    done
    report+=$'\n'"Summary: $vpassed passed, $vfailed failed"
    report+=$'\n\n'"─────────────────────────────────────"
    report+=$'\n'"Artifacts:"
    report+=$'\n'"  data/          Structured test results (TSV format)"
    report+=$'\n'"  debug/         Full XML archives for manual inspection"
    report+=$'\n'"  report_diff_*  Unified diffs for failed tests"
    
    # Write report atomically to avoid corruption if read mid-write
    printf '%s\n' "$report" > "$RUN_DIR/report.txt.tmp"
    mv "$RUN_DIR/report.txt.tmp" "$RUN_DIR/report.txt" || return 2
    printf '%s\n' "$report"

    # TeamCity only: show the result as the build status text.
    if [[ -n "${TEAMCITY_VERSION:-}" ]]; then
        echo "##teamcity[buildStatus text='$vpassed passed, $vfailed failed']"
    fi

    (( vfailed > 0 )) && return 1
    return 0
}
