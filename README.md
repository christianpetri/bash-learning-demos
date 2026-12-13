# Bash Diff and Test-Report Demos

This repository contains three small, standalone Bash projects for learning to
read unified diffs, producing useful XML test reports, and measuring script
timings.

## Important note

This repository is for educational reference. It was created with assistance
from an LLM, so examples and explanations may contain errors or be incomplete.
Verify them before relying on them.

This repository is released under the Unlicense. See [LICENSE](LICENSE) for
the terms. The examples are educational and are provided without warranty.

## Projects

### [Unified diff guide](./diff-notation-explained/README.md)

Interactive examples explain how to read unified diff output, including
reference and processed files, context lines, and common change patterns. The
examples use XML fixtures and do not modify the source data.

Start with:

```bash
./diff-notation-explained/demos/1_explain-diff.sh
```

Run all three common diff-pattern examples with:

```bash
./diff-notation-explained/demos/4_show-all-patterns.sh
```

### [Clean test-report demo](./demo-clean-test-report/README.md)

A simulated XML test harness compares version-specific outputs with a baseline.
It prints a concise report, writes structured TSV results, and archives XML
inputs and simulated outputs for each version. Failed tests include unified
diffs. The demo uses local fixtures; it does not contact an application, queue,
or Docker container.

Run it from the repository root:

```bash
./demo-clean-test-report/run_tests.sh
```

Results are written under
[`demo-clean-test-report/results/`](./demo-clean-test-report/results/), usually
in a timestamped run directory. To run the harness self-test:

```bash
./demo-clean-test-report/tests/selftest.sh
```

### [Bash timing variants](./timing-variants/README.md)

Examples compare several ways to measure elapsed time in Bash, from timestamp
marks and wrappers to the built-in `$SECONDS` variable. The guides also discuss
measurement overhead and timing variance on shared systems.

For example:

```bash
./timing-variants/1_marks.sh
```

## Requirements

- Bash is required for all examples.
- The diff demos require `diff`.
- The test-report demo requires GNU coreutils, diffutils, GNU tar, and gzip.
- Timing scripts that use `EPOCHREALTIME` require Bash 5 or newer.
  `5_seconds.sh` uses `$SECONDS` and works with older Bash versions.

See each project's README for detailed behavior, requirements, and output
formats.

## Repository layout

```text
.
├── diff-notation-explained/   Unified diff examples and XML fixtures
├── demo-clean-test-report/    Simulated XML test harness and report examples
└── timing-variants/           Bash timing examples and decision guides
```
