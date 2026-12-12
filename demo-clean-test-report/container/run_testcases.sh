#!/usr/bin/env bash
# CONCEPT: How to test XML queue processing
# 
# Pattern:
#   1. POST testcases/<name>/input.xml to the app → get processed output
#   2. diff it against testcases/<name>/reference.xml (baseline v1.2.0)
#   3. No diff → pass; has diff → fail + save diff to report
#   4. Output: TSV (always) + diff report (only if failures)
#
# In production, replace the POST step with your real app endpoint.
# This demo structure shows the concept.
#
# Usage: run_testcases.sh <version>
# Note: Writes to /results (always fresh in new container)

set -uo pipefail
export LC_ALL=C
shopt -s nullglob

baseline_version="1.2.0"
version=${1:?usage: run_testcases.sh <version>}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$here/tsv_write.sh"

if [[ ! $version =~ ^[0-9]+(\.[0-9]+)+(-[A-Za-z0-9._-]+)?$ ]]; then
    echo "invalid version: '$version' (expected dotted numbers with optional suffix)" >&2
    exit 1
fi
version_number=${version%%-*}

# In production: POST input.xml to real app, get back processed_output.xml
# For demo: compare reference.xml vs simulated_output.xml to show the pattern
# post_xml() { curl -s -X POST http://app:5000/process -d @"$1"; }

# Only a dedicated results directory created or adopted by this runner is cleaned.
out_dir=$(realpath -m -- "${CONTAINER_RESULTS:-$here/results}") || exit 1
if [[ $out_dir == / || $out_dir == "$(pwd -P)" || $out_dir == "$here" ]]; then
    echo "refusing unsafe results directory: $out_dir" >&2
    exit 1
fi
mkdir -p "$out_dir" || exit 1
marker="$out_dir/.testcase-results"
if [[ -L $marker || ( -e $marker && ! -f $marker ) ]]; then
    echo "invalid results marker: $marker" >&2
    exit 1
