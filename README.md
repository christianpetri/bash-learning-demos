# Learn to Read XML Diffs

A practical guide to understanding unified diff notation and debugging XML processing bugs in test reports.

## Quick Start (30 minutes)

```bash
# 1. See real diff patterns
cd diff-notation-explained/demos
./1_explain-diff.sh       # 5 min - Single example, detailed walkthrough
./2_examples.sh           # 5 min - Five quick bug examples
./3_large-diff-demo.sh    # 10 min - 129-line XML production scenario

# 2. See clean test reports in action
cd ../../demo-clean-test-report
./run_tests.sh            # View clean report format with unified diffs

# 3. See timing reference (optional)
cd ../timing-variants
./1_marks.sh              # Different timing measurement approaches
```

## What You'll Learn

**Module 1: diff-notation-explained**
- What `-` means (expected/reference)
- What `+` means (actual/processed)
- How to spot bugs at a glance
- Context lines and hunk headers

**Module 2: demo-clean-test-report**
- How to format clean test reports
- No timing noise, just facts
- Unified diff output for failures
- TSV summary for machines

**Module 3: timing-variants** (reference)
- Why timings are unreliable on shared servers
- Different measurement approaches
- When timing data has value

## Common Diff Patterns

When debugging XML diffs, look for:

```
BLOCKS ADDED (+)
  New <approvals> section appeared
  Severity: Medium - New feature or unexpected code path?

BLOCKS REMOVED (-)
  <payment_terms> section missing
  Severity: CRITICAL - Data loss!

VALUES CHANGED (- then +)
  amount: 1500.00 - 0.00
  Severity: High - Calculation or logic error
```

## Repository Structure

```
.
├── README.md                        (this file)
├── diff-notation-explained/
│   ├── demos/
│   │   ├── 1_explain-diff.sh       Start here
│   │   ├── 2_examples.sh
│   │   └── 3_large-diff-demo.sh
│   └── data/
│       ├── reference-large.xml
│       └── processed-large.xml
├── demo-clean-test-report/
│   ├── run_tests.sh                Run this
│   ├── examples/                    Structured result examples
│   ├── container/                  Test executor
│   ├── lib/                         Test functions
│   └── results/                     Generated at runtime
└── timing-variants/
    ├── README.md
    └── 1-7_*.sh                     Seven timing approaches
```

## Usage Patterns

### I want to understand diffs
```bash
cd diff-notation-explained/demos
./1_explain-diff.sh
```

### I want to see clean test reports
```bash
cd demo-clean-test-report
./run_tests.sh
```

### I want to know why timing is unreliable
```bash
cd timing-variants
cat README.md
./1_marks.sh
```

## Key Takeaways

- `-` lines = what we expected
- `+` lines = what we actually got
- Lines missing (`-` only) = data loss (critical)
- Lines added (`+` only) = unexpected feature
- Lines changed (`-` then `+`) = calculation error

## Dependencies

The reporting demo requires Bash, GNU coreutils, diffutils, GNU tar, and gzip.
See each module's README for its requirements.

## Questions?

See the extended documentation in each module's `README.md` file for detailed explanations.
