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

# In production: POST input.xml to real app, get back processed_output.xml
# For demo: compare reference.xml vs simulated_output.xml to show the pattern
# post_xml() { curl -s -X POST http://app:5000/process -d @"$1"; }

# In production: writes to /results inside container
# In demo: defaults to ./results (relative to script dir) for testing without sudo
# Can override with CONTAINER_RESULTS env var
out_dir=${CONTAINER_RESULTS:-./results}
# Clean previous results (note: * glob doesn't match .gitkeep, so it's preserved)
# Use parameter expansion guard to prevent accidental rm -rf on wrong path
rm -rf "${out_dir:?}/"* 2>/dev/null || true
mkdir -p "$out_dir/data" "$out_dir/debug"
tsv="$out_dir/data/$version.tsv"
diff_name="report_diff_${baseline_version}_to_${version}.txt"
diff_file="$out_dir/$diff_name"

test_dirs=("$here"/testcases/*/)
if (( ${#test_dirs[@]} == 0 )); then
    echo "no test cases found in $here/testcases" >&2
    exit 1
fi

processed=$(mktemp) || { echo "mktemp failed for processed" >&2; exit 1; }
one_diff=$(mktemp) || { echo "mktemp failed for one_diff" >&2; exit 1; }
header_file=$(mktemp) || { echo "mktemp failed for header_file" >&2; exit 1; }
diffs_file=$(mktemp) || { echo "mktemp failed for diffs_file" >&2; exit 1; }
trap 'rm -f "$processed" "$one_diff" "$header_file" "$diffs_file" "$tsv.tmp" "$diff_file.tmp"' EXIT

tsv_header > "$tsv.tmp"
failed=0

# Start with version header and test results (for diff report only)
{
    printf 'version %s\n' "$version"
} > "$header_file"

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
    reference_to_use="$dir/reference.xml"
    
    case "$name" in
        Test_Success)
            # Always passes: compare reference.xml vs reference_output.xml
            reference_to_use="$dir/reference.xml"
            ;;
        Test_Regression_1.2.4)
            # Regression: fails in v1.2.4, passes in others
            if [[ "$version" == *"1.2.4"* ]]; then
                # Intentionally use a broken reference to trigger diff
                reference_to_use="$dir/reference_broken.xml"
            else
                reference_to_use="$dir/reference.xml"
            fi
            ;;
        Test_Fixed_1.2.5)
            # Fix: fails in v1.2.3-v1.2.4, passes in v1.2.5+
            if [[ "$version" == *"1.2.5"* ]]; then
                # Fixed: now passes
                reference_to_use="$dir/reference.xml"
            else
                # Still broken: use broken reference
                reference_to_use="$dir/reference_broken.xml"
            fi
            ;;
    esac

    # For demo: compare reference.xml vs reference_output.xml to show structure
    # In production: POST input.xml, capture output, compare against reference_output.xml
    if [[ -f "$reference_to_use" && -f "$dir/reference_output.xml" ]]; then
        diff -u --label "reference/$name.xml" --label "processed/$version/$name.xml" \
            "$reference_to_use" "$dir/reference_output.xml" > "$one_diff"
        rc=$?
    else
        echo "ERROR: missing reference files for $name (tried: $reference_to_use, reference_output.xml)" >&2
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
            printf '================================================================================\n'
            printf 'TEST:     %s\n' "$name"
            printf 'BASELINE: %s  →  ACTUAL: %s\n' "$baseline_version" "$version"
            printf '================================================================================\n'
            printf '\n'
            cat "$one_diff"
            printf '\n'
            printf '========== END: %s ==========\n' "$name"
        } >> "$diffs_file"
    fi

    # Append test result line to header_file (for diff report)
    printf '  %-20s %s\n' "$name" "$status" >> "$header_file"
    
    # Keep TSV output unchanged
    tsv_row "$version" "$name" "$status" "$artifact" >> "$tsv.tmp"
done

    # Build diff report with legend (only if there are failures)
if (( failed )); then
    {
        # Add diff legend
        printf 'Diff Legend:\n'
        printf '============\n'
        printf -- '-  line exists only in baseline (expected version %s)\n' "$baseline_version"
        printf '+  line exists only in actual version under test (%s)\n' "$version"
        printf '   (no prefix) lines identical in both versions (context)\n'
        printf '\n'
        # Then append all test diffs
        cat "$diffs_file"
    } > "$diff_file.tmp" && mv "$diff_file.tmp" "$diff_file" || exit 1
fi

# TSV file (unchanged from original)
mv "$tsv.tmp" "$tsv"   # readers never see a partial file

# Create debug archive placeholder (in production: tar.gz of processed XMLs)
{
    printf 'Placeholder debug archive for version %s\n' "$version"
    printf 'In production: contains processed XML outputs for manual inspection\n'
    printf 'Use to find XPath of elements or compare raw XML structure\n'
} | tar czf "$out_dir/debug/processed_xmls_$version.tar.gz" -C /dev/stdin . 2>/dev/null || true
