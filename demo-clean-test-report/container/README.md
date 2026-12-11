# XML Queue Test Structure

Simple pattern for testing XML queue processing with version-aware regression detection.

## Data Flow: Container → Host

```
Container (this folder):
  run_testcases.sh runs inside container
  ↓
  Cleans /results/* (fresh start for each upgrade)
  ↓
  Writes to /results/data/<version>.tsv
  Writes to /results/report_diff_*.txt
  Writes to /results/debug/processed_xmls_<version>.tar.gz
  
Host script (run_tests.sh):
  Calls: f_report
  ↓
  docker cp container:/results/data/<version>.tsv → results/run_TIMESTAMP/data/
  docker cp container:/results/report_diff_*.txt  → results/run_TIMESTAMP/
  docker cp container:/results/debug/processed_xmls_<version>.tar.gz → results/run_TIMESTAMP/debug/
  ↓
  Files now available for host to process/display
```

**Key Design:** 
- Container always cleans `/results` at start (rm -rf /results/*)
- Only the LATEST version's results exist in the container at any time
- Host's `f_report` extracts them immediately via `docker cp`
- This keeps container filesystem lightweight and predictable
- After extraction, container's `/results` is empty (temporary container)

**Note on demo folder:**
- `container/results/` shows what `run_testcases.sh` actually produces:
  - `data/<version>.tsv` - raw test results (always)
  - `report_diff_*.txt` - failure diffs (only if tests fail)
  - `.gitkeep` - preserves folder structure
- The host's `f_print_report()` creates `report.txt` and `summary.tsv` (not in container/)
- **Important:** This is a frozen example. In production, `container/results/` would not persist; 
  each `docker run` starts fresh and cleans `/results` at the beginning.

## Understanding Container Output: container/results/

This directory contains **example output files** to illustrate what `run_testcases.sh` produces.

**Inside the container**, the script writes to `/results/`:
- `/results/data/<version>.tsv` — test results (one row per test)
- `/results/report_diff_*.txt` — diffs (only if failures detected)
- `/results/debug/processed_xmls_<version>.tar.gz` — simulated processed XMLs

**On the host**, the `f_report()` function extracts these via `docker cp`:
```bash
docker cp container_name:/results/data/<version>.tsv    → results/run_TIMESTAMP/data/
docker cp container_name:/results/report_diff_*.txt     → results/run_TIMESTAMP/
docker cp container_name:/results/debug/processed_xmls_<version>.tar.gz → results/run_TIMESTAMP/debug/
```

After extraction, the container's `/results` directory is empty (ready for the next version).

**Why is container/results/ in git?**
- Shows what the container produces (documentation by example)
- Makes the demo runnable without Docker (can inspect example outputs directly)
- Helps developers understand the expected format

**When implementing with real Docker:**
- Ignore `container/results/` — it's only for the demo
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
3. Compare output vs baseline (reference.xml or reference_broken.xml)
4. No diff → ✅ PASS
5. Has diff → ❌ FAIL (regression detected)
```

## Files per Test Case

Each test case has these files:

| File | Purpose |
|------|---------|
| **input.xml** | Raw, unstructured data from database (what you POST) |
| **reference.xml** | Baseline structured output — what should happen |
| **reference_broken.xml** | (Optional) Broken baseline — simulates regression in certain versions |
| **reference_output.xml** | What the app actually produces (for documentation) |

## Version-Aware Test Logic

Tests can pass or fail depending on the app version being tested:

```bash
# In run_testcases.sh
case "$test_name" in
    Test_Success)
        # Always passes: use good reference
        reference_to_use="reference.xml"
        ;;
    Test_1.2.4_Regression)
        # Fails only in v1.2.4: use broken reference for that version
        if [[ "$version" == *"1.2.4"* ]]; then
            reference_to_use="reference_broken.xml"  # Tax calculation bug
        else
            reference_to_use="reference.xml"
        fi
        ;;
    Test_1.2.5_Fixed)
        # Fixed in v1.2.5: use broken reference for earlier versions
        if [[ "$version" == *"1.2.5"* ]]; then
            reference_to_use="reference.xml"         # Fixed
        else
            reference_to_use="reference_broken.xml"  # Still broken
        fi
        ;;
esac
```

## Test Cases in This Demo

| Test | 1.2.3 | 1.2.4 | 1.2.5 | Demonstrates |
|------|-------|-------|-------|--------------|
| **Test_Success** | ✅ | ✅ | ✅ | Reliable baseline test |
| **Test_1.2.4_Regression** | ✅ | ❌ | ✅ | Regression introduced then fixed |
| **Test_1.2.5_Fixed** | ❌ | ❌ | ✅ | Multi-version bug fix |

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
  Compare against reference.xml (or reference_broken.xml)
  ↓
  Match? ✅ PASS | Diff? ❌ FAIL (shows what should vs actually happened)
```

## Output

The container's `run_testcases.sh` generates these in `/results`:

```bash
# Always generated (inside container)
/results/data/<version>.tsv                        # TSV: version, test, status, artifact

# Only if failures
/results/report_diff_1.2.0_to_<version>.txt       # Unified diffs
```

**These are copied out by the host later** (via `f_report` in the host's `run_tests.sh`):
- Local runs: → `results/run_TIMESTAMP/data/` and `results/run_TIMESTAMP/`
- TeamCity runs: → `results/data/` and `results/` (root)

## Usage (Inside Container)

```bash
# Run all test cases (generates TSV + diffs in /results)
bash /opt/run_testcases.sh 1.2.5-release /results

# Check results (inside container)
cat /results/data/1.2.5-release.tsv                     # Summary (always)
cat /results/report_diff_1.2.0_to_1.2.5-release.txt    # Diffs (if failures)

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
#    create a broken reference:
cat > testcases/Test_YourName/reference_broken.xml << 'EOF'
<?xml version="1.0"?>
<broken_output>
  <!-- What old broken versions produce -->
</broken_output>
EOF
```

Then update `run_testcases.sh` to decide which reference to use based on version.

That's it. The test runner will find them automatically.

