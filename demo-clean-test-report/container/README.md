# XML Queue Test Structure

Simple pattern for testing XML queue processing with version-aware regression detection.

## Data Flow: Container → Host

```
Container (this folder):
  run_testcases.sh runs inside container
  ↓
  Removes prior generated artifacts from its dedicated results directory
  ↓
  Writes to /results/data/test_result.tsv
  Writes to /results/report_diff.txt (only on failures)
  Writes to /results/debug/processed_xmls.tar.gz
  
Host script (run_tests.sh):
  Calls: f_report
  ↓
  Copies data/test_result.tsv to data/<version>.tsv, updating diff artifact names
  Copies report_diff.txt to report_diff_<version>.txt and adds the results table
  Copies debug/processed_xmls.tar.gz to debug/processed_xmls_<version>.tar.gz
  ↓
  Files now available for host to process/display
```

**Key Design:** 
- The runner removes known generated files from its dedicated results directory.
- A nonempty directory without the `.testcase-results` marker is refused.
- Only the LATEST version's results exist in the container at any time
- Host's `f_report` extracts them immediately via `docker cp`
- This keeps container filesystem lightweight and predictable
- The latest results remain in the container until the next run.

## Understanding Container Output: container/results/

Standalone runs default to `container/results/`, relative to the script rather
than the caller's working directory. Set `CONTAINER_RESULTS` to use another
dedicated directory. An unowned nonempty directory is rejected; unrelated files
inside an owned directory are preserved.

**Inside the container**, the script writes to `/results/`:
- `/results/data/test_result.tsv` — test results (one row per test)
- `/results/report_diff.txt` — diffs (only if failures detected)
- `/results/debug/processed_xmls.tar.gz` — original inputs and simulated processed XMLs

**On the host**, the `f_report()` function extracts these via `docker cp`:
```bash
docker cp container_name:/results/data/test_result.tsv results/run_TIMESTAMP/data/<version>.tsv
docker cp container_name:/results/report_diff.txt results/run_TIMESTAMP/report_diff_<version>.txt
docker cp container_name:/results/debug/processed_xmls.tar.gz results/run_TIMESTAMP/debug/processed_xmls_<version>.tar.gz
```

The host also updates the TSV artifact fields and prepends the results table to the diff.
After extraction, the container's results remain until the next version runs.

**Why is container/results/ in git?**
- Its `.gitkeep` preserves the default standalone output directory.

**When implementing with real Docker:**
- Set `CONTAINER_RESULTS` to the dedicated output directory in the container.
- In your CI/CD, the host's `f_report()` extracts the container's `/results` files
- Those extracted files go to your host's `results/run_TIMESTAMP/` directory

**Why clean each run:**
- If you run the same version multiple times (e.g. `1.2.5-release` twice), you want fresh results, not mixed old+new
- Each test run should be independent; no leftover artifacts from previous runs
- Prevents confusion about which results are from which invocation

## Pattern

```
1. POST raw_data (input.xml) to app
2. App creates structured XML output
3. Compare output vs the fixed baseline (reference.xml)
4. No diff → PASS
5. Has diff → FAIL (regression detected)
```

## Files per Test Case

Each test case has these files:

| File | Purpose |
|------|---------|
| **input.xml** | Raw, unstructured data from database (what you POST) |
| **reference.xml** | Baseline structured output — what should happen |
| **reference_broken.xml** | (Optional) Simulated broken processed output |
| **reference_output.xml** | Simulated passing processed output |

## Version-Aware Test Logic

Tests can pass or fail depending on the app version being tested:

The runner always compares `reference.xml` as the baseline. It selects
`reference_broken.xml` as the simulated processed output for the regression
in 1.2.4 and for the fixed test in 1.2.3 and 1.2.4. Otherwise it selects
`reference_output.xml`. Version suffixes do not affect these comparisons.

## Test Cases in This Demo

| Test | 1.2.3 | 1.2.4 | 1.2.5 | Demonstrates |
|------|-------|-------|-------|--------------|
| **Test_Success** | Pass | Pass | Pass | Reliable baseline test |
| **Test_1.2.4_Regression** | Pass | Fail | Pass | Regression introduced then fixed |
| **Test_1.2.5_Fixed** | Fail | Fail | Pass | Multi-version bug fix |

## Flow

```
Raw DB Data (input.xml)
  ↓
  POST to app
  ↓
  App processes & structures it
  ↓
  Output XML
  ↓
  Compare against reference.xml
  ↓
  Match? PASS | Diff? FAIL (shows what should vs actually happened)
```

## Output

The container's `run_testcases.sh` generates these in `/results`:

```bash
# Always generated (inside container)
/results/data/test_result.tsv  # TSV: version, test, status, artifact

# Only if failures
/results/report_diff.txt       # Unified diffs
```

**These are copied out by the host later** (via `f_report` in the host's `run_tests.sh`):
- Local runs: → `results/run_TIMESTAMP/data/` and `results/run_TIMESTAMP/`
- TeamCity runs: → `results/data/` and `results/` (root)

## Usage (Inside Container)

```bash
# Run all test cases (generates TSV + diffs in /results)
CONTAINER_RESULTS=/results bash /opt/run_testcases.sh 1.2.5-release

# Check results (inside container)
cat /results/data/1.2.5-release.tsv                     # Summary (always)
cat /results/report_diff_1.2.5-release_vs_baseline_1.2.0.txt  # Diffs (if failures)

# After container stops, the host copies these out to timestamped folders
```

## Adding a Test

```bash
mkdir -p testcases/Test_YourName/

# 1. Raw data from database
cat > testcases/Test_YourName/input.xml << 'EOF'
<?xml version="1.0"?>
<raw_data>
  <field1>value1</field1>
  <field2>value2</field2>
</raw_data>
EOF

# 2. What the app SHOULD produce (the truth)
cat > testcases/Test_YourName/reference_output.xml << 'EOF'
<?xml version="1.0"?>
<structured_output>
  <!-- app transforms raw_data into this -->
</structured_output>
EOF

# 3. Keep a copy for comparison (normally passes)
cp testcases/Test_YourName/reference_output.xml \
   testcases/Test_YourName/reference.xml

# 4. (Optional) If this test should fail in certain versions,
#    create a broken simulated output:
cat > testcases/Test_YourName/reference_broken.xml << 'EOF'
<?xml version="1.0"?>
<broken_output>
  <!-- What old broken versions produce -->
</broken_output>
EOF
```

Then update `run_testcases.sh` to select the simulated output based on version.

That's it. The test runner will find them automatically.

