# demo-clean-test-report

A Bash demonstration of clean, copy-pasteable reports for XML processing tests.
It simulates application upgrades and processed XML; it does not contact a queue
or start a container.

**This demo shows:**
- A concise final report without per-step timing output
- Simulated regressions and fixes across versions
- Separate diff and XML archive artifacts
- A structured TSV summary
- Version-aware test results

## Why no timing wrappers?

Wrapping every step with `START … / END …` lines:

- adds a lot of noise and buries the real test output and diffs,
- makes debugging harder,
- gives unreliable numbers (shared server, queue delays, varying load), so
  absolute start/end/duration of a functional test has little value.

## The Final Report

For `./run_tests.sh 1.2.3 1.2.4 1.2.5 1.2.6`, the final report looks like:

```
version        status         report
1.2.3-release  failed         results/run_20261211_190610_AbCdEf/report_diff_1.2.3-release.txt
1.2.4-release  failed         results/run_20261211_190610_AbCdEf/report_diff_1.2.4-release.txt
1.2.5-release  passed
1.2.6-release  upgrade error

Summary: 1 passed, 2 failed, 1 error

Status:
  passed         All tests for this version passed.
  failed         One or more tests for this version failed; see diff report.
  upgrade error  Upgrade failed; tests for this version were not run. See logs.

─────────────────────────────────────
Artifacts:
  data/          Test results in TSV (tab-separated values) format
  debug/         Input and processed XML archives for manual inspection
  report_diff_*  Unified diffs for failed tests (optional - only present when tests failed)
```

**Key properties:**
- `passed`: all tests passed.
- `failed`: at least one test failed.
- `error`: a per-version setup, test run, or result collection problem occurred.
- `upgrade error`: the upgrade failed and tests for that version were not run.
- When failures or errors occur, a status legend explains the statuses present.
- The summary counts **versions**. Per-test results are in `results/run_TIMESTAMP/data/summary.tsv` (one row per test).
- The summary omits the failed count when no versions failed.
- Harness errors are counted separately from test failures.
- Failing tests and their diffs are listed in `report_diff_<version>.txt`.
- The container uses `report_diff.txt`; the host renames it to
  `report_diff_<version>.txt` and updates the artifact fields in its TSVs.
- **Plain text, no colour or per-step timing lines** — paste it into a chat, ticket or mail.

## Principles

1. **The final report is the primary artifact.** It is short, printed to stdout
   and saved to `results/run_TIMESTAMP/report.txt`.

2. **Large diffs stay as separate files.** Only failing versions get a `report_diff_<version>.txt`
   file containing the diffs. The main report shows the relative path to that file.
   XMLs are archived separately in `debug/` (the demo archives each original
   input and its selected simulated output fixture).

3. **TSV summary for structured analysis.** `results/run_TIMESTAMP/data/summary.tsv` has columns
   `version test status artifact` (no timing columns). TSV escaping handles all
   problematic characters, so data is never lost.

4. **Version-aware test logic.** The same test can pass in one version and fail in another.
   This demo shows:
   - `Test_Success` — always passes (baseline sanity check)
   - `Test_1.2.4_Regression` — fails only in v1.2.4 (bug introduced, later fixed)
   - `Test_1.2.5_Fixed` — fails in v1.2.3–v1.2.4, passes in v1.2.5 (progressive fix)

## Example Test Progression

| Test | 1.2.3 | 1.2.4 | 1.2.5 |
|------|-------|-------|-------|
| Test_Success | Pass | Pass | Pass |
| Test_1.2.4_Regression | Pass | Fail | Pass |
| Test_1.2.5_Fixed | Fail | Fail | Pass |

These fixtures simulate a regression and a subsequent fix.

## Run

Requires Bash, GNU coreutils, diffutils (`diff`), GNU tar and gzip. A plain
Bash + coreutils image is insufficient for unified diffs and `.tar.gz` archives.
`column` is not required. Use a UTF-8 locale for correct alignment of non-ASCII
text in reports.

```bash
./run_tests.sh
```

Defaults to testing versions 1.2.3-release, 1.2.4-release, 1.2.5-release.
Versions use dotted numeric components; an optional suffix such as `-release`
or `-snapshot` does not affect the demo's version comparisons.
Duplicate versions after suffix normalization are rejected.

```bash
# Test specific versions
./run_tests.sh 1.2.3 1.2.4 1.2.5

# Test snapshot builds instead of release
./run_tests.sh snapshot 1.2.3 1.2.4

# Mix both formats
./run_tests.sh 1.2.3-release 1.2.4-snapshot
```

