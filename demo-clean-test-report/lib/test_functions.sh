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
declare -A UPGRADE_FAILURES=()

f_step() { printf '==> %s\n' "$*" >&2; }

f_start_app() {
    f_step "f_start_app: start the app container"
}

# Sets up the container by copying the test harness (run_testcases.sh, tsv_write.sh, testcases/).
f_setup_container() {
    f_step "f_setup_container: docker cp container/ into the app container"
    rm -rf "$CONTAINER_DIR/opt" "$CONTAINER_DIR/results"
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
# /opt/run_testcases.sh generates <version>.tsv (and report_diff_<version>_vs_baseline_<baseline>.txt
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
# Also prepends a header + the formatted TSV so the diff report is self-contained.
f_report() {
  local version="${1}"

  # -------------------------------------------------------------------------
  # Define all source and destination paths once.
  # src_* = inside the (mocked) container
  # dst_* = on the host, under $RUN_DIR
  # -------------------------------------------------------------------------
  local src_dir="${CONTAINER_DIR}/results"
  local dst_dir="${RUN_DIR}"

  local src_tsv="${src_dir}/data/test_result.tsv"
  local dst_tsv="${dst_dir}/data/${version}.tsv"

  local src_tar="${src_dir}/debug/processed_xmls.tar.gz"
  local dst_tar="${dst_dir}/debug/processed_xmls_${version}.tar.gz"

  local src_diff="${src_dir}/report_diff.txt"
  local dst_diff="${dst_dir}/report_diff_${version}.txt"

  # Destination dirs should already have been created earlier
  if [[ ! -d ${dst_dir}/data || ! -d ${dst_dir}/debug ]]; then
    echo "Required destination directories missing under ${dst_dir}" >&2
    return 1
  fi

  f_step "f_report: docker cp container:/results/data/test_result.tsv ${dst_tsv}"

  # -------------------------------------------------------------------------
  # Copy the result files out.
  # TSV is mandatory.
  # Tar is mandatory.
  # Diff report is optional.
  # -------------------------------------------------------------------------
  if ! cp "${src_tsv}" "${dst_tsv}"; then
    echo "Failed to copy test results TSV" >&2
    return 1
  fi

  cp "${src_tar}" "${dst_tar}" || return 1

  # Diff report is optional — only copy and enrich when it exists
  if [[ -f ${src_diff} ]]; then
    cp "${src_diff}" "${dst_diff}" || return 1
    # Enrich the diff report:
    #   1. write a small header that names the file
    #   2. add a nicely formatted copy of the TSV results
    #   3. append the original diff content
    # Write to .tmp first, then move into place (atomic replace).
    if [[ -f ${dst_diff} ]]; then
        {
        printf '// %s\n' "$(basename "${dst_diff}")"
        echo
        echo "Test Results:"
        echo "============="
         if [[ ! -f ${dst_diff} ]]; then
            echo "ALARM"
         fi
        f_format_tsv "${dst_tsv}" || return 1
        echo
        cat "${dst_diff}" || return 1
        } > "${dst_diff}.tmp" || return 1

        mv "${dst_diff}.tmp" "${dst_diff}" || return 1
    fi
  fi
}

# Display-only: control characters would break the human report layout.
f_clean() { local v=${1//[$'\t\r\n']/ }; printf '%s' "$v"; }

# Format TSV file with aligned columns without requiring column(1).
f_format_tsv() {
    local file=$1 line field i
    local -a widths=(7 4 6 8) fields=()
    if ! tsv_read "$file"; then
        echo "invalid TSV $file: $TSV_ERROR" >&2
        return 1
    fi
    for line in "${TSV_LINES[@]}"; do
        tsv_split "$line"
        for i in 0 1 2 3; do
            field=$(f_clean "${TSV_FIELDS[$i]}")
            (( ${#field} > widths[i] )) && widths[i]=${#field}
        done
    done
    printf '%-*s  %-*s  %-*s  %s\n' \
        "${widths[0]}" version "${widths[1]}" test "${widths[2]}" status artifact
    for line in "${TSV_LINES[@]}"; do
        tsv_split "$line"
        fields=()
        for i in 0 1 2 3; do fields+=("$(f_clean "${TSV_FIELDS[$i]}")"); done
        printf '%-*s  %-*s  %-*s  %s\n' \
            "${widths[0]}" "${fields[0]}" "${widths[1]}" "${fields[1]}" \
            "${widths[2]}" "${fields[2]}" "${fields[3]}"
    done
}

f_validate_results() {
    local version file line status artifact
    version=$1
    file=$2

    local diff_name="report_diff_${version}.txt"
    RESULT_STATUS=passed
    RESULT_ARTIFACT=""
    if ! tsv_read "$file"; then
        echo "invalid results for $version: $TSV_ERROR" >&2
        return 1
    fi
    if (( ${#TSV_LINES[@]} == 0 )); then
        echo "invalid results for $version: no tests" >&2
        return 1
    fi
    for line in "${TSV_LINES[@]}"; do
        tsv_split "$line"
        status=${TSV_FIELDS[2]}
        artifact=${TSV_FIELDS[3]}
        if [[ ${TSV_FIELDS[0]} != "$version" || -z ${TSV_FIELDS[1]} ]]; then
            echo "invalid results for $version: incorrect version or empty test name" >&2
            return 1
        fi
        case "$status" in
            pass)
                if [[ -n $artifact ]]; then
                    echo "invalid results for $version: passing test has an artifact" >&2
                    return 1
                fi
                ;;
            fail)
                if [[ ! -f $RUN_DIR/$diff_name ]]; then
                    echo "invalid results for $version: missing diff report" >&2
                    return 1
                fi
                RESULT_STATUS=failed
                RESULT_ARTIFACT="${RUN_DIR#"$BASE_DIR"/}/$diff_name"
                ;;
            *)
                echo "invalid results for $version: unknown status '$status'" >&2
                return 1
                ;;
        esac
    done
}

# Generates final report and summary from all per-version TSVs.
# All report generation happens on the host (locally), not in the container.
f_print_report() {
    local version vstatus vartifact width report="" summary rows=() valid_versions=()
    local vpassed=0 vfailed=0 verror=0 report_error=0
    local summary_tmp="$RUN_DIR/data/summary.tsv.tmp"

    # Build version status lines
    for version in "${VERSIONS[@]}"; do
        if [[ ${UPGRADE_FAILURES[$version]:-} == 1 ]]; then
            vstatus=error
            vartifact=""
            report_error=1
        elif ! f_validate_results "$version" "$RUN_DIR/data/$version.tsv"; then
            vstatus=error
            vartifact=""
            report_error=1
        else
            vstatus=$RESULT_STATUS
            vartifact=$RESULT_ARTIFACT
            valid_versions+=("$version")
        fi
        case $vstatus in
            passed) vpassed=$((vpassed + 1)) ;;
            failed) vfailed=$((vfailed + 1)) ;;
            error)  verror=$((verror + 1)) ;;
        esac
        if [[ ${UPGRADE_FAILURES[$version]:-} == 1 ]]; then
            vstatus="error (upgrade failed)"
        fi
        rows+=("$version"$'\t'"$vstatus"$'\t'"$vartifact")
    done

    {
        tsv_header || return 2
        for version in "${valid_versions[@]}"; do
            tail -n +2 "$RUN_DIR/data/$version.tsv" || return 2
        done
    } > "$summary_tmp" || return 2
    mv "$summary_tmp" "$RUN_DIR/data/summary.tsv" || return 2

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
    summary="$vpassed passed, $vfailed failed"
    (( verror )) && summary+=", $verror error"
    report+=$'\n'"Summary: $summary"
    report+=$'\n\n'"─────────────────────────────────────"
    report+=$'\n'"Artifacts:"
    report+=$'\n'"  data/          Test results in TSV (tab-separated values) format"
    report+=$'\n'"  debug/         Input and processed XML archives for manual inspection"
    report+=$'\n'"  report_diff_*  Unified diffs for failed tests (optional - only present when tests failed)"
    
    # Write report atomically to avoid corruption if read mid-write
    printf '%s\n' "$report" > "$RUN_DIR/report.txt.tmp" || return 2
    mv "$RUN_DIR/report.txt.tmp" "$RUN_DIR/report.txt" || return 2
    printf '\n%s\n' "$report" || return 2

    # TeamCity only: show the result as the build status text.
    if [[ -n "${TEAMCITY_VERSION:-}" ]]; then
        echo "##teamcity[buildStatus text='$summary']"
    fi

    (( report_error )) && return 2
    (( vfailed > 0 )) && return 1
    return 0
}
