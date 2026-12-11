#!/usr/bin/env bash
# Interactive explanation of unified diff notation (-/+ symbols)
# Shows what - and + mean in human-friendly terms

set -uo pipefail

tmpdir=$(mktemp -d) || { echo "mktemp failed" >&2; exit 1; }
trap 'rm -rf "$tmpdir"' EXIT

# Create example files
cat > "$tmpdir/reference.xml" << 'EOF'
<?xml version="1.0"?>
<order id="1001">
  <status>CONFIRMED</status>
  <qty>5</qty>
  <total>99.99</total>
</order>
EOF

cat > "$tmpdir/processed.xml" << 'EOF'
<?xml version="1.0"?>
<order id="1001">
  <status>PENDING</status>
  <qty>5</qty>
  <total>0.00</total>
</order>
EOF

echo "=================================================="
echo "UNIFIED DIFF EXPLANATION: What - and + Mean"
echo "=================================================="
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "THE TWO FILES WE ARE COMPARING:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "LEFT  FILE  (-): reference.xml    (what we EXPECTED)"
echo "RIGHT FILE (+): processed.xml     (what we ACTUALLY GOT)"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "THE SYMBOLS IN DIFF OUTPUT:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "  -  (MINUS sign)   = Line from REFERENCE file (expected)"
echo "  +  (PLUS sign)    = Line from PROCESSED file (actual)"
echo "     (space)        = Line is IDENTICAL in both files"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "THE ACTUAL DIFF OUTPUT:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
diff -u "$tmpdir/reference.xml" "$tmpdir/processed.xml"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "HOW TO READ IT (line by line):"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "Lines 3-4:"
echo "   -  <status>CONFIRMED</status>"
echo "   ^"
echo "   |__ MINUS: This is in the reference (expected) file"
echo ""
echo "   +  <status>PENDING</status>"
echo "   ^"
echo "   |__ PLUS: This is in the processed (actual) file"
echo ""
echo "   MEANING: The status changed from CONFIRMED → PENDING (unexpected!)"
echo ""
echo "Lines 5-6:"
echo "   -  <total>99.99</total>"
echo "   ^"
echo "   |__ MINUS: Expected 99.99"
echo ""
echo "   +  <total>0.00</total>"
echo "   ^"
echo "   |__ PLUS: Got 0.00 instead"
echo ""
echo "   MEANING: The total was zeroed out (unexpected!)"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "SUMMARY FOR HUMANS:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "When you see a diff, ask yourself:"
echo ""
echo "  'What SHOULD happen?'      → Look at the MINUS lines (-)"
echo "  'What ACTUALLY happened?'  → Look at the PLUS lines (+)"
echo ""
echo "If they differ, there may be a bug."
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "IN OUR TEST REPORT:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "==start== diff (-: reference, +: version 1.2.3-release)"
echo "                     ↑              ↑"
echo "                 expected       what we got"
echo ""
