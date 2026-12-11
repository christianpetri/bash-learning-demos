#!/usr/bin/env bash
# Multiple XML diff examples to understand - and + notation

set -uo pipefail

tmpdir=$(mktemp -d) || { echo "mktemp failed" >&2; exit 1; }
trap 'rm -rf "$tmpdir"' EXIT

show_example() {
    local name=$1
    local ref=$2
    local proc=$3
    
    echo ""
    echo "=================================================="
    echo "EXAMPLE: $name"
    echo "=================================================="
    echo ""
    
    echo "$ref" > "$tmpdir/ref.xml"
    echo "$proc" > "$tmpdir/proc.xml"
    
    diff -u "$tmpdir/ref.xml" "$tmpdir/proc.xml" || true
}

# Example 1: Order Status Bug
echo "╔══════════════════════════════════════════════════════╗"
echo "║  UNIFIED DIFF EXAMPLES: What - and + Mean            ║"
echo "║  Try running: diff -u ref.xml proc.xml               ║"
echo "╚══════════════════════════════════════════════════════╝"

show_example "Order Status Bug (1.2.3-release)" \
'<?xml version="1.0"?>
<order id="1001">
  <status>CONFIRMED</status>
  <qty>5</qty>
  <total>99.99</total>
</order>' \
'<?xml version="1.0"?>
<order id="1001">
  <status>PENDING</status>
  <qty>5</qty>
  <total>99.99</total>
</order>'

show_example "Invoice Total Bug (1.2.4-release)" \
'<?xml version="1.0"?>
<invoice id="2001">
  <customer>ACME Corp</customer>
  <items>3</items>
  <subtotal>150.00</subtotal>
  <tax>15.00</tax>
  <total>165.00</total>
</invoice>' \
'<?xml version="1.0"?>
<invoice id="2001">
  <customer>ACME Corp</customer>
  <items>3</items>
  <subtotal>150.00</subtotal>
  <tax>15.00</tax>
  <total>0.00</total>
</invoice>'

show_example "Payment Method Missing (1.2.5-release)" \
'<?xml version="1.0"?>
<payment id="3001">
  <user>john@example.com</user>
  <method>CREDIT_CARD</method>
  <amount>99.99</amount>
  <status>APPROVED</status>
  <timestamp>2026-12-11T15:00:00Z</timestamp>
</payment>' \
'<?xml version="1.0"?>
<payment id="3001">
  <user>john@example.com</user>
  <amount>99.99</amount>
  <status>APPROVED</status>
  <timestamp>2026-12-11T15:00:00Z</timestamp>
</payment>'

show_example "Multiple Changes (Complex Bug)" \
'<?xml version="1.0"?>
<product id="PROD-001">
  <name>Widget A</name>
  <price>29.99</price>
  <stock>100</stock>
  <status>ACTIVE</status>
  <updated>2026-12-11</updated>
</product>' \
'<?xml version="1.0"?>
<product id="PROD-001">
  <name>Widget A</name>
  <price>0.00</price>
  <stock>100</stock>
  <status>INACTIVE</status>
  <updated>2026-12-11</updated>
</product>'

echo ""
echo "════════════════════════════════════════════════════════"
echo "HOW TO READ THESE DIFFS:"
echo "════════════════════════════════════════════════════════"
echo ""
echo "LEGEND:"
echo "  -  (MINUS)   = What we EXPECTED (reference)"
echo "  +  (PLUS)    = What we ACTUALLY GOT (processed)"
echo "     (space)   = Line is the SAME in both"
echo ""
echo "QUESTIONS TO ASK:"
echo "  1. 'Which lines have - ?'   → Expected values"
echo "  2. 'Which lines have + ?'   → Actual values"
echo "  3. 'Do they match?'         → If yes, all good!"
echo "                              → If no, there's a bug!"
echo ""
