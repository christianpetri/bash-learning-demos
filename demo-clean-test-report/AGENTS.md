# AGENTS.md

## Project Context
This repository contains versioned XML test fixtures and comparison reports between a baseline version (typically 1.2.0) and later releases under test.

## Results Cleanup
- In TeamCity runs, removing all `results/data/*.tsv` files is intentional.
- Removing empty directories under the active results directory after a run is
  intentional, including empty directories not created by the harness.

## Bash Function Arguments

- `$1` is the first argument. Unquoted, it can undergo word splitting and
  filename expansion.
- `"$1"` preserves the argument as one value, including spaces or an empty
  string. Quote expansions by default, especially when passing paths.
- `"${1}"` is equivalent to `"$1"`; braces make the variable boundary explicit.
  Use braces for positional arguments beyond nine: `"${10}"` is argument ten,
  while `"$10"` is argument one followed by `0`.
- In a Bash scalar assignment such as `local version=$1`, word splitting and
  filename expansion do not occur. `local version="$1"` is also valid.

## Diff Report Format
All test results are concatenated into a single text file with the following structure.

### Summary Table
```
Test Results
=============
version          test                   status  artifact
...
```

### Diff Legend
```
Diff Legend:
============
-  line removed from baseline (expected version)
+  line added in actual version under test
   leading space: unchanged line (context)
   --- and +++ identify files; @@ identifies a diff hunk
```

These are standard unified diffs (`diff -u` style).

### Individual Test Blocks
Each test is self-contained and delimited as follows:

```
================================================================================
TEST:     <test_name>
BASELINE: <baseline_version>  →  ACTUAL: <version_under_test>
================================================================================
<unified diff content>
========== END: <test_name> ==========
```

## How to Interpret Diffs
- Lines starting with `-` exist in the baseline (expected) but are missing or different in the actual version.
- Lines starting with `+` exist in the actual version under test but are missing or different in the baseline.
- Lines beginning with a space are identical context; `---`, `+++`, and `@@` are diff headers.
- When a test has status `fail`, the usual goal is to make the actual version match the baseline.
- Always read the `TEST` / `BASELINE` / `ACTUAL` headers before analyzing the diff content.
- Do not assume the reader already knows unified diffs; the legend above is authoritative.

## Common Tasks
- Summarize in plain language why a test failed.
- Describe the minimal change required so the actual version matches the baseline.
- Distinguish intentional fixes from regressions.
- Stay within the marked `TEST` … `END` block when analyzing a single test.

## File Locations
- Baseline fixtures: `container/testcases/*/reference.xml`
- Simulated processed output: `container/testcases/*/reference_output.xml` or `reference_broken.xml`
- Test inputs: `container/testcases/*/input.xml`
- Generated reports: `results/run_TIMESTAMP/report_diff_*.txt`
- Per-version results (TSV): `results/run_TIMESTAMP/data/<version>.tsv`

## Reading a Report File

**Example: `report_diff_1.2.4-release.txt`**

The filename format is `report_diff_<version_tested>.txt`. Read the baseline
version from the `BASELINE` header inside the report.

For a report whose header specifies baseline 1.2.0:
- Baseline (expected): 1.2.0
- Version tested: 1.2.4-release
- Each `-` line is what 1.2.0 produces
- Each `+` line is what 1.2.4-release produces

## For AI Agents

When analyzing these reports:

1. **Parse the TEST header** — Note the test name, baseline version, and actual version
2. **Identify the diff type**:
   - `@@` lines show chunk locations (e.g., `@@ -28,5 +28,42 @@` means line 28)
   - `-` lines (baseline) vs `+` lines (actual)
3. **Assess the change**:
   - If the actual version **matches** the baseline → test should PASS
   - If the actual version **differs** from the baseline → test FAILs (unless intentional)
4. **Categorize the diff**:
   - **Structural change**: Added/removed XML elements
   - **Value change**: Different data in same element
   - **Text/formatting change**: Whitespace, ordering, or minor edits
5. **Report findings** in plain language:
   - What is missing in actual version? (see `-` lines)
   - What is extra in actual version? (see `+` lines)
   - Is this a regression or an intentional fix?

## Version-Aware Test Logic

Some tests are designed to pass/fail in specific versions:

- **Test_Success** — Always passes (baseline sanity check)
- **Test_1.2.4_Regression** — Fails only in v1.2.4 (bug introduced, later fixed)
- **Test_1.2.5_Fixed** — Fails in v1.2.3–v1.2.4, passes in v1.2.5 (progressive fix)

The report will show diffs only for the versions where the test failed.
