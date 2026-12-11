# Understanding Unified Diff Notation: `-` and `+`

Learn how to read unified diff output and understand what the `-` (minus) and `+` (plus) symbols mean.

## The One-Liner (Explain to Someone Not Familiar)

**`-` = what SHOULD happen (reference/expected)** | **`+` = what ACTUALLY happened (processed)**

Think of it this way: `-` points BACK to the old version, `+` points FORWARD to the new version.

## Quick Reference

| Symbol | Meaning |
|--------|---------|
| **`-`** | Line from **reference file** (expected behavior) |
| **`+`** | Line from **processed file** (actual behavior) |
| **` `** (space) | Line is **identical** in both files |

## Example

When you see:
```diff
-  <status>CONFIRMED</status>
+  <status>PENDING</status>
```

Read it as: "This line SHOULD be `CONFIRMED` but it's actually `PENDING`"

## Run the Interactive Demos

**Run them in order!** Each demo in [`demos/`](./demos/) builds on the previous one:

### Step 1: Simple Single Example (5 min) - START HERE
```bash
demos/1_explain-diff.sh
```
- Shows ONE example with detailed walkthrough
- Explains what `-` and `+` mean
- Step-by-step explanation
- **Best starting point for learning**

### Step 2: Multiple Real-World Examples (5 min) - INTERMEDIATE
```bash
demos/2_examples.sh
```
- Shows 5 different types of bugs
- Each demonstrates a different change pattern
- Reinforces the symbols in various contexts
- **See how diffs look in different scenarios**

### Step 3: Large File Diff (10 min) - ADVANCED
```bash
demos/3_large-diff-demo.sh
```
- Real 129-line XML with 5 intentional bugs
- Shows how @@ headers work
- Demonstrates context lines and multiple changes
- **This is what production diffs look like**

### Step 3b: See All 3 Common Patterns (5 min) - COMPREHENSIVE
```bash
demos/4_show-all-patterns.sh
```
- Generates all 3 patterns on-the-fly from reference-large.xml
- Shows each pattern with full unified diff output
- Includes debugging tips for each pattern
- **Best for understanding all patterns at once**

## Understanding the Diff Header

Every diff starts with a header that shows which file is which:

```
--- reference.xml    (the MINUS file = old/expected = what SHOULD happen)
+++ processed.xml    (the PLUS file = new/actual = what ACTUALLY happened)
```

This is the KEY to reading diffs:
- Lines starting with `-` come from the reference file (expected)
- Lines starting with `+` come from the processed file (actual)
- Lines with no prefix are context (unchanged in both)

## Example

```
--- reference.xml    (expected)
+++ processed.xml    (what we got)

-  <status>CONFIRMED</status>
+  <status>PENDING</status>
```

**Reading this:**
- Should be: `<status>CONFIRMED</status>` (the `-` line from reference)
- Actually is: `<status>PENDING</status>` (the `+` line from processed)
- **Result:** Bug found! Status is wrong.

## Example Diffs for Common Patterns

### Pattern 1: Blocks ADDED (Unexpected fields/sections)

```bash
$ ./demos/4_show-all-patterns.sh
```
Generates an example diff showing a new XML block that may indicate an unexpected code path.

### Pattern 2: Blocks REMOVED (Critical data loss!)

Shows a missing section - possibly caused by code deletion, a broken conditional, or a missing JOIN in SQL.

### Pattern 3: Values CHANGED (Logic or calculation error)

Shows the same XML structure with different values - possibly caused by a null variable, wrong enum, or math error.

## In Our Test Reports

When a test fails, you'll see diffs like:

```
==start== diff (-: reference, +: version 1.2.3-release)
--- reference/Test_Large_Diff.xml
+++ processed/1.2.3-release/Test_Large_Diff.xml
@@ -1,5 +1,5 @@
 <order id="1001">
-  <status>CONFIRMED</status>
+  <status>PENDING</status>
   <qty>5</qty>
-  <total>99.99</total>
+  <total>0.00</total>
 </order>
==end==
```

**Translation:**
- Expected (`-`): `CONFIRMED` status and `99.99` total
- Got (`+`): `PENDING` status and `0.00` total
- **Two bugs in version 1.2.3-release**

## Reading Tips

When you see a diff, ask yourself:

1. **What SHOULD happen?** - Look at the MINUS lines (`-`)
2. **What ACTUALLY happened?** - Look at the PLUS lines (`+`)
3. **Do they match?** - If yes, all good! If no, there's a bug!

## Common Beginner Confusion

**Q: Does `-` mean bad/wrong?**  
A: No! `-` just means "from the reference/old file". It's the expected behavior.

**Q: Does `+` mean good/added?**  
A: `+` means "from the processed/new file". It could be good or bad - depends on whether it matches expectations!

**Q: If I see a `-` line, does it mean that line was deleted?**  
A: Not necessarily! It could be:
- Deleted (the line no longer exists)
- Changed (replaced by the `+` line below it)
- Moved (appears elsewhere in the file)

## Folder Structure

```
diff-notation-explained/
├── README.md                    (this file)
├── demos/                       (executable scripts, in order)
│   ├── 1_explain-diff.sh        (single example walkthrough)
│   ├── 2_examples.sh            (5 quick examples)
│   ├── 3_large-diff-demo.sh     (129-line XML demo)
│   └── 4_show-all-patterns.sh   (all 3 patterns from reference-large.xml)
└── data/                        (sample XMLs)
    ├── reference-large.xml      (reference - 129 lines)
    └── processed-large.xml      (processed - 129 lines)
```

### Three Common Diff Patterns

The 4_show-all-patterns.sh script generates 3 patterns from reference-large.xml:

| Pattern | Description | Severity |
|---------|-------------|----------|
| Added | New XML blocks appear (unexpected code path) | MEDIUM |
| Removed | Missing XML blocks (data loss!) | CRITICAL |
| Changed | Same structure, wrong values (logic/math error) | HIGH |

## Why This Matters

This notation is **industry standard** everywhere:
- Git diffs
- GitHub pull requests
- Linux patches
- Code reviews
- CI/CD logs

Once you understand this, you can read diffs anywhere!

## Learning Path

1. **Run demo 1** (demos/1_explain-diff.sh) to understand the basics
2. **Run demo 2** (demos/2_examples.sh) to see it in different contexts
3. **Run demo 3** (demos/3_large-diff-demo.sh) to see real production scenarios
4. **Run demo 4** (demos/4_show-all-patterns.sh) to see all 3 common patterns:
   - Blocks ADDED
   - Blocks REMOVED
   - Values CHANGED
5. **Look at real failures** in ../demo-clean-test-report/results/
6. **Practice** reading diffs on GitHub pull requests
7. **Apply** this knowledge to debug test failures in CI/CD

**Time to complete:** ~20 minutes