fi
if [[ ! -f $marker ]]; then
    shopt -s dotglob
    for entry in "$out_dir"/*; do
        case "${entry##*/}" in
            .gitkeep|.gitignore) [[ -f $entry && ! -L $entry ]] && continue ;;
            data|debug)
                if [[ -d $entry && ! -L $entry ]]; then
                    contents=("$entry"/*)
                    (( ${#contents[@]} == 0 )) && continue
                fi
                ;;
        esac
        echo "refusing nonempty unowned results directory: $out_dir" >&2
        exit 1
    done
    shopt -u dotglob
    printf 'testcase results\n' > "$marker" || exit 1
elif [[ $(<"$marker") != 'testcase results' ]]; then
    echo "invalid results marker: $marker" >&2
    exit 1
fi
mkdir -p "$out_dir/data" "$out_dir/debug" || exit 1
if [[ -L $out_dir/data || -L $out_dir/debug ]]; then
    echo "refusing symlinked results subdirectory: $out_dir" >&2
    exit 1
fi
for old_file in "$out_dir"/data/*.tsv "$out_dir"/debug/processed_xmls_*.tar.gz "$out_dir/debug/processed_xmls.tar.gz" \
    "$out_dir"/report_diff_*.txt "$out_dir/report_diff.txt"; do
    [[ -e $old_file || -L $old_file ]] || continue
    if [[ ! -f $old_file || -L $old_file ]]; then
        echo "refusing unexpected results entry: $old_file" >&2
        exit 1
    fi
    rm -- "$old_file" || exit 1
done
tsv="$out_dir/data/test_result.tsv"
diff_name="report_diff.txt"
diff_file="$out_dir/$diff_name"

test_dirs=("$here"/testcases/*/)
if (( ${#test_dirs[@]} == 0 )); then
    echo "no test cases found in $here/testcases" >&2
    exit 1
fi

one_diff=$(mktemp) || { echo "mktemp failed for one_diff" >&2; exit 1; }
diffs_file=$(mktemp) || { echo "mktemp failed for diffs_file" >&2; exit 1; }
trap 'rm -f "$one_diff" "$diffs_file" "$tsv.tmp" "$diff_file.tmp"' EXIT

tsv_header > "$tsv.tmp" || { echo "failed to write results header" >&2; exit 1; }
declare -i failed
failed=0
archive_files=()

for dir in "${test_dirs[@]}"; do
    dir=${dir%/}
    name=$(basename "$dir")
    
    # Skip reference directory (not a test case)
    if [[ "$name" == "reference" ]]; then
        continue
    fi
    
    status=pass
    artifact=""

    # Version-aware test logic: different tests fail in different versions
    # This demonstrates how real app versions have regressions and fixes
    processed_to_use="$dir/reference_output.xml"
    
    case "$name" in
        Test_Success)
            # Always passes.
            ;;
        Test_1.2.4_Regression)
            # Regression: fails in v1.2.4, passes in others
            if [[ $version_number == 1.2.4 ]]; then
                processed_to_use="$dir/reference_broken.xml"
            fi
            ;;
        Test_1.2.5_Fixed)
            # Fix: fails in v1.2.3-v1.2.4, passes in v1.2.5+
            if [[ $version_number != 1.2.5 ]] \
                && printf '1.2.3\n%s\n1.2.5\n' "$version_number" | sort -VC; then
                processed_to_use="$dir/reference_broken.xml"
            else
                rc=$?
                if (( rc != 1 )); then
                    echo "failed to compare version $version" >&2
                    exit 1
                fi
            fi
            ;;
    esac

    if [[ -f "$dir/input.xml" && -f "$dir/reference.xml" && -f "$processed_to_use" ]]; then
        archive_files+=("testcases/$name/input.xml" "testcases/$name/${processed_to_use##*/}")
        diff -u --label "reference/$name.xml" --label "processed/$version/$name.xml" \
            "$dir/reference.xml" "$processed_to_use" > "$one_diff"
        rc=$?
    else
        echo "ERROR: missing input, baseline, or simulated output for $name" >&2
        exit 1
    fi
    
    if (( rc > 1 )); then
        echo "diff failed for $name (exit $rc)" >&2
        exit 1
    elif (( rc == 1 )); then
        status=fail
        failed=1
        artifact=$diff_name  # Keep filename for data completeness; file header provides context
        
        # Append diff block to diffs_file with structured wrapping
        {
            printf '================================================================================\n' &&
            printf 'TEST:     %s\n' "$name" &&
            printf 'BASELINE: %s  →  ACTUAL: %s\n' "$baseline_version" "$version" &&
            printf '================================================================================\n' &&
            printf '\n' &&
            cat "$one_diff" &&
            printf '\n' &&
            printf '========== END: %s ==========\n' "$name"
        } >> "$diffs_file" || { echo "failed to write diff for $name" >&2; exit 1; }
    fi

    tsv_row "$version" "$name" "$status" "$artifact" >> "$tsv.tmp" || {
        echo "failed to write result for $name" >&2
        exit 1
    }
done

# Build diff report with legend (only if there are failures)
if (( failed )); then
    if ! {
        # Add diff legend
        printf 'Diff Legend:\n' &&
        printf '============\n' &&
        printf -- '-  line removed from baseline (expected version %s)\n' "$baseline_version" &&
        printf '+  line added in actual version under test (%s)\n' "$version" &&
        printf '   leading space: unchanged line (context)\n' &&
        printf '   --- and +++ identify files; @@ identifies a diff hunk\n' &&
        printf '\n' &&
        # Then append all test diffs
        cat "$diffs_file"
    } > "$diff_file.tmp"; then
        echo "failed to write diff report for $version" >&2
        exit 1
    fi
    mv "$diff_file.tmp" "$diff_file" || {
        echo "failed to publish diff report for $version" >&2
        exit 1
    }
fi

# TSV file (unchanged from original)
mv "$tsv.tmp" "$tsv" || exit 1

# Archive each input and its selected simulated processed XML.
tar czf "$out_dir/debug/processed_xmls.tar.gz" -C "$here" -- "${archive_files[@]}" || {
    echo "failed to create processed XML archive for $version" >&2
    exit 1
}
