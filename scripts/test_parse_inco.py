import json
import os
from pathlib import Path

# Load .env
env_file = Path('/opt/smartpos_ai/.env')
if env_file.exists():
    with open(env_file, 'r', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                k, v = line.split('=', 1)
                os.environ[k.strip()] = v.strip()

from invoice_engine.vision_client import call_vision
from invoice_engine.parsers import get_parser_for_profile
from invoice_engine.catalog import resolve_supplier
from invoice_engine.pos_matcher import match_items_against_pos
import pymysql

def db_conn():
    return pymysql.connect(
        host="192.168.1.201", user="admin", password="1234", database="sorborikan",
        cursorclass=pymysql.cursors.DictCursor
    )

img_path = "/tmp/incosource_bill.jpg"

print(f"Testing invoice parse with Gemini on {img_path}...")
parser = get_parser_for_profile({})
raw_data = parser.parse([img_path])
print("\n--- Parsed Raw Data ---")
print(json.dumps(raw_data, ensure_ascii=False, indent=2))

parsed_data = resolve_supplier(raw_data, db_conn)
print("\n--- Resolved Supplier Data ---")
print(f"Supplier: {parsed_data.get('supplier_name')} (ID: {parsed_data.get('supplier_id')})")
print(f"Invoice No: {parsed_data.get('invoice_no')}, Date: {parsed_data.get('invoice_date')}")
print(f"Subtotal: {parsed_data.get('subtotal')}, VAT: {parsed_data.get('vat')}, Grand Total: {parsed_data.get('grand_total')}")

supplier_profile = {'id': parsed_data.get('supplier_id')}
matched_items, price_changes, price_change_count, found_count = match_items_against_pos(
    parsed_data.get("items", []),
    supplier_profile,
    db_conn
)

print(f"\nMatched: {found_count}/{len(matched_items)} items")
for it in matched_items:
    print(f"  {it.get('name')} -> POS #{it.get('product_id')}: {it.get('pos_name')} (Qty: {it.get('qty')}, Cost: {it.get('cost_price')})")