## Output Locations

When you run `./run_tests.sh`, output is saved to a timestamped directory:

```
results/run_YYYYMMDD_HHMMSS_XXXXXX/
├── report.txt                     # The final clean report (primary artifact)
├── report_diff_*.txt              # Unified diffs (only if tests failed)
├── debug/
│   └── processed_xmls_<version>.tar.gz
└── data/
    ├── summary.tsv                # Structured test results for parsing
    ├── 1.2.3-release.tsv          # Per-version raw results
    ├── 1.2.4-release.tsv
    └── 1.2.5-release.tsv
```

**Example report excerpt:**
```
version        status  report
1.2.3-release  failed  results/run_20261211_190610_AbCdEf/report_diff_1.2.3-release.txt
1.2.4-release  failed  results/run_20261211_190610_AbCdEf/report_diff_1.2.4-release.txt
1.2.5-release  passed

Summary: 1 passed, 2 failed
```

**In CI/CD (TeamCity):** When `TEAMCITY_BUILD_ID` is set, files are written to `results/` root instead (no timestamp).

## File Organization

**Core directories:**

- **container/** — Test execution and test case definitions
  - `run_testcases.sh` — test runner (executes inside container)
  - `tsv_write.sh` — TSV utilities (escaping, row formatting)
  - `testcases/` — test case definitions (input.xml, reference files)
  - `results/` — default output for standalone runs (see [container/README.md](container/README.md))

- **results/** — Host-level output storage
  - `.gitkeep` — preserves directory structure in git
  - `run_YYYYMMDD_HHMMSS_XXXXXX/` — unique timestamped runs (not in git)

- **examples/** — Documentation examples
  - Sample TSV files showing expected format
  - Useful as reference when implementing your own tests

- **lib/** — Shared utilities
  - `test_functions.sh` — mock functions (replace with real app integration)
  - `tsv.sh` — TSV validation helpers

- **tests/** — Test harness validation
  - `selftest.sh` — verifies the demo runs correctly

## Flow

```
f_start_app
f_setup_app                # load the app config into the DB (once)
│
├─ for each version:
│  ├─ f_upgrade_app       # upgrade the app to <version>
│  ├─ f_setup_container   # docker cp container/ into the app container
│  ├─ f_run_testcases     # runs inside docker container
│  └─ f_report            # docker cp results out (TSV, XML archive, diffs if failures)
│
└─ f_print_report          # report.txt and data/summary.tsv in results/run_TIMESTAMP/
```

**Output streams:**
- **stderr**: Step logs (`==> f_upgrade_app: ...`), warnings, errors
- **stdout**: The final report; when `TEAMCITY_VERSION` is set, also a TeamCity
  build-status service message.

With `TEAMCITY_VERSION` unset, use `./run_tests.sh 2>/dev/null` to display only
the report, or `./run_tests.sh > report.txt` to capture stdout. The report in
the run directory is written atomically. Redirecting stderr also hides error
details.

**Exit codes:**
- `0` — all versions passed
- `1` — at least one test failed and no harness error occurred
- `2` — a harness error occurred (for example, upgrade, container setup, test
  run, or results copy failed), even if tests also failed. Per-version errors
  are reported separately, and remaining versions still run. If an upgrade
  fails, its tests are skipped and the report says `upgrade error`. Shared
  startup or setup errors stop the run before the per-version loop; errors
  before or during report generation may leave no final report.

TeamCity's exit-code failure condition treats both nonzero codes as failures;
use the report or additional TeamCity integration to distinguish their causes.

The demo simulates a Docker image-pull failure for version `1.2.6` by default,
without contacting Docker. To target a different version:

```bash
DEMO_DOCKER_PULL_FAIL_VERSION=1.2.4 ./run_tests.sh 1.2.4 1.2.5
```

The selected version is reported as an upgrade error; later versions still run.

## Mock Container

`container/` simulates what runs inside the docker container. The test procedure is:

1. For each test case:
   - Choose a simulated processed output based on the app version
   - `diff` the processed output against the fixed baseline reference
   - No diff: pass | Has diff: fail and record the diff

2. Output:
   - `data/test_result.tsv` (always) with columns: version, test, status, artifact
   - `report_diff.txt` (only if failures)
   - `debug/processed_xmls.tar.gz` (original inputs and simulated processed XMLs)

The baseline version is defined in `container/run_testcases.sh` as `baseline_version="1.2.0"`.

```
container/
├── run_testcases.sh              # test procedure + version-aware logic
├── tsv_write.sh                  # TSV escaping and writing
└── testcases/
    ├── reference/                # shared reference files (not tests)
    ├── Test_Success/             # always passes
    ├── Test_1.2.4_Regression/    # fails in v1.2.4 (regression), fixed in v1.2.5
    └── Test_1.2.5_Fixed/         # broken in v1.2.3–v1.2.4, fixed in v1.2.5
        ├── input.xml             # raw data to POST
        ├── reference.xml         # good baseline (passes)
        ├── reference_broken.xml  # simulated broken output (fails in v1.2.3–v1.2.4)
        └── reference_output.xml  # simulated passing output
```

Each test case has:
- **input.xml** — raw, unstructured database export
- **reference.xml** — what the app should produce (baseline)
- **reference_broken.xml** — (optional) what buggy versions produce (triggers failures)
- **reference_output.xml** — simulated passing output

## Adding a Test Case

```bash
mkdir -p container/testcases/Test_YourName/

# 1. Raw input
cat > container/testcases/Test_YourName/input.xml << 'EOF'
<?xml version="1.0"?>
<raw_data>...</raw_data>
EOF

# 2. Good reference (what should happen)
cat > container/testcases/Test_YourName/reference_output.xml << 'EOF'
<?xml version="1.0"?>
<structured_output>...</structured_output>
EOF

# 3. Keep a copy (normally passes)
cp container/testcases/Test_YourName/reference_output.xml \
   container/testcases/Test_YourName/reference.xml

# 4. (Optional) If this test should fail in certain versions, create a broken output:
cat > container/testcases/Test_YourName/reference_broken.xml << 'EOF'
<?xml version="1.0"?>
<broken_output>...</broken_output>
EOF
```

Then update `container/run_testcases.sh` to select the simulated output:

```bash
case "$name" in
    Test_YourName)
        if [[ "$version_number" == 1.2.4 ]]; then
            processed_to_use="$dir/reference_broken.xml"
        fi
        ;;
esac
```

The test runner will discover it automatically.

## Self-Test

```bash
./tests/selftest.sh
```

Verifies the demo runs correctly and produces the expected report structure and exit codes.
The expected report is in `tests/expected-report.txt`; `<run>` represents the
generated run directory name.

```bash
shellcheck -x -P SCRIPTDIR run_tests.sh lib/*.sh container/*.sh tests/selftest.sh
```

Runs ShellCheck with the demo directory as the source search path.

## TeamCity Integration

TeamCity publishes artifacts from the checkout directory. Set **Artifact paths**:

```
results/report_diff_*.txt
results/report.txt
results/data/
results/debug/
```

Choose "even if build failed" to keep failure diffs. The script exits non-zero on failures,
which fails the build step. `TEAMCITY_BUILD_ID` selects `results/` as the output
directory; `TEAMCITY_VERSION` enables the `##teamcity[buildStatus ...]` message.

To simulate TeamCity locally from this directory:

```bash
TEAMCITY_BUILD_ID=local TEAMCITY_VERSION=local ./run_tests.sh 1.2.3 1.2.5
```

This simulates the output behavior only; it does not connect to TeamCity.
**Warning:** TeamCity mode removes known generated artifacts from `results/`
before the run. Use a disposable checkout if those files must be kept.

## Layout

```
demo-clean-test-report/
├── run_tests.sh                  # Main orchestrator
├── lib/
│   ├── test_functions.sh         # Mocked step functions (replace with real ones)
│   └── tsv.sh                    # TSV validation & helpers
├── container/
│   ├── run_testcases.sh          # Test procedure + version-aware logic
│   ├── tsv_write.sh              # TSV escaping (shared with host)
│   └── testcases/
│       ├── Test_Success/
│       ├── Test_1.2.4_Regression/
│       └── Test_1.2.5_Fixed/
├── tests/
│   └── selftest.sh               # Self-test
├── examples/                     # Documentation examples
│   ├── *.tsv                     # Sample TSV files
│   └── README.md
├── results/                      # Generated output storage
│   ├── .gitkeep
│   └── run_YYYYMMDD_HHMMSS_XXXXXX/ # Unique timestamped runs
│       ├── report.txt
│       ├── report_diff_*.txt
│       ├── data/
│       │   └── summary.tsv
│       └── debug/
└── README.md
```

## See Also

- [container/README.md](container/README.md) — Test case format & how to add tests
- [examples/README.md](examples/README.md) — Example structured results

