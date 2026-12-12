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

declare -A UPGRADE_FAILURES=()

f_step() { printf '==> %s\n' "$*" >&2; }

f_start_app() {
    f_step "f_start_app: start the app container"
}

# Sets up the container by copying the test harness (run_testcases.sh, tsv_write.sh, testcases/).
f_setup_container() {
    f_step "f_setup_container: docker cp container/ into the app container"
    if ! rm -rf "$CONTAINER_DIR/opt" "$CONTAINER_DIR/results"; then
        echo "failed to clean container directories" >&2
        return 1
    fi
    mkdir -p "$CONTAINER_DIR/opt" "$CONTAINER_DIR/results" || return 1
    cp -r "$BASE_DIR/container/." "$CONTAINER_DIR/opt/" || return 1
    chmod +x "$CONTAINER_DIR/opt"/*.sh || return 1
}

f_setup_app() {
    f_step "f_setup_app: load the app config into the DB"
}

f_upgrade_app() {
    local version=$1
    local fail_version=${DEMO_DOCKER_PULL_FAIL_VERSION:-1.2.6}
    f_step "f_upgrade_app: upgrade the app to $version"
    if [[ $version == "$fail_version" || ${version%%-*} == "$fail_version" ]]; then
        echo "error: docker pull failed for app:$version" >&2
        return 1
    fi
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
# Also prepends a header + the formatted TSV so the diff report is self-contained.
f_report() {
  local version="${1}"
  local line artifact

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

  if ! tsv_read "$dst_tsv"; then
    echo "invalid results for $version: $TSV_ERROR" >&2
    return 1
  fi
  if ! (
    tsv_header || exit 1
    for line in "${TSV_LINES[@]}"; do
      tsv_split "$line"
      artifact=${TSV_FIELDS[3]}
      if [[ $artifact == "report_diff.txt" ]]; then
        artifact="report_diff_${version}.txt"
      fi
      tsv_row "${TSV_FIELDS[0]}" "${TSV_FIELDS[1]}" "${TSV_FIELDS[2]}" "$artifact" || exit 1
    done
  ) > "${dst_tsv}.tmp"; then
    echo "failed to rewrite test results for $version" >&2
    rm -f -- "${dst_tsv}.tmp" || echo "failed to remove temporary test results" >&2
    return 1
  fi
  if ! mv "${dst_tsv}.tmp" "$dst_tsv"; then
    echo "failed to publish test results for $version" >&2
    rm -f -- "${dst_tsv}.tmp" || echo "failed to remove temporary test results" >&2
    return 1
  fi

  if ! cp "${src_tar}" "${dst_tar}.tmp"; then
    echo "failed to copy debug archive for $version" >&2
    rm -f -- "${dst_tar}.tmp" || echo "failed to remove temporary debug archive" >&2
    return 1
  fi
  if ! mv "${dst_tar}.tmp" "${dst_tar}"; then
    echo "failed to publish debug archive for $version" >&2
    rm -f -- "${dst_tar}.tmp" || echo "failed to remove temporary debug archive" >&2
    return 1
  fi

  # Diff report is optional — only copy and enrich when it exists
  if [[ -f ${src_diff} ]]; then
    if ! {
      printf '// %s\n' "${dst_diff##*/}" &&
      echo &&
      echo "Test Results:" &&
      echo "=============" &&
      f_format_tsv "${dst_tsv}" &&
      echo &&
      cat "${src_diff}"
    } > "${dst_diff}.tmp"; then
      echo "failed to format diff report for $version" >&2
      rm -f -- "${dst_diff}.tmp" || echo "failed to remove temporary diff report" >&2
      return 1
    fi
    mv "${dst_diff}.tmp" "${dst_diff}" || return 1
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
            field=$(f_clean "${TSV_FIELDS[$i]}") || return 1
            (( ${#field} > widths[i] )) && widths[i]=${#field}
        done
    done
    printf '%-*s  %-*s  %-*s  %s\n' \
        "${widths[0]}" version "${widths[1]}" test "${widths[2]}" status artifact || return 1
    for line in "${TSV_LINES[@]}"; do
        tsv_split "$line"
        fields=()
        for i in 0 1 2 3; do
            field=$(f_clean "${TSV_FIELDS[$i]}") || return 1
            fields+=("$field")
        done
        printf '%-*s  %-*s  %-*s  %s\n' \
            "${widths[0]}" "${fields[0]}" "${widths[1]}" "${fields[1]}" \
            "${widths[2]}" "${fields[2]}" "${fields[3]}" || return 1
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
                if [[ $artifact != "$diff_name" ]]; then
                    echo "invalid results for $version: incorrect diff artifact '$artifact'" >&2
                    return 1
                fi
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
    local version vstatus vartifact width report="" formatted_row summary rows=() valid_versions=()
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

    if ! (
        tsv_header || exit 1
        for version in "${valid_versions[@]}"; do
            tail -n +2 "$RUN_DIR/data/$version.tsv" || exit 1
        done
    ) > "$summary_tmp"; then
        echo "failed to write summary" >&2
        rm -f -- "$summary_tmp" || echo "failed to remove temporary summary" >&2
        return 2
    fi
    if ! mv "$summary_tmp" "$RUN_DIR/data/summary.tsv"; then
        echo "failed to publish summary" >&2
        rm -f -- "$summary_tmp" || echo "failed to remove temporary summary" >&2
        return 2
    fi

    # Format final report
    width=7
    for version in "${VERSIONS[@]}"; do (( ${#version} > width )) && width=${#version}; done
    if ! report=$(printf '%-*s  %-6s  %s' "$width" version status report); then
        echo "failed to format final report header" >&2
        return 2
    fi
    report+=$'\n'
    for line in "${rows[@]}"; do
        IFS=$'\t' read -r version vstatus vartifact <<< "$line"
        if [[ -n $vartifact ]]; then
            if ! formatted_row=$(printf '%-*s  %-6s  %s' "$width" "$version" "$vstatus" "$vartifact"); then
                echo "failed to format final report for $version" >&2
                return 2
            fi
        else
            if ! formatted_row=$(printf '%-*s  %s' "$width" "$version" "$vstatus"); then
                echo "failed to format final report for $version" >&2
                return 2
            fi
        fi
        report+="$formatted_row"$'\n'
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
