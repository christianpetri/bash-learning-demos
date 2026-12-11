#!/bin/bash
# Show all 3 common diff patterns generated from reference-large.xml

set -e

cd "$(dirname "$0")/../data"

REFERENCE="reference-large.xml"

# Create temporary variants on-the-fly
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

# VARIANT 1: Blocks ADDED (extra approvals section)
cat > "$TEMP_DIR/added.xml" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<purchase_order>
  <header>
    <order_id>PO-2026-001234</order_id>
    <customer_name>Acme Corp</customer_name>
    <order_date>2026-12-11</order_date>
    <delivery_date>2026-12-25</delivery_date>
  </header>
  <line_items>
    <item id="1">
      <product_code>WIDGET-A</product_code>
      <description>Blue Widget</description>
      <quantity>100</quantity>
      <unit_price>10.00</unit_price>
      <total>1000.00</total>
    </item>
    <item id="2">
      <product_code>GADGET-B</product_code>
      <description>Red Gadget</description>
      <quantity>50</quantity>
      <unit_price>20.00</unit_price>
      <total>1000.00</total>
    </item>
  </line_items>
  <payment>
    <subtotal>2000.00</subtotal>
    <tax>200.00</tax>
    <grand_total>2200.00</grand_total>
    <payment_method>Wire Transfer</payment_method>
  </payment>
  <approvals>
    <manager>
      <name>John Smith</name>
      <department>Procurement</department>
    </manager>
  </approvals>
  <shipping>
    <address>123 Main St, Springfield, IL 62701</address>
    <carrier>FedEx</carrier>
    <service_level>Standard</service_level>
  </shipping>
</purchase_order>
EOF

# VARIANT 2: Blocks REMOVED (missing payment section)
cat > "$TEMP_DIR/removed.xml" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<purchase_order>
  <header>
    <order_id>PO-2026-001234</order_id>
    <customer_name>Acme Corp</customer_name>
    <order_date>2026-12-11</order_date>
    <delivery_date>2026-12-25</delivery_date>
  </header>
  <line_items>
    <item id="1">
      <product_code>WIDGET-A</product_code>
      <description>Blue Widget</description>
      <quantity>100</quantity>
      <unit_price>10.00</unit_price>
      <total>1000.00</total>
    </item>
    <item id="2">
      <product_code>GADGET-B</product_code>
      <description>Red Gadget</description>
      <quantity>50</quantity>
      <unit_price>20.00</unit_price>
      <total>1000.00</total>
    </item>
  </line_items>
  <shipping>
    <address>123 Main St, Springfield, IL 62701</address>
    <carrier>FedEx</carrier>
    <service_level>Standard</service_level>
  </shipping>
</purchase_order>
EOF

# VARIANT 3: Values CHANGED (wrong amounts and carrier)
cat > "$TEMP_DIR/changed.xml" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<purchase_order>
  <header>
    <order_id>PO-2026-001234</order_id>
    <customer_name>Acme Corp</customer_name>
    <order_date>2026-12-11</order_date>
    <delivery_date>2026-12-25</delivery_date>
  </header>
  <line_items>
    <item id="1">
      <product_code>WIDGET-A</product_code>
      <description>Blue Widget</description>
      <quantity>100</quantity>
      <unit_price>10.00</unit_price>
      <total>0.00</total>
    </item>
    <item id="2">
      <product_code>GADGET-B</product_code>
      <description>Red Gadget</description>
      <quantity>50</quantity>
      <unit_price>20.00</unit_price>
      <total>500.00</total>
    </item>
  </line_items>
  <payment>
    <subtotal>500.00</subtotal>
    <tax>50.00</tax>
    <grand_total>550.00</grand_total>
    <payment_method>Wire Transfer</payment_method>
  </payment>
  <shipping>
    <address>123 Main St, Springfield, IL 62701</address>
    <carrier>DHL</carrier>
    <service_level>Standard</service_level>
  </shipping>
</purchase_order>
EOF

echo "════════════════════════════════════════════════════════════════"
echo "PATTERN 1: BLOCKS ADDED (Unexpected fields/sections)"
echo "════════════════════════════════════════════════════════════════"
echo ""
diff -u "$REFERENCE" "$TEMP_DIR/added.xml" || true
echo ""
echo ""

echo "════════════════════════════════════════════════════════════════"
echo "PATTERN 2: BLOCKS REMOVED (Missing sections - DATA LOSS!)"
echo "════════════════════════════════════════════════════════════════"
echo ""
diff -u "$REFERENCE" "$TEMP_DIR/removed.xml" || true
echo ""
echo ""

echo "════════════════════════════════════════════════════════════════"
echo "PATTERN 3: VALUES CHANGED (Same structure, wrong values)"
echo "════════════════════════════════════════════════════════════════"
echo ""
diff -u "$REFERENCE" "$TEMP_DIR/changed.xml" || true
echo ""
echo ""

echo "════════════════════════════════════════════════════════════════"
echo "SUMMARY: These are the 3 most common bugs in production"
echo "════════════════════════════════════════════════════════════════"
echo ""
echo "MEDIUM: Pattern 1 (Blocks Added)"
echo "   -> Unexpected feature/code path was executed"
echo "   -> Debug: Check conditionals, feature flags"
echo ""
echo "CRITICAL: Pattern 2 (Blocks Removed)"
echo "   -> Data loss! Critical information missing"
echo "   -> Debug: Check SQL JOINs, deleted code, broken conditionals"
echo ""
echo "HIGH: Pattern 3 (Values Changed)"
echo "   -> Same structure but wrong values"
echo "   -> Debug: Check null variables, math errors, enum values, timestamps"
echo ""


